defmodule QueryTables.Test.SQL do
  @moduledoc false

  @doc "Runs `fun`, returning its result and the SQL of every query the calling process ran."
  def capture(fun) do
    me = self()
    id = {__MODULE__, make_ref()}

    :telemetry.attach(
      id,
      [:query_tables, :test, :repo, :query],
      fn _event, _measurements, %{query: sql}, _config ->
        if self() == me, do: send(me, {id, sql})
      end,
      nil
    )

    try do
      result = fun.()
      {result, drain(id, [])}
    after
      :telemetry.detach(id)
    end
  end

  defp drain(id, acc) do
    receive do
      {^id, sql} -> drain(id, [sql | acc])
    after
      0 -> Enum.reverse(acc)
    end
  end
end
