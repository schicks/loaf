# Loaf: specification

Status: implemented (build order steps 1 to 9, plus the Multigrain of section 10); see "Differences from the agreed design" at the end. Vocabulary is defined in the [glossary](../GLOSSARY.md); rationale for hard-to-reverse choices is in the decision records ([ADR 0001](adr/0001-postgres-only.md) onward).

## 1. Goals

A standard query pattern for CRUD applications, built mostly by composing `Ecto.Query`s:

- Skip joins for unused filters and unneeded **Attributes**.
- Stacked **Filters**.
- Keyset pagination that behaves with sorting.
- Total count returned with the results.
- **Facets** for data-driven filter UIs, in the context of the current **Request**.

Non-goals (v1): non-Postgres databases, Phoenix/LiveView helpers, cursor signing, faceted narrowing of facets beyond the disjunctive rule, count estimates.

## 2. Package

- OTP app `:loaf`, namespace `Loaf`.
- Elixir 1.15+, `ecto` / `ecto_sql` 3.12+. `postgrex` is a dev/test dependency only. Phoenix-agnostic.
- Tests: real Postgres (16) via Ecto sandbox; CI uses a Postgres service container.
- `repo` is set in the Table's `use` options and overridable per call.

## 3. Modules and behaviours

Each has a `use` macro to minimise boilerplate.

### 3.1 Grain: `use Loaf.Grain`

- `base_query(context) :: Ecto.Query.t()`: any queryable, possibly pre-scoped (tenant, soft-delete). Bound with the named binding `:grain`.
- `key/0`: field(s) uniquely identifying a row; must be unique and non-null within the grain.
- Declares which grain fields are **Attributes** (name, `sortable`, `selectable`).

### 3.2 Attribute Provider: `use Loaf.AttributeProvider`

- `join_key/0`: the column joined to the grain key.
- `query(context)`: a query that yields at most one row per key ([ADR 0002](adr/0002-providers-unique-per-grain-key.md)). The library wraps it as a subquery with the provider's own binding.
- Declares attributes by name with flags `sortable: boolean`, `selectable: boolean`.
- Test-time assertion helper checks uniqueness per key.

### 3.3 Filter: `use Loaf.Filter`

- Required: `apply(query, value, context) :: Ecto.Query.t()`. May implement its predicate as a direct `where`, a `grain.key in (subquery)`, or a correlated `exists` subquery.
- Optional: `cast(raw) :: {:ok, value} | {:error, term}` (used by params parsing).
- Optional: `facets(base_query, opts, context) :: Ecto.Query.t()` returning a query that selects `%{value:, label:, count:}`. `Loaf.Facets.group_count(base, field)` helps the common case.
- Declares which **Attribute Providers** it needs joined, if any.
- Built-ins: `DateRange`, `NumericRange`, `Ilike`, and set membership (`InSet`, with facets).

### 3.4 Table: `use Loaf.Table`

```elixir
defmodule MyApp.OrderTable do
  use Loaf.Table,
    grain: MyApp.Tables.Orders,
    repo: MyApp.Repo,
    attributes: [MyApp.Tables.CustomerName, MyApp.Tables.OrderTotals],
    filters: [
      status: MyApp.Filters.Status,
      created: {Loaf.Filters.DateRange, field: :inserted_at},
      customer: Loaf.Filters.Ilike
    ]
end
```

Generates `run/2`, `facets/3`, and introspection functions. Compile-time errors for: duplicate attribute names across providers, unknown filter modules, or a grain with no key. Filters are `name: Module` or `name: {Module, opts}`.

## 4. Request

```elixir
%Loaf.Request{
  select: [:name, :total_spend],
  filters: %{status: ["open"], created: {~D[2026-01-01], ~D[2026-03-31]}},
  sort: [{:total_spend, :desc}],
  page_size: 25,
  cursor: nil,            # {:after, token} | {:before, token} | nil
  facet_opts: %{customer: %{search: "acm", limit: 20}},
  count: :exact           # :exact | :none
}
```

The core consumes this typed struct. `Loaf.Request.from_params/2` builds one from string-keyed params using each filter's `cast/1`; it is a convenience layer, not required.

## 5. Query construction

1. Start from `grain.base_query(context)`.
2. Determine the needed providers: those referenced by selected attributes, sort keys, and active filters. Join only those (reference counted, shared between uses).
3. Apply each active filter's `apply/3` in order; filters are AND-ed.
4. **Count query**: filtered query without select/sort-only joins, `count(*)`. Built by the same function that builds the page's filtering ([ADR 0004](adr/0004-separate-count-query-shared-builder.md)). Skipped when `count: :none`.
5. **Page query**: selected attributes plus the grain key, ordered by the sort spec followed by the grain key ([ADR 0003](adr/0003-keyset-or-expansion-with-grain-key-tiebreak.md)), limited to `page_size + 1` to detect `has_more`.

## 6. Sorting and cursors

- Sort keys must be attributes flagged `sortable`. Mixed asc/desc allowed.
- Nulls sort last in both directions.
- The final implicit tiebreaker is the grain key, ascending.
- The keyset predicate is an expanded `OR`/`AND` chain with null-aware comparisons, all values bound as parameters.
- Cursor: opaque, unsigned base64 token of the boundary row's sort values plus a hash of the sort spec. A token whose hash does not match the current sort returns `{:error, :invalid_cursor}`. Column names never come from the token.
- Forward (`after`) and backward (`before`) paging both supported; backward queries reverse the order, then restore it.
- The predicate also carries a redundant range bound on the first sort column so an index on it applies: always when paging backward, and when paging forward over an attribute declared `nullable: false` (default `true`).

## 7. Page

```elixir
%Loaf.Page{
  rows: [%{id: 1, name: "...", total_spend: 10}],
  total: 123,            # nil when count: :none
  next_cursor: token | nil,
  prev_cursor: token | nil,
  has_more: boolean
}
```

Rows are plain maps keyed by **Attribute** name and always include the grain key. `run/2` returns `{:ok, %Page{}} | {:error, reason}`.

## 8. Facets

`MyApp.OrderTable.facets(request, context, names \\ :all)` returns:

```elixir
%{status: %{options: [%{value: "open", label: "Open", count: 12}], truncated: false}}
```

- For filter F, the base query is the **Request** minus F's own value, with every other filter and the grain's context scoping applied, and only the joins those need. Sort, pagination and select are ignored ([ADR 0005](adr/0005-facets-exclude-own-filter.md)).
- The filter's `facets/3` receives that base query, the per-facet `opts` from `request.facet_opts[name]`, and the context, and returns a query selecting `%{value, label, count}`.
- The library enforces a default `limit` of 100 (overridable via opts) and sets `truncated: true` when it was hit. `search` is an opaque option the filter interprets.
- `:all` runs all filters that implement `facets/3`, skipping the rest. Naming a filter without facets explicitly returns an error. Each facet is a separate query.
- A lookup-table facet may left-join its options to the base query's grain keys to show zero-count choices.

## 9. Errors

Unknown attribute, unsortable sort key, unknown filter name, invalid filter value (via `cast/1`) and invalid cursor each return a tagged error tuple naming the offender. Nothing raises for bad caller input.

## 10. Multigrain

A **Multigrain** (`Loaf.Multigrain`) combines several Tables, its **Members**, into one sorted list, for rows of different grains such as a timeline (ADRs [0006](adr/0006-multigrain-is-a-union-of-independent-branches.md), [0007](adr/0007-grains-declare-their-key-type.md)).

```elixir
defmodule MyApp.Timeline do
  use Loaf.Multigrain,
    repo: MyApp.Repo,
    members: [orders: MyApp.OrderTable, refunds: {MyApp.RefundTable, label: "Money back"}],
    attributes: [:status, :placed_on],
    filters: [:status, :placed],
    sort: [placed_on: :desc]
end
```

- It takes and returns the same `Loaf.Request` and `Loaf.Page` as a Table, through `run/3`, `facets/4` and `Loaf.Request.from_params/3`.
- **Shared attributes and filters** are declared by name, and every Member must have each (compile-time check). There is no renaming: alias a column inside the Member. An Attribute is selectable or sortable only if it is in every Member. The request's value for a shared Filter goes to each Member's own filter module, so the module and field behind a name can differ. Casting from params uses the first Member's filter.
- **Detail Attributes** need no declaration: every selectable Attribute of a Member that is not in `attributes:`. They are selected by name in `select` and returned under the row's `:details` key, which a row has only if one of its Member's is selected. They cannot be sorted or filtered by, are not part of the union, and are read after the page is chosen, in one query per Member on it over just its keys ([ADR 0008](adr/0008-multigrain-detail-attributes-are-read-after-the-union.md)). A Member attribute named like the Type Attribute, and a shared attribute named `details`, are compile errors.
- **Sort** is required and is the default order, restricted to shared sortable Attributes (or the Type Attribute). A request's `sort` replaces it under the same rule.
- **Ids** are `{tag, key}` with the key in its native type, from the Grain's `key_type:`. Rows carry no other key. Ties on every sort column break by Member order, then the Member's own key order (the union carries one typed key column per distinct `key_type`).
- **Type Attribute** (default `:type`, `type_attribute:` to rename): an Attribute whose value is the row's tag, sortable by Member order, with a Filter of the same name over a list of tags. Members not listed are not queried. `facets/4` offers only that Filter: every Member in order with its label and its count under the other filters, zero included.
- **Execution** is a `UNION ALL` of one branch per Member, each applying the keyset predicate and `page_size + 1` limit itself, re-ordered and limited once. The total is the sum of per-Member counts from one `UNION ALL`. One `context` and one `repo` serve every Member.
- Types of shared Attributes must unite in Postgres; Loaf does not cast.
- Out of scope: nested Multigrains, facets other than the type, renaming or mapping attributes, per-Member context.

## 11. Build order

1. Toolchain, Mix project, Postgres service in CI, test repo and fixtures.
2. Grain + Table skeleton: `run/2` with no filters, key-ordered paging.
3. Attribute providers with lazy joins, selects and sorting.
4. Keyset cursors: single key, then multi-key, mixed directions, nulls, backward.
5. Count query.
6. Filters: the behaviour, built-ins, stacking, lazy joins for filters.
7. Facets: base-query construction, `group_count`, limits and truncation.
8. `from_params/2`.
9. Compile-time validation, docs.

## 12. Differences from the agreed design

Where the implementation made a choice the sections above leave open, or departs from them:

- **Filter callbacks take the declared options.** `apply(query, value, opts, context)`, `cast(raw, opts)` and `facets(query, opts, facet_opts, context)`. The sketches in §3.3 had no `opts`, but built-ins such as `DateRange` need their `field:`. `providers/1`, `validate/2` and `validate_opts/1` are additional optional callbacks (`validate/2` lets a Table reject a bad typed value without raising; `validate_opts/1` makes bad declared options a compile error).
- **Built-in filters name their field** with a required `field:` and an optional `provider:` for an attribute that lives on an Attribute Provider. A filter is active when its Request value is not `nil`; `InSet` with `[]` and `Ilike` with `""` restrict nothing.
- **`facets/4` returns `{:ok, facets} | {:error, reason}`**, not the bare map, to match `run/3` and §9. It also takes a fourth `opts` argument for `repo:`.
- **Cursors cover every sort column** and carry a hash of the sort spec, as §6 says, built over an effective sort that ends in the grain key unless the sort already contains it.
- **A grain's own `select` and `order_by` are discarded**: the selected attributes and the order come from the Request.
- **Only single-field grain keys** are supported.
- **`from_params/3`** fixes the params format: `sort` is `name:asc|desc`, the cursor is `after` / `before`, and `page_size` is capped by `max_page_size` (default 100). The core `run/3` has no cap.
- **Attributes default to `sortable: false`, `selectable: true`.**
- **Compile-time checks** run in an `@after_compile` hook on the Table, so the modules it refers to must be compiled before it (in one file, define the Grain, providers and filters first).

