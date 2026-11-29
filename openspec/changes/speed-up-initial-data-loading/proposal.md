# Proposal

## Why

On initial app start, after the native splash screen dismisses, `AppLoadingView` stays on screen longer than necessary. Investigation confirmed that Exchange Rate API calls are already `unawaited` with a 6-hour cache and 3.5s timeout and are not the bottleneck. The actual slowdowns during `AppLoadingView` come from:

1. `SyncProvider._initialize()` awaiting `getSyncLogs()` (`before`) sequentially before starting any data loader.
2. `SyncProvider._loadModules()` awaiting all 6 modules (`accounts`, `transactions`, `budgets`, `categories`, `recurring`, `cashFlow`) in `Future.wait` before calling `notifyListeners()` once, keeping `AccountListScreen` stuck on `AppLoadingView` even after its required modules (`accounts`, `transactions`) are ready.
3. All 6 modules firing 15+ concurrent Supabase queries at once, creating connection and bandwidth contention against the first screen's data.
4. `AccountProvider._loadData()` awaiting 7 Supabase queries in parallel, including 5 secondary portfolio tables (`stock_trades`, `stock_purchases`, `portfolio_annual_reports`, `investment_plan_month_statuses`, `portfolio_allocation_targets`) that `AccountListScreen` does not render.

## What Changes

- Update `SyncProvider._loadModules()` to notify listeners progressively as each individual module transitions to `ready` or `failed`, rather than waiting for all modules to finish.
- Add two-stage prioritized initial loading to `SyncProvider` (`priorityModules` configured as `{accounts, transactions}` in `main.dart`) so the first screen's modules load in Stage 1 without contention from secondary modules in Stage 2.
- Run the initial `sync_logs` (`before`) read concurrently with Stage 1 loading in `SyncProvider._initialize()` while preserving `before`/`after` diff semantics and error handling.
- Split `AccountProvider` loading so core account data (`accounts`, `portfolio_holdings`) is awaited for initial readiness, while the 5 secondary portfolio datasets are fetched asynchronously in the background with version/mutation guards against stale overwrites.

### Out of Scope

- Splash-screen authentication refresh (`AuthProvider._refreshAccount()`).
- Full-history pagination changes in `TransactionProvider` / `SupabaseTransactionAdapter.getTransactions()`.
- Database schema changes or Supabase migrations.
- Visual or UI layout redesigns.

## Capabilities

### New Capabilities

- `initial-data-loading`: Progressive, prioritized initial data loading across `SyncProvider` and core-first loading in `AccountProvider` so the initial landing screen becomes interactive as soon as its required data is ready.

### Modified Capabilities

<!-- None: no existing specs exist under openspec/specs/. -->

## Impact

- `lib/providers/sync_provider.dart`
- `lib/providers/account_provider.dart`
- `lib/main.dart`
- `test/sync_provider_test.dart`
