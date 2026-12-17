defmodule QueryTables do
  @moduledoc """
  A standard "table" query pattern for CRUD applications, built by composing
  `Ecto.Query`s.

  A **Table** (`QueryTables.Table`) assembles one **Grain** (`QueryTables.Grain`)
  into a queryable API. Describe what you want with a `QueryTables.Request` and
  run it to get a `QueryTables.Page`.

  See `GLOSSARY.md`, `docs/spec.md` and `docs/adr/` in the repository for the
  vocabulary, design and rationale.
  """
end
