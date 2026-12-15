## Purpose
Provide an explicit Neon build for all financial datasets using the existing identity provider.

## ADDED Requirements
### Requirement: Single financial backend
The app SHALL use the chosen backend for all financial tables and portfolio RPCs and retain Supabase identity and file services.
#### Scenario: Neon build
- **WHEN** signed in with a valid session
- **THEN** financial requests use the configured Neon endpoint and a user token, with storage isolated from Supabase snapshots
#### Scenario: Failure
- **WHEN** configuration is invalid, authentication is missing or Neon is offline
- **THEN** fail without sending financial requests to a fallback
#### Scenario: Default build
- **WHEN** no backend is selected
- **THEN** existing Supabase builds continue unchanged

### Requirement: Migration integrity
The migration SHALL preserve user ownership, financial triggers and deletion behavior.
#### Scenario: Empty target
- **WHEN** operator imports a consistent snapshot
- **THEN** preserve rows without replaying balance adjustments
#### Scenario: Unsafe target
- **WHEN** a target already contains user data
- **THEN** reject the import
#### Scenario: Distinct users
- **WHEN** a user reads or removes their data
- **THEN** other users' rows remain isolated
