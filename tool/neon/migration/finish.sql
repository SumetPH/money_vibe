-- Foreign keys and sync triggers use a private ownership registry.
CREATE FUNCTION mv_private.ensure_owner() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  -- Internal trigger writes (e.g. sync_logs) already have a registered owner.
  -- RLS still validates every direct client insert.
  IF EXISTS (SELECT FROM mv_private.users WHERE id = NEW.user_id) THEN
    RETURN NEW;
  END IF;
  IF auth.uid() IS NULL OR NEW.user_id IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'Invalid owner';
  END IF;
  PERFORM pg_advisory_xact_lock_shared(hashtextextended(NEW.user_id::text, 0));
  IF EXISTS (SELECT FROM mv_private.deleted WHERE id = NEW.user_id) THEN
    RAISE EXCEPTION 'Account removed';
  END IF;
  INSERT INTO mv_private.users VALUES (NEW.user_id) ON CONFLICT DO NOTHING;
  RETURN NEW;
END $$;

DO $$
DECLARE item record;
BEGIN
  FOR item IN SELECT tablename, rowsecurity FROM pg_tables WHERE schemaname='public' LOOP
    IF NOT item.rowsecurity THEN RAISE EXCEPTION 'Missing RLS on %', item.tablename; END IF;
    IF item.tablename <> 'portfolio_annual_reports' THEN
      EXECUTE format('CREATE TRIGGER register_owner BEFORE INSERT ON public.%I
        FOR EACH ROW EXECUTE FUNCTION mv_private.ensure_owner()', item.tablename);
    END IF;
  END LOOP;
END $$;

CREATE FUNCTION public.remove_neon_profile() RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE subject uuid := auth.uid();
BEGIN
  IF subject IS NULL THEN RAISE EXCEPTION 'Missing subject'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(subject::text, 0));
  INSERT INTO mv_private.deleted VALUES (subject) ON CONFLICT DO NOTHING;
  DELETE FROM mv_private.users WHERE id = subject;
  RETURN subject;
END $$;
REVOKE ALL ON FUNCTION public.remove_neon_profile() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.remove_neon_profile() TO authenticated;
COMMIT;
