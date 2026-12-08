defmodule Chicomecoatl.CLI do
  @moduledoc """
  The `come` command.

      come leveling --book <book.jsonl> [--crevice <crevice.jsonl>] --out <field dir>
  """

  alias Chicomecoatl.Leveling

  @usage "usage: come leveling --book <book.jsonl> [--crevice <crevice.jsonl>] --out <field dir>"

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
  def run(["leveling" | rest]) do
    case OptionParser.parse(rest, strict: [book: :string, crevice: :string, out: :string]) do
      {opts, [], []} ->
        with {:ok, book} <- fetch(opts, :book), {:ok, out} <- fetch(opts, :out) do
          case Leveling.run(%{book: book, crevice: opts[:crevice]}, out) do
            {:ok, summary} -> {:ok, summary}
            {:error, reason} -> {:error, "leveling: " <> inspect(reason)}
          end
        end

      _ ->
        {:error, @usage}
    end
  end

  def run(_), do: {:error, @usage}

  defp fetch(opts, key) do
    case Keyword.fetch(opts, key) do
      {:ok, v} -> {:ok, v}
      :error -> {:error, "leveling: --#{key} is required"}
    end
  end
end
