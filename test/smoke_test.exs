defmodule QueryTables.SmokeTest do
  use QueryTables.DataCase, async: true

  alias QueryTables.Test.{Customer, Order}

  test "round-trips rows through the test Repo" do
    customer = customer!(%{name: "Acme"})
    order = order_with_items!(customer, [{2, 500}, {1, 1_250}], %{status: "shipped"})

    assert %Customer{name: "Acme"} = Repo.get!(Customer, customer.id)

    assert %Order{status: "shipped", customer_id: customer_id} =
             Repo.get!(Order, order.id) |> Repo.preload(:items)

    assert customer_id == customer.id
  end

  test "sandbox isolates tests from each other" do
    assert Repo.aggregate(Customer, :count) == 0
  end
end
