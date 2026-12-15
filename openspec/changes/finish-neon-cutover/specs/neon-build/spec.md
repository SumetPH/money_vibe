## ADDED Requirements
### Requirement: Independent Neon builds
Build scripts SHALL select the matching public Neon configuration and require no legacy credentials.
#### Scenario: Personal build
- **WHEN** matching Auth and Data API URLs are supplied without optional services
- **THEN** the requested environment builds with those endpoints
#### Scenario: Invalid config
- **WHEN** a file is absent, corrupt, mismatched or includes private keys
- **THEN** fail before packaging without printing secrets or falling back to dev
### Requirement: Independent schema
Fresh databases SHALL support isolated financial records and identity deletion from Neon SQL alone.
#### Scenario: Fresh bootstrap
- **WHEN** the baseline runs against an empty database with managed identities
- **THEN** RLS isolates users and deleting one identity preserves other accounts
#### Scenario: Existing database
- **WHEN** the baseline encounters populated public tables
- **THEN** it aborts without changing records
