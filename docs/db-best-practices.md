# Database best practices

How to get good performance out of QueryTables, from measurements against a million-order dataset joined across eight Attribute Providers (see [`bench/`](../bench/README.md)). Numbers below are medians on a 4-CPU machine with default Postgres settings; treat them as ratios, not promises.

The library cannot tune your database, so this document is mostly about what to put in it. The short version:

1. Index the key of every provider's child table (the column the provider joins on).
2. Index each filtered column together with the grain key, one index per filter.
3. Index each sortable column in the order the library sorts: `(col DIRECTION NULLS LAST, key)`.
4. Know which requests stay linear in the size of the grain however you index, and decide whether that is acceptable (see [What indexes cannot fix](#what-indexes-cannot-fix)).

## What the library asks of Postgres

A page is `grain LEFT JOIN provider subqueries ... WHERE filters AND cursor seek ORDER BY sort..., key LIMIT n+1`. Each provider's subquery is joined once, under its own binding, only when an attribute, sort or filter needs it. Three consequences drive everything below:

- **The cursor seek is a range on the key** (`key > $1`), so a page in key order costs about one page, however deep. The first benchmark run found the seek was written as `key > $1 OR key IS NULL`, which Postgres could only apply as a filter after reading every earlier row (42 ms at row 500,000 against 0.09 ms). The key is never null, so the library now emits the plain range.
- **Ordering is `col DIR NULLS LAST, key ASC`.** An index serves it only if it has exactly that order.
- **Provider subqueries are joined whole.** Postgres can stream them in key order (cheap, when the child table has an index on the join column) but cannot probe a `GROUP BY` subquery one row at a time. A request that needs a provider's value for every grain row, to sort or to filter, pays for every grain row.

## Index the provider join column

Every provider joins to the grain on a key. Index that column on the child table.

| Scenario (1M orders) | primary keys only | with child-table indexes |
| --- | ---: | ---: |
| 1 aggregate provider, first page | 253 ms | 0.5 ms |
| 4 providers, first page | 249 ms | 1.7 ms |
| 8 providers, first page | 1213 ms | 2.9 ms |
| all 15 attributes, tenth page | 622 ms | 3.7 ms |
| filter on an aggregate (`paid`), first page | 825 ms | 0.5 ms |

Without the index, an aggregate provider (`GROUP BY order_id` over `order_items`) is read in full and hashed for every page. With it, Postgres reads the child table in key order, aggregates as it goes, and stops at the page limit.

```sql
CREATE INDEX ON order_items (order_id);
CREATE INDEX ON payments (order_id);
```

One-to-one providers whose join column is already a primary key (shipments, reviews in the benchmark) need nothing more. Lookup providers that join the grain table to a reference table (`orders` to `customers`) use the primary keys on both sides.

## One index per filter

Filters are applied as `WHERE` predicates, and a key-ordered page walks the grain in key order until it has enough matches. The cost is therefore about `page size / selectivity` rows. At 12% selectivity that is cheap on the primary key alone; for a rare value it is not. Put an index on `(filtered column, key)` so Postgres can walk just the matching rows in key order.

| Filter (1M orders) | index |
| --- | --- |
| `status` | `orders (status, id)` |
| `placed` (date range) | `orders (placed_on, id)` |
| `tier` | `customers (tier, id)` |
| `carrier` | `shipments (carrier, order_id)` |
| `region` | `warehouses (region, id)` |
| `rating` | `reviews (rating, order_id)` |
| `has_returns` (`EXISTS`) | `returns (order_id)`, which is also the provider index |

You do not need an index for each combination of filters. Postgres drives from one index and checks the other filters on the rows it finds, and the benchmark's combined requests (six filters at once) were run with only the per-filter indexes above. Count queries and facets benefit as well: the `status` count fell from 35 ms to 12 ms and the `placed` count from 29 ms to 8 ms, because they become index-only scans.

Two caveats:

- A filter with several values (`IN (...)`) is not returned in key order from a `(col, key)` index, so Postgres scans and sorts or falls back to the key. This is still the right index; expect a plain scan when many values are selected.
- A low-cardinality column with no skew (a boolean, a status with three roughly equal values) gains little from its own index, because walking the primary key and filtering already stops after about three pages' worth of rows. Index it if the column is skewed or you filter on a rare value.

## One index per sortable column

The library sorts `col DESC NULLS LAST, key ASC` (or `ASC`, per request). Postgres can serve that from an index only if the index is declared in the same order, scanned forward for the first page and backward for a previous page:

```sql
CREATE INDEX ON orders (placed_on DESC NULLS LAST, id);
CREATE INDEX ON orders (placed_on ASC NULLS LAST, id);   -- only if clients sort ascending
```

A plain `(placed_on)` index does not serve it. In the benchmark, sorting by an indexed grain column went from 51 ms (sequential scan and sort) to 0.16 ms for the first page and 0.2 ms for the tenth.

Paging backwards (a `before` cursor) reads the same index scanned in reverse, so one index serves both directions of paging. The second line above is for clients that sort ascending, which is a different order.

### Deep paging on a nullable sort column

For a nullable sort column the seek has to say where nulls fall, so (for a descending sort) it is `col < $v OR col IS NULL OR (col = $v AND key > $k)`. Postgres cannot use that as one ordered range, so on very deep pages the cost grows with the offset. The benchmark covers pages one and ten, which are fine; it does not cover page ten thousand. If you expose deep paging on a nullable sort column, test it. The library does not know whether a column is `NOT NULL`, so it always writes the null branches; letting an Attribute declare that is a possible follow-up, untested here.

## What indexes cannot fix

These stay slow at a million rows regardless of indexes, because the request needs a value from every grain row before it can order or filter them:

| Request (1M orders, indexed) | first page | tenth page |
| --- | ---: | ---: |
| sort by a plain provider column (`shipped_on`) | 169 ms | 176 ms |
| sort by a lookup provider column (`customer_tier`) | 271 ms | 297 ms |
| sort by an aggregate (`total_cents`) | 784 ms | 941 ms |
| sort by a lookup column then an aggregate | 1023 ms | 1153 ms |
| kitchen sink (all attributes, six filters, sort on a grain column) | 1527 ms | 1627 ms |

Sorting by an attribute that lives in a provider means computing it for every grain row and sorting the lot; an index on the child table makes the reads cheaper (the aggregate sort halves, 1502 ms to 784 ms) but does not remove them. This is a property of joining provider subqueries whole, not of the indexes.

What to do instead, in the order we would reach for them:

1. **Sort by a grain column** wherever the product allows it. Those are the fast cases.
2. **Denormalise what you sort or filter on.** If users sort by order total, store `total_cents` on `orders` (maintained by a trigger or in the write path) and expose it as a grain Attribute, then index it as above. This is the standard answer to "sort by an aggregate".
3. **Use a summary table as the provider.** A provider can be any query. If a materialised view or summary table already has one row per grain key with the aggregates, the provider subquery is a plain index scan rather than a `GROUP BY`. Refresh it on whatever schedule the staleness allows.
4. **Narrow the grain first.** Filters on grain columns shrink the set before the provider work happens.

### A query shape worth considering

Postgres can only probe a provider one grain row at a time if the provider is joined with `LEFT JOIN LATERAL (...) ON true` and its `WHERE` mentions the outer key. Rewriting the kitchen sink by hand that way, with the same indexes:

| Request | current join shape | `LATERAL` |
| --- | ---: | ---: |
| kitchen sink, first page | 1627 ms | 41 ms |
| kitchen sink, tenth page | 1621 ms | 258 ms |
| sort by an aggregate, first page | 818 ms | 1859 ms |
| every row matching the kitchen-sink filters | 669 ms | 1061 ms |
| count filtered on an aggregate (`paid`) | 608 ms | 1499 ms |

`LATERAL` makes filtered, grain-sorted paging up to forty times faster, because Postgres can stop after the first matching rows, and makes whole-set work (counts, facets, sorting by an aggregate) about two to three times slower. A library that picked the shape per request (probe when the order is a grain column and the page is bounded, join whole otherwise) would get both. That is a change to the generated SQL, not a tuning step, and it is not part of this change; the figures above are from hand-written SQL, run once with warm caches.

## Counts and facets

- A **count** is its own query and has no select or sort joins, only the joins its filters need. An unfiltered count scans the grain: 18 ms per million rows here. A count filtered through a provider joins that provider whole (100 to 150 ms per million rows for a lookup or plain provider, 450 ms and up for an aggregate). If a page does not need an exact total, request `count: :none`, which skips the query entirely.
- A **facet** runs a grouped count that excludes its own filter, so a request with four facets runs four grouped queries on top of the page and count. They scan every grain row that survives the *other* filters: 50 ms for `status`, 190 to 290 ms for provider-backed facets over a million orders, 2 s for four facets under the full kitchen-sink filter set. Ask for the facets a screen shows and no more, and fetch them separately from the page (they already are a separate call) so the page does not wait for them.
- Neither benefits much from the filter and sort indexes except through index-only scans (the `status` and `placed` counts). Their cost is in the volume of rows, so the lever is fewer rows: filter first, ask for fewer facets, or cache facet results for unfiltered requests.

## Postgres settings that matter

Settings mattered less than the indexes. We tried the kitchen-sink query with `random_page_cost = 1.1`, with `work_mem = 64MB`, and with hash and merge joins disabled: the first changed nothing (1.9 s either way), the second was slower (2.7 s), and the third was far slower (29 s), because without hash or merge joins Postgres re-aggregates every provider subquery for each grain row. So:

- Leave the join methods alone. The planner's fallback to hash and merge joins is what keeps provider subqueries tolerable.
- **`ANALYZE`** after loading data or building an index. A plan that joins eight providers depends on row estimates, and a stale estimate picks a plan that reads everything.
- `random_page_cost` near 1.1 is still the usual advice for SSDs, but we did not measure a benefit on this dataset, which fits in memory.

## Checking your own tables

The benchmark is a template. To check a real table, run the request you care about and look at the plan:

```sql
EXPLAIN (ANALYZE, BUFFERS) <the generated SQL>
```

Compare rows *read* with rows returned. A page of 26 rows that reads 500,000 is slow in a way that gets worse as the table grows; one that reads 26 to 300 will stay fast. `mise run bench` with `BENCH_DUMP=dir` writes the SQL of every benchmarked query so you can reproduce a case in `psql`.

## Reproducing the numbers

```
mise run bench                            # tuned: provider, filter and sort indexes
BENCH_INDEXES=none mise run bench         # primary keys only
```

Saved reports from the runs quoted here are in [`bench/results/`](../bench/results): `1m-baseline-pk-only.md` and `1m-indexed.md`.
