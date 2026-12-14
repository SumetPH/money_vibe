## Context
The previous hybrid build still waited on Supabase refresh. This comparison uses a separate empty project.
## Goals / Non-Goals
Remove the Supabase runtime dependency. Do not migrate users, secrets or real financial records.
## Decisions
Use managed Better Auth sessions with short-lived JWTs and retain the PostgREST protocol for existing adapters. Isolate private storage behind a Neon Function. Use separate test identities with RLS.
## Risks / Trade-offs
Cloud setup and trusted origins affect session restoration. Verify expiry, rejection and concurrency in tests. Document optional services and cloud verification separately. Preserve shared UI components.
