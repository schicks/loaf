defmodule Loaf.MultigrainTest do
  use Loaf.DataCase, async: true

  import Ecto.Query

  alias Loaf.{Page, Request}
  alias Loaf.Test.Timeline

  defp request(fields \\ []), do: Request.new(fields)

  # Orders (integer keys) and refunds (uuid keys) over three dates:
  #   jan 10: order o1 (status open, total 3000)
  #   jan 15: order o2 (shipped, 1000) and refund r1 (paid, 500), a tie on the date
  #   jan 20: refund r2 (pending, 2500)
  setup do
    customer = customer!()

    o1 = order_with_items!(customer, [{3, 1_000}], %{placed_on: ~D[2026-01-10], status: "open"})

    o2 =
      order_with_items!(customer, [{1, 1_000}], %{placed_on: ~D[2026-01-15], status: "shipped"})

    r1 = refund!(customer, %{placed_on: ~D[2026-01-15], status: "paid", total_cents: 500})
    r2 = refund!(customer, %{placed_on: ~D[2026-01-20], status: "pending", total_cents: 2_500})

    %{customer: customer, o1: o1, o2: o2, r1: r1, r2: r2}
  end

  defp ids(%Page{rows: rows}), do: Enum.map(rows, & &1.id)

  describe "run/3" do
    test "combines every member into one list in the default sort, with unique ids", c do
      assert {:ok, %Page{total: 4, has_more: false} = page} = Timeline.run(request())

      # Newest first. The tie on jan 15 breaks by member order: orders before refunds.
      assert ids(page) == [
               {:refunds, c.r2.id},
               {:orders, c.o2.id},
               {:refunds, c.r1.id},
               {:orders, c.o1.id}
             ]
    end

    test "ids carry the native key of each member" do
      assert {:ok, page} = Timeline.run(request())

      for {tag, key} <- ids(page) do
        case tag do
          :orders -> assert is_integer(key)
          :refunds -> assert {:ok, _} = Ecto.UUID.cast(key)
        end
      end
    end

    test "returns selected shared attributes, from a provider in one member and the grain in another",
         c do
      assert {:ok, page} = Timeline.run(request(select: [:status, :total_cents, :placed_on]))

      assert page.rows == [
               %{
                 id: {:refunds, c.r2.id},
                 status: "pending",
                 total_cents: 2_500,
                 placed_on: ~D[2026-01-20]
               },
               %{
                 id: {:orders, c.o2.id},
                 status: "shipped",
                 total_cents: 1_000,
                 placed_on: ~D[2026-01-15]
               },
               %{
                 id: {:refunds, c.r1.id},
                 status: "paid",
                 total_cents: 500,
                 placed_on: ~D[2026-01-15]
               },
               %{
                 id: {:orders, c.o1.id},
                 status: "open",
                 total_cents: 3_000,
                 placed_on: ~D[2026-01-10]
               }
             ]
    end

    test "a request's sort replaces the default, with ties broken by member order then key",
         c do
      assert {:ok, page} = Timeline.run(request(sort: [total_cents: :asc]))

      assert ids(page) == [
               {:refunds, c.r1.id},
               {:orders, c.o2.id},
               {:refunds, c.r2.id},
               {:orders, c.o1.id}
             ]
    end

    test "sorting by the type attribute follows member order" do
      assert {:ok, page} =
               Timeline.run(request(select: [:type], sort: [type: :desc, placed_on: :asc]))

      assert Enum.map(page.rows, & &1.type) == [:refunds, :refunds, :orders, :orders]
      assert {:ok, page} = Timeline.run(request(select: [:type], sort: [type: :asc]))
      assert Enum.map(page.rows, & &1.type) == [:orders, :orders, :refunds, :refunds]
    end

    test "a tie on every sort column falls back to the key's own order, not its text" do
      customer = customer!()
      same = %{placed_on: ~D[2030-01-01]}
      # Text order would put 100000000 and 10000001 before 9000002.
      for id <- [9_000_010, 100_000_000, 9_000_002, 10_000_001],
          do: order!(customer, Map.put(same, :id, id))

      assert {:ok, page} =
               Timeline.run(request(sort: [placed_on: :asc]), %{customer_id: customer.id})

      assert for({:orders, key} <- ids(page), do: key) == [
               9_000_002,
               9_000_010,
               10_000_001,
               100_000_000
             ]

      # And paging through them by cursor keeps that order.
      assert [9_000_002, 9_000_010, 10_000_001, 100_000_000] ==
               walk_keys(request(sort: [placed_on: :asc], page_size: 1), customer.id)
    end

    test "context scopes every member, and the total", c do
      other = customer!()
      order!(other)
      refund!(other)

      assert {:ok, %Page{total: 4}} = Timeline.run(request(), %{customer_id: c.customer.id})
      assert {:ok, %Page{total: 2}} = Timeline.run(request(), %{customer_id: other.id})
    end

    test "count: :none skips the total" do
      assert {:ok, %Page{total: nil, rows: [_, _, _, _]}} = Timeline.run(request(count: :none))
    end

    test "an empty multigrain gives an empty page" do
      assert {:ok, %Page{rows: [], total: 0, next_cursor: nil, prev_cursor: nil}} =
               Timeline.run(request(), %{customer_id: -1})
    end
  end

  describe "filters" do
    test "a shared filter reaches every member's own filter", c do
      assert {:ok, page} = Timeline.run(request(filters: %{status: ["open", "paid"]}))
      assert ids(page) == [{:refunds, c.r1.id}, {:orders, c.o1.id}]
      assert page.total == 2
    end

    test "filters stack, and a filter on a provider attribute works for the member that has one",
         c do
      filters = %{placed: {~D[2026-01-12], nil}, total: {1_000, 2_500}}
      assert {:ok, %Page{total: 2} = page} = Timeline.run(request(filters: filters))
      assert ids(page) == [{:refunds, c.r2.id}, {:orders, c.o2.id}]
    end

    test "the type filter leaves out members that are not listed", c do
      assert {:ok, %Page{total: 2} = page} = Timeline.run(request(filters: %{type: [:refunds]}))
      assert ids(page) == [{:refunds, c.r2.id}, {:refunds, c.r1.id}]
    end

    test "an empty type filter restricts nothing" do
      assert {:ok, %Page{total: 4}} = Timeline.run(request(filters: %{type: []}))
    end

    test "unknown tags in the type filter are an error" do
      assert {:error, {:invalid_filter_value, :type, {:unknown_tags, [:nope]}}} =
               Timeline.run(request(filters: %{type: [:nope]}))
    end

    test "a bad value is an error even when the type filter leaves that member out" do
      assert {:error, {:invalid_filter_value, :status, :expected_a_list}} =
               Timeline.run(request(filters: %{status: "open", type: [:orders]}))
    end

    test "a filter only some members have is unknown" do
      assert {:error, {:unknown_filter, :customer}} =
               Timeline.run(request(filters: %{customer: "ann"}))
    end
  end

  describe "request errors" do
    test "unknown, unselectable and unsortable attributes" do
      assert {:error, {:unknown_attribute, :nope}} = Timeline.run(request(select: [:nope]))

      assert {:error, {:unknown_attribute, :customer_id}} =
               Timeline.run(request(select: [:customer_id]))

      assert {:error, {:unsortable_attribute, :status}} =
               Timeline.run(request(sort: [status: :asc]))
    end

    test "page size and count" do
      assert {:error, {:invalid_page_size, 0}} = Timeline.run(request(page_size: 0))
      assert {:error, {:invalid_count, :all}} = Timeline.run(request(count: :all))
    end
  end

  defp walk_keys(request, customer_id, acc \\ []) do
    {:ok, page} = Timeline.run(request, %{customer_id: customer_id})
    acc = acc ++ for({:orders, key} <- ids(page), do: key)

    case page.next_cursor do
      nil -> acc
      token -> walk_keys(%{request | cursor: {:after, token}}, customer_id, acc)
    end
  end

  describe "paging" do
    # Eight orders and eight refunds over four dates, so that ties are everywhere.
    setup %{customer: customer} do
      for i <- 1..8 do
        date = Date.add(~D[2026-02-01], rem(i, 4))
        order!(customer, %{placed_on: date})
        refund!(customer, %{placed_on: date})
      end

      :ok
    end

    defp walk(request, acc \\ []) do
      {:ok, page} = Timeline.run(request)
      acc = acc ++ ids(page)

      case page.next_cursor do
        nil -> acc
        token -> walk(%{request | cursor: {:after, token}}, acc)
      end
    end

    test "walking forward by cursor visits every row once, in the unpaged order" do
      {:ok, all} = Timeline.run(request(page_size: 100))
      assert length(ids(all)) == 20

      for sort <- [[], [total_cents: :asc], [type: :desc], [placed_on: :asc, total_cents: :desc]] do
        {:ok, unpaged} = Timeline.run(request(sort: sort, page_size: 100))
        assert walk(request(sort: sort, page_size: 3)) == ids(unpaged), "sort #{inspect(sort)}"
      end
    end

    test "walking backward reverses it" do
      {:ok, all} = Timeline.run(request(page_size: 100))
      {:ok, first} = Timeline.run(request(page_size: 7))
      {:ok, second} = Timeline.run(request(page_size: 7, cursor: {:after, first.next_cursor}))
      assert second.prev_cursor

      {:ok, back} = Timeline.run(request(page_size: 7, cursor: {:before, second.prev_cursor}))
      assert ids(back) == ids(first)
      assert back.prev_cursor == nil
      assert ids(first) ++ ids(second) == Enum.take(ids(all), 14)
    end

    test "has_more and the total reflect the whole multigrain, not the page" do
      assert {:ok, %Page{total: 20, has_more: true, prev_cursor: nil, next_cursor: token}} =
               Timeline.run(request(page_size: 5))

      assert is_binary(token)
    end

    test "branches order and seek on the native key, as plain ranges, never on its text" do
      {:ok, page} = Timeline.run(request(page_size: 2))

      {{:ok, _}, sqls} =
        Loaf.Test.SQL.capture(fn ->
          Timeline.run(request(page_size: 2, cursor: {:after, page.next_cursor}, count: :none))
        end)

      assert [sql] = sqls
      refute sql =~ ~r/IS NULL/i
      refute sql =~ "::text"
    end

    test "a cursor is rejected when the sort changes" do
      {:ok, page} = Timeline.run(request(page_size: 2))

      assert {:error, :invalid_cursor} =
               Timeline.run(
                 request(sort: [total_cents: :asc], cursor: {:after, page.next_cursor})
               )
    end
  end

  describe "detail attributes" do
    setup c do
      Loaf.Test.Repo.update_all(
        from(r in Loaf.Test.Refund, where: r.id == ^c.r1.id),
        set: [approver: "dana"]
      )

      :ok
    end

    test "a Member's own attributes are nested under details, on that Member's rows only", c do
      name = c.customer.name

      assert {:ok, page} = Timeline.run(request(select: [:status, :approver, :customer_name]))

      assert page.rows == [
               %{id: {:refunds, c.r2.id}, status: "pending", details: %{approver: nil}},
               %{id: {:orders, c.o2.id}, status: "shipped", details: %{customer_name: name}},
               %{id: {:refunds, c.r1.id}, status: "paid", details: %{approver: "dana"}},
               %{id: {:orders, c.o1.id}, status: "open", details: %{customer_name: name}}
             ]
    end

    test "a row has no details key when none of the selected ones are its Member's", c do
      assert {:ok, page} = Timeline.run(request(select: [:approver]))

      assert page.rows == [
               %{id: {:refunds, c.r2.id}, details: %{approver: nil}},
               %{id: {:orders, c.o2.id}},
               %{id: {:refunds, c.r1.id}, details: %{approver: "dana"}},
               %{id: {:orders, c.o1.id}}
             ]
    end

    test "are not read when not selected" do
      assert {:ok, page} = Timeline.run(request(select: [:status]))
      assert Enum.all?(page.rows, &(Map.keys(&1) |> Enum.sort() == [:id, :status]))
    end

    test "are read only for Members that are on the page", c do
      assert {:ok, page} =
               Timeline.run(request(select: [:approver], filters: %{type: [:refunds]}))

      assert Enum.map(page.rows, & &1.details.approver) == [nil, "dana"]
      assert ids(page) == [{:refunds, c.r2.id}, {:refunds, c.r1.id}]
    end

    test "follow the rows across pages and backward", c do
      assert {:ok, first} = Timeline.run(request(select: [:approver], page_size: 3))
      cursor = {:after, first.next_cursor}

      assert {:ok, second} =
               Timeline.run(request(select: [:approver], page_size: 3, cursor: cursor))

      assert second.rows == [%{id: {:orders, c.o1.id}}]

      cursor = {:before, second.prev_cursor}

      assert {:ok, back} =
               Timeline.run(request(select: [:approver], page_size: 3, cursor: cursor))

      assert back.rows == first.rows

      assert %{details: %{approver: "dana"}} =
               Enum.find(back.rows, &(&1.id == {:refunds, c.r1.id}))
    end

    test "respect the context", c do
      refund!(customer!(), %{approver: "erin"})

      assert {:ok, page} =
               Timeline.run(request(select: [:approver]), %{customer_id: c.customer.id})

      assert for(%{details: %{approver: approver}} <- page.rows, do: approver) == [nil, "dana"]
    end

    test "cannot be sorted by or filtered on" do
      assert {:error, {:unsortable_attribute, :approver}} =
               Timeline.run(request(sort: [approver: :asc]))

      assert {:error, {:unknown_filter, :approver}} =
               Timeline.run(request(filters: %{approver: "dana"}))
    end

    test "an attribute that is not selectable is not one" do
      assert {:error, {:unknown_attribute, :customer_id}} =
               Timeline.run(request(select: [:customer_id]))
    end

    test "can be selected from params, but not sorted by" do
      assert {:ok, %Request{select: [:approver]} = request} =
               Request.from_params(Timeline, %{"select" => "approver"})

      assert {:ok,
              %Page{rows: [%{details: %{approver: nil}}, _, %{details: %{approver: "dana"}}, _]}} =
               Timeline.run(request)

      assert {:error, {:unknown_attribute, "approver"}} =
               Request.from_params(Timeline, %{"sort" => "approver"})
    end

    test "are listed" do
      assert Timeline.details() == [
               orders: [:customer_name, :customer_region, :item_count],
               refunds: [:approver]
             ]

      assert Enum.map(Timeline.detail_attributes(), & &1.name) ==
               [:approver, :customer_name, :customer_region, :item_count]
    end
  end

  describe "the type attribute" do
    test "is selectable and holds the tag" do
      assert {:ok, page} = Timeline.run(request(select: [:type]))
      assert Enum.map(page.rows, & &1.type) |> Enum.frequencies() == %{orders: 2, refunds: 2}
    end

    test "can be renamed" do
      [{module, _}] =
        Code.compile_string("""
        defmodule Loaf.MultigrainTest.Kinds#{System.unique_integer([:positive])} do
          use Loaf.Multigrain,
            repo: Loaf.Test.Repo,
            members: [orders: Loaf.Test.OrdersTable, refunds: Loaf.Test.RefundsTable],
            attributes: [:status, :placed_on],
            filters: [:status],
            sort: [kind: :desc, placed_on: :asc],
            type_attribute: :kind
        end
        """)

      assert {:ok, page} = module.run(request(select: [:kind], filters: %{kind: [:orders]}))
      assert Enum.map(page.rows, & &1.kind) == [:orders, :orders]
    end
  end

  describe "facets/4" do
    test "lists every member in order with its label and count", c do
      assert {:ok, %{type: %{options: options, truncated: false}}} = Timeline.facets(request())

      assert options == [
               %{value: :orders, label: "Orders", count: 2},
               %{value: :refunds, label: "Money back", count: 2}
             ]

      assert c
    end

    test "counts are under the other filters, zeros included, ignoring the type filter itself" do
      request = request(filters: %{status: ["open"], type: [:refunds]})

      assert {:ok, %{type: %{options: options}}} = Timeline.facets(request)

      assert options == [
               %{value: :orders, label: "Orders", count: 1},
               %{value: :refunds, label: "Money back", count: 0}
             ]
    end

    test "only the type filter offers one" do
      assert {:ok, %{type: _}} = Timeline.facets(request(), %{}, [:type])
      assert {:error, {:no_facets, :status}} = Timeline.facets(request(), %{}, [:status])
      assert {:error, {:unknown_filter, :nope}} = Timeline.facets(request(), %{}, [:nope])
      assert {:error, {:invalid_facet_names, :type}} = Timeline.facets(request(), %{}, :type)
    end

    test "respect the context", c do
      refund!(customer!())

      assert {:ok, %{type: %{options: [%{count: 2}, %{count: 2}]}}} =
               Timeline.facets(request(), %{customer_id: c.customer.id})
    end
  end

  describe "from_params/3" do
    test "builds a request for the multigrain, with the type filter cast from tag names" do
      params = %{
        "select" => "status,type",
        "sort" => "type:desc",
        "filters" => %{"type" => ["refunds"], "status" => ["paid"]}
      }

      assert {:ok, %Request{filters: %{type: [:refunds], status: ["paid"]}} = request} =
               Request.from_params(Timeline, params)

      assert {:ok, %Page{rows: [%{type: :refunds, status: "paid"}]}} = Timeline.run(request)
    end

    test "an unknown tag is an invalid filter value" do
      assert {:error, {:invalid_filter_value, :type, _}} =
               Request.from_params(Timeline, %{"filters" => %{"type" => ["nope"]}})
    end
  end

  describe "introspection" do
    test "reports its members, attributes and filters" do
      assert [{:orders, Loaf.Test.OrdersTable, _}, {:refunds, Loaf.Test.RefundsTable, _}] =
               Timeline.members()

      assert Enum.map(Timeline.attributes(), & &1.name) == [
               :placed_on,
               :status,
               :total_cents,
               :type
             ]

      assert Enum.map(Timeline.filters(), &elem(&1, 0)) == [:status, :placed, :total, :type]
      assert Timeline.sort() == [placed_on: :desc]
    end

    test "an attribute is only sortable or selectable when every member says so" do
      attributes = Map.new(Timeline.attributes(), &{&1.name, &1})
      assert attributes.total_cents.sortable
      refute attributes.status.sortable
    end
  end
end
