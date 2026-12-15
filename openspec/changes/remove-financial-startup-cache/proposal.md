## Why
A device can display an old local balance while remote validation is pending or failed. A quick switch back can skip the next sync check.
## What Changes
Load financial data directly on every signed-in start. Retire disk and IndexedDB snapshots, clean up legacy data and check changes on resume.
## Capabilities
### Modified Capabilities
- `initial-data-loading`: server-first startup and immediate resume checks.
- `local-startup-cache`: retire persisted snapshots.
- `optimistic-transaction-writes`: keep rollback in memory.
## Impact
Providers, sync lifecycle, startup cleanup, documentation and tests. Preserve Neon schema, financial calculations, UI, auth, quotes, FX and image caches.
