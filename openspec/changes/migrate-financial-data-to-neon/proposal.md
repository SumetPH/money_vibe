## Why
Move the actual financial workload to Neon without changing existing user identities.

## What Changes
Add a Neon Data API build, schema bootstrap and data transfer tooling. Retain Supabase Auth, Storage and Functions. No production writes, identity replacement or changes to existing Supabase migrations.

## Capabilities
### New Capabilities
- `neon-financial-data`: route financial reads, writes, sync and RPCs to Neon with isolated local state.

### Modified Capabilities
None.

## Impact
Flutter repository, auth deletion, cache keys, deployment tooling, docs and automated tests. No layout changes.
