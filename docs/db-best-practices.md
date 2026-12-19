# Database best practices

How to get good performance out of Loaf, from measurements against a million-order dataset joined across eight Attribute Providers (see [`bench/`](https://github.com/schicks/loaf/blob/main/bench/README.md)). Numbers below are medians on a 4-CPU machine with default Postgres settings; treat them as ratios, not promises.

The library cannot tune your database, so this document is mostly about what to put in it. The short version:

1. Index the key of every provider's child table (the column the provider joins on).
2. Index each filtered column together with the grain key, one index per filter.
3. Index each sortable column in the order the library sorts: `(col DIRECTION NULLS LAST, key)`.
4. Declare sort attributes that are never null with `nullable: false`, so deep pages can use the index (see [Deep paging](#deep-paging-and-nullable-sort-columns)).
5. Know which requests stay linear in the size of the grain however you index, and decide whether that is acceptable (see [What indexes cannot fix](#what-indexes-cannot-fix)).

## What the library asks of Postgres

A page is `grain LEFT JOIN provider subqueries ... WHERE filters AND cursor seek ORDER BY sort..., key LIMIT n+1`. Each provider's subquery is joined once, under its own binding, only when an attribute, sort or filter needs it. Three consequences drive everything below:

- **The cursor seek is a range on the key** (`key > $1`), so a page in key order costs about one page, however deep. The first benchmark run found the seek was written as `key > $1 OR key IS NULL`, which Postgres could only apply as a filter after reading every earlier row (42 ms at row 500,000 against 0.09 ms). The key is never null, so the library emits the plain range, and does the same for any attribute declared `nullable: false`.
- **Ordering is `col DIR NULLS LAST, key ASC`.** An index serves it only if it has exactly that order.
- **Provider subqueries are joined whole.** Postgres can stream them in key order (cheap, when the child table has an index on the join column) but cannot probe a `GROUP BY` subquery one row at a time. A request that needs a provider's value for every grain row, to sort or to filter, pays for every grain row.

## Index the provider join column

Every provider joins to the grain on a key. Index that column on the child table.

| Scenario (1M orders) | primary keys only | with child-table indexes |
| --- | ---: | ---: |
| 1 aggregate provider, first page | 202 ms | 0.27 ms |
| 4 providers, first page | 195 ms | 1.3 ms |
| 8 providers, first page | 905 ms | 2.2 ms |
| all 15 attributes, tenth page | 480 ms | 2.5 ms |
| filter on an aggregate (`paid`), first page | 722 ms | 0.26 ms |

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

You do not need an index for each combination of filters. Postgres drives from one index and checks the other filters on the rows it finds, and the benchmark's combined requests (six filters at once) were run with only the per-filter indexes above. Count queries benefit as well: the `status` count fell from 25 ms to 7.5 ms and the `placed` count from 21 ms to 5.1 ms, because they become index-only scans.

Two caveats:

- A filter with several values (`IN (...)`) is not returned in key order from a `(col, key)` index, so Postgres scans and sorts or falls back to the key. This is still the right index; expect a plain scan when many values are selected.
- A low-cardinality column with no skew (a boolean, a status with three roughly equal values) gains little from its own index, because walking the primary key and filtering already stops after about three pages' worth of rows. Index it if the column is skewed or you filter on a rare value.

## One index per sortable column

The library sorts `col DESC NULLS LAST, key ASC` (or `ASC`, per request). Postgres can serve that from an index only if the index is declared in the same order, scanned forward for the first page and backward for a previous page:

```sql
CREATE INDEX ON orders (placed_on DESC NULLS LAST, id);
CREATE INDEX ON orders (placed_on ASC NULLS LAST, id);   -- only if clients sort ascending
```

A plain `(placed_on)` index does not serve it. In the benchmark, sorting by an indexed grain column went from 37 ms (sequential scan and sort) to 0.15 ms for the first page and 0.17 ms for the tenth.

Paging backwards (a `before` cursor) reads the same index scanned in reverse, so one index serves both directions of paging. The second line above is for clients that sort ascending, which is a different order.

### Deep paging and nullable sort columns

For a column that may be null the seek has to say where nulls fall, so (for a descending sort) it is `col < $v OR col IS NULL OR (col = $v AND key > $k)`. Postgres cannot use that as one ordered range: it walks the index from its start and filters, so a deep page costs more the deeper it is. Two things avoid that:

- **Declare the attribute `nullable: false`** (`placed_on: [sortable: true, nullable: false]`) when it never holds null. The null branch goes, the seek becomes a plain range, and the library also adds a redundant bound on the first sort column that an index on it can use. Declaring it for a column that does hold nulls drops those rows from paged results, so only do it for `NOT NULL` columns.
- Paging *backwards* gets the bound whatever you declare, because nulls sort last and never come before a value.

On two 500k-row tables a deep forward page fell from about 25 ms to 0.3 ms with the bound, and in the benchmark's 1M-row Multigrain a tenth page costs the same as the first.

## What indexes cannot fix

These stay slow at a million rows regardless of indexes, because the request needs a value from every grain row before it can order or filter them:

| Request (1M orders, indexed) | first page | tenth page |
| --- | ---: | ---: |
| sort by a plain provider column (`shipped_on`) | 127 ms | 129 ms |
| sort by a lookup provider column (`customer_tier`) | 200 ms | 210 ms |
| sort by an aggregate (`total_cents`) | 500 ms | 657 ms |
| sort by a lookup column then an aggregate | 770 ms | 747 ms |
| kitchen sink (all attributes, six filters, sort on a grain column) | 1147 ms | 1193 ms |

Sorting by an attribute that lives in a provider means computing it for every grain row and sorting the lot; an index on the child table makes the reads cheaper (the aggregate sort more than halves, 1261 ms to 500 ms) but does not remove them. This is a property of joining provider subqueries whole, not of the indexes.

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

`LATERAL` makes filtered, grain-sorted paging up to forty times faster, because Postgres can stop after the first matching rows, and makes whole-set work (counts, facets, sorting by an aggregate) about two to three times slower. A library that picked the shape per request (probe when the order is a grain column and the page is bounded, join whole otherwise) would get both. That is a change to the generated SQL, not a tuning step, and it is not part of this change; the figures above are from hand-written SQL, run once with warm caches, in an earlier benchmark run than the tables above, so compare the two columns with each other, not with the rest of this page.

## Multigrains

A Multigrain (`Loaf.Multigrain`) runs one query per Member and unions them, so its cost is each Member's cost, added up ([ADR 0006](adr/0006-multigrain-is-a-union-of-independent-branches.md)). The benchmark's Multigrain unites 1M orders and 500k refunds (a UUID key), each with an index on `(placed_on DESC NULLS LAST, id)` and `placed_on` declared `nullable: false`:

| Request | first page | tenth page | rows read (first) |
| --- | ---: | ---: | ---: |
| default sort (`placed_on` desc) | 0.53 ms | 0.78 ms | 104 |
| filtered (`status` and a date range) | 0.95 ms | 1.1 ms | 481 |
| only the refunds Member (type filter) | 0.31 ms | 0.55 ms | 52 |
| sort by `status` (5 values, indexed) | 0.42 ms | 0.46 ms | 104 |

- **Give every Member an index on the first sort attribute and the key.** Without it each branch scans its whole table for every page, for every Member (primary keys only: 89 ms for the default page, 91 ms for the `status` sort). With it a page reads a few hundred rows however deep.
- **The type filter prunes.** A Member the type filter leaves out is not queried, so asking for one Member costs about what that Member's Table costs.
- **Ties follow each Member's own key order**, so an index on `(sort attribute, key)` serves any sort, including one by a column with few distinct values: the `status` sort above reads about 100 rows. An earlier version broke ties on the key's text form, which no index can serve, and the same sort read 312k rows and took 58 ms ([ADR 0006](adr/0006-multigrain-is-a-union-of-independent-branches.md)).
- Counts and the type facet are one `count(*)` per Member in a single `UNION ALL`: 50 to 56 ms at 1.5M rows, the Members' counts added up. `count: :none` skips them.

## Counts and facets

- A **count** is its own query and has no select or sort joins, only the joins its filters need. An unfiltered count scans the grain: 15 ms per million rows here. A count filtered through a provider joins that provider whole (100 to 150 ms per million rows for a lookup or plain provider, 450 ms and up for an aggregate). If a page does not need an exact total, request `count: :none`, which skips the query entirely.
- A **facet** runs a grouped count that excludes its own filter, so a request with four facets runs four grouped queries on top of the page and count. They scan every grain row that survives the *other* filters: 37 ms for `status`, 140 to 220 ms for provider-backed facets over a million orders, 1.5 to 2.1 s for four facets under the full kitchen-sink filter set. Ask for the facets a screen shows and no more, and fetch them separately from the page (they already are a separate call) so the page does not wait for them.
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

Saved reports from the runs quoted here are in [`bench/results/`](https://github.com/schicks/loaf/tree/main/bench/results): `1m-baseline-pk-only.md` and `1m-indexed.md`.
