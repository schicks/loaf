defmodule QueryTables.FacetTest do
  use QueryTables.DataCase, async: true

  alias QueryTables.Request
  alias QueryTables.Test.{OrdersTable, SQL}

  defp request(fields \\ []), do: Request.new(fields)

  # Orders: o1 ann open 1250, o2 bob shipped 1250, o3 ann open (no items),
  # o4 bob cancelled 100, o5 cy shipped 60. Ann has no region.
  setup do
    ann = customer!(%{name: "Ann", region: nil})
    bob = customer!(%{name: "Bob", region: "EU"})
    cy = customer!(%{name: "Cy", region: "US"})

    o = &order_with_items!/3

    orders = %{
      o1: o.(ann, [{2, 500}, {1, 250}], %{status: "open", placed_on: ~D[2026-01-10]}),
      o2: o.(bob, [{1, 1_250}], %{status: "shipped", placed_on: ~D[2026-02-10]}),
      o3: o.(ann, [], %{status: "open", placed_on: ~D[2026-03-10]}),
      o4: o.(bob, [{1, 100}], %{status: "cancelled", placed_on: ~D[2026-03-10]}),
      o5: o.(cy, [{1, 10}, {1, 20}, {1, 30}], %{status: "shipped", placed_on: ~D[2026-04-10]})
    }

    %{ann: ann.id, bob: bob.id, cy: cy.id, o: Map.new(orders, fn {k, v} -> {k, v.id} end)}
  end

  defp facets(fields \\ [], names \\ :all) do
    assert {:ok, facets} = OrdersTable.facets(request(fields), %{}, names)
    facets
  end

  defp options(facet), do: for(%{value: v, count: c} <- facet.options, do: {v, c})

  describe "InSet facets" do
    test "count each distinct value, most frequent first, then by value" do
      status = facets()[:status]
      assert options(status) == [{"open", 2}, {"shipped", 2}, {"cancelled", 1}]
      assert status.truncated == false
      assert Enum.map(status.options, & &1.label) == ["open", "shipped", "cancelled"]
    end

    test "on a provider attribute, joining that provider, nil as a choice" do
      # ties on count are broken by value, with nulls last
      assert options(facets()[:region]) == [{"EU", 2}, {nil, 2}, {"US", 1}]
    end
  end

  describe "the Request minus the facet's own filter" do
    test "a facet ignores its own selection but respects every other filter" do
      # Selecting status "open" does not hide the other statuses...
      assert options(facets(filters: %{status: ["open"]})[:status]) ==
               [{"open", 2}, {"shipped", 2}, {"cancelled", 1}]

      # ...but a different filter narrows them: only customers in the EU.
      assert options(facets(filters: %{status: ["open"], region: ["EU"]})[:status]) ==
               [{"cancelled", 1}, {"shipped", 1}]

      # and the region facet is narrowed by status, not by region.
      assert options(facets(filters: %{status: ["shipped"], region: ["EU"]})[:region]) ==
               [{"EU", 1}, {"US", 1}]
    end

    test "facets respond to range, text and provider filters" do
      assert options(facets(filters: %{total: {1_000, nil}})[:status]) ==
               [{"open", 1}, {"shipped", 1}]

      assert options(facets(filters: %{customer: "ann"})[:status]) == [{"open", 2}]

      assert options(facets(filters: %{placed: {~D[2026-03-01], nil}})[:region]) ==
               [{"EU", 1}, {"US", 1}, {nil, 1}]
    end

    test "nil-valued filters are inactive" do
      assert facets(filters: %{status: nil, total: nil})[:status] == facets()[:status]
    end

    test "select, sort and paging in the Request are ignored", %{o: _} do
      plain = facets()

      assert plain ==
               facets(
                 select: [:status, :total_cents],
                 sort: [{:total_cents, :desc}],
                 page_size: 1,
                 cursor: {:after, "garbage"},
                 count: :none
               )
    end

    test "the grain's context scoping applies", %{ann: ann} do
      assert {:ok, %{status: status}} =
               OrdersTable.facets(request(), %{customer_id: ann}, [:status])

      assert options(status) == [{"open", 2}]
    end

    test "joins only what the other filters and the facet itself need" do
      sql = fn fields, names ->
        {{:ok, _}, [query]} =
          SQL.capture(fn -> OrdersTable.facets(request(fields), %{}, names) end)

        query
      end

      refute sql.([], [:status]) =~ "JOIN"
      refute sql.([filters: %{status: ["open"]}], [:status]) =~ "JOIN"

      # the region facet needs the customer provider for itself...
      region = sql.([], [:region])
      assert region =~ "customers"
      refute region =~ "order_items"

      # ...and another filter's provider is joined for it, once.
      status = sql.([filters: %{total: {1, nil}}], [:status])
      assert status =~ "order_items"
      refute status =~ "customers"
    end
  end

  describe "limit, truncation and search" do
    test "the limit is applied by the library and sets truncated" do
      status = facets(facet_opts: %{status: %{limit: 2}})[:status]
      assert options(status) == [{"open", 2}, {"shipped", 2}]
      assert status.truncated

      status = facets(facet_opts: %{status: %{limit: 3}})[:status]
      assert length(status.options) == 3
      refute status.truncated
    end

    test "search narrows an InSet facet to values containing the text, literally" do
      assert options(facets(facet_opts: %{status: %{search: "SHIP"}})[:status]) == [
               {"shipped", 2}
             ]

      assert options(facets(facet_opts: %{status: %{search: "%"}})[:status]) == []
      assert options(facets(facet_opts: %{status: %{search: ""}})[:status]) |> length() == 3
    end
  end

  describe "custom facets" do
    test "a custom filter supplies value, label and count" do
      assert [%{label: "Ann", count: 2}, %{label: "Bob", count: 2}, %{label: "Cy", count: 1}] =
               facets()[:customer_id].options
    end

    test "a lookup-table facet shows choices with a zero count", %{ann: ann, bob: bob, cy: cy} do
      facet = facets(filters: %{status: ["cancelled"]})[:customer_choice]

      assert [
               %{value: ^bob, label: "Bob", count: 1},
               %{value: ^ann, label: "Ann", count: 0},
               %{value: ^cy, label: "Cy", count: 0}
             ] = facet.options
    end
  end

  describe "choosing facets" do
    test ":all runs only the filters that offer facets, one result per filter" do
      assert facets() |> Map.keys() |> Enum.sort() ==
               [:customer_choice, :customer_id, :customer_ids, :region, :status]
    end

    test "a list picks just those" do
      assert facets([], [:status]) |> Map.keys() == [:status]
      assert facets([], []) == %{}
    end

    test "each facet is its own query" do
      {{:ok, _}, queries} =
        SQL.capture(fn -> OrdersTable.facets(request(), %{}, [:status, :region]) end)

      assert length(queries) == 2
    end
  end

  describe "errors" do
    test "naming a filter that offers no facets, or an unknown one" do
      assert {:error, {:no_facets, :placed}} =
               OrdersTable.facets(request(), %{}, [:status, :placed])

      assert {:error, {:unknown_filter, :nope}} = OrdersTable.facets(request(), %{}, [:nope])

      assert {:error, {:invalid_facet_names, :status}} =
               OrdersTable.facets(request(), %{}, :status)
    end

    test "invalid request filters are reported as for run/3" do
      assert {:error, {:unknown_filter, :nope}} = OrdersTable.facets(request(filters: %{nope: 1}))

      assert {:error, {:invalid_filter_value, :status, :expected_a_list}} =
               OrdersTable.facets(request(filters: %{status: "open"}))
    end

    test "invalid facet options" do
      for {opts, reason} <- [
            {%{status: %{limit: 0}}, {:invalid_limit, 0}},
            {%{status: %{limit: "5"}}, {:invalid_limit, "5"}},
            {%{status: :nope}, {:expected_a_map, :nope}}
          ] do
        assert {:error, {:invalid_facet_opts, :status, ^reason}} =
                 OrdersTable.facets(request(facet_opts: opts), %{}, [:status])
      end

      assert {:error, {:invalid_facet_opts, :nope}} =
               OrdersTable.facets(request(facet_opts: :nope), %{}, [:status])
    end

    test "facet options for other filters are not validated when not asked for" do
      assert {:ok, %{status: _}} =
               OrdersTable.facets(request(facet_opts: %{region: %{limit: 0}}), %{}, [:status])
    end
  end

  test "the repo can be overridden per call" do
    assert_raise UndefinedFunctionError, ~r/NoSuchRepo/, fn ->
      OrdersTable.facets(request(), %{}, :all, repo: NoSuchRepo)
    end
  end
end
