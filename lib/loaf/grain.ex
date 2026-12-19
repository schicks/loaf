defmodule Loaf.Grain do
  @moduledoc """
  The universe of possible rows for a Table, with a unique, non-null key
  identifying each row.

      defmodule MyApp.Tables.Orders do
        use Loaf.Grain,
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

  A Grain used as a Member of a `Loaf.Multigrain` must also declare `key_type:`,
  the Ecto type of its key (`:integer`, `:binary_id`, `:string`...), so that
  a row id can carry the native key (`{:orders, 42}`) even though keys of
  different Members cannot share a column type in a union.
  """

  alias Loaf.Attribute

  @doc "Any queryable, possibly pre-scoped by `context`, bound as `:grain`."
  @callback base_query(context :: term) :: Ecto.Query.t()

  @doc "The field uniquely identifying a row. Must be unique and non-null in the grain."
  @callback key() :: atom

  @doc "The grain fields that are Attributes."
  @callback attributes() :: [Attribute.t()]

  @doc """
  Optional. The Ecto type of the key; `nil` when not declared. Required of a
  Grain used by a `Loaf.Multigrain` Member.
  """
  @callback key_type() :: Ecto.Type.t() | nil

  @optional_callbacks key_type: 0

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
                "#{inspect(__CALLER__.module)}: use Loaf.Grain requires a :key"
      end

    key_type = Keyword.get(opts, :key_type)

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
      @behaviour Loaf.Grain

      @impl Loaf.Grain
      def key, do: unquote(key)

      @impl Loaf.Grain
      def key_type, do: unquote(Macro.escape(key_type))

      @impl Loaf.Grain
      def attributes, do: unquote(attributes)
    end
  end
end
