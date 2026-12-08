# Proposal

## Why

Even with the local startup cache speeding up cold launches on primary tabs, production Supabase logs show that everyday flows—adding a transaction and opening or trading in a stock portfolio—still feel sluggish. The logs reveal three root causes in the application architecture rather than Supabase Free Tier capacity: (1) local writes advance `sync_logs` without updating the client's local/cached timestamp, causing "self-write echo" loops that repeatedly re-download 3,000–4,000 transactions and 7 portfolio tables; (2) opening `PortfolioDetailScreen` forces a full persisted reload and N+1 market-data `PATCH`es, while buy/sell/edit flows block on unnecessary Finnhub profile calls and 3 sequential Supabase round-trips; and (3) `TransactionFormScreen` blocks the UI waiting for `POST`/`PATCH` completion (which also lacks a bounded timeout against PostgREST's 60s idle socket teardown).

## What Changes

- **Eliminate Self-Write Echo & Redundant Secondary Reloads**:
  - Update `SyncProvider`'s local timestamp and the module's startup-cache `syncedAt` timestamp (using the server-acknowledged `sync_logs` timestamp) after local mutations succeed, preventing subsequent `checkAndSync()` or cold starts from re-downloading unchanged datasets.
  - Decouple core account/holding updates (such as FX rate updates or market-price updates) from triggering redundant reloads of the five secondary portfolio datasets (`stock_trades`, `stock_purchases`, `portfolio_annual_reports`, `portfolio_investment_plans`, `portfolio_allocation_targets`) unless the `portfolio` module actually needs a secondary refresh.
- **Fast Portfolio Entry, Non-Blocking Market Sync & Atomic Trade RPCs**:
  - Open `PortfolioDetailScreen` using already-hydrated in-memory/cached holdings and start fetching market quotes immediately without awaiting `reloadPersistedData()` upfront.
  - Skip calling Finnhub `/stock/profile2` inside `_enrichHoldingWithProfile` when the holding already has a stored logo URL (or when the ticker is unchanged with an existing stored logo), avoiding unnecessary external API latency during buy/edit saves.
  - Replace N+1 per-holding `PATCH /portfolio_holdings` calls during market-data refresh with a single Supabase RPC (`batch_update_holding_market_data`), and clear the UI refreshing indicator as soon as in-memory state updates while persisting to Supabase cleanly.
  - Replace the 3 sequential Supabase calls in `buyHolding` and `sellHolding` with atomic single-round-trip Postgres RPCs (`execute_stock_buy`, `execute_stock_sell`) so buy/sell saves take 1 round-trip and cannot leave partial state on failure.
- **Optimistic Transaction Save UX & Write Timeout Protection**:
  - Update `TransactionFormScreen` so standard transaction create/update saves close the form immediately after optimistic in-memory update while persisting to Supabase in the background; if persistence fails, roll back in-memory state and surface an error `SnackBar` on the root `ScaffoldMessenger`. Preserve safe handling for callers that pass `onSaved` (e.g., recurring occurrence completion).
  - Enforce a bounded timeout on non-idempotent Supabase REST write requests (`POST`, `PATCH`, `PUT`, `DELETE`, and `/rest/v1/rpc/...`) in `SupabaseRetryHttpClient` while strictly keeping auto-retry disabled for writes so stalled/stale sockets fail fast instead of hanging.

### Out of Scope

- Upgrading Supabase tier, migrating away from Supabase, or re-introducing SQLite.
- Changing external stock price providers (Finnhub/Yahoo) or batching the `yahoo-quote` Edge Function.
- Redesigning UI layouts, colors, typography, or adding new shared design-system components.
- Implementing incremental/delta transaction sync (e.g., `updated_at > cursor` pagination); eliminating self-write echo already avoids redundant full downloads on the active device.

## Capabilities

### New Capabilities

- `optimistic-transaction-writes`: Non-blocking optimistic transaction save flow with background persistence, automatic rollback on failure, root-level error feedback, and safe coordination for callers requiring post-save callbacks.
- `portfolio-fast-load-and-atomic-trades`: Fast portfolio screen entry without upfront blocking reloads, stored-logo short-circuiting for profile lookups, single-RPC batch market-data persistence, and single-RPC atomic stock buy/sell execution.

### Modified Capabilities

- `initial-data-loading`: Extend HTTP client resilience with bounded timeouts (no auto-retry) for non-idempotent REST writes, prevent self-write `sync_logs` echo from triggering redundant reloads, and avoid re-fetching secondary portfolio datasets on non-secondary account/market updates.
- `local-startup-cache`: Advance the cached module's `syncedAt` timestamp alongside local mutation cache updates so the device's own writes do not invalidate its startup cache on the next revalidation or cold start.

## Impact

- **Supabase Schema / Migrations**: Adds a new migration in `supabase/migrations/` defining Postgres RPC functions (`batch_update_holding_market_data`, `execute_stock_buy`, `execute_stock_sell`, and a lightweight helper or return value for server `sync_logs` timestamp if needed) with `SECURITY INVOKER` / `auth.uid()` enforcement and explicit `GRANT EXECUTE ... TO authenticated, service_role`. Also adds a quick short-circuit in `sync_transfer_portfolio_cash()` for non-transfer/non-exchange transaction types. No new tables are created and `transactions.tags` remains unused.
- **Dart / Flutter Code**:
  - `lib/services/supabase_retry_http_client.dart`
  - `lib/repositories/database_repository.dart`, `lib/repositories/supabase_repository.dart`, and adapters (`portfolio_adapter.dart`, `stock_purchase_adapter.dart`, `stock_trade_adapter.dart`, `transaction_adapter.dart`, `account_adapter.dart`)
  - `lib/providers/sync_provider.dart`, `lib/providers/transaction_provider.dart`, `lib/providers/account_provider.dart`
  - `lib/screens/transaction/transaction_form_screen.dart`
  - `lib/screens/account/portfolio_detail_screen.dart`
  - `lib/main.dart` (wiring local-write sync timestamp notification and root error messenger)
- **UI Design Governance (`docs/design.md`)**: No visual/layout redesign; preserves existing screens, shared widgets, and line-count limits (< 800 lines per screen).
- **Automated Tests**: Requires unit tests under `test/` covering write timeout without retry, self-write echo suppression and cache `syncedAt` advancement, secondary portfolio reload decoupling, optimistic transaction save rollback and error reporting, stored-logo profile short-circuit, and atomic/batch portfolio RPC repository/provider flows, plus `./tool/verify.sh` passing cleanly.
