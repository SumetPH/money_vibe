## Context
The existing repository delegates to PostgREST adapters, with auth and files handled separately.
## Goals / Non-Goals
Port the financial data plane. No deployment or changes to sign-in methods.
## Decisions
Share adapters via PostgrestClient. Require explicit Neon selection and trusted HTTPS endpoints. Use the issuer's signed UUID subject and RLS. Keep an isolated ownership table for foreign keys and deletion. Use a single transaction on a fresh destination, suppress user triggers during import.
## Risks / Trade-offs
Two providers require coordinated deletion and rollback. Deploy the deletion function before client rollout. Require offline reconciliation and cloud acceptance testing before cutover.
