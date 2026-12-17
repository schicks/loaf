defmodule QueryTables.Filter do
  @moduledoc """
  A named predicate that eliminates Grain rows not matching a value.

      defmodule MyApp.Filters.HasItems do
        use QueryTables.Filter

        import Ecto.Query

        @impl true
        def apply(query, true, _opts, _context), do: where(query, [], exists(subquery(items())))
        def apply(query, false, _opts, _context), do: where(query, [], not exists(subquery(items())))

        defp items do
          from i in MyApp.OrderItem, where: i.order_id == parent_as(:grain).id, select: 1
        end
      end

  `apply/4` receives the query with the grain bound as `:grain` and any
  Attribute Providers named by `providers/1` already joined under their own
  bindings (`MyApp.OrderTotals.binding()`). It may restrict with a direct
  `where`, a `grain.key in (subquery)`, or a correlated `exists`.

  A Table declares filters as `name: Module` or `name: {Module, opts}`; `opts`
  are passed to every callback, which is how one module (`DateRange`) serves
  many fields. A filter is active when its value in the Request is not `nil`.

  Callbacks:

    * `apply/4` (required)
    * `providers/1`: the Attribute Providers `apply/4` needs joined. Default `[]`.
    * `validate/2`: `:ok | {:error, reason}` for a value from the Request. The
      Table returns `{:error, {:invalid_filter_value, name, reason}}` rather than
      raising. Default: every value is valid.
    * `cast/2`: turns a raw params value into a typed one (used by
      `QueryTables.Request.from_params/2`).
    * `validate_opts/1`: checks the declared options at compile time.
    * `facets/4`: the choices the filter offers, with counts. See
      `QueryTables.Facets`.
  """

  @callback apply(Ecto.Query.t(), value :: term, opts :: keyword, context :: term) ::
              Ecto.Query.t()
  @callback providers(opts :: keyword) :: [module]
  @callback validate(value :: term, opts :: keyword) :: :ok | {:error, term}
  @callback cast(raw :: term, opts :: keyword) :: {:ok, term} | {:error, term}

  @doc """
  Optional. Offers Facets: returns a query selecting `%{value:, label:, count:}`.

  `query` is the Request's rows minus this filter's own value, with the grain's
  scoping and every other active filter applied, plus this filter's providers
  (ADR 0005). `facet_opts` is `request.facet_opts[name]` (a map; `:limit` is
  taken by the library, `:search` and anything else is yours). The library
  applies the limit, so do not. See `QueryTables.Facets.group_count/3`.
  """
  @callback facets(Ecto.Query.t(), opts :: keyword, facet_opts :: map, context :: term) ::
              Ecto.Query.t()

  @doc """
  Optional. Checks the options a Table declares for this filter when the Table
  compiles; return `{:error, message}` to make a mistake a compile error.
  """
  @callback validate_opts(opts :: keyword) :: :ok | {:error, String.t()}

  @optional_callbacks providers: 1, validate: 2, cast: 2, facets: 4, validate_opts: 1

  defmacro __using__(_opts) do
    quote do
      @behaviour QueryTables.Filter
    end
  end

  @doc false
  # Normalises a Table's `filters:` list into `[{name, module, opts}]`, in order.
  @spec resolve([{atom, module | {module, keyword}}]) :: [{atom, module, keyword}]
  def resolve(filters) do
    names = Enum.map(filters, &elem(&1, 0))

    if names != Enum.uniq(names),
      do: raise(ArgumentError, "duplicate filter name #{inspect(hd(names -- Enum.uniq(names)))}")

    Enum.map(filters, fn
      {name, {module, opts}} when is_atom(name) and is_atom(module) and is_list(opts) ->
        {name, check!(name, module), opts}

      {name, module} when is_atom(name) and is_atom(module) ->
        {name, check!(name, module), []}

      other ->
        raise ArgumentError,
              "a filter must be `name: Module` or `name: {Module, opts}`, got: #{inspect(other)}"
    end)
  end

  # `:unavailable` means the compiler cannot say yet (a dependency cycle between
  # modules being compiled); the check at run time will catch it if it is wrong.
  defp check!(name, module) do
    case Code.ensure_compiled(module) do
      {:module, _} ->
        unless function_exported?(module, :apply, 4) do
          raise ArgumentError,
                "filter #{inspect(name)}: #{inspect(module)} does not implement QueryTables.Filter"
        end

      {:error, :unavailable} ->
        :ok

      {:error, _} ->
        raise ArgumentError, "filter #{inspect(name)}: #{inspect(module)} could not be found"
    end

    module
  end

  @doc false
  def providers(module, opts),
    do: if(function_exported?(module, :providers, 1), do: module.providers(opts), else: [])

  @doc false
  def validate(module, value, opts),
    do: if(function_exported?(module, :validate, 2), do: module.validate(value, opts), else: :ok)
end
