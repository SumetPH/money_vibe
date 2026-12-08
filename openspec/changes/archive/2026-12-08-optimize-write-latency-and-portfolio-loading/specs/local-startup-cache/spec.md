## MODIFIED Requirements

### Requirement: Cache maintenance on local mutations and eviction on sign-out
Providers SHALL update the local startup cache snapshot and advance its persisted `syncedAt` timestamp (using the server-acknowledged `sync_logs` timestamp when available) after successful Supabase persistence of core entities (`accounts`, `portfolio_holdings`, `transactions`, `categories`, `budgets`), and authentication lifecycle events (`signOut`, user switch, or account deletion) SHALL delete the user's cached files.

#### Scenario: Local transaction or account mutation updates cached snapshot
- **WHEN** the user creates, updates, or deletes an account, holding, or transaction and Supabase persistence succeeds with a server-acknowledged `sync_logs` timestamp
- **THEN** the corresponding local startup cache snapshot is updated with both the mutated data and the updated `syncedAt` timestamp so the next cold start reflects the change and skips re-downloading unchanged data

#### Scenario: Cold start after local-only edits skips full download
- **WHEN** the user saves a transaction, closes the app, and reopens it without any edits from another device
- **THEN** startup hydration loads the cached snapshot including the new transaction, compares its advanced `syncedAt` against remote `sync_logs`, and skips re-downloading the transaction table

#### Scenario: Missing server timestamp preserves previous cached syncedAt safely
- **WHEN** a local mutation succeeds in Supabase but the updated server `sync_logs` timestamp cannot be obtained
- **THEN** the cached snapshot still persists the mutated records while keeping the previous `syncedAt` timestamp so the next startup revalidation safely reconciles from Supabase

#### Scenario: Sign-out or account deletion clears user cache
- **WHEN** the user signs out or deletes their account
- **THEN** all local startup cache files for that user are removed from disk
