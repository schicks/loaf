defmodule QueryTables.Filters.Source do
  @moduledoc false
  # Shared option handling for the built-in filters: which field they restrict, and
  # whether it lives on the grain or on an Attribute Provider (joined lazily).
  #
  #   field: :placed_on                          a grain field
  #   field: :total_cents, provider: MyProvider  an attribute of that provider

  def field!(filter, opts) do
    case Keyword.fetch(opts, :field) do
      {:ok, field} when is_atom(field) and not is_nil(field) ->
        field

      _ ->
        raise ArgumentError, "#{inspect(filter)} requires a :field option, got: #{inspect(opts)}"
    end
  end

  # For the built-ins' `validate_opts/1`.
  def check_opts(opts) do
    case Keyword.fetch(opts, :field) do
      {:ok, field} when is_atom(field) and not is_nil(field) ->
        :ok

      _ ->
        {:error,
         "requires a :field option (the attribute or grain field to filter), got: #{inspect(opts)}"}
    end
  end

  def binding(opts) do
    case Keyword.get(opts, :provider) do
      nil -> :grain
      provider -> provider.binding()
    end
  end

  def providers(opts), do: opts |> Keyword.get(:provider) |> List.wrap()

  @doc false
  # Makes `%`, `_` and `\\` in user input match literally in LIKE/ILIKE.
  def escape_like(value), do: String.replace(value, ["\\", "%", "_"], &("\\" <> &1))
end
