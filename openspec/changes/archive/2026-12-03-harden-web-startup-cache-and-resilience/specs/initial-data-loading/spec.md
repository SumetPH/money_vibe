# Spec Delta: initial-data-loading

## MODIFIED Requirements

### Requirement: Non-blocking auth account metadata refresh on startup
When a cached session exists at startup, the authentication provider SHALL complete initialization without awaiting remote account metadata or password-status checks before data loading begins, running the refresh asynchronously in the background when the access token is valid and deferring it until token refresh when the cached token is already expired.

#### Scenario: Startup data loading starts without waiting for auth metadata RPCs
- **WHEN** the app starts with a persisted authenticated session whose access token is still valid
- **THEN** authentication initialization completes immediately after reading the local session and triggers account metadata refresh asynchronously in the background

#### Scenario: Expired persisted session defers metadata refresh until token refresh
- **WHEN** the app starts with a persisted session whose access token is already expired (e.g., after being idle for more than 1 hour)
- **THEN** authentication initialization does not immediately call `getUser()` with the expired token, avoids triggering a redundant `403` error, and runs the account metadata refresh once the `tokenRefreshed` auth event delivers a fresh session

#### Scenario: Background auth refresh failure does not block data loading
- **WHEN** the background `getUser()` or `has_password` check fails during startup (or token refresh fails and transitions the user out)
- **THEN** initial data loading proceeds unaffected for valid sessions and sign-in method state records the failure independently without throwing an unhandled exception

## ADDED Requirements

### Requirement: Bounded timeout and safe retry for idempotent Supabase REST reads
Idempotent Supabase REST read requests (`GET` and `HEAD` targeting `/rest/v1/`) SHALL enforce a bounded per-attempt timeout and automatically retry a limited number of times on timeout, transient transport errors, or transient gateway errors (`502`, `503`, `504`), while non-idempotent requests and client errors (`4xx`) SHALL never be retried automatically.

#### Scenario: Stalled cold-start REST read recovers via timeout and retry
- **WHEN** a `GET /rest/v1/...` request stalls past the per-attempt timeout on its first attempt (e.g., after an idle Supabase pool/compute period) and the subsequent retry attempt succeeds
- **THEN** the first attempt is aborted once the timeout elapses, the client automatically retries after a short backoff, and the caller receives the successful response without hanging for 30+ seconds

#### Scenario: Transient gateway error on REST read is retried
- **WHEN** a `GET /rest/v1/...` request receives HTTP `502`, `503`, or `504` (or a transient transport exception) and a subsequent retry succeeds
- **THEN** the request is retried up to the configured retry limit and returns the successful response

#### Scenario: Exhausted retries propagate the final error cleanly
- **WHEN** a `GET /rest/v1/...` request fails or times out across all allowed attempts (e.g., device is offline or Supabase is unreachable)
- **THEN** the client stops retrying after the maximum attempt count and propagates the final timeout or network error to the caller so normal error/fallback handling runs

#### Scenario: Non-idempotent mutations and client errors are never retried
- **WHEN** a `POST`, `PATCH`, `PUT`, or `DELETE` request (including `/rest/v1/rpc/...` writes) times out or fails, OR any `GET /rest/v1/...` request returns a `4xx` status (such as `401`, `403`, or `404`)
- **THEN** the HTTP client does not retry the request and returns or throws the original outcome immediately
