defmodule QueryTables.Test.OrdersGrain do
  @moduledoc false
  use QueryTables.Grain,
    key: :id,
    attributes: [:status, placed_on: [sortable: true], customer_id: [selectable: false]]

  import Ecto.Query

  alias QueryTables.Test.Order

  # `context` scopes the grain, like a tenant or current user would.
  @impl true
  def base_query(%{customer_id: customer_id}),
    do: from(o in Order, as: :grain, where: o.customer_id == ^customer_id)

  def base_query(_context), do: from(o in Order, as: :grain)
end

defmodule QueryTables.Test.OrdersTable do
  @moduledoc false
  use QueryTables.Table,
    grain: QueryTables.Test.OrdersGrain,
    repo: QueryTables.Test.Repo,
    attributes: [QueryTables.Test.OrderTotals, QueryTables.Test.OrderCustomer],
    filters: [
      status: {QueryTables.Filters.InSet, field: :status},
      placed: {QueryTables.Filters.DateRange, field: :placed_on},
      total:
        {QueryTables.Filters.NumericRange,
         field: :total_cents, provider: QueryTables.Test.OrderTotals},
      customer:
        {QueryTables.Filters.Ilike,
         field: :customer_name, provider: QueryTables.Test.OrderCustomer},
      region:
        {QueryTables.Filters.InSet,
         field: :customer_region, provider: QueryTables.Test.OrderCustomer},
      customer_ids: {QueryTables.Filters.InSet, field: :customer_id, type: :integer},
      customer_id: QueryTables.Test.CustomerId,
      customer_choice: QueryTables.Test.CustomerChoice,
      has_items: QueryTables.Test.HasItems,
      min_items: QueryTables.Test.MinItems
    ]
end

defmodule QueryTables.Test.CustomersGrain do
  @moduledoc false
  # A string key, to check that cursors are not integer-specific.
  use QueryTables.Grain, key: :email, attributes: [:name, :region]

  import Ecto.Query

  @impl true
  def base_query(_context), do: from(c in QueryTables.Test.Customer, as: :grain)
end

defmodule QueryTables.Test.CustomersTable do
  @moduledoc false
  use QueryTables.Table, grain: QueryTables.Test.CustomersGrain, repo: QueryTables.Test.Repo
end

defmodule QueryTables.Test.OrderTotals do
  @moduledoc false
  # Pre-aggregates the one-to-many items down to one row per order (ADR 0002).
  use QueryTables.AttributeProvider,
    join_key: :order_id,
    attributes: [total_cents: [sortable: true], item_count: [sortable: true]]

  import Ecto.Query

  @impl true
  def query(_context) do
    from i in QueryTables.Test.OrderItem,
      group_by: i.order_id,
      select: %{
        order_id: i.order_id,
        total_cents: type(sum(i.quantity * i.unit_price_cents), :integer),
        item_count: count(i.id)
      }
  end
end

defmodule QueryTables.Test.OrderCustomer do
  @moduledoc false
  use QueryTables.AttributeProvider,
    join_key: :order_id,
    binding: :cust,
    attributes: [:customer_name, customer_region: [sortable: true]]

  import Ecto.Query

  @impl true
  def query(_context) do
    from o in QueryTables.Test.Order,
      join: c in QueryTables.Test.Customer,
      on: c.id == o.customer_id,
      select: %{order_id: o.id, customer_name: c.name, customer_region: c.region}
  end
end

defmodule QueryTables.Test.FannedOutItems do
  @moduledoc false
  # Deliberately violates ADR 0002: one row per item, not per order.
  use QueryTables.AttributeProvider,
    join_key: :order_id,
    attributes: [sku: [sortable: true]]

  import Ecto.Query

  @impl true
  def query(_context),
    do: from(i in QueryTables.Test.OrderItem, select: %{order_id: i.order_id, sku: i.sku})
end

defmodule QueryTables.Test.OrderedOrdersGrain do
  @moduledoc false
  # A base query that sorts and selects on its own; both must be discarded.
  use QueryTables.Grain, key: :id, attributes: [:status]

  import Ecto.Query

  @impl true
  def base_query(_context),
    do: from(o in QueryTables.Test.Order, as: :grain, order_by: [desc: o.id], select: o.status)
end

defmodule QueryTables.Test.OrderedOrdersTable do
  @moduledoc false
  use QueryTables.Table,
    grain: QueryTables.Test.OrderedOrdersGrain,
    repo: QueryTables.Test.Repo
end

defmodule QueryTables.Test.HasItems do
  @moduledoc false
  # A custom filter written as a correlated `exists`, with no provider join.
  use QueryTables.Filter

  import Ecto.Query

  @impl true
  def validate(value, _opts) when is_boolean(value), do: :ok
  def validate(_value, _opts), do: {:error, :expected_a_boolean}

  @impl true
  def apply(query, true, _opts, _context), do: where(query, [], exists(subquery(items())))
  def apply(query, false, _opts, _context), do: where(query, [], not exists(subquery(items())))

  defp items,
    do:
      from(i in QueryTables.Test.OrderItem, where: i.order_id == parent_as(:grain).id, select: 1)
end

defmodule QueryTables.Test.MinItems do
  @moduledoc false
  # A custom filter that declares the provider it needs joined.
  use QueryTables.Filter

  import Ecto.Query

  @impl true
  def providers(_opts), do: [QueryTables.Test.OrderTotals]

  @impl true
  def apply(query, min, _opts, _context),
    do: where(query, [order_totals: t], t.item_count >= ^min)
end

defmodule QueryTables.Test.CustomerId do
  @moduledoc false
  # Facets labelled by joining the customers table, so only customers with orders appear.
  use QueryTables.Filter

  import Ecto.Query

  @impl true
  def apply(query, ids, _opts, _context), do: where(query, [grain: g], g.customer_id in ^ids)

  @impl true
  def facets(query, _opts, _facet_opts, _context) do
    from [grain: g] in query,
      join: c in QueryTables.Test.Customer,
      on: c.id == g.customer_id,
      group_by: [g.customer_id, c.name],
      order_by: [desc: count(g.id), asc: c.name],
      select: %{value: g.customer_id, label: c.name, count: count(g.id)}
  end
end

defmodule QueryTables.Test.CustomerChoice do
  @moduledoc false
  # A lookup-table facet: left-joins every customer to the base query's grain keys
  # so that choices with no matching rows still show, with a zero count.
  use QueryTables.Filter

  import Ecto.Query

  @impl true
  def apply(query, ids, _opts, _context), do: where(query, [grain: g], g.customer_id in ^ids)

  @impl true
  def facets(query, _opts, _facet_opts, _context) do
    rows = from([grain: g] in query, select: %{customer_id: g.customer_id})

    from c in QueryTables.Test.Customer,
      left_join: r in subquery(rows),
      on: r.customer_id == c.id,
      group_by: [c.id, c.name],
      order_by: [desc: count(r.customer_id), asc: c.name],
      select: %{value: c.id, label: c.name, count: count(r.customer_id)}
  end
end
