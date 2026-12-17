import Config

# Connection details come from the PG* env vars set in mise.toml (and in CI).
config :mesa, ecto_repos: [Mesa.Test.Repo]

config :mesa, Mesa.Test.Repo,
  hostname: System.get_env("PGHOST", "localhost"),
  port: String.to_integer(System.get_env("PGPORT", "5432")),
  username: System.get_env("PGUSER", "postgres"),
  password: System.get_env("PGPASSWORD", "postgres"),
  database: "mesa_test#{System.get_env("MIX_TEST_PARTITION")}",
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: System.schedulers_online() * 2,
  priv: "priv/test_repo"

config :logger, level: :warning
