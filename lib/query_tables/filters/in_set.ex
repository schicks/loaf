defmodule QueryTables.Filters.InSet do
  @moduledoc """
  Set membership: keeps rows whose field is one of the given values.

      status: {QueryTables.Filters.InSet, field: :status}

  The value is a list; `[]` restricts nothing. `nil` in the list matches rows
  where the field is null, so a "(none)" choice works.

  Offers Facets: each distinct value of the field with its count
  (`QueryTables.Facets.group_count/3`). The facet option `search` narrows them to
  values containing the text.

  From params, the raw value is a list of strings (or one string), cast with the Ecto
  type in the `:type` option (default `:string`). Blank strings are dropped, which
  absorbs the empty hidden input that Phoenix forms add to multi-selects. A JSON
  `null` in the list becomes `nil`.
  """
  use QueryTables.Filter

  import Ecto.Query

  alias QueryTables.Facets
  alias QueryTables.Filters.Source

  @impl true
  def validate_opts(opts), do: Source.check_opts(opts)

  @impl true
  def providers(opts), do: Source.providers(opts)

  @impl true
  def validate(values, _opts) when is_list(values), do: :ok
  def validate(_value, _opts), do: {:error, :expected_a_list}

  @impl true
  def cast(raw, opts) when is_binary(raw), do: cast([raw], opts)

  def cast(raw, opts) when is_list(raw) do
    type = Keyword.get(opts, :type, :string)

    raw
    |> Enum.reject(&(&1 == ""))
    |> Enum.reduce_while({:ok, []}, fn
      nil, {:ok, acc} ->
        {:cont, {:ok, [nil | acc]}}

      value, {:ok, acc} ->
        case Ecto.Type.cast(type, value) do
          {:ok, cast} -> {:cont, {:ok, [cast | acc]}}
          _ -> {:halt, {:error, :invalid_value}}
        end
    end)
    |> case do
      {:ok, values} -> {:ok, Enum.reverse(values)}
      error -> error
    end
  end

  def cast(_raw, _opts), do: {:error, :expected_a_list}

  @impl true
  def facets(query, opts, facet_opts, _context) do
    Facets.group_count(query, Source.field!(__MODULE__, opts),
      binding: Source.binding(opts),
      search: Map.get(facet_opts, :search)
    )
  end

  @impl true
  def apply(query, [], _opts, _context), do: query

  def apply(query, values, opts, _context) do
    field = Source.field!(__MODULE__, opts)
    binding = Source.binding(opts)

    case Enum.split_with(values, &is_nil/1) do
      {[], values} ->
        where(query, ^dynamic([], field(as(^binding), ^field) in ^values))

      {_nils, []} ->
        where(query, ^dynamic([], is_nil(field(as(^binding), ^field))))

      {_nils, values} ->
        where(
          query,
          ^dynamic(
            [],
            field(as(^binding), ^field) in ^values or is_nil(field(as(^binding), ^field))
          )
        )
    end
  end
end
