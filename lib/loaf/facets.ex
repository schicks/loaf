defmodule Loaf.Facets do
  @moduledoc """
  Helpers for writing a Filter's `facets/4`.

  A Filter's Facets are the choices it offers for its value, each with a label and
  a count of matching rows under the rest of the Request ([ADR 0005](docs/adr/0005-facets-exclude-own-filter.md)). The Table
  hands `facets/4` a base query that already has the grain's scoping and every
  *other* active filter applied and nothing else (no select, sort or paging).
  `facets/4` returns a query selecting `%{value:, label:, count:}`; the Table
  enforces the limit.
  """

  import Ecto.Query

  alias Loaf.Filters.Source

  @doc """
  The common case: one facet per distinct value of `field`, counted, most frequent
  first (ties by value).

  The label is the value as text. Options:

    * `:binding` - where `field` lives: `:grain` (default) or an Attribute
      Provider's `binding()`. The provider must already be joined on `query`.
    * `:search` - a string; keeps only values whose text contains it, ignoring case.

  Counts are of grain rows, which is right because Attribute Providers yield at
  most one row per grain key.
  """
  @spec group_count(Ecto.Query.t(), atom, keyword) :: Ecto.Query.t()
  def group_count(query, field, opts \\ []) do
    binding = Keyword.get(opts, :binding, :grain)

    query
    |> search(binding, field, Keyword.get(opts, :search))
    |> group_by([], field(as(^binding), ^field))
    |> order_by([], desc: count(), asc: field(as(^binding), ^field))
    |> select([], %{
      value: field(as(^binding), ^field),
      label: fragment("?::text", field(as(^binding), ^field)),
      count: count()
    })
  end

  defp search(query, _binding, _field, term) when term in [nil, ""], do: query

  defp search(query, binding, field, term) when is_binary(term) do
    pattern = "%" <> Source.escape_like(term) <> "%"
    where(query, ^dynamic([], fragment("?::text ILIKE ?", field(as(^binding), ^field), ^pattern)))
  end
end
