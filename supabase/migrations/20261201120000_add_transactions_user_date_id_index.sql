CREATE INDEX IF NOT EXISTS idx_transactions_user_date_id
ON public.transactions (user_id, date_time DESC, id DESC);
