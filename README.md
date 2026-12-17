# query-tables

An Elixir library for a standard query pattern on CRUD applications. See `GLOSSARY.md`, `docs/spec.md` and `docs/adr/`.

## Development setup

```sh
curl https://mise.run | sh   # once
scripts/bootstrap.sh         # or: mise run setup
mise run test                # starts local Postgres, runs mix test
```

`mise.toml` pins Erlang/Elixir; `scripts/postgres.sh` installs and runs a throwaway Postgres 16 (user/password `postgres`).
