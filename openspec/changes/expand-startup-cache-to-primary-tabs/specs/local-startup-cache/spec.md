# Spec Delta: local-startup-cache

## MODIFIED Requirements

### Requirement: Non-SQLite per-user versioned snapshot storage
The startup cache SHALL persist JSON snapshots of primary-tab datasets (`accounts`, `portfolio_holdings`, `transactions`, `categories`, `budgets`) and their `sync_logs` timestamps per authenticated user ID and cache schema version using application-support file storage on IO platforms and a graceful no-op fallback on Web.

#### Scenario: Snapshots are isolated by user ID and schema version
- **WHEN** user A signs out and user B signs in on the same device
- **THEN** user B never reads user A's cached snapshots (`accounts`, `transactions`, `categories`, `budgets`) and any version-mismatched cache files are ignored and cleared

#### Scenario: Web platform degrades gracefully without local file storage
- **WHEN** the application runs on Flutter Web
- **THEN** cache reads for all primary-tab datasets return a cache miss and cache writes are no-ops without throwing errors

### Requirement: Instant cold-start hydration of core modules
On authenticated startup, if valid cached snapshots and timestamps exist for `accounts` (including `portfolio_holdings`), `transactions`, `categories`, and `budgets`, the providers SHALL hydrate their in-memory state from cache before waiting on Supabase queries.

#### Scenario: Cold start with warm local cache skips loading screen
- **WHEN** a user opens the app after the OS terminated it and valid cached snapshots exist for `accounts`, `transactions`, `categories`, and `budgets`
- **THEN** all four datasets are hydrated into memory immediately and switching across Accounts, Budgets, Transactions, and Statistics renders without waiting on `AppLoadingView`

#### Scenario: Corrupt or unreadable cache falls back cleanly to network load
- **WHEN** any cached JSON file (`accounts`, `transactions`, `categories`, or `budgets`) is corrupted, truncated, or fails deserialization
- **THEN** the startup cache deletes only the corrupted snapshot, treats that dataset's read as a cache miss, and falls back to normal Supabase network loading without failing healthy cached datasets

### Requirement: Stale-While-Revalidate synchronization against sync_logs
After hydrating cached modules, the sync coordinator SHALL compare cached module timestamps against remote `sync_logs` and refresh from Supabase only the cached modules whose remote timestamp is strictly newer than the cached timestamp.

#### Scenario: Unchanged remote data skips full transaction download
- **WHEN** remote `sync_logs` reports `accounts`, `transactions`, `categories`, and `budgets` have the same `last_updated_at` as their cached snapshots
- **THEN** the coordinator skips re-fetching those unchanged modules from Supabase and keeps the hydrated snapshots

#### Scenario: Newer remote data refreshes and updates local cache
- **WHEN** remote `sync_logs` reports a newer `last_updated_at` for `accounts`, `transactions`, `categories`, or `budgets` (e.g., edited on another device)
- **THEN** the coordinator refreshes only the changed module from Supabase, updates in-memory state, and writes the updated snapshot and timestamp to local cache

#### Scenario: Offline or failed sync_logs check preserves hydrated primary tabs
- **WHEN** remote `sync_logs` fails during background revalidation after cache hydration
- **THEN** the hydrated primary-tab modules remain ready in memory without downgrading to an error or loading state

### Requirement: Cache maintenance on local mutations and eviction on sign-out
Providers SHALL update the local startup cache after successful Supabase persistence of primary-tab entities (`accounts`, `portfolio_holdings`, `transactions`, `categories`, `budgets`), and authentication lifecycle events (`signOut`, user switch, or account deletion) SHALL delete the user's cached files.

#### Scenario: Local transaction or account mutation updates cached snapshot
- **WHEN** the user creates, updates, reorders, or deletes an account, holding, transaction, category, or budget and Supabase persistence succeeds
- **THEN** the corresponding local startup cache snapshot is updated so the next cold start reflects the change

#### Scenario: Failed Supabase mutation does not corrupt cached snapshot
- **WHEN** a local category or budget mutation fails during Supabase persistence and reverts in-memory state
- **THEN** the startup cache is not overwritten with the failed optimistic mutation

#### Scenario: Sign-out or account deletion clears user cache
- **WHEN** the user signs out or deletes their account
- **THEN** all local startup cache files for that user (including `categories.json` and `budgets.json`) are removed from disk
