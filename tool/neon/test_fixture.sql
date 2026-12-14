-- Local PostgreSQL only. Use a fresh disposable cluster.
\set ON_ERROR_STOP on
CREATE ROLE authenticated NOLOGIN;
CREATE SCHEMA auth;
GRANT USAGE ON SCHEMA auth TO authenticated;
CREATE FUNCTION auth.user_id() RETURNS text LANGUAGE sql STABLE
  AS $$ SELECT current_setting('test.subject', true) $$;
\set subject first-test-user
\ir fixture.sql
SET ROLE authenticated;
DO $$
DECLARE
  t text;
  n int;
  total int := 0;
BEGIN
  FOR t IN SELECT tablename FROM pg_tables WHERE schemaname='public' LOOP
    total := total + 1;
    PERFORM set_config('test.subject','first-test-user',true);
    EXECUTE format('SELECT count(*) FROM public.%I', t) INTO n;
    ASSERT n = 100;
    PERFORM set_config('test.subject','other-test-user',true);
    EXECUTE format('SELECT count(*) FROM public.%I WHERE id = 101', t) INTO n;
    ASSERT n = 1;
    EXECUTE format('SELECT count(*) FROM public.%I WHERE id <> 101', t) INTO n;
    ASSERT n = 0;
    ASSERT NOT has_table_privilege('public.' || t, 'INSERT, UPDATE, DELETE');
  END LOOP;
  ASSERT total = 12;
END $$;
