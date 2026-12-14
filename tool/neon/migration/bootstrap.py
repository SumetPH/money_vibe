"""Render an atomic, fresh-database bootstrap from the reviewed migrations."""
from pathlib import Path

HERE = Path(__file__).resolve().parent
MIGRATIONS = HERE.parents[2] / "supabase/migrations"
LAST = "20261208120000_portfolio_rpcs_and_trigger_fastpath.sql"
# Storage and password checks remain with the identity provider.
STOP_BEFORE = {
    "20260507101146_init_schema.sql": "-- MIGRATION SCRIPT FROM: create_account_icons_bucket.sql",
    "20260620090000_harden_security_linter_warnings.sql": "-- Public buckets",
    "20261006120000_harden_store_release.sql": "-- 4. SVG",
}


def render():
    files = sorted(MIGRATIONS.glob("*.sql"))
    if files[-1].name != LAST:
        raise RuntimeError("Review new migrations for Neon before bootstrapping")
    parts = [(HERE / "begin.sql").read_text()]
    for path in files:
        if path.name == "20261101000000_add_has_password.sql":
            continue
        sql = path.read_text()
        if path.name in STOP_BEFORE:
            sql = sql[:sql.index(STOP_BEFORE[path.name])]
        sql = sql.replace("auth.users", "mv_private.users")
        sql = sql.replace("authenticated, service_role", "authenticated")
        sql = "\n".join(line for line in sql.splitlines() if " FROM anon;" not in line)
        parts.extend(["-- " + path.name, sql])
    parts.append((HERE / "finish.sql").read_text())
    return "\n".join(parts)


if __name__ == "__main__":
    print(render())
