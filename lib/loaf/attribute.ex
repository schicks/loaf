defmodule Loaf.Attribute do
  @moduledoc """
  A named column of a Table that can be displayed (`selectable`), sorted by
  (`sortable`), or both.

  `nullable` (default `true`) may be set to `false` for an attribute that is never
  null. It lets keyset paging add a range bound on the attribute when it is the
  first sort key, which an index on it can use (see [Database best practices](docs/db-best-practices.md)). Declaring it
  for a column that does hold nulls drops those rows from paged results.
  """

  @enforce_keys [:name]
  defstruct [:name, sortable: false, selectable: true, nullable: true]

  @type t :: %__MODULE__{
          name: atom,
          sortable: boolean,
          selectable: boolean,
          nullable: boolean
        }

  @doc """
  Normalises an attribute declaration: `:name` or `{:name, opts}`.

  Options are `sortable` (default `false`: sorting is opt-in, since it is
  usually only cheap on indexed columns), `selectable` (default `true`) and
  `nullable` (default `true`).
  """
  @spec new(atom | {atom, keyword}) :: t
  def new(name) when is_atom(name), do: new({name, []})

  def new({name, opts}) when is_atom(name) and is_list(opts) do
    opts = Keyword.validate!(opts, sortable: false, selectable: true, nullable: true)
    struct!(__MODULE__, [name: name] ++ opts)
  end
end
