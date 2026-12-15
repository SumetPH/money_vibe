# neon-standalone Specification

## Purpose
Make a standalone Neon trial usable without Supabase credentials or network requests.

## Requirements

### Requirement: Independent trial
The Neon branch SHALL use Neon identity, financial data and auxiliary services without initializing a Supabase client.
#### Scenario: Valid configuration
- **WHEN** configured with Neon endpoints only
- **THEN** a test user can sign in and access their own records
#### Scenario: Missing configuration
- **WHEN** required Neon configuration is invalid
- **THEN** report setup errors without falling back to another provider
#### Scenario: Missing optional integrations
- **WHEN** a media or quote service is unavailable
- **THEN** financial reads still work without contacting Supabase

### Requirement: Session lifecycle
The application SHALL bound session requests and isolate credentials and snapshots by user and endpoint.
#### Scenario: Token expiration
- **WHEN** concurrent financial reads need a new token
- **THEN** share one in-flight token refresh
#### Scenario: Invalid or unavailable session
- **WHEN** credentials expire or the network fails
- **THEN** reject unauthenticated requests without duplicate writes or unbounded waits
