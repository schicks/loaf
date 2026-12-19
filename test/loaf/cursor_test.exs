defmodule Loaf.CursorTest do
  @moduledoc """
  Keyset paging over multi-column sorts with mixed directions and nulls.

  The oracle is an in-memory sort of the data (nulls last in both directions,
  grain key ascending as the final tiebreaker). Every sort is walked forward and
  backward at several page sizes; each walk must visit every row exactly once, in
  the oracle's order.
  """
  use Loaf.DataCase, async: true

  alias Loaf.{Cursor, Page, Request}
  alias Loaf.Test.OrdersTable

  @attrs [:total_cents, :item_count, :customer_region, :placed_on]

  # {customer, [{quantity, unit_price_cents}], placed_on}. Plenty of ties and nulls:
  # total_cents ties (and is nil for orders with no items), regions are partly nil,
  # and dates repeat.
  @orders [
    {:ann, [{1, 100}], ~D[2026-01-01]},
    {:ann, [{1, 100}], ~D[2026-01-01]},
    {:ann, [], ~D[2026-01-02]},
    {:bob, [{2, 50}, {1, 20}], ~D[2026-01-02]},
    {:bob, [{1, 120}], ~D[2026-01-03]},
    {:bob, [], ~D[2026-01-03]},
    {:cy, [{3, 10}], ~D[2026-01-01]},
    {:cy, [{1, 30}], ~D[2026-01-04]},
    {:cy, [], ~D[2026-01-04]},
    {:di, [{1, 100}], ~D[2026-01-05]},
    {:di, [{4, 25}, {1, 1}], ~D[2026-01-05]},
    {:di, [], ~D[2026-01-01]},
    {:ann, [{1, 30}], ~D[2026-01-06]},
    {:bob, [{1, 30}], ~D[2026-01-06]}
  ]

  @sorts [
    [{:total_cents, :asc}],
    [{:total_cents, :desc}],
    [{:customer_region, :asc}, {:total_cents, :desc}],
    [{:customer_region, :desc}, {:placed_on, :asc}, {:total_cents, :desc}],
    [{:placed_on, :desc}],
    [{:item_count, :desc}, {:customer_region, :asc}],
    [{:placed_on, :asc}, {:customer_region, :asc}, {:item_count, :desc}, {:total_cents, :asc}]
  ]

  setup do
    customers = %{
      ann: customer!(%{name: "Ann", region: nil}),
      bob: customer!(%{name: "Bob", region: "EU"}),
      cy: customer!(%{name: "Cy", region: "US"}),
      di: customer!(%{name: "Di", region: nil})
    }

    for {who, items, placed_on} <- @orders do
      order_with_items!(Map.fetch!(customers, who), items, %{placed_on: placed_on})
    end

    {:ok, %Page{rows: rows}} =
      OrdersTable.run(Request.new(select: @attrs, page_size: 1_000, count: :none))

    assert length(rows) == length(@orders)
    %{rows: rows}
  end

  # nulls last, whichever the direction
  defp compare(nil, nil, _dir), do: :eq
  defp compare(nil, _, _dir), do: :gt
  defp compare(_, nil, _dir), do: :lt

  defp compare(a, b, dir) do
    natural =
      case {a, b} do
        {%Date{}, %Date{}} -> Date.compare(a, b)
        _ when a < b -> :lt
        _ when a > b -> :gt
        _ -> :eq
      end

    if dir == :asc, do: natural, else: flip(natural)
  end

  defp flip(:lt), do: :gt
  defp flip(:gt), do: :lt
  defp flip(:eq), do: :eq

  defp expected_ids(rows, sort) do
    rows
    |> Enum.sort(fn a, b -> compare_rows(a, b, sort ++ [{:id, :asc}]) != :gt end)
    |> Enum.map(& &1.id)
  end

  defp compare_rows(_a, _b, []), do: :eq

  defp compare_rows(a, b, [{name, dir} | rest]) do
    case compare(Map.fetch!(a, name), Map.fetch!(b, name), dir) do
      :eq -> compare_rows(a, b, rest)
      other -> other
    end
  end

  defp request(sort, page_size, extra \\ []),
    do: Request.new([sort: sort, page_size: page_size] ++ extra)

  defp walk_forward(sort, page_size, select, cursor \\ nil, acc \\ []) do
    {:ok, page} = OrdersTable.run(request(sort, page_size, select: select, cursor: cursor))
    acc = [page | acc]

    if page.has_more,
      do: walk_forward(sort, page_size, select, {:after, page.next_cursor}, acc),
      else: Enum.reverse(acc)
  end

  defp walk_backward(sort, page_size, select, cursor, acc) do
    {:ok, page} = OrdersTable.run(request(sort, page_size, select: select, cursor: cursor))
    acc = [page | acc]

    if page.prev_cursor,
      do: walk_backward(sort, page_size, select, {:before, page.prev_cursor}, acc),
      else: acc
  end

  for sort <- @sorts, page_size <- [1, 2, 3, 5, 100] do
    test "sort #{inspect(sort)} at page size #{page_size}: forward and backward walks", %{
      rows: rows
    } do
      sort = unquote(sort)
      page_size = unquote(page_size)
      expected = expected_ids(rows, sort)

      for select <- [[], @attrs] do
        forward = walk_forward(sort, page_size, select)

        assert forward |> Enum.flat_map(& &1.rows) |> Enum.map(& &1.id) == expected,
               "forward walk out of order for select #{inspect(select)}"

        assert Enum.all?(forward, &(&1.total == length(expected)))
        assert hd(forward).prev_cursor == nil
        assert List.last(forward).next_cursor == nil
        refute List.last(forward).has_more
        assert Enum.all?(Enum.drop(forward, -1), & &1.has_more)

        # Rows hold only what was asked for, plus the key.
        assert Enum.all?(Enum.flat_map(forward, & &1.rows), fn row ->
                 Map.keys(row) |> Enum.sort() == Enum.sort([:id | select])
               end)

        # Walk backward from the final page: the same pages, in reverse.
        last = List.last(forward)

        backward =
          if last.prev_cursor,
            do: walk_backward(sort, page_size, select, {:before, last.prev_cursor}, [last]),
            else: [last]

        assert Enum.map(backward, & &1.rows) == Enum.map(forward, & &1.rows)
      end
    end
  end

  test "a cursor from the middle resumes exactly after that row", %{rows: rows} do
    sort = [{:customer_region, :desc}, {:placed_on, :asc}, {:total_cents, :desc}]
    expected = expected_ids(rows, sort)

    for n <- 1..(length(expected) - 1) do
      {:ok, %Page{next_cursor: token}} = OrdersTable.run(request(sort, n))

      {:ok, %Page{rows: after_rows}} =
        OrdersTable.run(request(sort, 100, cursor: {:after, token}))

      assert Enum.map(after_rows, & &1.id) == Enum.drop(expected, n)

      {:ok, %Page{rows: before_rows}} =
        OrdersTable.run(request(sort, 100, cursor: {:before, token}))

      # `before` the boundary row's *successor* is everything up to and including
      # the page we came from; take the boundary at the page end to see it:
      assert Enum.map(before_rows, & &1.id) == Enum.take(expected, n - 1)
    end
  end

  test "a cursor is only valid for the sort it was issued for" do
    {:ok, %Page{next_cursor: token}} = OrdersTable.run(request([{:total_cents, :asc}], 2))

    for other <- [
          [],
          [{:total_cents, :desc}],
          [{:item_count, :asc}],
          [{:total_cents, :asc}, {:placed_on, :asc}]
        ] do
      assert {:error, :invalid_cursor} =
               OrdersTable.run(request(other, 2, cursor: {:after, token}))
    end

    assert {:ok, %Page{}} =
             OrdersTable.run(request([{:total_cents, :asc}], 2, cursor: {:after, token}))
  end

  test "a forged token cannot name columns or inject values", _ do
    spec = [{:total_cents, :asc}, {:id, :asc}]
    forged = Cursor.encode(["1 OR 1=1; --", 1], spec)

    assert {:error, :invalid_cursor} =
             OrdersTable.run(request([{:total_cents, :asc}], 2, cursor: {:after, forged}))

    # Wrong number of values for the sort.
    short = Cursor.encode([100], spec)

    assert {:error, :invalid_cursor} =
             OrdersTable.run(request([{:total_cents, :asc}], 2, cursor: {:after, short}))
  end

  test "the grain key is seeked as a plain range, so deep pages can use its index" do
    {:ok, %Page{next_cursor: token}} = OrdersTable.run(request([], 2))

    {{:ok, %Page{}}, [sql]} =
      Loaf.Test.SQL.capture(fn ->
        OrdersTable.run(request([], 2, cursor: {:after, token}, count: :none))
      end)

    assert sql =~ ~r/WHERE \(\w+\."id" > \$1\)/
    refute sql =~ ~r/IS NULL/i

    # a nullable sort column still gets its null-aware branches
    {:ok, %Page{next_cursor: token}} = OrdersTable.run(request([{:customer_region, :asc}], 2))

    {{:ok, %Page{}}, [sql]} =
      Loaf.Test.SQL.capture(fn ->
        OrdersTable.run(
          request([{:customer_region, :asc}], 2, cursor: {:after, token}, count: :none)
        )
      end)

    assert sql =~ ~r/IS NULL/i
  end

  test "an attribute declared nullable: false is seeked as a plain range too" do
    {:ok, %Page{next_cursor: token}} = OrdersTable.run(request([{:placed_on, :asc}], 2))

    {{:ok, %Page{}}, [sql]} =
      Loaf.Test.SQL.capture(fn ->
        OrdersTable.run(request([{:placed_on, :asc}], 2, cursor: {:after, token}, count: :none))
      end)

    refute sql =~ ~r/IS NULL/i
  end
end
