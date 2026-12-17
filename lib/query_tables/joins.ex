defmodule QueryTables.Joins do
  @moduledoc false

  import Ecto.Query

  @doc """
  Left-joins an Attribute Provider to the grain under the provider's own binding,
  unless it is already joined. Selects, sorts and filters that need the same
  provider therefore share one join.
  """
  def ensure(query, provider, key, context) do
    binding = provider.binding()

    if has_named_binding?(query, binding) do
      query
    else
      join_key = provider.join_key()

      join(query, :left, [grain: g], p in subquery(provider.query(context)),
        as: ^binding,
        on: field(p, ^join_key) == field(g, ^key)
      )
    end
  end
end
