defmodule QueryTables.Request do
  @moduledoc """
  The complete description of what a caller wants from a Table: selected
  attributes, filter values, sort order, page size and cursor.
  """

  defstruct select: [],
            filters: %{},
            sort: [],
            page_size: 25,
            cursor: nil,
            facet_opts: %{},
            count: :exact

  @type cursor :: {:after, String.t()} | {:before, String.t()} | nil

  @type t :: %__MODULE__{
          select: [atom],
          filters: %{optional(atom) => term},
          sort: [{atom, :asc | :desc}],
          page_size: pos_integer,
          cursor: cursor,
          facet_opts: %{optional(atom) => map},
          count: :exact | :none
        }

  @doc "Builds a request, raising on unknown fields."
  @spec new(keyword | map) :: t
  def new(fields \\ []), do: struct!(__MODULE__, fields)
end
