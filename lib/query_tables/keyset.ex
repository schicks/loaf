defmodule QueryTables.Keyset do
  @moduledoc false
  # Ordering and keyset (seek) predicates over a sort made of columns.
  #
  # A column is `{source, name, dir}` where `source` is `:grain` or an Attribute
  # Provider module. The last column is always the grain key, ascending, so the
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

  import Ecto.Query

  @type column :: {:grain | module, atom, :asc | :desc}
  @type kind :: :after | :before

  @doc "Orders forward, or exactly reversed when paging `:backward`."
  def order(query, columns, :forward) do
    Enum.reduce(columns, query, fn {source, name, dir}, query ->
      binding = binding_of(source)
      dir = if dir == :asc, do: :asc_nulls_last, else: :desc_nulls_last
      order_by(query, [{^dir, field(as(^binding), ^name)}])
    end)
  end

  def order(query, columns, :backward) do
    Enum.reduce(columns, query, fn {source, name, dir}, query ->
      binding = binding_of(source)
      dir = if dir == :asc, do: :desc_nulls_first, else: :asc_nulls_first
      order_by(query, [{^dir, field(as(^binding), ^name)}])
    end)
  end

  @doc """
  Restricts to rows strictly after (`:after`) or before (`:before`) the boundary
  `values`, one per column, in the sort order.
  """
  @spec seek(Ecto.Query.t(), [column], [term], kind) :: Ecto.Query.t()
  def seek(query, columns, values, kind) do
    {disjuncts, _equalities} =
      columns
      |> Enum.zip(values)
      |> Enum.reduce({[], []}, fn {column, value}, {disjuncts, equalities} ->
        equalities_so_far = Enum.reverse(equalities)

        disjuncts =
          case strictly(column, value, kind) do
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

  # `column` is strictly after/before `value`. nil when nothing can be.
  defp strictly({_source, _name, _dir}, nil, :after), do: nil

  defp strictly({source, name, :asc}, value, :after) do
    binding = binding_of(source)
    dynamic([], field(as(^binding), ^name) > ^value or is_nil(field(as(^binding), ^name)))
  end

  defp strictly({source, name, :desc}, value, :after) do
    binding = binding_of(source)
    dynamic([], field(as(^binding), ^name) < ^value or is_nil(field(as(^binding), ^name)))
  end

  # Before a null: every non-null value (nulls are last, whichever the direction).
  defp strictly({source, name, _dir}, nil, :before) do
    binding = binding_of(source)
    dynamic([], not is_nil(field(as(^binding), ^name)))
  end

  defp strictly({source, name, :asc}, value, :before) do
    binding = binding_of(source)
    dynamic([], field(as(^binding), ^name) < ^value)
  end

  defp strictly({source, name, :desc}, value, :before) do
    binding = binding_of(source)
    dynamic([], field(as(^binding), ^name) > ^value)
  end

  defp equal({source, name, _dir}, nil) do
    binding = binding_of(source)
    dynamic([], is_nil(field(as(^binding), ^name)))
  end

  defp equal({source, name, _dir}, value) do
    binding = binding_of(source)
    dynamic([], field(as(^binding), ^name) == ^value)
  end

  defp all([first | rest]), do: Enum.reduce(rest, first, &dynamic(^&2 and ^&1))
  defp any([first | rest]), do: Enum.reduce(rest, first, &dynamic(^&2 or ^&1))

  defp binding_of(:grain), do: :grain
  defp binding_of(provider), do: provider.binding()
end
