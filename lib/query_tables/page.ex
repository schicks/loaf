defmodule QueryTables.Page do
  @moduledoc """
  The result of running a Request: rows, the total count, and cursors for
  adjacent pages.

  Rows are plain maps keyed by attribute name and always include the grain key.
  `total` is `nil` when the request asked for `count: :none`.
  """

  defstruct rows: [], total: nil, next_cursor: nil, prev_cursor: nil, has_more: false

  @type t :: %__MODULE__{
          rows: [map],
          total: non_neg_integer | nil,
          next_cursor: String.t() | nil,
          prev_cursor: String.t() | nil,
          has_more: boolean
        }
end
