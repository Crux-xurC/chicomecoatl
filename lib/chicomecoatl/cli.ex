defmodule Chicomecoatl.CLI do
  @moduledoc """
  The `come` command.

      come leveling --book <book.jsonl> --out <field dir>
  """

  alias Chicomecoatl.Leveling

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
    case OptionParser.parse(rest, strict: [book: :string, out: :string]) do
      {opts, [], []} ->
        with {:ok, book} <- fetch(opts, :book), {:ok, out} <- fetch(opts, :out) do
          case Leveling.run(book, out) do
            {:ok, summary} -> {:ok, summary}
            {:error, reason} -> {:error, "leveling: " <> inspect(reason)}
          end
        end

      _ ->
        {:error, "usage: come leveling --book <book.jsonl> --out <field dir>"}
    end
  end

  def run(_), do: {:error, "usage: come leveling --book <book.jsonl> --out <field dir>"}

  defp fetch(opts, key) do
    case Keyword.fetch(opts, key) do
      {:ok, v} -> {:ok, v}
      :error -> {:error, "leveling: --#{key} is required"}
    end
  end
end
