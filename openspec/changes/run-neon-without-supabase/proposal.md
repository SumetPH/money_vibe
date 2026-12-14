## Why
Compare startup behavior using Neon alone, including after token expiry, without sharing production accounts or contacting Supabase services.

## What Changes
Use Neon managed identity, Data API, object storage and functions for the Neon branch. Keep the main branch as the reference. No transfer of production data or paid provisioning.

## Capabilities
### New Capabilities
- `neon-standalone`: run an isolated trial with its own identity, data and media.
### Modified Capabilities
None.
## Impact
App configuration, authentication, repository, media services, Neon function, setup docs and tests. Preserve existing Flutter layouts and financial behavior. Do not change Supabase migrations.
