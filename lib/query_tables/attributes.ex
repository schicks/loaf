defmodule QueryTables.Attributes do
  @moduledoc false
  # Resolves a Table's attribute names to where they come from.

  alias QueryTables.Attribute

  @type source :: :grain | module
  @type t :: %{optional(atom) => {source, Attribute.t()}}

  @spec resolve(module, [module]) :: t
  def resolve(grain, providers) do
    sources =
      [{:grain, grain.attributes()} | Enum.map(providers, &{&1, &1.attributes()})]

    for {source, attributes} <- sources, attribute <- attributes, reduce: %{} do
      acc ->
        case Map.fetch(acc, attribute.name) do
          {:ok, {other, _}} ->
            raise ArgumentError,
                  "attribute #{inspect(attribute.name)} is provided by both " <>
                    "#{describe(other)} and #{describe(source)}"

          :error ->
            Map.put(acc, attribute.name, {source, attribute})
        end
    end
  end

  defp describe(:grain), do: "the grain"
  defp describe(provider), do: inspect(provider)
end
