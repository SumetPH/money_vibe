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
When priority modules are configured, the sync coordinator SHALL mark all registered modules as `loading` upfront, load the priority modules first, and start loading non-priority modules only after the priority stage settles. When no priority modules are configured, all modules SHALL load together in a single stage.

#### Scenario: Priority modules load before secondary modules
- **WHEN** `initialize()` runs with `priorityModules` containing `accounts` and `transactions`
- **THEN** all registered modules enter `loading` state immediately, `accounts` and `transactions` start loading in Stage 1, and `budgets`, `categories`, `recurring`, and `cashFlow` do not start until Stage 1 finishes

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
When a cached session exists at startup, the authentication provider SHALL complete initialization without awaiting remote account metadata or password-status RPC checks before initial data loading begins, and SHALL run that metadata refresh asynchronously in the background.

#### Scenario: Startup data loading starts without waiting for auth metadata RPCs
- **WHEN** the app starts with a persisted authenticated session
- **THEN** authentication initialization completes immediately after reading the local session and triggers account metadata refresh asynchronously in the background

#### Scenario: Background auth refresh failure does not block data loading
- **WHEN** the background `getUser()` or `has_password` check fails during startup
- **THEN** initial data loading proceeds unaffected and sign-in method state records the failure independently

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
When a local startup cache provides valid cached data and timestamps for priority modules, the sync coordinator SHALL mark those modules `ready` immediately before remote revalidation and SHALL skip redundant full downloads for modules whose remote `sync_logs` timestamp is not newer than the cached timestamp.

#### Scenario: Cached priority modules bypass blocking loading screen
- **WHEN** `initialize()` starts with valid cached snapshots for `accounts` and `transactions`
- **THEN** `accounts` and `transactions` transition to `ready` immediately before network fetches complete, and only modules with newer remote `sync_logs` timestamps are re-fetched
