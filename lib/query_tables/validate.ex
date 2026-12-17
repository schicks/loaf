defmodule QueryTables.Validate do
  @moduledoc false
  # Compile-time checks of a Table's wiring, run from `use QueryTables.Table`'s
  # `@after_compile` hook. Everything raises `ArgumentError` with a message naming
  # the offender; the hook turns that into a `CompileError` at the Table's `use`.

  alias QueryTables.{Attributes, Filter}

  # `filters` are the Table's resolved `{name, module, opts}`.
  def table!(grain, providers, filters) do
    grain!(grain)
    Enum.each(providers, &provider!/1)

    # Raises on an attribute name provided twice.
    Attributes.resolve(grain, providers)

    Enum.each(filters, &filter!/1)

    bindings!(providers, filters)
    :ok
  end

  defp grain!(grain) do
    require_behaviour!(
      grain,
      QueryTables.Grain,
      [key: 0, base_query: 1, attributes: 0],
      "a Grain (use QueryTables.Grain)"
    )
  end

  defp provider!(provider) do
    require_behaviour!(
      provider,
      QueryTables.AttributeProvider,
      [join_key: 0, binding: 0, query: 1, attributes: 0],
      "an Attribute Provider (use QueryTables.AttributeProvider)"
    )
  end

  defp require_behaviour!(module, _behaviour, functions, what) do
    case ensure_compiled(module) do
      :ok ->
        missing =
          Enum.reject(functions, fn {name, arity} -> function_exported?(module, name, arity) end)

        if missing != [] do
          raise ArgumentError,
                "#{inspect(module)} is not #{what}: missing " <>
                  Enum.map_join(missing, ", ", fn {name, arity} -> "#{name}/#{arity}" end)
        end

      :unavailable ->
        :ok

      :not_found ->
        raise ArgumentError, "#{inspect(module)} could not be found; expected #{what}"
    end
  end

  # `:unavailable` means the compiler cannot say yet (a dependency cycle between
  # modules being compiled): not an error here, the runtime still checks.
  defp ensure_compiled(module) when is_atom(module) do
    case Code.ensure_compiled(module) do
      {:module, _} -> :ok
      {:error, :unavailable} -> :unavailable
      {:error, _} -> :not_found
    end
  end

  defp ensure_compiled(_other), do: :not_found

  # A filter may reject its own options, e.g. a built-in missing its `:field`.
  defp filter!({name, module, opts}) do
    if ensure_compiled(module) == :ok and function_exported?(module, :validate_opts, 1) do
      case module.validate_opts(opts) do
        :ok -> :ok
        {:error, message} -> raise ArgumentError, "filter #{inspect(name)}: #{message}"
      end
    end

    if ensure_compiled(module) == :ok,
      do: for(provider <- Filter.providers(module, opts), do: provider!(provider))
  end

  # Two different providers cannot share a named binding: they would collide in
  # the query. Includes providers only a filter asks for.
  defp bindings!(providers, filters) do
    all =
      providers ++
        Enum.flat_map(filters, fn {_name, module, opts} -> Filter.providers(module, opts) end)

    all
    |> Enum.uniq()
    |> Enum.group_by(& &1.binding())
    |> Enum.each(fn
      {_binding, [_]} ->
        :ok

      {binding, clashing} ->
        raise ArgumentError,
              "Attribute Providers #{Enum.map_join(clashing, " and ", &inspect/1)} share the " <>
                "binding #{inspect(binding)}; give one a different `binding:`"
    end)
  end
end
