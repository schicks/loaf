defmodule Loaf.Page do
  @moduledoc """
  The result of running a Request: rows, the total count, and cursors for
  adjacent pages.

  Rows are plain maps keyed by attribute name and always include the grain key.
  * `rows` - the selected attributes of each row, as maps.
  * `total` - rows matching the filters, not just this page; `nil` when the
    request asked for `count: :none`.
  * `has_more` - whether more rows follow in the direction you paged.
  * `next_cursor` / `prev_cursor` - opaque tokens to pass back as
    `cursor: {:after, token}` or `{:before, token}` in the next `Loaf.Request`.
    A token is valid only for the sort it was issued for.

  See the [running requests guide](docs/guides/running-requests.md).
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
