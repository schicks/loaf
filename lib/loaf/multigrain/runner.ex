defmodule Loaf.Multigrain.Runner do
  @moduledoc false
  # Builds and executes the queries for `Loaf.Multigrain.run/3` and `facets/4`.
  #
  # One branch per Member, each built like a Table's page query and wrapped as a
  # subquery, joined by UNION ALL, then ordered and limited again (ADR 0006).
  #
  # Every branch selects the same map: the shared attributes it was asked for, and
  # two extra values that make the order total and the id:
  #
  #   :__ordinal  the Member's position in `members:` (an integer)
  #   :__key      the Grain key as text, since keys of different Members cannot share
  #               a column type
  #
  # Sort columns are `{source, name, dir}` like a Table's; `source` is `:common`
  # (a shared attribute), `:ordinal` or `:key`. Each branch turns them into real
  # sources for its own Member.

  import Ecto.Query

  alias Loaf.{Attributes, Filter, Joins, Keyset, Page, Request}
  alias Loaf.Runner

  def run(multigrain, %Request{} = request, context, opts) do
    repo = Keyword.get(opts, :repo, multigrain.repo())
    type = multigrain.type_attribute()
    members = multigrain.members()
    attributes = Map.new(multigrain.attributes(), &{&1.name, {:common, &1}})
    sort = if request.sort == [], do: multigrain.sort(), else: request.sort

    with :ok <- Runner.validate_page_size(request.page_size),
         :ok <- Runner.validate_count(request.count),
         {:ok, selected} <- Runner.select_attributes(attributes, request.select),
         {:ok, active} <- Runner.active_filters(multigrain.filters(), request.filters),
         {:ok, sort} <- Runner.validate_sort(attributes, sort),
         columns = columns(sort, type),
         {:ok, cursor} <- Runner.decode_cursor(request.cursor, columns),
         {:ok, member_filters} <- member_filters(members, active, type) do
      selected = for {:common, name} <- selected, do: name
      live = live_members(members, active, type)

      plan = %{
        columns: columns,
        names: shared_names(selected, columns, type),
        selected: selected,
        type: type,
        context: context,
        member_filters: member_filters,
        non_null: non_null(columns, attributes)
      }

      fetch(repo, live, members, plan, request, cursor)
    end
  end

  @doc false
  def facets(multigrain, %Request{} = request, context, names, opts) do
    repo = Keyword.get(opts, :repo, multigrain.repo())
    type = multigrain.type_attribute()
    members = multigrain.members()

    with {:ok, active} <- Runner.active_filters(multigrain.filters(), request.filters),
         :ok <- facet_names(multigrain, names),
         # The facet is computed from the Request minus the type filter (ADR 0005).
         {:ok, member_filters} <- member_filters(members, active, type) do
      counts = counts(repo, indexed(members), member_filters, context)

      options =
        for {{tag, _table, member_opts}, position} <- Enum.with_index(members) do
          %{value: tag, label: member_opts[:label], count: Map.get(counts, position, 0)}
        end

      {:ok, %{type => %{options: options, truncated: false}}}
    end
  end

  defp facet_names(multigrain, :all), do: facet_names(multigrain, [multigrain.type_attribute()])

  defp facet_names(multigrain, names) when is_list(names) do
    type = multigrain.type_attribute()
    known = Enum.map(multigrain.filters(), &elem(&1, 0))

    Enum.find_value(names, :ok, fn
      ^type ->
        nil

      name ->
        if name in known,
          do: {:error, {:no_facets, name}},
          else: {:error, {:unknown_filter, name}}
    end)
  end

  defp facet_names(_multigrain, other), do: {:error, {:invalid_facet_names, other}}

  # [{tag, table, opts}] -> [{{tag, table, opts}, position}]. A position is the
  # index in the full `members:` list, so it does not change when the type filter
  # leaves some Members out.
  defp indexed(members), do: Enum.with_index(members)

  # Members the type filter keeps, in order, with their positions.
  defp live_members(members, active, type) do
    tags =
      Enum.find_value(active, [], fn
        {^type, _module, _opts, value} -> value
        _ -> nil
      end)

    for {{tag, _, _}, _} = member <- indexed(members), tags == [] or tag in tags, do: member
  end

  # Each Member's own filters for the shared values of the Request, validated by the
  # Member's filter module so a bad value is an error, not a raise. A map by tag of
  # `{name, module, opts, value}` in the Member's order.
  defp member_filters(members, active, type) do
    values =
      for {name, _module, _opts, value} <- active, name != type, into: %{}, do: {name, value}

    Enum.reduce_while(members, {:ok, %{}}, fn {tag, table, _}, {:ok, acc} ->
      own =
        for {name, module, opts} <- table.filters(), Map.has_key?(values, name) do
          {name, module, opts, Map.fetch!(values, name)}
        end

      own
      |> Enum.find_value(fn {name, module, opts, value} ->
        case Filter.validate(module, value, opts) do
          :ok -> nil
          {:error, reason} -> {:error, {:invalid_filter_value, name, reason}}
        end
      end)
      |> case do
        nil -> {:cont, {:ok, Map.put(acc, tag, own)}}
        error -> {:halt, error}
      end
    end)
  end

  # The positions of columns that are never null: the ordinal and key text, and a
  # shared attribute that no Member can leave null.
  defp non_null(columns, attributes) do
    for {{kind, name, _dir}, index} <- Enum.with_index(columns),
        kind != :common or match?({:common, %{nullable: false}}, Map.fetch!(attributes, name)),
        do: index
  end

  # `sort` is `[{:common, name, dir}]`. Sorting by the type attribute sorts by the
  # ordinal. The ordinal and key text then follow unless already in the sort, so the
  # order is total (ADR 0003, 0006).
  defp columns(sort, type) do
    sorted =
      Enum.map(sort, fn
        {:common, ^type, dir} -> {:ordinal, :__ordinal, dir}
        column -> column
      end)

    ordinal =
      if Enum.any?(sorted, &match?({:ordinal, _, _}, &1)),
        do: [],
        else: [{:ordinal, :__ordinal, :asc}]

    sorted ++ ordinal ++ [{:key, :__key, :asc}]
  end

  # The shared attributes every branch must select: what was asked for and what
  # the sort needs. The type attribute is never selected from the database.
  defp shared_names(selected, columns, type) do
    sorted = for {:common, name, _dir} <- columns, do: name
    (selected ++ sorted) |> Enum.uniq() |> List.delete(type)
  end

  defp fetch(repo, live, members, plan, request, cursor) do
    direction = Runner.direction(cursor)
    limit = request.page_size + 1

    rows =
      case live do
        [] ->
          []

        live ->
          live
          |> Enum.map(&branch(&1, plan, cursor, direction, limit))
          |> union()
          |> order_and_limit(plan.columns, direction, limit)
          |> repo.all()
      end

    {rows, has_more} = Runner.trim(rows, request.page_size)
    rows = if direction == :backward, do: Enum.reverse(rows), else: rows

    {:ok,
     %Page{
       rows: Enum.map(rows, &output(&1, members, plan)),
       total: total(repo, live, plan, request.count),
       has_more: has_more,
       next_cursor: Runner.next_cursor(rows, plan.columns, direction, has_more),
       prev_cursor: Runner.prev_cursor(rows, plan.columns, direction, cursor, has_more)
     }}
  rescue
    # A token that decodes but carries a value of the wrong type for a column.
    _ in [Ecto.Query.CastError, DBConnection.EncodeError] -> {:error, :invalid_cursor}
  end

  # One Member's page query: its filters, only the joins its selected and sorted
  # attributes need, the keyset predicate, its own order and a page's worth of rows.
  defp branch({{tag, table, _opts}, position}, plan, cursor, direction, limit) do
    grain = table.grain()
    key = grain.key()
    resolved = Attributes.resolve(grain, table.providers())
    sources = Map.new(plan.names, fn name -> {name, elem(Map.fetch!(resolved, name), 0)} end)

    ordinal = dynamic([], fragment("?::integer", ^position))
    key_text = dynamic([], fragment("?::text", field(as(:grain), ^key)))

    columns =
      Enum.map(plan.columns, fn
        {:common, name, dir} -> {Map.fetch!(sources, name), name, dir}
        {:ordinal, name, dir} -> {{:expr, ordinal}, name, dir}
        {:key, name, dir} -> {{:expr, key_text}, name, dir}
      end)

    select =
      sources
      |> Map.new(fn {name, source} -> {name, field_of(source, name)} end)
      |> Map.merge(%{__ordinal: ordinal, __key: key_text})

    seek = fn query ->
      case cursor do
        nil ->
          query

        {kind, values} ->
          Keyset.seek(query, columns, values, kind, non_null: plan.non_null)
      end
    end

    branch =
      grain
      |> then(&Runner.filtered_query(&1, plan.context, Map.fetch!(plan.member_filters, tag)))
      |> join_providers(Map.values(sources), key, plan.context)
      |> select(^select)
      |> seek.()
      |> Keyset.order(columns, direction)
      |> limit(^limit)

    # Wrapped, so that its own ORDER BY and LIMIT stay inside the union.
    from(b in subquery(branch), select: b)
  end

  defp field_of(:grain, name), do: dynamic([], field(as(:grain), ^name))

  defp field_of(provider, name) do
    binding = provider.binding()
    dynamic([], field(as(^binding), ^name))
  end

  defp join_providers(query, sources, key, context) do
    sources
    |> Enum.reject(&(&1 == :grain))
    |> Enum.uniq()
    |> Enum.reduce(query, &Joins.ensure(&2, &1, key, context))
  end

  defp union([first | rest]), do: Enum.reduce(rest, first, &union_all(&2, ^&1))

  defp order_and_limit(union, columns, direction, limit) do
    columns = Enum.map(columns, fn {_, name, dir} -> {{:binding, :union}, name, dir} end)

    from(u in subquery(union), as: :union, select: u)
    |> Keyset.order(columns, direction)
    |> limit(^limit)
  end

  # `%{id: {tag, key}, ...selected}`. The key comes back as text and is cast to the
  # Grain's `key_type`.
  defp output(row, members, plan) do
    {tag, table, _} = Enum.at(members, row.__ordinal)
    {:ok, key} = Ecto.Type.cast(table.grain().key_type(), row.__key)

    Enum.reduce(plan.selected, %{id: {tag, key}}, fn
      name, acc when name == plan.type -> Map.put(acc, name, tag)
      name, acc -> Map.put(acc, name, Map.fetch!(row, name))
    end)
  end

  defp total(_repo, _live, _plan, :none), do: nil

  defp total(repo, live, plan, :exact),
    do: repo |> counts(live, plan.member_filters, plan.context) |> Map.values() |> Enum.sum()

  # `%{position => count}`: each Member's count of rows under its filters, from one
  # UNION ALL (ADR 0004).
  defp counts(_repo, [], _member_filters, _context), do: %{}

  defp counts(repo, members, member_filters, context) do
    members
    |> Enum.map(fn {{tag, table, _}, position} ->
      grain = table.grain()
      key = grain.key()

      branch =
        grain
        |> then(&Runner.filtered_query(&1, context, Map.fetch!(member_filters, tag)))
        |> select(
          ^%{
            position: dynamic([], fragment("?::integer", ^position)),
            n: dynamic([], count(field(as(:grain), ^key)))
          }
        )

      from(b in subquery(branch), select: b)
    end)
    |> union()
    |> then(&from(u in subquery(&1), select: {u.position, u.n}))
    |> repo.all()
    |> Map.new()
  end
end
