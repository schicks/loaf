# Defining a table

A **Table** is the dough: a **Grain** (the universe of rows), optional **Attribute Providers** (extra columns) and **Filters**, mixed into one API. Once it's defined, [running requests](running-requests.md) is the baking. Words like Grain and Provider are defined in the [glossary](../../GLOSSARY.md).

```elixir
# The universe of rows. `context` scopes it (tenant, current user, soft-delete...).
defmodule MyApp.Tables.Orders do
  use Loaf.Grain,
    key: :id,
    attributes: [:status, placed_on: [sortable: true]]

  import Ecto.Query

  @impl true
  def base_query(%{tenant_id: tenant_id}),
    do: from(o in MyApp.Order, as: :grain, where: o.tenant_id == ^tenant_id)
end

# Extra columns, left-joined only when a request needs them. One row per grain key!
defmodule MyApp.Tables.OrderTotals do
  use Loaf.AttributeProvider,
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
  use Loaf.Table,
    grain: MyApp.Tables.Orders,
    repo: MyApp.Repo,
    attributes: [MyApp.Tables.OrderTotals],
    filters: [
      status: {Loaf.Filters.InSet, field: :status},
      placed: {Loaf.Filters.DateRange, field: :placed_on},
      total: {Loaf.Filters.NumericRange, field: :total_cents, provider: MyApp.Tables.OrderTotals}
    ]
end
```

Each piece does one job:

- The **Grain** names the key and the attributes of the base rows. `base_query/1` receives your context, so tenant scoping and soft-deletes live in one place. Its binding must be named `:grain`.
- An **Attribute Provider** is a subquery joined on `join_key`. It is left-joined only when a selected attribute, a sort key or an active filter needs it, and once each.
- **Filters** are named by the Table. Built-ins are `Loaf.Filters.InSet`, `Loaf.Filters.Ilike`, `Loaf.Filters.DateRange` and `Loaf.Filters.NumericRange`; to filter on a provider's column, pass `provider:`. To write your own, see [custom filters](custom-filters.md).

## Testing providers

An Attribute Provider must yield at most one row per grain key ([ADR 0002](../adr/0002-providers-unique-per-grain-key.md)). The library does not de-duplicate, so check your providers against realistic data in a test:

```elixir
Loaf.AttributeProvider.assert_unique_per_key!(MyApp.Tables.OrderTotals, MyApp.Repo)
```

Indexes matter once the table is large: see [Database best practices](../db-best-practices.md).
