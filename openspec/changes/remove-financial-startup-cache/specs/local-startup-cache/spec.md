## REMOVED Requirements

### Requirement: Non-SQLite per-user versioned snapshot storage
**Reason**: Financial snapshots can display stale balances.
**Migration**: Use staged remote loading and discard legacy snapshots.

### Requirement: Instant cold-start hydration of core modules
**Reason**: Financial snapshots can display stale balances.
**Migration**: Use staged remote loading and discard legacy snapshots.

### Requirement: Stale-While-Revalidate synchronization against sync_logs
**Reason**: Financial snapshots can display stale balances.
**Migration**: Use staged remote loading and discard legacy snapshots.

### Requirement: Cache maintenance on local mutations and eviction on sign-out
**Reason**: Financial snapshots can display stale balances.
**Migration**: Use staged remote loading and discard legacy snapshots.
