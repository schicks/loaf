{:ok, _} = QueryTables.Test.Repo.start_link()
Ecto.Adapters.SQL.Sandbox.mode(QueryTables.Test.Repo, :manual)

ExUnit.start()
