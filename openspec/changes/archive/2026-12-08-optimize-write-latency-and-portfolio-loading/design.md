# Design

## Context

See `proposal.md` for the production Supabase log findings and motivation.
Key architectural constraints in Money Vibe:
- Cloud-first Flutter app backed by Supabase Postgres (`DatabaseRepository` -> `SupabaseRepository` + adapters); no SQLite.
- State management uses `Provider` (`SyncProvider`, `AccountProvider`, `TransactionProvider`, `CategoryProvider`, `BudgetProvider`, `RecurringTransactionProvider`, `CashFlowForecastProvider`).
- Cross-device consistency uses `public.sync_logs(user_id, module_name, last_updated_at)` maintained by Postgres `AFTER INSERT OR UPDATE OR DELETE` triggers (`touch_sync_log`).
- Local startup cache (`StartupCacheService`) stores JSON snapshots + `syncedAt` timestamps per user on IO files and Web IndexedDB.
- Device local `DateTime` values are serialized as ISO8601 without timezone conversion; `transactions.tags` must never be used; new/modified Postgres functions must enforce `auth.uid()` and explicitly `GRANT EXECUTE ... TO authenticated, service_role`.
- UI files must adhere to `docs/design.md` and `AGENTS.md` (screens under 800 lines, shared widgets/tokens only).

## Goals / Non-Goals

**Goals:**
- Eliminate self-write `sync_logs` echo reloads across all primary-tab and portfolio writes without breaking multi-device sync.
- Reduce portfolio detail entry from ~7+ DB queries + N+1 PATCHes to 0 upfront DB queries + 1 single batch RPC (only when values changed).
- Reduce stock buy/sell from 3 sequential DB round-trips (+ unnecessary Finnhub profile lookup) to 1 atomic Postgres RPC round-trip.
- Make standard transaction create/update feel instantaneous via optimistic save + background persistence with guaranteed rollback and root-level error notification.
- Prevent stalled PostgREST writes (e.g., around PostgREST Warp's 60s idle keep-alive timeout) from hanging indefinitely while never auto-retrying non-idempotent writes.

**Non-Goals:**
- Replacing Supabase or adding a local SQLite database.
- Implementing cursor/delta pagination for transactions (once self-write echo is gone, full reloads only happen when another device actually modifies transactions).
- Batching external Finnhub/Yahoo HTTP calls into a new backend aggregator service.
- Changing any visual layout or design-system primitives.

## Decisions

### 1. Server-Acknowledged Local Timestamp Advancement (Self-Write Echo Suppression)

**Decision:** Add a `markLocalMutation(Set<SyncModule> modules)` hook on `SyncProvider` (wired from `main.dart` into providers via lightweight callbacks). After a provider's Supabase write succeeds, it invokes the hook (non-blocking / fire-and-forget) to fetch the latest server `last_updated_at` for the affected module(s) from `sync_logs` (or receive it directly from the new portfolio RPCs' return value) and advance `SyncProvider._localTimestamps[module]` plus the module's cached `syncedAt` (only if newer than current).

**Why:**
- Using the **server's** `sync_logs.last_updated_at` (never `DateTime.now()` from the client) avoids clock-skew bugs where a client clock ahead of Postgres would permanently mask edits from another device.
- `GET /rest/v1/sync_logs?select=module_name,last_updated_at&user_id=eq.<uid>&module_name=in.(...)` is a tiny indexed lookup (~100 bytes) that runs asynchronously after the write succeeds and saves downloading 3,000–4,000 transactions (4 pages) or 7 portfolio tables on the next `checkAndSync()` or cold launch.
- For our new RPCs (`batch_update_holding_market_data`, `execute_stock_buy`, `execute_stock_sell`), the Postgres function can return the updated `sync_logs` timestamp(s) directly in its JSON response—zero extra round-trip!
- If the background timestamp read fails (e.g., transient network drop), we keep the old `_localTimestamps` value; the worst case is one safe reconciliation reload later.

**Alternatives Considered:**
- *Client-side `DateTime.now()`*: Rejected due to device clock skew risking missed multi-device updates.
- *Client mutation ID / device ID column in `sync_logs`*: Over-engineered for a single-user multi-device app and requires altering all triggers and tables.

### 2. Decoupling Secondary Portfolio Loads from Core Account Reloads

**Decision:** Track `_hasLoadedSecondaryData` in `AccountProvider` and parameterize `_load({required bool refreshExchangeRate, required bool reloadSecondary})`:
- `init()` (first load) and `reload()` (full manual refresh / restore) pass `reloadSecondary: true`.
- `reloadPersistedData({bool includeSecondary = false})` defaults to `includeSecondary: !_hasLoadedSecondaryData` when called for `SyncModule.accounts`-only refreshes or transfer-cash refreshes, and `includeSecondary: true` when `SyncProvider` refreshes due to `SyncModule.portfolio` changing.
- In `SyncProvider`, pass the changed child module set (or separate `SyncModule.accounts` vs `SyncModule.portfolio` refresher callbacks) so an `accounts`-only change does not trigger 5 secondary portfolio queries (`stock_trades`, `stock_purchases`, `portfolio_annual_reports`, `portfolio_investment_plans`, `portfolio_allocation_targets`).

**Why:** Production logs showed those 5 secondary tables being fetched 8 times (40 requests) in a few minutes solely because `accounts` exchange rates or `PortfolioDetailScreen` triggered `reloadPersistedData()`.

### 3. Fast Portfolio Entry & Stored-Logo Short-Circuit

**Decision:**
- Split `PortfolioDetailScreen`'s refresh into `_refreshPrices({bool reloadFromDb = false})`:
  - `initState` calls `_refreshPrices(reloadFromDb: false)`, immediately using already-hydrated `AccountProvider` holdings and starting external quote + FX fetches without awaiting `reloadPersistedData()`.
  - Explicit pull-to-refresh and the Web refresh button call `_refreshPrices(reloadFromDb: true)` so manual refresh still pulls fresh DB state.
- In `_enrichHoldingWithProfile`: if `fallbackLogoUrl.isNotEmpty && _logoStorageService.isStoredLogoUrl(fallbackLogoUrl)` (and ticker is unchanged when editing), return immediately without calling `_priceService.fetchProfile(...)` or `mirrorLogo`.

**Why:** Eliminates both the 7-query DB waterfall on every portfolio open and the blocking Finnhub API call on every buy/edit of an existing holding.

### 4. Single-RPC Batch Market Data & Atomic Buy/Sell RPCs

**Decision:** Create a new Supabase migration (`supabase/migrations/<timestamp>_portfolio_rpcs_and_trigger_fastpath.sql`) with:
1. `batch_update_holding_market_data(p_portfolio_id text, p_holdings jsonb, p_exchange_rate double precision DEFAULT NULL) RETURNS jsonb`:
   - Uses `SECURITY INVOKER` (RLS + explicit `user_id = auth.uid()` checks) with `SET search_path = ''`.
   - Updates `portfolio_holdings` (`price_usd`, `logo_url`, `peak_profit_pct`) in a single `UPDATE ... FROM jsonb_to_recordset(p_holdings)` statement, and optionally updates `accounts.exchange_rate` if `p_exchange_rate IS NOT NULL`.
   - Returns `{ "accounts_synced_at": ..., "portfolio_synced_at": ... }` from `public.sync_logs` so the client advances local timestamps with 0 extra round-trips.
2. `execute_stock_buy(p_purchase jsonb, p_holding jsonb, p_is_new_holding boolean, p_new_cash_balance double precision) RETURNS jsonb`:
   - Validates `auth.uid()` ownership of the portfolio account, inserts into `public.stock_purchases`, updates `public.accounts.cash_balance`, and inserts or updates `public.portfolio_holdings` in one Postgres transaction.
   - Returns updated `sync_logs` timestamps.
3. `execute_stock_sell(p_trade jsonb, p_holding_id text, p_is_full_sell boolean, p_remaining_shares double precision, p_remaining_cost_basis_usd double precision, p_peak_profit_pct double precision, p_new_cash_balance double precision) RETURNS jsonb`:
   - Inserts into `public.stock_trades`, updates `public.accounts.cash_balance`, and either deletes or updates `public.portfolio_holdings` in one Postgres transaction.
   - Returns updated `sync_logs` timestamps.
4. Fast-path short-circuit in `public.sync_transfer_portfolio_cash()`:
   - For `INSERT` where `NEW.type NOT IN ('transfer', 'exchange')`, set `NEW.portfolio_cash_applied := false; RETURN NEW;` immediately before running the `SELECT EXISTS (... FROM accounts JOIN accounts ...)` query.
5. Explicit `GRANT EXECUTE ON FUNCTION ... TO authenticated, service_role;` for all new RPC functions.

**In `AccountProvider.updatePortfolioMarketData`**:
- Filter `updatedHoldings` to holdings whose `priceUsd`, `logoUrl`, or `peakProfitPct` actually changed. If nothing changed and `exchangeRate` is unchanged, skip the RPC completely.
- Update memory + quote cache + `notifyListeners()` immediately; return control to `PortfolioDetailScreen` so `_isRefreshing` stops right away, while persisting the batch RPC via serialized `_activeMarketDataUpdate` queue (so concurrent refreshes stay ordered and errors are logged cleanly).

### 5. Optimistic Transaction Save UX & Bounded Write Timeout

**Decision:**
- Add a global `GlobalKey<ScaffoldMessengerState>` (`rootScaffoldMessengerKey`) on `MaterialApp.router` in `lib/main.dart` so background write failures can display a `SnackBar` after `TransactionFormScreen` has already popped.
- In `TransactionFormScreen._save()`:
  - Keep all synchronous validation (amount, account, debt account, adjustment delta, conversion) before any state mutation.
  - When `widget.onSaved == null`: invoke `txProvider.addTransaction(tx)` / `updateTransaction(tx)` **without awaiting** before closing the form, close keyboard and `Navigator.pop(context)` immediately, and attach `.catchError((e) => showRootErrorSnackBar(userErrorMessage(e, action: 'บันทึก')))` so rollback (already implemented in `TransactionProvider`) + user feedback are guaranteed.
  - When `widget.onSaved != null` (e.g., recurring occurrence completion): keep the existing `await` behavior so `onSaved(tx.id)` never fires for a transaction that failed to persist.
- In `SupabaseRetryHttpClient`:
  - Add `writeAttemptTimeout` (default `Duration(seconds: 15)`) applied to non-idempotent `/rest/v1/` requests (`POST`, `PATCH`, `PUT`, `DELETE`).
  - Keep `isRetriableRequest` strictly limited to `GET`/`HEAD` so writes NEVER auto-retry (avoiding duplicate inserts).

## Risks / Trade-offs

- **[Risk] User closes the app within 200ms after optimistic transaction save before background `POST` finishes** -> **Mitigation**: `POST /rest/v1/transactions` to Singapore takes ~150–300ms and completes well before the OS suspends the app; if the app is force-killed mid-flight, the startup cache is only persisted *after* `await _db.insertTransaction(tx)` succeeds, so local cache never diverges from server truth.
- **[Risk] Background optimistic save fails while user is already on another screen** -> **Mitigation**: `TransactionProvider` automatically rolls back `_transactions` and notifies listeners (reverting list/balances), and `rootScaffoldMessengerKey` displays a clear error `SnackBar` regardless of the active route.
- **[Risk] `batch_update_holding_market_data` RPC called before migration is pushed to Supabase** -> **Mitigation**: Apply migration with `supabase db push` before releasing the updated app build (standard deployment order in `AGENTS.md`).
- **[Risk] `touch_sync_log` trigger runs `FOR EACH ROW` inside `batch_update_holding_market_data`** -> **Mitigation**: Because all rows update inside a single Postgres transaction and single connection (instead of 20 concurrent HTTP connections), there is zero cross-connection row-lock contention on `sync_logs`.
- **[Risk] `PortfolioDetailScreen` or `TransactionFormScreen` exceeding 800-line limit** -> **Mitigation**: Both changes *reduce* or keep code size nearly flat in screen files; business logic lives in `AccountProvider`, `TransactionProvider`, `SyncProvider`, and Supabase adapters.

## Migration Plan

1. Author `supabase/migrations/<timestamp>_portfolio_rpcs_and_trigger_fastpath.sql` and apply via `supabase db push` (or verify against local/staging Supabase).
2. Implement Dart repository/adapter RPC methods, `SupabaseRetryHttpClient` write timeout, `SyncProvider` local-mutation timestamp advancement, `AccountProvider` secondary-load decoupling and RPC calls, `PortfolioDetailScreen` fast entry and stored-logo short-circuit, and `TransactionFormScreen` optimistic save + root messenger.
3. Add comprehensive unit tests under `test/` and run `dart format .` + `./tool/verify.sh`.
4. **Rollback**: The new RPC functions are strictly additive and do not alter table schemas or drop existing REST endpoints; reverting the Flutter client immediately restores previous REST behavior without requiring a destructive DB rollback.
