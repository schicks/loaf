# Benchmark

A benchmark for the query shapes Loaf generates, run against simulated data in a local Postgres. It exists to find slow cases and to check that tuning (indexes on our own tables, changes to the generated SQL) actually helps. The advice drawn from it is in [`docs/db-best-practices.md`](../docs/db-best-practices.md).

```
mise run bench                         # 1,000,000 orders, all indexes
BENCH_ROWS=100000 mise run bench       # a quicker, smaller run
BENCH_INDEXES=none mise run bench      # primary keys only (the baseline)
```

Nothing here runs in CI or in `mix test`.

## The data

`Orders` is the Table. The grain is one row per order and the key is `id`. Eight Attribute Providers join to it on `order_id`, covering the provider shapes people actually write:

| Provider | Shape | Attributes |
| --- | --- | --- |
| `OrderShipment` | plain child table | `carrier`, `shipped_on` |
| `OrderReview` | plain child table | `rating` |
| `OrderCustomer` | lookup (orders joined to customers) | `customer_name`, `customer_tier` |
| `OrderWarehouse` | joined (shipments joined to warehouses) | `warehouse_name`, `warehouse_region` |
| `OrderTotals` | aggregate (`GROUP BY` order_items) | `total_cents`, `item_count` |
| `OrderPayments` | aggregate | `paid_cents`, `payment_count` |
| `OrderReturns` | aggregate | `return_count` |
| `OrderTags` | aggregate | `tag_count` |

Data is generated deterministically with `generate_series` and a fixed seed, then reused on the next run. Only primary keys exist after generation; the indexes under test are added per run (see `BENCH_INDEXES`).

## The scenarios

Each scenario is timed as up to four measures:

- `p1` the first page (page query only).
- `p10` the tenth page, reached by following nine real cursors.
- `count` the total-count query.
- `facets` the facet queries, for scenarios that name them.

Groups: `grain` (a straight grain with and without grain attributes), `filter` (each of the eight filters alone), `attributes` (1, 4, 8 and all 15 attributes across providers), `sort` (a grain column, a plain provider, a lookup provider, an aggregate provider, a multi-key sort), `kitchen_sink` (everything at once) and `multigrain` (a Multigrain of orders and 500k UUID-keyed refunds: a page, a filtered page, a low-cardinality sort, one Member only, and the type facet). A measure is skipped, and says so, if the scenario returns too few rows to reach the tenth page.

## Reading the report

Each row gives the median and the min to max over the iterations, a verdict against the budget (page measures 100 ms, count and facets 500 ms), and what the slowest query's `EXPLAIN (ANALYZE)` showed: rows read, sorts, and sequential scans. Rows read is what to compare: a page that returns 50 rows but reads 500,000 is slow in a way that gets worse as the table grows.

## Environment variables

| Variable | Default | |
| --- | --- | --- |
| `BENCH_ROWS` | `1000000` | Orders to generate. Other tables scale from it. |
| `BENCH_ITERATIONS` | `7` | Timed runs per measure, after one warm-up. |
| `BENCH_TIMEOUT_MS` | `30000` | `statement_timeout` for every query. |
| `BENCH_INDEXES` | `fk,filter,sort` | Index groups to create. `none` leaves primary keys only. |
| `BENCH_ONLY` | all | Run scenarios whose name contains this text. |
| `BENCH_REGENERATE` | unset | Set to rebuild the data even if it exists. |
| `BENCH_STRICT` | unset | Exit non-zero if any measure is over budget. |
| `BENCH_OUT` | `bench/results/latest.md` | Where to write the report. |
| `BENCH_DUMP` | unset | Directory to write the SQL of every explained query, to reproduce in `psql`. |
| `BENCH_DB` | `loaf_bench` | Database name (created if missing). |

The usual `PGHOST`, `PGPORT`, `PGUSER` and `PGPASSWORD` variables apply.

## Saved results

`bench/results/` holds reports worth keeping, named by size and index set. They were produced on a 4-CPU, 15 GB machine with default Postgres settings (`shared_buffers` 128MB, `work_mem` 4MB), so compare them with each other rather than with your hardware.
