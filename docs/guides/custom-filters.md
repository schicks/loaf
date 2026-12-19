# Custom filters

When the built-in filters don't fit, write your own. A filter is a module that adds a predicate to the grain's query, using the `:grain` binding to reach the row it filters.

```elixir
defmodule MyApp.Filters.HasItems do
  use Loaf.Filter

  import Ecto.Query

  @impl true
  def apply(query, true, _opts, _context), do: where(query, [], exists(subquery(items())))
  def apply(query, false, _opts, _context), do: where(query, [], not exists(subquery(items())))

  defp items,
    do: from(i in MyApp.OrderItem, where: i.order_id == parent_as(:grain).id, select: 1)
end
```

A filter may declare `providers/1` (to have providers joined for it), `validate/2`, `cast/2` and `facets/4`. See `Loaf.Filter` and `Loaf.Facets`.
