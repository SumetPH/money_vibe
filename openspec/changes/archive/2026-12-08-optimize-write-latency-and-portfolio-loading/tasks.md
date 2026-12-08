# Tasks

## 1. Supabase Migration (Portfolio RPCs & Transaction Trigger Fast-Path)

- [x] 1.1 Create `supabase/migrations/20261208120000_portfolio_rpcs_and_trigger_fastpath.sql` defining `batch_update_holding_market_data`, `execute_stock_buy`, `execute_stock_sell` (using `SECURITY INVOKER`, `SET search_path = ''`, explicit `auth.uid()` checks, returning updated `sync_logs` timestamps, and `GRANT EXECUTE ... TO authenticated, service_role`) plus the non-transfer/non-exchange fast-path short-circuit in `sync_transfer_portfolio_cash()`, and verify SQL syntax / migration push readiness via `supabase db push --dry-run` (or `supabase db push` when deploying).

## 2. Bounded Write Timeout in HTTP Client

- [x] 2.1 Update `lib/services/supabase_retry_http_client.dart` to enforce a bounded `writeAttemptTimeout` on non-idempotent `/rest/v1/` requests (`POST`, `PATCH`, `PUT`, `DELETE`, including `/rest/v1/rpc/...`) while strictly never auto-retrying writes, and verify via unit tests in `test/services/supabase_retry_http_client_test.dart` covering write timeout abort, zero retries on write timeout/5xx/transport error, and unchanged retry behavior for `GET`/`HEAD`.

## 3. Self-Write Echo Suppression & Secondary Portfolio Decoupling

- [x] 3.1 Add `markLocalMutation(Set<SyncModule> modules, {Map<SyncModule, DateTime>? serverTimestamps})` on `lib/providers/sync_provider.dart` (reading server `sync_logs` when `serverTimestamps` is omitted, advancing `_localTimestamps` only when strictly newer, persisting updated cache `syncedAt` via `onModuleSynced`, and degrading safely on read error), and verify via unit tests in `test/providers/sync_provider_test.dart` covering self-write suppression, multi-device concurrent edit detection, and failed timestamp read fallback.
- [x] 3.2 Decouple secondary portfolio dataset loading in `lib/providers/account_provider.dart` (`reloadPersistedData({bool includeSecondary = false})` with `_hasLoadedSecondaryData` tracking) and wire `SyncProvider` refreshers and local-mutation callbacks across `lib/providers/transaction_provider.dart`, `lib/providers/account_provider.dart`, `lib/providers/category_provider.dart`, `lib/providers/budget_provider.dart`, and `lib/main.dart`, verifying via unit tests in `test/providers/account_provider_test.dart` and `test/providers/transaction_provider_test.dart` that account-only reloads skip the 5 secondary queries while portfolio-module reloads refresh them and local writes advance cached `syncedAt`.

## 4. Portfolio Fast Entry, Stored-Logo Short-Circuit & Atomic Trade RPCs

- [x] 4.1 Add `batchUpdatePortfolioMarketData`, `executeStockBuy`, and `executeStockSell` to `lib/repositories/database_repository.dart`, `lib/repositories/supabase_repository.dart`, and `lib/repositories/supabase_adapters/portfolio_adapter.dart`, and verify repository/adapter payload serialization and RPC response parsing with unit tests under `test/repositories/`.
- [x] 4.2 Update `lib/providers/account_provider.dart` (`updatePortfolioMarketData`, `buyHolding`, `sellHolding`) to skip unchanged market-data RPCs, use the single batch/atomic RPCs, advance local sync timestamps from the returned `sync_logs` timestamps, and roll back cleanly on failure; verify via unit tests in `test/providers/account_provider_test.dart` covering single-RPC invocation, unchanged-price no-op, validation rejection, and rollback on RPC error.
- [x] 4.3 Update `lib/screens/account/portfolio_detail_screen.dart` so initial entry uses already-hydrated holdings without awaiting `reloadPersistedData()`, pull-to-refresh / Web refresh still refreshes persisted data, `_isRefreshing` clears immediately once in-memory market data updates, and `_enrichHoldingWithProfile` short-circuits when a stored logo URL already exists for the same ticker; verify with unit tests for the logo short-circuit helper and confirm `portfolio_detail_screen.dart` stays under 800 lines.

## 5. Optimistic Transaction Save UX

- [x] 5.1 Add `rootScaffoldMessengerKey` to `MaterialApp.router` in `lib/main.dart` and update `lib/screens/transaction/transaction_form_screen.dart` so standard saves (`widget.onSaved == null`) validate synchronously, apply optimistic state via `TransactionProvider`, close the form immediately, and surface background persistence failures via the root `ScaffoldMessenger` after provider rollback, while saves with `widget.onSaved != null` continue awaiting confirmed persistence before invoking `onSaved`; verify via unit/widget tests in `test/providers/transaction_provider_test.dart` (or `test/screens/`) covering optimistic create/edit rollback, cache non-pollution on failure, and `onSaved` confirmation behavior.

## 6. Final Verification

- [x] 6.1 Run `dart format .` and `./tool/verify.sh` (format check, `flutter analyze`, `./tool/check_design.sh`, and `flutter test`) and confirm all four checks exit `0`.
