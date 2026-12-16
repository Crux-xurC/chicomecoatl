defmodule Chicomecoatl.CLI do
  @moduledoc """
  The `come` command.

      come leveling --book <book.jsonl> [--crevice <crevice.jsonl>] [--ecdysis <ecdysis.jsonl>] --out <field dir>
      come seeding --manuscript <manuscript.jsonl> [--derivative <lowered.jsonl>] [--lowered <lowered field dir>] [--lowered-manuscript <manuscript.jsonl>] [--max-layer source|llvm_ir] --out <field dir>
      come leveling|seeding --create ... / --put ...   (one operation a call: Chicomecoatl.TableOps)
  """

  alias Chicomecoatl.{Leveling, Seeding, TableOps}

  @usage "usage: come leveling --book <book.jsonl> [--crevice <crevice.jsonl>] [--ecdysis <ecdysis.jsonl>] --out <field dir>\n       come seeding --manuscript <manuscript.jsonl> [--derivative <lowered.jsonl>] [--lowered <lowered field dir>] [--lowered-manuscript <manuscript.jsonl>] [--max-layer source|llvm_ir] --out <field dir>\n       come leveling|seeding --create --db <db> --table <table> --file <jsonl> --key <col[,col]> --mode append|rewrite [--from <tool> --count <n>]\n       come leveling|seeding --put --db <db> --table <table> --key <col[,col]> --column <column> --values <jsonl> [--new <SQL type>]"

  def main(argv) do
    case run(argv) do
      {:ok, summary} ->
        IO.puts(JSON.encode!(summary))

      {:error, message} ->
        IO.puts(:stderr, "come: " <> message)
        System.halt(1)
    end
  end

  @doc false
  # With an operation (--create, --put) the stage runs that one table
  # operation; without one it does what it did before.
  def run([stage | rest]) when stage in ["leveling", "seeding"] do
    case TableOps.operations(rest) do
      [] -> run_stage(stage, rest)
      _ -> TableOps.run(stage, rest)
    end
  end

  def run(_), do: {:error, @usage}

  defp run_stage("leveling", rest) do
    case OptionParser.parse(rest, strict: [book: :string, crevice: :string, ecdysis: :string, out: :string]) do
      {opts, [], []} ->
        with {:ok, book} <- fetch(opts, :book, "leveling"), {:ok, out} <- fetch(opts, :out, "leveling") do
          case Leveling.run(%{book: book, crevice: opts[:crevice], ecdysis: opts[:ecdysis]}, out) do
            {:ok, summary} -> {:ok, summary}
            {:error, reason} -> {:error, "leveling: " <> inspect(reason)}
          end
        end

      _ ->
        {:error, @usage}
    end
  end

  defp run_stage("seeding", rest) do
    case OptionParser.parse(rest, strict: [manuscript: :string, derivative: :string, lowered: :string, lowered_manuscript: :string, max_layer: :string, out: :string]) do
      {opts, [], []} ->
        with {:ok, ms} <- fetch(opts, :manuscript, "seeding"), {:ok, out} <- fetch(opts, :out, "seeding") do
          sources = %{manuscript: ms, derivative: opts[:derivative], lowered: opts[:lowered], lowered_manuscript: opts[:lowered_manuscript], max_layer: opts[:max_layer]}

          case Seeding.run(sources, out) do
            {:ok, summary} -> {:ok, summary}
            {:error, reason} -> {:error, "seeding: " <> inspect(reason)}
          end
        end

      _ ->
        {:error, @usage}
    end
  end


  defp fetch(opts, key, stage) do
    case Keyword.fetch(opts, key) do
      {:ok, v} -> {:ok, v}
      :error -> {:error, "#{stage}: --#{key} is required"}
    end
  end
end
