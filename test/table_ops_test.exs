defmodule Chicomecoatl.TableOpsTest do
  use ExUnit.Case, async: true

  alias Chicomecoatl.{CLI, TableOps}

  test "one operation at a time" do
    assert {:error, "leveling: one operation at a time, not --put --create"} =
             CLI.run(["leveling", "--put", "--create", "--db", "x"])
  end

  test "a single-dash operation is not read letter by letter" do
    assert TableOps.operations(["-create", "--db", "x"]) == []
    assert {:error, _usage} = CLI.run(["leveling", "-create", "--db", "x"])
  end

  test "missing options are named, with the operation's workflow" do
    assert {:error, "come seeding --create: --table, --file, --key, --mode required"} =
             CLI.run(["seeding", "--create", "--db", "x"])
  end

  test "--from and --count go together" do
    assert {:error, "come leveling --create: --from and --count go together"} =
             CLI.run(~w(leveling --create --db d --table t --file f --key id --mode append --from crevice))
  end

  test "options of the other operation are refused" do
    assert {:error, "come leveling --put: unknown or malformed options --mode"} =
             CLI.run(~w(leveling --put --db d --table t --key id --column c --values v --mode append))
  end

  describe "through come_db" do
    setup do
      case TableOps.come_db_path() do
        {:ok, _} -> :ok
        {:error, _} -> {:skip, "come_db is not built (dune build in ocaml/)"}
      end
    end

    @tag :tmp_dir
    test "create with provenance, then put into a new column", %{tmp_dir: dir} do
      out = Path.join(dir, "crevice.jsonl")
      db = Path.join(dir, "main.db")

      File.write!(out, """
      {"source":"lib/a.ml","name":"f","comment":"stub"}
      {"source":"lib/a.ml","name":"g","comment":"stub"}
      """)

      assert {:ok, %{"workflow" => "come leveling --create", "table" => "crevice"}} =
               CLI.run(~w(leveling --create --db #{db} --table crevice --file #{out} --key source,name --mode rewrite --from) ++
                         ["stub crevice", "--count", "1"])

      values = Path.join(dir, "end.jsonl")
      File.write!(values, ~s({"source":"lib/a.ml","name":"g","value":9}\n{"source":"lib/b.ml","name":"h","value":1}\n))

      # a column is not added silently
      assert {:error, "come leveling --put: come_db: no column end_line in the table crevice"} =
               CLI.run(~w(leveling --put --db #{db} --table crevice --key source,name --column end_line --values #{values}))

      assert {:ok, summary} =
               CLI.run(~w(seeding --put --db #{db} --table crevice --key source,name --column end_line --values #{values} --new INTEGER))

      assert summary["workflow"] == "come seeding --put"
      assert summary["added"] == true
      assert summary["result"]["matched"] == 1
      assert summary["result"]["unmatched"] == [%{"line" => 2, "key" => ["lib/b.ml", "h"]}]

      # --new on an existing column is an error
      assert {:error, "come seeding --put: come_db: " <> _} =
               CLI.run(~w(seeding --put --db #{db} --table crevice --key source,name --column end_line --values #{values} --new INTEGER))

      {row, 0} = System.cmd(elem(TableOps.come_db_path(), 1), ["row-at", db, "crevice", "2"])
      assert %{"workflow" => "stub crevice", "count" => 1, "end_line" => 9} = JSON.decode!(row)
    end
  end
end
