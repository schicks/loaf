defmodule Mesa.Test.OrdersGrain do
  @moduledoc false
  use Mesa.Grain,
    key: :id,
    attributes: [:status, placed_on: [sortable: true], customer_id: [selectable: false]]

  import Ecto.Query

  alias Mesa.Test.Order

  # `context` scopes the grain, like a tenant or current user would.
  @impl true
  def base_query(%{customer_id: customer_id}),
    do: from(o in Order, as: :grain, where: o.customer_id == ^customer_id)

  def base_query(_context), do: from(o in Order, as: :grain)
end

defmodule Mesa.Test.CustomersGrain do
  @moduledoc false
  # A string key, to check that cursors are not integer-specific.
  use Mesa.Grain, key: :email, attributes: [:name, :region]

  import Ecto.Query

  @impl true
  def base_query(_context), do: from(c in Mesa.Test.Customer, as: :grain)
end

defmodule Mesa.Test.OrderTotals do
  @moduledoc false
  # Pre-aggregates the one-to-many items down to one row per order (ADR 0002).
  use Mesa.AttributeProvider,
    join_key: :order_id,
    attributes: [total_cents: [sortable: true], item_count: [sortable: true]]

  import Ecto.Query

  @impl true
  def query(_context) do
    from i in Mesa.Test.OrderItem,
      group_by: i.order_id,
      select: %{
        order_id: i.order_id,
        total_cents: type(sum(i.quantity * i.unit_price_cents), :integer),
        item_count: count(i.id)
      }
  end
end

defmodule Mesa.Test.OrderCustomer do
  @moduledoc false
  use Mesa.AttributeProvider,
    join_key: :order_id,
    binding: :cust,
    attributes: [:customer_name, customer_region: [sortable: true]]

  import Ecto.Query

  @impl true
  def query(_context) do
    from o in Mesa.Test.Order,
      join: c in Mesa.Test.Customer,
      on: c.id == o.customer_id,
      select: %{order_id: o.id, customer_name: c.name, customer_region: c.region}
  end
end

defmodule Mesa.Test.FannedOutItems do
  @moduledoc false
  # Deliberately violates ADR 0002: one row per item, not per order.
  use Mesa.AttributeProvider,
    join_key: :order_id,
    attributes: [sku: [sortable: true]]

  import Ecto.Query

  @impl true
  def query(_context),
    do: from(i in Mesa.Test.OrderItem, select: %{order_id: i.order_id, sku: i.sku})
end

defmodule Mesa.Test.OrderedOrdersGrain do
  @moduledoc false
  # A base query that sorts and selects on its own; both must be discarded.
  use Mesa.Grain, key: :id, attributes: [:status]

  import Ecto.Query

  @impl true
  def base_query(_context),
    do: from(o in Mesa.Test.Order, as: :grain, order_by: [desc: o.id], select: o.status)
end

defmodule Mesa.Test.HasItems do
  @moduledoc false
  # A custom filter written as a correlated `exists`, with no provider join.
  use Mesa.Filter

  import Ecto.Query

  @impl true
  def validate(value, _opts) when is_boolean(value), do: :ok
  def validate(_value, _opts), do: {:error, :expected_a_boolean}

  @impl true
  def apply(query, true, _opts, _context), do: where(query, [], exists(subquery(items())))
  def apply(query, false, _opts, _context), do: where(query, [], not exists(subquery(items())))

  defp items,
    do: from(i in Mesa.Test.OrderItem, where: i.order_id == parent_as(:grain).id, select: 1)
end

defmodule Mesa.Test.MinItems do
  @moduledoc false
  # A custom filter that declares the provider it needs joined.
  use Mesa.Filter

  import Ecto.Query

  @impl true
  def providers(_opts), do: [Mesa.Test.OrderTotals]

  @impl true
  def apply(query, min, _opts, _context),
    do: where(query, [order_totals: t], t.item_count >= ^min)
end

defmodule Mesa.Test.CustomerId do
  @moduledoc false
  # Facets labelled by joining the customers table, so only customers with orders appear.
  use Mesa.Filter

  import Ecto.Query

  @impl true
  def apply(query, ids, _opts, _context), do: where(query, [grain: g], g.customer_id in ^ids)

  @impl true
  def facets(query, _opts, _facet_opts, _context) do
    from [grain: g] in query,
      join: c in Mesa.Test.Customer,
      on: c.id == g.customer_id,
      group_by: [g.customer_id, c.name],
      order_by: [desc: count(g.id), asc: c.name],
      select: %{value: g.customer_id, label: c.name, count: count(g.id)}
  end
end

defmodule Mesa.Test.CustomerChoice do
  @moduledoc false
  # A lookup-table facet: left-joins every customer to the base query's grain keys
  # so that choices with no matching rows still show, with a zero count.
  use Mesa.Filter

  import Ecto.Query

  @impl true
  def apply(query, ids, _opts, _context), do: where(query, [grain: g], g.customer_id in ^ids)

  @impl true
  def facets(query, _opts, _facet_opts, _context) do
    rows = from([grain: g] in query, select: %{customer_id: g.customer_id})

    from c in Mesa.Test.Customer,
      left_join: r in subquery(rows),
      on: r.customer_id == c.id,
      group_by: [c.id, c.name],
      order_by: [desc: count(r.customer_id), asc: c.name],
      select: %{value: c.id, label: c.name, count: count(r.customer_id)}
  end
end

defmodule Mesa.Test.OrdersTable do
  @moduledoc false
  use Mesa.Table,
    grain: Mesa.Test.OrdersGrain,
    repo: Mesa.Test.Repo,
    attributes: [Mesa.Test.OrderTotals, Mesa.Test.OrderCustomer],
    filters: [
      status: {Mesa.Filters.InSet, field: :status},
      placed: {Mesa.Filters.DateRange, field: :placed_on},
      total: {Mesa.Filters.NumericRange, field: :total_cents, provider: Mesa.Test.OrderTotals},
      customer: {Mesa.Filters.Ilike, field: :customer_name, provider: Mesa.Test.OrderCustomer},
      region: {Mesa.Filters.InSet, field: :customer_region, provider: Mesa.Test.OrderCustomer},
      customer_ids: {Mesa.Filters.InSet, field: :customer_id, type: :integer},
      customer_id: Mesa.Test.CustomerId,
      customer_choice: Mesa.Test.CustomerChoice,
      has_items: Mesa.Test.HasItems,
      min_items: Mesa.Test.MinItems
    ]
end

defmodule Mesa.Test.CustomersTable do
  @moduledoc false
  use Mesa.Table, grain: Mesa.Test.CustomersGrain, repo: Mesa.Test.Repo
end

defmodule Mesa.Test.OrderedOrdersTable do
  @moduledoc false
  use Mesa.Table,
    grain: Mesa.Test.OrderedOrdersGrain,
    repo: Mesa.Test.Repo
end
