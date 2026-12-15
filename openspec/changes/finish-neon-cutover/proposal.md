## Why
The standalone app already runs on Neon. Release scripts and fresh database setup still require legacy inputs.
## What Changes
Move build validation and schema sources to Neon and retire hybrid tools. Preserve manual backup and restore, existing databases and UI.
## Capabilities
### New Capabilities
- `neon-build`: independent builds and fresh database setup.
### Modified Capabilities
None.
## Impact
Build scripts, SQL baseline, provider references, tests and setup guides. No cloud deployment or automated transfer.
