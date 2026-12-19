#!/usr/bin/env bash
# Fails if a workflow or composite action uses a third-party action that is not
# pinned to a full commit SHA (or a docker image not pinned to a digest).
# Local actions (`./path`) are exempt. Dependabot keeps the pins current.
set -euo pipefail
cd "$(dirname "$0")/.."

files=$(find .github -type f \( -name '*.yml' -o -name '*.yaml' \) | sort)
[ -n "$files" ] || exit 0

status=0
while IFS= read -r file; do
  while IFS= read -r hit; do
    line=${hit%%:*}
    ref=$(printf '%s' "${hit#*:}" | sed -E 's/^[[:space:]]*-?[[:space:]]*uses:[[:space:]]*//; s/[[:space:]]+#.*$//; s/^["'\'']//; s/["'\'']$//')
    case "$ref" in
      ./*) continue ;;
      docker://*@sha256:[0-9a-f]*) [[ "$ref" =~ @sha256:[0-9a-f]{64}$ ]] && continue ;;
      *) [[ "$ref" =~ @[0-9a-f]{40}$ ]] && continue ;;
    esac
    echo "$file:$line: not pinned to a full commit SHA: $ref" >&2
    status=1
  done < <(grep -nE '^[[:space:]]*-?[[:space:]]*uses:' "$file" || true)
done <<< "$files"

[ "$status" -eq 0 ] && echo "All actions are pinned to commit SHAs."
exit "$status"
