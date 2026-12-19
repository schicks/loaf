defmodule Loaf.ValidationTest do
  @moduledoc "Mistakes in a Table's wiring are compile errors that name the offender."
  use ExUnit.Case, async: true

  @repo "Loaf.Test.Repo"
  @grain "Loaf.Test.OrdersGrain"
  @totals "Loaf.Test.OrderTotals"

  # Compiles a module `name` that `use`s a Table with the given options.
  defp compile_table(options, name \\ "T#{System.unique_integer([:positive])}") do
    Code.compile_string("""
    defmodule Loaf.ValidationTest.#{name} do
      use Loaf.Table, grain: #{@grain}, repo: #{@repo}, #{options}
    end
    """)
  end

  defp assert_compile_error(options, pattern) do
    error = assert_raise CompileError, fn -> compile_table(options) end
    assert error.description =~ pattern, "got: #{error.description}"
    error
  end

  test "a valid Table compiles" do
    assert [{module, _}] =
             compile_table(
               "attributes: [#{@totals}], filters: [s: {Loaf.Filters.InSet, field: :status}]"
             )

    assert module.grain() == Loaf.Test.OrdersGrain
  end

  test "errors point at the module" do
    assert_compile_error("attributes: [NoSuchProvider]", ~r/^Loaf\.ValidationTest\.T\d+: /)
  end

  test "grain and repo are required" do
    assert_raise CompileError, ~r/requires :grain/, fn ->
      Code.compile_string("defmodule NoGrain do use Loaf.Table, repo: #{@repo} end")
    end

    assert_raise CompileError, ~r/requires :repo/, fn ->
      Code.compile_string("defmodule NoRepo do use Loaf.Table, grain: #{@grain} end")
    end
  end

  test "the grain must exist and be a Grain" do
    assert_raise CompileError, ~r/Nope.* could not be found; expected a Grain/, fn ->
      Code.compile_string("""
      defmodule BadGrain1 do
        use Loaf.Table, grain: Nope, repo: #{@repo}
      end
      """)
    end

    assert_raise CompileError,
                 ~r/String is not a Grain.*missing key\/0, base_query\/1, attributes\/0/,
                 fn ->
                   Code.compile_string("""
                   defmodule BadGrain2 do
                     use Loaf.Table, grain: String, repo: #{@repo}
                   end
                   """)
                 end
  end

  test "providers must exist and be Attribute Providers" do
    assert_compile_error(
      "attributes: [NoSuchProvider]",
      ~r/NoSuchProvider could not be found; expected an Attribute Provider/
    )

    assert_compile_error("attributes: [String]", ~r/String is not an Attribute Provider/)
  end

  test "an attribute name provided twice, across the grain and providers or between providers" do
    assert_compile_error(
      "attributes: [#{@totals}, #{@totals}]",
      ~r/attribute :total_cents is provided by both/
    )
  end

  test "two providers sharing a binding" do
    [{clash, _}] =
      Code.compile_string("""
      defmodule Loaf.ValidationTest.ClashingTotals do
        use Loaf.AttributeProvider, join_key: :order_id, binding: :order_totals, attributes: [:other]
        def query(_), do: raise("not run")
      end
      """)

    assert_compile_error(
      "attributes: [#{@totals}, #{inspect(clash)}]",
      ~r/share the binding :order_totals; give one a different `binding:`/
    )
  end

  test "filter declarations" do
    assert_compile_error(
      "filters: [a: NoSuchFilter]",
      ~r/filter :a: NoSuchFilter could not be found/
    )

    assert_compile_error(
      "filters: [a: String]",
      ~r/filter :a: String does not implement Loaf.Filter/
    )

    assert_compile_error(
      "filters: [a: Loaf.Filters.InSet, a: Loaf.Filters.Ilike]",
      ~r/duplicate filter name :a/
    )

    assert_compile_error(
      "filters: [{\"a\", Loaf.Filters.InSet}]",
      ~r/must be `name: Module`/
    )
  end

  test "built-in filters need a :field" do
    assert_compile_error(
      "filters: [status: Loaf.Filters.InSet]",
      ~r/filter :status: requires a :field option/
    )

    assert_compile_error(
      "filters: [d: {Loaf.Filters.DateRange, provider: #{@totals}}]",
      ~r/filter :d: requires a :field option/
    )
  end

  test "a filter's own provider must be a provider, and cannot clash with a declared one" do
    assert_compile_error(
      "filters: [t: {Loaf.Filters.NumericRange, field: :x, provider: String}]",
      ~r/String is not an Attribute Provider/
    )
  end

  describe "a Multigrain" do
    defp compile_multigrain(options) do
      Code.compile_string("""
      defmodule Loaf.ValidationTest.M#{System.unique_integer([:positive])} do
        use Loaf.Multigrain, repo: #{@repo}, #{options}
      end
      """)
    end

    @members "members: [orders: Loaf.Test.OrdersTable, refunds: Loaf.Test.RefundsTable]"

    defp assert_multigrain_error(options, pattern) do
      error = assert_raise CompileError, fn -> compile_multigrain(options) end
      assert error.description =~ pattern, "got: #{error.description}"
    end

    test "a valid one compiles" do
      assert [{_module, _}] =
               compile_multigrain(
                 "#{@members}, attributes: [:status, :placed_on], filters: [:status], sort: [placed_on: :asc]"
               )
    end

    test "every option is required" do
      for missing <- [:members, :attributes, :filters, :sort] do
        options =
          [
            members: @members,
            attributes: "attributes: [:status]",
            filters: "filters: []",
            sort: "sort: [placed_on: :asc]"
          ]
          |> Keyword.delete(missing)
          |> Keyword.values()
          |> Enum.join(", ")

        assert_multigrain_error(options, ~r/requires #{inspect(missing)}/)
      end
    end

    test "every member must have each shared attribute and filter" do
      assert_multigrain_error(
        "#{@members}, attributes: [:status, :customer_name], filters: [], sort: [placed_on: :asc]",
        ~r/member :orders has no attribute :customer_name|member :refunds has no attribute :customer_name/
      )

      assert_multigrain_error(
        "#{@members}, attributes: [:placed_on], filters: [:customer], sort: [placed_on: :asc]",
        ~r/member :refunds has no filter :customer/
      )
    end

    test "the default sort must fit the shared attributes, sortable in every member" do
      assert_multigrain_error(
        "#{@members}, attributes: [:status], filters: [], sort: [status: :asc]",
        ~r/sort :status is not sortable in every member/
      )

      assert_multigrain_error(
        "#{@members}, attributes: [:placed_on], filters: [], sort: [nope: :asc]",
        ~r/sort :nope is not one of the shared attributes/
      )

      assert_multigrain_error(
        "#{@members}, attributes: [:placed_on], filters: [], sort: []",
        ~r/:sort is required/
      )

      assert_multigrain_error(
        "#{@members}, attributes: [:placed_on], filters: [], sort: [placed_on: :up]",
        ~r/a sort entry must be/
      )
    end

    test "details must be selectable attributes of their own member, with their own names" do
      base =
        "#{@members}, attributes: [:status, :placed_on], filters: [], sort: [placed_on: :asc]"

      assert [{_, _}] = compile_multigrain("#{base}, details: [refunds: [:approver]]")

      assert_multigrain_error(
        "#{base}, details: [orders: [:approver]]",
        ~r/member :orders has no attribute :approver/
      )

      assert_multigrain_error(
        "#{base}, details: [orders: [:customer_id]]",
        ~r/detail :customer_id of :orders is not selectable/
      )

      assert_multigrain_error(
        "#{base}, details: [refunds: [:status]]",
        ~r/detail :status of :refunds clashes with a shared attribute/
      )

      assert_multigrain_error(
        "#{base}, details: [refunds: [:approver, :approver]]",
        ~r/detail :approver of :refunds is listed twice/
      )

      assert_multigrain_error(
        "#{base}, details: [nope: [:approver]]",
        ~r/details for :nope, which is not a member/
      )
    end

    test "a sort may use the type attribute" do
      assert [{_, _}] =
               compile_multigrain(
                 "#{@members}, attributes: [:placed_on], filters: [], sort: [type: :asc]"
               )
    end

    test "a member needs a Table whose grain declares a key type" do
      assert_multigrain_error(
        "members: [orders: Loaf.Test.OrdersTable, ordered: Loaf.Test.OrderedOrdersTable], attributes: [:status], filters: [], sort: [type: :asc]",
        ~r/member :ordered: Loaf.Test.OrderedOrdersGrain must declare a `key_type:`/
      )

      assert_multigrain_error(
        "members: [a: Nope], attributes: [], filters: [], sort: [type: :asc]",
        ~r/member :a: Nope could not be found/
      )

      assert_multigrain_error(
        "members: [a: Loaf.Test.OrdersGrain], attributes: [], filters: [], sort: [type: :asc]",
        ~r/is not a Table/
      )
    end

    test "member tags are unique, and shared names may not clash with the type attribute" do
      assert_multigrain_error(
        "members: [a: Loaf.Test.OrdersTable, a: Loaf.Test.RefundsTable], attributes: [], filters: [], sort: [type: :asc]",
        ~r/duplicate member :a/
      )

      assert_multigrain_error(
        "#{@members}, attributes: [:status, :status], filters: [], sort: [type: :asc]",
        ~r/attribute :status is listed twice/
      )

      assert_multigrain_error(
        "#{@members}, attributes: [:status], filters: [:status, :status], sort: [type: :asc]",
        ~r/filter :status is listed twice/
      )

      assert_multigrain_error(
        "#{@members}, attributes: [:status], filters: [], sort: [status: :asc], type_attribute: :status",
        ~r/attribute :status is listed twice or clashes with the type attribute/
      )
    end
  end
end
