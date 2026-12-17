defmodule QueryTables.Filters.Ilike do
  @moduledoc """
  Case-insensitive substring match.

      customer: {QueryTables.Filters.Ilike, field: :customer_name, provider: MyApp.OrderCustomer}

  The value is a string; `%`, `_` and `\\` in it match literally. An empty string
  restricts nothing. Rows where the field is null never match.
  """
  use QueryTables.Filter

  import Ecto.Query

  alias QueryTables.Filters.Source

  @impl true
  def validate_opts(opts), do: Source.check_opts(opts)

  @impl true
  def providers(opts), do: Source.providers(opts)

  @impl true
  def validate(value, _opts) when is_binary(value), do: :ok
  def validate(_value, _opts), do: {:error, :expected_a_string}

  @impl true
  def cast(raw, _opts) when is_binary(raw), do: {:ok, raw}
  def cast(_raw, _opts), do: {:error, :expected_a_string}

  @impl true
  def apply(query, "", _opts, _context), do: query

  def apply(query, value, opts, _context) do
    field = Source.field!(__MODULE__, opts)
    binding = Source.binding(opts)
    pattern = "%" <> Source.escape_like(value) <> "%"

    where(query, ^dynamic([], ilike(field(as(^binding), ^field), ^pattern)))
  end
end
