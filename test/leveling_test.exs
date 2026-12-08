defmodule Chicomecoatl.LevelingTest do
  use ExUnit.Case, async: true

  alias Chicomecoatl.{Book, CLI, JSONL, Leveling}

  @sample Path.expand("../sample.book.jsonl", __DIR__)

  @tag :tmp_dir
  test "the table is the Book's current rows, functions marked leveled", %{tmp_dir: dir} do
    {:ok, summary} = Leveling.run(@sample, dir)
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
    {:ok, _} = Leveling.run(@sample, dir)
    {:ok, table, []} = JSONL.read(Path.join(dir, "table.jsonl"))
    kept = Enum.filter(table, &(&1["type"] in ["node", "sheet"]))
    assert length(kept) == 6
    assert Enum.all?(kept, &(&1["status"] == "live"))
  end

  @tag :tmp_dir
  test "leveling twice writes the same bytes", %{tmp_dir: dir} do
    {:ok, _} = Leveling.run(@sample, dir)
    first = File.read!(Path.join(dir, "table.jsonl"))
    {:ok, _} = Leveling.run(@sample, dir)
    assert File.read!(Path.join(dir, "table.jsonl")) == first
  end

  test "the command line: missing options and a missing Book are errors" do
    assert {:error, "leveling: --out is required"} = CLI.run(["leveling", "--book", @sample])
    assert {:error, "usage: " <> _} = CLI.run(["sowing"])
    assert {:error, "leveling: " <> _} = CLI.run(["leveling", "--book", "/nonexistent/book.jsonl", "--out", "/tmp/x"])
  end
end
