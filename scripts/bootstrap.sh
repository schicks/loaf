#!/usr/bin/env bash
# Idempotent dev-environment bootstrap: mise, Erlang/Elixir, Hex/Rebar, Postgres, deps.
# Used by `mise run setup` and by the Claude Code cloud environment's setup script.
set -euo pipefail
cd "$(dirname "$0")/.."

export PATH="$HOME/.local/bin:$PATH"
command -v mise >/dev/null || curl -fsSL https://mise.run | sh

grep -q 'mise activate' "$HOME/.bashrc" 2>/dev/null ||
  echo 'eval "$($HOME/.local/bin/mise activate bash)"' >> "$HOME/.bashrc"

mise trust -q .
mise install
mise exec -- mix local.hex --force
mise exec -- mix local.rebar --force

# Installs Postgres if missing and starts it; leave it running for tests.
scripts/postgres.sh start

if [ -f mix.exs ]; then mise exec -- mix deps.get; fi
