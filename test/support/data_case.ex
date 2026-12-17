defmodule Mesa.DataCase do
  @moduledoc "Runs each test in an Ecto sandbox transaction against the test Repo."
  use ExUnit.CaseTemplate

  using do
    quote do
      alias Mesa.Test.Repo
      import Mesa.Test.Fixtures
    end
  end

  setup tags do
    pid = Ecto.Adapters.SQL.Sandbox.start_owner!(Mesa.Test.Repo, shared: not tags[:async])
    on_exit(fn -> Ecto.Adapters.SQL.Sandbox.stop_owner(pid) end)
    :ok
  end
end
