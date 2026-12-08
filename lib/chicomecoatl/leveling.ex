defmodule Chicomecoatl.Leveling do
  @moduledoc """
  `come leveling`: makes Chicomecoatl's own table from Xipe Totec's Book.

  The table (`table.jsonl` in the field directory) is the Book's current
  rows in the Book's own shape, with Chicomecoatl's columns added. It is
  derived data, written whole each time from its sources; nothing is
  written into the Book or the target project.

  Until a lower layer's table exists (derivative, ecdysis), leveling is
  only this import. Each function row (node) gets `harvest_status`
  `"leveled"` (not `status`: that is the Book's own column, `"live"` …).
  """

  alias Chicomecoatl.{Book, JSONL}

  @table "table.jsonl"

  @doc "Level `book_path` into `out_dir`. Returns a summary map."
  @spec run(Path.t(), Path.t()) :: {:ok, map()} | {:error, term()}
  def run(book_path, out_dir) do
    with {:ok, rows, skipped} <- Book.load(book_path) do
      table = Enum.map(rows, &level/1)
      path = Path.join(out_dir, @table)
      :ok = JSONL.write(path, table)

      {:ok,
       %{
         "table" => path,
         "rows" => length(table),
         "by_type" => table |> Enum.frequencies_by(& &1["type"]),
         "skipped_lines" => skipped
       }}
    end
  end

  @doc false
  def level(%{"type" => "node"} = row), do: Map.put(row, "harvest_status", "leveled")
  def level(row), do: row
end
