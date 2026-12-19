defmodule Loaf.Bench.Scenarios do
  @moduledoc false
  # The cases of interest. Each scenario is timed as:
  #
  #   p1      the first page            (the page query alone, count: :none)
  #   p10     the tenth page            (reached by following nine real cursors)
  #   count   the total-count query
  #   facets  the facet queries named in `:facets` (when given)
  #
  # A scenario runs against `Bench.OrdersTable` unless it names another `:module`.
  #
  # Filter values are chosen to be selective but not extreme (5% to 25% of orders);
  # the reasoning is in docs/db-best-practices.md.

  alias Loaf.Request

  @attrs [
    :status,
    :placed_on,
    :total_cents,
    :item_count,
    :customer_name,
    :customer_tier,
    :carrier,
    :shipped_on,
    :warehouse_name,
    :warehouse_region,
    :paid_cents,
    :payment_count,
    :return_count,
    :rating,
    :tag_count
  ]

  @filters %{
    status: ["open"],
    placed: {~D[2025-01-01], ~D[2025-03-31]},
    tier: ["enterprise"],
    carrier: ["dhl"],
    region: ["EU"],
    paid: {20_000, nil},
    rating: {4, nil},
    has_returns: true
  }

  @facet_filters [:status, :tier, :carrier, :region]

  def all do
    grain() ++ filters() ++ attributes() ++ sorts() ++ kitchen_sink() ++ multigrain()
  end

  defp scenario(group, name, fields, extra \\ []) do
    %{
      group: group,
      name: "#{group}/#{name}",
      request: Request.new(fields),
      facets: Keyword.get(extra, :facets, []),
      module: Keyword.get(extra, :module, Loaf.Bench.OrdersTable)
    }
  end

  defp grain do
    [
      scenario(:grain, "key-only", select: []),
      scenario(:grain, "grain-attrs", select: [:status, :placed_on])
    ]
  end

  # One scenario per filter, alone, selecting nothing, so the cost is the filter's.
  defp filters do
    for {name, value} <- @filters do
      facets = if name in @facet_filters, do: [name], else: []
      scenario(:filter, to_string(name), [select: [], filters: %{name => value}], facets: facets)
    end
  end

  # Selecting attributes from more and more providers, with no filters or sort.
  defp attributes do
    [
      scenario(:attributes, "1-plain-provider", select: [:carrier]),
      scenario(:attributes, "1-aggregate-provider", select: [:total_cents, :item_count]),
      scenario(:attributes, "4-providers",
        select: [:carrier, :total_cents, :customer_tier, :rating]
      ),
      scenario(:attributes, "8-providers",
        select: [
          :total_cents,
          :customer_tier,
          :carrier,
          :warehouse_region,
          :paid_cents,
          :return_count,
          :rating,
          :tag_count
        ]
      ),
      scenario(:attributes, "all-15", select: @attrs)
    ]
  end

  # Sorting by a column of each kind, selecting only the key.
  defp sorts do
    [
      scenario(:sort, "grain-indexed", select: [], sort: [placed_on: :desc]),
      scenario(:sort, "plain-provider", select: [], sort: [shipped_on: :desc]),
      scenario(:sort, "lookup-provider", select: [], sort: [customer_tier: :asc]),
      scenario(:sort, "aggregate-provider", select: [], sort: [total_cents: :desc]),
      scenario(:sort, "multi-key", select: [], sort: [customer_tier: :asc, total_cents: :desc])
    ]
  end

  # Everything at once: all attributes, six filters (two on aggregates, one EXISTS),
  # and facets. `all-of-it` sorts by a lookup column and an aggregate, the worst case;
  # `grain-sort` is the same request sorted by an indexed grain column.
  defp kitchen_sink do
    filters = %{
      status: ["open", "paid"],
      placed: {~D[2024-06-01], ~D[2025-12-31]},
      tier: ["enterprise", "team"],
      carrier: ["dhl", "ups"],
      paid: {5_000, nil},
      has_returns: true
    }

    for {name, sort} <- [
          {"all-of-it", [customer_tier: :asc, total_cents: :desc]},
          {"grain-sort", [placed_on: :desc]}
        ] do
      scenario(
        :kitchen_sink,
        name,
        [select: @attrs, filters: filters, sort: sort],
        facets: [:status, :tier, :carrier, :region]
      )
    end
  end

  # The Multigrain of orders and refunds: one UNION ALL branch per Member, sorted by
  # the shared, indexed `placed_on` unless said otherwise.
  defp multigrain do
    m = [module: Loaf.Bench.Timeline]

    [
      scenario(:multigrain, "page", [select: [:status, :placed_on]], m),
      scenario(
        :multigrain,
        "filtered",
        [
          select: [:status],
          filters: %{status: ["open"], placed: {~D[2025-01-01], ~D[2025-03-31]}}
        ],
        m
      ),
      scenario(:multigrain, "sort-status", [select: [:status], sort: [status: :asc]], m),
      scenario(:multigrain, "one-member", [select: [:status], filters: %{type: [:refunds]}], m),
      scenario(:multigrain, "type-facet", [select: []], [facets: [:type]] ++ m)
    ]
  end
end
