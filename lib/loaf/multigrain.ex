defmodule Loaf.Multigrain do
  @moduledoc """
  Combines the rows of several Tables (its **Members**) into one sorted list, for
  grains that don't line up on their own, such as a timeline of orders and refunds.

      defmodule MyApp.Timeline do
        use Loaf.Multigrain,
          repo: MyApp.Repo,
          members: [
            orders: MyApp.OrderTable,
            refunds: {MyApp.RefundTable, label: "Money back"}
          ],
          attributes: [:status, :happened_on],
          filters: [:status, :happened],
          sort: [happened_on: :desc]
      end

      {:ok, page} = MyApp.Timeline.run(%Loaf.Request{select: [:status]}, context)
      page.rows
      #=> [%{id: {:orders, 7}, status: "open"}, %{id: {:refunds, "6b0b…"}, status: "paid"}, …]

  `run/3` takes the same `Loaf.Request` and returns the same `Loaf.Page` as a
  Table.

    * `members:` (required): `tag: Table` or `tag: {Table, label: "…"}`. The tag
      is an atom, and its position in the list is the Member's order. Each Member's
      Grain must declare a `key_type:` (see `Loaf.Grain`).
    * `attributes:` (required): the names of the shared Attributes. Every Member
      must have an Attribute of each name; there is no renaming, so alias a column
      inside the Member (for example with an Attribute Provider). An Attribute is
      only selectable, or sortable, when it is so in every Member, and non-nullable
      only when it is in every Member.
    * `filters:` (required, may be `[]`): the names of the shared Filters. Every
      Member must have a Filter of each name, and the request's value is passed to
      each Member's own Filter. A Filter that only some Members have is not offered.
    * `sort:` (required): the default order, as `[name: :asc | :desc]`. It must fit
      in the shared Attributes, all sortable (or be the Type Attribute). A request's
      own `sort` replaces it, under the same rule.
    * `repo:` (required): the default `Ecto.Repo`, overridable per call. Every
      Member runs on it.
    * `type_attribute:` (default `:type`): the name of the **Type Attribute**.
    * `details:` (default `[]`): the **Details** of each Member, `tag: [names]`.

  ## Details

  Members rarely share every column. A refund needs an internal approver that an
  order does not have, and the other way round. A **Detail** is an Attribute that one
  Member declares for itself:

      use Loaf.Multigrain,
        members: [orders: MyApp.OrderTable, refunds: MyApp.RefundTable],
        attributes: [:status, :happened_on],
        details: [refunds: [:approver], orders: [:shipping_method]],
        # ...

      {:ok, page} = MyApp.Timeline.run(%Loaf.Request{select: [:status, :approver]}, context)
      page.rows
      #=> [%{id: {:refunds, "6b0b…"}, status: "paid", approver: "dana"},
      #=>  %{id: {:orders, 7}, status: "open"}, …]

  A Detail is any selectable Attribute of the Member's Table, from its Grain or an
  Attribute Provider. It is selected by name like a shared Attribute, but only rows
  of the Members that declare it carry the key; the others simply do not have it. Two
  Members may declare a Detail of the same name, and each row gets its own Member's.
  A Detail's name must not be a shared Attribute's or the Type Attribute's.

  A Detail can be neither sorted nor filtered by: it is not part of the union, so it
  costs nothing when it is not selected, and when it is, it is read in one extra
  query per Member on the page, for just the rows on it (never the whole Member).

  ## Ids

  Rows carry no key of their own. Their `id` is `{tag, key}`, with the key in its
  native type, so ids are unique across the whole list. Ties on every sort attribute
  break by Member order and then by that Member's own key order, which keeps the order
  total (ADR 0006).

  ## The Type Attribute

  An extra Attribute (default name `:type`) whose value is the row's tag. It sorts
  by Member order and has a Filter of the same name taking a list of tags; a Member
  whose tag is not listed is not queried at all. `facets/4` offers exactly one
  Facet, for that Filter: every Member, in order, with its count of rows under the
  Request's other Filters, zero included. Asking for any other Filter's facets
  returns `{:error, {:no_facets, name}}`.

  ## Execution

  The query is a `UNION ALL` of one branch per Member. Each branch is built like
  a Table's page query (its own filters, lazy provider joins, keyset predicate and
  `page_size + 1` limit), so a Member never reads more than a page, and the union is
  re-sorted and limited once more. The total is the sum of each Member's own count,
  computed as one `UNION ALL`. Everything shares the Request's `context`.

  ## Indexes

  Each branch reads only what its own sort needs when its Table has an index on the
  first sort attribute and the key, for example `(placed_on DESC NULLS LAST, id)`;
  without one it scans its whole table per page, for every Member. Declare a sort
  attribute that is never null with `nullable: false` (see `Loaf.Attribute`) so
  that paging forward can use the index for the keyset predicate too.

  The shared Attributes of different Members must have types Postgres can unite
  (`date` with `date`; not `text` with `integer`). Loaf does not cast them: a mismatch
  is a wiring mistake and raises from the database.

  The wiring is checked when the Multigrain compiles, like a Table's: define the
  Members before it.
  """

  alias Loaf.Attribute

  defmacro __using__(opts) do
    members = fetch_option!(opts, :members, __CALLER__)
    repo = fetch_option!(opts, :repo, __CALLER__)
    attributes = fetch_option!(opts, :attributes, __CALLER__)
    filters = fetch_option!(opts, :filters, __CALLER__)
    sort = fetch_option!(opts, :sort, __CALLER__)
    details = Keyword.get(opts, :details, [])
    type_attribute = Keyword.get(opts, :type_attribute, :type)

    quote do
      @after_compile Loaf.Multigrain

      @doc "The default Ecto repo."
      def repo, do: unquote(repo)

      @doc "The Members as `{tag, table, opts}`, in order. `opts` holds the `:label`."
      def members, do: Loaf.Multigrain.members(unquote(members))

      @doc "The name of the Type Attribute."
      def type_attribute, do: unquote(type_attribute)

      @doc "The default sort."
      def sort, do: unquote(sort)

      @doc "The Details of each Member, as `[{tag, [name]}]` in Member order."
      def details, do: Loaf.Multigrain.details(members(), unquote(details))

      @doc "The distinct Details, by name, as selectable Attributes."
      def detail_attributes, do: Loaf.Multigrain.detail_attributes(details())

      @doc "The shared Attributes and the Type Attribute, by name."
      def attributes do
        Loaf.Multigrain.attributes(members(), unquote(attributes), type_attribute())
      end

      @doc "The shared Filters and the Type Attribute's, as `{name, module, opts}`."
      def filters do
        Loaf.Multigrain.filters(members(), unquote(filters), type_attribute())
      end

      @doc """
      The Facet of the Type Attribute's filter (the only one, so `:all` means just
      it), as `{:ok, %{type: %{options: [%{value: tag, label:, count:}], truncated: false}}}`.
      """
      @spec facets(Loaf.Request.t(), term, :all | [atom], keyword) ::
              {:ok, %{optional(atom) => map}} | {:error, term}
      def facets(%Loaf.Request{} = request, context \\ %{}, names \\ :all, opts \\ []) do
        Loaf.Multigrain.Runner.facets(__MODULE__, request, context, names, opts)
      end

      @doc """
      Runs a request, returning `{:ok, %Loaf.Page{}}` or `{:error, reason}`.
      """
      @spec run(Loaf.Request.t(), term, keyword) :: {:ok, Loaf.Page.t()} | {:error, term}
      def run(%Loaf.Request{} = request, context \\ %{}, opts \\ []) do
        Loaf.Multigrain.Runner.run(__MODULE__, request, context, opts)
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
          description: "use Loaf.Multigrain requires #{inspect(key)}"
    end
  end

  @doc false
  # Normalises `members:` into `[{tag, table, opts}]` with a default label.
  def members(members) when is_list(members) do
    Enum.map(members, fn
      {tag, {table, opts}} when is_atom(tag) and is_atom(table) and is_list(opts) ->
        {tag, table, Keyword.put_new(opts, :label, label(tag))}

      {tag, table} when is_atom(tag) and is_atom(table) ->
        {tag, table, [label: label(tag)]}

      other ->
        raise ArgumentError,
              "a member must be `tag: Table` or `tag: {Table, opts}`, got: #{inspect(other)}"
    end)
  end

  def members(other),
    do: raise(ArgumentError, ":members must be a keyword list, got: #{inspect(other)}")

  defp label(tag), do: tag |> Atom.to_string() |> String.replace("_", " ") |> String.capitalize()

  @doc false
  # Normalises `details:` into `[{tag, [name]}]`, in Member order. Whether the names
  # exist is checked when the Multigrain compiles.
  def details(members, details) when is_list(details) do
    tags = Enum.map(members, &elem(&1, 0))

    Enum.each(details, fn
      {tag, names} when is_atom(tag) and is_list(names) ->
        if tag not in tags,
          do: raise(ArgumentError, "details for #{inspect(tag)}, which is not a member")

      other ->
        raise ArgumentError,
              "a details entry must be `tag: [names]`, got: #{inspect(other)}"
    end)

    for tag <- tags, do: {tag, Keyword.get(details, tag, [])}
  end

  def details(_members, other),
    do: raise(ArgumentError, ":details must be a keyword list, got: #{inspect(other)}")

  @doc false
  def detail_attributes(details) do
    details
    |> Enum.flat_map(&elem(&1, 1))
    |> Enum.uniq()
    |> Enum.sort()
    |> Enum.map(&%Attribute{name: &1})
  end

  @doc false
  def attributes(members, names, type_attribute) do
    shared =
      for name <- names do
        found =
          for {tag, table, _} <- members do
            case Enum.find(table.attributes(), &(&1.name == name)) do
              nil ->
                raise ArgumentError, "member #{inspect(tag)} has no attribute #{inspect(name)}"

              attribute ->
                attribute
            end
          end

        %Attribute{
          name: name,
          sortable: Enum.all?(found, & &1.sortable),
          selectable: Enum.all?(found, & &1.selectable),
          nullable: Enum.any?(found, & &1.nullable)
        }
      end

    Enum.sort_by([%Attribute{name: type_attribute, sortable: true} | shared], & &1.name)
  end

  @doc false
  # The filter used to cast and validate a shared name is the first Member's.
  def filters(members, names, type_attribute) do
    # The callbacks are looked up with `function_exported?/3`, which needs it loaded.
    Code.ensure_loaded!(Loaf.Multigrain.TypeFilter)

    shared =
      for name <- names do
        found =
          for {tag, table, _} <- members do
            List.keyfind(table.filters(), name, 0) ||
              raise ArgumentError, "member #{inspect(tag)} has no filter #{inspect(name)}"
          end

        hd(found)
      end

    shared ++
      [{type_attribute, Loaf.Multigrain.TypeFilter, tags: Enum.map(members, &elem(&1, 0))}]
  end

  @doc false
  def __after_compile__(env, _bytecode) do
    Loaf.Multigrain.Validate.multigrain!(env.module)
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
