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

  @doc """
  Builds a Request from string-keyed params, such as Phoenix's, for `table`.

  Recognised keys (others are ignored):

    * `"select"`: attribute names, a list or a comma-separated string
    * `"filters"`: a map of filter name to raw value, turned into a typed value by
      the filter's `cast/2` (a filter without one passes the raw value through).
      Blank strings are dropped, so an empty form field leaves its filter inactive.
    * `"sort"`: a list or comma-separated string of `"name"` or `"name:asc"` /
      `"name:desc"`
    * `"page_size"`: a positive integer, at most the `:max_page_size` option
      (default 100)
    * `"after"` or `"before"`: a cursor token from a previous Page (not both)
    * `"count"`: `"exact"` or `"none"`
    * `"facet_opts"`: a map of filter name to a map of options, for example
      `%{"status" => %{"search" => "sh", "limit" => "20"}}`. `"limit"` is cast to an
      integer; other option names must already exist as atoms (so only ones your
      filters actually use).

  Names are matched against the Table's declared attributes and filters, so no
  atoms are created from params. Returns `{:ok, request}`, or a tagged error naming
  the offender: `{:unknown_attribute, "x"}`, `{:unknown_filter, "x"}`,
  `{:invalid_filter_value, :name, reason}` and so on. This is a convenience layer:
  the core consumes the typed struct, which may be built directly.
  """
  @spec from_params(module, map, keyword) :: {:ok, t} | {:error, term}
  def from_params(table, params, opts \\ []),
    do: QueryTables.Params.to_request(table, params, opts)

  @doc "Builds a request, raising on unknown fields."
  @spec new(keyword | map) :: t
  def new(fields \\ []), do: struct!(__MODULE__, fields)
end
