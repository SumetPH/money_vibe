BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL search_path = pg_catalog;

-- Neon grants EXECUTE on auth.uid() but may reserve schema lookup for admins.
-- SQL RETURN binds the function at creation. Execution still uses the caller's
-- session and permissions, including all RLS checks on the portfolio tables.
CREATE SCHEMA mv_portfolio;
REVOKE ALL ON SCHEMA mv_portfolio FROM PUBLIC;
GRANT USAGE ON SCHEMA mv_portfolio TO authenticated;
CREATE FUNCTION mv_portfolio.session_uid() RETURNS uuid
LANGUAGE sql STABLE SECURITY INVOKER
SET search_path = ''
RETURN auth.uid();
REVOKE ALL ON FUNCTION mv_portfolio.session_uid() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION mv_portfolio.session_uid() TO authenticated;

-- Keep deployed signatures, grants, and financial logic intact.
DO $migration$
DECLARE
  target regprocedure;
  definition text;
  original constant text := 'v_user_id uuid := auth.uid();';
BEGIN
  IF NOT has_function_privilege('authenticated','auth.uid()','EXECUTE') THEN
    RAISE EXCEPTION 'Missing EXECUTE on auth.uid()';
  END IF;
  FOREACH target IN ARRAY ARRAY[
    'public.batch_update_holding_market_data(text,jsonb,double precision)'::regprocedure,
    'public.execute_stock_buy(jsonb,jsonb,boolean,double precision)'::regprocedure,
    'public.execute_stock_sell(jsonb,text,boolean,double precision,double precision,double precision,double precision)'::regprocedure
  ] LOOP
    SELECT pg_get_functiondef(oid) INTO STRICT definition
      FROM pg_proc WHERE oid = target AND NOT prosecdef AND proowner = current_user::regrole;
    IF position(original IN definition) = 0 THEN
      RAISE EXCEPTION 'Unexpected UID lookup in %', target;
    END IF;
    EXECUTE replace(definition, original, 'v_user_id uuid := mv_portfolio.session_uid();');
  END LOOP;
END
$migration$;
COMMIT;
