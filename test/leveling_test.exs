defmodule Chicomecoatl.LevelingTest do
  use ExUnit.Case, async: true

  alias Chicomecoatl.{Book, CLI, JSONL, Leveling}

  @sample Path.expand("../sample.book.jsonl", __DIR__)
  @crevice Path.expand("../sample.crevice.jsonl", __DIR__)
  # the dying sample (sample_dying/make_record.sh): F# calling C, two rows end the REPL
  @dying_book Path.expand("../sample_dying.book.jsonl", __DIR__)
  @dying_ecdysis Path.expand("../sample_dying.ecdysis.jsonl", __DIR__)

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

  @tag :tmp_dir
  test "ecdysis's rows go beside the calc rows it evaluated or whose death it judged; the Book's columns are kept", %{tmp_dir: dir} do
    {:ok, summary} = Leveling.run(%{book: @dying_book, ecdysis: @dying_ecdysis}, dir)
    assert summary["ecdysis"] == %{"evaluated" => 3, "died" => 2, "rows_without_call" => []}

    {:ok, table, []} = JSONL.read(Path.join(dir, "table.jsonl"))
    {:ok, ecdysis, []} = JSONL.read(@dying_ecdysis)
    {:ok, book, []} = Book.load(@dying_book)

    for e <- ecdysis do
      row = Enum.find(table, &(&1["id"] == e["id"]))
      original = Enum.find(book, &(&1["id"] == e["id"]))

      cond do
        e["source"] == "ecdysis" or Map.has_key?(e, "died") ->
          assert Map.drop(row, ~w(ecdysis evaluated_by evaluated_as)) == original
          assert row["ecdysis"] == Map.drop(e, ~w(type id source))
          assert row["evaluated_by"] == if(e["source"] == "ecdysis", do: "ecdysis", else: "xipe_totec")

        true ->
          assert row == original
      end
    end

    # Xipe Totec said session_hung for the first death; ecdysis read the record: the REPL died by itself
    as = for r <- table, r["evaluated_as"], do: {r["evaluated_by"], r["evaluated_as"]}
    assert Enum.sort(as) == Enum.sort([{"xipe_totec", "died"}, {"ecdysis", "ok"}, {"ecdysis", "died"}, {"ecdysis", "ok"}])
  end

  @tag :tmp_dir
  test "an ecdysis row with no calc row is reported, not added", %{tmp_dir: dir} do
    extra = Path.join(dir, "e.jsonl")
    File.write!(extra, File.read!(@dying_ecdysis) <> ~s({"type":"call","id":"NOPE","source":"ecdysis","state":"ok","result":"1"}\n))
    {:ok, summary} = Leveling.run(%{book: @dying_book, ecdysis: extra}, dir)
    assert summary["ecdysis"]["rows_without_call"] == ["NOPE"]
    {:ok, table, []} = JSONL.read(Path.join(dir, "table.jsonl"))
    refute Enum.any?(table, &(&1["id"] == "NOPE"))
  end

end
