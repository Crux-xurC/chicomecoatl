defmodule Chicomecoatl.SeedingCTest do
  use ExUnit.Case, async: true

  alias Chicomecoatl.{JSONL, Seeding}

  # A C project as `come leveling` writes it: acc (regions 10 20 30 40) and clamp (100 110), in src/t.c
  @table [
    %{"type" => "sheet", "id" => "S", "path" => "src/t.c"},
    %{"type" => "node", "id" => "N1", "sheet" => "S", "module" => "src/t", "name" => "acc", "body_hash" => "h1"},
    %{"type" => "node", "id" => "N2", "sheet" => "S", "module" => "src/t", "name" => "clamp", "body_hash" => "h2"},
    %{"type" => "call", "id" => "C1", "node" => "N1", "state" => "ok", "eval_count" => 1},
    %{"type" => "call", "id" => "C2", "node" => "N1", "state" => "eval_error", "eval_count" => 1},
    %{"type" => "call", "id" => "C3", "node" => "N2", "state" => "ok", "eval_count" => 1}
  ]

  defp reg(fun, off, count), do: %{"function" => fun, "offset" => off, "start" => [off, 1], "end" => [off, 9], "count" => count}

  defp run(call, regions), do: %{"call" => call, "outcome" => "recorded", "coverage" => [%{"source" => "src/t.c", "regions" => regions}]}

  defp manuscript do
    [
      run("C1", [reg("acc", 10, 1), reg("acc", 20, 0), reg("acc", 30, 0), reg("acc", 40, 0)]),
      run("C2", [reg("acc", 10, 1), reg("acc", 20, 1), reg("acc", 30, 0), reg("acc", 40, 0)]),
      run("C3", [reg("clamp", 100, 1), reg("clamp", 110, 0)])
    ]
  end

  # derivative's record of round 1's requests: 20 lowered, 30 inside it, 40 unextractable
  @record [
    %{"region" => "src/t.c#20", "body_hash" => "h1", "layer" => "llvm_ir", "state" => "lowered", "module" => "src/t", "lowered_as" => "xt_acc_20_1"},
    %{"region" => "src/t.c#30", "body_hash" => "h1", "layer" => "llvm_ir", "state" => "lowered", "within" => "src/t.c#20"},
    %{"region" => "src/t.c#40", "body_hash" => "h1", "layer" => "llvm_ir", "state" => "stopped", "stop_reason" => "unextractable", "detail" => "two entries"}
  ]

  @lowered [
    %{"type" => "sheet", "id" => "LS", "path" => "src/t.ll"},
    %{"type" => "node", "id" => "L1", "sheet" => "LS", "module" => "src/t", "name" => "xt_acc_20_1", "body_hash" => "h1"},
    %{"type" => "call", "id" => "LC1", "node" => "L1", "state" => "ok", "eval_count" => 1},
    %{"type" => "call", "id" => "LC2", "node" => "L1", "state" => "eval_error", "eval_count" => 1}
  ]

  defp field(dir, files) do
    :ok = JSONL.write(Path.join(dir, "table.jsonl"), @table)
    for {name, rows} <- files, do: :ok = JSONL.write(Path.join(dir, name), rows)
    :ok = JSONL.write(Path.join(dir, "ms.jsonl"), manuscript())
    dir
  end

  defp regions(dir) do
    {:ok, rows, []} = JSONL.read(Path.join(dir, "table.jsonl"))
    for %{"type" => "region"} = r <- rows, into: %{}, do: {r["offset"], r}
  end

  defp requests(dir) do
    {:ok, rows, []} = JSONL.read(Path.join(dir, "requests.jsonl"))
    rows
  end

  defp round2(dir, lowered_counts) do
    lowered_dir = Path.join(dir, "low")
    :ok = JSONL.write(Path.join(lowered_dir, "table.jsonl"), @lowered)
    :ok = JSONL.write(Path.join(dir, "lowered.jsonl"), @record)
    lms = for {call, count} <- lowered_counts, do: run(call, [reg("acc", 20, 1), reg("acc", 30, count)])
    :ok = JSONL.write(Path.join(dir, "lms.jsonl"), lms)

    Seeding.run(
      %{manuscript: Path.join(dir, "ms.jsonl"), derivative: Path.join(dir, "lowered.jsonl"), lowered: lowered_dir,
        lowered_manuscript: Path.join(dir, "lms.jsonl")},
      dir
    )
  end

  @tag :tmp_dir
  test "round 1: regions by function name, ok rows only; the rest requested", %{tmp_dir: dir} do
    {:ok, s} = Seeding.run(%{manuscript: Path.join(field(dir, []), "ms.jsonl")}, dir)
    r = regions(dir)

    assert r[10]["covered_by"] == ["C1"] and r[10]["region_state"] == "covered" and r[10]["counted"] == "row"
    # C2 passed 20 but ended in an error: it covers nothing
    assert r[20]["covered_by"] == [] and r[20]["passed_by_error"] == ["C2"] and r[20]["region_state"] == "uncovered"
    assert r[20]["node"] == "N1" and r[20]["body_hash"] == "h1" and r[20]["layer"] == "source"

    assert s["functions"]["src/t.acc"]["harvest_status"] == "sown-partial"
    assert s["functions"]["src/t.acc"]["uncovered"] == [20, 30, 40]
    assert s["requested"] == 4

    assert hd(requests(dir)) ==
             %{"region" => "src/t.c#20", "source" => "src/t.c", "function" => "acc", "start" => [20, 1], "end" => [20, 9], "body_hash" => "h1"}
  end

  @tag :tmp_dir
  test "a person's stop (opaque) is matched by region and body_hash; another body leaves it unused", %{tmp_dir: dir} do
    stops = [
      %{"region" => "src/t.c#110", "body_hash" => "h2", "stop_reason" => "opaque", "note" => "talks to the device"},
      %{"region" => "src/t.c#40", "body_hash" => "old", "stop_reason" => "decided"}
    ]

    {:ok, s} = Seeding.run(%{manuscript: Path.join(field(dir, [{"stops.jsonl", stops}]), "ms.jsonl")}, dir)
    r = regions(dir)
    assert r[110]["region_state"] == "stopped" and r[110]["stop_reason"] == "opaque" and r[110]["stop_detail"] == "talks to the device"
    assert s["functions"]["src/t.clamp"]["harvest_status"] == "sown-bounded"
    assert r[40]["region_state"] == "uncovered"
    assert s["stops_unused"] == ["src/t.c#40"]
    assert s["requested"] == 3
  end

  @tag :tmp_dir
  test "a stop with another reason is refused", %{tmp_dir: dir} do
    field(dir, [{"stops.jsonl", [%{"region" => "src/t.c#40", "stop_reason" => "bottom"}]}])
    assert {:error, {:stops, :needs_region_and_stop_reason, _, _}} = Seeding.run(%{manuscript: Path.join(dir, "ms.jsonl")}, dir)
  end

  @tag :tmp_dir
  test "--max-layer source: nothing requested, the uncovered stop at the bottom", %{tmp_dir: dir} do
    {:ok, s} = Seeding.run(%{manuscript: Path.join(field(dir, []), "ms.jsonl"), max_layer: "source"}, dir)
    assert s["requested"] == 0 and requests(dir) == []
    assert regions(dir)[20]["stop_reason"] == "bottom"
    assert s["functions"]["src/t.acc"]["harvest_status"] == "sown-bounded"
    assert {:error, {:max_layer, "wasm", _}} = Seeding.run(%{manuscript: Path.join(dir, "ms.jsonl"), max_layer: "wasm"}, dir)
  end

  @tag :tmp_dir
  test "round 2: lowered by a row that ended ok, within by a sound count, unextractable stopped", %{tmp_dir: dir} do
    field(dir, [])
    {:ok, s} = round2(dir, [{"LC1", 1}, {"LC2", 1}])
    r = regions(dir)

    assert r[20]["region_state"] == "covered" and r[20]["counted"] == "lowered_row" and r[20]["covered_by"] == ["LC1"]
    assert r[20]["layer"] == "llvm_ir" and r[20]["lowered_as"] == "xt_acc_20_1"
    assert r[20]["passed_by_error"] == ["C2", "LC2"]

    assert r[30]["region_state"] == "covered" and r[30]["counted"] == "lowered_count" and r[30]["covered_by"] == ["LC1"]
    assert r[30]["within"] == "src/t.c#20" and r[30]["lowered_as"] == "xt_acc_20_1" and r[30]["passed_by_error"] == ["LC2"]

    assert r[40]["region_state"] == "stopped" and r[40]["stop_reason"] == "unextractable" and r[40]["stop_detail"] == "two entries"

    assert s["functions"]["src/t.acc"]["harvest_status"] == "sown-bounded"
    # clamp's 110 has no record line yet: still requested
    assert Enum.map(requests(dir), & &1["region"]) == ["src/t.c#110"]
  end

  @tag :tmp_dir
  test "round 2: a broken count does not cover; with an ok row of the outer function it stops at the bottom", %{tmp_dir: dir} do
    field(dir, [])
    {:ok, _} = round2(dir, [{"LC1", 9_223_372_036_854_775_807}])
    r = regions(dir)
    assert r[30]["region_state"] == "stopped" and r[30]["stop_reason"] == "bottom"
    assert r[30]["covered_by"] == []
  end

  @tag :tmp_dir
  test "round 2 before rows of the lowered functions: lowered, waiting; not requested again", %{tmp_dir: dir} do
    field(dir, [])
    lowered_dir = Path.join(dir, "low")
    :ok = JSONL.write(Path.join(lowered_dir, "table.jsonl"), Enum.reject(@lowered, &(&1["type"] == "call")))
    :ok = JSONL.write(Path.join(dir, "lowered.jsonl"), @record)

    {:ok, s} =
      Seeding.run(%{manuscript: Path.join(dir, "ms.jsonl"), derivative: Path.join(dir, "lowered.jsonl"), lowered: lowered_dir}, dir)

    r = regions(dir)
    assert r[20]["region_state"] == "lowered" and r[30]["region_state"] == "lowered"
    assert s["functions"]["src/t.acc"]["harvest_status"] == "sown-partial"
    assert s["functions"]["src/t.acc"]["lowered"] == [20, 30]
    assert Enum.map(requests(dir), & &1["region"]) == ["src/t.c#110"]
  end

  @tag :tmp_dir
  test "a record of another body: requested again", %{tmp_dir: dir} do
    field(dir, [{"lowered.jsonl", Enum.map(@record, &Map.put(&1, "body_hash", "h0"))}])
    {:ok, s} = Seeding.run(%{manuscript: Path.join(dir, "ms.jsonl"), derivative: Path.join(dir, "lowered.jsonl")}, dir)
    assert s["requested"] == 4
  end

  test "one point that is a region of two functions (a macro) gets an id per function" do
    runs = [run("C1", [reg("acc", 5, 1)]), run("C3", [reg("clamp", 5, 0)])]
    {table, _, _} = Seeding.seed(@table, runs)
    assert for(%{"type" => "region", "id" => id} <- table, do: id) == ["src/t.c#5@acc", "src/t.c#5@clamp"]
  end

  test "ecdysis's judgement wins over the Book's state" do
    assert Seeding.ended_ok?(%{"state" => "ok", "eval_count" => 1, "evaluated_as" => "died"}) == false
    assert Seeding.ended_ok?(%{"state" => "eval_error", "evaluated_as" => "ok"})
    # state "ok" is the Book's default before any evaluation
    assert Seeding.ended_ok?(%{"state" => "ok", "eval_count" => 0}) == false
  end
end
