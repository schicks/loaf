defmodule Loaf.Multigrain.Validate do
  @moduledoc false
  # Compile-time checks of a Multigrain's wiring, run from its `@after_compile`
  # hook. Everything raises `ArgumentError` naming the offender.

  def multigrain!(module) do
    members = module.members()
    type_attribute = module.type_attribute()

    unless is_atom(type_attribute) and type_attribute != nil,
      do: raise(ArgumentError, ":type_attribute must be an atom, got: #{inspect(type_attribute)}")

    members!(members)
    names = names!(module, members, type_attribute)
    sort!(module.sort(), module.attributes(), names)
    details!(module.details(), members, names)
    :ok
  end

  defp members!([]), do: raise(ArgumentError, "a Multigrain needs at least one member")

  defp members!(members) do
    tags = Enum.map(members, &elem(&1, 0))

    case tags -- Enum.uniq(tags) do
      [] -> :ok
      [dup | _] -> raise ArgumentError, "duplicate member #{inspect(dup)}"
    end

    Enum.each(members, fn {tag, table, _opts} ->
      table!(tag, table)
      key_type!(tag, table.grain())
    end)
  end

  defp table!(tag, table) do
    case Code.ensure_compiled(table) do
      {:module, _} ->
        missing =
          Enum.reject(
            [grain: 0, providers: 0, attributes: 0, filters: 0, run: 3],
            fn {name, arity} -> function_exported?(table, name, arity) end
          )

        if missing != [] do
          raise ArgumentError,
                "member #{inspect(tag)}: #{inspect(table)} is not a Table (use Loaf.Table): " <>
                  "missing " <> Enum.map_join(missing, ", ", fn {n, a} -> "#{n}/#{a}" end)
        end

      {:error, _} ->
        raise ArgumentError, "member #{inspect(tag)}: #{inspect(table)} could not be found"
    end
  end

  defp key_type!(tag, grain) do
    Code.ensure_compiled(grain)

    unless function_exported?(grain, :key_type, 0) and grain.key_type() != nil do
      raise ArgumentError,
            "member #{inspect(tag)}: #{inspect(grain)} must declare a `key_type:` " <>
              "(for example `use Loaf.Grain, key: :id, key_type: :integer`)"
    end
  end

  # Attribute and filter names are valid, unique and do not clash with the Type
  # Attribute's. (That every Member has them is checked by building them.)
  defp names!(module, _members, type_attribute) do
    attributes = module.attributes() |> Enum.map(& &1.name)
    filters = module.filters() |> Enum.map(&elem(&1, 0))

    for {kind, names} <- [attribute: attributes, filter: filters] do
      case names -- Enum.uniq(names) do
        [] ->
          :ok

        [dup | _] ->
          raise ArgumentError,
                "#{kind} #{inspect(dup)} is listed twice or clashes with the type attribute #{inspect(type_attribute)}"
      end
    end

    attributes
  end

  # Each Detail is a selectable Attribute of its own Member, listed once, and does not
  # take the name of a shared Attribute or the Type Attribute.
  defp details!(details, members, shared) do
    tables = Map.new(members, fn {tag, table, _} -> {tag, table} end)

    Enum.each(details, fn {tag, names} ->
      case names -- Enum.uniq(names) do
        [] ->
          :ok

        [dup | _] ->
          raise ArgumentError, "detail #{inspect(dup)} of #{inspect(tag)} is listed twice"
      end

      attributes = Map.fetch!(tables, tag).attributes()

      Enum.each(names, fn name ->
        cond do
          not is_atom(name) or is_nil(name) ->
            raise ArgumentError, "a detail must be an atom, got: #{inspect(name)}"

          name in shared ->
            raise ArgumentError,
                  "detail #{inspect(name)} of #{inspect(tag)} clashes with a shared attribute " <>
                    "or the type attribute"

          true ->
            case Enum.find(attributes, &(&1.name == name)) do
              nil ->
                raise ArgumentError, "member #{inspect(tag)} has no attribute #{inspect(name)}"

              %{selectable: false} ->
                raise ArgumentError,
                      "detail #{inspect(name)} of #{inspect(tag)} is not selectable"

              _ ->
                :ok
            end
        end
      end)
    end)
  end

  defp sort!(sort, attributes, _names) do
    by_name = Map.new(attributes, &{&1.name, &1})

    if not (is_list(sort) and sort != []),
      do: raise(ArgumentError, ":sort is required: a non-empty list like [placed_on: :desc]")

    Enum.each(sort, fn
      {name, dir} when dir in [:asc, :desc] ->
        case by_name do
          %{^name => %{sortable: true}} ->
            :ok

          %{^name => _} ->
            raise ArgumentError,
                  "sort #{inspect(name)} is not sortable in every member"

          _ ->
            raise ArgumentError,
                  "sort #{inspect(name)} is not one of the shared attributes"
        end

      other ->
        raise ArgumentError, "a sort entry must be `name: :asc | :desc`, got: #{inspect(other)}"
    end)
  end
end
