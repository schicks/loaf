defmodule QueryTables.Test.OrdersGrain do
  @moduledoc false
  use QueryTables.Grain,
    key: :id,
    attributes: [:status, :placed_on, customer_id: [selectable: false]]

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
  use QueryTables.Table, grain: QueryTables.Test.OrdersGrain, repo: QueryTables.Test.Repo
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
