defmodule QueryTables.Filters.DateRange do
  @moduledoc """
  An inclusive range of dates or times: `{from, to}`, either end may be `nil`.

      created: {QueryTables.Filters.DateRange, field: :inserted_at}

  Ends are `Date`, `NaiveDateTime` or `DateTime` and should match the field's type.
  Both ends are inclusive.
  """
  use QueryTables.Filter

  alias QueryTables.Filters.{Range, Source}

  @impl true
  def providers(opts), do: Source.providers(opts)

  @impl true
  def validate(value, _opts), do: Range.validate(value, &temporal?/1)

  @impl true
  def apply(query, value, opts, _context), do: Range.apply(query, value, __MODULE__, opts)

  defp temporal?(%Date{}), do: true
  defp temporal?(%NaiveDateTime{}), do: true
  defp temporal?(%DateTime{}), do: true
  defp temporal?(_), do: false
end
