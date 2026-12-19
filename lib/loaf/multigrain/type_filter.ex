defmodule Loaf.Multigrain.TypeFilter do
  @moduledoc false
  # The Filter behind a Multigrain's Type Attribute. Its value is a list of tags. It
  # restricts nothing in a query: the runner leaves the Members whose tag is not
  # listed out of the union altogether. `[]` restricts nothing.
  use Loaf.Filter

  @impl true
  def apply(query, _tags, _opts, _context), do: query

  @impl true
  def validate(tags, opts) when is_list(tags) do
    case Enum.reject(tags, &(&1 in Keyword.fetch!(opts, :tags))) do
      [] -> :ok
      unknown -> {:error, {:unknown_tags, unknown}}
    end
  end

  def validate(_value, _opts), do: {:error, :expected_a_list}

  # From params: tag names as strings, matched against the known tags (no atoms are
  # created). Blank strings are dropped.
  @impl true
  def cast(raw, opts) when is_binary(raw), do: cast([raw], opts)

  def cast(raw, opts) when is_list(raw) do
    tags = Keyword.fetch!(opts, :tags)

    raw
    |> Enum.reject(&(&1 == ""))
    |> Enum.reduce_while({:ok, []}, fn name, {:ok, acc} ->
      case is_binary(name) && Enum.find(tags, &(Atom.to_string(&1) == name)) do
        tag when is_atom(tag) and tag != nil and tag != false -> {:cont, {:ok, [tag | acc]}}
        _ -> {:halt, {:error, :invalid_value}}
      end
    end)
    |> case do
      {:ok, found} -> {:ok, Enum.reverse(found)}
      error -> error
    end
  end

  def cast(_raw, _opts), do: {:error, :expected_a_list}
end
