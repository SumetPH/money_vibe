BEGIN;
DO $$
BEGIN
  IF EXISTS (SELECT FROM pg_tables WHERE schemaname = 'public')
     OR to_regprocedure('auth.uid()') IS NULL
     OR to_regclass('auth.users') IS NOT NULL THEN
    RAISE EXCEPTION 'Use an empty Neon Data API database';
  END IF;
END $$;
CREATE SCHEMA mv_private;
REVOKE ALL ON SCHEMA mv_private FROM PUBLIC, authenticated;
CREATE TABLE mv_private.users (id uuid PRIMARY KEY);
CREATE TABLE mv_private.deleted (id uuid PRIMARY KEY);
GRANT USAGE ON SCHEMA public TO authenticated;
