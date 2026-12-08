-- Single-round-trip portfolio RPCs (batch market data, atomic buy/sell)
-- and fast-path short-circuit for non-transfer/non-exchange transaction inserts.

CREATE OR REPLACE FUNCTION public.batch_update_holding_market_data(
    p_portfolio_id text,
    p_holdings jsonb,
    p_exchange_rate double precision DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
    v_user_id uuid := auth.uid();
    v_accounts_ts timestamp with time zone;
    v_portfolio_ts timestamp with time zone;
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'User not authenticated';
    END IF;

    IF p_holdings IS NOT NULL
        AND jsonb_typeof(p_holdings) = 'array'
        AND jsonb_array_length(p_holdings) > 0 THEN
        UPDATE public.portfolio_holdings AS ph
        SET
            price_usd = item.price_usd,
            logo_url = COALESCE(item.logo_url, ph.logo_url),
            peak_profit_pct = item.peak_profit_pct
        FROM jsonb_to_recordset(p_holdings) AS item(
            id text,
            price_usd double precision,
            logo_url text,
            peak_profit_pct double precision
        )
        WHERE ph.id = item.id
          AND ph.portfolio_id = p_portfolio_id
          AND ph.user_id = v_user_id;
    END IF;

    IF p_exchange_rate IS NOT NULL THEN
        UPDATE public.accounts
        SET exchange_rate = p_exchange_rate
        WHERE id = p_portfolio_id
          AND user_id = v_user_id;
    END IF;

    SELECT last_updated_at INTO v_accounts_ts
    FROM public.sync_logs
    WHERE user_id = v_user_id AND module_name = 'accounts';

    SELECT last_updated_at INTO v_portfolio_ts
    FROM public.sync_logs
    WHERE user_id = v_user_id AND module_name = 'portfolio';

    RETURN jsonb_build_object(
        'accounts', v_accounts_ts,
        'portfolio', v_portfolio_ts
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.execute_stock_buy(
    p_purchase jsonb,
    p_holding jsonb,
    p_is_new_holding boolean,
    p_new_cash_balance double precision
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
    v_user_id uuid := auth.uid();
    v_portfolio_id text := p_purchase->>'portfolio_id';
    v_accounts_ts timestamp with time zone;
    v_portfolio_ts timestamp with time zone;
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'User not authenticated';
    END IF;

    UPDATE public.accounts
    SET cash_balance = p_new_cash_balance
    WHERE id = v_portfolio_id
      AND user_id = v_user_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Portfolio account not found';
    END IF;

    INSERT INTO public.stock_purchases (
        id,
        user_id,
        portfolio_id,
        holding_id,
        ticker,
        name,
        logo_url,
        shares_bought,
        buy_price_usd,
        cash_paid_usd,
        gross_cost_usd,
        broker_fee_usd,
        exchange_fee_usd,
        tax_fee_usd,
        bought_at,
        created_at
    ) VALUES (
        p_purchase->>'id',
        v_user_id,
        v_portfolio_id,
        COALESCE(p_purchase->>'holding_id', ''),
        p_purchase->>'ticker',
        COALESCE(p_purchase->>'name', ''),
        COALESCE(p_purchase->>'logo_url', ''),
        (p_purchase->>'shares_bought')::numeric,
        (p_purchase->>'buy_price_usd')::numeric,
        (p_purchase->>'cash_paid_usd')::numeric,
        NULLIF(p_purchase->>'gross_cost_usd', '')::numeric,
        NULLIF(p_purchase->>'broker_fee_usd', '')::numeric,
        NULLIF(p_purchase->>'exchange_fee_usd', '')::numeric,
        NULLIF(p_purchase->>'tax_fee_usd', '')::numeric,
        (p_purchase->>'bought_at')::timestamp without time zone,
        COALESCE(
            NULLIF(p_purchase->>'created_at', '')::timestamp without time zone,
            now()::timestamp without time zone
        )
    );

    IF p_is_new_holding THEN
        INSERT INTO public.portfolio_holdings (
            id,
            user_id,
            portfolio_id,
            ticker,
            name,
            shares,
            price_usd,
            cost_basis_usd,
            logo_url,
            sort_order,
            sell_plan_enabled,
            take_profit_pct,
            trailing_stop_pct,
            stop_loss_pct,
            peak_profit_pct,
            portfolio_group
        ) VALUES (
            p_holding->>'id',
            v_user_id,
            p_holding->>'portfolio_id',
            p_holding->>'ticker',
            COALESCE(p_holding->>'name', ''),
            (p_holding->>'shares')::numeric,
            (p_holding->>'price_usd')::numeric,
            (p_holding->>'cost_basis_usd')::numeric,
            COALESCE(p_holding->>'logo_url', ''),
            COALESCE((p_holding->>'sort_order')::integer, 0),
            COALESCE((p_holding->>'sell_plan_enabled')::boolean, false),
            COALESCE((p_holding->>'take_profit_pct')::numeric, 0),
            COALESCE((p_holding->>'trailing_stop_pct')::numeric, 0),
            COALESCE((p_holding->>'stop_loss_pct')::numeric, 0),
            NULLIF(p_holding->>'peak_profit_pct', '')::numeric,
            COALESCE(p_holding->>'portfolio_group', '')
        );
    ELSE
        UPDATE public.portfolio_holdings
        SET
            ticker = p_holding->>'ticker',
            name = COALESCE(p_holding->>'name', name),
            shares = (p_holding->>'shares')::numeric,
            price_usd = (p_holding->>'price_usd')::numeric,
            cost_basis_usd = (p_holding->>'cost_basis_usd')::numeric,
            logo_url = COALESCE(p_holding->>'logo_url', logo_url),
            sort_order = COALESCE((p_holding->>'sort_order')::integer, sort_order),
            sell_plan_enabled = COALESCE(
                (p_holding->>'sell_plan_enabled')::boolean,
                sell_plan_enabled
            ),
            take_profit_pct = COALESCE(
                (p_holding->>'take_profit_pct')::numeric,
                take_profit_pct
            ),
            trailing_stop_pct = COALESCE(
                (p_holding->>'trailing_stop_pct')::numeric,
                trailing_stop_pct
            ),
            stop_loss_pct = COALESCE(
                (p_holding->>'stop_loss_pct')::numeric,
                stop_loss_pct
            ),
            peak_profit_pct = NULLIF(p_holding->>'peak_profit_pct', '')::numeric,
            portfolio_group = COALESCE(p_holding->>'portfolio_group', portfolio_group)
        WHERE id = p_holding->>'id'
          AND user_id = v_user_id;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'Holding not found';
        END IF;
    END IF;

    SELECT last_updated_at INTO v_accounts_ts
    FROM public.sync_logs
    WHERE user_id = v_user_id AND module_name = 'accounts';

    SELECT last_updated_at INTO v_portfolio_ts
    FROM public.sync_logs
    WHERE user_id = v_user_id AND module_name = 'portfolio';

    RETURN jsonb_build_object(
        'accounts', v_accounts_ts,
        'portfolio', v_portfolio_ts
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.execute_stock_sell(
    p_trade jsonb,
    p_holding_id text,
    p_is_full_sell boolean,
    p_remaining_shares double precision,
    p_remaining_cost_basis_usd double precision,
    p_peak_profit_pct double precision,
    p_new_cash_balance double precision
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
    v_user_id uuid := auth.uid();
    v_portfolio_id text := p_trade->>'portfolio_id';
    v_accounts_ts timestamp with time zone;
    v_portfolio_ts timestamp with time zone;
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'User not authenticated';
    END IF;

    UPDATE public.accounts
    SET cash_balance = p_new_cash_balance
    WHERE id = v_portfolio_id
      AND user_id = v_user_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Portfolio account not found';
    END IF;

    INSERT INTO public.stock_trades (
        id,
        user_id,
        portfolio_id,
        holding_id,
        ticker,
        name,
        logo_url,
        shares_sold,
        sell_price_usd,
        cash_received_usd,
        cost_basis_usd,
        realized_pnl_usd,
        gross_proceeds_usd,
        broker_fee_usd,
        exchange_fee_usd,
        tax_fee_usd,
        cost_method,
        pnl_source,
        settled_at,
        broker_order_ref,
        sold_at,
        created_at
    ) VALUES (
        p_trade->>'id',
        v_user_id,
        v_portfolio_id,
        COALESCE(p_trade->>'holding_id', ''),
        p_trade->>'ticker',
        COALESCE(p_trade->>'name', ''),
        COALESCE(p_trade->>'logo_url', ''),
        (p_trade->>'shares_sold')::numeric,
        (p_trade->>'sell_price_usd')::numeric,
        (p_trade->>'cash_received_usd')::numeric,
        (p_trade->>'cost_basis_usd')::numeric,
        (p_trade->>'realized_pnl_usd')::numeric,
        NULLIF(p_trade->>'gross_proceeds_usd', '')::numeric,
        NULLIF(p_trade->>'broker_fee_usd', '')::numeric,
        NULLIF(p_trade->>'exchange_fee_usd', '')::numeric,
        NULLIF(p_trade->>'tax_fee_usd', '')::numeric,
        COALESCE(p_trade->>'cost_method', 'average'),
        COALESCE(p_trade->>'pnl_source', 'estimated'),
        NULLIF(p_trade->>'settled_at', '')::timestamp without time zone,
        p_trade->>'broker_order_ref',
        (p_trade->>'sold_at')::timestamp without time zone,
        COALESCE(
            NULLIF(p_trade->>'created_at', '')::timestamp without time zone,
            now()::timestamp without time zone
        )
    );

    IF p_is_full_sell THEN
        DELETE FROM public.portfolio_holdings
        WHERE id = p_holding_id
          AND user_id = v_user_id;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'Holding not found';
        END IF;
    ELSE
        UPDATE public.portfolio_holdings
        SET
            shares = p_remaining_shares,
            cost_basis_usd = p_remaining_cost_basis_usd,
            peak_profit_pct = p_peak_profit_pct
        WHERE id = p_holding_id
          AND user_id = v_user_id;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'Holding not found';
        END IF;
    END IF;

    SELECT last_updated_at INTO v_accounts_ts
    FROM public.sync_logs
    WHERE user_id = v_user_id AND module_name = 'accounts';

    SELECT last_updated_at INTO v_portfolio_ts
    FROM public.sync_logs
    WHERE user_id = v_user_id AND module_name = 'portfolio';

    RETURN jsonb_build_object(
        'accounts', v_accounts_ts,
        'portfolio', v_portfolio_ts
    );
END;
$$;

GRANT EXECUTE ON FUNCTION public.batch_update_holding_market_data(
    text, jsonb, double precision
) TO authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.execute_stock_buy(
    jsonb, jsonb, boolean, double precision
) TO authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.execute_stock_sell(
    jsonb, text, boolean, double precision, double precision, double precision, double precision
) TO authenticated, service_role;

-- Short-circuit non-transfer/non-exchange inserts so routine expenses/incomes
-- avoid an unnecessary accounts self-join on every insert.
CREATE OR REPLACE FUNCTION public.sync_transfer_portfolio_cash()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
    is_portfolio_deposit boolean;
    restored_cash_snapshot boolean := false;
BEGIN
    IF TG_OP = 'INSERT' AND NEW.type NOT IN ('transfer', 'exchange') THEN
        NEW.portfolio_cash_applied := false;
        RETURN NEW;
    END IF;

    -- Keep historical deposits manual, even when their details are edited.
    IF TG_OP = 'UPDATE' AND NOT OLD.portfolio_cash_applied
        AND OLD.type IN ('transfer', 'exchange') AND EXISTS (
            SELECT 1 FROM public.accounts AS source
            JOIN public.accounts AS destination ON destination.id = OLD.to_account_id
            WHERE source.id = OLD.account_id
              AND source.user_id = OLD.user_id
              AND destination.user_id = OLD.user_id
              AND source.currency = 'THB'
              AND destination.type = 'portfolio'
              AND destination.currency = 'USD'
        ) THEN
        NEW.portfolio_cash_applied := false;
        RETURN NEW;
    END IF;

    IF TG_OP = 'INSERT' THEN
        restored_cash_snapshot := NEW.portfolio_cash_applied;
    ELSE
        IF OLD.portfolio_cash_applied THEN
            UPDATE public.accounts
            SET cash_balance = cash_balance - OLD.to_amount
            WHERE id = OLD.to_account_id AND user_id = OLD.user_id;
        END IF;
    END IF;

    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;

    IF NEW.type NOT IN ('transfer', 'exchange') THEN
        NEW.portfolio_cash_applied := false;
        RETURN NEW;
    END IF;

    SELECT EXISTS (
        SELECT 1
        FROM public.accounts AS source
        JOIN public.accounts AS destination ON destination.id = NEW.to_account_id
        WHERE source.id = NEW.account_id
          AND source.user_id = NEW.user_id
          AND destination.user_id = NEW.user_id
          AND source.currency = 'THB'
          AND destination.type = 'portfolio'
          AND destination.currency = 'USD'
          AND NEW.type IN ('transfer', 'exchange')
    ) INTO is_portfolio_deposit;

    NEW.portfolio_cash_applied := false;
    IF is_portfolio_deposit THEN
        IF NEW.to_amount IS NULL OR NEW.to_amount <= 0
            OR NEW.to_amount = 'NaN'::numeric THEN
            -- Older backups may not contain a received USD amount.
            IF restored_cash_snapshot THEN
                RETURN NEW;
            END IF;
            RAISE EXCEPTION 'A THB to US portfolio deposit requires a positive USD amount';
        END IF;

        IF NOT restored_cash_snapshot THEN
            UPDATE public.accounts
            SET cash_balance = cash_balance + NEW.to_amount
            WHERE id = NEW.to_account_id AND user_id = NEW.user_id;
        END IF;
        NEW.portfolio_cash_applied := true;
    END IF;

    RETURN NEW;
END;
$$;
