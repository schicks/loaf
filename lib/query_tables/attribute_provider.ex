defmodule QueryTables.AttributeProvider do
  @moduledoc """
  A source of Attributes that is left-joined to the Grain by key.

      defmodule MyApp.Tables.OrderTotals do
        use QueryTables.AttributeProvider,
          join_key: :order_id,
          attributes: [total_cents: [sortable: true], item_count: [sortable: true]]

        import Ecto.Query

        @impl true
        def query(_context) do
          from i in MyApp.OrderItem,
            group_by: i.order_id,
            select: %{
              order_id: i.order_id,
              total_cents: type(sum(i.quantity * i.unit_price_cents), :integer),
              item_count: count(i.id)
            }
        end
      end

  `query/1` must yield **at most one row per grain key** and select a map with
  the `join_key` and every declared attribute (ADR 0002). The library wraps it
  as a subquery and left-joins it to the grain only when a selected attribute,
  a sort key or (later) a filter needs it. It does not de-duplicate: pre-aggregate
  in your own query, and use `assert_unique_per_key!/3` in your tests.

  The provider joins under the named binding given by `:binding`, which defaults
  to the module's last name segment in snake case (`OrderTotals` becomes
  `:order_totals`).
  """

  alias QueryTables.Attribute

  defmodule DuplicateKeyError do
    defexception [:provider, :key, :join_key]

    @impl true
    def message(%{provider: provider, key: key, join_key: join_key}) do
      "#{inspect(provider)} yields more than one row for #{inspect(join_key)} = #{inspect(key)}. " <>
        "Attribute Providers must be unique per grain key (ADR 0002): pre-aggregate in query/1."
    end
  end

  @doc "The provider's column joined to the grain key."
  @callback join_key() :: atom

  @doc "The named binding the provider is joined under."
  @callback binding() :: atom

  @doc "A query yielding at most one row per key, selecting the join key and the attributes."
  @callback query(context :: term) :: Ecto.Query.t()

  @doc "The attributes this provider contributes."
  @callback attributes() :: [Attribute.t()]

  defmacro __using__(opts) do
    caller = inspect(__CALLER__.module)

    join_key =
      case Keyword.fetch(opts, :join_key) do
        {:ok, key} when is_atom(key) and not is_nil(key) ->
          key

        _ ->
          raise ArgumentError, "#{caller}: use QueryTables.AttributeProvider requires :join_key"
      end

    attributes = opts |> Keyword.get(:attributes, []) |> Enum.map(&Attribute.new/1)

    if attributes == [] do
      raise ArgumentError, "#{caller}: use QueryTables.AttributeProvider requires :attributes"
    end

    if Enum.any?(attributes, &(&1.name == join_key)) do
      raise ArgumentError, "#{caller}: the join key #{inspect(join_key)} cannot be an attribute"
    end

    case attributes
         |> Enum.map(& &1.name)
         |> Enum.frequencies()
         |> Enum.find(&(elem(&1, 1) > 1)) do
      nil -> :ok
      {name, _} -> raise ArgumentError, "#{caller}: duplicate attribute #{inspect(name)}"
    end

    binding =
      Keyword.get_lazy(opts, :binding, fn ->
        __CALLER__.module
        |> Module.split()
        |> List.last()
        |> Macro.underscore()
        |> String.to_atom()
      end)

    if binding == :grain do
      raise ArgumentError, "#{caller}: :grain is reserved for the grain's own binding"
    end

    attributes = Macro.escape(attributes)

    quote do
      @behaviour QueryTables.AttributeProvider

      @impl QueryTables.AttributeProvider
      def join_key, do: unquote(join_key)

      @impl QueryTables.AttributeProvider
      def binding, do: unquote(binding)

      @impl QueryTables.AttributeProvider
      def attributes, do: unquote(attributes)
    end
  end

  @doc """
  Raises `QueryTables.AttributeProvider.DuplicateKeyError` if `provider.query(context)`
  yields more than one row for any key. For use in tests, against realistic data.
  """
  @spec assert_unique_per_key!(module, Ecto.Repo.t(), term) :: :ok
  def assert_unique_per_key!(provider, repo, context \\ %{}) do
    import Ecto.Query

    join_key = provider.join_key()
    sub = provider.query(context)

    duplicate =
      from(p in subquery(sub),
        group_by: field(p, ^join_key),
        having: count() > 1,
        select: field(p, ^join_key),
        limit: 1
      )
      |> repo.one()

    case duplicate do
      nil -> :ok
      key -> raise DuplicateKeyError, provider: provider, key: key, join_key: join_key
    end
  end
end
