defmodule QueryTables.Attribute do
  @moduledoc """
  A named column of a Table that can be displayed (`selectable`), sorted by
  (`sortable`), or both.
  """

  @enforce_keys [:name]
  defstruct [:name, sortable: false, selectable: true]

  @type t :: %__MODULE__{name: atom, sortable: boolean, selectable: boolean}

  @doc """
  Normalises an attribute declaration: `:name` or `{:name, opts}`.

  Options are `sortable` (default `false`: sorting is opt-in, since it is
  usually only cheap on indexed columns) and `selectable` (default `true`).
  """
  @spec new(atom | {atom, keyword}) :: t
  def new(name) when is_atom(name), do: new({name, []})

  def new({name, opts}) when is_atom(name) and is_list(opts) do
    opts = Keyword.validate!(opts, sortable: false, selectable: true)
    struct!(__MODULE__, [name: name] ++ opts)
  end
end
