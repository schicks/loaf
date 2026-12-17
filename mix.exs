defmodule QueryTables.MixProject do
  use Mix.Project

  @version "0.1.0"
  @source_url "https://github.com/schicks/query-tables"

  def project do
    [
      app: :query_tables,
      version: @version,
      elixir: "~> 1.15",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      aliases: aliases(),
      description:
        "A standard query pattern for CRUD apps: filters, facets, keyset pagination and a total count, composed from Ecto queries.",
      package: [
        licenses: ["MIT"],
        maintainers: ["sam schick"],
        links: %{
          "GitHub" => @source_url,
          "Changelog" => "#{@source_url}/blob/main/CHANGELOG.md"
        },
        files:
          ~w(lib mix.exs README.md LICENSE CHANGELOG.md GLOSSARY.md docs/spec.md docs/releasing.md docs/adr)
      ],
      source_url: @source_url,
      docs: docs()
    ]
  end

  def application do
    [extra_applications: [:logger]]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  defp deps do
    [
      {:ecto, "~> 3.12"},
      {:ecto_sql, "~> 3.12"},
      {:postgrex, ">= 0.0.0", only: [:dev, :test]},
      {:ex_doc, "~> 0.34", only: :dev, runtime: false}
    ]
  end

  defp docs do
    [
      main: "readme",
      source_ref: "v#{@version}",
      extras: ["README.md", "CHANGELOG.md", "GLOSSARY.md", "docs/spec.md", "docs/releasing.md"],
      groups_for_modules: [
        Core: [QueryTables, QueryTables.Table, QueryTables.Request, QueryTables.Page],
        "Building blocks": [
          QueryTables.Grain,
          QueryTables.AttributeProvider,
          QueryTables.Attribute,
          QueryTables.Filter,
          QueryTables.Facets
        ],
        "Built-in filters": [
          QueryTables.Filters.InSet,
          QueryTables.Filters.Ilike,
          QueryTables.Filters.DateRange,
          QueryTables.Filters.NumericRange
        ]
      ]
    ]
  end

  defp aliases do
    [
      test: ["ecto.create --quiet", "ecto.migrate --quiet", "test"]
    ]
  end
end
