defmodule Chicomecoatl.LevelingTest do
  use ExUnit.Case, async: true

  alias Chicomecoatl.{Book, CLI, JSONL, Leveling}

  @sample Path.expand("../sample.book.jsonl", __DIR__)
  @crevice Path.expand("../sample.crevice.jsonl", __DIR__)

  @tag :tmp_dir
  test "the table is the Book's current rows, functions marked leveled", %{tmp_dir: dir} do
    {:ok, summary} = Leveling.run(%{book: @sample}, dir)
    assert summary["rows"] == 16
    assert summary["by_type"] == %{"sheet" => 1, "node" => 5, "call" => 10}

    {:ok, table, []} = JSONL.read(Path.join(dir, "table.jsonl"))
    {:ok, book, []} = Book.load(@sample)
    assert Enum.map(table, & &1["id"]) == Enum.map(book, & &1["id"])

    for row <- table do
      original = Enum.find(book, &(&1["id"] == row["id"]))

      case row["type"] do
        "node" -> assert row == Map.put(original, "harvest_status", "leveled")
        _ -> assert row == original
      end
    end
  end

  @tag :tmp_dir
  test "the Book's own status column is kept", %{tmp_dir: dir} do
    {:ok, _} = Leveling.run(%{book: @sample}, dir)
    {:ok, table, []} = JSONL.read(Path.join(dir, "table.jsonl"))
    kept = Enum.filter(table, &(&1["type"] in ["node", "sheet"]))
    assert length(kept) == 6
    assert Enum.all?(kept, &(&1["status"] == "live"))
  end

  @tag :tmp_dir
  test "leveling twice writes the same bytes", %{tmp_dir: dir} do
    {:ok, _} = Leveling.run(%{book: @sample}, dir)
    first = File.read!(Path.join(dir, "table.jsonl"))
    {:ok, _} = Leveling.run(%{book: @sample}, dir)
    assert File.read!(Path.join(dir, "table.jsonl")) == first
  end

  test "the command line: missing options and a missing Book are errors" do
    assert {:error, "leveling: --out is required"} = CLI.run(["leveling", "--book", @sample])
    assert {:error, "usage: " <> _} = CLI.run(["sowing"])
    assert {:error, "leveling: " <> _} = CLI.run(["leveling", "--book", "/nonexistent/book.jsonl", "--out", "/tmp/x"])
  end

  @tag :tmp_dir
  test "crevice's functions join the nodes by sheet path and name", %{tmp_dir: dir} do
    {:ok, summary} = Leveling.run(%{book: @sample, crevice: @crevice}, dir)
    assert summary["crevice"] == %{"joined" => 5, "nodes_without_extent" => [], "functions_without_node" => []}

    {:ok, table, []} = JSONL.read(Path.join(dir, "table.jsonl"))
    clamp = Enum.find(table, &(&1["name"] == "clamp"))
    assert clamp["module"] == "Calc"
    assert clamp["extent"]["start"]["offset"] == 80 and clamp["extent"]["end"]["offset"] == 153
    assert clamp["inferred_type"] == "'a -> 'a -> 'a -> 'a"
    assert clamp["compiled_module"] == "Sample__Calc"
    assert Enum.map(clamp["names"], & &1["name"]) == ["Stdlib.<", "Stdlib.>"]
    assert clamp["status"] == "live" and clamp["harvest_status"] == "leveled"
  end

  @tag :tmp_dir
  test "what does not join is reported on both sides", %{tmp_dir: dir} do
    {:ok, funcs, []} = JSONL.read(@crevice)
    edited =
      funcs
      |> Enum.reject(&(&1["name"] == "sign"))
      |> Kernel.++([%{"source" => "lib/other.ml", "name" => "ghost", "extent" => %{}, "names" => [], "type" => "int"}])

    path = Path.join(dir, "crevice.jsonl")
    :ok = JSONL.write(path, edited)
    {:ok, summary} = Leveling.run(%{book: @sample, crevice: path}, dir)

    {:ok, book, []} = Book.load(@sample)
    sign = Enum.find(book, &(&1["name"] == "sign"))
    assert summary["crevice"]["joined"] == 4
    assert summary["crevice"]["nodes_without_extent"] == [sign["id"]]
    assert summary["crevice"]["functions_without_node"] == ["lib/other.ml:ghost"]
  end
end
