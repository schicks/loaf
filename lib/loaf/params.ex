defmodule Loaf.Params do
  @moduledoc false
  # Turns string-keyed params into a `Loaf.Request` (see `Request.from_params/3`).
  # Names are looked up among the Table's declared attributes and filters, never
  # converted to atoms.

  alias Loaf.Request

  @default_max_page_size 100

  def to_request(table, params, opts) when is_map(params) do
    attributes = Map.new(table.attributes(), &{Atom.to_string(&1.name), &1.name})

    filters =
      Map.new(table.filters(), fn {name, module, fopts} ->
        {Atom.to_string(name), {name, module, fopts}}
      end)

    # A Multigrain's Detail Attributes can be selected, but not sorted by.
    selectable = Map.merge(attributes, details(table))

    with {:ok, select} <- select(params["select"], selectable),
         {:ok, sort} <- sort(params["sort"], attributes),
         {:ok, filters_} <- filters(params["filters"], filters),
         {:ok, page_size} <-
           page_size(
             params["page_size"],
             Keyword.get(opts, :max_page_size, @default_max_page_size)
           ),
         {:ok, cursor} <- cursor(params),
         {:ok, count} <- count(params["count"]),
         {:ok, facet_opts} <- facet_opts(params["facet_opts"], filters) do
      request =
        [
          select: select,
          sort: sort,
          filters: filters_,
          cursor: cursor,
          count: count,
          facet_opts: facet_opts
        ]
        |> put_unless_nil(:page_size, page_size)
        |> Request.new()

      {:ok, request}
    end
  end

  def to_request(_table, _params, _opts), do: {:error, :invalid_params}

  defp details(table) do
    if function_exported?(table, :detail_attributes, 0),
      do: Map.new(table.detail_attributes(), &{Atom.to_string(&1.name), &1.name}),
      else: %{}
  end

  defp put_unless_nil(fields, _key, nil), do: fields
  defp put_unless_nil(fields, key, value), do: [{key, value} | fields]

  # -- select and sort ------------------------------------------------------------

  defp select(nil, _attributes), do: {:ok, []}

  defp select(raw, attributes) do
    with {:ok, names} <- list_of_strings(raw, :select) do
      map_while(names, fn name -> lookup(attributes, name, :unknown_attribute) end)
    end
  end

  defp sort(nil, _attributes), do: {:ok, []}

  defp sort(raw, attributes) do
    with {:ok, entries} <- list_of_strings(raw, :sort) do
      map_while(entries, fn entry ->
        case String.split(entry, ":") do
          [name] ->
            with {:ok, attribute} <- lookup(attributes, name, :unknown_attribute),
                 do: {:ok, {attribute, :asc}}

          [name, "asc"] ->
            with {:ok, attribute} <- lookup(attributes, name, :unknown_attribute),
                 do: {:ok, {attribute, :asc}}

          [name, "desc"] ->
            with {:ok, attribute} <- lookup(attributes, name, :unknown_attribute),
                 do: {:ok, {attribute, :desc}}

          _ ->
            {:error, {:invalid_sort, entry}}
        end
      end)
    end
  end

  # A list of strings, or one comma-separated string. Blanks are dropped.
  defp list_of_strings(raw, _what) when is_binary(raw),
    do: {:ok, raw |> String.split(",") |> clean()}

  defp list_of_strings(raw, what) when is_list(raw) do
    if Enum.all?(raw, &is_binary/1),
      do: {:ok, raw |> Enum.flat_map(&String.split(&1, ",")) |> clean()},
      else: {:error, {:invalid_param, what, raw}}
  end

  defp list_of_strings(raw, what), do: {:error, {:invalid_param, what, raw}}

  defp clean(strings), do: strings |> Enum.map(&String.trim/1) |> Enum.reject(&(&1 == ""))

  defp lookup(known, name, error) do
    case known do
      %{^name => value} -> {:ok, value}
      _ -> {:error, {error, name}}
    end
  end

  # -- filters --------------------------------------------------------------------

  defp filters(nil, _filters), do: {:ok, %{}}

  defp filters(raw, filters) when is_map(raw) do
    raw
    |> Enum.reduce_while({:ok, %{}}, fn {name, value}, {:ok, acc} ->
      with {:ok, {atom, module, opts}} <- lookup(filters, to_string(name), :unknown_filter),
           {:ok, cast} <- cast(module, atom, value, opts) do
        {:cont, {:ok, if(is_nil(cast), do: acc, else: Map.put(acc, atom, cast))}}
      else
        error -> {:halt, error}
      end
    end)
  end

  defp filters(raw, _filters), do: {:error, {:invalid_param, :filters, raw}}

  # An empty form field leaves its filter inactive.
  defp cast(_module, _name, blank, _opts) when blank in [nil, ""], do: {:ok, nil}

  defp cast(module, name, raw, opts) do
    if function_exported?(module, :cast, 2) do
      case module.cast(raw, opts) do
        {:ok, value} -> {:ok, value}
        {:error, reason} -> {:error, {:invalid_filter_value, name, reason}}
      end
    else
      {:ok, raw}
    end
  end

  # -- paging, count, facets ------------------------------------------------------

  defp page_size(nil, _max), do: {:ok, nil}

  defp page_size(raw, max) do
    case parse_integer(raw) do
      {:ok, n} when n > 0 and (max == :infinity or n <= max) -> {:ok, n}
      _ -> {:error, {:invalid_page_size, raw}}
    end
  end

  defp cursor(%{"after" => after_, "before" => before})
       when after_ not in [nil, ""] and before not in [nil, ""],
       do: {:error, :invalid_cursor}

  defp cursor(%{"after" => token}) when is_binary(token) and token != "",
    do: {:ok, {:after, token}}

  defp cursor(%{"before" => token}) when is_binary(token) and token != "",
    do: {:ok, {:before, token}}

  defp cursor(%{"after" => nil}), do: {:ok, nil}
  defp cursor(%{"after" => ""}), do: {:ok, nil}
  defp cursor(%{"before" => nil}), do: {:ok, nil}
  defp cursor(%{"before" => ""}), do: {:ok, nil}
  defp cursor(%{"after" => _}), do: {:error, :invalid_cursor}
  defp cursor(%{"before" => _}), do: {:error, :invalid_cursor}
  defp cursor(_params), do: {:ok, nil}

  defp count(nil), do: {:ok, :exact}
  defp count("exact"), do: {:ok, :exact}
  defp count("none"), do: {:ok, :none}
  defp count(raw), do: {:error, {:invalid_count, raw}}

  defp facet_opts(nil, _filters), do: {:ok, %{}}

  defp facet_opts(raw, filters) when is_map(raw) do
    Enum.reduce_while(raw, {:ok, %{}}, fn {name, given}, {:ok, acc} ->
      with {:ok, {atom, _module, _opts}} <- lookup(filters, to_string(name), :unknown_filter),
           {:ok, cast} <- facet_option_map(atom, given) do
        {:cont, {:ok, Map.put(acc, atom, cast)}}
      else
        error -> {:halt, error}
      end
    end)
  end

  defp facet_opts(raw, _filters), do: {:error, {:invalid_param, :facet_opts, raw}}

  defp facet_option_map(name, given) when is_map(given) do
    Enum.reduce_while(given, {:ok, %{}}, fn {key, value}, {:ok, acc} ->
      with {:ok, atom} <- existing_atom(name, key),
           {:ok, value} <- facet_option(name, atom, value) do
        {:cont, {:ok, Map.put(acc, atom, value)}}
      else
        error -> {:halt, error}
      end
    end)
  end

  defp facet_option_map(name, given),
    do: {:error, {:invalid_facet_opts, name, {:expected_a_map, given}}}

  defp existing_atom(name, key) do
    {:ok, String.to_existing_atom(to_string(key))}
  rescue
    ArgumentError -> {:error, {:invalid_facet_opts, name, {:unknown_option, key}}}
  end

  defp facet_option(name, :limit, raw) do
    case parse_integer(raw) do
      {:ok, n} when n > 0 -> {:ok, n}
      _ -> {:error, {:invalid_facet_opts, name, {:invalid_limit, raw}}}
    end
  end

  defp facet_option(_name, _key, value), do: {:ok, value}

  # -- helpers --------------------------------------------------------------------

  defp parse_integer(n) when is_integer(n), do: {:ok, n}

  defp parse_integer(raw) when is_binary(raw) do
    case Integer.parse(raw) do
      {n, ""} -> {:ok, n}
      _ -> :error
    end
  end

  defp parse_integer(_), do: :error

  # `Enum.map` that stops at the first `{:error, _}`.
  defp map_while(list, fun) do
    list
    |> Enum.reduce_while({:ok, []}, fn item, {:ok, acc} ->
      case fun.(item) do
        {:ok, value} -> {:cont, {:ok, [value | acc]}}
        error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, acc} -> {:ok, Enum.reverse(acc)}
      error -> error
    end
  end
end
