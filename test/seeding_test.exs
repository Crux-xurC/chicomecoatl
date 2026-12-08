defmodule Chicomecoatl.SeedingTest do
  use ExUnit.Case, async: true

  alias Chicomecoatl.{JSONL, Leveling, Seeding}

  @book Path.expand("../sample.book.jsonl", __DIR__)
  @crevice Path.expand("../sample.crevice.jsonl", __DIR__)
  @manuscript Path.expand("../sample.manuscript.jsonl", __DIR__)

  defp level(dir) do
    {:ok, _} = Leveling.run(%{book: @book, crevice: @crevice}, dir)
    dir
  end

  defp table(dir) do
    {:ok, rows, []} = JSONL.read(Path.join(dir, "table.jsonl"))
    rows
  end

  @tag :tmp_dir
  test "the sample: clamp is sown-partial at then hi, the others sown", %{tmp_dir: dir} do
    {:ok, s} = Seeding.run(@manuscript, level(dir))

    assert s["functions"]["Calc.clamp"] == %{"harvest_status" => "sown-partial", "regions" => 5, "uncovered" => [142]}

    for f <- ~w(sign safe_div first_or max3) do
      assert %{"harvest_status" => "sown", "uncovered" => []} = s["functions"]["Calc." <> f]
    end

    assert s["regions"] == 17 and s["regions_covered"] == 16
    assert s["points_outside_functions"] == 0
    assert map_size(s["calls"]) == 1 and length(s["calls"]["same"]) == 10

    rows = table(dir)
    clamp = Enum.find(rows, &(&1["name"] == "clamp"))
    assert clamp["harvest_status"] == "sown-partial" and clamp["status"] == "live"

    region = Enum.find(rows, &(&1["id"] == "lib/calc.ml#142"))
    assert region == %{"type" => "region", "id" => "lib/calc.ml#142", "node" => clamp["id"],
                       "source" => "lib/calc.ml", "offset" => 142, "covered_by" => []}

    # the region of `then lo` is covered by the row clamp 0 10 (-3) alone
    minus3 = Enum.find(rows, &(&1["type"] == "call" and &1["args"] == ["0", "10", "-3"]))
    assert Enum.find(rows, &(&1["id"] == "lib/calc.ml#117"))["covered_by"] == [minus3["id"]]
  end

  @tag :tmp_dir
  test "seeding twice writes the same bytes", %{tmp_dir: dir} do
    level(dir)
    {:ok, _} = Seeding.run(@manuscript, dir)
    first = File.read!(Path.join(dir, "table.jsonl"))
    {:ok, _} = Seeding.run(@manuscript, dir)
    assert File.read!(Path.join(dir, "table.jsonl")) == first
  end

  @tag :tmp_dir
  test "a row that did not give its value again covers nothing", %{tmp_dir: dir} do
    level(dir)
    {:ok, runs, []} = JSONL.read(@manuscript)
    plus5 = Enum.find(table(dir), &(&1["type"] == "call" and &1["args"] == ["0", "10", "5"]))

    runs = Enum.map(runs, fn r -> if r["call"] == plus5["id"], do: %{r | "outcome" => "different"}, else: r end)
    path = Path.join(dir, "ms.jsonl")
    :ok = JSONL.write(path, runs)

    {:ok, s} = Seeding.run(path, dir)
    # without clamp 0 10 5, `else if x > hi` (127) and `else x` (152) are not passed
    assert s["functions"]["Calc.clamp"]["uncovered"] == [127, 142, 152]
    assert s["calls"]["different"] == [plus5["id"]]
  end

  @tag :tmp_dir
  test "a function without an extent stays leveled; points outside functions are counted", %{tmp_dir: dir} do
    {:ok, _} = Leveling.run(%{book: @book}, dir)
    {:ok, s} = Seeding.run(@manuscript, dir)
    assert s["functions"]["Calc.sign"] == %{"harvest_status" => "leveled", "regions" => 0, "uncovered" => [], "why" => "no extent (crevice)"}
    assert s["regions"] == 0 and s["points_outside_functions"] == 17
  end
end
