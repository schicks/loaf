defmodule QueryTables.Test.Customer do
  @moduledoc false
  use Ecto.Schema

  schema "customers" do
    field :name, :string
    field :email, :string
    field :region, :string
    timestamps(type: :utc_datetime)
  end
end

defmodule QueryTables.Test.Order do
  @moduledoc false
  use Ecto.Schema

  schema "orders" do
    belongs_to :customer, QueryTables.Test.Customer
    field :status, :string
    field :placed_on, :date
    has_many :items, QueryTables.Test.OrderItem
    timestamps(type: :utc_datetime)
  end
end

defmodule QueryTables.Test.OrderItem do
  @moduledoc false
  use Ecto.Schema

  schema "order_items" do
    belongs_to :order, QueryTables.Test.Order
    field :sku, :string
    field :quantity, :integer
    field :unit_price_cents, :integer
    timestamps(type: :utc_datetime)
  end
end
