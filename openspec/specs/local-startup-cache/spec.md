# local-startup-cache Specification

## Purpose

Provides a non-SQLite, per-user local startup cache for core financial datasets so cold app launches render immediately using cached snapshots while revalidating against Supabase in the background.

## Requirements

### Requirement: Non-SQLite per-user versioned snapshot storage
The startup cache SHALL persist JSON snapshots of primary-tab datasets (`accounts`, `portfolio_holdings`, `transactions`, `categories`, `budgets`) and their `sync_logs` timestamps per authenticated user ID and cache schema version using application-support file storage on IO platforms and IndexedDB on Flutter Web, with a graceful no-op fallback whenever persistent browser storage is unavailable, blocked, or exceeds quota.

#### Scenario: Snapshots are isolated by user ID and schema version
- **WHEN** user A signs out and user B signs in on the same device or browser profile
- **THEN** user B never reads user A's cached snapshots (`accounts`, `transactions`, `categories`, `budgets`), user A's cached entries are removed on sign-out or user switch, and any version-mismatched cache entries are ignored and cleared

#### Scenario: Web platform degrades gracefully without local file storage
- **WHEN** the application runs on Flutter Web in an environment where IndexedDB is unavailable, blocked by browser privacy settings, fails to open, or rejects writes due to quota limits
- **THEN** cache reads return a cache miss, cache writes/deletes fail silently without throwing unhandled exceptions, and the application falls back cleanly to normal Supabase network loading

#### Scenario: Web platform persists and hydrates primary-tab snapshots across reloads
- **WHEN** the application runs on Flutter Web with IndexedDB available, persists primary-tab snapshots for an authenticated user, and is later reloaded (including after an idle period)
- **THEN** cached snapshots for `accounts`, `transactions`, `categories`, and `budgets` are read back from browser storage and hydrated into memory before Supabase network requests complete

#### Scenario: Corrupted Web snapshot is evicted without breaking other datasets
- **WHEN** a stored Web cache entry for one dataset (e.g., `transactions`) contains invalid JSON or an incompatible schema version while other datasets remain valid
- **THEN** the corrupted entry is deleted, that dataset falls back to a Supabase fetch, and the remaining valid cached datasets still hydrate normally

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
Providers SHALL update the local startup cache snapshot and advance its persisted `syncedAt` timestamp (using the server-acknowledged `sync_logs` timestamp when available) after successful Supabase persistence of core entities (`accounts`, `portfolio_holdings`, `transactions`, `categories`, `budgets`), and authentication lifecycle events (`signOut`, user switch, or account deletion) SHALL delete the user's cached files.

#### Scenario: Local transaction or account mutation updates cached snapshot
- **WHEN** the user creates, updates, reorders, or deletes an account, holding, transaction, category, or budget and Supabase persistence succeeds with a server-acknowledged `sync_logs` timestamp
- **THEN** the corresponding local startup cache snapshot is updated with both the mutated data and the updated `syncedAt` timestamp so the next cold start reflects the change and skips re-downloading unchanged data

#### Scenario: Cold start after local-only edits skips full download
- **WHEN** the user saves a transaction, closes the app, and reopens it without any edits from another device
- **THEN** startup hydration loads the cached snapshot including the new transaction, compares its advanced `syncedAt` against remote `sync_logs`, and skips re-downloading the transaction table

#### Scenario: Missing server timestamp preserves previous cached syncedAt safely
- **WHEN** a local mutation succeeds in Supabase but the updated server `sync_logs` timestamp cannot be obtained
- **THEN** the cached snapshot still persists the mutated records while keeping the previous `syncedAt` timestamp so the next startup revalidation safely reconciles from Supabase

#### Scenario: Failed Supabase mutation does not corrupt cached snapshot
- **WHEN** a local category or budget mutation fails during Supabase persistence and reverts in-memory state
- **THEN** the startup cache is not overwritten with the failed optimistic mutation

#### Scenario: Sign-out or account deletion clears user cache
- **WHEN** the user signs out or deletes their account
- **THEN** all local startup cache files for that user (including `categories.json` and `budgets.json`) are removed from disk
