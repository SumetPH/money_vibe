# Design

## Context

See `proposal.md` for motivation and `specs/` for behavioral contracts.

Currently:
- `StartupCacheService` persists and hydrates only `accounts.json` (`accounts`, `portfolio_holdings`) and `transactions.json`.
- `SyncProvider` in `main.dart` sets `priorityModules: ScreenModules.accounts` (`{accounts, transactions}`).
- `ScreenModules.transactions` and `ScreenModules.statistics` require `{transactions, accounts, categories}`, `ScreenModules.budgets` requires `{budgets, transactions, categories, accounts}`, and `MainTabScreen`'s `+` button watches `ScreenModules.transactions`.
- Consequently, on startup `AccountListScreen` becomes `ready` from cache immediately while `categories` and `budgets` are deferred to Stage 2 network loading, causing `AppLoadingView` to appear when switching to Budgets or Transactions.

## Goals / Non-Goals

**Goals:**
- Hydrate all four primary-tab modules (`accounts`, `transactions`, `categories`, `budgets`) from local startup cache on cold start so switching among Accounts, Budgets, Transactions, and Statistics renders immediately without `AppLoadingView`.
- Ensure cold/cache-miss or Web startups load all four primary-tab modules concurrently in Stage 1 before `recurring` and `cashFlow` in Stage 2.
- Keep `CategoryProvider` and `BudgetProvider` cache snapshots synchronized after initial loads, `sync_logs` background refreshes, and local mutations.

**Non-Goals:**
- Caching `recurring` or `cashFlow` (they live on secondary drawer/sub-routes, not the 4 bottom/primary tabs).
- Changing `Budget.toMap()` / `Category.toMap()` wire format or Supabase schemas/migrations.
- Modifying `AppDataStateView` or screen UI layouts.

## Decisions

### 1. Expand `StartupCacheService` with `categories.json` and `budgets.json`
- **Decision**: Add `CachedCategoriesSnapshot` / `CachedBudgetsSnapshot` and `readCategories`/`writeCategories` + `readBudgets`/`writeBudgets` to `StartupCacheService` following the exact validation pattern of `readAccounts`/`writeAccounts` (`version == schemaVersion`, `userId` match, collection type check, corrupt-file deletion).
- **Rationale**: `categories` and `budgets` are tiny datasets (typically tens of rows) already serialized cleanly by `Category.toMap()` / `Category.fromMap()` and `Budget.toMap()` / `Budget.fromMap()`. Direct JSON encode/decode on the main isolate avoids isolate spawn overhead (unlike large `transactions` lists).
- **Alternative considered**: Combining `categories` and `budgets` into a single JSON file. Rejected because `SyncProvider` tracks per-module `sync_logs` timestamps (`SyncModule.categories` and `SyncModule.budgets`) independently, so separate files keep partial corruption recovery and per-module persistence clean.

### 2. Add `hydrateFromCache` and `persistCache` to `CategoryProvider` and `BudgetProvider`
- **Decision**: Mirror `TransactionProvider`'s pattern in both `CategoryProvider` and `BudgetProvider`: inject optional `StartupCacheService? cacheService`, store `_cachedSyncedAt` and `_hydratedUserId`, hydrate with `_isLoading` and user-mismatch guards, sort by `sortOrder` on hydration, and call `_scheduleCachePersist()` only after successful DB persistence in `init()` and every mutating method (`add*`, `update*`, `delete*`, `reorder*`).
- **Rationale**: Prevents failed optimistic mutations from polluting the local cache and keeps cache behavior consistent across all 4 cached providers.
- **Alternative considered**: Persisting only during `SyncProvider.onModuleSynced`. Rejected because local edits made before app termination wouldn't appear on the next cold start until remote `sync_logs` triggers a re-fetch.

### 3. Introduce `ScreenModules.primaryTabs` as `priorityModules`
- **Decision**: Define `ScreenModules.primaryTabs = {SyncModule.accounts, SyncModule.transactions, SyncModule.categories, SyncModule.budgets}` in `sync_provider.dart` and pass it to `SyncProvider.priorityModules` in `main.dart`, while updating `hydrateCache` and `onModuleSynced` to cover all 4 modules.
- **Rationale**: Keeps `ScreenModules.accounts` intact for `AccountListScreen` / `TradeTrackerScreen` readiness checks while clearly expressing that Stage 1 serves all 4 primary navigation tabs. `recurring` and `cashFlow` remain in Stage 2 so they do not contend with primary-tab network queries on cache miss.

## Risks / Trade-offs

- **Slightly more Stage 1 queries on cache miss / Flutter Web** → Mitigated because `categories` and `budgets` are single-query, small-payload tables; loading them concurrently in Stage 1 avoids a sequential round-trip stall after `accounts`/`transactions` finish.
- **Stale cache if `Budget.fromMap` / `Category.fromMap` mismatches `toMap()`** → Mitigated by keeping existing `toMap`/`fromMap` formats untouched and adding unit tests verifying full field round-trips for both models.
