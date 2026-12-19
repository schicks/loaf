defmodule Loaf.Multigrain.Runner do
  @moduledoc false
  # Builds and executes the queries for `Loaf.Multigrain.run/3` and `facets/4`.
  #
  # One branch per Member, each built like a Table's page query and wrapped as a
  # subquery, joined by UNION ALL, then ordered and limited again (ADR 0006).
  #
  # Every branch selects the same map: the shared attributes it was asked for, and
  # extra values that make the order total and give the id:
  #
  #   :__ordinal  the Member's position in `members:` (an integer)
  #   :__key_N    the Grain key, one column per distinct `key_type` among the Members
  #               (keys of different types cannot share a column). A branch fills its
  #               own type's column with the native key and the others with a typed NULL.
  #
  # Ties break by ordinal and then the key columns, so within a Member they follow the
  # key's own order and an index on (sort attribute, key) can serve them.
  #
  # Detail Attributes (a Member's own) are not in the union. Once the page's rows are
  # known, each Member on it is asked for its Details of just those keys, and they are
  # merged into the rows. A row has only its own Member's, under `:details`.
  #
  # Sort columns are `{source, name, dir}` like a Table's; `source` is `:common`
  # (a shared attribute), `:ordinal` or `:key`. Each branch turns them into real
  # sources for its own Member, and only its own key column.

  import Ecto.Query

  alias Loaf.{Attributes, Filter, Joins, Keyset, Page, Request}
  alias Loaf.Runner

  def run(multigrain, %Request{} = request, context, opts) do
    repo = Keyword.get(opts, :repo, multigrain.repo())
    type = multigrain.type_attribute()
    members = multigrain.members()
    attributes = Map.new(multigrain.attributes(), &{&1.name, {:common, &1}})

    attributes =
      Map.merge(Map.new(multigrain.detail_attributes(), &{&1.name, {:detail, &1}}), attributes)

    sort = if request.sort == [], do: multigrain.sort(), else: request.sort

    with :ok <- Runner.validate_page_size(request.page_size),
         :ok <- Runner.validate_count(request.count),
         {:ok, selected} <- Runner.select_attributes(attributes, request.select),
         {:ok, active} <- Runner.active_filters(multigrain.filters(), request.filters),
         {:ok, sort} <- Runner.validate_sort(attributes, sort),
         groups = key_groups(members),
         columns = columns(sort, type, groups),
         {:ok, cursor} <- Runner.decode_cursor(request.cursor, columns),
         {:ok, member_filters} <- member_filters(members, active, type) do
      details = for {:detail, name} <- selected, do: name
      selected = for {:common, name} <- selected, do: name
      live = live_members(members, active, type)

      plan = %{
        columns: columns,
        names: shared_names(selected, columns, type),
        selected: selected,
        details: Enum.uniq(details),
        member_details: Map.new(multigrain.details()),
        type: type,
        context: context,
        member_filters: member_filters,
        non_null: non_null(columns, attributes),
        groups: groups
      }

      fetch(repo, live, members, Map.put(plan, :adapter, repo.__adapter__()), request, cursor)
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

  # The positions of columns that are never null: the ordinal and the key columns (in
  # a branch, its own), and a shared attribute that no Member can leave null.
  defp non_null(columns, attributes) do
    for {{kind, name, _dir}, index} <- Enum.with_index(columns),
        kind != :common or match?({:common, %{nullable: false}}, Map.fetch!(attributes, name)),
        do: index
  end

  # The distinct `key_type`s of the Members, in order. Each gets a key column.
  defp key_groups(members),
    do: members |> Enum.map(fn {_tag, table, _} -> table.grain().key_type() end) |> Enum.uniq()

  defp key_column(group), do: :"__key_#{group}"

  # `sort` is `[{:common, name, dir}]`. Sorting by the type attribute sorts by the
  # ordinal. The ordinal and key columns then follow unless already in the sort, so
  # the order is total (ADR 0003, 0006).
  defp columns(sort, type, groups) do
    sorted =
      Enum.map(sort, fn
        {:common, ^type, dir} -> {:ordinal, :__ordinal, dir}
        column -> column
      end)

    ordinal =
      if Enum.any?(sorted, &match?({:ordinal, _, _}, &1)),
        do: [],
        else: [{:ordinal, :__ordinal, :asc}]

    keys = for index <- 0..(length(groups) - 1)//1, do: {:key, key_column(index), :asc}

    sorted ++ ordinal ++ keys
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
          |> Enum.map(&load_key(&1, members, plan))
      end

    {rows, has_more} = Runner.trim(rows, request.page_size)
    rows = if direction == :backward, do: Enum.reverse(rows), else: rows
    details = details(repo, rows, members, plan)

    {:ok,
     %Page{
       rows: Enum.map(rows, &output(&1, members, plan, details)),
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
    key_type = grain.key_type()
    resolved = Attributes.resolve(grain, table.providers())
    sources = Map.new(plan.names, fn name -> {name, elem(Map.fetch!(resolved, name), 0)} end)

    ordinal = dynamic([], fragment("?::integer", ^position))
    own = Enum.find_index(plan.groups, &(&1 == key_type))
    own_key = dynamic([], field(as(:grain), ^key))

    # The columns shared by every branch (everything but the key columns), then this
    # Member's own key column, bound as its type.
    fixed = Enum.take(plan.columns, length(plan.columns) - length(plan.groups))

    columns =
      Enum.map(fixed, fn
        {:common, name, dir} -> {Map.fetch!(sources, name), name, dir}
        {:ordinal, name, dir} -> {{:expr, ordinal}, name, dir}
      end) ++ [{{:expr, own_key, key_type}, key_column(own), :asc}]

    non_null = Enum.filter(plan.non_null, &(&1 < length(fixed))) ++ [length(fixed)]

    select =
      sources
      |> Map.new(fn {name, source} -> {name, field_of(source, name)} end)
      |> Map.put(:__ordinal, ordinal)
      |> Map.merge(
        Map.new(Enum.with_index(plan.groups), fn
          {_type, ^own} -> {key_column(own), own_key}
          {type, index} -> {key_column(index), dynamic([], type(^nil, ^type))}
        end)
      )

    seek = fn query ->
      case cursor do
        nil ->
          query

        {kind, values} ->
          # The boundary's value for this Member's key column, or nil when the
          # boundary row belongs to a Member with another key type (then it is only
          # compared where the ordinals differ, so it never matters).
          values = Enum.take(values, length(fixed)) ++ [Enum.at(values, length(fixed) + own)]
          Keyset.seek(query, columns, values, kind, non_null: non_null)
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

  # The Member's own key column, from the database's representation to the native
  # value (a uuid arrives as 16 bytes from a source Ecto has no types for, and as a
  # string from one it has). The other key columns are nil.
  defp load_key(row, members, plan) do
    {_tag, table, _} = Enum.at(members, row.__ordinal)
    key_type = table.grain().key_type()
    column = key_column(Enum.find_index(plan.groups, &(&1 == key_type)))

    Map.put(row, column, load(plan.adapter, key_type, Map.fetch!(row, column)))
  end

  # Ecto has already loaded the value when the source is a schema, and not otherwise;
  # loading a loaded value raises or fails, and then it is left as it is.
  defp load(adapter, type, value) do
    case Ecto.Type.adapter_load(adapter, type, value) do
      {:ok, loaded} -> loaded
      _ -> value
    end
  rescue
    ArgumentError -> value
  end

  # `%{id: {tag, key}, ...selected}`, with `details: %{...}` for the row's own Member.
  defp output(row, members, plan, details) do
    {tag, table, _} = Enum.at(members, row.__ordinal)
    column = key_column(Enum.find_index(plan.groups, &(&1 == table.grain().key_type())))
    id = {tag, Map.fetch!(row, column)}

    plan.selected
    |> Enum.reduce(%{id: id}, fn
      name, acc when name == plan.type -> Map.put(acc, name, tag)
      name, acc -> Map.put(acc, name, Map.fetch!(row, name))
    end)
    |> put_details(Map.get(details, id, %{}))
  end

  defp put_details(row, details) when map_size(details) == 0, do: row
  defp put_details(row, details), do: Map.put(row, :details, details)

  # `%{{tag, key} => %{detail => value}}` for the rows of the page: one query per Member
  # that is on the page and declares a selected Detail, for just those keys.
  defp details(_repo, _rows, _members, %{details: []}), do: %{}

  defp details(repo, rows, members, plan) do
    keys_by_ordinal =
      Enum.group_by(rows, & &1.__ordinal, fn row ->
        {_tag, table, _} = Enum.at(members, row.__ordinal)

        Map.fetch!(
          row,
          key_column(Enum.find_index(plan.groups, &(&1 == table.grain().key_type())))
        )
      end)

    for {ordinal, keys} <- keys_by_ordinal,
        {tag, table, _} = Enum.at(members, ordinal),
        names = Enum.filter(plan.details, &(&1 in Map.fetch!(plan.member_details, tag))),
        names != [],
        row <- member_details(repo, table, names, keys, plan),
        into: %{} do
      {{tag, row.__key}, Map.delete(row, :__key)}
    end
  end

  defp member_details(repo, table, names, keys, plan) do
    grain = table.grain()
    key = grain.key()
    key_type = grain.key_type()
    resolved = Attributes.resolve(grain, table.providers())
    sources = Map.new(names, fn name -> {name, elem(Map.fetch!(resolved, name), 0)} end)

    select =
      sources
      |> Map.new(fn {name, source} -> {name, field_of(source, name)} end)
      |> Map.put(:__key, dynamic([], field(as(:grain), ^key)))

    grain
    |> Runner.filtered_query(plan.context, [])
    |> join_providers(Map.values(sources), key, plan.context)
    |> where([grain: g], field(g, ^key) in ^keys)
    |> select(^select)
    |> repo.all()
    |> Enum.map(&Map.update!(&1, :__key, fn value -> load(plan.adapter, key_type, value) end))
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
