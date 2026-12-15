-- Local test cluster only. Reproduce managed Neon privileges without auth schema access.
BEGIN;
REVOKE USAGE ON SCHEMA auth FROM authenticated;
SET LOCAL ROLE authenticated;
SET LOCAL test.subject='00000000-0000-4000-8000-000000000001';
DO $$
BEGIN
  ASSERT NOT has_schema_privilege(current_user, 'auth', 'USAGE');
  ASSERT mv_portfolio.session_uid() = current_setting('test.subject')::uuid;
  PERFORM public.execute_stock_buy(
    '{"id":"buy","portfolio_id":"portfolio","holding_id":"h","ticker":"TEST","shares_bought":2,"buy_price_usd":4,"cash_paid_usd":8,"bought_at":"2026-01-01"}',
    '{"id":"h","portfolio_id":"portfolio","ticker":"TEST","shares":2,"price_usd":4,"cost_basis_usd":8}',true,2);
  PERFORM public.batch_update_holding_market_data('portfolio','[{"id":"h","price_usd":5}]',34);
END $$;
SET LOCAL test.subject='00000000-0000-4000-8000-000000000003';
DO $$
BEGIN
  ASSERT NOT EXISTS (SELECT FROM public.portfolio_holdings WHERE id='h');
  PERFORM public.batch_update_holding_market_data('portfolio','[{"id":"h","price_usd":99}]',99);
END $$;
SET LOCAL test.subject='00000000-0000-4000-8000-000000000001';
DO $$
BEGIN
  ASSERT (SELECT price_usd * shares FROM public.portfolio_holdings WHERE id='h') = 10;
  ASSERT (SELECT exchange_rate FROM public.accounts WHERE id='portfolio') = 34;
  PERFORM public.execute_stock_sell(
    '{"id":"sell","portfolio_id":"portfolio","holding_id":"h","ticker":"TEST","shares_sold":2,"sell_price_usd":5,"cash_received_usd":10,"cost_basis_usd":8,"realized_pnl_usd":2,"sold_at":"2026-01-02"}',
    'h',true,0,0,NULL,12);
  ASSERT NOT EXISTS (SELECT FROM public.portfolio_holdings WHERE id='h');
  ASSERT (SELECT cash_balance FROM public.accounts WHERE id='portfolio') = 12;
END $$;
ROLLBACK;
