# Design

## Context

See `proposal.md` for motivation and `specs/initial-data-loading/spec.md` for behavioral contracts.

Currently, `main.dart` triggers `syncProvider.initialize()` in the background while `AccountListScreen` watches `SyncProvider.readinessOf(ScreenModules.accounts)` (`{SyncModule.accounts, SyncModule.transactions}`) through `AppDataStateView`. While either module is `notLoaded` or `loading`, `AppDataStateView` displays `AppLoadingView`.

Current bottlenecks in that path:
- `SyncProvider._initialize()` awaits `_readRemoteLogs()` before calling `_loadModules(loaders.keys)`.
- `SyncProvider._loadModules()` runs all 6 loaders via `Future.wait` and calls `notifyListeners()` only after every module settles.
- `AccountProvider._loadData()` awaits 7 Supabase queries (`getAccounts`, `getPortfolioHoldings`, `getStockTrades`, `getStockPurchases`, `getPortfolioAnnualReports`, `getInvestmentPlanMonthStatuses`, `getPortfolioAllocationTargets`), even though `AccountListScreen` and `TransactionProvider` only need `accounts` and `portfolio_holdings` for net worth / balance / portfolio card totals.

## Goals / Non-Goals

**Goals:**
- Exit `AppLoadingView` on `AccountListScreen` as soon as `accounts` (with `portfolio_holdings`) and `transactions` finish loading.
- Eliminate the pre-load `sync_logs` round-trip stall and prevent secondary modules from competing with Stage 1 queries over the same Supabase host/connection pool.
- Preserve existing `SyncProvider` generation/reset safety, `before`/`after` sync-log diff accuracy, and `AccountProvider` state consistency across concurrent mutations and reloads.

**Non-Goals:**
- Changing `AuthProvider.init()` splash behavior.
- Implementing incremental/windowed transaction queries or local SQLite caching.
- Modifying Supabase tables, indexes, or RPCs.

## Decisions

### 1. Progressive notifications in `SyncProvider._loadModules()`
- **Decision**: Move `notifyListeners()` inside each module's `try`/`catch` completion block (guarded by `if (generation != _generation) return;`) instead of notifying once after `Future.wait`.
- **Rationale**: `AppDataStateView` uses `context.select` on `readinessOf(ScreenModules.accounts)`. Notifying immediately when `accounts` and `transactions` become `ready` (or `failed`) allows `AccountListScreen` to render without waiting for slower modules.
- **Alternative considered**: Keeping a single `notifyListeners()` at the end of Stage 1. Rejected because partial progress (e.g., showing error or updating other screens individually during `refresh()`) also benefits from per-module notification.

### 2. Two-stage prioritized initialization via `SyncProvider.priorityModules`
- **Decision**: Add `final Set<SyncModule> priorityModules` (defaulting to `const {}`) to `SyncProvider`, and configure `priorityModules: ScreenModules.accounts` in `main.dart`. In `_initialize()`, mark all `loaders.keys` as `DataReadiness.loading` and notify once upfront, then load `priorityTargets` in Stage 1 and `remainingTargets` in Stage 2 (only after Stage 1 completes). If `priorityModules` is empty, load all `loaders.keys` in a single stage.
- **Rationale**: Grouping Stage 1 to `{accounts, transactions}` prevents `budgets`, `categories`, `recurring`, and `cashFlow` (7 queries) from competing with `AccountListScreen` data during initial load, while defaulting `priorityModules` to empty preserves backward compatibility for unit tests and unprioritized callers.
- **Alternative considered**: Hardcoding `ScreenModules.accounts` inside `SyncProvider`. Rejected to keep `SyncProvider` decoupled from UI route definitions.

### 3. Overlapping initial `sync_logs` (`before`) read with Stage 1
- **Decision**: Start `final beforeFuture = _readRemoteLogs();` at the beginning of `_initialize()` without awaiting it before Stage 1 `_loadModules(...)`. Safely capture any error from `beforeFuture` (so it cannot surface as an unhandled async exception while `_loadModules` runs), then resolve `before` before computing the baseline against `after = await _readRemoteLogs()`.
- **Rationale**: Saves one full network round-trip before `AccountProvider.init()` and `TransactionProvider.init()` start. A `before` snapshot taken concurrently with or slightly after Stage 1 start is still strictly safe: if a mutation happens during load, either Stage 1 already sees the new data (and `after` matches `before`) or `after` is newer than `before` and triggers `_refreshChanged`.
- **Alternative considered**: Reading `sync_logs` only once after loading. Rejected because mutations occurring mid-load before a module finishes its query could otherwise be missed until the next cooldown window; also existing `test/sync_provider_test.dart` verifies `logReads == 2` and mid-load refresh behavior.

### 4. Core-first loading in `AccountProvider`
- **Decision**: In `AccountProvider._loadData()`, `Future.wait` only `_db.getAccounts()` and `_db.getPortfolioHoldings()`. Immediately after core state is committed and `_setLoading(false)` completes, fire `unawaited(_loadSecondaryPortfolioData(secondaryLoadVersion))` to fetch `getStockTrades()`, `getStockPurchases()`, `getPortfolioAnnualReports()`, `getInvestmentPlanMonthStatuses()`, and `getPortfolioAllocationTargets()`. Track a monotonic `_secondaryLoadVersion` incremented on every secondary load start and every local mutation of those 5 datasets (`addStockTrade`, `recordStockSale`, `deleteStockTrade`, `addStockPurchase`, `updateStockPurchase`, `deleteStockPurchase`, `upsertPortfolioAnnualReport`, `deletePortfolioAnnualReport`, `setInvestmentPlanMonthStatus`, `saveAllocationTargets`, etc.) so any stale background response is discarded.
- **Rationale**: Reduces blocking queries in `AccountProvider.init()` from 7 to 2, matching exactly what `AccountListScreen` needs (`Account` list, `StockHolding` market values, and `portfolio` totals). Keeping `reloadPersistedData()` triggering `_loadSecondaryPortfolioData` ensures background sync keeps secondary data fresh as well.
- **Alternative considered**: Lazy-loading secondary tables only when opening `PortfolioDetailScreen` or `TradeTrackerScreen`. Rejected as a larger behavioral change across multiple screens; background loading immediately after core data keeps those screens fast when opened later while avoiding extra loading UI there.

## Risks / Trade-offs

- **Brief empty secondary portfolio state if user navigates to Portfolio Detail / Trade Tracker immediately after startup** → Acceptable because core holdings and cash balances are already loaded; once the background secondary fetch finishes and calls `notifyListeners()`, trades/purchases/annual reports/targets populate automatically.
- **Uncaught async error if `beforeFuture` rejects before it is awaited** → Mitigate by storing the `Future<Map<SyncModule, DateTime>>` via an eager `.then((v) => (v, null), onError: (e, st) => (null, (e, st)))` wrapper (or `unawaited` + error capture) so Dart's zone never reports an unhandled error before Stage 1 completes, then rethrowing if `beforeFuture` failed.
- **Race between background secondary load and local mutations in `AccountProvider`** → Mitigate by checking `loadVersion == _secondaryLoadVersion` before committing each secondary collection and before calling `notifyListeners()`. Errors in background secondary loading are logged without breaking `AccountProvider.init()` (already core-ready).
