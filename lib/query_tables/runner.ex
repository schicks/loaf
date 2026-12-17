defmodule QueryTables.Runner do
  @moduledoc false
  # Builds and executes the queries for `QueryTables.Table.run/3`.

  import Ecto.Query

  alias QueryTables.{Attributes, Cursor, Page, Request}

  def run(table, %Request{} = request, context, opts) do
    grain = table.grain()
    repo = Keyword.get(opts, :repo, table.repo())
    key = grain.key()
    attributes = Attributes.resolve(grain, table.providers())

    with :ok <- validate_page_size(request.page_size),
         :ok <- validate_count(request.count),
         {:ok, selected} <- select_attributes(attributes, request.select),
         :ok <- validate_filters(request.filters),
         {:ok, sort} <- validate_sort(attributes, request.sort),
         {:ok, cursor} <- decode_cursor(request.cursor, sort, key) do
      base = base_query(grain, context)
      plan = %{key: key, selected: selected, sort: sort, context: context}

      fetch(repo, base, plan, request, cursor)
    end
  end

  defp fetch(repo, base, plan, request, cursor) do
    %{key: key, sort: sort} = plan
    direction = direction(cursor)
    limit = request.page_size + 1

    rows =
      base
      |> with_attributes(plan)
      |> keyset(key, cursor)
      |> order(plan, direction)
      |> limit(^limit)
      |> repo.all()

    {rows, has_more} = trim(rows, request.page_size)
    rows = if direction == :backward, do: Enum.reverse(rows), else: rows

    {:ok,
     %Page{
       rows: rows,
       total: total(repo, base, request.count),
       has_more: has_more,
       next_cursor: if(sort == [], do: next_cursor(rows, key, direction, has_more)),
       prev_cursor: if(sort == [], do: prev_cursor(rows, key, direction, cursor, has_more))
     }}
  rescue
    # A token that decodes but carries a value of the wrong type for the key.
    _ in [Ecto.Query.CastError, DBConnection.EncodeError] ->
      {:error, :invalid_cursor}
  end

  # Selects the grain's attributes (and always its key), then joins each provider
  # that is needed for a selected attribute or a sort key, once, and merges in its
  # selected attributes. Providers nothing refers to are never joined.
  defp with_attributes(query, plan) do
    %{key: key, selected: selected, sort: sort, context: context} = plan

    selected_by_source = Enum.group_by(selected, &elem(&1, 0), &elem(&1, 1))
    grain_fields = Enum.uniq([key | Map.get(selected_by_source, :grain, [])])

    needed =
      (Enum.map(selected, &elem(&1, 0)) ++ Enum.map(sort, &elem(&1, 0)))
      |> Enum.reject(&(&1 == :grain))
      |> Enum.uniq()

    query = select(query, [grain: g], map(g, ^grain_fields))

    Enum.reduce(needed, query, fn provider, query ->
      binding = provider.binding()
      join_key = provider.join_key()
      fields = Map.get(selected_by_source, provider, [])
      subquery = provider.query(context)

      query
      |> join(:left, [grain: g], p in subquery(subquery),
        as: ^binding,
        on: field(p, ^join_key) == field(g, ^key)
      )
      |> merge_fields(binding, fields)
    end)
  end

  defp merge_fields(query, _binding, []), do: query

  defp merge_fields(query, binding, fields),
    do: select_merge(query, [{^binding, p}], map(p, ^fields))

  # Requested sort first, nulls last in both directions, then the grain key as the
  # final tiebreaker (ADR 0003). Paging backward by cursor only happens without a
  # sort, and just reverses the key order.
  defp order(query, %{key: key}, :backward),
    do: order_by(query, [grain: g], desc: field(g, ^key))

  defp order(query, %{key: key, sort: sort}, :forward) do
    query =
      Enum.reduce(sort, query, fn {source, field, dir}, query ->
        binding = if source == :grain, do: :grain, else: source.binding()
        dir = if dir == :asc, do: :asc_nulls_last, else: :desc_nulls_last
        order_by(query, [{^dir, field(as(^binding), ^field)}])
      end)

    order_by(query, [grain: g], asc: field(g, ^key))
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

  # We fetch one more row than the page size to learn whether there is more in
  # the direction of travel.
  defp trim(rows, page_size) do
    if length(rows) > page_size, do: {Enum.take(rows, page_size), true}, else: {rows, false}
  end

  # Paging forward: a next page exists iff we over-fetched; a previous page
  # exists iff we arrived via a cursor. Paging backward is the mirror image.
  defp next_cursor([], _key, _direction, _has_more), do: nil
  defp next_cursor(rows, key, :forward, true), do: boundary(List.last(rows), key)
  defp next_cursor(_rows, _key, :forward, false), do: nil
  defp next_cursor(rows, key, :backward, _has_more), do: boundary(List.last(rows), key)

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

  # No Filters exist yet (spec build order step 6), so any named filter is unknown.
  defp validate_filters(filters) when filters == %{}, do: :ok

  defp validate_filters(filters),
    do: {:error, {:unknown_filter, filters |> Map.keys() |> hd()}}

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
      {:ok, acc} -> {:ok, Enum.reverse(acc)}
      error -> error
    end
  end

  defp validate_sort(_attributes, other), do: {:error, {:invalid_sort, other}}

  defp decode_cursor(nil, _sort, _key), do: {:ok, nil}

  # Cursors over a custom sort need the multi-key keyset predicate (build order
  # step 4); until then only the plain key order can be paged by cursor.
  defp decode_cursor({kind, _token}, [_ | _], _key) when kind in [:after, :before],
    do: {:error, {:unsupported, :cursor_with_sort}}

  defp decode_cursor({kind, token}, [], key) when kind in [:after, :before] do
    case Cursor.decode(token, [{key, :asc}]) do
      {:ok, [_] = values} -> {:ok, {kind, values}}
      _ -> {:error, :invalid_cursor}
    end
  end

  defp decode_cursor(_other, _sort, _key), do: {:error, :invalid_cursor}
end
