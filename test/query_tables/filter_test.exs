defmodule QueryTables.FilterTest do
  use QueryTables.DataCase, async: true

  alias QueryTables.{Page, Request}
  alias QueryTables.Test.{OrdersTable, SQL}

  defp request(fields), do: Request.new(fields)

  # id => order, in creation order
  setup do
    ann = customer!(%{name: "Ann Archer", region: nil})
    bob = customer!(%{name: "Bob Baker", region: "EU"})
    cy = customer!(%{name: "100% Cy_Co", region: "US"})

    o = &order_with_items!/3

    orders = %{
      o1: o.(ann, [{2, 500}, {1, 250}], %{status: "open", placed_on: ~D[2026-01-10]}),
      o2: o.(bob, [{1, 1_250}], %{status: "shipped", placed_on: ~D[2026-02-10]}),
      o3: o.(ann, [], %{status: "open", placed_on: ~D[2026-03-10]}),
      o4: o.(bob, [{1, 100}], %{status: "cancelled", placed_on: ~D[2026-03-10]}),
      o5: o.(cy, [{1, 10}, {1, 20}, {1, 30}], %{status: "shipped", placed_on: ~D[2026-04-10]})
    }

    %{o: Map.new(orders, fn {k, v} -> {k, v.id} end)}
  end

  defp ids(fields) do
    assert {:ok, %Page{rows: rows}} = OrdersTable.run(request([page_size: 100] ++ fields))
    Enum.map(rows, & &1.id)
  end

  defp total(fields) do
    assert {:ok, %Page{total: total}} = OrdersTable.run(request(fields))
    total
  end

  describe "built-in filters" do
    test "InSet keeps rows in the set; [] and nil restrict nothing", %{o: o} do
      assert ids(filters: %{status: ["open"]}) == [o.o1, o.o3]
      assert ids(filters: %{status: ["open", "cancelled"]}) == [o.o1, o.o3, o.o4]
      assert ids(filters: %{status: ["nope"]}) == []
      assert length(ids(filters: %{status: []})) == 5
      assert length(ids(filters: %{status: nil})) == 5
    end

    test "InSet on a provider attribute; nil in the set matches nulls", %{o: o} do
      # Ann has no region.
      assert ids(filters: %{region: ["EU"]}) == [o.o2, o.o4]
      assert ids(filters: %{region: [nil]}) == [o.o1, o.o3]
      assert ids(filters: %{region: ["EU", nil]}) == [o.o1, o.o2, o.o3, o.o4]
      assert ids(filters: %{region: ["US", "EU"]}) == [o.o2, o.o4, o.o5]
    end

    test "DateRange is inclusive and open-ended on either side", %{o: o} do
      assert ids(filters: %{placed: {~D[2026-02-10], ~D[2026-03-10]}}) == [o.o2, o.o3, o.o4]
      assert ids(filters: %{placed: {~D[2026-03-10], nil}}) == [o.o3, o.o4, o.o5]
      assert ids(filters: %{placed: {nil, ~D[2026-01-10]}}) == [o.o1]
      assert ids(filters: %{placed: {nil, nil}}) |> length() == 5
    end

    test "NumericRange filters on a provider attribute, which is joined for it", %{o: o} do
      assert ids(filters: %{total: {100, 1_250}}) == [o.o1, o.o2, o.o4]
      assert ids(filters: %{total: {1_000, nil}}) == [o.o1, o.o2]
      assert ids(filters: %{total: {nil, 60}}) == [o.o5]
    end

    test "Ilike matches substrings case-insensitively, and wildcards literally", %{o: o} do
      assert ids(filters: %{customer: "ann"}) == [o.o1, o.o3]
      assert ids(filters: %{customer: "BAKER"}) == [o.o2, o.o4]
      assert ids(filters: %{customer: "%"}) == [o.o5]
      assert ids(filters: %{customer: "_cy"}) == []
      assert ids(filters: %{customer: "y_c"}) == [o.o5]
      assert ids(filters: %{customer: "a\\b"}) == []
    end

    test "a custom exists filter and a custom filter that declares a provider", %{o: o} do
      assert ids(filters: %{has_items: true}) == [o.o1, o.o2, o.o4, o.o5]
      assert ids(filters: %{has_items: false}) == [o.o3]
      assert ids(filters: %{min_items: 2}) == [o.o1, o.o5]
    end
  end

  describe "stacking" do
    test "filters are AND-ed", %{o: o} do
      assert ids(filters: %{status: ["open", "shipped"], total: {1_000, nil}}) == [o.o1, o.o2]

      assert ids(filters: %{status: ["open", "shipped"], total: {1_000, nil}, customer: "bob"}) ==
               [o.o2]

      assert ids(filters: %{status: ["cancelled"], total: {1_000, nil}}) == []
    end

    test "the total counts the filtered rows, whatever the page" do
      assert total(filters: %{status: ["open", "shipped"]}, page_size: 1) == 4

      assert total(filters: %{status: ["open", "shipped"], total: {1_000, nil}}, page_size: 1) ==
               2

      assert total(filters: %{customer: "nobody"}) == 0
    end

    test "filters combine with sorting and keyset paging over the filtered rows", %{o: o} do
      base = [
        filters: %{status: ["open", "shipped"]},
        sort: [{:total_cents, :desc}, {:placed_on, :asc}],
        select: [:status, :total_cents],
        page_size: 2
      ]

      assert {:ok, %Page{rows: [r1, r2], has_more: true, next_cursor: token, total: 4}} =
               OrdersTable.run(request(base))

      assert [r1.id, r2.id] == [o.o1, o.o2]

      assert {:ok,
              %Page{
                rows: [r3, r4],
                has_more: false,
                next_cursor: nil,
                prev_cursor: prev,
                total: 4
              }} =
               OrdersTable.run(request([cursor: {:after, token}] ++ base))

      assert [r3.id, r4.id] == [o.o5, o.o3]

      assert {:ok, %Page{rows: back}} =
               OrdersTable.run(request([cursor: {:before, prev}] ++ base))

      assert Enum.map(back, & &1.id) == [o.o1, o.o2]
    end
  end

  describe "lazy joins for filters" do
    defp sql(fields) do
      {{:ok, _}, sqls} = SQL.capture(fn -> OrdersTable.run(request(fields)) end)
      {Enum.find(sqls, &(&1 =~ "LIMIT")), Enum.find(sqls, &(&1 =~ ~r/count\(/i))}
    end

    test "an unused provider is never joined; a filter on grain fields adds no join" do
      {page, count} = sql(filters: %{status: ["open"], placed: {~D[2026-01-01], nil}})
      refute page =~ "JOIN"
      refute count =~ "JOIN"
    end

    test "a provider filter joins that provider in both the page and the count query" do
      {page, count} = sql(filters: %{total: {1, nil}})
      assert page =~ "order_items"
      assert count =~ "order_items"
      refute page =~ "customers"
      refute count =~ "customers"
    end

    test "a provider needed by a filter, the select and the sort is joined once" do
      {page, count} =
        sql(
          filters: %{total: {1, nil}, min_items: 1},
          select: [:total_cents, :item_count],
          sort: [{:total_cents, :asc}]
        )

      assert length(Regex.scan(~r/LEFT OUTER JOIN/, page)) == 1
      assert length(Regex.scan(~r/LEFT OUTER JOIN/, count)) == 1
    end

    test "an exists filter adds no join, just a correlated subquery" do
      {page, count} = sql(filters: %{has_items: true})
      refute page =~ "JOIN"
      refute count =~ "JOIN"
      assert page =~ ~r/exists/i
      assert count =~ ~r/exists/i
    end
  end

  describe "errors" do
    test "unknown filter names the offender" do
      assert {:error, {:unknown_filter, :nope}} =
               OrdersTable.run(request(filters: %{status: ["open"], nope: 1}))
    end

    test "invalid values are reported, not raised" do
      for {name, value, reason} <- [
            {:status, "open", :expected_a_list},
            {:placed, {"2026-01-01", nil}, :expected_a_range},
            {:placed, ~D[2026-01-01], :expected_a_range},
            {:total, {1, :many}, :expected_a_range},
            {:customer, 5, :expected_a_string},
            {:has_items, "yes", :expected_a_boolean}
          ] do
        assert {:error, {:invalid_filter_value, ^name, ^reason}} =
                 OrdersTable.run(request(filters: %{name => value})),
               inspect({name, value})
      end
    end

    test "filters must be a map" do
      assert {:error, {:invalid_filters, [status: ["open"]]}} =
               OrdersTable.run(request(filters: [status: ["open"]]))
    end
  end

  describe "defining filters" do
    test "introspection returns name, module and opts in order" do
      assert [{:status, QueryTables.Filters.InSet, [field: :status]} | _] = OrdersTable.filters()
      assert {:has_items, QueryTables.Test.HasItems, []} in OrdersTable.filters()
    end

    test "bad declarations raise when the Table is used" do
      assert_raise ArgumentError, ~r/does not implement QueryTables.Filter/, fn ->
        QueryTables.Filter.resolve(a: String)
      end

      assert_raise ArgumentError, ~r/duplicate filter name :a/, fn ->
        QueryTables.Filter.resolve(a: QueryTables.Filters.InSet, a: QueryTables.Filters.Ilike)
      end

      assert_raise ArgumentError, ~r/must be `name: Module`/, fn ->
        QueryTables.Filter.resolve([{"a", QueryTables.Filters.InSet}])
      end
    end

    test "built-ins require a :field" do
      defmodule NoFieldTable do
        use QueryTables.Table,
          grain: QueryTables.Test.OrdersGrain,
          repo: QueryTables.Test.Repo,
          filters: [status: QueryTables.Filters.InSet]
      end

      assert_raise ArgumentError, ~r/requires a :field option/, fn ->
        NoFieldTable.run(request(filters: %{status: ["open"]}))
      end
    end
  end
end
