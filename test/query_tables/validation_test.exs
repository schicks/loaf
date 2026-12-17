defmodule QueryTables.ValidationTest do
  @moduledoc "Mistakes in a Table's wiring are compile errors that name the offender."
  use ExUnit.Case, async: true

  @repo "QueryTables.Test.Repo"
  @grain "QueryTables.Test.OrdersGrain"
  @totals "QueryTables.Test.OrderTotals"

  # Compiles a module `name` that `use`s a Table with the given options.
  defp compile_table(options, name \\ "T#{System.unique_integer([:positive])}") do
    Code.compile_string("""
    defmodule QueryTables.ValidationTest.#{name} do
      use QueryTables.Table, grain: #{@grain}, repo: #{@repo}, #{options}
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
               "attributes: [#{@totals}], filters: [s: {QueryTables.Filters.InSet, field: :status}]"
             )

    assert module.grain() == QueryTables.Test.OrdersGrain
  end

  test "errors point at the module" do
    assert_compile_error("attributes: [NoSuchProvider]", ~r/^QueryTables\.ValidationTest\.T\d+: /)
  end

  test "grain and repo are required" do
    assert_raise CompileError, ~r/requires :grain/, fn ->
      Code.compile_string("defmodule NoGrain do use QueryTables.Table, repo: #{@repo} end")
    end

    assert_raise CompileError, ~r/requires :repo/, fn ->
      Code.compile_string("defmodule NoRepo do use QueryTables.Table, grain: #{@grain} end")
    end
  end

  test "the grain must exist and be a Grain" do
    assert_raise CompileError, ~r/Nope.* could not be found; expected a Grain/, fn ->
      Code.compile_string("""
      defmodule BadGrain1 do
        use QueryTables.Table, grain: Nope, repo: #{@repo}
      end
      """)
    end

    assert_raise CompileError,
                 ~r/String is not a Grain.*missing key\/0, base_query\/1, attributes\/0/,
                 fn ->
                   Code.compile_string("""
                   defmodule BadGrain2 do
                     use QueryTables.Table, grain: String, repo: #{@repo}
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
      defmodule QueryTables.ValidationTest.ClashingTotals do
        use QueryTables.AttributeProvider, join_key: :order_id, binding: :order_totals, attributes: [:other]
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
      ~r/filter :a: String does not implement QueryTables.Filter/
    )

    assert_compile_error(
      "filters: [a: QueryTables.Filters.InSet, a: QueryTables.Filters.Ilike]",
      ~r/duplicate filter name :a/
    )

    assert_compile_error(
      "filters: [{\"a\", QueryTables.Filters.InSet}]",
      ~r/must be `name: Module`/
    )
  end

  test "built-in filters need a :field" do
    assert_compile_error(
      "filters: [status: QueryTables.Filters.InSet]",
      ~r/filter :status: requires a :field option/
    )

    assert_compile_error(
      "filters: [d: {QueryTables.Filters.DateRange, provider: #{@totals}}]",
      ~r/filter :d: requires a :field option/
    )
  end

  test "a filter's own provider must be a provider, and cannot clash with a declared one" do
    assert_compile_error(
      "filters: [t: {QueryTables.Filters.NumericRange, field: :x, provider: String}]",
      ~r/String is not an Attribute Provider/
    )
  end
end
