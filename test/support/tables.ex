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
    attributes: [QueryTables.Test.OrderTotals, QueryTables.Test.OrderCustomer]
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
