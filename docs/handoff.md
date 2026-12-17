# Handoff: start building the library

For the agent picking this up after the design and environment branch is merged. Delete this file once step 1 below is done.

## Where things stand

- Design is settled and written down. Read in this order: `GLOSSARY.md`, `docs/spec.md`, `docs/adr/`. Use the glossary's terms; don't drift to the words it lists under _Avoid_. If you want to contradict an ADR, say so explicitly.
- No library code exists yet: no `mix.exs`, no `lib/`, no tests.
- Dev environment is automated: `mise.toml` (Erlang 27, Elixir 1.18), `scripts/bootstrap.sh` (idempotent: mise, Hex/Rebar, Postgres 16, `mix deps.get`), `scripts/postgres.sh start|stop|status`. Tasks: `mise run setup | db:start | db:stop | test`.
- You should be running in the Claude Code environment named `query-tables`, whose setup script runs `scripts/bootstrap.sh`. If `elixir` or Postgres is missing, run `scripts/bootstrap.sh` yourself. The network allows `repo.hex.pm`, `builds.hex.pm`, `mise.run` and `mise.jdx.dev`; `mise-versions.jdx.dev` is blocked and harmless.
- Postgres connection for tests comes from env vars in `mise.toml`: host `localhost`, port `5432`, user and password `postgres`. As root, `postgres.sh` keeps its data in `/var/lib/query-tables-pg`.
- Environment was verified by running `scripts/bootstrap.sh` and fetching/compiling `ecto_sql` and `postgrex` in a scratch project. It has not been verified from a fresh container build of the `query-tables` environment, so check that first.

## Your task: build step 1 of `docs/spec.md` §10

1. Check the environment works from a cold start (`elixir --version`, `scripts/postgres.sh status`).
2. Create the Mix project `:query_tables` (Elixir `~> 1.15`, `ecto` and `ecto_sql` `~> 3.12`, `postgrex` for `:dev`/`:test` only).
3. Add `config/test.exs` reading the `PG*` env vars, a test `Repo`, sandbox setup in `test_helper.exs`, and a migration and fixtures for a small realistic schema (for example orders, customers, order totals) that later steps will use.
4. Add a smoke test that round-trips a row through the test Repo.
5. Add a GitHub Actions workflow with a Postgres 16 service container that runs `mix test` (plus `mix format --check-formatted` and `mix compile --warnings-as-errors`).
6. Make `mise run test` pass locally.

Stop after step 1. Do not start on Grain/Table code without checking with the user. Open issues in GitHub Issues (`schicks/query-tables`) rather than expanding scope; see `docs/agents/issue-tracker.md`.

## Don't

- Don't add non-Postgres adapters or a DuckDB test path (ADR 0001).
- Don't open a pull request unless the user asks.
