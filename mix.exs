defmodule Loaf.MixProject do
  use Mix.Project

  @version "0.1.0"
  @source_url "https://github.com/schicks/loaf"

  def project do
    [
      app: :loaf,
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
          ~w(lib mix.exs README.md LICENSE CHANGELOG.md GLOSSARY.md docs/spec.md docs/db-best-practices.md docs/guides docs/releasing.md docs/adr)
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
      # Postgrex decodes EXPLAIN (FORMAT JSON) in the benchmark with it.
      {:jason, "~> 1.4", only: [:dev, :test]},
      {:ex_doc, "~> 0.34", only: :dev, runtime: false}
    ]
  end

  defp docs do
    [
      main: "readme",
      source_ref: "v#{@version}",
      extras:
        [
          "README.md",
          "docs/guides/defining-a-table.md",
          "docs/guides/running-requests.md",
          "docs/guides/custom-filters.md",
          "docs/guides/multigrain.md",
          "docs/db-best-practices.md",
          "docs/spec.md",
          "GLOSSARY.md",
          "CHANGELOG.md"
        ] ++ Path.wildcard("docs/adr/*.md"),
      groups_for_extras: [
        Guides: [
          "README.md",
          ~r{docs/guides/},
          "docs/db-best-practices.md"
        ],
        Design: ["docs/spec.md", "GLOSSARY.md"],
        Decisions: ~r{docs/adr/}
      ],
      groups_for_modules: [
        Core: [Loaf, Loaf.Table, Loaf.Multigrain, Loaf.Request, Loaf.Page],
        "Building blocks": [
          Loaf.Grain,
          Loaf.AttributeProvider,
          Loaf.Attribute,
          Loaf.Filter,
          Loaf.Facets
        ],
        "Built-in filters": [
          Loaf.Filters.InSet,
          Loaf.Filters.Ilike,
          Loaf.Filters.DateRange,
          Loaf.Filters.NumericRange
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
