defmodule QueryTables.Grain do
  @moduledoc """
  The universe of possible rows for a Table, with a unique, non-null key
  identifying each row.

      defmodule MyApp.Tables.Orders do
        use QueryTables.Grain,
          key: :id,
          attributes: [:status, placed_on: [sortable: true]]

        import Ecto.Query

        @impl true
        def base_query(%{tenant_id: tenant_id}) do
          from o in MyApp.Order, as: :grain, where: o.tenant_id == ^tenant_id
        end
      end

  `base_query/1` receives the caller's context and may pre-scope the rows
  (tenant, soft-delete). It must bind the root as the named binding `:grain`.

  Any `select` or `order_by` on the base query is discarded: the selected
  attributes and the order come from the request.

  Only single-field keys are supported so far.
  """

  alias QueryTables.Attribute

  @doc "Any queryable, possibly pre-scoped by `context`, bound as `:grain`."
  @callback base_query(context :: term) :: Ecto.Query.t()

  @doc "The field uniquely identifying a row. Must be unique and non-null in the grain."
  @callback key() :: atom

  @doc "The grain fields that are Attributes."
  @callback attributes() :: [Attribute.t()]

  defmacro __using__(opts) do
    key =
      case Keyword.fetch(opts, :key) do
        {:ok, key} when is_atom(key) and not is_nil(key) ->
          key

        {:ok, other} ->
          raise ArgumentError,
                "#{inspect(__CALLER__.module)}: :key must be a single field name, got: #{inspect(other)}"

        :error ->
          raise ArgumentError,
                "#{inspect(__CALLER__.module)}: use QueryTables.Grain requires a :key"
      end

    attributes = opts |> Keyword.get(:attributes, []) |> Enum.map(&Attribute.new/1)

    case attributes
         |> Enum.map(& &1.name)
         |> Enum.frequencies()
         |> Enum.find(&(elem(&1, 1) > 1)) do
      nil ->
        :ok

      {name, _} ->
        raise ArgumentError,
              "#{inspect(__CALLER__.module)}: duplicate attribute #{inspect(name)}"
    end

    attributes = Macro.escape(attributes)

    quote do
      @behaviour QueryTables.Grain

      @impl QueryTables.Grain
      def key, do: unquote(key)

      @impl QueryTables.Grain
      def attributes, do: unquote(attributes)
    end
  end
end
