defmodule QueryTables.Table do
  @moduledoc """
  Assembles a Grain into a single queryable API.

      defmodule MyApp.OrderTable do
        use QueryTables.Table,
          grain: MyApp.Tables.Orders,
          repo: MyApp.Repo
      end

      {:ok, page} = MyApp.OrderTable.run(%QueryTables.Request{select: [:status]}, context)

  The generated `run/3` takes a `QueryTables.Request`, the caller's context and
  options. `repo:` overrides the Table's repo for one call.
  """

  defmacro __using__(opts) do
    grain = Keyword.fetch!(opts, :grain)
    repo = Keyword.fetch!(opts, :repo)

    quote do
      @doc "The Grain module this Table queries."
      def grain, do: unquote(grain)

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
