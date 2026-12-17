defmodule QueryTables.AttributeProviderTest do
  use QueryTables.DataCase, async: true

  alias QueryTables.{Page, Request}
  alias QueryTables.Test.{FannedOutItems, OrdersTable, OrderTotals}

  defp request(fields), do: Request.new(fields)

  # Orders, by total: o1 1250 (2 items), o2 1250 (1 item), o4 100, o3 none.
  setup do
    ann = customer!(%{name: "Ann", region: nil})
    bob = customer!(%{name: "Bob", region: "EU"})

    o1 = order_with_items!(ann, [{2, 500}, {1, 250}], %{placed_on: ~D[2026-03-01]})
    o2 = order_with_items!(bob, [{1, 1_250}], %{placed_on: ~D[2026-01-01]})
    o3 = order!(ann, %{placed_on: ~D[2026-02-01]})
    o4 = order_with_items!(bob, [{1, 100}], %{placed_on: ~D[2026-01-01]})

    %{o1: o1.id, o2: o2.id, o3: o3.id, o4: o4.id}
  end

  # Runs the request, returning the page and the SQL of the page query.
  defp run_with_sql(request) do
    me = self()
    id = {__MODULE__, make_ref()}

    :telemetry.attach(
      id,
      [:query_tables, :test, :repo, :query],
      fn _event, _measurements, %{query: sql}, _config ->
        if self() == me, do: send(me, {:sql, sql})
      end,
      nil
    )

    result = OrdersTable.run(request)
    :telemetry.detach(id)

    {result, Enum.find(drain_sql(), &String.contains?(&1, "LIMIT")) || flunk("no page query ran")}
  end

  defp drain_sql(acc \\ []) do
    receive do
      {:sql, sql} -> drain_sql([sql | acc])
    after
      0 -> Enum.reverse(acc)
    end
  end

  describe "selecting provider attributes" do
    test "are merged into the rows by name; no match gives nil", ids do
      assert {:ok, %Page{rows: rows}} =
               OrdersTable.run(
                 request(select: [:status, :total_cents, :item_count, :customer_name])
               )

      assert [
               %{id: o1, total_cents: 1_250, item_count: 2, customer_name: "Ann", status: "open"},
               %{id: o2, total_cents: 1_250, item_count: 1, customer_name: "Bob"},
               %{id: o3, total_cents: nil, item_count: nil, customer_name: "Ann"},
               %{id: o4, total_cents: 100, item_count: 1, customer_name: "Bob"}
             ] = rows

      assert [o1, o2, o3, o4] == [ids.o1, ids.o2, ids.o3, ids.o4]
    end

    test "the join does not change the total or the number of rows" do
      assert {:ok, %Page{total: 4, rows: rows}} =
               OrdersTable.run(request(select: [:total_cents], page_size: 100))

      assert length(rows) == 4
    end
  end

  describe "lazy joins" do
    test "no provider is joined unless something needs it" do
      {{:ok, _}, sql} = run_with_sql(request(select: [:status]))
      refute sql =~ "JOIN"
    end

    test "only the providers that are needed are joined" do
      {{:ok, _}, sql} = run_with_sql(request(select: [:total_cents]))
      assert sql =~ "order_items"
      refute sql =~ "customers"

      {{:ok, _}, sql} = run_with_sql(request(select: [:customer_name]))
      assert sql =~ "customers"
      refute sql =~ "order_items"
    end

    test "a sort key needs its provider even when it is not selected", ids do
      {{:ok, %Page{rows: rows}}, sql} = run_with_sql(request(sort: [{:total_cents, :asc}]))
      assert sql =~ "order_items"
      assert rows == Enum.map([ids.o4, ids.o1, ids.o2, ids.o3], &%{id: &1})
    end

    test "a provider used for both select and sort, or two attributes, is joined once" do
      {{:ok, _}, sql} =
        run_with_sql(
          request(
            select: [:total_cents, :item_count],
            sort: [{:total_cents, :desc}, {:item_count, :asc}]
          )
        )

      assert length(Regex.scan(~r/LEFT OUTER JOIN/, sql)) == 1
    end
  end

  describe "sorting" do
    defp page_ids(request) do
      {:ok, %Page{rows: rows}} = OrdersTable.run(request)
      Enum.map(rows, & &1.id)
    end

    test "by a provider attribute, ties broken by key, nulls last", ids do
      assert page_ids(request(sort: [{:total_cents, :asc}])) == [ids.o4, ids.o1, ids.o2, ids.o3]
      assert page_ids(request(sort: [{:total_cents, :desc}])) == [ids.o1, ids.o2, ids.o4, ids.o3]
    end

    test "by a grain attribute", ids do
      assert page_ids(request(sort: [{:placed_on, :asc}])) == [ids.o2, ids.o4, ids.o3, ids.o1]
      assert page_ids(request(sort: [{:placed_on, :desc}])) == [ids.o1, ids.o3, ids.o2, ids.o4]
    end

    test "by several keys with mixed directions", ids do
      assert page_ids(request(sort: [{:customer_region, :desc}, {:placed_on, :asc}])) ==
               [ids.o2, ids.o4, ids.o3, ids.o1]

      assert page_ids(request(sort: [{:customer_region, :asc}, {:total_cents, :desc}])) ==
               [ids.o2, ids.o4, ids.o1, ids.o3]
    end

    test "nulls sort last in both directions, ties broken by key", ids do
      # Ann (orders o1 and o3) has no region.
      assert page_ids(request(sort: [{:customer_region, :asc}])) ==
               [ids.o2, ids.o4, ids.o1, ids.o3]

      assert page_ids(request(sort: [{:customer_region, :desc}])) ==
               [ids.o2, ids.o4, ids.o1, ids.o3]
    end

    test "with paging: has_more is right, and cursors are withheld until step 4", ids do
      assert {:ok, %Page{rows: rows, has_more: true, next_cursor: nil, prev_cursor: nil}} =
               OrdersTable.run(request(sort: [{:total_cents, :desc}], page_size: 3))

      assert Enum.map(rows, & &1.id) == [ids.o1, ids.o2, ids.o4]
    end

    test "a cursor with a sort is rejected until step 4" do
      {:ok, %Page{next_cursor: token}} = OrdersTable.run(request(page_size: 1))

      assert {:error, {:unsupported, :cursor_with_sort}} =
               OrdersTable.run(request(sort: [{:total_cents, :asc}], cursor: {:after, token}))
    end
  end

  describe "defining providers" do
    test "join_key and attributes are required, binding can't be :grain" do
      assert_raise ArgumentError, ~r/requires :join_key/, fn ->
        Code.compile_string(
          "defmodule P1 do use QueryTables.AttributeProvider, attributes: [:a] end"
        )
      end

      assert_raise ArgumentError, ~r/requires :attributes/, fn ->
        Code.compile_string("defmodule P2 do use QueryTables.AttributeProvider, join_key: :k end")
      end

      assert_raise ArgumentError, ~r/:grain is reserved/, fn ->
        Code.compile_string(
          "defmodule P3 do use QueryTables.AttributeProvider, join_key: :k, binding: :grain, attributes: [:a] end"
        )
      end

      assert_raise ArgumentError, ~r/join key :k cannot be an attribute/, fn ->
        Code.compile_string(
          "defmodule P4 do use QueryTables.AttributeProvider, join_key: :k, attributes: [:k] end"
        )
      end
    end

    test "the binding defaults to the snake-cased module name" do
      assert OrderTotals.binding() == :order_totals
      assert QueryTables.Test.OrderCustomer.binding() == :cust
    end

    test "an attribute name provided twice is rejected" do
      defmodule DupTotals do
        use QueryTables.AttributeProvider, join_key: :order_id, attributes: [:total_cents]
        def query(_), do: raise("not run")
      end

      defmodule DupTable do
        use QueryTables.Table,
          grain: QueryTables.Test.OrdersGrain,
          repo: QueryTables.Test.Repo,
          attributes: [OrderTotals, DupTotals]
      end

      assert_raise ArgumentError,
                   ~r/:total_cents is provided by both .*OrderTotals.* and .*DupTotals/,
                   fn ->
                     DupTable.run(request(select: [:total_cents]))
                   end
    end
  end

  describe "assert_unique_per_key!/3" do
    alias QueryTables.AttributeProvider

    test "passes for a provider that pre-aggregates" do
      assert :ok = AttributeProvider.assert_unique_per_key!(OrderTotals, Repo)
    end

    test "raises, naming the key, for a provider that fans out" do
      order_with_items!(customer!(), [{1, 1}, {1, 2}])

      assert_raise AttributeProvider.DuplicateKeyError, ~r/FannedOutItems.*order_id/, fn ->
        AttributeProvider.assert_unique_per_key!(FannedOutItems, Repo)
      end
    end
  end
end
