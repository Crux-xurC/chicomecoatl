defmodule Chicomecoatl.Seeding do
  @moduledoc """
  `come seeding`: which regions of each function the calc rows cover.

  Reads the table `come leveling` wrote and manuscript's output, and writes
  the table again with:

  - one row per region, `type` `"region"`: a coverage point of the
    instrumented build (manuscript's), id `<source>#<offset>`, assigned to
    the function whose `extent` (crevice's) holds its offset, with
    `covered_by`: the calc rows that passed it;
  - each function's `harvest_status`: `"sown"` when every region of it is
    covered, `"sown-partial"` when some is not. A function without an
    extent, or without any region, keeps `"leveled"` (reported).

  Only a row manuscript ran with outcome `same` counts: it gave the row's
  value again, so the path it took is the path of the row. A row that gave
  another value, raised or crashed is reported and covers nothing.

  The regions and statuses of an earlier seeding are dropped and computed
  again, so seeding twice gives the same table.
  """

  alias Chicomecoatl.JSONL

  @table "table.jsonl"

  @spec run(Path.t(), Path.t()) :: {:ok, map()} | {:error, term()}
  def run(manuscript_path, field_dir) do
    table_path = Path.join(field_dir, @table)

    with {:ok, table, []} <- read(table_path, :table),
         {:ok, runs, []} <- read(manuscript_path, :manuscript) do
      table = Enum.reject(table, &(&1["type"] == "region"))
      {table, summary} = seed(table, runs)
      :ok = JSONL.write(table_path, table)
      {:ok, Map.put(summary, "table", table_path)}
    end
  end

  defp read(path, what) do
    case JSONL.read(path) do
      {:ok, _, []} = ok -> ok
      {:ok, _, bad} -> {:error, {what, :broken_lines, path, bad}}
      {:error, reason} -> {:error, {what, reason}}
    end
  end

  @doc false
  def seed(table, runs) do
    paths = for %{"type" => "sheet", "id" => id, "path" => p} <- table, into: %{}, do: {id, p}
    nodes = for %{"type" => "node"} = n <- table, do: n

    # function spans by source file: {start, end, node id}
    spans =
      for %{"extent" => %{"start" => %{"offset" => s}, "end" => %{"offset" => e}}} = n <- nodes,
          reduce: %{} do
        acc -> Map.update(acc, paths[n["sheet"]], [{s, e, n["id"]}], &[{s, e, n["id"]} | &1])
      end

    # every point any run reports, and who passed it (same rows only)
    {points, outcomes} =
      Enum.reduce(runs, {%{}, %{}}, fn run, {points, outcomes} ->
        outcome = run["outcome"]
        outcomes = Map.update(outcomes, outcome, [run["call"]], &[run["call"] | &1])

        points =
          for %{"source" => src, "points" => pts} <- run["coverage"] || [],
              %{"offset" => off, "count" => count} <- pts,
              reduce: points do
            acc ->
              passed = if outcome == "same" and count > 0, do: [run["call"]], else: []
              Map.update(acc, {src, off}, passed, &(passed ++ &1))
          end

        {points, outcomes}
      end)

    {regions, outside} =
      points
      |> Enum.sort()
      |> Enum.reduce({[], 0}, fn {{src, off}, callers}, {regions, outside} ->
        case Enum.find(Map.get(spans, src, []), fn {s, e, _} -> off >= s and off < e end) do
          nil ->
            {regions, outside + 1}

          {_, _, node_id} ->
            region = %{
              "type" => "region",
              "id" => "#{src}##{off}",
              "node" => node_id,
              "source" => src,
              "offset" => off,
              "covered_by" => callers |> Enum.uniq() |> Enum.sort()
            }

            {[region | regions], outside}
        end
      end)

    regions = Enum.reverse(regions)
    by_node = Enum.group_by(regions, & &1["node"])

    {nodes_out, per_function} =
      Enum.map_reduce(nodes, %{}, fn n, acc ->
        rs = Map.get(by_node, n["id"], [])
        uncovered = for r <- rs, r["covered_by"] == [], do: r["offset"]

        status =
          cond do
            not Map.has_key?(n, "extent") -> {"leveled", "no extent (crevice)"}
            rs == [] -> {"leveled", "no region (not instrumented, or no run of its file)"}
            uncovered == [] -> {"sown", nil}
            true -> {"sown-partial", nil}
          end

        {name, why} = status

        info =
          %{"harvest_status" => name, "regions" => length(rs), "uncovered" => uncovered}
          |> then(&if why, do: Map.put(&1, "why", why), else: &1)

        {Map.put(n, "harvest_status", name), Map.put(acc, "#{n["module"]}.#{n["name"]}", info)}
      end)

    nodes_by_id = Map.new(nodes_out, &{&1["id"], &1})
    table = Enum.map(table, &Map.get(nodes_by_id, &1["id"], &1)) ++ regions

    summary = %{
      "functions" => per_function,
      "regions" => length(regions),
      "regions_covered" => Enum.count(regions, &(&1["covered_by"] != [])),
      "points_outside_functions" => outside,
      "calls" => Map.new(outcomes, fn {k, v} -> {k, Enum.sort(v)} end)
    }

    {table, summary}
  end
end
