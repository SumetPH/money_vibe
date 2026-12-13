# initial-data-loading Specification

## Purpose

Ensures the application exits the initial loading screen as quickly as possible by prioritizing first-screen data, notifying module readiness progressively, overlapping sync metadata checks, and deferring secondary portfolio datasets.

## Requirements

### Requirement: Progressive per-module readiness notification
The sync coordinator SHALL update each module's readiness state and notify listeners as soon as that individual module finishes loading or fails, without waiting for unrelated concurrent modules to complete.

#### Scenario: Priority modules finish before slower modules
- **WHEN** `accounts` and `transactions` finish loading while `budgets` and `recurring` are still in flight
- **THEN** the readiness state for `accounts` and `transactions` immediately transitions to `ready` and listeners are notified before the remaining modules complete

#### Scenario: Stale generation completion is ignored
- **WHEN** a module loader completes after a user reset has incremented the sync generation
- **THEN** the stale completion does not mark the new generation's module as `ready` or `failed`

### Requirement: Two-stage prioritized initial load
When priority modules are configured, the sync coordinator SHALL mark all registered modules as `loading` upfront, load the priority modules covering the four primary tabs (`accounts`, `transactions`, `categories`, `budgets`) in Stage 1, and start loading secondary modules (`recurring`, `cashFlow`) only after the priority stage settles. When no priority modules are configured, all modules SHALL load together in a single stage.

#### Scenario: Priority modules load before secondary modules
- **WHEN** `initialize()` runs with `priorityModules` set to the primary-tab modules (`accounts`, `transactions`, `categories`, `budgets`) and no cache hit
- **THEN** all registered modules enter `loading` state immediately, `accounts`, `transactions`, `categories`, and `budgets` start loading concurrently in Stage 1, and `recurring` and `cashFlow` do not start until Stage 1 finishes

#### Scenario: Default unprioritized initialization remains single-stage
- **WHEN** `initialize()` runs without any configured `priorityModules`
- **THEN** all registered module loaders start concurrently in a single stage

### Requirement: Non-blocking initial sync-log checkpoint
During authenticated initialization, the sync coordinator SHALL start reading the initial `sync_logs` (`before`) checkpoint concurrently with Stage 1 data loading rather than awaiting the checkpoint before starting loaders, while preserving `before`/`after` change detection and error propagation.

#### Scenario: Loader starts immediately without waiting for sync_logs
- **WHEN** `initialize()` begins while `getSyncLogs()` is still pending
- **THEN** Stage 1 module loaders start immediately without waiting for the initial `getSyncLogs()` call to resolve

#### Scenario: Concurrent mutation during load is still refreshed
- **WHEN** a module's `sync_logs` timestamp advances between the `before` read and the `after` read while Stage 1 or Stage 2 loaders run
- **THEN** the coordinator detects the newer timestamp and triggers that module's refresher after loading completes

#### Scenario: Initial sync_logs failure is handled cleanly
- **WHEN** the concurrent `before` `getSyncLogs()` read throws an error
- **THEN** the error is captured without causing an unhandled async exception and propagates after the active loading stage awaits it

### Requirement: Core-first account loading
The account state provider SHALL await only core account and portfolio holding datasets (`accounts` and `portfolio_holdings`) before completing its initial load or reload, and SHALL load secondary portfolio datasets (`stock_trades`, `stock_purchases`, `portfolio_annual_reports`, `investment_plan_month_statuses`, `portfolio_allocation_targets`) asynchronously in the background with stale-write protection.

#### Scenario: Account readiness resolves on core datasets
- **WHEN** `AccountProvider.init()` or `reloadPersistedData()` executes
- **THEN** the returned future completes and `isLoading` becomes `false` as soon as `accounts` and `portfolio_holdings` finish loading, without waiting for the five secondary portfolio queries

#### Scenario: Background secondary load populates and notifies listeners
- **WHEN** the five secondary portfolio datasets finish loading in the background and no newer reload or local mutation has invalidated that load
- **THEN** the secondary collections are updated in memory and listeners are notified

#### Scenario: Stale secondary response is discarded
- **WHEN** a user mutates secondary portfolio data or triggers a newer reload before an in-flight background secondary fetch completes
- **THEN** the stale secondary fetch result is discarded without overwriting newer in-memory state

### Requirement: Non-blocking auth account metadata refresh on startup
When a cached session exists at startup, the authentication provider SHALL complete initialization without awaiting remote account metadata or password-status checks before data loading begins, running the refresh asynchronously in the background when the access token is valid and deferring it until token refresh when the cached token is already expired.

#### Scenario: Startup data loading starts without waiting for auth metadata RPCs
- **WHEN** the app starts with a persisted authenticated session whose access token is still valid
- **THEN** authentication initialization completes immediately after reading the local session and triggers account metadata refresh asynchronously in the background

#### Scenario: Expired persisted session defers metadata refresh until token refresh
- **WHEN** the app starts with a persisted session whose access token is already expired (e.g., after being idle for more than 1 hour)
- **THEN** authentication initialization does not immediately call `getUser()` with the expired token, avoids triggering a redundant `403` error, and runs the account metadata refresh once the `tokenRefreshed` auth event delivers a fresh session

#### Scenario: Background auth refresh failure does not block data loading
- **WHEN** the background `getUser()` or `has_password` check fails during startup (or token refresh fails and transitions the user out)
- **THEN** initial data loading proceeds unaffected for valid sessions and sign-in method state records the failure independently without throwing an unhandled exception

### Requirement: Indexed and column-projected transaction fetching
Transaction retrieval from Supabase SHALL query only the columns needed by the transaction model, SHALL omit unused columns including `tags`, and SHALL use a composite index ordered by `(user_id, date_time DESC, id DESC)` without requiring exact total row counts on page 1.

#### Scenario: Transaction query avoids full-row wildcard projection
- **WHEN** the repository fetches transactions from Supabase
- **THEN** the query selects only the model columns (`id`, `type`, `amount`, `account_id`, `category_id`, `to_account_id`, `date_time`, `note`, `to_amount`, `foreign_amount`, `foreign_currency`) and omits `tags` and audit columns

#### Scenario: Transaction pagination avoids exact count scan
- **WHEN** the repository paginates through a user's transaction history
- **THEN** pages are fetched using page-size termination (or concurrent batching without `count=exact`) aligned with the `(user_id, date_time DESC, id DESC)` index

### Requirement: Deferred foreign-exchange rate refresh after baseline sync
Automatic foreign-exchange rate updates for accounts SHALL run only after initial synchronization has established its `sync_logs` baseline so that rate updates do not advance `sync_logs` mid-initialization and trigger a duplicate reload of accounts and secondary portfolio datasets.

#### Scenario: FX rate change during startup does not re-trigger account reload
- **WHEN** an auto-updated foreign currency account has a changed exchange rate on startup
- **THEN** the FX update runs after the `sync_logs` baseline is recorded and updates the local timestamp or runs without triggering a redundant Stage 1/2 account reload

### Requirement: Cache-aware priority module initialization
When a local startup cache provides valid cached data and timestamps for primary-tab priority modules (`accounts`, `transactions`, `categories`, `budgets`), the sync coordinator SHALL mark those cached modules `ready` immediately before remote revalidation and SHALL skip redundant full downloads for modules whose remote `sync_logs` timestamp is not newer than the cached timestamp.

#### Scenario: Cached priority modules bypass blocking loading screen
- **WHEN** `initialize()` starts with valid cached snapshots for `accounts`, `transactions`, `categories`, and `budgets`
- **THEN** all four primary-tab modules transition to `ready` immediately before network fetches complete, switching to Budgets, Transactions, or Statistics or opening the add-transaction action requires no loading screen, and only modules with newer remote `sync_logs` timestamps are re-fetched

#### Scenario: Partial cache hit loads only missing primary-tab modules in Stage 1
- **WHEN** `initialize()` starts with valid cache for `accounts` and `transactions` but a cache miss or corrupted cache for `budgets` or `categories`
- **THEN** `accounts` and `transactions` become `ready` immediately while only the missing primary-tab module loads in Stage 1 before secondary modules (`recurring`, `cashFlow`) begin

### Requirement: Bounded timeout and safe retry for idempotent Supabase REST reads
Idempotent Supabase REST reads (`GET`, `HEAD` under `/rest/v1/`) SHALL enforce a bounded per-attempt timeout and retry a limited number of times on timeout, transient transport errors, or `502`/`503`/`504` responses. Non-idempotent REST writes (`POST`, `PATCH`, `PUT`, `DELETE` under `/rest/v1/`) SHALL enforce a bounded timeout and SHALL NEVER be retried automatically, and `4xx` errors SHALL never be retried.

#### Scenario: Stalled cold-start REST read recovers via timeout and retry
- **WHEN** a `GET /rest/v1/...` request stalls past the per-attempt timeout on its first attempt (e.g., after an idle Supabase pool/compute period) and the subsequent retry attempt succeeds
- **THEN** the first attempt is aborted once the timeout elapses, the client automatically retries after a short backoff, and the caller receives the successful response without hanging for 30+ seconds

#### Scenario: Transient gateway error on REST read is retried
- **WHEN** a `GET /rest/v1/...` request receives HTTP `502`, `503`, or `504` (or a transient transport exception) and a subsequent retry succeeds
- **THEN** the request is retried up to the configured retry limit and returns the successful response

#### Scenario: Exhausted retries propagate the final error cleanly
- **WHEN** a `GET /rest/v1/...` request fails or times out across all allowed attempts (e.g., device is offline or Supabase is unreachable)
- **THEN** the client stops retrying after the maximum attempt count and propagates the final timeout or network error to the caller so normal error/fallback handling runs

#### Scenario: Stalled REST write fails fast on bounded timeout without retrying
- **WHEN** a `POST`, `PATCH`, `PUT`, or `DELETE` request targeting `/rest/v1/` (including `/rest/v1/rpc/...`) stalls past the bounded write timeout (e.g., due to a torn-down idle keep-alive socket)
- **THEN** the HTTP client aborts the request with a timeout error immediately without issuing any automatic retry

#### Scenario: Non-idempotent mutations and client errors are never retried
- **WHEN** a `POST`, `PATCH`, `PUT`, or `DELETE` request fails with a transport or `5xx` error, OR any `GET /rest/v1/...` request returns a `4xx` status (such as `401`, `403`, or `404`)
- **THEN** the HTTP client does not retry the request and returns or throws the original outcome immediately

### Requirement: Self-write sync timestamp advancement
When an authenticated client persists a local mutation to Supabase for a tracked module (`accounts`, `portfolio`, `categories`, `transactions`, `budgets`, `recurring`, or `cashFlow`), the sync coordinator SHALL advance its local sync timestamp for the affected module(s) using the server-recorded `sync_logs` timestamp so that subsequent `checkAndSync()` checks do not treat the device's own write as a remote change requiring a full reload.

#### Scenario: Local transaction write does not trigger full transaction reload on next sync check
- **WHEN** the user saves a transaction on the device, Supabase persistence succeeds, and a subsequent `checkAndSync()` runs with no concurrent edits from other devices
- **THEN** the coordinator sees the module's local timestamp is already at or beyond the remote `sync_logs` timestamp and skips re-downloading transactions

#### Scenario: Automatic foreign-exchange rate update does not trigger account reload on next sync check
- **WHEN** an automatic exchange-rate update persists to Supabase after startup baseline sync and a subsequent `checkAndSync()` runs with no other device edits
- **THEN** the coordinator advances the `accounts` local timestamp from the server-acknowledged write and skips re-fetching accounts and holdings

#### Scenario: Concurrent edit from another device is still detected
- **WHEN** device A writes a transaction and advances its local timestamp, and device B subsequently writes another transaction that advances `sync_logs` to a strictly newer server timestamp
- **THEN** device A's next `checkAndSync()` detects the strictly newer remote timestamp and refreshes the module from Supabase

#### Scenario: Failed server timestamp acknowledgment degrades safely without skipping remote updates
- **WHEN** a local mutation succeeds in Supabase but reading or acknowledging the updated server `sync_logs` timestamp fails or times out
- **THEN** the local mutation remains committed without throwing a user-facing error and the local timestamp is left unchanged so the next sync check safely reconciles from the server

### Requirement: Decoupled secondary portfolio dataset loading
Core account and holding reloads triggered by non-secondary updates (such as account-only `sync_logs` changes, foreign-exchange rate refreshes, or market-price updates) SHALL NOT re-fetch the five secondary portfolio datasets (`stock_trades`, `stock_purchases`, `portfolio_annual_reports`, `investment_plan_month_statuses`, `portfolio_allocation_targets`) unless secondary portfolio data has not yet been loaded for the session or the `portfolio` module itself was invalidated.

#### Scenario: Account-only sync change reloads core accounts without re-fetching secondary portfolio tables
- **WHEN** `sync_logs` reports that only `accounts` changed (while `portfolio` is unchanged) and secondary portfolio data is already loaded
- **THEN** the account provider reloads `accounts` and `portfolio_holdings` without issuing requests for the five secondary portfolio tables

#### Scenario: Portfolio module sync change refreshes secondary portfolio datasets
- **WHEN** `sync_logs` reports a newer timestamp for `portfolio` (e.g., a stock trade or investment plan edited on another device)
- **THEN** the account provider refreshes both core holdings and the five secondary portfolio datasets in the background with stale-write protection

#### Scenario: Initial cold load still populates secondary portfolio datasets once
- **WHEN** the application starts for a newly authenticated session where secondary portfolio datasets have not yet been loaded
- **THEN** the account provider loads core `accounts` and `portfolio_holdings` first and loads the five secondary portfolio datasets asynchronously once in the background
