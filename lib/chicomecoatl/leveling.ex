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

  - ecdysis's output (optional): one row per calc row of an evaluation
    Xipe Totec recorded, under the Book's names. Joined to the Book's calc
    rows by `id`. A row ecdysis evaluated (`source` `ecdysis`: what the
    REPL's death left), or one whose death it judged (`died`: Xipe Totec
    says `session_hung`), takes ecdysis's `state`, `result`, `result_type`,
    `repr`, `compare`, `bin`, `error`, `session`, and `died`, `skipped`,
    `not_evaluated` when it has them; `evaluated_by` says whose they are
    (`ecdysis`, or `xipe_totec` for a death judged from Xipe Totec's own
    evaluation). A row ecdysis took from the record as it was is the Book's
    already and is left alone.

  Until derivative's table exists, that is all.
  """

  alias Chicomecoatl.{Book, JSONL}

  @table "table.jsonl"

  @doc """
  Level into `out_dir`. `sources` has `:book` (a path, required),
  `:crevice` and `:ecdysis` (paths, optional). Returns a summary map.
  """
  @spec run(map() | keyword(), Path.t()) :: {:ok, map()} | {:error, term()}
  def run(sources, out_dir) do
    sources = Map.new(sources)

    with {:ok, rows, skipped} <- Book.load(Map.fetch!(sources, :book)),
         {:ok, crevice} <- load_lines(sources[:crevice], :crevice_broken_lines),
         {:ok, ecdysis} <- load_lines(sources[:ecdysis], :ecdysis_broken_lines) do
      {table, joined} = rows |> Enum.map(&level/1) |> join_crevice(crevice)
      {table, joined_e} = join_ecdysis(table, ecdysis)
      joined = Map.merge(joined, joined_e)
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

  defp load_lines(nil, _broken), do: {:ok, nil}

  defp load_lines(path, broken) do
    case JSONL.read(path) do
      {:ok, lines, []} -> {:ok, lines}
      {:ok, _, bad} -> {:error, {broken, path, bad}}
      {:error, _} = err -> err
    end
  end

  @ecdysis_fields ~w(state result result_type repr compare bin error session died skipped not_evaluated)

  # ecdysis's rows over the Book's calc rows, by id: only those ecdysis
  # made or judged (see the moduledoc). Rows of ecdysis with no calc row
  # are reported, not added.
  defp join_ecdysis(table, nil), do: {table, %{}}

  defp join_ecdysis(table, lines) do
    by_id = for %{"type" => "call", "id" => id} = l <- lines, l["source"] == "ecdysis" or Map.has_key?(l, "died"), into: %{}, do: {id, l}

    table =
      Enum.map(table, fn
        %{"type" => "call", "id" => id} = row when is_map_key(by_id, id) ->
          l = by_id[id]
          # a field ecdysis leaves out is cleared: what the Book had was from another evaluation
          fields = Map.new(@ecdysis_fields, &{&1, l[&1]}) |> Map.reject(fn {k, v} -> v == nil and k in ~w(died skipped not_evaluated) end)
          row |> Map.drop(~w(died skipped not_evaluated)) |> Map.merge(fields) |> Map.put("evaluated_by", if(l["source"] == "ecdysis", do: "ecdysis", else: "xipe_totec"))

        row ->
          row
      end)

    calls = for %{"type" => "call", "id" => id} <- table, into: MapSet.new(), do: id

    {table,
     %{
       "ecdysis" => %{
         "evaluated" => Enum.count(by_id, fn {_, l} -> l["source"] == "ecdysis" end),
         "died" => Enum.count(by_id, fn {_, l} -> Map.has_key?(l, "died") end),
         "rows_without_call" => for(%{"type" => "call", "id" => id} <- lines, not MapSet.member?(calls, id), do: id)
       }
     }}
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
