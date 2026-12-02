# Proposal

## Why

Currently, local startup cache hydration and Stage 1 priority loading cover only `accounts` and `transactions`. As a result, when the app starts with a warm cache (or on cold network start), the initial Accounts tab renders immediately without a loading indicator, whereas switching to Budgets, Transactions, or Statistics (or using the `+` transaction button) still triggers `AppLoadingView` because those tabs also require `categories` and `budgets`.

## What Changes

- Expand the non-SQLite local startup cache (`StartupCacheService`) to persist and hydrate `categories` and `budgets` alongside `accounts` and `transactions`.
- Add cache hydration, initial load persistence, and post-mutation cache updates in `CategoryProvider` and `BudgetProvider` (matching `TransactionProvider` and `AccountProvider`).
- Expand Stage 1 priority modules (`ScreenModules.primaryTabs`) in `SyncProvider` and `main.dart` to include `accounts`, `transactions`, `categories`, and `budgets`, keeping `recurring` and `cashFlow` in Stage 2.
- **Out of scope**: Caching `recurring` or `cashFlow` datasets, modifying Supabase database schema/migrations, or changing UI layouts/design tokens.

## Capabilities

### New Capabilities

### Modified Capabilities
- `local-startup-cache`: Extend versioned per-user snapshot storage, cold-start hydration, stale-while-revalidate sync, and post-mutation cache maintenance to include `categories` and `budgets`.
- `initial-data-loading`: Expand Stage 1 priority modules and cache-aware priority initialization to cover all four primary-tab modules (`accounts`, `transactions`, `categories`, `budgets`), keeping secondary screens (`recurring`, `cashFlow`) in Stage 2.

## Impact

- **Code**: `lib/services/startup_cache_service.dart`, `lib/providers/category_provider.dart`, `lib/providers/budget_provider.dart`, `lib/providers/sync_provider.dart`, `lib/main.dart`.
- **Supabase / Migrations**: None (read/write behavior and `sync_logs` contract unchanged).
- **UI Design Governance**: None (`AppDataStateView`, `MainTabScreen`, and screen layouts remain unchanged).
- **Automated Tests**: Add unit tests in `test/startup_cache_service_test.dart` and `test/sync_provider_test.dart`, and verify via `./tool/verify.sh`.
