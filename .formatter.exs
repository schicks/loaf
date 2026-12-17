[
  import_deps: [:ecto, :ecto_sql],
  inputs: ["*.{ex,exs}", "{config,lib,test,bench}/**/*.{ex,exs}", "priv/*/migrations/*.exs"],
  subdirectories: ["priv/*/migrations"]
]
