# Multigrain: one list, several grains

Grains that don't line up (orders and refunds, say) can share one sorted, paged list. A **Multigrain** takes several Tables, the **Members**, that provide the same attributes and filters by name:

```elixir
# Each Member's Grain also declares `key_type:`, e.g. `use Loaf.Grain, key: :id, key_type: :integer, ...`
defmodule MyApp.Timeline do
  use Loaf.Multigrain,
    repo: MyApp.Repo,
    members: [orders: MyApp.OrderTable, refunds: {MyApp.RefundTable, label: "Money back"}],
    attributes: [:status, :placed_on],
    filters: [:status, :placed],
    sort: [placed_on: :desc]
end

{:ok, page} = MyApp.Timeline.run(%Loaf.Request{select: [:status, :type]}, context)
page.rows
#=> [%{id: {:refunds, "6b0b..."}, status: "paid", type: :refunds},
#=>  %{id: {:orders, 7}, status: "open", type: :orders}, ...]
```

The `sort` is the default order and must fit in the shared attributes. Ids combine the Member's tag with its Grain key, so they are unique across the list. Each Member runs as its own query and they are joined with `UNION ALL`; no Member reads more than a page. A built-in `type` attribute holds the tag, can be sorted (by Member order) and filtered (`filters: %{type: [:refunds]}` skips the other Members), and `MyApp.Timeline.facets/4` returns its facet with a count per Member. See `Loaf.Multigrain` and ADRs [0006](../adr/0006-multigrain-is-a-union-of-independent-branches.md) and [0007](../adr/0007-grains-declare-their-key-type.md).

Members rarely share every column: a refund has an internal approver, an order does not. Any selectable attribute of a Member that isn't in `attributes:` is a **Detail Attribute**: select it by name and it comes back under `:details`, only on rows of Members that have it (`%{id: {:refunds, "6b0b..."}, details: %{approver: "dana"}}` beside `%{id: {:orders, 7}}`). Detail attributes can't be sorted or filtered by (list one in `attributes:` to share it), and are read in one extra query per Member on the page, only when selected ([ADR 0008](../adr/0008-multigrain-detail-attributes-are-read-after-the-union.md)).
