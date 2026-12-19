defmodule Loaf.Bench.Repo do
  @moduledoc false
  use Ecto.Repo, otp_app: :loaf, adapter: Ecto.Adapters.Postgres
end

# The grain: one row per order. Schemaless on purpose, as most apps' tables are.
defmodule Loaf.Bench.Orders do
  @moduledoc false
  use Loaf.Grain,
    key: :id,
    key_type: :id,
    attributes: [status: [sortable: true], placed_on: [sortable: true, nullable: false]]

  import Ecto.Query

  @impl true
  def base_query(_context), do: from(o in "orders", as: :grain)
end

# --- Eight Attribute Providers, in the shapes apps really write ------------------
#
# Aggregating providers (totals, payments, returns, tags) group a child table by its
# foreign key. Plain providers (shipment, review) are a table keyed by order id.
# Joined providers (customer, warehouse) pull columns from a related lookup table.

defmodule Loaf.Bench.OrderTotals do
  @moduledoc false
  use Loaf.AttributeProvider,
    join_key: :order_id,
    attributes: [total_cents: [sortable: true], item_count: [sortable: true]]

  import Ecto.Query

  @impl true
  def query(_context) do
    from i in "order_items",
      group_by: i.order_id,
      select: %{
        order_id: i.order_id,
        total_cents: type(sum(i.qty * i.unit_price_cents), :integer),
        item_count: count(i.id)
      }
  end
end

defmodule Loaf.Bench.OrderCustomer do
  @moduledoc false
  use Loaf.AttributeProvider,
    join_key: :order_id,
    attributes: [:customer_name, customer_tier: [sortable: true]]

  import Ecto.Query

  @impl true
  def query(_context) do
    from o in "orders",
      join: c in "customers",
      on: c.id == o.customer_id,
      select: %{order_id: o.id, customer_name: c.name, customer_tier: c.tier}
  end
end

defmodule Loaf.Bench.OrderShipment do
  @moduledoc false
  use Loaf.AttributeProvider,
    join_key: :order_id,
    attributes: [carrier: [sortable: true], shipped_on: [sortable: true]]

  import Ecto.Query

  @impl true
  def query(_context),
    do:
      from(s in "shipments",
        select: %{order_id: s.order_id, carrier: s.carrier, shipped_on: s.shipped_on}
      )
end

defmodule Loaf.Bench.OrderWarehouse do
  @moduledoc false
  use Loaf.AttributeProvider,
    join_key: :order_id,
    attributes: [:warehouse_name, warehouse_region: [sortable: true]]

  import Ecto.Query

  @impl true
  def query(_context) do
    from s in "shipments",
      join: w in "warehouses",
      on: w.id == s.warehouse_id,
      select: %{order_id: s.order_id, warehouse_name: w.name, warehouse_region: w.region}
  end
end

defmodule Loaf.Bench.OrderPayments do
  @moduledoc false
  use Loaf.AttributeProvider,
    join_key: :order_id,
    attributes: [paid_cents: [sortable: true], payment_count: [sortable: true]]

  import Ecto.Query

  @impl true
  def query(_context) do
    from p in "payments",
      group_by: p.order_id,
      select: %{
        order_id: p.order_id,
        paid_cents: type(sum(p.amount_cents), :integer),
        payment_count: count(p.id)
      }
  end
end

defmodule Loaf.Bench.OrderReturns do
  @moduledoc false
  use Loaf.AttributeProvider,
    join_key: :order_id,
    attributes: [return_count: [sortable: true]]

  import Ecto.Query

  @impl true
  def query(_context) do
    from r in "returns",
      group_by: r.order_id,
      select: %{order_id: r.order_id, return_count: count(r.id)}
  end
end

defmodule Loaf.Bench.OrderReview do
  @moduledoc false
  use Loaf.AttributeProvider,
    join_key: :order_id,
    attributes: [rating: [sortable: true]]

  import Ecto.Query

  @impl true
  def query(_context), do: from(r in "reviews", select: %{order_id: r.order_id, rating: r.rating})
end

defmodule Loaf.Bench.OrderTags do
  @moduledoc false
  use Loaf.AttributeProvider,
    join_key: :order_id,
    attributes: [tag_count: [sortable: true]]

  import Ecto.Query

  @impl true
  def query(_context) do
    from t in "order_tags",
      group_by: t.order_id,
      select: %{order_id: t.order_id, tag_count: count(t.tag)}
  end
end

# A filter that needs no provider: a correlated EXISTS on another table.
defmodule Loaf.Bench.HasReturns do
  @moduledoc false
  use Loaf.Filter

  import Ecto.Query

  @impl true
  def validate(value, _opts) when is_boolean(value), do: :ok
  def validate(_value, _opts), do: {:error, :expected_a_boolean}

  @impl true
  def apply(query, true, _opts, _context), do: where(query, [], exists(subquery(returns())))
  def apply(query, false, _opts, _context), do: where(query, [], not exists(subquery(returns())))

  defp returns,
    do: from(r in "returns", where: r.order_id == parent_as(:grain).id, select: 1)
end

defmodule Loaf.Bench.OrdersTable do
  @moduledoc false
  alias Loaf.Filters.{DateRange, InSet, NumericRange}
  alias Loaf.Bench

  use Loaf.Table,
    grain: Bench.Orders,
    repo: Bench.Repo,
    attributes: [
      Bench.OrderTotals,
      Bench.OrderCustomer,
      Bench.OrderShipment,
      Bench.OrderWarehouse,
      Bench.OrderPayments,
      Bench.OrderReturns,
      Bench.OrderReview,
      Bench.OrderTags
    ],
    filters: [
      status: {InSet, field: :status},
      placed: {DateRange, field: :placed_on},
      tier: {InSet, field: :customer_tier, provider: Bench.OrderCustomer},
      carrier: {InSet, field: :carrier, provider: Bench.OrderShipment},
      region: {InSet, field: :warehouse_region, provider: Bench.OrderWarehouse},
      paid: {NumericRange, field: :paid_cents, provider: Bench.OrderPayments},
      rating: {NumericRange, field: :rating, provider: Bench.OrderReview},
      has_returns: Bench.HasReturns
    ]
end

# --- A second grain and a Multigrain over both ------------------------------------

defmodule Loaf.Bench.Refunds do
  @moduledoc false
  use Loaf.Grain,
    key: :id,
    key_type: :binary_id,
    attributes: [status: [sortable: true], placed_on: [sortable: true, nullable: false]]

  import Ecto.Query

  @impl true
  def base_query(_context), do: from(r in "refunds", as: :grain)
end

defmodule Loaf.Bench.RefundsTable do
  @moduledoc false
  alias Loaf.Filters.{DateRange, InSet}
  alias Loaf.Bench

  use Loaf.Table,
    grain: Bench.Refunds,
    repo: Bench.Repo,
    filters: [
      status: {InSet, field: :status},
      placed: {DateRange, field: :placed_on}
    ]
end

defmodule Loaf.Bench.Timeline do
  @moduledoc false
  alias Loaf.Bench

  use Loaf.Multigrain,
    repo: Bench.Repo,
    members: [orders: Bench.OrdersTable, refunds: Bench.RefundsTable],
    attributes: [:status, :placed_on],
    filters: [:status, :placed],
    sort: [placed_on: :desc]
end
