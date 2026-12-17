defmodule QueryTables.TableTest do
  use QueryTables.DataCase, async: true

  alias QueryTables.{Page, Request}
  alias QueryTables.Test.{CustomersTable, OrdersTable}

  defp request(fields \\ []), do: Request.new(fields)

  defp orders!(customer, n),
    do: for(i <- 1..n, do: order!(customer, %{status: "s#{i}"}))

  describe "run/3 without paging" do
    test "returns the grain key and selected attributes as plain maps, ordered by key" do
      customer = customer!()
      [o1, o2] = orders!(customer, 2)

      assert {:ok, %Page{rows: rows, total: 2, has_more: false}} =
               OrdersTable.run(request(select: [:status]))

      assert rows == [%{id: o1.id, status: "s1"}, %{id: o2.id, status: "s2"}]
    end

    test "with nothing selected returns only the key" do
      o = order!(customer!())
      assert {:ok, %Page{rows: [row]}} = OrdersTable.run(request())
      assert row == %{id: o.id}
    end

    test "an empty grain gives an empty page" do
      assert {:ok, %Page{rows: [], total: 0, next_cursor: nil, prev_cursor: nil, has_more: false}} =
               OrdersTable.run(request())
    end

    test "context scopes the grain, including the total" do
      mine = customer!()
      other = customer!()
      [o1] = orders!(mine, 1)
      orders!(other, 3)

      assert {:ok, %Page{rows: [%{id: id}], total: 1}} =
               OrdersTable.run(request(), %{customer_id: mine.id})

      assert id == o1.id
    end

    test "count: :none skips the total" do
      order!(customer!())
      assert {:ok, %Page{total: nil, rows: [_]}} = OrdersTable.run(request(count: :none))
    end

    test "repo can be overridden per call" do
      assert_raise UndefinedFunctionError, ~r/NoSuchRepo/, fn ->
        OrdersTable.run(request(), %{}, repo: NoSuchRepo)
      end
    end

    test "works with a string key" do
      for e <- ["b@x.test", "a@x.test", "c@x.test"], do: customer!(%{email: e})

      assert {:ok, %Page{rows: rows, next_cursor: token}} =
               CustomersTable.run(request(select: [:name], page_size: 2))

      assert Enum.map(rows, & &1.email) == ["a@x.test", "b@x.test"]

      assert {:ok, %Page{rows: [%{email: "c@x.test"}]}} =
               CustomersTable.run(request(page_size: 2, cursor: {:after, token}))
    end
  end

  describe "keyset paging by the grain key" do
    setup do
      ids = customer!() |> orders!(5) |> Enum.map(& &1.id)
      %{ids: ids}
    end

    test "first page reports has_more and a next cursor only", %{ids: [a, b | _]} do
      assert {:ok, %Page{} = page} = OrdersTable.run(request(page_size: 2))
      assert Enum.map(page.rows, & &1.id) == [a, b]
      assert page.total == 5
      assert page.has_more
      assert is_binary(page.next_cursor)
      assert page.prev_cursor == nil
    end

    test "walking forward visits every row once", %{ids: ids} do
      assert collect(request(page_size: 2)) == ids
      assert collect(request(page_size: 5)) == ids
      assert collect(request(page_size: 100)) == ids
    end

    test "the last page has no next cursor but has a previous one", %{ids: ids} do
      {:ok, p1} = OrdersTable.run(request(page_size: 4))
      {:ok, p2} = OrdersTable.run(request(page_size: 4, cursor: {:after, p1.next_cursor}))

      assert Enum.map(p2.rows, & &1.id) == [List.last(ids)]
      refute p2.has_more
      assert p2.next_cursor == nil
      assert is_binary(p2.prev_cursor)
    end

    test "walking backward from the end visits every row once, in order", %{ids: ids} do
      {:ok, last} = OrdersTable.run(request(page_size: 2, cursor: {:after, after_(ids, 3)}))
      assert Enum.map(last.rows, & &1.id) == Enum.drop(ids, 3)

      {:ok, middle} = OrdersTable.run(request(page_size: 2, cursor: {:before, last.prev_cursor}))
      assert Enum.map(middle.rows, & &1.id) == Enum.slice(ids, 1, 2)
      assert middle.has_more
      assert is_binary(middle.next_cursor)

      {:ok, first} = OrdersTable.run(request(page_size: 2, cursor: {:before, middle.prev_cursor}))
      assert Enum.map(first.rows, & &1.id) == Enum.take(ids, 1)
      refute first.has_more
      assert first.prev_cursor == nil
    end

    test "forward and backward cursors round-trip to the same page", %{ids: ids} do
      {:ok, p1} = OrdersTable.run(request(page_size: 2))
      {:ok, p2} = OrdersTable.run(request(page_size: 2, cursor: {:after, p1.next_cursor}))
      {:ok, back} = OrdersTable.run(request(page_size: 2, cursor: {:before, p2.prev_cursor}))

      assert back.rows == p1.rows
      assert Enum.map(p2.rows, & &1.id) == Enum.slice(ids, 2, 2)
    end

    # Pages through the whole grain from the start and returns the ids seen.
    defp collect(request, token \\ nil, acc \\ []) do
      request = if token, do: %{request | cursor: {:after, token}}, else: request
      {:ok, page} = OrdersTable.run(request)
      acc = acc ++ Enum.map(page.rows, & &1.id)
      if page.has_more, do: collect(request, page.next_cursor, acc), else: acc
    end

    # A cursor positioned just after the nth row (1-based).
    defp after_(ids, n) do
      {:ok, page} = OrdersTable.run(request(page_size: n))
      assert Enum.map(page.rows, & &1.id) == Enum.take(ids, n)
      page.next_cursor
    end
  end

  describe "errors" do
    test "unknown and unselectable attributes" do
      assert {:error, {:unknown_attribute, :nope}} = OrdersTable.run(request(select: [:nope]))

      assert {:error, {:unselectable_attribute, :customer_id}} =
               OrdersTable.run(request(select: [:customer_id]))
    end

    test "unknown filter" do
      assert {:error, {:unknown_filter, :status}} =
               OrdersTable.run(request(filters: %{status: ["open"]}))
    end

    test "sort errors name the offender" do
      assert {:error, {:unknown_attribute, :nope}} =
               OrdersTable.run(request(sort: [{:nope, :asc}]))

      assert {:error, {:unsortable_attribute, :status}} =
               OrdersTable.run(request(sort: [{:status, :asc}]))

      assert {:error, {:invalid_sort, {:placed_on, :up}}} =
               OrdersTable.run(request(sort: [{:placed_on, :up}]))

      assert {:error, {:invalid_sort, :placed_on}} =
               OrdersTable.run(request(sort: [:placed_on]))
    end

    test "invalid page size and count" do
      assert {:error, {:invalid_page_size, 0}} = OrdersTable.run(request(page_size: 0))
      assert {:error, {:invalid_page_size, "10"}} = OrdersTable.run(request(page_size: "10"))
      assert {:error, {:invalid_count, :estimate}} = OrdersTable.run(request(count: :estimate))
    end

    test "invalid cursors" do
      order!(customer!())
      bad_type = QueryTables.Cursor.encode(["not an integer"], id: :asc)
      wrong_sort = QueryTables.Cursor.encode([1], name: :asc)
      wrong_arity = QueryTables.Cursor.encode([1, 2], id: :asc)

      for token <- ["garbage", "", bad_type, wrong_sort, wrong_arity, nil, 123],
          kind <- [:after, :before] do
        assert {:error, :invalid_cursor} = OrdersTable.run(request(cursor: {kind, token})),
               "expected #{inspect({kind, token})} to be rejected"
      end

      assert {:error, :invalid_cursor} = OrdersTable.run(request(cursor: :nonsense))
    end
  end

  describe "defining grains" do
    test "key is required" do
      assert_raise ArgumentError, ~r/requires a :key/, fn ->
        Code.compile_string("defmodule NoKey do use QueryTables.Grain end")
      end
    end

    test "duplicate attributes are rejected" do
      assert_raise ArgumentError, ~r/duplicate attribute :a/, fn ->
        Code.compile_string(
          "defmodule Dup do use QueryTables.Grain, key: :id, attributes: [:a, :a] end"
        )
      end
    end

    test "base_query must bind :grain" do
      defmodule Unbound do
        use QueryTables.Grain, key: :id
        import Ecto.Query
        def base_query(_), do: from(o in QueryTables.Test.Order)
      end

      defmodule UnboundTable do
        use QueryTables.Table, grain: Unbound, repo: QueryTables.Test.Repo
      end

      assert_raise ArgumentError, ~r/named binding :grain/, fn ->
        UnboundTable.run(request())
      end
    end
  end
end
