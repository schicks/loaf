defmodule Loaf.Bench.Runner do
  @moduledoc false

  alias Loaf.Bench.{Data, Plan, Repo, Scenarios}

  # Interactive budgets in milliseconds, at the default 1M orders. A page is what a
  # table UI waits on; the count and facets load beside it.
  @budgets %{p1: 100, p10: 100, count: 500, facets: 500}
  @measures [:p1, :p10, :count, :facets]

  def main do
    Logger.configure(level: :warning)
    cfg = config()
    ensure_database!(cfg)
    {:ok, _} = Repo.start_link(repo_opts(cfg))

    Data.ensure!(cfg.rows, regenerate: cfg.regenerate, statement_timeout_ms: cfg.timeout_ms)
    Data.apply_indexes!(cfg.index_groups)

    header = header(cfg)
    IO.puts(header)

    scenarios =
      Enum.filter(Scenarios.all(), &(cfg.only == nil or String.contains?(&1.name, cfg.only)))

    results =
      for scenario <- scenarios, measure <- @measures, applicable?(scenario, measure) do
        IO.write(String.pad_trailing("  #{scenario.name} #{measure} ", 52, "."))
        result = run(measure, scenario, cfg)
        IO.puts(" #{summary(result)}")
        result
      end

    report = header <> "\n" <> render(results)
    File.mkdir_p!(Path.dirname(cfg.out))
    File.write!(cfg.out, report)
    IO.puts("\n" <> render(results))
    IO.puts("Report written to #{cfg.out}")

    if cfg.strict and Enum.any?(results, &(&1.verdict != :ok)), do: System.halt(1)
  end

  # -- config and setup -------------------------------------------------------------

  defp config do
    env = &System.get_env/2

    %{
      rows: String.to_integer(env.("BENCH_ROWS", "1000000")),
      iterations: String.to_integer(env.("BENCH_ITERATIONS", "7")),
      timeout_ms: String.to_integer(env.("BENCH_TIMEOUT_MS", "30000")),
      regenerate: env.("BENCH_REGENERATE", "") == "1",
      strict: env.("BENCH_STRICT", "") == "1",
      only: env.("BENCH_ONLY", nil),
      out: env.("BENCH_OUT", "bench/results/latest.md"),
      db: env.("BENCH_DB", "loaf_bench"),
      index_groups: index_groups(env.("BENCH_INDEXES", "fk,filter,sort")),
      host: env.("PGHOST", "localhost"),
      port: String.to_integer(env.("PGPORT", "5432")),
      user: env.("PGUSER", "postgres"),
      password: env.("PGPASSWORD", "postgres")
    }
  end

  defp index_groups("none"), do: []

  defp index_groups(list) do
    groups = list |> String.split(",", trim: true) |> Enum.map(&String.to_atom/1)
    unknown = groups -- Data.index_groups()

    if unknown != [],
      do:
        raise(
          "unknown BENCH_INDEXES groups #{inspect(unknown)}; known: #{inspect(Data.index_groups())}, or none"
        )

    groups
  end

  defp base_opts(cfg),
    do: [hostname: cfg.host, port: cfg.port, username: cfg.user, password: cfg.password]

  defp repo_opts(cfg) do
    base_opts(cfg) ++
      [
        database: cfg.db,
        pool_size: 4,
        timeout: :infinity,
        log: false,
        after_connect: {Postgrex, :query!, ["SET statement_timeout = #{cfg.timeout_ms}", []]}
      ]
  end

  defp ensure_database!(cfg) do
    {:ok, conn} = Postgrex.start_link(base_opts(cfg) ++ [database: "postgres"])

    if Postgrex.query!(conn, "SELECT 1 FROM pg_database WHERE datname = $1", [cfg.db]).rows == [],
      do: Postgrex.query!(conn, ~s(CREATE DATABASE "#{cfg.db}"), [])

    GenServer.stop(conn)
  end

  defp header(cfg) do
    [[version]] = Repo.query!("SHOW server_version").rows

    settings =
      for s <- ~w(shared_buffers work_mem effective_cache_size),
          do: "#{s}=#{Repo.query!("SHOW #{s}").rows |> hd() |> hd()}"

    sizes =
      for {table, count, size} <- Data.sizes(), do: "#{table} #{Plan.compact(count)} (#{size})"

    """
    # loaf benchmark

    - orders: #{cfg.rows}, Postgres #{version}, #{Enum.join(settings, ", ")}
    - indexes: pk#{Enum.map_join(cfg.index_groups, "", &",#{&1}")}
    - tables: #{Enum.join(sizes, ", ")}
    - #{cfg.iterations} timed runs after one warmup per measure; budgets (ms): #{inspect(@budgets)}
    """
  end

  # -- running ----------------------------------------------------------------------

  defp applicable?(%{facets: facets}, :facets), do: facets != []
  defp applicable?(_scenario, _measure), do: true

  defp run(measure, scenario, cfg) do
    Process.put(:bench_label, "#{String.replace(scenario.name, "/", "_")}.#{measure}")

    outcome =
      try do
        measure(measure, scenario, cfg)
      rescue
        e in Postgrex.Error ->
          if match?(%{postgres: %{code: :query_canceled}}, e),
            do: {:timeout, nil},
            else: reraise(e, __STACKTRACE__)
      end

    build(scenario, measure, outcome)
  end

  # p1 and p10 time the library call for the page alone, so its own overhead counts.
  defp measure(:p1, scenario, cfg) do
    page_request = %{scenario.request | count: :none, cursor: nil}
    page(scenario.module, page_request, cfg)
  end

  defp measure(:p10, scenario, cfg) do
    case walk(scenario.module, scenario.request, 9) do
      {:ok, token} ->
        page(scenario.module, %{scenario.request | count: :none, cursor: {:after, token}}, cfg)

      other -> other
    end
  end

  # The count query is timed on its own, captured from a real run and replayed.
  defp measure(:count, scenario, cfg) do
    request = %{scenario.request | count: :exact, page_size: 1, select: [], cursor: nil}
    {{:ok, _}, queries} = capture(fn -> scenario.module.run(request) end)

    {sql, params} =
      Enum.find(queries, fn {sql, _} -> sql =~ "count(" and not (sql =~ "LIMIT") end)

    samples = timed(fn -> Repo.query!(sql, params) end, cfg)
    {samples, [plan(sql, params)]}
  end

  defp measure(:facets, scenario, cfg) do
    run = fn -> {:ok, _} = scenario.module.facets(scenario.request, %{}, scenario.facets) end
    {_, queries} = capture(run)
    samples = timed(run, cfg)
    {samples, Enum.map(queries, fn {sql, params} -> plan(sql, params) end)}
  end

  defp page(module, request, cfg) do
    run = fn -> {:ok, _} = module.run(request) end
    {_, queries} = capture(run)
    {sql, params} = Enum.find(queries, fn {sql, _} -> sql =~ "LIMIT" end)
    samples = timed(run, cfg)
    {samples, [plan(sql, params)]}
  end

  # Follows `n` real cursors to reach the nth page's boundary (untimed).
  defp walk(module, request, n) do
    walk_request = %{request | select: [], count: :none, cursor: nil}

    Enum.reduce_while(1..n, {:ok, nil}, fn _, {:ok, token} ->
      cursor = token && {:after, token}
      {:ok, page} = module.run(%{walk_request | cursor: cursor})

      if page.next_cursor,
        do: {:cont, {:ok, page.next_cursor}},
        else: {:halt, {:skipped, :too_few_rows}}
    end)
  rescue
    e in Postgrex.Error ->
      if match?(%{postgres: %{code: :query_canceled}}, e),
        do: {:timeout, nil},
        else: reraise(e, __STACKTRACE__)
  end

  # One warmup run, then the timed runs (just one if the warmup was already slow).
  defp timed(fun, cfg) do
    warmup = once(fun)

    samples =
      if warmup > 2_000,
        do: [warmup],
        else: for(_ <- 1..cfg.iterations, do: once(fun))

    Enum.sort(samples)
  end

  defp once(fun) do
    {micros, _} = :timer.tc(fun)
    micros / 1000
  end

  defp plan(sql, params) do
    dump(sql, params)
    Plan.analyze(sql, params, Repo)
  rescue
    e in Postgrex.Error ->
      if match?(%{postgres: %{code: :query_canceled}}, e),
        do: nil,
        else: reraise(e, __STACKTRACE__)
  end

  # BENCH_DUMP=dir writes every explained query to dir/<scenario>.<measure>.<n>.sql,
  # with its parameters, so a slow case can be reproduced by hand in psql.
  defp dump(sql, params) do
    with dir when is_binary(dir) <- System.get_env("BENCH_DUMP") do
      File.mkdir_p!(dir)
      n = System.unique_integer([:positive])
      label = Process.get(:bench_label)
      File.write!(Path.join(dir, "#{label}.#{n}.sql"), "-- params: #{inspect(params)}\n#{sql}\n")
    end
  end

  defp capture(fun) do
    me = self()
    id = {__MODULE__, make_ref()}

    :telemetry.attach(
      id,
      [:loaf, :bench, :repo, :query],
      &__MODULE__.handle_event/4,
      {me, id}
    )

    try do
      result = fun.()
      {result, drain(id, [])}
    after
      :telemetry.detach(id)
    end
  end

  @doc false
  def handle_event(_event, _measurements, meta, {pid, id}) do
    if self() == pid, do: send(pid, {id, meta.query, meta.params})
  end

  defp drain(id, acc) do
    receive do
      {^id, sql, params} -> drain(id, [{sql, params} | acc])
    after
      0 -> Enum.reverse(acc)
    end
  end

  # -- results ----------------------------------------------------------------------

  defp build(scenario, measure, {:timeout, _}),
    do: %{
      scenario: scenario.name,
      measure: measure,
      verdict: :timeout,
      median: nil,
      range: nil,
      plans: []
    }

  defp build(scenario, measure, {:skipped, reason}),
    do: %{
      scenario: scenario.name,
      measure: measure,
      verdict: {:skipped, reason},
      median: nil,
      range: nil,
      plans: []
    }

  defp build(scenario, measure, {samples, plans}) do
    median = Enum.at(samples, div(length(samples), 2))
    verdict = if median <= Map.fetch!(@budgets, measure), do: :ok, else: :over

    %{
      scenario: scenario.name,
      measure: measure,
      verdict: verdict,
      median: median,
      range: {List.first(samples), List.last(samples)},
      plans: Enum.reject(plans, &is_nil/1)
    }
  end

  defp summary(%{verdict: :timeout}), do: "TIMEOUT"
  defp summary(%{verdict: {:skipped, reason}}), do: "skipped (#{reason})"
  defp summary(r), do: "#{fmt(r.median)} ms#{if r.verdict == :over, do: " OVER", else: ""}"

  defp render(results) do
    rows =
      for r <- results do
        plans = r.plans
        rows_read = plans |> Enum.map(& &1.rows_read) |> Enum.sum()
        sorts = plans |> Enum.map(& &1.sorts) |> Enum.sum()
        worst = Enum.max_by(plans, & &1.execution_ms, fn -> nil end)

        "| #{r.scenario} | #{r.measure} | #{verdict(r)} | #{if r.median, do: fmt(r.median), else: "-"} | " <>
          "#{if r.range, do: "#{fmt(elem(r.range, 0))} to #{fmt(elem(r.range, 1))}", else: "-"} | " <>
          "#{if plans == [], do: "-", else: Plan.compact(rows_read)} | #{if plans == [], do: "-", else: sorts} | " <>
          "#{if worst, do: Plan.describe(worst), else: "-"} |"
      end

    over = Enum.count(results, &(&1.verdict in [:over, :timeout]))

    """
    | scenario | measure | verdict | median ms | min to max | rows read | sorts | scans (worst query) |
    |---|---|---|---:|---|---:|---:|---|
    #{Enum.join(rows, "\n")}

    #{length(results)} measures, #{over} over budget or timed out.
    """
  end

  defp verdict(%{verdict: :ok}), do: "ok"
  defp verdict(%{verdict: :over}), do: "OVER"
  defp verdict(%{verdict: :timeout}), do: "TIMEOUT"
  defp verdict(%{verdict: {:skipped, _}}), do: "skipped"

  defp fmt(ms) when ms >= 100, do: Integer.to_string(round(ms))
  defp fmt(ms) when ms >= 10, do: Float.to_string(Float.round(ms, 1))
  defp fmt(ms), do: Float.to_string(Float.round(ms, 2))
end
