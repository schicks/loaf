# Query Tables: specification

Status: agreed design, no code yet. Vocabulary is defined in `GLOSSARY.md`; rationale for hard-to-reverse choices is in `docs/adr/`.

## 1. Goals

A standard query pattern for CRUD applications, built mostly by composing `Ecto.Query`s:

- Skip joins for unused filters and unneeded **Attributes**.
- Stacked **Filters**.
- Keyset pagination that behaves with sorting.
- Total count returned with the results.
- **Facets** for data-driven filter UIs, in the context of the current **Request**.

Non-goals (v1): non-Postgres databases, Phoenix/LiveView helpers, cursor signing, faceted narrowing of facets beyond the disjunctive rule, count estimates.

## 2. Package

- OTP app `:query_tables`, namespace `QueryTables`.
- Elixir 1.15+, `ecto` / `ecto_sql` 3.12+. `postgrex` is a dev/test dependency only. Phoenix-agnostic.
- Tests: real Postgres (16) via Ecto sandbox; CI uses a Postgres service container.
- `repo` is set in the Table's `use` options and overridable per call.

## 3. Modules and behaviours

Each has a `use` macro to minimise boilerplate.

### 3.1 Grain: `use QueryTables.Grain`

- `base_query(context) :: Ecto.Query.t()`: any queryable, possibly pre-scoped (tenant, soft-delete). Bound with the named binding `:grain`.
- `key/0`: field(s) uniquely identifying a row; must be unique and non-null within the grain.
- Declares which grain fields are **Attributes** (name, `sortable`, `selectable`).

### 3.2 Attribute Provider: `use QueryTables.AttributeProvider`

- `join_key/0`: the column joined to the grain key.
- `query(context)`: a query that yields at most one row per key (ADR 0002). The library wraps it as a subquery with the provider's own binding.
- Declares attributes by name with flags `sortable: boolean`, `selectable: boolean`.
- Test-time assertion helper checks uniqueness per key.

### 3.3 Filter: `use QueryTables.Filter`

- Required: `apply(query, value, context) :: Ecto.Query.t()`. May implement its predicate as a direct `where`, a `grain.key in (subquery)`, or a correlated `exists` subquery.
- Optional: `cast(raw) :: {:ok, value} | {:error, term}` (used by params parsing).
- Optional: `facets(base_query, opts, context) :: Ecto.Query.t()` returning a query that selects `%{value:, label:, count:}`. `QueryTables.Facets.group_count(base, field)` helps the common case.
- Declares which **Attribute Providers** it needs joined, if any.
- Built-ins: `DateRange`, `NumericRange`, `Ilike`, and set membership (`InSet`, with facets).

### 3.4 Table: `use QueryTables.Table`

```elixir
defmodule MyApp.OrderTable do
  use QueryTables.Table,
    grain: MyApp.Tables.Orders,
    repo: MyApp.Repo,
    attributes: [MyApp.Tables.CustomerName, MyApp.Tables.OrderTotals],
    filters: [
      status: MyApp.Filters.Status,
      created: {QueryTables.Filters.DateRange, field: :inserted_at},
      customer: QueryTables.Filters.Ilike
    ]
end
```

Generates `run/2`, `facets/3`, and introspection functions. Compile-time errors for: duplicate attribute names across providers, unknown filter modules, or a grain with no key. Filters are `name: Module` or `name: {Module, opts}`.

## 4. Request

```elixir
%QueryTables.Request{
  select: [:name, :total_spend],
  filters: %{status: ["open"], created: {~D[2026-01-01], ~D[2026-03-31]}},
  sort: [{:total_spend, :desc}],
  page_size: 25,
  cursor: nil,            # {:after, token} | {:before, token} | nil
  facet_opts: %{customer: %{search: "acm", limit: 20}},
  count: :exact           # :exact | :none
}
```

The core consumes this typed struct. `QueryTables.Request.from_params/2` builds one from string-keyed params using each filter's `cast/1`; it is a convenience layer, not required.

## 5. Query construction

1. Start from `grain.base_query(context)`.
2. Determine the needed providers: those referenced by selected attributes, sort keys, and active filters. Join only those (reference counted, shared between uses).
3. Apply each active filter's `apply/3` in order; filters are AND-ed.
4. **Count query**: filtered query without select/sort-only joins, `count(*)`. Built by the same function that builds the page's filtering (ADR 0004). Skipped when `count: :none`.
5. **Page query**: selected attributes plus the grain key, ordered by the sort spec followed by the grain key (ADR 0003), limited to `page_size + 1` to detect `has_more`.

## 6. Sorting and cursors

- Sort keys must be attributes flagged `sortable`. Mixed asc/desc allowed.
- Nulls sort last in both directions.
- The final implicit tiebreaker is the grain key, ascending.
- The keyset predicate is an expanded `OR`/`AND` chain with null-aware comparisons, all values bound as parameters.
- Cursor: opaque, unsigned base64 token of the boundary row's sort values plus a hash of the sort spec. A token whose hash does not match the current sort returns `{:error, :invalid_cursor}`. Column names never come from the token.
- Forward (`after`) and backward (`before`) paging both supported; backward queries reverse the order, then restore it.

## 7. Page

```elixir
%QueryTables.Page{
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

- For filter F, the base query is the **Request** minus F's own value, with every other filter and the grain's context scoping applied, and only the joins those need. Sort, pagination and select are ignored (ADR 0005).
- The filter's `facets/3` receives that base query, the per-facet `opts` from `request.facet_opts[name]`, and the context, and returns a query selecting `%{value, label, count}`.
- The library enforces a default `limit` of 100 (overridable via opts) and sets `truncated: true` when it was hit. `search` is an opaque option the filter interprets.
- `:all` runs all filters that implement `facets/3`, skipping the rest. Naming a filter without facets explicitly returns an error. Each facet is a separate query.
- A lookup-table facet may left-join its options to the base query's grain keys to show zero-count choices.

## 9. Errors

Unknown attribute, unsortable sort key, unknown filter name, invalid filter value (via `cast/1`) and invalid cursor each return a tagged error tuple naming the offender. Nothing raises for bad caller input.

## 10. Build order

1. Toolchain, Mix project, Postgres service in CI, test repo and fixtures.
2. Grain + Table skeleton: `run/2` with no filters, key-ordered paging.
3. Attribute providers with lazy joins, selects and sorting.
4. Keyset cursors: single key, then multi-key, mixed directions, nulls, backward.
5. Count query.
6. Filters: the behaviour, built-ins, stacking, lazy joins for filters.
7. Facets: base-query construction, `group_count`, limits and truncation.
8. `from_params/2`.
9. Compile-time validation, docs.
