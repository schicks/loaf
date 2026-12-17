defmodule QueryTables.Filters.Range do
  @moduledoc false
  # Shared by DateRange and NumericRange: an inclusive `{from, to}` where either end
  # may be nil for "unbounded".

  import Ecto.Query

  alias QueryTables.Filters.Source

  def validate({from, to}, valid?) do
    if Enum.all?([from, to], &(is_nil(&1) or valid?.(&1))),
      do: :ok,
      else: {:error, :expected_a_range}
  end

  def validate(_value, _valid?), do: {:error, :expected_a_range}

  # Raw params look like `%{"from" => "2026-01-01", "to" => ""}`; blank ends are open.
  def cast(raw, {from_key, to_key}, type) when is_map(raw) do
    with {:ok, from} <- cast_end(Map.get(raw, from_key), type),
         {:ok, to} <- cast_end(Map.get(raw, to_key), type) do
      {:ok, {from, to}}
    end
  end

  def cast(_raw, _keys, _type), do: {:error, :expected_a_range}

  defp cast_end(blank, _type) when blank in [nil, ""], do: {:ok, nil}

  defp cast_end(raw, type) do
    case Ecto.Type.cast(type, raw) do
      {:ok, value} -> {:ok, value}
      _ -> {:error, :invalid_value}
    end
  end

  def apply(query, {from, to}, filter, opts) do
    field = Source.field!(filter, opts)
    binding = Source.binding(opts)

    query =
      if is_nil(from),
        do: query,
        else: where(query, ^dynamic([], field(as(^binding), ^field) >= ^from))

    if is_nil(to), do: query, else: where(query, ^dynamic([], field(as(^binding), ^field) <= ^to))
  end
end
