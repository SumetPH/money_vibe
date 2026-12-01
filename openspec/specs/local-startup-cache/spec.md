# local-startup-cache Specification

## Purpose

Provides a non-SQLite, per-user local startup cache for core financial datasets so cold app launches render immediately using cached snapshots while revalidating against Supabase in the background.

## Requirements

### Requirement: Non-SQLite per-user versioned snapshot storage
The startup cache SHALL persist JSON snapshots of core datasets (`accounts`, `portfolio_holdings`, `transactions`) and their `sync_logs` timestamps per authenticated user ID and cache schema version using application-support file storage on IO platforms and a graceful no-op fallback on Web.

#### Scenario: Snapshots are isolated by user ID and schema version
- **WHEN** user A signs out and user B signs in on the same device
- **THEN** user B never reads user A's cached snapshots and any version-mismatched cache files are ignored and cleared

#### Scenario: Web platform degrades gracefully without local file storage
- **WHEN** the application runs on Flutter Web
- **THEN** cache reads return a cache miss and cache writes are no-ops without throwing errors

### Requirement: Instant cold-start hydration of core modules
On authenticated startup, if valid cached snapshots and timestamps exist for `accounts` (including `portfolio_holdings`) and `transactions`, the providers SHALL hydrate their in-memory state from cache before waiting on Supabase queries.

#### Scenario: Cold start with warm local cache skips loading screen
- **WHEN** a user opens the app after the OS terminated it and valid cached snapshots exist
- **THEN** accounts, holdings, and transactions are hydrated into memory immediately and the accounts screen renders without waiting on `AppLoadingView`

#### Scenario: Corrupt or unreadable cache falls back cleanly to network load
- **WHEN** a cached JSON file is corrupted, truncated, or fails deserialization
- **THEN** the startup cache deletes the corrupted snapshot, treats the read as a cache miss, and falls back to normal Supabase network loading

### Requirement: Stale-While-Revalidate synchronization against sync_logs
After hydrating cached modules, the sync coordinator SHALL compare cached module timestamps against remote `sync_logs` and refresh from Supabase only the cached modules whose remote timestamp is strictly newer than the cached timestamp.

#### Scenario: Unchanged remote data skips full transaction download
- **WHEN** remote `sync_logs` reports `transactions` has the same `last_updated_at` as the cached snapshot
- **THEN** the coordinator skips re-fetching `transactions` from Supabase and keeps the hydrated snapshot

#### Scenario: Newer remote data refreshes and updates local cache
- **WHEN** remote `sync_logs` reports a newer `last_updated_at` for `accounts` or `transactions` (e.g., edited on another device)
- **THEN** the coordinator refreshes the changed module from Supabase, updates in-memory state, and writes the updated snapshot and timestamp to local cache

### Requirement: Cache maintenance on local mutations and eviction on sign-out
Providers SHALL update the local startup cache after successful Supabase persistence of core entities (`accounts`, `portfolio_holdings`, `transactions`), and authentication lifecycle events (`signOut`, user switch, or account deletion) SHALL delete the user's cached files.

#### Scenario: Local transaction or account mutation updates cached snapshot
- **WHEN** the user creates, updates, or deletes an account, holding, or transaction and Supabase persistence succeeds
- **THEN** the corresponding local startup cache snapshot is updated so the next cold start reflects the change

#### Scenario: Sign-out or account deletion clears user cache
- **WHEN** the user signs out or deletes their account
- **THEN** all local startup cache files for that user are removed from disk
