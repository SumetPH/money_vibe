## ADDED Requirements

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

## MODIFIED Requirements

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
