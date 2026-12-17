defmodule QueryTables.Test.Repo do
  @moduledoc false
  use Ecto.Repo, otp_app: :query_tables, adapter: Ecto.Adapters.Postgres
end
