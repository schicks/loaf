defmodule Mesa.Table do
  @moduledoc """
  Assembles a Grain into a single queryable API.

      defmodule MyApp.OrderTable do
        use Mesa.Table,
          grain: MyApp.Tables.Orders,
          repo: MyApp.Repo,
          attributes: [MyApp.Tables.OrderTotals],
          filters: [
            status: {Mesa.Filters.InSet, field: :status},
            created: {Mesa.Filters.DateRange, field: :placed_on}
          ]
      end

      {:ok, page} = MyApp.OrderTable.run(%Mesa.Request{select: [:status]}, context)

  `run/3` takes a `Mesa.Request`, the caller's context and options, and
  returns `{:ok, %Mesa.Page{}}` or `{:error, reason}`. `repo:` in the options
  overrides the Table's repo for one call.

    * `grain:` (required): a module using `Mesa.Grain`.
    * `repo:` (required): the default `Ecto.Repo`.
    * `attributes:`: Attribute Providers (`Mesa.AttributeProvider`), joined
      only when something needs them. An attribute name must be unique across the
      grain and all providers.
    * `filters:`: named `Mesa.Filter`s as `name: Module` or
      `name: {Module, opts}`, applied in order and AND-ed.

  Also generated: `facets/4`, and introspection with `grain/0`, `providers/0`,
  `attributes/0`, `filters/0` and `repo/0`.

  The wiring is checked when the Table compiles, and a mistake is a compile error
  naming the offender: a grain or provider that is not one, an attribute name
  provided twice, a filter module that does not implement `Mesa.Filter`, a
  duplicate filter name, bad filter options (a built-in without its `:field`), or
  two providers sharing a binding. Modules a Table refers to must be compiled
  first, so in a single file define the Grain, providers and filters before the
  Table that uses them.
  """

  defmacro __using__(opts) do
    grain = fetch_option!(opts, :grain, __CALLER__)
    repo = fetch_option!(opts, :repo, __CALLER__)
    providers = Keyword.get(opts, :attributes, [])
    filters = Keyword.get(opts, :filters, [])

    quote do
      @after_compile Mesa.Table

      @doc "The Grain module this Table queries."
      def grain, do: unquote(grain)

      @doc "The Attribute Providers joined on demand."
      def providers, do: unquote(providers)

      @doc "Every attribute: the grain's, then each provider's. Raises on a duplicate name."
      def attributes do
        grain()
        |> Mesa.Attributes.resolve(providers())
        |> Enum.map(fn {_name, {_source, attribute}} -> attribute end)
        |> Enum.sort_by(& &1.name)
      end

      @doc "The named filters, as `{name, module, opts}` in application order."
      def filters, do: Mesa.Filter.resolve(unquote(filters))

      @doc """
      The Facets of the named filters (default `:all`, which skips filters that
      offer none) under the Request's other filters, as
      `{:ok, %{name => %{options: [%{value:, label:, count:}], truncated: boolean}}}`.

      Each facet is computed from the Request minus that filter's own value, and
      ignores the Request's select, sort and paging (ADR 0005). `facet_opts` in the
      Request configures each: `%{limit: 20, search: "acm"}`.
      """
      @spec facets(Mesa.Request.t(), term, :all | [atom], keyword) ::
              {:ok, %{optional(atom) => map}} | {:error, term}
      def facets(%Mesa.Request{} = request, context \\ %{}, names \\ :all, opts \\ []) do
        Mesa.Runner.facets(__MODULE__, request, context, names, opts)
      end

      @doc "The default Ecto repo."
      def repo, do: unquote(repo)

      @doc """
      Runs a request, returning `{:ok, %Mesa.Page{}}` or `{:error, reason}`.
      """
      @spec run(Mesa.Request.t(), term, keyword) ::
              {:ok, Mesa.Page.t()} | {:error, term}
      def run(%Mesa.Request{} = request, context \\ %{}, opts \\ []) do
        Mesa.Runner.run(__MODULE__, request, context, opts)
      end
    end
  end

  defp fetch_option!(opts, key, caller) do
    case Keyword.fetch(opts, key) do
      {:ok, value} ->
        value

      :error ->
        raise CompileError,
          file: caller.file,
          line: caller.line,
          description: "use Mesa.Table requires #{inspect(key)}"
    end
  end

  @doc false
  def __after_compile__(env, _bytecode) do
    module = env.module
    Mesa.Validate.table!(module.grain(), module.providers(), module.filters())
  rescue
    error in ArgumentError ->
      reraise CompileError,
              [
                file: env.file,
                line: env.line,
                description: "#{inspect(env.module)}: #{error.message}"
              ],
              __STACKTRACE__
  end
end
