defmodule Chicomecoatl.Seeding do
  @moduledoc """
  `come seeding`: which regions of each function the calc rows cover, and
  what to do with the regions no row covers. The only stage that joins
  layers (record R39).

  Reads the table `come leveling` wrote (the source layer) and manuscript's
  output, and, when given, derivative's record (`lowered.jsonl`), the
  table of the lowered project (`come leveling` of its Book) and
  manuscript's output for it (`--llvm --source-root <the source project>`).
  Writes the table again, and `requests.jsonl`: the regions to lower next,
  in derivative's request shape.

  Region rows (`type` `"region"`), one per region manuscript reports:

  - OCaml (`points`): id `<source>#<offset>`, assigned to the function
    whose `extent` (crevice's) holds the offset. A row covers a point when
    manuscript ran it with outcome `same` (it gave the row's value again).
  - C (`regions`, manuscript `--llvm`): assigned by manuscript's `function`
    and the source's path (the node's module), not by position: a region in
    a macro lies outside its function (record R36). id `<source>#<offset>`
    (`@<function>` added when one point is a region of two functions). A
    row covers a region when manuscript recorded it and the row ended `ok`
    (ecdysis's `evaluated_as` when there, else the Book's `state`).

  A row that passed a region but did not end well (another value, an error)
  is listed in `passed_by_error` and covers nothing (record R16).

  Each region gets the `body_hash` of its function, its `layer` and its
  `region_state` (record R37):

  - `covered`: a row covers it (`covered_by`; `counted` says how: `row`,
    `lowered_row` -- a row of the function it was lowered as ended `ok`,
    `lowered_count` -- a row of the lowered project passed it by LLVM's
    count, record R42).
  - `stopped` with `stop_reason`: `opaque` / `decided` (a person's, from
    `<field>/stops.jsonl`, matched by region and `body_hash`),
    `unextractable` (derivative's), `bottom` (no lower layer: OCaml, C at
    `--max-layer source`, or a region inside a lowered function whose rows
    that ended ok did not pass it).
  - `lowered`: derivative lowered it (`lowered_as`, `within` for a region
    inside another's function); waiting for rows of that function.
  - `uncovered`: to be lowered: written to `requests.jsonl`. A region whose
    derivative record has another `body_hash` is uncovered again.

  Each function's `harvest_status`: `sown` (every region covered),
  `sown-bounded` (covered or stopped), `sown-partial` (some uncovered or
  lowered). A function without any region keeps `leveled` (reported).

  Earlier regions and statuses are dropped and computed again from the
  inputs, so seeding twice gives the same table.
  """

  alias Chicomecoatl.JSONL

  @table "table.jsonl"
  @requests "requests.jsonl"
  @stops "stops.jsonl"
  @layers ~w(source llvm_ir)
  @stop_reasons ~w(opaque decided)
  # llvm-cov's counts computed from other counters break on lowered code (record R38): INT64_MAX and the like
  # (manuscript writes a count past OCaml's int as max_int, 2^62 - 1)
  @broken_count 4_611_686_018_427_387_903

  @doc """
  Seed the field `field_dir`. `sources`: `:manuscript` (required),
  `:derivative` (a `lowered.jsonl`), `:lowered` (the lowered project's
  field dir), `:lowered_manuscript`, `:max_layer` (`"source"` or
  `"llvm_ir"`, the default).
  """
  @spec run(map() | keyword(), Path.t()) :: {:ok, map()} | {:error, term()}
  def run(sources, field_dir) do
    s = Map.new(sources)
    table_path = Path.join(field_dir, @table)
    max_layer = s[:max_layer] || List.last(@layers)

    with :ok <- check_layer(max_layer),
         {:ok, table} <- read(table_path, :table),
         {:ok, runs} <- read(Map.fetch!(s, :manuscript), :manuscript),
         {:ok, stops} <- read_stops(Path.join(field_dir, @stops)),
         {:ok, record} <- optional(s[:derivative], :derivative),
         {:ok, lowered} <- optional(s[:lowered] && Path.join(s[:lowered], @table), :lowered),
         {:ok, lowered_runs} <- optional(s[:lowered_manuscript], :lowered_manuscript) do
      table = Enum.reject(table, &(&1["type"] == "region"))

      ctx = %{stops: stops, record: record, lowered: lowered, lowered_runs: lowered_runs, max_layer: max_layer}
      {table, requests, summary} = seed(table, runs, ctx)

      requests_path = Path.join(field_dir, @requests)
      :ok = JSONL.write(table_path, table)
      :ok = JSONL.write(requests_path, requests)
      {:ok, Map.merge(summary, %{"table" => table_path, "requests" => requests_path})}
    end
  end

  defp check_layer(l) when l in @layers, do: :ok
  defp check_layer(l), do: {:error, {:max_layer, l, @layers}}

  defp read(path, what) do
    case JSONL.read(path) do
      {:ok, rows, []} -> {:ok, rows}
      {:ok, _, bad} -> {:error, {what, :broken_lines, path, bad}}
      {:error, reason} -> {:error, {what, reason}}
    end
  end

  defp optional(nil, _), do: {:ok, []}
  defp optional(path, what), do: read(path, what)

  defp read_stops(path) do
    if File.exists?(path) do
      with {:ok, stops} <- read(path, :stops) do
        case Enum.reject(stops, &(is_binary(&1["region"]) and &1["stop_reason"] in @stop_reasons)) do
          [] -> {:ok, stops}
          bad -> {:error, {:stops, :needs_region_and_stop_reason, @stop_reasons, bad}}
        end
      end
    else
      {:ok, []}
    end
  end

  @doc false
  def seed(table, runs, ctx \\ %{}) do
    ctx = Map.merge(%{stops: [], record: [], lowered: [], lowered_runs: [], max_layer: List.last(@layers)}, ctx)
    paths = for %{"type" => "sheet", "id" => id, "path" => p} <- table, into: %{}, do: {id, p}
    nodes = for %{"type" => "node"} = n <- table, do: n
    calls = for %{"type" => "call", "id" => id} = c <- table, into: %{}, do: {id, c}

    {regions, outside} = ocaml_regions(runs, nodes, paths)
    {c_regions, c_outside} = c_regions(runs, nodes, calls)
    hashes = Map.new(nodes, &{&1["id"], &1["body_hash"]})

    regions =
      (regions ++ c_regions)
      |> Enum.map(&Map.merge(&1, %{"layer" => "source", "body_hash" => hashes[&1["node"]]}))
      |> Enum.map(&state(&1, ctx))

    requests = for %{"region_state" => "uncovered"} = r <- regions, do: request(r)
    by_node = Enum.group_by(regions, & &1["node"])

    {nodes_out, per_function} =
      Enum.map_reduce(nodes, %{}, fn n, acc ->
        rs = Map.get(by_node, n["id"], [])
        at = fn state -> for r <- rs, r["region_state"] == state, do: r["offset"] end

        {name, why} =
          cond do
            rs == [] and not Map.has_key?(n, "extent") and not c_sheet?(paths[n["sheet"]]) ->
              {"leveled", "no extent (crevice)"}

            rs == [] ->
              {"leveled", "no region (not instrumented, or no run of its file)"}

            Enum.all?(rs, &(&1["region_state"] == "covered")) ->
              {"sown", nil}

            Enum.all?(rs, &(&1["region_state"] in ["covered", "stopped"])) ->
              {"sown-bounded", nil}

            true ->
              {"sown-partial", nil}
          end

        info =
          %{
            "harvest_status" => name,
            "regions" => length(rs),
            "uncovered" => at.("uncovered"),
            "lowered" => at.("lowered"),
            "stopped" => at.("stopped")
          }
          |> then(&if why, do: Map.put(&1, "why", why), else: &1)

        {Map.put(n, "harvest_status", name), Map.put(acc, "#{n["module"]}.#{n["name"]}", info)}
      end)

    nodes_by_id = Map.new(nodes_out, &{&1["id"], &1})
    table = Enum.map(table, &Map.get(nodes_by_id, &1["id"], &1)) ++ regions
    stops_used = MapSet.new(for %{"stop_reason" => r, "id" => id} <- regions, r in @stop_reasons, do: id)

    summary = %{
      "functions" => per_function,
      "regions" => length(regions),
      "regions_covered" => Enum.count(regions, &(&1["region_state"] == "covered")),
      "regions_by_state" => Enum.frequencies_by(regions, & &1["region_state"]),
      "requested" => length(requests),
      "points_outside_functions" => outside + c_outside,
      "stops_unused" => for(s <- ctx.stops, not MapSet.member?(stops_used, s["region"]), do: s["region"]),
      "calls" =>
        runs
        |> Enum.group_by(& &1["outcome"], & &1["call"])
        |> Map.new(fn {k, v} -> {k, Enum.sort(v)} end)
    }

    {table, requests, summary}
  end

  defp c_sheet?(path), do: is_binary(path) and Path.extname(path) == ".c"

  # OCaml: points of manuscript's own runs, assigned by crevice's extents
  defp ocaml_regions(runs, nodes, paths) do
    spans =
      for %{"extent" => %{"start" => %{"offset" => s}, "end" => %{"offset" => e}}} = n <- nodes,
          reduce: %{} do
        acc -> Map.update(acc, paths[n["sheet"]], [{s, e, n["id"]}], &[{s, e, n["id"]} | &1])
      end

    points =
      for run <- runs,
          %{"source" => src, "points" => pts} <- run["coverage"] || [],
          %{"offset" => off, "count" => count} <- pts,
          reduce: %{} do
        acc ->
          passed = if count > 0, do: [{run["outcome"] == "same", run["call"]}], else: []
          Map.update(acc, {src, off}, passed, &(passed ++ &1))
      end

    points
    |> Enum.sort()
    |> Enum.reduce({[], 0}, fn {{src, off}, passed}, {regions, outside} ->
      case Enum.find(Map.get(spans, src, []), fn {s, e, _} -> off >= s and off < e end) do
        nil ->
          {regions, outside + 1}

        {_, _, node_id} ->
          region =
            %{"type" => "region", "id" => "#{src}##{off}", "node" => node_id, "source" => src, "offset" => off}
            |> Map.merge(passed(passed))

          {[region | regions], outside}
      end
    end)
    |> then(fn {rs, outside} -> {Enum.reverse(rs), outside} end)
  end

  # C: regions of manuscript --llvm, assigned by function name and module
  defp c_regions(runs, nodes, calls) do
    by_name = Map.new(nodes, &{{&1["module"], &1["name"]}, &1["id"]})

    seen =
      for run <- runs,
          %{"source" => src, "regions" => rs} <- run["coverage"] || [],
          r <- rs,
          reduce: %{} do
        acc ->
          ok = run["outcome"] == "recorded" and ended_ok?(calls[run["call"]])
          passed = if r["count"] > 0, do: [{ok, run["call"]}], else: []
          key = {src, r["offset"], r["function"]}
          Map.update(acc, key, {r, passed}, fn {r0, p} -> {r0, passed ++ p} end)
      end

    shared = seen |> Map.keys() |> Enum.frequencies_by(fn {s, o, _} -> {s, o} end)

    seen
    |> Enum.sort()
    |> Enum.reduce({[], 0}, fn {{src, off, fun}, {r, passed}}, {regions, outside} ->
      case by_name[{Path.rootname(src), fun}] do
        nil ->
          {regions, outside + 1}

        node_id ->
          id = if shared[{src, off}] > 1, do: "#{src}##{off}@#{fun}", else: "#{src}##{off}"

          region =
            %{
              "type" => "region",
              "id" => id,
              "node" => node_id,
              "source" => src,
              "offset" => off,
              "function" => fun,
              "start" => r["start"],
              "end" => r["end"]
            }
            |> Map.merge(passed(passed))

          {[region | regions], outside}
      end
    end)
    |> then(fn {rs, outside} -> {Enum.reverse(rs), outside} end)
  end

  defp passed(passed) do
    %{
      "covered_by" => for({true, c} <- passed, uniq: true, do: c) |> Enum.sort(),
      "passed_by_error" => for({false, c} <- passed, uniq: true, do: c) |> Enum.sort()
    }
  end

  # a calc row that ended ok: ecdysis's judgement when there, else the Book's (state "ok" once evaluated)
  @doc false
  def ended_ok?(nil), do: false
  def ended_ok?(%{"evaluated_as" => as}) when is_binary(as), do: as == "ok"
  def ended_ok?(c), do: c["state"] == "ok" and (c["eval_count"] || 0) > 0

  # ------------------------------------------------------------ a region's state (record R37)

  defp state(%{"covered_by" => [_ | _]} = r, _ctx), do: Map.merge(r, %{"region_state" => "covered", "counted" => "row"})

  defp state(r, ctx) do
    stop = Enum.find(ctx.stops, &(&1["region"] == r["id"] and &1["body_hash"] == r["body_hash"]))
    line = Enum.find(ctx.record, &(&1["region"] == r["id"]))

    cond do
      stop ->
        stopped(r, stop["stop_reason"], stop["note"])

      not Map.has_key?(r, "function") ->
        stopped(r, "bottom", "no lower layer for OCaml")

      ctx.max_layer == "source" ->
        stopped(r, "bottom", "--max-layer source")

      line == nil or line["body_hash"] != r["body_hash"] ->
        Map.put(r, "region_state", "uncovered")

      line["state"] == "stopped" ->
        stopped(r, line["stop_reason"], line["detail"])

      Map.has_key?(line, "within") ->
        within(r, line, ctx)

      true ->
        lowered(r, line, ctx)
    end
  end

  defp stopped(r, reason, detail) do
    r
    |> Map.merge(%{"region_state" => "stopped", "stop_reason" => reason})
    |> then(&if detail, do: Map.put(&1, "stop_detail", detail), else: &1)
  end

  defp at_llvm_ir(r, lowered_as), do: Map.merge(r, %{"layer" => "llvm_ir", "lowered_as" => lowered_as})

  # the evaluated calc rows of the lowered function `name` (the lowered project's table): {ended ok, did not}
  defp lowered_rows(name, module, ctx) do
    ids = for %{"type" => "node", "name" => ^name, "module" => ^module, "id" => id} <- ctx.lowered, do: id

    rows =
      for %{"type" => "call", "node" => n} = c <- ctx.lowered,
          n in ids,
          (c["eval_count"] || 0) > 0 or is_binary(c["evaluated_as"]),
          do: c

    {ok, error} = Enum.split_with(rows, &ended_ok?/1)
    {ok |> Enum.map(& &1["id"]) |> Enum.sort(), error |> Enum.map(& &1["id"]) |> Enum.sort()}
  end

  # lowered as a function of its own: covered once a row of it ended ok (record R38)
  defp lowered(r, line, ctx) do
    {ok, error} = lowered_rows(line["lowered_as"], line["module"], ctx)
    r = r |> at_llvm_ir(line["lowered_as"]) |> Map.update!("passed_by_error", &Enum.sort(&1 ++ error))

    case ok do
      [] -> Map.put(r, "region_state", "lowered")
      _ -> Map.merge(r, %{"region_state" => "covered", "covered_by" => ok, "counted" => "lowered_row"})
    end
  end

  # inside the function of another region: covered when a row of the lowered project that ended ok passed it,
  # by LLVM's count, and the count is sound (record R42)
  defp within(r, line, ctx) do
    outer = Enum.find(ctx.record, &(&1["region"] == line["within"]))
    name = outer && outer["lowered_as"]
    r = r |> at_llvm_ir(name) |> Map.put("within", line["within"])
    {outer_ok, _} = if name, do: lowered_rows(name, outer["module"], ctx), else: {[], []}
    lowered_calls = for %{"type" => "call", "id" => id} = c <- ctx.lowered, into: %{}, do: {id, c}

    passed =
      for run <- ctx.lowered_runs,
          run["outcome"] == "recorded",
          %{"source" => src, "regions" => rs} <- run["coverage"] || [],
          src == r["source"],
          %{"offset" => off, "count" => n} = reg <- rs,
          off == r["offset"] and reg["function"] == r["function"] and n > 0 and n < @broken_count,
          uniq: true,
          do: {ended_ok?(lowered_calls[run["call"]]), run["call"]}

    %{"covered_by" => ok, "passed_by_error" => error} = passed(passed)
    r = Map.update!(r, "passed_by_error", &Enum.sort(&1 ++ error))

    cond do
      ok != [] -> Map.merge(r, %{"region_state" => "covered", "covered_by" => ok, "counted" => "lowered_count"})
      outer_ok != [] -> stopped(r, "bottom", "no row of #{name} that ended ok passed it")
      true -> Map.put(r, "region_state", "lowered")
    end
  end

  defp request(r) do
    %{
      "region" => r["id"],
      "source" => r["source"],
      "function" => r["function"],
      "start" => r["start"],
      "end" => r["end"],
      "body_hash" => r["body_hash"]
    }
  end
end
