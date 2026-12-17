#!/usr/bin/env bash
# Start/stop a throwaway local Postgres for tests. Installs it via apt if missing.
# Usage: scripts/postgres.sh start|stop|status
set -euo pipefail

PGVERSION="${PGVERSION:-16}"
PGDATA="${PGDATA:-$HOME/.local/share/query-tables/pgdata}"
PGPORT="${PGPORT:-5432}"
BIN="/usr/lib/postgresql/$PGVERSION/bin"

as_pg() { # run as a non-root user, since Postgres refuses to run as root
  if [ "$(id -u)" = 0 ]; then su postgres -s /bin/bash -c "$*"; else bash -c "$*"; fi
}

install_pg() {
  [ -x "$BIN/postgres" ] && return
  local sudo=""; [ "$(id -u)" = 0 ] || sudo="sudo"
  $sudo apt-get update -qq
  $sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "postgresql-$PGVERSION"
  # Stop the packaged default cluster; we manage our own.
  $sudo pg_ctlcluster "$PGVERSION" main stop 2>/dev/null || true
}

case "${1:-}" in
  start)
    install_pg
    if [ "$(id -u)" = 0 ]; then PGDATA=/var/lib/query-tables-pg; mkdir -p "$PGDATA"; chown postgres "$PGDATA"; fi
    if [ ! -f "$PGDATA/PG_VERSION" ]; then
      pwfile=$(mktemp); echo postgres > "$pwfile"; chmod 644 "$pwfile"
      as_pg "$BIN/initdb -D '$PGDATA' -U postgres --auth=md5 --pwfile='$pwfile' >/dev/null"
      rm -f "$pwfile"
    fi
    as_pg "$BIN/pg_ctl -D '$PGDATA' status >/dev/null 2>&1 || $BIN/pg_ctl -D '$PGDATA' -o '-p $PGPORT -k /tmp' -l '$PGDATA/log' -w start >/dev/null"
    echo "postgres $PGVERSION running on port $PGPORT"
    ;;
  stop)
    [ "$(id -u)" = 0 ] && PGDATA=/var/lib/query-tables-pg
    as_pg "$BIN/pg_ctl -D '$PGDATA' stop -m fast" || true
    ;;
  status)
    [ "$(id -u)" = 0 ] && PGDATA=/var/lib/query-tables-pg
    as_pg "$BIN/pg_ctl -D '$PGDATA' status"
    ;;
  *) echo "usage: $0 start|stop|status" >&2; exit 2 ;;
esac
