defmodule Chicomecoatl.BookTest do
  use ExUnit.Case, async: true

  alias Chicomecoatl.{Book, JSONL}

  @sample Path.expand("../sample.book.jsonl", __DIR__)

  test "the last line of an id is its value, whole (no merge across lines)" do
    lines = [
      %{"id" => "a", "type" => "node", "effect" => "unknown", "only_first" => 1},
      %{"id" => "b", "type" => "call", "result" => nil},
      %{"id" => "a", "type" => "node", "effect" => "pure"}
    ]

    assert [%{"id" => "a", "effect" => "pure"} = a, %{"id" => "b"}] = Book.current(lines)
    refute Map.has_key?(a, "only_first")
  end

  test "ids keep the order of their first line; lines without an id are ignored" do
    lines = [%{"id" => "x"}, %{"no" => "id"}, %{"id" => "y"}, %{"id" => "x", "v" => 2}]
    assert ["x", "y"] = Enum.map(Book.current(lines), & &1["id"])
  end

  test "broken and non-object lines are skipped and reported by line number" do
    {:ok, objs, skipped} = JSONL.parse(~s({"id":"a"}\n{broken\n\n[1,2]\n{"id":"b"}\n))
    assert [%{"id" => "a"}, %{"id" => "b"}] = objs
    assert skipped == [2, 4]
  end

  test "the sample's Book: 1 sheet, 5 functions marked pure, 10 exact rows" do
    {:ok, rows, []} = Book.load(@sample)
    assert length(Book.of_type(rows, "sheet")) == 1

    nodes = Book.of_type(rows, "node")
    assert Enum.sort(Enum.map(nodes, & &1["name"])) == ~w(clamp first_or max3 safe_div sign)
    assert Enum.all?(nodes, &(&1["effect"] == "pure"))

    calls = Book.of_type(rows, "call")
    assert length(calls) == 10
    assert Enum.all?(calls, &(&1["repr"] == "exact" and &1["state"] == "ok"))
  end
end
