defmodule Chicomecoatl.Book do
  @moduledoc """
  Reads Xipe Totec's Book (`book.jsonl`).

  The Book is only appended to: a row's id appears on as many lines as it
  was written, and **the last line of an id is its current value, whole**
  (Xipe Totec's D-store). So a later line replaces an earlier one; fields
  are never merged across lines here.

  Rows keep the order in which their id first appeared, so the result does
  not depend on hash ordering.
  """

  alias Chicomecoatl.JSONL

  @type row :: %{required(String.t()) => term()}

  @doc "`{:ok, rows, skipped_line_numbers}` -- one row per id, its last line."
  @spec load(Path.t()) :: {:ok, [row()], [pos_integer()]} | {:error, term()}
  def load(path) do
    with {:ok, lines, skipped} <- JSONL.read(path) do
      {:ok, current(lines), skipped}
    end
  end

  @doc "The current rows of a list of Book lines (the last line of each id)."
  @spec current([row()]) :: [row()]
  def current(lines) do
    {order, latest} =
      Enum.reduce(lines, {[], %{}}, fn
        %{"id" => id} = line, {order, latest} ->
          order = if Map.has_key?(latest, id), do: order, else: [id | order]
          {order, Map.put(latest, id, line)}

        _no_id, acc ->
          acc
      end)

    order |> Enum.reverse() |> Enum.map(&Map.fetch!(latest, &1))
  end

  @doc "The rows of one type (`\"sheet\"`, `\"node\"`, `\"link\"`, `\"call\"`)."
  @spec of_type([row()], String.t()) :: [row()]
  def of_type(rows, type), do: Enum.filter(rows, &(&1["type"] == type))
end
