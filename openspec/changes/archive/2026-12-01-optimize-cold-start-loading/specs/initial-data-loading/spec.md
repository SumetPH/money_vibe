# Spec Delta

## ADDED Requirements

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
