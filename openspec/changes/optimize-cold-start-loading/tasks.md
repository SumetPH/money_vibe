# Tasks

## 1. Database Migration

- [ ] 1.1 Create Supabase migration `supabase/migrations/20261201120000_add_transactions_user_date_id_index.sql` adding `CREATE INDEX IF NOT EXISTS idx_transactions_user_date_id ON public.transactions (user_id, date_time DESC, id DESC);`, and verify the SQL file syntax and migration push readiness (`supabase db push --dry-run` or `supabase db push` when linked).

## 2. Query & Auth Startup Optimizations

- [ ] 2.1 Update `SupabaseTransactionAdapter.getTransactions()` and `_transactionPage()` in `lib/repositories/supabase_adapters/transaction_adapter.dart` to project only the 11 required columns (`id, type, amount, account_id, category_id, to_account_id, date_time, note, to_amount, foreign_amount, foreign_currency`, omitting `tags`), align ordering to `.order('date_time', ascending: false).order('id', ascending: false)`, and paginate without `CountOption.exact`; verify with `flutter analyze lib/repositories/supabase_adapters/transaction_adapter.dart`.
- [ ] 2.2 Update `AuthProvider.init()` in `lib/providers/auth_provider.dart` to dispatch `_refreshAccount()` asynchronously in the background (non-blocking) when `_user != null`, while preserving synchronous `currentSession` assignment and `onAuthStateChange` setup; verify `flutter analyze lib/providers/auth_provider.dart` passes and startup calls `SyncProvider.initialize()` without awaiting `getUser()`/`has_password`.

## 3. Defer FX Refresh & Eliminate Duplicate Reload

- [ ] 3.1 Update `AccountProvider` in `lib/providers/account_provider.dart` so `init()` does not fire `_refreshForeignExchangeRates()` mid-initialization (`refreshExchangeRate: false`), expose a public `refreshForeignExchangeRates()` method (accepting an optional `onRatesUpdated` callback or integrating with cache/sync timestamp updates), and trigger it from `lib/main.dart` only after `syncProvider.initialize()` completes; verify `flutter analyze lib/providers/account_provider.dart lib/main.dart` passes and FX rate updates no longer trigger duplicate post-init `accounts` reloads.

## 4. Local Startup Cache Service & Provider Integration

- [ ] 4.1 Implement `StartupCacheService` in `lib/services/startup_cache_service.dart` (with IO implementation using `getApplicationSupportDirectory()` under `startup_cache/v1/<userId>/` and Web no-op stub via conditional imports) supporting atomic JSON read/write/delete for `accounts` (with `portfolio_holdings`) and `transactions` snapshots + `syncedAt` timestamps, corruption recovery, and user-level eviction; add unit tests in `test/startup_cache_service_test.dart` covering round-trip, user isolation, corruption fallback, and eviction, and verify `flutter test test/startup_cache_service_test.dart` passes.
- [ ] 4.2 Add cache hydration and snapshot persistence methods to `AccountProvider` (`lib/providers/account_provider.dart`) and `TransactionProvider` (`lib/providers/transaction_provider.dart`) so core datasets hydrate from `StartupCacheService` before network loading and persist updated snapshots on network fetches and successful CRUD mutations (guarded by user ID and state version); verify with `flutter analyze lib/providers/account_provider.dart lib/providers/transaction_provider.dart`.
- [ ] 4.3 Extend `SyncProvider` (`lib/providers/sync_provider.dart`) with optional cache hydration and Stale-While-Revalidate reconciliation in `initialize()` (marking hydrated priority modules `ready` upfront, running `getSyncLogs()` concurrently, skipping full fetch when remote timestamp is not newer, refreshing + updating cache when newer, and never downgrading already-`ready` cached modules on network failure); add unit tests in `test/sync_provider_test.dart` covering cache hit skip, stale cache refresh, and offline cache resilience, and verify `flutter test test/sync_provider_test.dart` passes.
- [ ] 4.4 Wire `StartupCacheService` in `lib/main.dart` (`SyncProvider`, `AccountProvider`, `TransactionProvider`) and clear the user's cache on `signOut()`, `deleteAccount()`, and user switch in `AuthProvider` / `MyApp._authStateListener`; verify `flutter analyze lib/main.dart lib/providers/auth_provider.dart` passes.

## 5. Integration Verification

- [ ] 5.1 Run `dart format .`, `tool/check_design.sh`, `flutter analyze`, and `flutter test test/sync_provider_test.dart test/startup_cache_service_test.dart` and confirm all checks pass cleanly with zero regressions.
