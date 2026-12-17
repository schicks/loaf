defmodule QueryTables.Bench.Plan do
  @moduledoc false
  # Reads `EXPLAIN (ANALYZE, FORMAT JSON)` output into the few facts the checks need.

  @type t :: %{
          execution_ms: float,
          nodes: [String.t()],
          scans: [%{relation: String.t() | nil, type: String.t(), rows: non_neg_integer}],
          rows_read: non_neg_integer,
          sorts: non_neg_integer
        }

  def analyze(sql, params, repo) do
    %{rows: [[json]]} = repo.query!("EXPLAIN (ANALYZE, FORMAT JSON) " <> sql, params)
    [%{"Plan" => plan, "Execution Time" => ms}] = json

    nodes = walk(plan)
    scans = for n <- nodes, scan?(n), do: scan(n)

    %{
      execution_ms: ms,
      nodes: Enum.map(nodes, & &1["Node Type"]),
      scans: scans,
      rows_read: scans |> Enum.map(& &1.rows) |> Enum.sum(),
      sorts: Enum.count(nodes, &(&1["Node Type"] in ["Sort", "Incremental Sort"]))
    }
  end

  defp walk(node), do: [node | Enum.flat_map(node["Plans"] || [], &walk/1)]

  defp scan?(node), do: String.contains?(node["Node Type"], "Scan")

  # Rows a scan node produced across all its loops. For an Index Scan this is rows
  # fetched; a Seq Scan's is rows that passed its filter, so add what it removed.
  defp scan(node) do
    loops = node["Actual Loops"] || 1
    produced = (node["Actual Rows"] || 0) * loops

    removed =
      ((node["Rows Removed by Filter"] || 0) + (node["Rows Removed by Index Recheck"] || 0)) *
        loops

    %{relation: node["Relation Name"], type: node["Node Type"], rows: produced + removed}
  end

  def seq_scanned?(plan, relation),
    do: Enum.any?(plan.scans, &(&1.type == "Seq Scan" and &1.relation == relation))

  def joins(plan),
    do: Enum.count(plan.nodes, &(String.contains?(&1, "Join") or &1 == "Nested Loop"))

  def describe(plan) do
    plan.scans
    |> Enum.group_by(&{&1.type, &1.relation})
    |> Enum.map(fn {{type, relation}, scans} ->
      "#{type |> String.replace(" Scan", "") |> String.replace("Index Only", "IdxOnly") |> String.replace("Bitmap Heap", "Bitmap")}:#{relation}(#{compact(scans |> Enum.map(& &1.rows) |> Enum.sum())})"
    end)
    |> Enum.sort()
    |> Enum.join(" ")
  end

  def compact(n) when n >= 1_000_000, do: "#{Float.round(n / 1_000_000, 1)}M"
  def compact(n) when n >= 10_000, do: "#{round(n / 1000)}k"
  def compact(n) when n >= 1_000, do: "#{Float.round(n / 1000, 1)}k"
  def compact(n), do: "#{n}"
end
