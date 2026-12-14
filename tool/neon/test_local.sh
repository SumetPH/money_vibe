#!/usr/bin/env bash
set -euo pipefail
work=$(mktemp -d /tmp/mv-neon.XXXXXXXX)
trap 'pg_ctl -D "$work/db" -m fast stop >/dev/null 2>&1 || true; rm -rf "$work"' EXIT
initdb -D "$work/db" -A trust --no-locale -E UTF8 >/dev/null
pg_ctl -D "$work/db" -o "-k $work -h ''" -w start -l "$work/server.log"
psql -X -h "$work" -d postgres -f "$(dirname "$0")/test_fixture.sql"
