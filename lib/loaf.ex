defmodule Loaf do
  @moduledoc """
  A standard "table" query pattern for CRUD applications, built by composing
  `Ecto.Query`s.

  A **Table** (`Loaf.Table`) assembles one **Grain** (`Loaf.Grain`)
  into a queryable API. Describe what you want with a `Loaf.Request` and
  run it to get a `Loaf.Page`.

  See the [glossary](GLOSSARY.md), the [spec](docs/spec.md) and the [decision records](docs/adr/0001-postgres-only.md) for the
  vocabulary, design and rationale.
  """
end
