# Running requests

A `Loaf.Request` says what you want: which attributes, which filters, what order, how many rows. `run/3` plates it up as a `Loaf.Page`. This guide assumes the `MyApp.OrderTable` from [defining a table](defining-a-table.md).

```elixir
request = %Loaf.Request{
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

## Facets

```elixir
{:ok, facets} = MyApp.OrderTable.facets(request, %{tenant_id: 42}, [:status])

facets.status
#=> %{options: [%{value: "open", label: "open", count: 12}, ...], truncated: false}
```

Each facet counts rows under every *other* active filter but not its own, so choosing a value never hides the alternatives. Select, sort and paging are ignored. Per-facet options go in `request.facet_opts`, for example `%{status: %{limit: 20, search: "sh"}}`.

## From params

```elixir
{:ok, request} = Loaf.Request.from_params(MyApp.OrderTable, params)
```

Takes string-keyed params (`"select"`, `"sort"` as `"total_cents:desc"`, `"filters"`, `"page_size"`, `"after"` / `"before"`, `"count"`, `"facet_opts"`), matches names against the Table's declarations without creating atoms, and casts filter values with each filter's `cast/2`. See `Loaf.Request.from_params/3`.
