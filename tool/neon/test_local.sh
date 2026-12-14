#!/usr/bin/env bash
set -euo pipefail
# Never inherit a remote libpq target when running the disposable cluster.
unset PGHOST PGHOSTADDR PGSERVICE PGSERVICEFILE PGDATABASE PGUSER PGPORT
work=$(mktemp -d /tmp/mv-neon.XXXXXXXX)
trap 'pg_ctl -D "$work/db" -m fast stop >/dev/null 2>&1 || true; rm -rf "$work"' EXIT
initdb -D "$work/db" -A trust --no-locale -E UTF8 >/dev/null
pg_ctl -D "$work/db" -o "-k $work -h ''" -w start -l "$work/server.log"
psql -X -h "$work" -d postgres -f "$(dirname "$0")/test_fixture.sql"

migration="$(dirname "$0")/migration"
export PGHOST="$work" PGDATABASE=postgres
createdb financial
export PGDATABASE=financial
psql -X -v ON_ERROR_STOP=1 <<'SQL'
CREATE SCHEMA auth;
GRANT USAGE ON SCHEMA auth TO authenticated;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE
  AS $$ SELECT current_setting('test.subject', true)::uuid $$;
SQL
python3 "$migration/bootstrap.py" | psql -Xq -v ON_ERROR_STOP=1
psql -X -v ON_ERROR_STOP=1 -f "$migration/test.sql"

createdb destination
psql -X -v ON_ERROR_STOP=1 -d destination <<'SQL'
CREATE SCHEMA auth;
GRANT USAGE ON SCHEMA auth TO authenticated;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE
  AS $$ SELECT current_setting('test.subject', true)::uuid $$;
SQL
python3 "$migration/bootstrap.py" | psql -Xq -v ON_ERROR_STOP=1 -d destination
export PGSERVICEFILE="$work/pg_service.conf" MV_SOURCE=source MV_TARGET=target
printf '[source]\nhost=%s\ndbname=financial\n[target]\nhost=%s\ndbname=destination\n' "$work" "$work" > "$PGSERVICEFILE"
uv run "$migration/transfer.py"
uv run "$migration/transfer.py" --apply
if uv run "$migration/transfer.py" --apply >"$work/repeat.log" 2>&1; then
  echo 'Expected non-empty target rejection' >&2
  exit 1
fi
grep 'Destination has ownership records' "$work/repeat.log"
psql -X -v ON_ERROR_STOP=1 -d destination <<'SQL'
SET ROLE authenticated;
SET test.subject='00000000-0000-4000-8000-000000000001';
DO $$ BEGIN
  ASSERT (SELECT cash_balance FROM public.accounts WHERE id='portfolio') = 10;
  ASSERT (SELECT date_time FROM public.transactions WHERE id='deposit') = '2026-12-14T12:34:56'::timestamp;
END $$;
DELETE FROM public.transactions WHERE id='deposit';
DO $$ BEGIN ASSERT (SELECT cash_balance FROM public.accounts WHERE id='portfolio') = 0; END $$;
SQL

# A standalone deployment uses Neon Auth UUIDs. Model the managed table and
# confirm that deleting one identity cascades without removing another user's data.
psql -X -v ON_ERROR_STOP=1 -d destination <<'SQL'
CREATE SCHEMA neon_auth;
CREATE TABLE neon_auth."user"(id uuid PRIMARY KEY);
INSERT INTO neon_auth."user" SELECT id FROM mv_private.users;
INSERT INTO neon_auth."user" VALUES ('00000000-0000-4000-8000-000000000003');
SQL
psql -X -v ON_ERROR_STOP=1 -d destination -f "$migration/standalone.sql"
psql -X -v ON_ERROR_STOP=1 -d destination <<'SQL'
SET ROLE authenticated;
SET test.subject='00000000-0000-4000-8000-000000000003';
INSERT INTO public.accounts(id, user_id, name, type, start_date, icon, color)
VALUES ('c',auth.uid(),'new user','cash','2026-01-01',1,1);
RESET ROLE;
DELETE FROM neon_auth."user" WHERE id=auth.uid();
DO $$ BEGIN
  ASSERT NOT EXISTS (SELECT FROM public.accounts WHERE id='c');
  ASSERT NOT EXISTS (SELECT FROM public.sync_logs WHERE user_id=auth.uid());
  ASSERT EXISTS (SELECT FROM public.accounts WHERE id='a');
END $$;
SQL
