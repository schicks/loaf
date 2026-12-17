# Benchmark: page, count, filter and facet queries on a large generated dataset
# joined across eight Attribute Providers. Run with `mise run bench` (or
# `mix run bench/benchmark.exs`); see bench/README.md.
#
# Environment:
#   BENCH_ROWS           orders to generate (default 1_000_000)
#   BENCH_ITERATIONS     timed runs per scenario (default 7)
#   BENCH_TIMEOUT_MS     per-query statement timeout (default 30_000)
#   BENCH_REGENERATE=1   rebuild the dataset even if it exists
#   BENCH_ONLY=pattern   run only scenarios whose name contains the pattern
#   BENCH_STRICT=1       exit non-zero if any budget or plan check fails
#   PGHOST/PGPORT/PGUSER/PGPASSWORD, BENCH_DB (default query_tables_bench)

Code.require_file("support.ex", __DIR__)
Code.require_file("data.ex", __DIR__)
Code.require_file("plan.ex", __DIR__)
Code.require_file("scenarios.ex", __DIR__)
Code.require_file("runner.ex", __DIR__)

QueryTables.Bench.Runner.main()
