# Proposal

## Why

Production Supabase API logs (`supabase_logs.csv`) show that cold-starting the app after several hours of inactivity leaves users stuck on `AppLoadingView` for ~19.6 seconds (versus ~3.3 seconds on a warm start). Four issues combine to cause this delay:

1. `GET /rest/v1/transactions` page 1 (`offset=0..999` with `CountOption.exact` and `ORDER BY date_time DESC, id DESC`) takes ~16.3 seconds when Postgres cache is cold on Supabase Free (Nano compute, 500MB RAM) because `transactions` lacks a composite index on `(user_id, date_time DESC, id DESC)`, uses `select=*` (transferring unused columns across 3,000–4,000+ rows), and pays exact-count overhead on page 1 before firing remaining pages.
2. `AuthProvider.init()` sequentially awaits `getUser()` and `rpc('has_password')` inside `main()` before `SyncProvider.initialize()` starts, adding ~1–1.5s upfront (plus an extra 403/token-refresh round-trip when the access token has expired after 1+ hour).
3. `AccountProvider.init()` fires `unawaited(_refreshForeignExchangeRates())` during initial load; when rates change, `PATCH /rest/v1/accounts` advances `sync_logs` mid-initialization, causing `SyncProvider._initialize()` to detect a newer timestamp and redundantly reload `accounts`, `portfolio_holdings`, and all 5 secondary portfolio tables right after Stage 2.
4. Because the app has no local startup cache, every OS cold start after hours of inactivity starts from empty memory and blocks the landing screen on `AppLoadingView` until all accounts and full transaction history finish downloading.

## What Changes

- Add a Supabase migration creating a composite index `idx_transactions_user_date_id ON public.transactions (user_id, date_time DESC, id DESC)`.
- Optimize `SupabaseTransactionAdapter.getTransactions()` to project only the required transaction columns (omitting unused columns such as `tags`, `created_at`, `updated_at`, `user_id`) and eliminate `CountOption.exact` overhead when paginating.
- Make `AuthProvider._refreshAccount()` non-blocking during `AuthProvider.init()` in `main.dart` so `SyncProvider.initialize()` starts immediately once the local session is read.
- Defer automatic foreign exchange rate updates in `AccountProvider` until after `SyncProvider.initialize()` establishes its `sync_logs` baseline, eliminating duplicate post-init reloads of `accounts` and secondary portfolio data.
- Add a non-SQLite, per-user local startup cache (Stale-While-Revalidate JSON snapshots stored under `getApplicationSupportDirectory()` on IO platforms, no-op on Web) for Stage 1 core datasets (`accounts`, `portfolio_holdings`, `transactions`) and their `sync_logs` timestamps:
  - Hydrate core providers from local cache on cold start and mark `accounts` and `transactions` `ready` immediately to bypass `AppLoadingView`.
  - Revalidate against Supabase `sync_logs` in the background, skipping full dataset downloads when remote timestamps match cached timestamps and refreshing + updating cache when remote data is newer.
  - Persist updated snapshots on network loads and after successful local mutations, isolate by `userId` and schema version, and evict on sign-out, account deletion, user switch, or cache corruption.

### Out of Scope

- SQLite/Drift local databases (prohibited by `AGENTS.md`).
- Offline write queues or bidirectional conflict resolution.
- Visual or UI layout redesigns.

## Capabilities

### New Capabilities

- `local-startup-cache`: Per-user, versioned JSON startup cache for core account, portfolio holding, and transaction snapshots with Stale-While-Revalidate background synchronization against `sync_logs`.

### Modified Capabilities

- `initial-data-loading`: Non-blocking auth metadata refresh on startup, indexed column-projected transaction fetching, deferred FX rate updates to prevent duplicate post-init reloads, and cache-aware initialization in `SyncProvider`.

## Impact

- `supabase/migrations/` (new migration for `idx_transactions_user_date_id`)
- `lib/repositories/supabase_adapters/transaction_adapter.dart`
- `lib/providers/auth_provider.dart`
- `lib/providers/account_provider.dart`
- `lib/providers/transaction_provider.dart`
- `lib/providers/sync_provider.dart`
- `lib/services/startup_cache_service.dart` (new IO/Web conditional cache service)
- `lib/main.dart`
- `test/sync_provider_test.dart` and `test/startup_cache_service_test.dart`
