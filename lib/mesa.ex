defmodule Mesa do
  @moduledoc """
  A standard "table" query pattern for CRUD applications, built by composing
  `Ecto.Query`s.

  A **Table** (`Mesa.Table`) assembles one **Grain** (`Mesa.Grain`)
  into a queryable API. Describe what you want with a `Mesa.Request` and
  run it to get a `Mesa.Page`.

  See `GLOSSARY.md`, `docs/spec.md` and `docs/adr/` in the repository for the
  vocabulary, design and rationale.
  """
end
