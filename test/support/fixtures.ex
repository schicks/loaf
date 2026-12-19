defmodule Loaf.Test.Fixtures do
  @moduledoc """
  Small realistic data for tests: customers, their orders, and order items.

  Orders with several items (a one-to-many fan-out) make "order totals" a natural
  **Attribute Provider** later: it must pre-aggregate to one row per order.
  """

  alias Loaf.Test.{Customer, Order, OrderItem, Refund, Repo}

  def customer!(attrs \\ %{}) do
    n = System.unique_integer([:positive])

    %Customer{name: "Customer #{n}", email: "customer#{n}@example.com", region: "EU"}
    |> struct!(attrs)
    |> Repo.insert!()
  end

  def order!(%Customer{id: customer_id}, attrs \\ %{}) do
    %Order{customer_id: customer_id, status: "open", placed_on: ~D[2026-01-15]}
    |> struct!(attrs)
    |> Repo.insert!()
  end

  def refund!(%Customer{id: customer_id}, attrs \\ %{}) do
    %Refund{customer_id: customer_id, status: "paid", placed_on: ~D[2026-01-15], total_cents: 500}
    |> struct!(attrs)
    |> Repo.insert!()
  end

  def item!(%Order{id: order_id}, attrs \\ %{}) do
    %OrderItem{order_id: order_id, sku: "SKU-1", quantity: 1, unit_price_cents: 1_000}
    |> struct!(attrs)
    |> Repo.insert!()
  end

  @doc "Order with the given `[{quantity, unit_price_cents}]` items."
  def order_with_items!(%Customer{} = customer, items, attrs \\ %{}) do
    order = order!(customer, attrs)

    for {quantity, unit_price_cents} <- items do
      item!(order, %{quantity: quantity, unit_price_cents: unit_price_cents})
    end

    order
  end
end
