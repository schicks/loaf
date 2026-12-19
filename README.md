# loaf

**The best thing since sliced bread, for CRUD apps.** Pre-baked queries for your tables: filters, facets, keyset pagination and a total count, already sliced and ready to serve.

Every CRUD app ends up kneading the same dough: filter this, sort that, page through the rest. Loaf bakes it once. A **Table** mixes a universe of rows (the **Grain**), optional extra columns (**Attribute Providers**) and stackable **Filters**, and hands back a **Page** with a cursor to the next slice, a total count and **Facets** for your filter UI. No offset paging that gets stale halfway through the loaf, and nothing half-baked: it composes plain `Ecto.Query`s on Postgres.

```elixir
{:ok, page} = MyApp.OrderTable.run(%Loaf.Request{select: [:status], page_size: 25}, %{tenant_id: 42})

page.rows         #=> [%{id: 7, status: "open"}, ...]
page.total        #=> 130
page.next_cursor  #=> the next slice, when you want it
```

## Installation

Add it to your `mix.exs` dependencies:

```elixir
{:loaf, "~> 0.1.0"}
```

To track unreleased changes instead, depend on the repository: `{:loaf, github: "schicks/loaf"}`.

Requires Elixir 1.15+, `ecto` / `ecto_sql` 3.12+ and a Postgres repo.

## The recipe

1. [Defining a table](docs/guides/defining-a-table.md): the dough. A Grain, its Attribute Providers and Filters.
2. [Running requests](docs/guides/running-requests.md): slice and serve. Pages, cursors, facets and building a request from params.
3. [Custom filters](docs/guides/custom-filters.md): your own secret ingredient.
4. [Multigrain](docs/guides/multigrain.md): one list from several grains, like a timeline of orders and refunds.
5. [Database best practices](docs/db-best-practices.md): keep it from going stale on large tables, with the benchmark behind the advice (`mise run bench`, see [`bench/`](https://github.com/schicks/loaf/blob/main/bench/README.md)).

For the kitchen's inner workings: the vocabulary is in the [glossary](GLOSSARY.md), the design in the [spec](docs/spec.md) and the reasoning behind the hard-to-reverse choices in the [decision records](https://github.com/schicks/loaf/tree/main/docs/adr).

## Development setup

```sh
curl https://mise.run | sh   # once
scripts/bootstrap.sh         # or: mise run setup
mise run test                # starts local Postgres, runs mix test
mix docs                     # builds the docs into doc/
```

`mise.toml` pins Erlang/Elixir; `scripts/postgres.sh` installs and runs a throwaway Postgres 16 (user/password `postgres`). CI runs format check, compile with warnings as errors and the tests against a Postgres 16 service. Maintainers: releases are cut from a GitHub release, see [`docs/releasing.md`](https://github.com/schicks/loaf/blob/main/docs/releasing.md).
