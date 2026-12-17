# Target Postgres only

The library emits `Ecto.Query` structs but assumes Postgres semantics (`ILIKE`, `EXISTS`, `NULLS LAST`, planner behaviour) and tests run against real Postgres via the Ecto sandbox. We considered running tests on DuckDB for CI speed, but the Elixir DuckDB Ecto adapters are immature (`ecto_duckdb` calls itself "quick-n-dirty", `quackdb` is experimental), so the speed gain is not worth an unreliable test oracle. Other adapters are not a goal.
