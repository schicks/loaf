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
  """

  @callback apply(Ecto.Query.t(), value :: term, opts :: keyword, context :: term) ::
              Ecto.Query.t()
  @callback providers(opts :: keyword) :: [module]
  @callback validate(value :: term, opts :: keyword) :: :ok | {:error, term}
  @callback cast(raw :: term, opts :: keyword) :: {:ok, term} | {:error, term}

  @optional_callbacks providers: 1, validate: 2, cast: 2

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

  defp check!(name, module) do
    unless Code.ensure_loaded?(module) and function_exported?(module, :apply, 4) do
      raise ArgumentError,
            "filter #{inspect(name)}: #{inspect(module)} does not implement QueryTables.Filter"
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
