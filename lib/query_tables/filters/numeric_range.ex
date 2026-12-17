defmodule QueryTables.Filters.NumericRange do
  @moduledoc """
  An inclusive range of numbers: `{min, max}`, either end may be `nil`.

      total: {QueryTables.Filters.NumericRange, field: :total_cents, provider: MyApp.OrderTotals}

  Ends are integers, floats or `Decimal`s. Rows where the field is null never
  match a range with at least one end.

  From params, the raw value is a map `%{"min" => "10", "max" => "99"}` (blank ends
  are open), cast with the Ecto type in the `:type` option (default `:integer`; also
  `:float`, `:decimal`).
  """
  use QueryTables.Filter

  alias QueryTables.Filters.{Range, Source}

  @impl true
  def validate_opts(opts), do: Source.check_opts(opts)

  @impl true
  def providers(opts), do: Source.providers(opts)

  @impl true
  def validate(value, _opts), do: Range.validate(value, &numeric?/1)

  @impl true
  def cast(raw, opts), do: Range.cast(raw, {"min", "max"}, Keyword.get(opts, :type, :integer))

  @impl true
  def apply(query, value, opts, _context), do: Range.apply(query, value, __MODULE__, opts)

  defp numeric?(n) when is_number(n), do: true
  defp numeric?(%Decimal{}), do: true
  defp numeric?(_), do: false
end
