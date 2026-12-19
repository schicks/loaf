defmodule Loaf.KeysetTest do
  @moduledoc "The redundant range bound on the first sort column, and when it is safe to add."
  use Loaf.DataCase, async: true

  import Ecto.Query

  alias Loaf.Keyset
  alias Loaf.Test.Order

  defp where_sql(kind, columns, values, opts \\ []) do
    query = from(o in Order, as: :grain) |> Keyset.seek(columns, values, kind, opts)
    {sql, _params} = Ecto.Adapters.SQL.to_sql(:all, Repo, query)
    sql |> String.split(" WHERE ") |> List.last()
  end

  @columns [{:grain, :placed_on, :desc}, {:grain, :id, :asc}]
  @date ~D[2026-03-01]

  test "paging before a non-null value bounds the first column, nullable or not" do
    assert where_sql(:before, @columns, [@date, 5]) =~ ~r/^\(o0."placed_on" >= \$1\)/
    asc = [{:grain, :placed_on, :asc}, {:grain, :id, :asc}]
    assert where_sql(:before, asc, [@date, 5]) =~ ~r/^\(o0."placed_on" <= \$1\)/
  end

  test "paging after a value bounds the first column only when it is known non-null" do
    refute where_sql(:after, @columns, [@date, 5]) =~ ~r/^\(o0."placed_on" <= \$1\)/

    assert where_sql(:after, @columns, [@date, 5], first_non_null: true) =~
             ~r/^\(o0."placed_on" <= \$1\)/

    asc = [{:grain, :placed_on, :asc}, {:grain, :id, :asc}]

    assert where_sql(:after, asc, [@date, 5], first_non_null: true) =~
             ~r/^\(o0."placed_on" >= \$1\)/
  end

  test "a null boundary value adds no bound" do
    for kind <- [:after, :before] do
      sql = where_sql(kind, @columns, [nil, 5], first_non_null: true)
      refute sql =~ ~r/^\(o0."placed_on" [<>]= \$1\)/
    end
  end

  test "the bound never changes which rows come back" do
    customer = customer!()

    [_, _, boundary | _] =
      for day <- [10, 11, 11, 12, 12, 12],
          do: order!(customer, %{placed_on: Date.new!(2026, 3, day)})

    rows = fn columns, kind, opts ->
      from(o in Order, as: :grain, select: o.id, order_by: o.id)
      |> Keyset.seek(columns, [boundary.placed_on, boundary.id], kind, opts)
      |> Repo.all()
    end

    for dir <- [:asc, :desc], kind <- [:after, :before] do
      columns = [{:grain, :placed_on, dir}, {:grain, :id, :asc}]

      assert rows.(columns, kind, first_non_null: true) == rows.(columns, kind, [])
      refute rows.(columns, kind, []) == []
    end
  end
end
