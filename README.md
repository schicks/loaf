# query-tables

An Elixir library for a standard query pattern on CRUD applications: a **Table** assembles a universe of rows (the **Grain**), optional extra columns (**Attribute Providers**) and stackable **Filters** into one API that returns a **Page** with keyset pagination, a total count and **Facets** for filter UIs. It is built by composing `Ecto.Query`s and targets Postgres only.

Vocabulary is in [`GLOSSARY.md`](GLOSSARY.md), the design in [`docs/spec.md`](docs/spec.md) and the reasoning behind the hard-to-reverse choices in the ADRs under `docs/adr/`.

## Installation

Add it to your `mix.exs` dependencies:

```elixir
{:query_tables, "~> 0.1.0"}
```

To track unreleased changes instead, depend on the repository: `{:query_tables, github: "schicks/query-tables"}`.

Requires Elixir 1.15+, `ecto` / `ecto_sql` 3.12+ and a Postgres repo.

## A Table

```elixir
# The universe of rows. `context` scopes it (tenant, current user, soft-delete...).
defmodule MyApp.Tables.Orders do
  use QueryTables.Grain,
    key: :id,
    attributes: [:status, placed_on: [sortable: true]]

  import Ecto.Query

  @impl true
  def base_query(%{tenant_id: tenant_id}),
    do: from(o in MyApp.Order, as: :grain, where: o.tenant_id == ^tenant_id)
end

# Extra columns, left-joined only when a request needs them. One row per grain key!
defmodule MyApp.Tables.OrderTotals do
  use QueryTables.AttributeProvider,
    join_key: :order_id,
    attributes: [total_cents: [sortable: true], item_count: [sortable: true]]

  import Ecto.Query

  @impl true
  def query(_context) do
    from i in MyApp.OrderItem,
      group_by: i.order_id,
      select: %{
        order_id: i.order_id,
        total_cents: type(sum(i.quantity * i.unit_price_cents), :integer),
        item_count: count(i.id)
      }
  end
end

defmodule MyApp.OrderTable do
  use QueryTables.Table,
    grain: MyApp.Tables.Orders,
    repo: MyApp.Repo,
    attributes: [MyApp.Tables.OrderTotals],
    filters: [
      status: {QueryTables.Filters.InSet, field: :status},
      placed: {QueryTables.Filters.DateRange, field: :placed_on},
      total: {QueryTables.Filters.NumericRange, field: :total_cents, provider: MyApp.Tables.OrderTotals}
    ]
end
```

### Running a request

```elixir
request = %QueryTables.Request{
  select: [:status, :total_cents],
  filters: %{status: ["open"], placed: {~D[2026-01-01], nil}},
  sort: [{:total_cents, :desc}],
  page_size: 25
}

{:ok, page} = MyApp.OrderTable.run(request, %{tenant_id: 42})

page.rows         #=> [%{id: 7, status: "open", total_cents: 12_500}, ...]
page.total        #=> 130 (rows matching the filters, not just this page)
page.has_more     #=> true
page.next_cursor  #=> an opaque token

{:ok, page2} = MyApp.OrderTable.run(%{request | cursor: {:after, page.next_cursor}}, ctx)
{:ok, back}  = MyApp.OrderTable.run(%{request | cursor: {:before, page2.prev_cursor}}, ctx)
```

- Rows are plain maps keyed by attribute name and always include the grain key.
- Providers are joined only when a selected attribute, a sort key or an active filter needs them, and once each. The count query never carries joins that only selecting or sorting needs.
- Paging is by keyset over the sort plus the grain key as a tiebreaker, with nulls last in both directions. A cursor is valid only for the sort it was issued for.
- `count: :none` skips the total. `run/3` takes `repo:` in its options to override the Table's repo.
- Bad caller input returns a tagged error naming the offender, such as `{:error, {:unknown_attribute, :nope}}`, and never raises.

### Facets

```elixir
{:ok, facets} = MyApp.OrderTable.facets(request, %{tenant_id: 42}, [:status])

facets.status
#=> %{options: [%{value: "open", label: "open", count: 12}, ...], truncated: false}
```

Each facet counts rows under every *other* active filter but not its own, so choosing a value never hides the alternatives. Select, sort and paging are ignored. Per-facet options go in `request.facet_opts`, for example `%{status: %{limit: 20, search: "sh"}}`.

### From params

```elixir
{:ok, request} = QueryTables.Request.from_params(MyApp.OrderTable, params)
```

Takes string-keyed params (`"select"`, `"sort"` as `"total_cents:desc"`, `"filters"`, `"page_size"`, `"after"` / `"before"`, `"count"`, `"facet_opts"`), matches names against the Table's declarations without creating atoms, and casts filter values with each filter's `cast/2`. See `QueryTables.Request.from_params/3`.

### Writing your own filter

```elixir
defmodule MyApp.Filters.HasItems do
  use QueryTables.Filter

  import Ecto.Query

  @impl true
  def apply(query, true, _opts, _context), do: where(query, [], exists(subquery(items())))
  def apply(query, false, _opts, _context), do: where(query, [], not exists(subquery(items())))

  defp items,
    do: from(i in MyApp.OrderItem, where: i.order_id == parent_as(:grain).id, select: 1)
end
```

A filter may declare `providers/1` (to have providers joined for it), `validate/2`, `cast/2` and `facets/4`. See `QueryTables.Filter` and `QueryTables.Facets`.

### Testing providers

An Attribute Provider must yield at most one row per grain key (ADR 0002). The library does not de-duplicate, so check your providers against realistic data in a test:

```elixir
QueryTables.AttributeProvider.assert_unique_per_key!(MyApp.Tables.OrderTotals, MyApp.Repo)
```

## Development setup

```sh
curl https://mise.run | sh   # once
scripts/bootstrap.sh         # or: mise run setup
mise run test                # starts local Postgres, runs mix test
mix docs                     # builds the docs into doc/
```

`mise.toml` pins Erlang/Elixir; `scripts/postgres.sh` installs and runs a throwaway Postgres 16 (user/password `postgres`). CI runs format check, compile with warnings as errors and the tests against a Postgres 16 service. Maintainers: releases are cut from a GitHub release, see [`docs/releasing.md`](docs/releasing.md).
