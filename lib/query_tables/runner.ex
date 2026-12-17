defmodule QueryTables.Runner do
  @moduledoc false
  # Builds and executes the queries for `QueryTables.Table.run/3`.

  import Ecto.Query

  alias QueryTables.{Cursor, Page, Request}

  def run(table, %Request{} = request, context, opts) do
    grain = table.grain()
    repo = Keyword.get(opts, :repo, table.repo())
    key = grain.key()
    sort_spec = [{key, :asc}]

    with :ok <- validate_page_size(request.page_size),
         :ok <- validate_count(request.count),
         {:ok, fields} <- select_fields(grain, request.select),
         :ok <- validate_filters(request.filters),
         :ok <- validate_sort(grain, request.sort),
         {:ok, cursor} <- decode_cursor(request.cursor, sort_spec) do
      base = base_query(grain, context)

      fetch(repo, base, key, [key | fields] |> Enum.uniq(), request, cursor)
    end
  end

  defp fetch(repo, base, key, fields, request, cursor) do
    direction = direction(cursor)
    limit = request.page_size + 1

    rows =
      base
      |> select([grain: g], map(g, ^fields))
      |> keyset(key, cursor)
      |> order_by([grain: g], [{^order(direction), field(g, ^key)}])
      |> limit(^limit)
      |> repo.all()

    {rows, has_more} = trim(rows, request.page_size)
    rows = if direction == :backward, do: Enum.reverse(rows), else: rows

    {:ok,
     %Page{
       rows: rows,
       total: total(repo, base, request.count),
       has_more: has_more,
       next_cursor: next_cursor(rows, key, direction, cursor, has_more),
       prev_cursor: prev_cursor(rows, key, direction, cursor, has_more)
     }}
  rescue
    # A token that decodes but carries a value of the wrong type for the key.
    _ in [Ecto.Query.CastError, DBConnection.EncodeError] ->
      {:error, :invalid_cursor}
  end

  defp base_query(grain, context) do
    query = grain.base_query(context)

    unless Ecto.Query.has_named_binding?(query, :grain) do
      raise ArgumentError,
            "#{inspect(grain)}.base_query/1 must bind its root as the named binding :grain " <>
              "(for example `from o in Order, as: :grain`)"
    end

    exclude(query, :select)
  end

  defp total(_repo, _base, :none), do: nil
  defp total(repo, base, :exact), do: base |> exclude(:order_by) |> repo.aggregate(:count)

  defp keyset(query, _key, nil), do: query

  defp keyset(query, key, {:after, [value]}),
    do: where(query, [grain: g], field(g, ^key) > ^value)

  defp keyset(query, key, {:before, [value]}),
    do: where(query, [grain: g], field(g, ^key) < ^value)

  defp direction({:before, _}), do: :backward
  defp direction(_), do: :forward

  defp order(:forward), do: :asc
  defp order(:backward), do: :desc

  # We fetch one more row than the page size to learn whether there is more in
  # the direction of travel.
  defp trim(rows, page_size) do
    if length(rows) > page_size, do: {Enum.take(rows, page_size), true}, else: {rows, false}
  end

  # Paging forward: a next page exists iff we over-fetched; a previous page
  # exists iff we arrived via a cursor. Paging backward is the mirror image.
  defp next_cursor([], _key, _direction, _cursor, _has_more), do: nil
  defp next_cursor(rows, key, :forward, _cursor, true), do: boundary(List.last(rows), key)
  defp next_cursor(_rows, _key, :forward, _cursor, false), do: nil
  defp next_cursor(rows, key, :backward, _cursor, _has_more), do: boundary(List.last(rows), key)

  defp prev_cursor([], _key, _direction, _cursor, _has_more), do: nil
  defp prev_cursor(_rows, _key, :forward, nil, _has_more), do: nil
  defp prev_cursor(rows, key, :forward, _cursor, _has_more), do: boundary(hd(rows), key)
  defp prev_cursor(rows, key, :backward, _cursor, true), do: boundary(hd(rows), key)
  defp prev_cursor(_rows, _key, :backward, _cursor, false), do: nil

  # A token is just a position; the caller chooses `{:after, token}` or
  # `{:before, token}` when using it.
  defp boundary(row, key), do: Cursor.encode([Map.fetch!(row, key)], [{key, :asc}])

  defp validate_page_size(n) when is_integer(n) and n > 0, do: :ok
  defp validate_page_size(n), do: {:error, {:invalid_page_size, n}}

  defp validate_count(count) when count in [:exact, :none], do: :ok
  defp validate_count(count), do: {:error, {:invalid_count, count}}

  defp select_fields(grain, names) do
    known = Map.new(grain.attributes(), &{&1.name, &1})

    Enum.reduce_while(names, {:ok, []}, fn name, {:ok, acc} ->
      case known do
        %{^name => %{selectable: true}} -> {:cont, {:ok, [name | acc]}}
        %{^name => _} -> {:halt, {:error, {:unselectable_attribute, name}}}
        _ -> {:halt, {:error, {:unknown_attribute, name}}}
      end
    end)
    |> case do
      {:ok, acc} -> {:ok, Enum.reverse(acc)}
      error -> error
    end
  end

  # No Filters exist yet (spec build order step 6), so any named filter is unknown.
  defp validate_filters(filters) when filters == %{}, do: :ok

  defp validate_filters(filters),
    do: {:error, {:unknown_filter, filters |> Map.keys() |> hd()}}

  # Sorting by attributes arrives in steps 3 and 4; until then only the implicit
  # grain-key order exists.
  defp validate_sort(_grain, []), do: :ok

  defp validate_sort(grain, [{name, _dir} | _]) do
    case Enum.find(grain.attributes(), &(&1.name == name)) do
      nil -> {:error, {:unknown_attribute, name}}
      %{sortable: false} -> {:error, {:unsortable_attribute, name}}
      _ -> {:error, {:unsupported, :sort}}
    end
  end

  defp decode_cursor(nil, _sort_spec), do: {:ok, nil}

  defp decode_cursor({kind, token}, sort_spec) when kind in [:after, :before] do
    case Cursor.decode(token, sort_spec) do
      {:ok, values} when length(values) == length(sort_spec) -> {:ok, {kind, values}}
      _ -> {:error, :invalid_cursor}
    end
  end

  defp decode_cursor(_other, _sort_spec), do: {:error, :invalid_cursor}
end
