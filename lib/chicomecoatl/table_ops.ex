defmodule Chicomecoatl.TableOps do
  @moduledoc """
  The table operations `come leveling` and `come seeding` share, one a call:

      come <stage> --create --db <db> --table <table> --file <jsonl> --key <col[,col]> --mode append|rewrite [--from <tool> --count <n>]
      come <stage> --put --db <db> --table <table> --key <col[,col]> --column <column> --values <jsonl> [--new <SQL type>]

  The work is done by `come_db` (Chicomecoatl's OCaml `book_db` from the
  command line), called as an outside program: `come` stays without
  dependencies.  It is found as `$COME_DB`, else `come_db.exe` on the PATH
  (the dev shell puts `ocaml/_build/default/bin` there).

  The operation's name is the record's `workflow` (`come leveling --create`):
  the stage it was called from and the operation, no values.  The table and
  the column go beside it, as fields of their own, never in `comment`.  That
  is not the `workflow` of a table's rows: `--from` names the tool that made
  the file (`crevice`, `stub crevice`), and `come_db` adds it with `--count`
  to every line, so a stub's output stays told apart from the real tool's.

  `--put` writes only into a column that exists, unless `--new <type>` says
  it is new: then the column is added first, and an existing one is an error.
  A column is never added silently, so a misspelled name stops instead of
  making a column of its own.
  """

  @operations ["--create", "--put"]

  @create_options [create: :boolean, db: :string, table: :string, file: :string, key: :string, mode: :string, from: :string, count: :integer]
  @put_options [put: :boolean, db: :string, table: :string, key: :string, column: :string, values: :string, new: :string]

  @doc "The operations named in `argv`, in order (none, one or several)."
  @spec operations([String.t()]) :: [String.t()]
  def operations(argv), do: Enum.filter(argv, &(&1 in @operations))

  @doc """
  Run the one operation in `argv` for `stage` ("leveling" or "seeding").
  `{:ok, summary}` with the record's `workflow`, or `{:error, message}`.
  """
  @spec run(String.t(), [String.t()]) :: {:ok, map()} | {:error, String.t()}
  def run(stage, argv) do
    case operations(argv) do
      ["--create"] -> create(stage, argv)
      ["--put"] -> put(stage, argv)
      [] -> {:error, "#{stage}: no operation (#{Enum.join(@operations, ", ")})"}
      several -> {:error, "#{stage}: one operation at a time, not #{Enum.join(several, " ")}"}
    end
  end

  defp create(stage, argv) do
    workflow = "come #{stage} --create"

    with {:ok, opts} <- parse(argv, @create_options, workflow),
         {:ok, [db, table, file, key, mode]} <- required(opts, [:db, :table, :file, :key, :mode], workflow),
         {:ok, provenance} <- provenance(opts, workflow),
         {:ok, result} <- come_db(["create", db, table, file, key, mode | provenance], workflow) do
      {:ok, %{"workflow" => workflow, "table" => table, "file" => file, "result" => result}}
    end
  end

  defp put(stage, argv) do
    workflow = "come #{stage} --put"

    with {:ok, opts} <- parse(argv, @put_options, workflow),
         {:ok, [db, table, key, column, values]} <- required(opts, [:db, :table, :key, :column, :values], workflow),
         {:ok, added} <- maybe_add(opts[:new], db, table, column, workflow),
         {:ok, result} <- come_db(["put", db, table, key, column, values], workflow) do
      {:ok, %{"workflow" => workflow, "table" => table, "column" => column, "added" => added, "result" => result}}
    end
  end

  defp parse(argv, strict, workflow) do
    case OptionParser.parse(argv, strict: strict) do
      {opts, [], []} -> {:ok, opts}
      {_, rest, []} -> {:error, "#{workflow}: unexpected arguments #{Enum.join(rest, " ")}"}
      {_, _, invalid} -> {:error, "#{workflow}: unknown or malformed options #{Enum.map_join(invalid, " ", &elem(&1, 0))}"}
    end
  end

  defp required(opts, keys, workflow) do
    case Enum.reject(keys, &Keyword.has_key?(opts, &1)) do
      [] -> {:ok, Enum.map(keys, &Keyword.fetch!(opts, &1))}
      missing -> {:error, "#{workflow}: #{Enum.map_join(missing, ", ", &"--#{&1}")} required"}
    end
  end

  defp provenance(opts, workflow) do
    case {opts[:from], opts[:count]} do
      {nil, nil} -> {:ok, []}
      {from, count} when is_binary(from) and is_integer(count) -> {:ok, [from, Integer.to_string(count)]}
      _ -> {:error, "#{workflow}: --from and --count go together"}
    end
  end

  defp maybe_add(nil, _db, _table, _column, _workflow), do: {:ok, false}

  defp maybe_add(type, db, table, column, workflow) do
    case come_db(["add-column", db, table, column, type], workflow) do
      {:ok, _} -> {:ok, true}
      error -> error
    end
  end

  @doc false
  def come_db_path do
    case System.get_env("COME_DB") do
      path when is_binary(path) and path != "" -> {:ok, path}
      _ ->
        case System.find_executable("come_db.exe") do
          nil -> {:error, "come_db not found: build ocaml/ (dune build) or set COME_DB"}
          path -> {:ok, path}
        end
    end
  end

  defp come_db(args, workflow) do
    with {:ok, path} <- with_context(come_db_path(), workflow) do
      case System.cmd(path, args, stderr_to_stdout: true) do
        {output, 0} -> {:ok, JSON.decode!(output)}
        {output, _} -> {:error, "#{workflow}: " <> String.trim(output)}
      end
    end
  end

  defp with_context({:error, message}, workflow), do: {:error, "#{workflow}: " <> message}
  defp with_context(ok, _workflow), do: ok
end
