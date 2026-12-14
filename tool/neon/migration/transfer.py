# /// script
# requires-python = ">=3.10"
# dependencies = ["psycopg[binary]==3.3.10"]
# ///
"""Copy one consistent snapshot to an empty Neon database. Dry run by default."""
import argparse
import hashlib
import os
import sys

import psycopg
from psycopg import sql

# Parent tables precede children. Only application data is copied.
TABLES = (
    "accounts", "categories", "transactions", "portfolio_holdings",
    "budgets", "recurring_transactions", "recurring_occurrences",
    "portfolio_annual_reports", "portfolio_investment_plans",
    "portfolio_allocation_targets", "stock_purchases", "stock_trades",
    "fixed_cash_flow_items", "planned_purchases", "budget_forecast_settings",
    "sync_logs",
)


def columns(db, table):
    return dict(db.execute(
        "SELECT column_name, udt_name FROM information_schema.columns "
        "WHERE table_schema='public' AND table_name=%s ORDER BY column_name",
        (table,),
    ))


def snapshot(db, query, receiver=None):
    digest = hashlib.sha256()
    with db.cursor().copy(query) as stream:
        for block in stream:
            digest.update(block)
            if receiver is not None:
                receiver.write(block)
    return digest.digest()


def transfer(source, target, apply):
    source.execute("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY")
    source.execute("SET LOCAL row_security = off")
    if not target.execute("SELECT to_regclass('mv_private.users')").fetchone()[0]:
        raise ValueError("Run bootstrap on the destination first")
    target.execute("SET LOCAL lock_timeout = '5s'")
    target.execute(sql.SQL("LOCK TABLE {} IN ACCESS EXCLUSIVE MODE").format(
        sql.SQL(",").join(sql.Identifier("public", t) for t in TABLES)
    ))
    if target.execute("SELECT EXISTS (SELECT FROM mv_private.users UNION ALL "
                      "SELECT FROM mv_private.deleted)").fetchone()[0]:
        raise ValueError("Destination has ownership records")
    for table in TABLES:
        name = sql.Identifier("public", table)
        if target.execute(sql.SQL("SELECT EXISTS (SELECT FROM {})").format(name)).fetchone()[0]:
            raise ValueError(f"Destination table {table} is not empty")
        fields = columns(target, table)
        if not fields or fields != columns(source, table):
            raise ValueError(f"Schema mismatch on {table}")
        selection = sql.SQL(",").join(map(sql.Identifier, fields))
        # Use the same ordering across collations. Binary COPY preserves local timestamps.
        export = sql.SQL('COPY (SELECT {0} FROM {1} ORDER BY id::text COLLATE "C") TO STDOUT (FORMAT BINARY)').format(
            selection, name
        )
        if "user_id" in fields:
            owners = sql.SQL("SELECT DISTINCT user_id FROM {}").format(name)
            with target.cursor() as cur:
                cur.executemany("INSERT INTO mv_private.users VALUES (%s) "
                                "ON CONFLICT DO NOTHING", source.execute(owners))
        # Keep FK checks enabled. Suppress sync and balance side effects.
        target.execute(sql.SQL("ALTER TABLE {} DISABLE TRIGGER USER").format(name))
        load = sql.SQL("COPY {} ({}) FROM STDIN (FORMAT BINARY)").format(name, selection)
        with target.cursor().copy(load) as receiver:
            expected = snapshot(source, export, receiver)
        target.execute(sql.SQL("ALTER TABLE {} ENABLE TRIGGER USER").format(name))
        if snapshot(target, export) != expected:
            raise ValueError(f"Verification failed on {table}")
        count = target.execute(sql.SQL("SELECT count(*) FROM {}").format(name)).fetchone()[0]
        print(f"{table}: {count} verified")
    if not apply:
        target.rollback()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apply", action="store_true")
    args = parser.parse_args()
    try:
        with psycopg.connect(service=os.environ["MV_SOURCE"]) as src, \
                psycopg.connect(service=os.environ["MV_TARGET"]) as dst:
            transfer(src, dst, args.apply)
    except psycopg.Error as error:
        # Database error details may include row values.
        sys.exit(f"Transfer failed ({type(error).__name__}, SQLSTATE {error.sqlstate})")
    except (KeyError, ValueError) as error:
        sys.exit(str(error))
    print("Committed" if args.apply else "Dry run rolled back")
