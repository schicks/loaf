defmodule QueryTables.Runner do
  @moduledoc false
  # Builds and executes the queries for `QueryTables.Table.run/3`.

  import Ecto.Query

  alias QueryTables.{Attributes, Cursor, Filter, Joins, Keyset, Page, Request}

  def run(table, %Request{} = request, context, opts) do
    grain = table.grain()
    repo = Keyword.get(opts, :repo, table.repo())
    key = grain.key()
    attributes = Attributes.resolve(grain, table.providers())
    filters = table.filters()

    with :ok <- validate_page_size(request.page_size),
         :ok <- validate_count(request.count),
         {:ok, selected} <- select_attributes(attributes, request.select),
         {:ok, active} <- active_filters(filters, request.filters),
         {:ok, sort} <- validate_sort(attributes, request.sort),
         columns = with_key_tiebreak(sort, key),
         {:ok, cursor} <- decode_cursor(request.cursor, columns) do
      filtered = filtered_query(grain, context, active)
      plan = %{key: key, selected: selected, columns: columns, context: context}

      fetch(repo, filtered, plan, request, cursor)
    end
  end

  defp fetch(repo, filtered, plan, request, cursor) do
    %{key: key, columns: columns} = plan
    direction = direction(cursor)
    limit = request.page_size + 1
    output = Enum.uniq([key | for({_source, name} <- plan.selected, do: name)])

    rows =
      filtered
      |> with_attributes(plan)
      |> seek(columns, cursor)
      |> Keyset.order(columns, direction)
      |> limit(^limit)
      |> repo.all()

    {rows, has_more} = trim(rows, request.page_size)
    rows = if direction == :backward, do: Enum.reverse(rows), else: rows

    {:ok,
     %Page{
       # Cursors are built from the raw rows, which also carry the sort columns
       # that were fetched without being asked for.
       rows: Enum.map(rows, &Map.take(&1, output)),
       total: total(repo, filtered, request.count),
       has_more: has_more,
       next_cursor: next_cursor(rows, columns, direction, has_more),
       prev_cursor: prev_cursor(rows, columns, direction, cursor, has_more)
     }}
  rescue
    # A token that decodes but carries a value of the wrong type for a column.
    _ in [Ecto.Query.CastError, DBConnection.EncodeError] ->
      {:error, :invalid_cursor}
  end

  # Selects the grain's attributes (and always its key), then joins each provider
  # that is needed for a selected attribute or a sort column, once, and merges in
  # its attributes. Sort columns are fetched even when not selected so that
  # cursors can be built from them. Providers nothing refers to are never joined.
  defp with_attributes(query, plan) do
    %{key: key, selected: selected, columns: columns, context: context} = plan

    wanted = selected ++ Enum.map(columns, fn {source, name, _dir} -> {source, name} end)
    fields_by_source = wanted |> Enum.uniq() |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
    grain_fields = Enum.uniq([key | Map.get(fields_by_source, :grain, [])])
    providers = wanted |> Enum.map(&elem(&1, 0)) |> Enum.reject(&(&1 == :grain)) |> Enum.uniq()

    query = select(query, [grain: g], map(g, ^grain_fields))

    Enum.reduce(providers, query, fn provider, query ->
      query
      |> Joins.ensure(provider, key, context)
      |> select_merge([{^provider.binding(), p}], map(p, ^Map.fetch!(fields_by_source, provider)))
    end)
  end

  # The requested sort, then the grain key as the final tiebreaker (ADR 0003),
  # unless the sort already includes the key.
  defp with_key_tiebreak(sort, key) do
    if Enum.any?(sort, fn {source, name, _dir} -> source == :grain and name == key end),
      do: sort,
      else: sort ++ [{:grain, key, :asc}]
  end

  defp seek(query, _columns, nil), do: query
  defp seek(query, columns, {kind, values}), do: Keyset.seek(query, columns, values, kind)

  # The rows a request is about: the grain's scoped base query and the request's
  # filters. The page query and the count query both start from this one function
  # (ADR 0004), so the total cannot drift from the page's filtering. It carries no
  # select, no sort and none of the joins that only selecting or sorting need:
  # any select or order_by on the grain's base query is discarded, since sorting
  # comes from the request.
  defp filtered_query(grain, context, active_filters) do
    query = grain.base_query(context)

    unless Ecto.Query.has_named_binding?(query, :grain) do
      raise ArgumentError,
            "#{inspect(grain)}.base_query/1 must bind its root as the named binding :grain " <>
              "(for example `from o in Order, as: :grain`)"
    end

    query = query |> exclude(:select) |> exclude(:order_by)
    key = grain.key()

    Enum.reduce(active_filters, query, fn {_name, module, opts, value}, query ->
      query =
        module
        |> Filter.providers(opts)
        |> Enum.reduce(query, &Joins.ensure(&2, &1, key, context))

      module.apply(query, value, opts, context)
    end)
  end

  defp total(_repo, _filtered, :none), do: nil
  defp total(repo, filtered, :exact), do: repo.aggregate(filtered, :count)

  defp direction({:before, _}), do: :backward
  defp direction(_), do: :forward

  # We fetch one more row than the page size to learn whether there is more in
  # the direction of travel.
  defp trim(rows, page_size) do
    if length(rows) > page_size, do: {Enum.take(rows, page_size), true}, else: {rows, false}
  end

  # Paging forward: a next page exists iff we over-fetched; a previous page
  # exists iff we arrived via a cursor. Paging backward is the mirror image.
  defp next_cursor([], _columns, _direction, _has_more), do: nil
  defp next_cursor(rows, columns, :forward, true), do: boundary(List.last(rows), columns)
  defp next_cursor(_rows, _columns, :forward, false), do: nil
  defp next_cursor(rows, columns, :backward, _has_more), do: boundary(List.last(rows), columns)

  defp prev_cursor([], _columns, _direction, _cursor, _has_more), do: nil
  defp prev_cursor(_rows, _columns, :forward, nil, _has_more), do: nil
  defp prev_cursor(rows, columns, :forward, _cursor, _has_more), do: boundary(hd(rows), columns)
  defp prev_cursor(rows, columns, :backward, _cursor, true), do: boundary(hd(rows), columns)
  defp prev_cursor(_rows, _columns, :backward, _cursor, false), do: nil

  # A token is just a position; the caller chooses `{:after, token}` or
  # `{:before, token}` when using it.
  defp boundary(row, columns),
    do:
      Cursor.encode(
        Enum.map(columns, fn {_, name, _} -> Map.fetch!(row, name) end),
        spec(columns)
      )

  defp spec(columns), do: Enum.map(columns, fn {_source, name, dir} -> {name, dir} end)

  defp validate_page_size(n) when is_integer(n) and n > 0, do: :ok
  defp validate_page_size(n), do: {:error, {:invalid_page_size, n}}

  defp validate_count(count) when count in [:exact, :none], do: :ok
  defp validate_count(count), do: {:error, {:invalid_count, count}}

  # Returns `[{source, name}]` in the requested order.
  defp select_attributes(attributes, names) do
    Enum.reduce_while(names, {:ok, []}, fn name, {:ok, acc} ->
      case attributes do
        %{^name => {source, %{selectable: true}}} -> {:cont, {:ok, [{source, name} | acc]}}
        %{^name => _} -> {:halt, {:error, {:unselectable_attribute, name}}}
        _ -> {:halt, {:error, {:unknown_attribute, name}}}
      end
    end)
    |> case do
      {:ok, acc} -> {:ok, Enum.reverse(acc)}
      error -> error
    end
  end

  # The filters that apply to this request, as `{name, module, opts, value}` in
  # the Table's order. A filter is inactive when its value is nil or absent.
  defp active_filters(filters, values) when is_map(values) do
    known = Map.new(filters, fn {name, _module, _opts} -> {name, true} end)

    case Enum.find(Map.keys(values), &(not Map.has_key?(known, &1))) do
      nil -> validate_filter_values(filters, values)
      name -> {:error, {:unknown_filter, name}}
    end
  end

  defp active_filters(_filters, other), do: {:error, {:invalid_filters, other}}

  defp validate_filter_values(filters, values) do
    filters
    |> Enum.flat_map(fn {name, module, opts} ->
      case Map.get(values, name) do
        nil -> []
        value -> [{name, module, opts, value}]
      end
    end)
    |> Enum.reduce_while({:ok, []}, fn {name, module, opts, value} = active, {:ok, acc} ->
      case Filter.validate(module, value, opts) do
        :ok -> {:cont, {:ok, [active | acc]}}
        {:error, reason} -> {:halt, {:error, {:invalid_filter_value, name, reason}}}
      end
    end)
    |> case do
      {:ok, acc} -> {:ok, Enum.reverse(acc)}
      error -> error
    end
  end

  # Returns `[{source, name, :asc | :desc}]`.
  defp validate_sort(attributes, sort) when is_list(sort) do
    Enum.reduce_while(sort, {:ok, []}, fn
      {name, dir}, {:ok, acc} when dir in [:asc, :desc] ->
        case attributes do
          %{^name => {source, %{sortable: true}}} -> {:cont, {:ok, [{source, name, dir} | acc]}}
          %{^name => _} -> {:halt, {:error, {:unsortable_attribute, name}}}
          _ -> {:halt, {:error, {:unknown_attribute, name}}}
        end

      other, _acc ->
        {:halt, {:error, {:invalid_sort, other}}}
    end)
    |> case do
      # The first mention of an attribute wins.
      {:ok, acc} -> {:ok, acc |> Enum.reverse() |> Enum.uniq_by(&elem(&1, 1))}
      error -> error
    end
  end

  defp validate_sort(_attributes, other), do: {:error, {:invalid_sort, other}}

  defp decode_cursor(nil, _columns), do: {:ok, nil}

  defp decode_cursor({kind, token}, columns) when kind in [:after, :before] do
    case Cursor.decode(token, spec(columns)) do
      {:ok, values} when length(values) == length(columns) -> {:ok, {kind, values}}
      _ -> {:error, :invalid_cursor}
    end
  end

  defp decode_cursor(_other, _columns), do: {:error, :invalid_cursor}
end
