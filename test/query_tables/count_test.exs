defmodule QueryTables.CountTest do
  use QueryTables.DataCase, async: true

  alias QueryTables.{Page, Request}
  alias QueryTables.Test.{OrderedOrdersTable, OrdersTable, SQL}

  defp request(fields \\ []), do: Request.new(fields)

  setup do
    ann = customer!(%{name: "Ann"})
    bob = customer!(%{name: "Bob", region: "EU"})

    ids =
      for {customer, items} <- [
            {ann, [{1, 100}, {2, 50}]},
            {bob, [{1, 10}]},
            {ann, []},
            {bob, []},
            {ann, [{1, 1}]}
          ] do
        order_with_items!(customer, items).id
      end

    %{ids: ids}
  end

  test "the total is the whole filtered grain, whatever the page, cursor, select or sort" do
    {:ok, %Page{next_cursor: token}} = OrdersTable.run(request(page_size: 2))

    for fields <- [
          [page_size: 1],
          [page_size: 2, cursor: {:after, token}],
          [page_size: 2, cursor: {:before, token}],
          [select: [:status, :total_cents, :customer_name]],
          [sort: [{:total_cents, :desc}], page_size: 2],
          [sort: [{:customer_region, :asc}], page_size: 3]
        ] do
      assert {:ok, %Page{total: 5}} = OrdersTable.run(request(fields)), inspect(fields)
    end
  end

  test "the total follows the grain's context scoping" do
    ann = customer!()
    order!(ann)
    order!(ann)

    assert {:ok, %Page{total: 2}} = OrdersTable.run(request(), %{customer_id: ann.id})
  end

  test "the count is a separate count(*) with no sort-only or select-only joins" do
    {{:ok, %Page{total: 5}}, [first, second]} =
      SQL.capture(fn ->
        OrdersTable.run(
          request(
            select: [:total_cents, :customer_name],
            sort: [{:customer_region, :asc}, {:total_cents, :desc}],
            page_size: 2
          )
        )
      end)

    # The page query is the one that joins providers, orders and limits...
    [page_sql, count_sql] = Enum.sort_by([first, second], &String.contains?(&1, "count"))
    assert page_sql =~ "JOIN"
    assert page_sql =~ "ORDER BY"
    assert page_sql =~ "LIMIT"

    # ...the count query has none of that.
    assert count_sql =~ ~r/count\(\*\)/i
    refute count_sql =~ "JOIN"
    refute count_sql =~ "ORDER BY"
    refute count_sql =~ "LIMIT"
  end

  test "count: :none runs only the page query" do
    {{:ok, %Page{total: nil, rows: [_ | _]}}, sqls} =
      SQL.capture(fn -> OrdersTable.run(request(count: :none)) end)

    assert [sql] = sqls
    refute sql =~ ~r/count\(/i
  end

  test "ordering and selecting on the grain's own base query are discarded", %{ids: ids} do
    {{:ok, %Page{rows: rows, total: 5}}, _} =
      SQL.capture(fn -> OrderedOrdersTable.run(request(select: [:status])) end)

    assert Enum.map(rows, & &1.id) == ids
    assert Enum.all?(rows, &(&1.status == "open"))

    assert {:ok, %Page{rows: [%{id: id}], total: 5, has_more: true, next_cursor: token}} =
             OrderedOrdersTable.run(request(page_size: 1))

    assert id == hd(ids)

    assert {:ok, %Page{rows: [%{id: id2}]}} =
             OrderedOrdersTable.run(request(page_size: 1, cursor: {:after, token}))

    assert id2 == Enum.at(ids, 1)
  end
end
