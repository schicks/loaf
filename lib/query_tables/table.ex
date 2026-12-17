defmodule QueryTables.Table do
  @moduledoc """
  Assembles a Grain into a single queryable API.

      defmodule MyApp.OrderTable do
        use QueryTables.Table,
          grain: MyApp.Tables.Orders,
          repo: MyApp.Repo,
          attributes: [MyApp.Tables.OrderTotals],
          filters: [
            status: {QueryTables.Filters.InSet, field: :status},
            created: {QueryTables.Filters.DateRange, field: :placed_on}
          ]
      end

      {:ok, page} = MyApp.OrderTable.run(%QueryTables.Request{select: [:status]}, context)

  The generated `run/3` takes a `QueryTables.Request`, the caller's context and
  options. `repo:` overrides the Table's repo for one call. `attributes:` lists the
  Attribute Providers; an attribute name must be unique across the grain and all
  providers.
  """

  defmacro __using__(opts) do
    grain = Keyword.fetch!(opts, :grain)
    repo = Keyword.fetch!(opts, :repo)
    providers = Keyword.get(opts, :attributes, [])
    filters = Keyword.get(opts, :filters, [])

    quote do
      @doc "The Grain module this Table queries."
      def grain, do: unquote(grain)

      @doc "The Attribute Providers joined on demand."
      def providers, do: unquote(providers)

      @doc "Every attribute: the grain's, then each provider's. Raises on a duplicate name."
      def attributes do
        grain()
        |> QueryTables.Attributes.resolve(providers())
        |> Enum.map(fn {_name, {_source, attribute}} -> attribute end)
        |> Enum.sort_by(& &1.name)
      end

      @doc "The named filters, as `{name, module, opts}` in application order."
      def filters, do: QueryTables.Filter.resolve(unquote(filters))

      @doc """
      The Facets of the named filters (default `:all`, which skips filters that
      offer none) under the Request's other filters, as
      `{:ok, %{name => %{options: [%{value:, label:, count:}], truncated: boolean}}}`.

      Each facet is computed from the Request minus that filter's own value, and
      ignores the Request's select, sort and paging (ADR 0005). `facet_opts` in the
      Request configures each: `%{limit: 20, search: "acm"}`.
      """
      @spec facets(QueryTables.Request.t(), term, :all | [atom], keyword) ::
              {:ok, %{optional(atom) => map}} | {:error, term}
      def facets(%QueryTables.Request{} = request, context \\ %{}, names \\ :all, opts \\ []) do
        QueryTables.Runner.facets(__MODULE__, request, context, names, opts)
      end

      @doc "The default Ecto repo."
      def repo, do: unquote(repo)

      @doc """
      Runs a request, returning `{:ok, %QueryTables.Page{}}` or `{:error, reason}`.
      """
      @spec run(QueryTables.Request.t(), term, keyword) ::
              {:ok, QueryTables.Page.t()} | {:error, term}
      def run(%QueryTables.Request{} = request, context \\ %{}, opts \\ []) do
        QueryTables.Runner.run(__MODULE__, request, context, opts)
      end
    end
  end
end
