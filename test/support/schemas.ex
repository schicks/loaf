defmodule Loaf.Test.Customer do
  @moduledoc false
  use Ecto.Schema

  schema "customers" do
    field :name, :string
    field :email, :string
    field :region, :string
    timestamps(type: :utc_datetime)
  end
end

defmodule Loaf.Test.Order do
  @moduledoc false
  use Ecto.Schema

  schema "orders" do
    belongs_to :customer, Loaf.Test.Customer
    field :status, :string
    field :placed_on, :date
    has_many :items, Loaf.Test.OrderItem
    timestamps(type: :utc_datetime)
  end
end

defmodule Loaf.Test.OrderItem do
  @moduledoc false
  use Ecto.Schema

  schema "order_items" do
    belongs_to :order, Loaf.Test.Order
    field :sku, :string
    field :quantity, :integer
    field :unit_price_cents, :integer
    timestamps(type: :utc_datetime)
  end
end

defmodule Loaf.Test.Refund do
  @moduledoc false
  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: true}
  schema "refunds" do
    belongs_to :customer, Loaf.Test.Customer
    field :status, :string
    field :placed_on, :date
    field :total_cents, :integer
    field :approver, :string
    timestamps(type: :utc_datetime)
  end
end
