SET ROLE authenticated;
SET test.subject='00000000-0000-4000-8000-000000000001';
INSERT INTO public.accounts(id, user_id, name, type, start_date, icon, color)
VALUES ('a',auth.uid(),'test','cash','2026-01-01',1,1);
DO $$
BEGIN
  ASSERT (SELECT count(*) FROM public.accounts) = 1;
  ASSERT EXISTS (SELECT FROM public.sync_logs WHERE module_name='accounts');
  PERFORM public.batch_update_holding_market_data('a','[]',32);
  ASSERT (SELECT exchange_rate FROM public.accounts) = 32;
END $$;
SET test.subject='00000000-0000-4000-8000-000000000002';
DO $$
BEGIN
  ASSERT NOT EXISTS (SELECT FROM public.accounts);
  ASSERT NOT EXISTS (SELECT FROM public.sync_logs);
END $$;
INSERT INTO public.accounts(id, user_id, name, type, start_date, icon, color)
VALUES ('b',auth.uid(),'test','cash','2026-01-01',1,1);
SELECT public.remove_neon_profile();
SELECT public.remove_neon_profile();
DO $$
BEGIN
  ASSERT NOT EXISTS (SELECT FROM public.accounts);
  ASSERT NOT EXISTS (SELECT FROM public.sync_logs);
  BEGIN
    INSERT INTO public.accounts(id, user_id, name, type, start_date, icon, color)
    VALUES ('b',auth.uid(),'test','cash','2026-01-01',1,1);
    RAISE EXCEPTION 'unexpected insert';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Account removed' THEN RAISE; END IF;
  END;
END $$;
SET test.subject='00000000-0000-4000-8000-000000000001';
DO $$ BEGIN ASSERT (SELECT count(*) FROM public.accounts) = 1; END $$;
INSERT INTO public.accounts(id, user_id, name, type, currency, start_date, icon, color)
VALUES ('portfolio',auth.uid(),'portfolio','portfolio','USD','2026-01-01',1,1);
INSERT INTO public.transactions(id,user_id,type,account_id,to_account_id,amount,to_amount,date_time)
VALUES ('deposit',auth.uid(),'exchange','a','portfolio',350,10,'2026-12-14T12:34:56');
DO $$ BEGIN ASSERT (SELECT cash_balance FROM public.accounts WHERE id='portfolio') = 10; END $$;
