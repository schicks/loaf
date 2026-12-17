{:ok, _} = Loaf.Test.Repo.start_link()
Ecto.Adapters.SQL.Sandbox.mode(Loaf.Test.Repo, :manual)

ExUnit.start()
