# Proposal

## Why

When Money Vibe is opened on Flutter Web after being idle for roughly an hour (e.g., first daily launch or after a break), initial loading intermittently stalls for ~31 seconds before data renders. Two compounding factors cause this user-visible stall: (1) Flutter Web currently uses a no-op stub for `StartupCacheService`, forcing every cold Web load to wait on full Supabase fetches across all primary-tab datasets (including 3,000+ transactions), and (2) when the 1-hour Supabase access token expires, `AuthProvider.init()` immediately fires `GET /auth/v1/user` concurrently with token refresh (producing a redundant `403`) while cold Supabase REST reads have no bounded per-attempt timeout or retry to recover from transient stalls.

## What Changes

- Enable persistent per-user startup caching on Flutter Web using IndexedDB (via `package:web` / `dart:js_interop`), while preserving graceful fallback to cache-miss / no-op behavior if browser storage is unavailable or blocked.
- Add a bounded timeout and safe retry wrapper for idempotent Supabase REST read requests (`GET` / `HEAD` under `/rest/v1/`) so transient ~30s cold-connection stalls fail fast and retry instead of hanging startup.
- Defer the background `AuthProvider` account metadata refresh (`getUser()` / `has_password`) during `init()` when the persisted session is already expired, letting the `tokenRefreshed` auth event trigger it once the new access token is ready instead of firing a doomed `403` request.

### Out of Scope

- No Supabase database schema changes, migrations, RLS changes, or server-side compute/tier upgrades.
- No changes to UI layouts, design tokens, or screens (`docs/design.md` visual components remain unchanged).
- No retry logic for non-idempotent write operations (`POST`, `PATCH`, `PUT`, `DELETE`, RPC mutations) or `4xx` responses to avoid duplicate financial mutations.
- No offline-first write queue or SQLite reintroduction.

## Capabilities

### New Capabilities

<!-- None: all behavioral changes extend existing startup-cache and initial-data-loading capabilities. -->

### Modified Capabilities

- `local-startup-cache`: Change Web platform behavior from a mandatory no-op stub to persistent IndexedDB per-user versioned snapshot storage with graceful fallback when IndexedDB is unavailable, blocked, or over quota.
- `initial-data-loading`: Add bounded timeout + retry resilience for idempotent Supabase REST read requests during data loading, and refine startup auth metadata refresh so expired sessions wait for token refresh instead of firing a redundant `403` `getUser()` call.

## Impact

- **Affected code**:
  - `lib/services/startup_cache_service.dart` (conditional import selection for Web storage)
  - `lib/services/startup_cache_storage_web.dart` (new IndexedDB implementation of `StartupCacheStorage`)
  - `lib/services/startup_cache_storage_stub.dart` (kept as non-IO/non-Web fallback)
  - `lib/services/supabase_retry_http_client.dart` (new `http.BaseClient` wrapper for idempotent REST read timeout & retry)
  - `lib/repositories/supabase_repository.dart` (pass retrying `httpClient` to `Supabase.initialize`)
  - `lib/providers/auth_provider.dart` (avoid immediate `_refreshAccount()` when `currentSession.isExpired`)
- **Supabase schema / migrations**: None required.
- **UI design governance (`docs/design.md`)**: No UI or screen changes.
- **Dependencies**: No new packages required (`web: ^1.1.1` and `http: ^1.2.0` are already in `pubspec.yaml`).
- **Automated tests**: New and updated unit tests under `test/` covering `SupabaseRetryHttpClient`, `AuthProvider` expired-session startup refresh deferral, and `StartupCacheService` / Web storage adapter contract and fallback behavior.
