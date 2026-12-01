# Design

## Context

See `proposal.md` for motivation and observed timings from production Supabase API logs (`supabase_logs.csv`).

Current startup flow in `lib/main.dart`:
1. `DatabaseManager.init()` initializes `SupabaseRepository` (and Supabase client).
2. `AuthProvider.init()` reads `client.auth.currentSession`, then **awaits** `_refreshAccount()` (`client.auth.getUser()` followed sequentially by `client.rpc('has_password')`) before returning to `main()`.
3. Only after `AuthProvider.init()` finishes does `main()` start `_startInitialLoad(syncProvider)`.
4. `SyncProvider.initialize()` runs Stage 1 (`accounts` + `transactions`) concurrently with reading `sync_logs` (`before`).
   - `SupabaseTransactionAdapter.getTransactions()` calls `.select().eq('user_id', ...).order('date_time', ascending: false).order('id').range(0, 999).count(CountOption.exact)` — wait: note in logs `order=date_time.desc.nullslast,id.desc.nullslast` or ascending `id`; there is no composite index on `(user_id, date_time DESC, id)` and `select()` defaults to `*` (which includes `tags`, `created_at`, `updated_at`, `user_id`, etc.).
   - `AccountProvider._loadData()` fires `unawaited(_refreshForeignExchangeRates())` while `SyncProvider` is still between `before` and `after` `sync_logs` reads; when an FX rate changes, `PATCH /rest/v1/accounts` updates `sync_logs`, causing `SyncProvider._initialize()` to detect `after['accounts'] > before['accounts']` and run `AccountProvider.reloadPersistedData()` (which re-fetches `accounts`, `portfolio_holdings`, and all 5 secondary portfolio tables).
5. Because no local cache exists, every OS cold start after hours of inactivity blocks `AccountListScreen` on `AppLoadingView` until `accounts` + `portfolio_holdings` + all pages of `transactions` finish downloading from Supabase.

Project constraints (`AGENTS.md`):
- Must remain **Supabase-only**; SQLite / Drift must NOT be reintroduced.
- Must NOT select or write the `transactions.tags` column.
- DateTimes must remain local-time ISO8601 strings without timezone conversion.

## Goals / Non-Goals

**Goals:**
- Reduce cold-start time to interactive first screen (`AccountListScreen`) from ~19.6s to near-instant (<0.5s) when a valid local snapshot exists, and dramatically faster even on cache miss (first login / new device).
- Eliminate Postgres cold-cache full sort + exact-count scan overhead on `transactions`.
- Eliminate sequential blocking `getUser()` + `has_password` RPCs on the startup critical path.
- Eliminate duplicate post-init `accounts` + secondary portfolio reloads triggered by startup FX rate updates.
- Keep local cache safe across multi-device edits (`sync_logs` Stale-While-Revalidate), user switches, sign-out, account deletion, and Web builds.

**Non-Goals:**
- Adding offline write support or offline mutation queues (writes still require Supabase).
- Caching Stage 2 secondary modules (`budgets`, `categories`, `recurring`, `cashFlow`) in this change (can be added later on the same pattern if needed; Stage 1 covers the landing screen).
- Changing `AccountListScreen` balance calculation architecture (client-side calculation from `accounts` + `transactions` stays intact).

## Decisions

### Decision 1: Composite Index on `public.transactions`
Create a new Supabase migration `supabase/migrations/<timestamp>_add_transactions_user_date_id_index.sql`:
```sql
CREATE INDEX IF NOT EXISTS idx_transactions_user_date_id
ON public.transactions (user_id, date_time DESC, id DESC);
```
And align `SupabaseTransactionAdapter._transactionPage` ordering to `.order('date_time', ascending: false).order('id', ascending: false)` so Postgres can perform a direct backward index scan per `user_id` without sorting in memory/disk.
- **Alternative considered**: Keeping separate single-column indexes (`idx_transactions_user_id`, `idx_transactions_date_time`). Rejected because Postgres must merge/re-sort rows per user on cold cache, taking ~16.3s in production logs.

### Decision 2: Column Projection + Remove `CountOption.exact` in `SupabaseTransactionAdapter.getTransactions()`
- Replace `.select()` with an explicit column list matching `AppTransaction.fromMap`:
  `id, type, amount, account_id, category_id, to_account_id, date_time, note, to_amount, foreign_amount, foreign_currency`
  (explicitly excluding `tags`, `user_id`, `created_at`, `updated_at`, `portfolio_cash_applied`).
- Replace page-1 `.count(CountOption.exact)` with keyset/range pagination in batches or sequential/windowed `.range()` without `CountOption.exact`:
  - Fetch page 1 (`limit = 1000`). If `rows.length < 1000`, stop immediately (1 query, zero count scan).
  - If `rows.length == 1000`, fetch remaining pages using concurrent small batches (e.g., 3 pages at a time: offsets `1000, 2000, 3000`) until a batch returns a page with `< 1000` rows, instead of running an expensive `COUNT(*)` over all rows on page 1.
  - Note: For a typical user with 3,000–4,000 rows, batching 3 concurrent pages after page 1 finishes in 2 round-trips total (same round-trips as `count=exact`, but zero exact-count table/index scan overhead on Postgres).
- **Alternative considered**: Fetching a single huge `limit(10000)`. Rejected because Supabase PostgREST enforces a server-side `max_rows` cap (typically 1000), so pagination is mandatory.

### Decision 3: Non-Blocking `AuthProvider._refreshAccount()` on Startup
In `lib/providers/auth_provider.dart` inside `AuthProvider.init()`:
- Read `client.auth.currentSession`, assign `_user = session?.user`, check `returnToSettings`, and register `onAuthStateChange` listener synchronously/locally.
- Replace `if (_user != null) await _refreshAccount();` with `if (_user != null) unawaited(_refreshAccount());` (or `Timer.run(_refreshAccount)` after setting `_isInitialized = true`), while still ensuring `signInWithGoogle()` and explicit account-link flows can await `_refreshAccount()` when needed.
- **Why**: Settings screen is the only consumer of `_hasPassword` / `signInMethodsReady` (which already handles `isLoadingSignInMethods` state). Blocking `main()` before `SyncProvider.initialize()` wastes ~1–1.5s on every warm/cold start.
- **Note on expired JWT**: If the persisted session's access token is expired (>1h), `supabase_flutter` refreshes the token transparently on the first authenticated request or via auto-refresh. Running `SyncProvider.initialize()` immediately lets Stage 1 requests share or follow a single refresh cleanly without adding an extra sequential `getUser()` + `has_password` barrier in front of data loading.

### Decision 4: Defer FX Rate Refresh Until After Baseline Sync
In `lib/providers/account_provider.dart` and `lib/main.dart`:
- Do NOT fire `_refreshForeignExchangeRates()` inside `AccountProvider._loadData()` during initial startup (`AccountProvider.init()` can pass `refreshExchangeRate: false`, or expose `refreshForeignExchangeRates()` as a public method).
- Instead, trigger `unawaited(accountProvider.refreshForeignExchangeRates())` from `main.dart` (or `SyncProvider` post-initialize hook) **after** `syncProvider.initialize()` finishes recording `_localTimestamps` and `_hasBaseline = true` (and/or update `_localTimestamps[SyncModule.accounts]` or let normal background sync handle subsequent edits).
- Even cleaner: inside `AccountProvider._refreshExchangeRateFor`, after `updateAccountExchangeRate` succeeds, notify `SyncProvider` or refresh `accounts` timestamp via `onPersistedMutation` so the device that performed the FX `PATCH` doesn't immediately re-download `accounts` + 5 secondary portfolio tables on the next `checkAndSync()`.
- **Alternative considered**: Leaving `_refreshForeignExchangeRates()` inside `_loadData()` and ignoring `accounts` diffs in `SyncProvider`. Rejected because ignoring diffs would silently drop real edits made on other devices during startup.

### Decision 5: Non-SQLite Local Startup Cache (Stale-While-Revalidate)
Create `lib/services/startup_cache_service.dart` (using conditional export: IO implementation backed by `path_provider` `getApplicationSupportDirectory()` + `dart:io` `File`, and a no-op stub for `dart:html`/Web):

1. **Storage Layout (non-SQLite, JSON files)**:
   - Directory: `<appSupportDir>/startup_cache/v1/<userId>/`
   - Files:
     - `accounts.json`: `{ "version": 1, "userId": "...", "syncedAt": "<ISO8601|null>", "accounts": [...], "holdings": [...] }`
     - `transactions.json`: `{ "version": 1, "userId": "...", "syncedAt": "<ISO8601|null>", "transactions": [...] }`
   - Why JSON files in `ApplicationSupportDirectory` instead of `SharedPreferences`?
     - `transactions.json` for 3,000–5,000 rows is ~1–2 MB. `SharedPreferences` loads its entire key-value plist/XML into memory on every `getInstance()` call; keeping MBs of transaction history out of `SharedPreferences` keeps app settings fast and clean.
     - JSON serialization reuses existing `Account.toMap()`/`fromMap()`, `StockHolding.toMap()`/`fromMap()`, and `AppTransaction.toMap()`/`fromMap()` with zero new codegen or SQLite dependencies.
   - Atomic writes: write to `<file>.tmp` then rename to `<file>` to prevent half-written JSON if the OS kills the app mid-write.
   - Offload `jsonEncode`/`jsonDecode` of large lists (especially `transactions`) with `compute(...)` (or isolate) if payload size warrants it, keeping UI frame times smooth.

2. **Startup & Stale-While-Revalidate Flow**:
   - In `AccountProvider` and `TransactionProvider`:
     - Add `hydrateFromCache(String userId)` returning `Future<DateTime?>` (the cached `syncedAt` timestamp, or `null` on miss/error) that loads JSON into `_accounts`/`_holdings` or `_transactions` and notifies listeners.
     - Add cache write hooks whenever `_loadData()` / `init()` / `reload()` succeeds from Supabase (saving the fresh list + timestamp) and whenever local CRUD mutations succeed (`insert`/`update`/`delete` on accounts, holdings, or transactions).
   - In `SyncProvider`:
     - Accept optional cache hydrators (e.g., `Future<Map<SyncModule, DateTime?>> Function()? hydrateCache`) and cache timestamp persistence callbacks, keeping `SyncProvider` testable with pure in-memory fakes in `test/sync_provider_test.dart`.
     - During `SyncProvider.initialize()` when authenticated:
       1. First attempt cache hydration for priority modules (`accounts`, `transactions`).
       2. For each module that hydrated successfully (non-null data + cached `syncedAt`), mark `_readiness[module] = DataReadiness.ready` immediately (calling `notifyListeners()` so `AppDataStateView` skips `AppLoadingView` at once) and seed `_localTimestamps[module] = cachedSyncedAt`.
       3. Concurrently run:
          - Remote `getSyncLogs()` (`before`)
          - Normal full loads for any module that had a **cache miss** (Stage 1 miss before Stage 2, or Stage 2 modules as normal).
       4. Once `before` `sync_logs` returns:
          - For cached modules where `remoteTimestamp != null && (cachedSyncedAt == null || remoteTimestamp.isAfter(cachedSyncedAt))`, trigger a background refresh for that module and update its cached snapshot + `syncedAt`.
          - For cached modules where `remoteTimestamp == null || !remoteTimestamp.isAfter(cachedSyncedAt)`, **skip** downloading from Supabase altogether!
          - Set `_hasBaseline = true` and `_lastCheckTime = _now()`.
     - **Important edge case**: What if cached `syncedAt` is `null` (e.g., user edited locally or cache was written before `sync_logs` existed) or `sync_logs` has no row for that module yet?
       - If `sync_logs` has a row and cached `syncedAt` is `null`, refresh once to align with remote. If `sync_logs` has no row for the module and cache exists, trust cache and record baseline.
     - **Offline / network failure during background revalidation**:
       - Because cached modules are already `DataReadiness.ready`, a failed background `getSyncLogs()` or revalidation request MUST NOT flip an already-`ready` cached module back to `DataReadiness.failed` (matching the existing `SyncProvider` doc comment: "`ready` คือเคยโหลดสำเร็จแล้วอย่างน้อยหนึ่งครั้ง ส่วน `failed` ใช้เฉพาะ module ที่ยังไม่เคยโหลดสำเร็จ").

3. **Security, Isolation & Eviction**:
   - Cache directory is keyed by `userId`.
   - On `AuthProvider.signOut()`, `AuthProvider.deleteAccount()`, or user switch in `MyApp._authStateListener`, call `startupCacheService.clearUserCache(userId)` (or `clearAll()`) so no financial data lingers after sign-out.
   - On JSON parse/type error (corrupt or schema-mismatched file), delete the corrupt file and return cache miss so normal Supabase loading recovers seamlessly.

## Risks / Trade-offs

- **[Risk] Local cache shows briefly stale data if edited on another device while offline/closed** → **Mitigation**: `SyncProvider.initialize()` immediately checks `sync_logs` in the background on startup and refreshes any module whose `last_updated_at` advanced, updating UI via `notifyListeners()` seamlessly without showing `AppLoadingView`.
- **[Risk] Large JSON parse on main isolate during cold start causes brief frame jank** → **Mitigation**: Run JSON encode/decode via `compute()` for `transactions` when list/payload is non-trivial, and keep file IO async.
- **[Risk] Local mutation updates in-memory list + cache file, while Supabase `sync_logs` trigger updates `last_updated_at` to a slightly newer server timestamp** → **Mitigation**: On the next `checkAndSync()`, seeing a newer server `sync_logs` timestamp would cause one refresh if local `syncedAt` wasn't updated. To avoid unnecessary self-refreshes, mutations can either leave existing behavior (only affects next 30s+ check, not cold start) or record the mutation server/check sync cleanly. Even without special handling, cold start is already instant and `transactions` won't re-download unless a mutation actually happened since last sync.
- **[Risk] `AuthProvider._refreshAccount()` running unawaited might race with `SettingsScreen` opening immediately** → **Mitigation**: `SettingsScreen` already listens to `AuthProvider` and checks `isLoadingSignInMethods` (`!_signInMethodsReady && !_signInMethodsFailed`), displaying a loading indicator until `_refreshAccount()` finishes.
- **[Risk] `supabase db push` must be applied to the remote project for the composite index to take effect** → **Mitigation**: Document `supabase db push` clearly in `tasks.md` and Migration Plan.

## Migration Plan

1. Create migration `supabase/migrations/<timestamp>_add_transactions_user_date_id_index.sql` with `CREATE INDEX IF NOT EXISTS idx_transactions_user_date_id ON public.transactions (user_id, date_time DESC, id DESC);`.
2. Apply migration to Supabase using `supabase db push`.
3. Rollback: `DROP INDEX IF EXISTS public.idx_transactions_user_date_id;` and disable/clear startup cache via schema version bump or feature toggle if needed.
