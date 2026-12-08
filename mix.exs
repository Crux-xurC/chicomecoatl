defmodule Chicomecoatl.MixProject do
  use Mix.Project

  # No dependencies: JSON is Elixir 1.18's own, so nothing is fetched.
  def project do
    [
      app: :chicomecoatl,
      version: "0.1.0",
      elixir: "~> 1.18",
      deps: [],
      escript: [main_module: Chicomecoatl.CLI, name: "come"]
    ]
  end

  def application, do: [extra_applications: []]
end
