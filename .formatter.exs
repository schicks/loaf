[
  import_deps: [:ecto, :ecto_sql],
  inputs: ["*.{ex,exs}", "{config,lib,scripts,test}/**/*.{ex,exs}", "priv/*/migrations/*.exs"],
  subdirectories: ["priv/*/migrations"]
]
