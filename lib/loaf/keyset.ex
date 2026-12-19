defmodule Loaf.Keyset do
  @moduledoc false
  # Ordering and keyset (seek) predicates over a sort made of columns.
  #
  # A column is `{source, name, dir}` where `source` is `:grain`, an Attribute
  # Provider module, `{:binding, name}` for a named binding of any other query
  # (a Multigrain's outer query), or `{:expr, dynamic}` / `{:expr, dynamic, type}`
  # for a computed value (a Multigrain branch's type ordinal and key), in which case
  # `name` only labels the column and boundary values are bound as `type`. The last column is always the grain key, ascending, so the
  # order is total (ADR 0003). Nulls sort last in both directions.
  #
  # The predicate is an expanded OR/AND chain rather than a row-value comparison
  # because row values cannot express mixed directions or NULLs. For columns
  # c1..cn and boundary values v1..vn, the rows strictly after the boundary are
  #
  #     (c1 after v1) OR (c1 = v1 AND c2 after v2) OR ... OR (c1 = v1 AND ... AND cn after vn)
  #
  # where "after" and "=" are NULL-aware. All boundary values are bound as
  # parameters; column names never come from a cursor.
  #
  # Two things keep deep pages index-friendly, and both need to know which columns
  # are never null (`non_null:`, a list of column positions; the grain key always is):
  #
  #   * A never-null column is compared as a plain range. `id > v OR id IS NULL` is
  #     not a range an index can answer, so each page would read every row before the
  #     cursor.
  #   * The OR chain alone is not an index condition either, so `seek/5` also adds a
  #     redundant range bound on the first column, which an index on it can use. It
  #     is only sound when it cannot exclude rows the chain keeps: paging `:before` a
  #     non-null value (nulls sort last, so none come before it), or paging `:after`
  #     one when that column is never null.

  import Ecto.Query

  @type source ::
          :grain
          | module
          | {:binding, atom}
          | {:expr, Ecto.Query.dynamic_expr()}
          | {:expr, Ecto.Query.dynamic_expr(), Ecto.Type.t()}
  @type column :: {source, atom, :asc | :desc}
  @type kind :: :after | :before

  @doc "Orders forward, or exactly reversed when paging `:backward`."
  def order(query, columns, :forward) do
    order_by(
      query,
      ^Enum.map(columns, fn {source, name, dir} ->
        {if(dir == :asc, do: :asc_nulls_last, else: :desc_nulls_last), expr(source, name)}
      end)
    )
  end

  def order(query, columns, :backward) do
    order_by(
      query,
      ^Enum.map(columns, fn {source, name, dir} ->
        {if(dir == :asc, do: :desc_nulls_first, else: :asc_nulls_first), expr(source, name)}
      end)
    )
  end

  @doc """
  Restricts to rows strictly after (`:after`) or before (`:before`) the boundary
  `values`, one per column, in the sort order.

  `non_null:` lists the positions (from 0) of columns that are never null. Those
  skip the null-aware branches, and when position 0 is among them paging `:after`
  also gets the first-column bound.
  """
  @spec seek(Ecto.Query.t(), [column], [term], kind, keyword) :: Ecto.Query.t()
  def seek(query, columns, values, kind, opts \\ []) do
    non_null = Keyword.get(opts, :non_null, [])

    # With one column the chain is already that range.
    query =
      if match?([_], columns),
        do: query,
        else: bound(query, hd(columns), hd(values), kind, 0 in non_null)

    {disjuncts, _equalities} =
      columns
      |> Enum.zip(values)
      |> Enum.with_index()
      |> Enum.reduce({[], []}, fn {{column, value}, index}, {disjuncts, equalities} ->
        equalities_so_far = Enum.reverse(equalities)

        disjuncts =
          case strictly(column, value, kind, index in non_null) do
            nil -> disjuncts
            condition -> [all(equalities_so_far ++ [condition]) | disjuncts]
          end

        {disjuncts, [equal(column, value) | equalities]}
      end)

    case Enum.reverse(disjuncts) do
      [] -> where(query, false)
      disjuncts -> where(query, ^any(disjuncts))
    end
  end

  # A redundant, non-strict range bound on the first column (see the header).
  defp bound(query, _column, nil, _kind, _non_null), do: query
  defp bound(query, _column, _value, :after, false), do: query

  defp bound(query, {source, name, dir}, value, kind, _non_null) do
    e = expr(source, name)

    # After a value in an ascending column, or before one in a descending column,
    # the bound is `>=`; otherwise `<=`.
    if kind == :after == (dir == :asc),
      do: where(query, ^dynamic([], ^e >= ^val(source, value))),
      else: where(query, ^dynamic([], ^e <= ^val(source, value)))
  end

  # `column` is strictly after/before `value`. nil when nothing can be.
  defp strictly({_source, _name, _dir}, nil, :after, _non_null), do: nil

  defp strictly({source, name, :asc}, value, :after, true) do
    e = expr(source, name)
    dynamic([], ^e > ^val(source, value))
  end

  defp strictly({source, name, :desc}, value, :after, true) do
    e = expr(source, name)
    dynamic([], ^e < ^val(source, value))
  end

  defp strictly({source, name, :asc}, value, :after, false) do
    e = expr(source, name)
    dynamic([], ^e > ^val(source, value) or is_nil(^e))
  end

  defp strictly({source, name, :desc}, value, :after, false) do
    e = expr(source, name)
    dynamic([], ^e < ^val(source, value) or is_nil(^e))
  end

  # Before a null: every non-null value (nulls are last, whichever the direction).
  defp strictly({source, name, _dir}, nil, :before, _non_null) do
    e = expr(source, name)
    dynamic([], not is_nil(^e))
  end

  defp strictly({source, name, :asc}, value, :before, _non_null) do
    e = expr(source, name)
    dynamic([], ^e < ^val(source, value))
  end

  defp strictly({source, name, :desc}, value, :before, _non_null) do
    e = expr(source, name)
    dynamic([], ^e > ^val(source, value))
  end

  defp equal({source, name, _dir}, nil) do
    e = expr(source, name)
    dynamic([], is_nil(^e))
  end

  defp equal({source, name, _dir}, value) do
    e = expr(source, name)
    dynamic([], ^e == ^val(source, value))
  end

  defp all([first | rest]), do: Enum.reduce(rest, first, &dynamic(^&2 and ^&1))
  defp any([first | rest]), do: Enum.reduce(rest, first, &dynamic(^&2 or ^&1))

  defp expr({:expr, dynamic}, _name), do: dynamic
  defp expr({:expr, dynamic, _type}, _name), do: dynamic

  defp expr({:binding, binding}, name),
    do: dynamic([], field(as(^binding), ^name))

  defp expr(:grain, name), do: dynamic([], field(as(:grain), ^name))

  defp expr(provider, name) do
    binding = provider.binding()
    dynamic([], field(as(^binding), ^name))
  end

  # A boundary value bound as the column's type when it has one (a uuid key on a
  # source Ecto knows no types for).
  defp val({:expr, _dynamic, type}, value), do: dynamic([], type(^value, ^type))
  defp val(_source, value), do: dynamic([], ^value)
end
