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

-- 20260507101146_init_schema.sql
-- ============================================
-- MIGRATION SCRIPT FROM: schema.sql
-- ============================================
-- สร้าง tables สำหรับเก็บข้อมูลการเงิน (แยกตาม user)

-- ============================================
-- ACCOUNTS TABLE
-- เก็บข้อมูลบัญชีเงินต่างๆ
-- ============================================
create table if not exists public.accounts (
    id text primary key,
    user_id uuid not null references mv_private.users (id) on delete cascade,
    name text not null,
    type text not null check (
        type in (
            'cash',
            'bankAccount',
            'creditCard',
            'debt',
            'investment',
            'portfolio',
            'thaiPortfolio',
            'asset'
        )
    ),
    initial_balance numeric(15, 2) not null default 0,
    currency text not null default 'THB',
    start_date timestamp without time zone not null,
    icon integer not null,
    color integer not null,
    exclude_from_net_worth integer not null default 0,
    is_hidden integer not null default 0,
    sort_order integer not null default 0,
    cash_balance numeric(15, 2) not null default 0,
    exchange_rate numeric(15, 4) not null default 1,
    auto_update_rate integer not null default 1,
    statement_day integer,
    created_at timestamp without time zone default now(),
    updated_at timestamp without time zone default now()
);

-- Indexes
CREATE INDEX IF NOT EXISTS idx_accounts_user_id ON public.accounts (user_id);

CREATE INDEX IF NOT EXISTS idx_accounts_type ON public.accounts(type);

CREATE INDEX IF NOT EXISTS idx_accounts_sort_order ON public.accounts (sort_order);

-- Enable RLS
ALTER TABLE public.accounts ENABLE ROW LEVEL SECURITY;

-- Policy: Users can only access their own data
CREATE POLICY "Users can only access their own accounts" ON public.accounts FOR ALL USING (auth.uid () = user_id)
WITH
    CHECK (auth.uid () = user_id);

-- ============================================
-- CATEGORIES TABLE
-- เก็บข้อมูลหมวดหมู่รายรับ/รายจ่าย
-- ============================================
CREATE TABLE IF NOT EXISTS public.categories (
    id text primary key,
    user_id uuid not null references mv_private.users (id) on delete cascade,
    name text not null,
    type text not null check (type in ('expense', 'income')),
    icon integer not null,
    color integer not null,
    parent_id text references public.categories (id) on delete set null,
    note text,
    sort_order integer not null default 0,
    created_at timestamp without time zone default now(),
    updated_at timestamp without time zone default now()
);

-- Indexes
CREATE INDEX IF NOT EXISTS idx_categories_user_id ON public.categories (user_id);

CREATE INDEX IF NOT EXISTS idx_categories_type ON public.categories(type);

CREATE INDEX IF NOT EXISTS idx_categories_parent_id ON public.categories (parent_id);

CREATE INDEX IF NOT EXISTS idx_categories_sort_order ON public.categories (sort_order);

-- Enable RLS
ALTER TABLE public.categories ENABLE ROW LEVEL SECURITY;

-- Policy: Users can only access their own data
CREATE POLICY "Users can only access their own categories" ON public.categories FOR ALL USING (auth.uid () = user_id)
WITH
    CHECK (auth.uid () = user_id);

-- ============================================
-- TRANSACTIONS TABLE
-- เก็บข้อมูลธุรกรรมการเงิน
-- ============================================
CREATE TABLE IF NOT EXISTS public.transactions (
    id text primary key,
    user_id uuid not null references mv_private.users (id) on delete cascade,
    type text not null check (
        type in (
            'expense',
            'income',
            'transfer',
            'debtRepay',
            'debtTransfer',
            'increaseBalance',
            'decreaseBalance'
        )
    ),
    amount numeric(15, 2) not null,
    account_id text not null references public.accounts (id) on delete cascade,
    category_id text references public.categories (id) on delete set null,
    to_account_id text references public.accounts (id) on delete set null,
    date_time timestamp without time zone not null,
    note text,
    tags text not null default '',
    created_at timestamp without time zone default now(),
    updated_at timestamp without time zone default now()
);

-- Indexes
CREATE INDEX IF NOT EXISTS idx_transactions_user_id ON public.transactions (user_id);

CREATE INDEX IF NOT EXISTS idx_transactions_account_id ON public.transactions (account_id);

CREATE INDEX IF NOT EXISTS idx_transactions_category_id ON public.transactions (category_id);

CREATE INDEX IF NOT EXISTS idx_transactions_to_account_id ON public.transactions (to_account_id);

CREATE INDEX IF NOT EXISTS idx_transactions_date_time ON public.transactions (date_time desc);

CREATE INDEX IF NOT EXISTS idx_transactions_type ON public.transactions(type);

-- Enable RLS
ALTER TABLE public.transactions ENABLE ROW LEVEL SECURITY;

-- Policy: Users can only access their own data
CREATE POLICY "Users can only access their own transactions" ON public.transactions FOR ALL USING (auth.uid () = user_id)
WITH
    CHECK (auth.uid () = user_id);

-- ============================================
-- PORTFOLIO HOLDINGS TABLE
-- เก็บข้อมูลการถือหุ้นใน portfolio
-- ============================================
CREATE TABLE IF NOT EXISTS public.portfolio_holdings (
    id text primary key,
    user_id uuid not null references mv_private.users (id) on delete cascade,
    portfolio_id text not null references public.accounts (id) on delete cascade,
    ticker text not null,
    name text not null default '',
    shares numeric(18, 7) not null default 0,
    price_usd numeric(15, 4) not null default 0,
    cost_basis_usd numeric(15, 4) not null default 0,
    logo_url text not null default '',
    sort_order integer not null default 0,
    sell_plan_enabled boolean not null default false,
    take_profit_pct numeric(15, 4) not null default 0,
    trailing_stop_pct numeric(15, 4) not null default 0,
    peak_profit_pct numeric(15, 4),
    created_at timestamp without time zone default now(),
    updated_at timestamp without time zone default now()
);

-- Indexes
CREATE INDEX IF NOT EXISTS idx_holdings_user_id ON public.portfolio_holdings (user_id);

CREATE INDEX IF NOT EXISTS idx_holdings_portfolio_id ON public.portfolio_holdings (portfolio_id);

CREATE INDEX IF NOT EXISTS idx_holdings_sort_order ON public.portfolio_holdings (sort_order);

-- Enable RLS
ALTER TABLE public.portfolio_holdings ENABLE ROW LEVEL SECURITY;

-- Policy: Users can only access their own data
CREATE POLICY "Users can only access their own holdings" ON public.portfolio_holdings FOR ALL USING (auth.uid () = user_id)
WITH
    CHECK (auth.uid () = user_id);

-- ============================================
-- BUDGETS TABLE
-- เก็บข้อมูลงบประมาณ
-- ============================================
CREATE TABLE IF NOT EXISTS public.budgets (
    id text primary key,
    user_id uuid not null references mv_private.users (id) on delete cascade,
    name text not null,
    amount numeric(15, 2) not null default 0,
    category_ids text not null default '[]',
    icon integer not null,
    color integer not null,
    sort_order integer not null default 0,
    created_at timestamp without time zone default now(),
    updated_at timestamp without time zone default now()
);

-- Indexes
CREATE INDEX IF NOT EXISTS idx_budgets_user_id ON public.budgets (user_id);

CREATE INDEX IF NOT EXISTS idx_budgets_sort_order ON public.budgets (sort_order);

-- Enable RLS
ALTER TABLE public.budgets ENABLE ROW LEVEL SECURITY;

-- Policy: Users can only access their own data
CREATE POLICY "Users can only access their own budgets" ON public.budgets FOR ALL USING (auth.uid () = user_id)
WITH
    CHECK (auth.uid () = user_id);

-- ============================================
-- RECURRING TRANSACTIONS TABLE
-- เก็บข้อมูลธุรกรรมที่เกิดซ้ำ
-- ============================================
CREATE TABLE IF NOT EXISTS public.recurring_transactions (
    id text primary key,
    user_id uuid not null references mv_private.users (id) on delete cascade,
    name text not null,
    icon integer not null,
    color integer not null,
    start_date timestamp without time zone not null,
    end_date timestamp without time zone,
    day_of_month integer not null default 1,
    transaction_type text not null check (
        transaction_type in (
            'expense',
            'income',
            'transfer',
            'debtRepay',
            'debtTransfer',
            'increaseBalance',
            'decreaseBalance'
        )
    ),
    amount numeric(15, 2) not null default 0,
    account_id text not null references public.accounts (id) on delete cascade,
    to_account_id text references public.accounts (id) on delete set null,
    category_id text references public.categories (id) on delete set null,
    note text,
    sort_order integer not null default 0,
    is_hidden integer not null default 0,
    notification_enabled boolean not null default false,
    notification_hour integer not null default 9,
    notification_minute integer not null default 0,
    created_at timestamp without time zone default now(),
    updated_at timestamp without time zone default now()
);

-- Indexes
CREATE INDEX IF NOT EXISTS idx_recurring_user_id ON public.recurring_transactions (user_id);

CREATE INDEX IF NOT EXISTS idx_recurring_account_id ON public.recurring_transactions (account_id);

CREATE INDEX IF NOT EXISTS idx_recurring_to_account_id ON public.recurring_transactions (to_account_id);

CREATE INDEX IF NOT EXISTS idx_recurring_category_id ON public.recurring_transactions (category_id);

CREATE INDEX IF NOT EXISTS idx_recurring_sort_order ON public.recurring_transactions (sort_order);

-- Enable RLS
ALTER TABLE public.recurring_transactions ENABLE ROW LEVEL SECURITY;

-- Policy: Users can only access their own data
CREATE POLICY "Users can only access their own recurring" ON public.recurring_transactions FOR ALL USING (auth.uid () = user_id)
WITH
    CHECK (auth.uid () = user_id);

-- ============================================
-- RECURRING OCCURRENCES TABLE
-- เก็บข้อมูลการเกิดของธุรกรรมที่ซ้ำ
-- ============================================
CREATE TABLE IF NOT EXISTS public.recurring_occurrences (
    id text primary key,
    user_id uuid not null references mv_private.users (id) on delete cascade,
    recurring_id text not null references public.recurring_transactions (id) on delete cascade,
    due_date timestamp without time zone not null,
    transaction_id text references public.transactions (id) on delete set null,
    status text not null default 'done' check (
        status in ('pending', 'done', 'skipped')
    ),
    created_at timestamp without time zone default now(),
    updated_at timestamp without time zone default now()
);

-- Indexes
CREATE INDEX IF NOT EXISTS idx_occurrences_user_id ON public.recurring_occurrences (user_id);

CREATE INDEX IF NOT EXISTS idx_occurrences_recurring_id ON public.recurring_occurrences (recurring_id);

CREATE INDEX IF NOT EXISTS idx_occurrences_due_date ON public.recurring_occurrences (due_date);

CREATE INDEX IF NOT EXISTS idx_occurrences_transaction_id ON public.recurring_occurrences (transaction_id);

-- Enable RLS
ALTER TABLE public.recurring_occurrences ENABLE ROW LEVEL SECURITY;

-- Policy: Users can only access their own data
CREATE POLICY "Users can only access their own occurrences" ON public.recurring_occurrences FOR ALL USING (auth.uid () = user_id)
WITH
    CHECK (auth.uid () = user_id);

-- ============================================
-- TRIGGERS FOR UPDATED_AT
-- ============================================
CREATE OR REPLACE FUNCTION public.handle_updated_at()
RETURNS trigger AS $$
BEGIN
    new.updated_at = now();
    RETURN new;
END;
$$ LANGUAGE plpgsql;

-- Create triggers for all tables
DROP TRIGGER IF EXISTS handle_accounts_updated_at ON public.accounts;

CREATE TRIGGER handle_accounts_updated_at BEFORE UPDATE ON public.accounts
    FOR EACH ROW EXECUTE FUNCTION public.handle_updated_at();

DROP TRIGGER IF EXISTS handle_categories_updated_at ON public.categories;

CREATE TRIGGER handle_categories_updated_at BEFORE UPDATE ON public.categories
    FOR EACH ROW EXECUTE FUNCTION public.handle_updated_at();

DROP TRIGGER IF EXISTS handle_transactions_updated_at ON public.transactions;

CREATE TRIGGER handle_transactions_updated_at BEFORE UPDATE ON public.transactions
    FOR EACH ROW EXECUTE FUNCTION public.handle_updated_at();

DROP TRIGGER IF EXISTS handle_portfolio_holdings_updated_at ON public.portfolio_holdings;

CREATE TRIGGER handle_portfolio_holdings_updated_at BEFORE UPDATE ON public.portfolio_holdings
    FOR EACH ROW EXECUTE FUNCTION public.handle_updated_at();

DROP TRIGGER IF EXISTS handle_budgets_updated_at ON public.budgets;

CREATE TRIGGER handle_budgets_updated_at BEFORE UPDATE ON public.budgets
    FOR EACH ROW EXECUTE FUNCTION public.handle_updated_at();

DROP TRIGGER IF EXISTS handle_recurring_transactions_updated_at ON public.recurring_transactions;

CREATE TRIGGER handle_recurring_transactions_updated_at BEFORE UPDATE ON public.recurring_transactions
    FOR EACH ROW EXECUTE FUNCTION public.handle_updated_at();

DROP TRIGGER IF EXISTS handle_recurring_occurrences_updated_at ON public.recurring_occurrences;

CREATE TRIGGER handle_recurring_occurrences_updated_at BEFORE UPDATE ON public.recurring_occurrences
    FOR EACH ROW EXECUTE FUNCTION public.handle_updated_at();

-- ============================================
-- FUNCTION: Delete User (สำหรับลบบัญชีผู้ใช้)
-- ============================================
CREATE OR REPLACE FUNCTION public.delete_user()
RETURNS void AS $$
DECLARE
    user_uuid uuid;
BEGIN
    -- ดึง user_id ของผู้ใช้ปัจจุบัน
    user_uuid := auth.uid();

    -- ลบข้อมูลทั้งหมดของผู้ใช้ (RLS จะตรวจสอบว่าเป็นเจ้าของ)
    DELETE FROM public.recurring_occurrences WHERE user_id = user_uuid;
    DELETE FROM public.recurring_transactions WHERE user_id = user_uuid;
    DELETE FROM public.transactions WHERE user_id = user_uuid;
    DELETE FROM public.portfolio_holdings WHERE user_id = user_uuid;
    DELETE FROM public.budgets WHERE user_id = user_uuid;
    DELETE FROM public.categories WHERE user_id = user_uuid;
    DELETE FROM public.accounts WHERE user_id = user_uuid;

    -- ลบ user จาก mv_private.users (ต้องใช้ service role หรือ admin privileges)
    -- หมายเหตุ: การลบ user จาก mv_private.users ต้องทำผ่าน Admin API หรือ Edge Function
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- ============================================
-- FUNCTION: Get User Statistics
-- ============================================
CREATE OR REPLACE FUNCTION public.get_user_stats()
RETURNS TABLE (
    total_accounts bigint,
    total_categories bigint,
    total_transactions bigint,
    total_budgets bigint
) AS $$
BEGIN
    RETURN QUERY
    SELECT
        (SELECT count(*) FROM public.accounts WHERE user_id = auth.uid()),
        (SELECT count(*) FROM public.categories WHERE user_id = auth.uid()),
        (SELECT count(*) FROM public.transactions WHERE user_id = auth.uid()),
        (SELECT count(*) FROM public.budgets WHERE user_id = auth.uid());
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- ============================================
-- MIGRATION SCRIPT FROM: update_types.sql
-- ============================================
-- Migration: Update check constraints for new account and transaction types

-- 1. Update accounts table check constraint (added 'asset')
ALTER TABLE public.accounts DROP CONSTRAINT IF EXISTS accounts_type_check;
ALTER TABLE public.accounts ADD CONSTRAINT accounts_type_check
CHECK (type IN ('cash', 'bankAccount', 'creditCard', 'debt', 'investment', 'portfolio', 'thaiPortfolio', 'asset'));

-- 2. Update transactions table check constraint (added 'debtTransfer')
ALTER TABLE public.transactions DROP CONSTRAINT IF EXISTS transactions_type_check;
ALTER TABLE public.transactions ADD CONSTRAINT transactions_type_check
CHECK (type IN ('expense', 'income', 'transfer', 'debtRepay', 'debtTransfer', 'increaseBalance', 'decreaseBalance'));

-- 3. Update recurring_transactions table check constraint (added 'debtTransfer')
ALTER TABLE public.recurring_transactions DROP CONSTRAINT IF EXISTS recurring_transactions_transaction_type_check;
ALTER TABLE public.recurring_transactions ADD CONSTRAINT recurring_transactions_transaction_type_check
CHECK (transaction_type IN ('expense', 'income', 'transfer', 'debtRepay', 'debtTransfer', 'increaseBalance', 'decreaseBalance'));


-- ============================================
-- MIGRATION SCRIPT FROM: fix_amount_precision.sql
-- ============================================
-- แก้ไขปัญหา precision ของ amount columns
-- เปลี่ยนจาก real เป็น numeric(15,2) เพื่อเก็บทศนิยมครบถ้วน

-- 1. Transactions table
ALTER TABLE transactions
  ALTER COLUMN amount TYPE numeric(15,2);

-- 2. Accounts table
ALTER TABLE accounts
  ALTER COLUMN initial_balance TYPE numeric(15,2),
  ALTER COLUMN cash_balance TYPE numeric(15,2),
  ALTER COLUMN exchange_rate TYPE numeric(15,4); -- อาจต้องการทศนิยม 4 ตำแหน่ง

-- 3. Budgets table
ALTER TABLE budgets
  ALTER COLUMN amount TYPE numeric(15,2);

-- 4. Portfolio holdings
ALTER TABLE portfolio_holdings
  ALTER COLUMN shares TYPE numeric(18,7),
  ALTER COLUMN price_usd TYPE numeric(15,4),
  ALTER COLUMN cost_basis_usd TYPE numeric(15,4);

-- 5. Recurring transactions
ALTER TABLE recurring_transactions
  ALTER COLUMN amount TYPE numeric(15,2);


-- ============================================
-- MIGRATION SCRIPT FROM: add_account_icon_url.sql
-- ============================================
-- ============================================
-- Migration: Add icon_url column to accounts table
-- ============================================

ALTER TABLE public.accounts
ADD COLUMN IF NOT EXISTS icon_url text not null default '';

-- ============================================
-- MIGRATION SCRIPT FROM: add_budget_group_name.sql
-- ============================================
-- Phase 1: Add group_name and budget_type columns to budgets table
-- group_name: allows budgets to be visually grouped (e.g. "ใช้จ่าย", "หนี้สิน", "ออม / ลงทุน")
-- budget_type: "expense" (default) tracks via categories | "savings" shows as plan only

ALTER TABLE budgets ADD COLUMN IF NOT EXISTS group_name TEXT;

ALTER TABLE budgets
ADD COLUMN IF NOT EXISTS budget_type TEXT NOT NULL DEFAULT 'expense';

-- ============================================
-- MIGRATION SCRIPT FROM: add_recurring_notification_fields.sql
-- ============================================
ALTER TABLE public.recurring_transactions
ADD COLUMN IF NOT EXISTS notification_enabled boolean NOT NULL DEFAULT false;

ALTER TABLE public.recurring_transactions
ADD COLUMN IF NOT EXISTS notification_hour integer NOT NULL DEFAULT 9;

ALTER TABLE public.recurring_transactions
ADD COLUMN IF NOT EXISTS notification_minute integer NOT NULL DEFAULT 0;

ALTER TABLE public.recurring_transactions
ADD COLUMN IF NOT EXISTS is_hidden integer NOT NULL DEFAULT 0;


-- ============================================
-- MIGRATION SCRIPT FROM: add_logo_url_to_portfolio_holdings.sql
-- ============================================
ALTER TABLE public.portfolio_holdings
ADD COLUMN IF NOT EXISTS logo_url text NOT NULL DEFAULT '';

ALTER TABLE public.portfolio_holdings
ADD COLUMN IF NOT EXISTS sell_plan_enabled boolean NOT NULL DEFAULT false;

ALTER TABLE public.portfolio_holdings
ADD COLUMN IF NOT EXISTS take_profit_pct numeric(15, 4) NOT NULL DEFAULT 0;

ALTER TABLE public.portfolio_holdings
ADD COLUMN IF NOT EXISTS trailing_stop_pct numeric(15, 4) NOT NULL DEFAULT 0;

ALTER TABLE public.portfolio_holdings
ADD COLUMN IF NOT EXISTS peak_profit_pct numeric(15, 4);


-- ============================================
-- 20260510000000_remove_tags_from_transactions.sql
-- Migration: Remove tags column from transactions table
-- Description: The tags column is no longer needed and will be removed.

ALTER TABLE public.transactions DROP COLUMN IF EXISTS tags;
-- 20260511000000_add_to_amount_to_transactions.sql
-- Migration: Add to_amount column for cross-currency transfers
-- Phase 0 of Multi-Currency (THB + USD) implementation
-- Date: 2026-05-11

-- to_amount stores the received amount in the destination account's currency.
-- NULL means same currency as source (no conversion needed).
-- Example: Transfer 35,000 THB → USD account → amount=35000, to_amount=1000.0
ALTER TABLE transactions
ADD COLUMN IF NOT EXISTS to_amount NUMERIC NULL;

COMMENT ON COLUMN transactions.to_amount IS
  'Amount received in destination account currency for cross-currency transfers. NULL = same currency as source account.';
-- 20260512120000_add_sell_plan_to_portfolio_holdings.sql
ALTER TABLE public.portfolio_holdings
ADD COLUMN IF NOT EXISTS sell_plan_enabled boolean NOT NULL DEFAULT false;

ALTER TABLE public.portfolio_holdings
ADD COLUMN IF NOT EXISTS take_profit_pct numeric(15, 4) NOT NULL DEFAULT 0;

ALTER TABLE public.portfolio_holdings
ADD COLUMN IF NOT EXISTS trailing_stop_pct numeric(15, 4) NOT NULL DEFAULT 0;

ALTER TABLE public.portfolio_holdings
ADD COLUMN IF NOT EXISTS peak_profit_pct numeric(15, 4);
-- 20260514090000_add_portfolio_group_to_portfolio_holdings.sql
-- เพิ่มคอลัมน์ portfolio_group ในตาราง portfolio_holdings
ALTER TABLE portfolio_holdings
ADD COLUMN IF NOT EXISTS portfolio_group TEXT DEFAULT '' NOT NULL;
-- 20260516000000_create_sync_logs.sql
-- Create sync_logs table for modular background sync
CREATE TABLE IF NOT EXISTS public.sync_logs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID REFERENCES mv_private.users NOT NULL,
    module_name TEXT NOT NULL,
    last_updated_at TIMESTAMPTZ DEFAULT now() NOT NULL,
    UNIQUE(user_id, module_name)
);

ALTER TABLE public.sync_logs ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can manage their own sync logs" ON public.sync_logs
    FOR ALL USING (auth.uid() = user_id);
-- 20260604174623_add_stop_loss_to_portfolio_holdings.sql
ALTER TABLE public.portfolio_holdings
ADD COLUMN IF NOT EXISTS stop_loss_pct numeric(15, 4) NOT NULL DEFAULT 0;
-- 20260616103000_increase_portfolio_holding_shares_precision.sql
ALTER TABLE public.portfolio_holdings
  ALTER COLUMN shares TYPE numeric(18,7),
  ALTER COLUMN cost_basis_usd TYPE numeric(15,4);
-- 20260617090000_create_stock_trades.sql
CREATE TABLE IF NOT EXISTS public.stock_trades (
    id text primary key,
    user_id uuid not null references mv_private.users (id) on delete cascade,
    portfolio_id text not null references public.accounts (id) on delete cascade,
    holding_id text not null default '',
    ticker text not null,
    name text not null default '',
    logo_url text not null default '',
    shares_sold numeric(18, 7) not null,
    sell_price_usd numeric(15, 4) not null,
    cash_received_usd numeric(15, 4) not null,
    cost_basis_usd numeric(15, 4) not null,
    realized_pnl_usd numeric(15, 4) not null,
    sold_at timestamp without time zone not null,
    created_at timestamp without time zone default now()
);

ALTER TABLE public.stock_trades
ADD COLUMN IF NOT EXISTS logo_url text NOT NULL DEFAULT '';

CREATE INDEX IF NOT EXISTS idx_stock_trades_user_id
ON public.stock_trades (user_id);

CREATE INDEX IF NOT EXISTS idx_stock_trades_portfolio_id
ON public.stock_trades (portfolio_id);

CREATE INDEX IF NOT EXISTS idx_stock_trades_sold_at
ON public.stock_trades (sold_at desc);

ALTER TABLE public.stock_trades ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can only access their own stock trades"
ON public.stock_trades
FOR ALL
USING (auth.uid() = user_id)
WITH CHECK (auth.uid() = user_id);
-- 20260617160000_add_stock_trade_tax_fields.sql
ALTER TABLE public.stock_trades
ADD COLUMN IF NOT EXISTS gross_proceeds_usd numeric(15, 4),
ADD COLUMN IF NOT EXISTS broker_fee_usd numeric(15, 4),
ADD COLUMN IF NOT EXISTS exchange_fee_usd numeric(15, 4),
ADD COLUMN IF NOT EXISTS tax_fee_usd numeric(15, 4),
ADD COLUMN IF NOT EXISTS cost_method text NOT NULL DEFAULT 'average',
ADD COLUMN IF NOT EXISTS pnl_source text NOT NULL DEFAULT 'estimated',
ADD COLUMN IF NOT EXISTS settled_at timestamp without time zone,
ADD COLUMN IF NOT EXISTS broker_order_ref text;
-- 20260617183610_create_portfolio_annual_reports.sql
CREATE TABLE public.portfolio_annual_reports (
    id TEXT PRIMARY KEY,
    portfolio_id TEXT NOT NULL REFERENCES public.accounts(id) ON DELETE CASCADE,
    year INTEGER NOT NULL,
    inflow_usd NUMERIC NOT NULL DEFAULT 0.0 CHECK (inflow_usd >= 0),
    note TEXT,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL,

    -- Ensure only one report per portfolio per year
    UNIQUE(portfolio_id, year)
);

-- Enable RLS
ALTER TABLE public.portfolio_annual_reports ENABLE ROW LEVEL SECURITY;

-- Policies
CREATE POLICY "Users can view their own portfolio_annual_reports"
    ON public.portfolio_annual_reports FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM public.accounts a
            WHERE a.id = portfolio_annual_reports.portfolio_id
            AND a.user_id = auth.uid()
        )
    );

CREATE POLICY "Users can insert their own portfolio_annual_reports"
    ON public.portfolio_annual_reports FOR INSERT
    WITH CHECK (
        EXISTS (
            SELECT 1 FROM public.accounts a
            WHERE a.id = portfolio_annual_reports.portfolio_id
            AND a.user_id = auth.uid()
        )
    );

CREATE POLICY "Users can update their own portfolio_annual_reports"
    ON public.portfolio_annual_reports FOR UPDATE
    USING (
        EXISTS (
            SELECT 1 FROM public.accounts a
            WHERE a.id = portfolio_annual_reports.portfolio_id
            AND a.user_id = auth.uid()
        )
    )
    WITH CHECK (
        EXISTS (
            SELECT 1 FROM public.accounts a
            WHERE a.id = portfolio_annual_reports.portfolio_id
            AND a.user_id = auth.uid()
        )
    );

CREATE POLICY "Users can delete their own portfolio_annual_reports"
    ON public.portfolio_annual_reports FOR DELETE
    USING (
        EXISTS (
            SELECT 1 FROM public.accounts a
            WHERE a.id = portfolio_annual_reports.portfolio_id
            AND a.user_id = auth.uid()
        )
    );
-- 20260618120000_add_dividend_fields_to_portfolio_annual_reports.sql
ALTER TABLE public.portfolio_annual_reports
ADD COLUMN IF NOT EXISTS dividend_gross_usd NUMERIC NOT NULL DEFAULT 0.0 CHECK (dividend_gross_usd >= 0),
ADD COLUMN IF NOT EXISTS dividend_tax_withheld_usd NUMERIC NOT NULL DEFAULT 0.0 CHECK (dividend_tax_withheld_usd >= 0),
ADD COLUMN IF NOT EXISTS dividend_net_usd NUMERIC NOT NULL DEFAULT 0.0 CHECK (dividend_net_usd >= 0),
ADD COLUMN IF NOT EXISTS remitted_usd NUMERIC NOT NULL DEFAULT 0.0 CHECK (remitted_usd >= 0),
ADD COLUMN IF NOT EXISTS remitted_thb NUMERIC NOT NULL DEFAULT 0.0 CHECK (remitted_thb >= 0),
ADD COLUMN IF NOT EXISTS inflow_thb NUMERIC NOT NULL DEFAULT 0.0 CHECK (inflow_thb >= 0);
-- 20260620090000_harden_security_linter_warnings.sql

-- Make function name resolution deterministic.
ALTER FUNCTION public.handle_updated_at()
SET search_path = '';

ALTER FUNCTION public.delete_user()
SET search_path = '';

ALTER FUNCTION public.get_user_stats()
SET search_path = '';

-- These RPCs only operate on the current user's rows via RLS-safe predicates,
-- so they do not need SECURITY DEFINER privileges.
ALTER FUNCTION public.delete_user()
SECURITY INVOKER;

ALTER FUNCTION public.get_user_stats()
SECURITY INVOKER;

REVOKE EXECUTE ON FUNCTION public.delete_user() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.delete_user() TO authenticated;

REVOKE EXECUTE ON FUNCTION public.get_user_stats() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_user_stats() TO authenticated;

-- 20260704120000_add_thai_portfolio_account_type.sql
ALTER TABLE public.accounts DROP CONSTRAINT IF EXISTS accounts_type_check;

ALTER TABLE public.accounts
ADD CONSTRAINT accounts_type_check CHECK (
    type IN (
        'cash',
        'bankAccount',
        'creditCard',
        'debt',
        'investment',
        'portfolio',
        'thaiPortfolio',
        'asset'
    )
);
-- 20260707120000_create_portfolio_investment_plans.sql
-- Investment plan state for portfolio accounts.
-- IDs match the app's existing text-based model IDs.

CREATE TABLE IF NOT EXISTS public.portfolio_investment_plans (
    id text primary key,
    user_id uuid not null references mv_private.users (id) on delete cascade,
    portfolio_id text not null references public.accounts (id) on delete cascade,
    dca_month text not null,
    dca_completed boolean not null default false,
    created_at timestamp without time zone default now(),
    updated_at timestamp without time zone default now(),
    CONSTRAINT portfolio_investment_plans_dca_month_check
        CHECK (dca_month ~ '^[0-9]{4}-[0-9]{2}$'),
    CONSTRAINT portfolio_investment_plans_unique_month
        UNIQUE (user_id, portfolio_id, dca_month)
);

CREATE INDEX IF NOT EXISTS idx_portfolio_investment_plans_user_id
    ON public.portfolio_investment_plans (user_id);

CREATE INDEX IF NOT EXISTS idx_portfolio_investment_plans_portfolio_id
    ON public.portfolio_investment_plans (portfolio_id);

ALTER TABLE public.portfolio_investment_plans ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can only access their own investment plans"
    ON public.portfolio_investment_plans;

CREATE POLICY "Users can only access their own investment plans"
    ON public.portfolio_investment_plans
    FOR ALL
    USING (auth.uid() = user_id)
    WITH CHECK (auth.uid() = user_id);

DROP TRIGGER IF EXISTS handle_portfolio_investment_plans_updated_at
    ON public.portfolio_investment_plans;

CREATE TRIGGER handle_portfolio_investment_plans_updated_at
    BEFORE UPDATE ON public.portfolio_investment_plans
    FOR EACH ROW EXECUTE FUNCTION public.handle_updated_at();

CREATE TABLE IF NOT EXISTS public.portfolio_allocation_targets (
    id text primary key,
    user_id uuid not null references mv_private.users (id) on delete cascade,
    portfolio_id text not null references public.accounts (id) on delete cascade,
    holding_id text references public.portfolio_holdings (id) on delete set null,
    ticker text not null,
    target_percent numeric(15, 4) not null default 0,
    is_enabled boolean not null default true,
    sort_order integer not null default 0,
    created_at timestamp without time zone default now(),
    updated_at timestamp without time zone default now(),
    CONSTRAINT portfolio_allocation_targets_percent_check
        CHECK (target_percent >= 0),
    CONSTRAINT portfolio_allocation_targets_unique_ticker
        UNIQUE (user_id, portfolio_id, ticker)
);

CREATE INDEX IF NOT EXISTS idx_portfolio_allocation_targets_user_id
    ON public.portfolio_allocation_targets (user_id);

CREATE INDEX IF NOT EXISTS idx_portfolio_allocation_targets_portfolio_id
    ON public.portfolio_allocation_targets (portfolio_id);

CREATE INDEX IF NOT EXISTS idx_portfolio_allocation_targets_holding_id
    ON public.portfolio_allocation_targets (holding_id);

CREATE INDEX IF NOT EXISTS idx_portfolio_allocation_targets_sort_order
    ON public.portfolio_allocation_targets (sort_order);

ALTER TABLE public.portfolio_allocation_targets ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can only access their allocation targets"
    ON public.portfolio_allocation_targets;

CREATE POLICY "Users can only access their allocation targets"
    ON public.portfolio_allocation_targets
    FOR ALL
    USING (auth.uid() = user_id)
    WITH CHECK (auth.uid() = user_id);

DROP TRIGGER IF EXISTS handle_portfolio_allocation_targets_updated_at
    ON public.portfolio_allocation_targets;

CREATE TRIGGER handle_portfolio_allocation_targets_updated_at
    BEFORE UPDATE ON public.portfolio_allocation_targets
    FOR EACH ROW EXECUTE FUNCTION public.handle_updated_at();
-- 20260714100000_create_stock_purchases.sql
CREATE TABLE IF NOT EXISTS public.stock_purchases (
    id text PRIMARY KEY,
    user_id uuid NOT NULL REFERENCES mv_private.users (id) ON DELETE CASCADE,
    portfolio_id text NOT NULL REFERENCES public.accounts (id) ON DELETE CASCADE,
    holding_id text NOT NULL DEFAULT '',
    ticker text NOT NULL,
    name text NOT NULL DEFAULT '',
    logo_url text NOT NULL DEFAULT '',
    shares_bought numeric(18, 7) NOT NULL,
    buy_price_usd numeric(15, 4) NOT NULL,
    cash_paid_usd numeric(15, 4) NOT NULL,
    gross_cost_usd numeric(15, 4),
    broker_fee_usd numeric(15, 4),
    exchange_fee_usd numeric(15, 4),
    tax_fee_usd numeric(15, 4),
    bought_at timestamp without time zone NOT NULL,
    created_at timestamp without time zone NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_stock_purchases_user_id ON public.stock_purchases (user_id);
CREATE INDEX IF NOT EXISTS idx_stock_purchases_bought_at ON public.stock_purchases (bought_at DESC);

ALTER TABLE public.stock_purchases ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can only access their own stock purchases"
ON public.stock_purchases FOR ALL
USING (auth.uid() = user_id)
WITH CHECK (auth.uid() = user_id);
-- 20260823120000_add_is_hidden_to_budgets.sql
ALTER TABLE public.budgets
ADD COLUMN IF NOT EXISTS is_hidden integer NOT NULL DEFAULT 0;
-- 20260923000000_harden_background_sync.sql
-- Keep sync metadata canonical and update it in the same transaction as data.

INSERT INTO public.sync_logs (user_id, module_name, last_updated_at)
SELECT user_id, 'portfolio', max(last_updated_at)
FROM public.sync_logs
WHERE module_name IN ('portfolio', 'portfolio_annual_reports')
GROUP BY user_id
ON CONFLICT (user_id, module_name) DO UPDATE
SET last_updated_at = greatest(
    public.sync_logs.last_updated_at,
    excluded.last_updated_at
);

DELETE FROM public.sync_logs
WHERE module_name NOT IN (
    'accounts',
    'portfolio',
    'categories',
    'transactions',
    'budgets',
    'recurring'
);

ALTER TABLE public.sync_logs
    DROP CONSTRAINT IF EXISTS sync_logs_module_name_check;

ALTER TABLE public.sync_logs
    ADD CONSTRAINT sync_logs_module_name_check CHECK (
        module_name IN (
            'accounts',
            'portfolio',
            'categories',
            'transactions',
            'budgets',
            'recurring'
        )
    );

DROP POLICY IF EXISTS "Users can manage their own sync logs"
    ON public.sync_logs;
DROP POLICY IF EXISTS "Users can read their own sync logs"
    ON public.sync_logs;
CREATE POLICY "Users can read their own sync logs"
    ON public.sync_logs
    FOR SELECT
    USING (auth.uid() = user_id);

CREATE OR REPLACE FUNCTION public.touch_sync_log()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    affected_user_id uuid;
BEGIN
    IF TG_OP = 'DELETE' THEN
        affected_user_id := OLD.user_id;
    ELSE
        affected_user_id := NEW.user_id;
    END IF;

    INSERT INTO public.sync_logs (user_id, module_name, last_updated_at)
    VALUES (affected_user_id, TG_ARGV[0], clock_timestamp())
    ON CONFLICT (user_id, module_name) DO UPDATE
    SET last_updated_at = greatest(
        public.sync_logs.last_updated_at,
        excluded.last_updated_at
    );

    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;
    RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.touch_portfolio_report_sync_log()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    affected_portfolio_id text;
    affected_user_id uuid;
BEGIN
    IF TG_OP = 'DELETE' THEN
        affected_portfolio_id := OLD.portfolio_id;
    ELSE
        affected_portfolio_id := NEW.portfolio_id;
    END IF;

    SELECT user_id INTO affected_user_id
    FROM public.accounts
    WHERE id = affected_portfolio_id;

    IF affected_user_id IS NULL THEN
        affected_user_id := auth.uid();
    END IF;

    IF affected_user_id IS NOT NULL THEN
        INSERT INTO public.sync_logs (user_id, module_name, last_updated_at)
        VALUES (affected_user_id, 'portfolio', clock_timestamp())
        ON CONFLICT (user_id, module_name) DO UPDATE
        SET last_updated_at = greatest(
            public.sync_logs.last_updated_at,
            excluded.last_updated_at
        );
    END IF;

    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS sync_accounts ON public.accounts;
CREATE TRIGGER sync_accounts
AFTER INSERT OR UPDATE OR DELETE ON public.accounts
FOR EACH ROW EXECUTE FUNCTION public.touch_sync_log('accounts');

DROP TRIGGER IF EXISTS sync_categories ON public.categories;
CREATE TRIGGER sync_categories
AFTER INSERT OR UPDATE OR DELETE ON public.categories
FOR EACH ROW EXECUTE FUNCTION public.touch_sync_log('categories');

DROP TRIGGER IF EXISTS sync_transactions ON public.transactions;
CREATE TRIGGER sync_transactions
AFTER INSERT OR UPDATE OR DELETE ON public.transactions
FOR EACH ROW EXECUTE FUNCTION public.touch_sync_log('transactions');

DROP TRIGGER IF EXISTS sync_budgets ON public.budgets;
CREATE TRIGGER sync_budgets
AFTER INSERT OR UPDATE OR DELETE ON public.budgets
FOR EACH ROW EXECUTE FUNCTION public.touch_sync_log('budgets');

DROP TRIGGER IF EXISTS sync_recurring_transactions
    ON public.recurring_transactions;
CREATE TRIGGER sync_recurring_transactions
AFTER INSERT OR UPDATE OR DELETE ON public.recurring_transactions
FOR EACH ROW EXECUTE FUNCTION public.touch_sync_log('recurring');

DROP TRIGGER IF EXISTS sync_recurring_occurrences
    ON public.recurring_occurrences;
CREATE TRIGGER sync_recurring_occurrences
AFTER INSERT OR UPDATE OR DELETE ON public.recurring_occurrences
FOR EACH ROW EXECUTE FUNCTION public.touch_sync_log('recurring');

DROP TRIGGER IF EXISTS sync_portfolio_holdings ON public.portfolio_holdings;
CREATE TRIGGER sync_portfolio_holdings
AFTER INSERT OR UPDATE OR DELETE ON public.portfolio_holdings
FOR EACH ROW EXECUTE FUNCTION public.touch_sync_log('portfolio');

DROP TRIGGER IF EXISTS sync_stock_trades ON public.stock_trades;
CREATE TRIGGER sync_stock_trades
AFTER INSERT OR UPDATE OR DELETE ON public.stock_trades
FOR EACH ROW EXECUTE FUNCTION public.touch_sync_log('portfolio');

DROP TRIGGER IF EXISTS sync_stock_purchases ON public.stock_purchases;
CREATE TRIGGER sync_stock_purchases
AFTER INSERT OR UPDATE OR DELETE ON public.stock_purchases
FOR EACH ROW EXECUTE FUNCTION public.touch_sync_log('portfolio');

DROP TRIGGER IF EXISTS sync_portfolio_investment_plans
    ON public.portfolio_investment_plans;
CREATE TRIGGER sync_portfolio_investment_plans
AFTER INSERT OR UPDATE OR DELETE ON public.portfolio_investment_plans
FOR EACH ROW EXECUTE FUNCTION public.touch_sync_log('portfolio');

DROP TRIGGER IF EXISTS sync_portfolio_allocation_targets
    ON public.portfolio_allocation_targets;
CREATE TRIGGER sync_portfolio_allocation_targets
AFTER INSERT OR UPDATE OR DELETE ON public.portfolio_allocation_targets
FOR EACH ROW EXECUTE FUNCTION public.touch_sync_log('portfolio');

DROP TRIGGER IF EXISTS sync_portfolio_annual_reports
    ON public.portfolio_annual_reports;
CREATE TRIGGER sync_portfolio_annual_reports
BEFORE INSERT OR UPDATE OR DELETE ON public.portfolio_annual_reports
FOR EACH ROW EXECUTE FUNCTION public.touch_portfolio_report_sync_log();
-- 20260927120000_create_cash_flow_forecast.sql
-- Cash-flow forecast: per-card payment due day, liquid-account exclusion,
-- fixed cash-flow items (monthly or one-time) and their monthly paid marks.

ALTER TABLE public.accounts
    ADD COLUMN IF NOT EXISTS payment_due_day integer,
    ADD COLUMN IF NOT EXISTS is_excluded_from_cash_forecast boolean
        NOT NULL DEFAULT false;

ALTER TABLE public.accounts
    DROP CONSTRAINT IF EXISTS accounts_payment_due_day_check;

ALTER TABLE public.accounts
    ADD CONSTRAINT accounts_payment_due_day_check
        CHECK (payment_due_day IS NULL OR payment_due_day BETWEEN 1 AND 31);

-- Items are monthly (day_of_month) or one-time (one_time_on), exactly one set.
-- one_time_on is deliberately not named *_date: the app's row normalizer
-- replaces null *_date values with the current time.
-- The forecast anchor day is a local app setting, not stored here.
CREATE TABLE IF NOT EXISTS public.fixed_cash_flow_items (
    id text primary key,
    user_id uuid not null references mv_private.users (id) on delete cascade,
    name text not null,
    amount numeric(15, 2) not null,
    day_of_month integer,
    one_time_on date,
    direction text not null,
    sort_order integer not null default 0,
    created_at timestamp without time zone default now(),
    updated_at timestamp without time zone default now(),
    CONSTRAINT fixed_cash_flow_items_amount_check CHECK (amount > 0),
    CONSTRAINT fixed_cash_flow_items_day_check
        CHECK (day_of_month IS NULL OR day_of_month BETWEEN 1 AND 31),
    CONSTRAINT fixed_cash_flow_items_schedule_check
        CHECK ((day_of_month IS NULL) <> (one_time_on IS NULL)),
    CONSTRAINT fixed_cash_flow_items_direction_check
        CHECK (direction IN ('incoming', 'outgoing'))
);

CREATE INDEX IF NOT EXISTS idx_fixed_cash_flow_items_user_id
    ON public.fixed_cash_flow_items (user_id);

ALTER TABLE public.fixed_cash_flow_items ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can only access their own fixed cash-flow items"
    ON public.fixed_cash_flow_items;

CREATE POLICY "Users can only access their own fixed cash-flow items"
    ON public.fixed_cash_flow_items
    FOR ALL
    USING (auth.uid() = user_id)
    WITH CHECK (auth.uid() = user_id);

DROP TRIGGER IF EXISTS handle_fixed_cash_flow_items_updated_at
    ON public.fixed_cash_flow_items;

CREATE TRIGGER handle_fixed_cash_flow_items_updated_at
    BEFORE UPDATE ON public.fixed_cash_flow_items
    FOR EACH ROW EXECUTE FUNCTION public.handle_updated_at();

CREATE TABLE IF NOT EXISTS public.fixed_cash_flow_paid_marks (
    id text primary key,
    user_id uuid not null references mv_private.users (id) on delete cascade,
    item_id text not null
        references public.fixed_cash_flow_items (id) on delete cascade,
    month text not null,
    created_at timestamp without time zone default now(),
    CONSTRAINT fixed_cash_flow_paid_marks_month_check
        CHECK (month ~ '^[0-9]{4}-[0-9]{2}$'),
    CONSTRAINT fixed_cash_flow_paid_marks_unique_month
        UNIQUE (item_id, month)
);

CREATE INDEX IF NOT EXISTS idx_fixed_cash_flow_paid_marks_user_id
    ON public.fixed_cash_flow_paid_marks (user_id);

ALTER TABLE public.fixed_cash_flow_paid_marks ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can only access their own fixed cash-flow paid marks"
    ON public.fixed_cash_flow_paid_marks;

CREATE POLICY "Users can only access their own fixed cash-flow paid marks"
    ON public.fixed_cash_flow_paid_marks
    FOR ALL
    USING (auth.uid() = user_id)
    WITH CHECK (auth.uid() = user_id);

-- Background sync: register the cash_flow module.
ALTER TABLE public.sync_logs
    DROP CONSTRAINT IF EXISTS sync_logs_module_name_check;

ALTER TABLE public.sync_logs
    ADD CONSTRAINT sync_logs_module_name_check CHECK (
        module_name IN (
            'accounts',
            'portfolio',
            'categories',
            'transactions',
            'budgets',
            'recurring',
            'cash_flow'
        )
    );

DROP TRIGGER IF EXISTS sync_fixed_cash_flow_items
    ON public.fixed_cash_flow_items;
CREATE TRIGGER sync_fixed_cash_flow_items
AFTER INSERT OR UPDATE OR DELETE ON public.fixed_cash_flow_items
FOR EACH ROW EXECUTE FUNCTION public.touch_sync_log('cash_flow');

DROP TRIGGER IF EXISTS sync_fixed_cash_flow_paid_marks
    ON public.fixed_cash_flow_paid_marks;
CREATE TRIGGER sync_fixed_cash_flow_paid_marks
AFTER INSERT OR UPDATE OR DELETE ON public.fixed_cash_flow_paid_marks
FOR EACH ROW EXECUTE FUNCTION public.touch_sync_log('cash_flow');
-- 20260927180000_create_planned_purchases.sql
-- Cash-flow forecast: planned purchases the user can toggle on/off to see
-- how buying them would affect the next forecast window.

CREATE TABLE IF NOT EXISTS public.planned_purchases (
    id text primary key,
    user_id uuid not null references mv_private.users (id) on delete cascade,
    name text not null,
    amount numeric(15, 2) not null,
    is_included boolean not null default true,
    sort_order integer not null default 0,
    created_at timestamp without time zone default now(),
    updated_at timestamp without time zone default now(),
    CONSTRAINT planned_purchases_amount_check CHECK (amount > 0)
);

CREATE INDEX IF NOT EXISTS idx_planned_purchases_user_id
    ON public.planned_purchases (user_id);

ALTER TABLE public.planned_purchases ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can only access their own planned purchases"
    ON public.planned_purchases;

CREATE POLICY "Users can only access their own planned purchases"
    ON public.planned_purchases
    FOR ALL
    USING (auth.uid() = user_id)
    WITH CHECK (auth.uid() = user_id);

DROP TRIGGER IF EXISTS handle_planned_purchases_updated_at
    ON public.planned_purchases;

CREATE TRIGGER handle_planned_purchases_updated_at
    BEFORE UPDATE ON public.planned_purchases
    FOR EACH ROW EXECUTE FUNCTION public.handle_updated_at();

-- Background sync: planned purchases belong to the cash_flow module.
DROP TRIGGER IF EXISTS sync_planned_purchases ON public.planned_purchases;
CREATE TRIGGER sync_planned_purchases
AFTER INSERT OR UPDATE OR DELETE ON public.planned_purchases
FOR EACH ROW EXECUTE FUNCTION public.touch_sync_log('cash_flow');
-- 20260928090000_add_cash_forecast_exclusion_to_budgets.sql
-- Cash-flow forecast: let the user leave individual budgets (expense or
-- savings) out of the next-period forecast, like liquid accounts.
ALTER TABLE public.budgets
    ADD COLUMN IF NOT EXISTS is_excluded_from_cash_forecast boolean
        NOT NULL DEFAULT false;
-- 20261001090000_add_current_period_planned_purchase_selection.sql
-- Keep existing next-period selections; current-period selection starts off.
ALTER TABLE public.planned_purchases
    ADD COLUMN IF NOT EXISTS is_included_current boolean NOT NULL DEFAULT false;
-- 20261001120000_add_next_period_budget_forecast_exclusion.sql
-- Cash-flow forecast: separate budget selections for the current and next
-- windows. Existing column stays the current-window selection; the next-window
-- selection starts from the same value to keep current behaviour.
ALTER TABLE public.budgets
    ADD COLUMN IF NOT EXISTS is_excluded_from_next_cash_forecast boolean
        NOT NULL DEFAULT false;

UPDATE public.budgets
SET is_excluded_from_next_cash_forecast = is_excluded_from_cash_forecast;
-- 20261002090000_create_budget_forecast_settings.sql
-- Cash-flow forecast: per-window budget settings keyed by the window's clear
-- day, so a selection follows its window when the forecast rolls over.
-- is_excluded null follows the budget's default (hidden budgets are left out,
-- visible ones counted). amount is a what-if amount used only by the forecast
-- (null = the budget's real amount). Replaces the relative current/next
-- exclusion flags on budgets.
-- period_end_on is deliberately not named *_date: the app's row normalizer
-- replaces null *_date values with the current time.

CREATE TABLE IF NOT EXISTS public.budget_forecast_settings (
    id text primary key,
    user_id uuid not null references mv_private.users (id) on delete cascade,
    budget_id text not null references public.budgets (id) on delete cascade,
    period_end_on date not null,
    is_excluded boolean,
    amount numeric(15, 2),
    created_at timestamp without time zone default now(),
    updated_at timestamp without time zone default now(),
    CONSTRAINT budget_forecast_settings_amount_check
        CHECK (amount IS NULL OR amount >= 0),
    CONSTRAINT budget_forecast_settings_unique_period
        UNIQUE (budget_id, period_end_on)
);

-- Keep re-runs consistent with the nullable is_excluded above.
ALTER TABLE public.budget_forecast_settings
    ALTER COLUMN is_excluded DROP NOT NULL,
    ALTER COLUMN is_excluded DROP DEFAULT;

CREATE INDEX IF NOT EXISTS idx_budget_forecast_settings_user_id
    ON public.budget_forecast_settings (user_id);

ALTER TABLE public.budget_forecast_settings ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can only access their own budget forecast settings"
    ON public.budget_forecast_settings;

CREATE POLICY "Users can only access their own budget forecast settings"
    ON public.budget_forecast_settings
    FOR ALL
    USING (auth.uid() = user_id)
    WITH CHECK (auth.uid() = user_id);

DROP TRIGGER IF EXISTS handle_budget_forecast_settings_updated_at
    ON public.budget_forecast_settings;

CREATE TRIGGER handle_budget_forecast_settings_updated_at
    BEFORE UPDATE ON public.budget_forecast_settings
    FOR EACH ROW EXECUTE FUNCTION public.handle_updated_at();

-- Background sync: forecast settings are loaded by the cash_flow module.
DROP TRIGGER IF EXISTS sync_budget_forecast_settings
    ON public.budget_forecast_settings;
CREATE TRIGGER sync_budget_forecast_settings
AFTER INSERT OR UPDATE OR DELETE ON public.budget_forecast_settings
FOR EACH ROW EXECUTE FUNCTION public.touch_sync_log('cash_flow');

-- The relative flags cannot be mapped to a clear day in SQL (the clear day is
-- a local app setting), so selections start fresh in the new table.
ALTER TABLE public.budgets
    DROP COLUMN IF EXISTS is_excluded_from_cash_forecast,
    DROP COLUMN IF EXISTS is_excluded_from_next_cash_forecast;
-- 20261002120000_static_period_cash_flow_lists.sql
-- Cash-flow forecast: fixed cash-flow items and planned purchases become two
-- static what-if lists, one for the current window and one for the next.
-- Lists do not move when the clear day passes; the user adds and removes rows.
-- is_done (ticked) means the item already happened / was bought, so it is no
-- longer counted. Monthly/one-time schedules and monthly paid marks go away.

-- ── Fixed cash-flow items ───────────────────────────────────────────────────

ALTER TABLE public.fixed_cash_flow_items
    ADD COLUMN IF NOT EXISTS period text NOT NULL DEFAULT 'current',
    ADD COLUMN IF NOT EXISTS is_done boolean NOT NULL DEFAULT false;

-- The current list keeps this month's tick (clear days are monthly).
UPDATE public.fixed_cash_flow_items AS i
SET is_done = EXISTS (
    SELECT 1
    FROM public.fixed_cash_flow_paid_marks AS m
    WHERE m.item_id = i.id
      AND m.month = to_char(current_date, 'YYYY-MM')
);

-- Monthly items occurred in both windows, so they are copied to the next list.
INSERT INTO public.fixed_cash_flow_items (
    id, user_id, name, amount, day_of_month, direction, sort_order, period,
    is_done
)
SELECT id || '-next', user_id, name, amount, day_of_month, direction,
       sort_order, 'next', false
FROM public.fixed_cash_flow_items
WHERE day_of_month IS NOT NULL
  AND period = 'current'
ON CONFLICT (id) DO NOTHING;

ALTER TABLE public.fixed_cash_flow_items
    DROP CONSTRAINT IF EXISTS fixed_cash_flow_items_schedule_check,
    DROP CONSTRAINT IF EXISTS fixed_cash_flow_items_day_check,
    DROP COLUMN IF EXISTS day_of_month,
    DROP COLUMN IF EXISTS one_time_on,
    DROP CONSTRAINT IF EXISTS fixed_cash_flow_items_period_check;

ALTER TABLE public.fixed_cash_flow_items
    ADD CONSTRAINT fixed_cash_flow_items_period_check
        CHECK (period IN ('current', 'next'));

DROP TABLE IF EXISTS public.fixed_cash_flow_paid_marks;

-- ── Planned purchases ───────────────────────────────────────────────────────

ALTER TABLE public.planned_purchases
    ADD COLUMN IF NOT EXISTS period text NOT NULL DEFAULT 'current',
    ADD COLUMN IF NOT EXISTS is_done boolean NOT NULL DEFAULT false;

-- Selected for both windows: one row per list.
INSERT INTO public.planned_purchases (
    id, user_id, name, amount, sort_order, period, is_done, is_included,
    is_included_current
)
SELECT id || '-next', user_id, name, amount, sort_order, 'next', false,
       false, false
FROM public.planned_purchases
WHERE is_included AND is_included_current
ON CONFLICT (id) DO NOTHING;

-- Selected only for the next window moves there. Rows selected for neither
-- go to the next list ticked, so they stay visible without being counted.
UPDATE public.planned_purchases
SET period = 'next',
    is_done = NOT is_included
WHERE NOT is_included_current
  AND id NOT LIKE '%-next';

ALTER TABLE public.planned_purchases
    DROP COLUMN IF EXISTS is_included,
    DROP COLUMN IF EXISTS is_included_current,
    DROP CONSTRAINT IF EXISTS planned_purchases_period_check;

ALTER TABLE public.planned_purchases
    ADD CONSTRAINT planned_purchases_period_check
        CHECK (period IN ('current', 'next'));
-- 20261002150000_planned_purchase_inclusion.sql
-- Cash-flow forecast: planned purchases are what-if rows. An unticked row is
-- only listed; ticking it (is_included) counts it in its window. Replaces the
-- "bought" tick (is_done) and keeps current totals: rows that were counted
-- (not done) become included.

ALTER TABLE public.planned_purchases
    ADD COLUMN IF NOT EXISTS is_included boolean NOT NULL DEFAULT false;

UPDATE public.planned_purchases
SET is_included = NOT is_done;

ALTER TABLE public.planned_purchases
    DROP COLUMN IF EXISTS is_done;
-- 20261006120000_harden_store_release.sql
-- Harden account deletion and storage for the store release.
--
-- Account deletion now runs through the `delete-account` Edge Function, which
-- calls auth.admin.deleteUser(); every user table is removed via
-- ON DELETE CASCADE from mv_private.users.

-- 1. sync_logs was the only user table without ON DELETE CASCADE, which made
--    deleting an auth user fail with a foreign key violation.
DO $$
DECLARE
    constraint_record record;
BEGIN
    FOR constraint_record IN
        SELECT con.conname
        FROM pg_constraint con
        WHERE con.conrelid = 'public.sync_logs'::regclass
          AND con.contype = 'f'
          AND con.confrelid = 'mv_private.users'::regclass
    LOOP
        EXECUTE format(
            'ALTER TABLE public.sync_logs DROP CONSTRAINT %I',
            constraint_record.conname
        );
    END LOOP;
END;
$$;

ALTER TABLE public.sync_logs
    ADD CONSTRAINT sync_logs_user_id_fkey
    FOREIGN KEY (user_id) REFERENCES mv_private.users (id) ON DELETE CASCADE;

-- 2. Cascaded deletes fire the sync triggers on every user table. Skip the
--    sync_logs upsert when the auth user no longer exists, otherwise the
--    insert would violate the sync_logs foreign key mid-deletion.
CREATE OR REPLACE FUNCTION public.touch_sync_log()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    affected_user_id uuid;
BEGIN
    IF TG_OP = 'DELETE' THEN
        affected_user_id := OLD.user_id;
    ELSE
        affected_user_id := NEW.user_id;
    END IF;

    IF EXISTS (SELECT 1 FROM mv_private.users WHERE id = affected_user_id) THEN
        INSERT INTO public.sync_logs (user_id, module_name, last_updated_at)
        VALUES (affected_user_id, TG_ARGV[0], clock_timestamp())
        ON CONFLICT (user_id, module_name) DO UPDATE
        SET last_updated_at = greatest(
            public.sync_logs.last_updated_at,
            excluded.last_updated_at
        );
    END IF;

    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;
    RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.touch_portfolio_report_sync_log()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    affected_portfolio_id text;
    affected_user_id uuid;
BEGIN
    IF TG_OP = 'DELETE' THEN
        affected_portfolio_id := OLD.portfolio_id;
    ELSE
        affected_portfolio_id := NEW.portfolio_id;
    END IF;

    SELECT user_id INTO affected_user_id
    FROM public.accounts
    WHERE id = affected_portfolio_id;

    IF affected_user_id IS NULL THEN
        affected_user_id := auth.uid();
    END IF;

    IF affected_user_id IS NOT NULL
        AND EXISTS (SELECT 1 FROM mv_private.users WHERE id = affected_user_id) THEN
        INSERT INTO public.sync_logs (user_id, module_name, last_updated_at)
        VALUES (affected_user_id, 'portfolio', clock_timestamp())
        ON CONFLICT (user_id, module_name) DO UPDATE
        SET last_updated_at = greatest(
            public.sync_logs.last_updated_at,
            excluded.last_updated_at
        );
    END IF;

    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;
    RETURN NEW;
END;
$$;

-- 3. The old RPC only deleted a subset of tables and never removed the auth
--    user. It is replaced by the `delete-account` Edge Function.
DROP FUNCTION IF EXISTS public.delete_user();

-- 20261006130000_nullable_budget_forecast_is_excluded.sql
-- budget_forecast_settings.is_excluded must allow null (null = follow the
-- budget's default). Databases that applied an earlier draft of
-- 20261002090000 still have NOT NULL, which breaks CSV import and saving
-- default settings.
ALTER TABLE public.budget_forecast_settings
    ALTER COLUMN is_excluded DROP NOT NULL,
    ALTER COLUMN is_excluded DROP DEFAULT;
-- 20261016120000_sync_transfer_portfolio_cash.sql
-- Existing cash balances may already include manually recorded deposits.
-- Track new deposits without changing historical transactions at migration time.
ALTER TABLE public.transactions
    ADD COLUMN portfolio_cash_applied boolean NOT NULL DEFAULT false;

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
    -- Keep historical deposits manual, even when their details are edited.
    IF TG_OP = 'UPDATE' AND NOT OLD.portfolio_cash_applied
        AND OLD.type = 'transfer' AND EXISTS (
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
          AND NEW.type = 'transfer'
    ) INTO is_portfolio_deposit;

    NEW.portfolio_cash_applied := false;
    IF is_portfolio_deposit THEN
        IF NEW.to_amount IS NULL OR NEW.to_amount <= 0
            OR NEW.to_amount = 'NaN'::numeric THEN
            -- Older backups may not contain a received USD amount.
            IF restored_cash_snapshot THEN
                RETURN NEW;
            END IF;
            RAISE EXCEPTION 'A THB to US portfolio transfer requires a positive USD amount';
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

CREATE TRIGGER sync_transfer_portfolio_cash
BEFORE INSERT OR UPDATE OR DELETE ON public.transactions
FOR EACH ROW EXECUTE FUNCTION public.sync_transfer_portfolio_cash();
-- 20261020120000_grant_data_api_access.sql
-- New tables created after this migration must add their own GRANT.
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public
    TO authenticated;
-- 20261103120000_add_exchange_transaction_type.sql
-- เพิ่มประเภทรายการ 'exchange' (แลกเงินระหว่างบัญชีคนละสกุล)
ALTER TABLE public.transactions DROP CONSTRAINT IF EXISTS transactions_type_check;
ALTER TABLE public.transactions ADD CONSTRAINT transactions_type_check
CHECK (type IN ('expense', 'income', 'transfer', 'exchange', 'debtRepay', 'debtTransfer', 'increaseBalance', 'decreaseBalance'));
-- 20261103130000_sync_exchange_portfolio_cash.sql
-- การเติมเงิน THB เข้าพอร์ต US ใช้รายการแลกเงิน ('exchange') ได้ด้วย
-- ยังรองรับ 'transfer' เดิมจนกว่า migration ถัดไปจะแปลงข้อมูลเก่า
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
-- 20261103140000_convert_cross_currency_transfers.sql
-- รายการข้ามสกุลทั้งหมดเป็น 'exchange'; 'transfer' ใช้ได้เฉพาะบัญชีสกุลเดียวกัน
-- 1. แปลง transfer เดิมที่บัญชีต้นทาง/ปลายทางคนละสกุลเป็น exchange
--    ปิด trigger ระหว่างแปลง เพื่อไม่ให้ cash_balance ของพอร์ตถูกหักแล้วบวกซ้ำ
--    (เปลี่ยนแค่ type; portfolio_cash_applied และยอดเงินคงเดิม)
ALTER TABLE public.transactions DISABLE TRIGGER sync_transfer_portfolio_cash;

UPDATE public.transactions AS t
SET type = 'exchange'
FROM public.accounts AS source, public.accounts AS destination
WHERE t.type = 'transfer'
  AND source.id = t.account_id
  AND source.user_id = t.user_id
  AND destination.id = t.to_account_id
  AND destination.user_id = t.user_id
  AND source.currency <> destination.currency;

ALTER TABLE public.transactions ENABLE TRIGGER sync_transfer_portfolio_cash;

-- 2. trigger เติมเงินพอร์ต US ใช้เฉพาะ exchange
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
    -- Keep historical deposits manual, even when their details are edited.
    IF TG_OP = 'UPDATE' AND NOT OLD.portfolio_cash_applied
        AND OLD.type = 'exchange' AND EXISTS (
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
          AND NEW.type = 'exchange'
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
-- 20261103150000_add_foreign_amount_to_transactions.sql
-- ยอดเดิมในสกุลต่างประเทศของรายรับ/รายจ่าย (เช่น รูดบัตร THB ที่ญี่ปุ่น)
-- amount ยังเป็นสกุลของบัญชีเสมอ คอลัมน์นี้เป็นข้อมูลประกอบสำหรับแสดงผลและดู rate จริง
ALTER TABLE public.transactions
    ADD COLUMN foreign_amount numeric NULL,
    ADD COLUMN foreign_currency text NULL;

ALTER TABLE public.transactions
    ADD CONSTRAINT transactions_foreign_amount_check CHECK (
        (foreign_amount IS NULL AND foreign_currency IS NULL)
        OR (foreign_amount > 0 AND foreign_currency IS NOT NULL)
    );
-- 20261123120000_add_net_worth_filter_to_accounts.sql
-- Account list net-worth filter: accounts the user unticked in the
-- "ยอดเงินสุทธิ" filter sheet. Previously stored locally (SharedPreferences);
-- the app moves an existing local selection here on first load.
-- Separate from exclude_from_net_worth, which also affects statistics/export.

ALTER TABLE public.accounts
    ADD COLUMN IF NOT EXISTS is_excluded_from_net_worth_filter boolean
        NOT NULL DEFAULT false;
-- 20261201120000_add_transactions_user_date_id_index.sql
CREATE INDEX IF NOT EXISTS idx_transactions_user_date_id
ON public.transactions (user_id, date_time DESC, id DESC);
-- 20261208120000_portfolio_rpcs_and_trigger_fastpath.sql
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
) TO authenticated;

GRANT EXECUTE ON FUNCTION public.execute_stock_buy(
    jsonb, jsonb, boolean, double precision
) TO authenticated;

GRANT EXECUTE ON FUNCTION public.execute_stock_sell(
    jsonb, text, boolean, double precision, double precision, double precision, double precision
) TO authenticated;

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
ALTER TABLE mv_private.users ADD CONSTRAINT managed_identity
  FOREIGN KEY (id) REFERENCES neon_auth."user"(id) ON DELETE CASCADE;
COMMIT;
