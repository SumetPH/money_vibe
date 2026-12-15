## Context
Persisted snapshots can outlive remote edits. The app already supports staged remote loading.
## Goals / Non-Goals
Keep staged readiness and in-memory state during a session. Offline cold start uses existing error and retry paths. No continuous polling or write replay.
## Decisions
Remove snapshot APIs and callbacks. Best-effort cleanup targets only the old financial snapshot storage and never blocks startup. Compare sync logs across startup. Bypass navigation cooldown on resume, allow recovery after a failed checkpoint and preserve deduplication.
## Risks / Trade-offs
Cold starts transfer all transactions. Failed background reads retain session data until a later sync. Use regression tests for rapid device changes and failed reads.
