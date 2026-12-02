# Tasks

## 1. Expand StartupCacheService for categories and budgets

- [x] 1.1 Add `CachedCategoriesSnapshot`, `CachedBudgetsSnapshot`, `readCategories`, `writeCategories`, `readBudgets`, and `writeBudgets` to `lib/services/startup_cache_service.dart` with schema-version and user-ID validation and corrupt-file cleanup, verified by round-trip, user-isolation, corrupt-JSON, and version-mismatch unit tests in `test/startup_cache_service_test.dart`.

## 2. Add cache hydration and maintenance to CategoryProvider and BudgetProvider

- [x] 2.1 Add `hydrateFromCache`, `persistCache`, and post-persistence cache writes on `init` and category CRUD/reorder mutations in `lib/providers/category_provider.dart`, verified by `flutter analyze` and provider behavior checks.
- [x] 2.2 Add `hydrateFromCache`, `persistCache`, and post-persistence cache writes on `init` and budget CRUD/transfer/reorder mutations in `lib/providers/budget_provider.dart`, verified by `flutter analyze` and provider behavior checks.

## 3. Wire primary-tab priority modules and cache callbacks

- [x] 3.1 Add `ScreenModules.primaryTabs` (`accounts`, `transactions`, `categories`, `budgets`) in `lib/providers/sync_provider.dart` and update `lib/main.dart` to use `priorityModules: ScreenModules.primaryTabs`, hydrate all 4 primary-tab caches in `hydrateCache`, and persist `categories` / `budgets` in `onModuleSynced`, verified by unit tests in `test/sync_provider_test.dart` covering 4-module cache hit, selective remote refresh, and Stage 1 vs Stage 2 ordering on cache miss.

## 4. Verification

- [x] 4.1 Run `dart format .` and confirm `./tool/verify.sh` exits 0 across `dart format --output=none --set-exit-if-changed .`, `flutter analyze`, `./tool/check_design.sh`, and `flutter test`.
