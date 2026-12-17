{:ok, _} = Mesa.Test.Repo.start_link()
Ecto.Adapters.SQL.Sandbox.mode(Mesa.Test.Repo, :manual)

ExUnit.start()
