defmodule Loaf.Test.OrdersGrain do
  @moduledoc false
  use Loaf.Grain,
    key: :id,
    key_type: :id,
    attributes: [
      :status,
      placed_on: [sortable: true, nullable: false],
      customer_id: [selectable: false]
    ]

  import Ecto.Query

  alias Loaf.Test.Order

  # `context` scopes the grain, like a tenant or current user would.
  @impl true
  def base_query(%{customer_id: customer_id}),
    do: from(o in Order, as: :grain, where: o.customer_id == ^customer_id)

  def base_query(_context), do: from(o in Order, as: :grain)
end

defmodule Loaf.Test.CustomersGrain do
  @moduledoc false
  # A string key, to check that cursors are not integer-specific.
  use Loaf.Grain, key: :email, attributes: [:name, :region]

  import Ecto.Query

  @impl true
  def base_query(_context), do: from(c in Loaf.Test.Customer, as: :grain)
end

defmodule Loaf.Test.OrderTotals do
  @moduledoc false
  # Pre-aggregates the one-to-many items down to one row per order (ADR 0002).
  use Loaf.AttributeProvider,
    join_key: :order_id,
    attributes: [total_cents: [sortable: true], item_count: [sortable: true]]

  import Ecto.Query

  @impl true
  def query(_context) do
    from i in Loaf.Test.OrderItem,
      group_by: i.order_id,
      select: %{
        order_id: i.order_id,
        total_cents: type(sum(i.quantity * i.unit_price_cents), :integer),
        item_count: count(i.id)
      }
  end
end

defmodule Loaf.Test.OrderCustomer do
  @moduledoc false
  use Loaf.AttributeProvider,
    join_key: :order_id,
    binding: :cust,
    attributes: [:customer_name, customer_region: [sortable: true]]

  import Ecto.Query

  @impl true
  def query(_context) do
    from o in Loaf.Test.Order,
      join: c in Loaf.Test.Customer,
      on: c.id == o.customer_id,
      select: %{order_id: o.id, customer_name: c.name, customer_region: c.region}
  end
end

defmodule Loaf.Test.FannedOutItems do
  @moduledoc false
  # Deliberately violates ADR 0002: one row per item, not per order.
  use Loaf.AttributeProvider,
    join_key: :order_id,
    attributes: [sku: [sortable: true]]

  import Ecto.Query

  @impl true
  def query(_context),
    do: from(i in Loaf.Test.OrderItem, select: %{order_id: i.order_id, sku: i.sku})
end

defmodule Loaf.Test.OrderedOrdersGrain do
  @moduledoc false
  # A base query that sorts and selects on its own; both must be discarded.
  use Loaf.Grain, key: :id, attributes: [:status]

  import Ecto.Query

  @impl true
  def base_query(_context),
    do: from(o in Loaf.Test.Order, as: :grain, order_by: [desc: o.id], select: o.status)
end

defmodule Loaf.Test.HasItems do
  @moduledoc false
  # A custom filter written as a correlated `exists`, with no provider join.
  use Loaf.Filter

  import Ecto.Query

  @impl true
  def validate(value, _opts) when is_boolean(value), do: :ok
  def validate(_value, _opts), do: {:error, :expected_a_boolean}

  @impl true
  def apply(query, true, _opts, _context), do: where(query, [], exists(subquery(items())))
  def apply(query, false, _opts, _context), do: where(query, [], not exists(subquery(items())))

  defp items,
    do: from(i in Loaf.Test.OrderItem, where: i.order_id == parent_as(:grain).id, select: 1)
end

defmodule Loaf.Test.MinItems do
  @moduledoc false
  # A custom filter that declares the provider it needs joined.
  use Loaf.Filter

  import Ecto.Query

  @impl true
  def providers(_opts), do: [Loaf.Test.OrderTotals]

  @impl true
  def apply(query, min, _opts, _context),
    do: where(query, [order_totals: t], t.item_count >= ^min)
end

defmodule Loaf.Test.CustomerId do
  @moduledoc false
  # Facets labelled by joining the customers table, so only customers with orders appear.
  use Loaf.Filter

  import Ecto.Query

  @impl true
  def apply(query, ids, _opts, _context), do: where(query, [grain: g], g.customer_id in ^ids)

  @impl true
  def facets(query, _opts, _facet_opts, _context) do
    from [grain: g] in query,
      join: c in Loaf.Test.Customer,
      on: c.id == g.customer_id,
      group_by: [g.customer_id, c.name],
      order_by: [desc: count(g.id), asc: c.name],
      select: %{value: g.customer_id, label: c.name, count: count(g.id)}
  end
end

defmodule Loaf.Test.CustomerChoice do
  @moduledoc false
  # A lookup-table facet: left-joins every customer to the base query's grain keys
  # so that choices with no matching rows still show, with a zero count.
  use Loaf.Filter

  import Ecto.Query

  @impl true
  def apply(query, ids, _opts, _context), do: where(query, [grain: g], g.customer_id in ^ids)

  @impl true
  def facets(query, _opts, _facet_opts, _context) do
    rows = from([grain: g] in query, select: %{customer_id: g.customer_id})

    from c in Loaf.Test.Customer,
      left_join: r in subquery(rows),
      on: r.customer_id == c.id,
      group_by: [c.id, c.name],
      order_by: [desc: count(r.customer_id), asc: c.name],
      select: %{value: c.id, label: c.name, count: count(r.customer_id)}
  end
end

defmodule Loaf.Test.OrdersTable do
  @moduledoc false
  use Loaf.Table,
    grain: Loaf.Test.OrdersGrain,
    repo: Loaf.Test.Repo,
    attributes: [Loaf.Test.OrderTotals, Loaf.Test.OrderCustomer],
    filters: [
      status: {Loaf.Filters.InSet, field: :status},
      placed: {Loaf.Filters.DateRange, field: :placed_on},
      total: {Loaf.Filters.NumericRange, field: :total_cents, provider: Loaf.Test.OrderTotals},
      customer: {Loaf.Filters.Ilike, field: :customer_name, provider: Loaf.Test.OrderCustomer},
      region: {Loaf.Filters.InSet, field: :customer_region, provider: Loaf.Test.OrderCustomer},
      customer_ids: {Loaf.Filters.InSet, field: :customer_id, type: :integer},
      customer_id: Loaf.Test.CustomerId,
      customer_choice: Loaf.Test.CustomerChoice,
      has_items: Loaf.Test.HasItems,
      min_items: Loaf.Test.MinItems
    ]
end

defmodule Loaf.Test.CustomersTable do
  @moduledoc false
  use Loaf.Table, grain: Loaf.Test.CustomersGrain, repo: Loaf.Test.Repo
end

defmodule Loaf.Test.OrderedOrdersTable do
  @moduledoc false
  use Loaf.Table,
    grain: Loaf.Test.OrderedOrdersGrain,
    repo: Loaf.Test.Repo
end

defmodule Loaf.Test.RefundsGrain do
  @moduledoc false
  # A UUID key, so that a Multigrain with orders unites an integer and a uuid key.
  use Loaf.Grain,
    key: :id,
    key_type: :binary_id,
    attributes: [
      :status,
      :approver,
      placed_on: [sortable: true, nullable: false],
      total_cents: [sortable: true]
    ]

  import Ecto.Query

  @impl true
  def base_query(%{customer_id: customer_id}),
    do: from(r in Loaf.Test.Refund, as: :grain, where: r.customer_id == ^customer_id)

  def base_query(_context), do: from(r in Loaf.Test.Refund, as: :grain)
end

defmodule Loaf.Test.RefundsTable do
  @moduledoc false
  use Loaf.Table,
    grain: Loaf.Test.RefundsGrain,
    repo: Loaf.Test.Repo,
    filters: [
      status: {Loaf.Filters.InSet, field: :status},
      placed: {Loaf.Filters.DateRange, field: :placed_on},
      total: {Loaf.Filters.NumericRange, field: :total_cents}
    ]
end

defmodule Loaf.Test.Timeline do
  @moduledoc false
  # Orders and refunds in one list. `total_cents` is on a provider for orders and on
  # the grain for refunds; `total` is filtered through each Member's own filter.
  use Loaf.Multigrain,
    repo: Loaf.Test.Repo,
    members: [
      orders: Loaf.Test.OrdersTable,
      refunds: {Loaf.Test.RefundsTable, label: "Money back"}
    ],
    attributes: [:status, :placed_on, :total_cents],
    filters: [:status, :placed, :total],
    # Refunds have an internal approver that orders have no counterpart for, and
    # orders have a customer through a provider that refunds do not: both are Detail
    # Attributes, as neither is listed in `attributes:`.
    sort: [placed_on: :desc]
end
