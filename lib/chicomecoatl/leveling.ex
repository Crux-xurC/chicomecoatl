defmodule Chicomecoatl.Leveling do
  @moduledoc """
  `come leveling`: makes Chicomecoatl's own table from its sources.

  The table (`table.jsonl` in the field directory) is the Book's current
  rows in the Book's own shape, with Chicomecoatl's columns added. It is
  derived data, written whole each time from its sources; nothing is
  written into the Book or the target project.

  Sources:

  - Xipe Totec's Book (required). Each function row (node) gets
    `harvest_status` `"leveled"` (not `status`: that is the Book's own
    column, `"live"` …).
  - crevice's output (optional): one object per top-level function, keyed
    by its source file and name. It is joined to a node by the node's sheet
    `path` and `name` -- not by the module's name, which differs (the Book
    says `Calc`, the compiler `Sample__Calc` for a dune library). A joined
    node gets `extent`, `names`, `inferred_type` and `compiled_module`
    (the module's name as compiled, which manuscript calls the function by).

  Until a lower layer's table exists (derivative, ecdysis), that is all.
  """

  alias Chicomecoatl.{Book, JSONL}

  @table "table.jsonl"

  @doc """
  Level into `out_dir`. `sources` has `:book` (a path, required) and
  `:crevice` (a path, optional). Returns a summary map.
  """
  @spec run(map() | keyword(), Path.t()) :: {:ok, map()} | {:error, term()}
  def run(sources, out_dir) do
    sources = Map.new(sources)

    with {:ok, rows, skipped} <- Book.load(Map.fetch!(sources, :book)),
         {:ok, crevice} <- load_crevice(sources[:crevice]) do
      {table, joined} = rows |> Enum.map(&level/1) |> join_crevice(crevice)
      path = Path.join(out_dir, @table)
      :ok = JSONL.write(path, table)

      {:ok,
       %{
         "table" => path,
         "rows" => length(table),
         "by_type" => Enum.frequencies_by(table, & &1["type"]),
         "skipped_lines" => skipped
       }
       |> Map.merge(joined)}
    end
  end

  @doc false
  def level(%{"type" => "node"} = row), do: Map.put(row, "harvest_status", "leveled")
  def level(row), do: row

  defp load_crevice(nil), do: {:ok, nil}

  defp load_crevice(path) do
    case JSONL.read(path) do
      {:ok, funcs, []} -> {:ok, funcs}
      {:ok, _, bad} -> {:error, {:crevice_broken_lines, path, bad}}
      {:error, _} = err -> err
    end
  end

  # Join crevice's functions to the nodes by (sheet path, name). What is
  # left on either side is reported, not guessed at.
  defp join_crevice(table, nil), do: {table, %{}}

  defp join_crevice(table, funcs) do
    paths = for %{"type" => "sheet", "id" => id, "path" => p} <- table, into: %{}, do: {id, p}
    by_key = Map.new(funcs, &{{&1["source"], &1["name"]}, &1})

    {table, used, missing} =
      Enum.reduce(table, {[], MapSet.new(), []}, fn
        %{"type" => "node"} = node, {acc, used, missing} ->
          key = {paths[node["sheet"]], node["name"]}

          case by_key do
            %{^key => f} ->
              node =
                Map.merge(node, %{
                  "extent" => f["extent"],
                  "names" => f["names"],
                  "inferred_type" => f["type"],
                  "compiled_module" => f["module"]
                })

              {[node | acc], MapSet.put(used, key), missing}

            _ ->
              {[node | acc], used, [node["id"] | missing]}
          end

        row, {acc, used, missing} ->
          {[row | acc], used, missing}
      end)

    unmatched =
      for f <- funcs, not MapSet.member?(used, {f["source"], f["name"]}),
          do: "#{f["source"]}:#{f["name"]}"

    {Enum.reverse(table),
     %{
       "crevice" => %{
         "joined" => MapSet.size(used),
         "nodes_without_extent" => Enum.reverse(missing),
         "functions_without_node" => unmatched
       }
     }}
  end
end
