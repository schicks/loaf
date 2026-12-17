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
