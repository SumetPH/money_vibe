-- Run once with psql on an empty, disposable Neon Data API branch.
\set ON_ERROR_STOP on
BEGIN;
SELECT set_config('benchmark.subject', :'subject', true) IS NOT NULL AS configured;
DO $$
DECLARE
  subject text := current_setting('benchmark.subject');
  dataset text;
  relation text;
BEGIN
  IF btrim(subject) = '' OR subject = 'other-test-user' THEN
    RAISE EXCEPTION 'Expected a test user subject';
  END IF;
  IF EXISTS (SELECT FROM pg_tables WHERE schemaname = 'public') THEN
    RAISE EXCEPTION 'Expected an empty public schema';
  END IF;
  FOREACH dataset IN ARRAY ARRAY[
    'portfolio_investment_plans', 'stock_trades', 'portfolio_annual_reports',
    'planned_purchases', 'fixed_cash_flow_items', 'stock_purchases',
    'recurring_transactions', 'budget_forecast_settings', 'recurring_occurrences',
    'sync_logs', 'portfolio_allocation_targets', 'accounts'
  ] LOOP
    relation := 'mv_probe_' || dataset;
    EXECUTE format('CREATE TABLE public.%I (
      user_id text NOT NULL, id integer NOT NULL, amount numeric(14,2) NOT NULL,
      label text NOT NULL, PRIMARY KEY (user_id, id))', relation);
    EXECUTE format('REVOKE ALL ON public.%I FROM PUBLIC, authenticated', relation);
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', relation);
    EXECUTE format('CREATE POLICY own_rows ON public.%I FOR SELECT TO authenticated
      USING (user_id = (SELECT auth.user_id()))', relation);
    EXECUTE format('GRANT SELECT ON public.%I TO authenticated', relation);
    EXECUTE format('INSERT INTO public.%I
      SELECT $1, i, i * 0.75, $2 FROM generate_series(1,100) i
      UNION ALL SELECT ''other-test-user'', 101, 0, ''hidden''', relation)
      USING subject, dataset;
  END LOOP;
END $$;
GRANT USAGE ON SCHEMA public TO authenticated;
COMMIT;
