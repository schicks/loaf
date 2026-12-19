defmodule Loaf.Bench.Data do
  @moduledoc false
  # Generates the synthetic dataset in Postgres with generate_series, so a million
  # orders take seconds. Deterministic: `setseed` fixes `random()`. (A volatile
  # argument to a LATERAL generate_series must mention the outer row, or Postgres
  # evaluates it once for the whole query.)
  #
  #   orders      N rows, the grain
  #   customers   N / 10
  #   order_items ~3 per order        (aggregated by OrderTotals)
  #   payments    ~1.5 per order      (aggregated by OrderPayments)
  #   shipments   80% of orders       (OrderShipment, OrderWarehouse)
  #   reviews     30% of orders       (OrderReview)
  #   returns     5% of orders        (OrderReturns, HasReturns)
  #   refunds     half the orders     (a second Member for the Multigrain, uuid key)
  #   order_tags  ~1.5 per order      (aggregated by OrderTags)
  #   warehouses  50

  alias Loaf.Bench.Repo

  @tables ~w(orders customers order_items payments shipments reviews returns order_tags warehouses refunds)

  def ensure!(rows, opts \\ []) do
    if Keyword.get(opts, :regenerate, false) or not present?(rows) do
      IO.puts("Generating #{rows} orders and their related tables...")

      {micros, _} =
        :timer.tc(fn -> generate!(rows, Keyword.get(opts, :statement_timeout_ms, 0)) end)

      IO.puts("  done in #{Float.round(micros / 1_000_000, 1)}s")
    else
      IO.puts("Reusing existing dataset of #{rows} orders (BENCH_REGENERATE=1 to rebuild)")
    end
  end

  def sizes do
    for table <- @tables do
      %{rows: [[count, size]]} =
        Repo.query!(
          "SELECT count(*), pg_size_pretty(pg_total_relation_size($1::text::regclass)) FROM #{table}",
          [table]
        )

      {table, count, size}
    end
  end

  defp present?(rows) do
    match?(%{rows: [[^rows]]}, Repo.query!("SELECT count(*) FROM orders"))
  rescue
    Postgrex.Error -> false
  end

  defp generate!(n, statement_timeout_ms) do
    Repo.checkout(
      fn ->
        Repo.query!("SET statement_timeout = 0")
        Repo.query!("SELECT setseed(0.42)")
        for table <- @tables, do: Repo.query!("DROP TABLE IF EXISTS #{table} CASCADE")

        Repo.query!("""
        CREATE TABLE warehouses AS
        SELECT g AS id, 'Warehouse ' || g AS name, (ARRAY['NA','EU','APAC','LATAM'])[1 + g % 4] AS region
        FROM generate_series(1, 50) g
        """)

        Repo.query!("""
        CREATE TABLE customers AS
        SELECT g AS id, 'Customer ' || g AS name, (ARRAY['free','pro','team','enterprise'])[1 + (g * 7) % 4] AS tier
        FROM generate_series(1, #{max(div(n, 10), 1)}) g
        """)

        Repo.query!("""
        CREATE TABLE orders AS
        SELECT g::bigint AS id,
               1 + (random() * #{max(div(n, 10), 1) - 1})::int AS customer_id,
               (ARRAY['open','paid','shipped','delivered','cancelled'])[1 + (random() * 4)::int] AS status,
               DATE '2024-01-01' + (random() * 1000)::int AS placed_on
        FROM generate_series(1, #{n}) g
        """)

        Repo.query!("""
        CREATE TABLE order_items AS
        SELECT row_number() OVER ()::bigint AS id, o.id AS order_id,
               1 + (random() * 4)::int AS qty, 100 + (random() * 9900)::int AS unit_price_cents
        FROM orders o, LATERAL generate_series(1, 1 + (o.id * 0 + random() * 4)::int)
        """)

        Repo.query!("""
        CREATE TABLE payments AS
        SELECT row_number() OVER ()::bigint AS id, o.id AS order_id,
               500 + (random() * 20000)::int AS amount_cents,
               (ARRAY['card','bank','wallet'])[1 + (random() * 2)::int] AS method
        FROM orders o, LATERAL generate_series(1, 1 + (o.id * 0 + random())::int)
        """)

        Repo.query!("""
        CREATE TABLE shipments AS
        SELECT o.id AS order_id, (ARRAY['ups','fedex','dhl','usps'])[1 + (random() * 3)::int] AS carrier,
               o.placed_on + (random() * 10)::int AS shipped_on, 1 + (random() * 49)::int AS warehouse_id
        FROM orders o WHERE random() < 0.8
        """)

        Repo.query!("""
        CREATE TABLE reviews AS
        SELECT o.id AS order_id, 1 + (random() * 4)::int AS rating FROM orders o WHERE random() < 0.3
        """)

        Repo.query!("""
        CREATE TABLE returns AS
        SELECT o.id AS id, o.id AS order_id, 'reason ' || (o.id % 7) AS reason FROM orders o WHERE random() < 0.05
        """)

        Repo.query!("""
        CREATE TABLE order_tags AS
        SELECT o.id AS order_id, 'tag' || (random() * 20)::int AS tag
        FROM orders o, LATERAL generate_series(1, (o.id * 0 + random() * 3)::int)
        """)

        Repo.query!("""
        CREATE TABLE refunds AS
        SELECT gen_random_uuid() AS id,
               (ARRAY['open','paid','shipped','delivered','cancelled'])[1 + (random() * 4)::int] AS status,
               DATE '2024-01-01' + (random() * 1000)::int AS placed_on
        FROM generate_series(1, #{max(div(n, 2), 1)}) g
        """)

        for sql <- [
              "ALTER TABLE refunds ADD PRIMARY KEY (id)",
              "ALTER TABLE orders ADD PRIMARY KEY (id)",
              "ALTER TABLE customers ADD PRIMARY KEY (id)",
              "ALTER TABLE warehouses ADD PRIMARY KEY (id)",
              "ALTER TABLE shipments ADD PRIMARY KEY (order_id)",
              "ALTER TABLE reviews ADD PRIMARY KEY (order_id)",
              "ALTER TABLE order_items ADD PRIMARY KEY (id)",
              "ALTER TABLE payments ADD PRIMARY KEY (id)",
              "ALTER TABLE returns ADD PRIMARY KEY (id)"
            ] do
          Repo.query!(sql, [], timeout: :infinity)
        end

        Repo.query!("ANALYZE", [], timeout: :infinity)
        Repo.query!("SET statement_timeout = #{statement_timeout_ms}")
      end,
      timeout: :infinity
    )
  end

  # Indexes are applied in named groups so a run can compare schemas. Every index
  # is named `bench_*` and dropped before the chosen groups are created.
  #
  #   pk      primary keys only (always present): what every table has
  #   fk      the foreign key on each child table a provider aggregates over
  #   filter  one index per filter, on the column it restricts
  #   sort    one index per sortable column that is cheap to index
  @index_groups %{
    fk: [
      "bench_items_order_id ON order_items (order_id)",
      "bench_payments_order_id ON payments (order_id)",
      "bench_returns_order_id ON returns (order_id)",
      "bench_tags_order_id ON order_tags (order_id)"
    ],
    filter: [
      "bench_orders_status ON orders (status, id)",
      "bench_orders_placed_on ON orders (placed_on, id)",
      "bench_customers_tier ON customers (tier, id)",
      "bench_shipments_carrier ON shipments (carrier, order_id)",
      "bench_warehouses_region ON warehouses (region, id)",
      "bench_reviews_rating ON reviews (rating, order_id)",
      "bench_refunds_status ON refunds (status, id)",
      "bench_refunds_placed_on ON refunds (placed_on, id)"
    ],
    sort: [
      "bench_orders_placed_desc ON orders (placed_on DESC NULLS LAST, id)",
      "bench_shipments_shipped_desc ON shipments (shipped_on DESC NULLS LAST, order_id)",
      "bench_refunds_placed_desc ON refunds (placed_on DESC NULLS LAST, id)"
    ]
  }

  def index_groups, do: Map.keys(@index_groups)

  def apply_indexes!(groups) do
    %{rows: existing} =
      Repo.query!(
        "SELECT indexname FROM pg_indexes WHERE schemaname = 'public' AND indexname LIKE 'bench\\_%'"
      )

    for [name] <- existing, do: Repo.query!("DROP INDEX IF EXISTS #{name}")

    for group <- groups, definition <- Map.fetch!(@index_groups, group) do
      Repo.query!("CREATE INDEX #{definition}", [], timeout: :infinity)
    end

    Repo.query!("ANALYZE", [], timeout: :infinity)
    :ok
  end
end
