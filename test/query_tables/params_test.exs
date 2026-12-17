defmodule QueryTables.ParamsTest do
  use QueryTables.DataCase, async: true

  alias QueryTables.{Page, Request}
  alias QueryTables.Test.OrdersTable

  defp from_params(params, opts \\ []), do: Request.from_params(OrdersTable, params, opts)

  describe "from_params/3" do
    test "empty params give the defaults" do
      assert {:ok, %Request{} = request} = from_params(%{})
      assert request == Request.new()
    end

    test "builds every part of a request" do
      params = %{
        "select" => "status, total_cents",
        "sort" => "total_cents:desc,placed_on",
        "filters" => %{
          "status" => ["open", "shipped"],
          "placed" => %{"from" => "2026-01-01", "to" => "2026-03-31"},
          "total" => %{"min" => "100", "max" => ""},
          "customer" => "ann"
        },
        "page_size" => "10",
        "after" => "TOKEN",
        "count" => "none",
        "facet_opts" => %{"status" => %{"search" => "op", "limit" => "5"}}
      }

      assert {:ok, request} = from_params(params)

      assert request == %Request{
               select: [:status, :total_cents],
               sort: [total_cents: :desc, placed_on: :asc],
               filters: %{
                 status: ["open", "shipped"],
                 placed: {~D[2026-01-01], ~D[2026-03-31]},
                 total: {100, nil},
                 customer: "ann"
               },
               page_size: 10,
               cursor: {:after, "TOKEN"},
               count: :none,
               facet_opts: %{status: %{search: "op", limit: 5}}
             }
    end

    test "select and sort accept lists as well as comma-separated strings" do
      assert {:ok,
              %Request{select: [:status, :item_count], sort: [placed_on: :desc, status: :asc]}} =
               from_params(%{
                 "select" => ["status", "item_count"],
                 "sort" => ["placed_on:desc", "status:asc"]
               })

      assert {:ok, %Request{select: []}} = from_params(%{"select" => ""})
    end

    test "unknown names are reported as the strings given, and no atoms are created" do
      name = "no_such_attribute_#{System.unique_integer([:positive])}"

      assert {:error, {:unknown_attribute, ^name}} = from_params(%{"select" => name})
      assert {:error, {:unknown_attribute, ^name}} = from_params(%{"sort" => name})
      assert {:error, {:unknown_filter, ^name}} = from_params(%{"filters" => %{name => "x"}})
      assert {:error, {:unknown_filter, ^name}} = from_params(%{"facet_opts" => %{name => %{}}})

      assert_raise ArgumentError, fn -> String.to_existing_atom(name) end
    end

    test "malformed params are errors, not raises" do
      assert {:error, :invalid_params} = Request.from_params(OrdersTable, "nope")
      assert {:error, {:invalid_param, :select, 5}} = from_params(%{"select" => 5})
      assert {:error, {:invalid_param, :sort, [1]}} = from_params(%{"sort" => [1]})
      assert {:error, {:invalid_param, :filters, "x"}} = from_params(%{"filters" => "x"})
      assert {:error, {:invalid_param, :facet_opts, "x"}} = from_params(%{"facet_opts" => "x"})
      assert {:error, {:invalid_sort, "status:up"}} = from_params(%{"sort" => "status:up"})
      assert {:error, {:invalid_sort, "a:asc:x"}} = from_params(%{"sort" => "a:asc:x"})
    end

    test "other params are ignored" do
      assert {:ok, request} = from_params(%{"_csrf_token" => "x", "page" => "2", :atom_key => 1})
      assert request == Request.new()
    end
  end

  describe "paging params" do
    test "page_size is a positive integer within the maximum" do
      assert {:ok, %Request{page_size: 7}} = from_params(%{"page_size" => "7"})
      assert {:ok, %Request{page_size: 7}} = from_params(%{"page_size" => 7})
      assert {:ok, %Request{page_size: 100}} = from_params(%{"page_size" => "100"})

      for bad <- ["0", "-1", "abc", "7.5", "7x", "", 0, 7.5, nil, "101"], bad != nil do
        assert {:error, {:invalid_page_size, ^bad}} = from_params(%{"page_size" => bad})
      end

      assert {:error, {:invalid_page_size, "51"}} =
               from_params(%{"page_size" => "51"}, max_page_size: 50)

      assert {:ok, %Request{page_size: 5_000}} =
               from_params(%{"page_size" => "5000"}, max_page_size: :infinity)
    end

    test "after and before are cursors; blank means none; both is an error" do
      assert {:ok, %Request{cursor: {:after, "t"}}} = from_params(%{"after" => "t"})
      assert {:ok, %Request{cursor: {:before, "t"}}} = from_params(%{"before" => "t"})
      assert {:ok, %Request{cursor: nil}} = from_params(%{"after" => "", "before" => nil})

      assert {:ok, %Request{cursor: {:before, "b"}}} =
               from_params(%{"after" => "", "before" => "b"})

      assert {:error, :invalid_cursor} = from_params(%{"after" => "a", "before" => "b"})
      assert {:error, :invalid_cursor} = from_params(%{"after" => 5})
    end

    test "count" do
      assert {:ok, %Request{count: :exact}} = from_params(%{"count" => "exact"})
      assert {:ok, %Request{count: :none}} = from_params(%{"count" => "none"})
      assert {:error, {:invalid_count, "estimate"}} = from_params(%{"count" => "estimate"})
    end

    test "facet options: limit is an integer, other names must be existing atoms" do
      assert {:ok, %Request{facet_opts: %{status: %{limit: 3, search: "x"}}}} =
               from_params(%{"facet_opts" => %{"status" => %{"limit" => 3, "search" => "x"}}})

      assert {:error, {:invalid_facet_opts, :status, {:invalid_limit, "0"}}} =
               from_params(%{"facet_opts" => %{"status" => %{"limit" => "0"}}})

      assert {:error, {:invalid_facet_opts, :status, {:expected_a_map, "x"}}} =
               from_params(%{"facet_opts" => %{"status" => "x"}})

      key = "never_an_atom_#{System.unique_integer([:positive])}"

      assert {:error, {:invalid_facet_opts, :status, {:unknown_option, ^key}}} =
               from_params(%{"facet_opts" => %{"status" => %{key => "x"}}})
    end
  end

  describe "casting filter values" do
    test "blank values leave the filter inactive" do
      assert {:ok, %Request{filters: filters}} =
               from_params(%{"filters" => %{"status" => "", "customer" => nil, "total" => ""}})

      assert filters == %{}
    end

    test "InSet: one string or a list, blanks dropped, typed by :type, null kept" do
      assert {:ok, %Request{filters: %{status: ["open"]}}} =
               from_params(%{"filters" => %{"status" => "open"}})

      assert {:ok, %Request{filters: %{status: ["open"]}}} =
               from_params(%{"filters" => %{"status" => ["", "open"]}})

      assert {:ok, %Request{filters: %{customer_ids: [1, 22]}}} =
               from_params(%{"filters" => %{"customer_ids" => ["1", "22"]}})

      assert {:ok, %Request{filters: %{region: ["EU", nil]}}} =
               from_params(%{"filters" => %{"region" => ["EU", nil]}})

      assert {:error, {:invalid_filter_value, :customer_ids, :invalid_value}} =
               from_params(%{"filters" => %{"customer_ids" => ["1", "x"]}})

      assert {:error, {:invalid_filter_value, :status, :expected_a_list}} =
               from_params(%{"filters" => %{"status" => %{"a" => "b"}}})
    end

    test "DateRange and NumericRange: maps with blank or missing ends open" do
      assert {:ok, %Request{filters: %{placed: {~D[2026-01-01], nil}, total: {nil, 5}}}} =
               from_params(%{
                 "filters" => %{
                   "placed" => %{"from" => "2026-01-01"},
                   "total" => %{"min" => "", "max" => "5"}
                 }
               })

      assert {:error, {:invalid_filter_value, :placed, :invalid_value}} =
               from_params(%{"filters" => %{"placed" => %{"from" => "yesterday"}}})

      assert {:error, {:invalid_filter_value, :total, :invalid_value}} =
               from_params(%{"filters" => %{"total" => %{"max" => "1.5"}}})

      assert {:error, {:invalid_filter_value, :placed, :expected_a_range}} =
               from_params(%{"filters" => %{"placed" => "2026-01-01"}})
    end

    test "Ilike takes a string" do
      assert {:error, {:invalid_filter_value, :customer, :expected_a_string}} =
               from_params(%{"filters" => %{"customer" => ["a"]}})
    end

    test "a filter without cast/2 passes the raw value through to be validated on run" do
      assert {:ok, %Request{filters: %{has_items: "yes"}} = request} =
               from_params(%{"filters" => %{"has_items" => "yes"}})

      assert {:error, {:invalid_filter_value, :has_items, :expected_a_boolean}} =
               OrdersTable.run(request)
    end
  end

  test "Table.attributes/0 lists every attribute, grain first-class and providers alike" do
    names = Enum.map(OrdersTable.attributes(), & &1.name)
    assert names == Enum.sort(names)

    assert [
             :customer_id,
             :customer_name,
             :customer_region,
             :item_count,
             :placed_on,
             :status,
             :total_cents
           ] == names
  end

  test "end to end: params to a request, paged through with the returned cursors" do
    ann = customer!(%{name: "Ann"})

    for i <- 1..5,
        do:
          order_with_items!(ann, [{i, 100}], %{
            status: if(rem(i, 2) == 0, do: "even", else: "odd")
          })

    order_with_items!(customer!(%{name: "Bob"}), [{1, 1}], %{status: "odd"})

    params = %{
      "select" => "status,total_cents",
      "sort" => "total_cents:desc",
      "filters" => %{"customer" => "ann", "total" => %{"min" => "200"}},
      "page_size" => "2"
    }

    assert {:ok, request} = from_params(params)
    assert {:ok, %Page{rows: page1, total: 4, next_cursor: next}} = OrdersTable.run(request)
    assert Enum.map(page1, & &1.total_cents) == [500, 400]

    assert {:ok, request} = from_params(Map.put(params, "after", next))

    assert {:ok, %Page{rows: page2, has_more: false, prev_cursor: prev}} =
             OrdersTable.run(request)

    assert Enum.map(page2, & &1.total_cents) == [300, 200]

    assert {:ok, request} = from_params(Map.put(params, "before", prev))
    assert {:ok, %Page{rows: ^page1}} = OrdersTable.run(request)

    assert {:ok, request} =
             from_params(Map.put(params, "facet_opts", %{"status" => %{"search" => "ev"}}))

    assert {:ok, %{status: %{options: [%{value: "even", count: 2}]}}} =
             OrdersTable.facets(request, %{}, [:status])
  end
end
