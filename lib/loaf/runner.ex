defmodule Loaf.Runner do
  @moduledoc false
  # Builds and executes the queries for `Loaf.Table.run/3`. The request
  # validation, paging and cursor helpers are public (and undocumented) because
  # `Loaf.Multigrain.Runner` shares them.

  import Ecto.Query

  alias Loaf.{Attributes, Cursor, Filter, Joins, Keyset, Page, Request}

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

      plan = %{
        key: key,
        selected: selected,
        columns: columns,
        context: context,
        attributes: attributes
      }

      fetch(repo, filtered, plan, request, cursor)
    end
  end

  @default_facet_limit 100

  def facets(table, %Request{} = request, context, names, opts) do
    grain = table.grain()
    repo = Keyword.get(opts, :repo, table.repo())
    filters = table.filters()

    with {:ok, active} <- active_filters(filters, request.filters),
         {:ok, targets} <- facet_targets(filters, names),
         {:ok, facet_opts} <- facet_options(request.facet_opts, targets) do
      facets =
        Map.new(targets, fn {name, module, opts} ->
          {name, facet(repo, grain, context, active, {name, module, opts}, facet_opts[name])}
        end)

      {:ok, facets}
    end
  rescue
    # A `facet_opts[:search]` or similar that the filter cannot bind.
    _ in [Ecto.Query.CastError, DBConnection.EncodeError] -> {:error, :invalid_facet_opts}
  end

  # One query per facet, over the Request minus this filter's own value (ADR 0005).
  defp facet(repo, grain, context, active, {name, module, opts}, facet_opts) do
    others = Enum.reject(active, fn {active_name, _, _, _} -> active_name == name end)
    key = grain.key()

    query =
      filtered_query(grain, context, others)
      |> ensure_providers(Filter.providers(module, opts), key, context)

    limit = Map.get(facet_opts, :limit, @default_facet_limit)

    rows =
      module.facets(query, opts, facet_opts, context)
      |> limit(^(limit + 1))
      |> repo.all()

    %{
      options: rows |> Enum.take(limit) |> Enum.map(&Map.take(&1, [:value, :label, :count])),
      truncated: length(rows) > limit
    }
  end

  defp ensure_providers(query, providers, key, context),
    do: Enum.reduce(providers, query, &Joins.ensure(&2, &1, key, context))

  defp facet_targets(filters, :all) do
    {:ok, Enum.filter(filters, fn {_name, module, _opts} -> offers_facets?(module) end)}
  end

  defp facet_targets(filters, names) when is_list(names) do
    Enum.reduce_while(names, {:ok, []}, fn name, {:ok, acc} ->
      case List.keyfind(filters, name, 0) do
        nil ->
          {:halt, {:error, {:unknown_filter, name}}}

        {_, module, _} = filter ->
          if offers_facets?(module),
            do: {:cont, {:ok, [filter | acc]}},
            else: {:halt, {:error, {:no_facets, name}}}
      end
    end)
    |> case do
      {:ok, acc} -> {:ok, acc |> Enum.reverse() |> Enum.uniq()}
      error -> error
    end
  end

  defp facet_targets(_filters, other), do: {:error, {:invalid_facet_names, other}}

  defp offers_facets?(module), do: function_exported?(module, :facets, 4)

  # Per-facet options: a map per filter name, with an optional positive integer `:limit`.
  defp facet_options(facet_opts, targets) when is_map(facet_opts) do
    Enum.reduce_while(targets, {:ok, %{}}, fn {name, _module, _opts}, {:ok, acc} ->
      case Map.get(facet_opts, name, %{}) do
        %{limit: limit} = given when is_integer(limit) and limit > 0 ->
          {:cont, {:ok, Map.put(acc, name, given)}}

        %{limit: limit} ->
          {:halt, {:error, {:invalid_facet_opts, name, {:invalid_limit, limit}}}}

        given when is_map(given) ->
          {:cont, {:ok, Map.put(acc, name, given)}}

        other ->
          {:halt, {:error, {:invalid_facet_opts, name, {:expected_a_map, other}}}}
      end
    end)
  end

  defp facet_options(other, _targets), do: {:error, {:invalid_facet_opts, other}}

  defp fetch(repo, filtered, plan, request, cursor) do
    %{key: key, columns: columns} = plan
    direction = direction(cursor)
    limit = request.page_size + 1
    output = Enum.uniq([key | for({_source, name} <- plan.selected, do: name)])

    rows =
      filtered
      |> with_attributes(plan)
      |> seek(columns, cursor, plan.attributes, key)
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

  defp seek(query, _columns, nil, _attributes, _key), do: query

  defp seek(query, columns, {kind, values}, attributes, key) do
    Keyset.seek(query, columns, values, kind, non_null: non_null(columns, attributes, key))
  end

  # The positions of columns that are never null: the grain key, and attributes
  # declared `nullable: false`.
  defp non_null(columns, attributes, key) do
    for {{source, name, _dir}, index} <- Enum.with_index(columns),
        (source == :grain and name == key) or
          match?(%{^name => {^source, %{nullable: false}}}, attributes),
        do: index
  end

  # The rows a request is about: the grain's scoped base query and the request's
  # filters. The page query and the count query both start from this one function
  # (ADR 0004), so the total cannot drift from the page's filtering. It carries no
  # select, no sort and none of the joins that only selecting or sorting need:
  # any select or order_by on the grain's base query is discarded, since sorting
  # comes from the request.
  def filtered_query(grain, context, active_filters) do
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

  def direction({:before, _}), do: :backward
  def direction(_), do: :forward

  # We fetch one more row than the page size to learn whether there is more in
  # the direction of travel.
  def trim(rows, page_size) do
    if length(rows) > page_size, do: {Enum.take(rows, page_size), true}, else: {rows, false}
  end

  # Paging forward: a next page exists iff we over-fetched; a previous page
  # exists iff we arrived via a cursor. Paging backward is the mirror image.
  def next_cursor([], _columns, _direction, _has_more), do: nil
  def next_cursor(rows, columns, :forward, true), do: boundary(List.last(rows), columns)
  def next_cursor(_rows, _columns, :forward, false), do: nil
  def next_cursor(rows, columns, :backward, _has_more), do: boundary(List.last(rows), columns)

  def prev_cursor([], _columns, _direction, _cursor, _has_more), do: nil
  def prev_cursor(_rows, _columns, :forward, nil, _has_more), do: nil
  def prev_cursor(rows, columns, :forward, _cursor, _has_more), do: boundary(hd(rows), columns)
  def prev_cursor(rows, columns, :backward, _cursor, true), do: boundary(hd(rows), columns)
  def prev_cursor(_rows, _columns, :backward, _cursor, false), do: nil

  # A token is just a position; the caller chooses `{:after, token}` or
  # `{:before, token}` when using it.
  defp boundary(row, columns),
    do:
      Cursor.encode(
        Enum.map(columns, fn {_, name, _} -> Map.fetch!(row, name) end),
        spec(columns)
      )

  def spec(columns), do: Enum.map(columns, fn {_source, name, dir} -> {name, dir} end)

  def validate_page_size(n) when is_integer(n) and n > 0, do: :ok
  def validate_page_size(n), do: {:error, {:invalid_page_size, n}}

  def validate_count(count) when count in [:exact, :none], do: :ok
  def validate_count(count), do: {:error, {:invalid_count, count}}

  # Returns `[{source, name}]` in the requested order.
  def select_attributes(attributes, names) do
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
  def active_filters(filters, values) when is_map(values) do
    known = Map.new(filters, fn {name, _module, _opts} -> {name, true} end)

    case Enum.find(Map.keys(values), &(not Map.has_key?(known, &1))) do
      nil -> validate_filter_values(filters, values)
      name -> {:error, {:unknown_filter, name}}
    end
  end

  def active_filters(_filters, other), do: {:error, {:invalid_filters, other}}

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
  def validate_sort(attributes, sort) when is_list(sort) do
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

  def validate_sort(_attributes, other), do: {:error, {:invalid_sort, other}}

  def decode_cursor(nil, _columns), do: {:ok, nil}

  def decode_cursor({kind, token}, columns) when kind in [:after, :before] do
    case Cursor.decode(token, spec(columns)) do
      {:ok, values} when length(values) == length(columns) -> {:ok, {kind, values}}
      _ -> {:error, :invalid_cursor}
    end
  end

  def decode_cursor(_other, _columns), do: {:error, :invalid_cursor}
end
