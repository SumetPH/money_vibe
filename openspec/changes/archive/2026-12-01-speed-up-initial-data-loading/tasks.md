# Tasks

## 1. SyncProvider Optimization

- [x] 1.1 Update `SyncProvider._loadModules()` in `lib/providers/sync_provider.dart` to notify listeners immediately as each module finishes (`ready` or `failed`, guarded by `generation == _generation`), and verify existing tests in `test/sync_provider_test.dart` pass.
- [x] 1.2 Add `priorityModules` support to `SyncProvider` (`Set<SyncModule> priorityModules = const {}`) so `initialize()` marks all registered modules `loading` upfront, runs Stage 1 (`priorityModules`) before Stage 2 (remaining modules), and keeps single-stage loading when `priorityModules` is empty; verify with unit tests in `test/sync_provider_test.dart`.
- [x] 1.3 Overlap the initial `before` `_readRemoteLogs()` call concurrently with Stage 1 in `SyncProvider._initialize()` with safe error capture (no unhandled async errors if `before` fails before awaiting), preserving `before`/`after` diff detection and error propagation; verify with unit tests in `test/sync_provider_test.dart` covering concurrent start, mid-load mutation refresh, and `getSyncLogs` failure.

## 2. AccountProvider Core-First Loading

- [x] 2.1 Refactor `AccountProvider._loadData()` in `lib/providers/account_provider.dart` to await only `_db.getAccounts()` and `_db.getPortfolioHoldings()` for core readiness before `_setLoading(false)` completes, and confirm `AccountProvider.init()` and `reloadPersistedData()` complete without awaiting secondary portfolio tables.
- [x] 2.2 Extract `_loadSecondaryPortfolioData(int loadVersion)` in `lib/providers/account_provider.dart` to fetch `getStockTrades()`, `getStockPurchases()`, `getPortfolioAnnualReports()`, `getInvestmentPlanMonthStatuses()`, and `getPortfolioAllocationTargets()` asynchronously after core load, guarded by a monotonic `_secondaryLoadVersion` incremented on every secondary load start and local mutation of those 5 datasets so stale responses are discarded cleanly; verify with `flutter analyze lib/providers/account_provider.dart`.

## 3. Wiring & Verification

- [x] 3.1 Pass `priorityModules: ScreenModules.accounts` when constructing `SyncProvider` in `lib/main.dart`, and verify `flutter analyze` passes cleanly on `lib/main.dart`, `lib/providers/sync_provider.dart`, and `lib/providers/account_provider.dart`.
- [x] 3.2 Run `dart format .`, `tool/check_design.sh`, and `flutter test test/sync_provider_test.dart` to confirm formatting, design compliance, and all `SyncProvider` tests pass.
