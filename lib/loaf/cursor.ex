defmodule Loaf.Cursor do
  @moduledoc """
  Opaque, unsigned tokens marking a position in a sorted Table.

  A token carries the boundary row's sort values and a hash of the sort spec it
  was issued for, so a token is rejected when the sort changes. Column names
  never come from the token ([ADR 0003](docs/adr/0003-keyset-or-expansion-with-grain-key-tiebreak.md), spec section 6).
  """

  @version 1

  @type sort_spec :: [{atom, :asc | :desc}]

  @spec encode([term], sort_spec) :: String.t()
  def encode(values, sort_spec) when is_list(values) do
    {@version, hash(sort_spec), values}
    |> :erlang.term_to_binary()
    |> Base.url_encode64(padding: false)
  end

  @spec decode(term, sort_spec) :: {:ok, [term]} | {:error, :invalid_cursor}
  def decode(token, sort_spec) when is_binary(token) do
    expected = hash(sort_spec)

    with {:ok, binary} <- Base.url_decode64(token, padding: false),
         {:ok, {@version, ^expected, values}} when is_list(values) <- safe_decode(binary) do
      {:ok, values}
    else
      _ -> {:error, :invalid_cursor}
    end
  end

  def decode(_token, _sort_spec), do: {:error, :invalid_cursor}

  defp safe_decode(binary) do
    {:ok, :erlang.binary_to_term(binary, [:safe])}
  rescue
    ArgumentError -> :error
  end

  defp hash(sort_spec), do: :erlang.phash2(sort_spec)
end
