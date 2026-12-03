# Design

## Context

See `proposal.md` for motivation and observed log evidence (~31s cold stall on Flutter Web after ~1h idle, `403` race on `GET /auth/v1/user`, and missing Web startup cache).

Current architecture constraints:
- `StartupCacheService` already abstracts persistence behind `StartupCacheStorage` (`readText`, `writeText`, `deleteFile`, `clearUser`) and selects the implementation via conditional imports in `lib/services/startup_cache_service.dart`. On Web, it currently resolves to `startup_cache_storage_stub.dart` (no-op).
- `pubspec.yaml` already depends on `web: ^1.1.1` and `http: ^1.2.0` (no new dependencies needed).
- `SupabaseRepository.init()` initializes `Supabase.initialize(url: ..., publishableKey: ...)` which accepts a custom `httpClient: http.Client?` used across PostgREST, GoTrue, and Storage requests.
- `AuthProvider.init()` reads `client.auth.currentSession`, immediately schedules `Timer.run(_refreshAccount)` whenever `_user != null`, and also registers `onAuthStateChange` which schedules `Timer.run(_refreshAccount)` on `signedIn`, `tokenRefreshed`, and `userUpdated`.

## Goals / Non-Goals

**Goals:**
- Provide instant primary-tab hydration on Flutter Web using IndexedDB behind the existing `StartupCacheStorage` interface, preserving user isolation, schema versioning, and sign-out eviction.
- Bound worst-case hang time for stalled cold Supabase REST reads via a testable `http.BaseClient` wrapper with per-attempt timeout and safe idempotent retry.
- Eliminate the redundant startup `403` `GET /auth/v1/user` call when the persisted session is already expired.

**Non-Goals:**
- Changing Supabase schema, RLS policies, or database indexes.
- Retrying write operations (`POST`, `PATCH`, `PUT`, `DELETE`), auth mutations, or storage uploads.
- Implementing an offline write queue or changing any UI screens or widgets.

## Decisions

### 1. IndexedDB via `package:web` (`dart:js_interop`) for Web `StartupCacheStorage`
- **Choice**: Implement `StartupCacheStorageWeb` in `lib/services/startup_cache_storage_web.dart` using browser `window.indexedDB` with a single database (`money_vibe_startup_cache`, version 1) and object store (`snapshots`). Keys use the namespaced format `v1/<sanitizedUserId>/<sanitizedFileName>`, allowing `clearUser(userId)` to delete all keys matching the `v1/<sanitizedUserId>/` prefix via a key-range cursor/delete without affecting other users.
- **Conditional import**: Update `lib/services/startup_cache_service.dart` to:
  ```dart
  import 'startup_cache_storage_stub.dart'
      if (dart.library.io) 'startup_cache_storage_io.dart'
      if (dart.library.js_interop) 'startup_cache_storage_web.dart'
      as storage_factory;
  ```
- **Alternatives considered**:
  - `localStorage` / `SharedPreferences`: Rejected because `localStorage` has a ~5MB synchronous quota that blocks the JS main thread on 3,000+ transaction snapshots and risks `QuotaExceededError`.
  - Adding `idb_shim` or `hive`: Rejected to avoid adding a third-party dependency when `StartupCacheStorage` only needs 4 simple string key-value operations and `package:web` is already in `pubspec.yaml`.
- **Fallback behavior**: Wrap database open and transaction calls in `try/catch`; if IndexedDB is unavailable or throws (e.g., restricted privacy mode, blocked storage, quota exceeded), log with `debugPrint`, mark storage degraded for the session or return `null` on read and no-op on write/delete.

### 2. Centralized `SupabaseRetryHttpClient` (`http.BaseClient`) injected into `Supabase.initialize`
- **Choice**: Create `lib/services/supabase_retry_http_client.dart` extending `http.BaseClient` wrapping an inner `http.Client` (default `http.Client()`), injected into `Supabase.initialize(..., httpClient: SupabaseRetryHttpClient())` inside `SupabaseRepository.init()`.
- **Retry policy**:
  - **Eligible requests**: Only `GET` and `HEAD` requests whose URI path starts with `/rest/v1/` (excludes `/auth/v1/`, `/storage/v1/`, `/rest/v1/rpc/` `POST`s, and all mutations).
  - **Per-attempt timeout**: `Duration(seconds: 10)` applied to `_inner.send(clonedRequest)` + response stream readiness.
  - **Max retries**: 2 retries (up to 3 total attempts) with short linear/exponential backoff (`300ms`, `800ms`) injected via a delay callback for fast deterministic unit tests.
  - **Retry triggers**: `TimeoutException`, `http.ClientException` (transport errors), and HTTP status `502`, `503`, `504`. Non-retriable statuses (`2xx`, `3xx`, `4xx`, `500`) return immediately.
  - **Request cloning**: Because `http.BaseRequest` cannot be sent twice, clone `http.Request` (method, url, headers, followRedirects, maxRedirects, persistentConnection) for each attempt; if a non-`http.Request` stream request somehow arrives, forward without retry.
  - **Non-eligible requests**: Forward directly to `_inner.send(request)` with zero added timeout or retry overhead.
- **Alternatives considered**:
  - Wrapping every repository adapter method manually: Rejected because it duplicates retry logic across 11 adapters and misses `sync_logs` or future queries.
  - Retrying all HTTP methods: Rejected as unsafe for financial writes (`insertTransaction`, `updateAccount`, etc.) that could duplicate records on ambiguous timeouts.

### 3. Defer `AuthProvider._refreshAccount()` when `currentSession.isExpired`
- **Choice**: In `AuthProvider.init()`, check `if (_user != null && !(session?.isExpired ?? false)) Timer.run(_refreshAccount);`.
- **Rationale**: When `session.isExpired` is true (e.g., after >1h idle), `supabase_flutter` automatically refreshes the token and emits `AuthChangeEvent.tokenRefreshed`, which already triggers `Timer.run(_refreshAccount)` in the `onAuthStateChange` listener at `lib/providers/auth_provider.dart:152-155`. Skipping the eager call prevents the guaranteed `403` on the expired access token without delaying valid-session startups.
- **Testability**: Add a small, minimal helper or `@visibleForTesting` predicate / injectable hook if needed so `AuthProvider` startup deferral can be unit-tested cleanly without requiring a live Supabase server.

## Risks / Trade-offs

- **[IndexedDB blocked or quota exceeded on Web]** → Mitigation: Every IndexedDB operation catches JS/DOM errors and degrades cleanly to cache miss / no-op, preserving normal Supabase network loading.
- **[Sensitive financial snapshot stored in browser IndexedDB]** → Mitigation: Same trust boundary as IO Application Support cache (per-user namespace, cleared on `signOut`, user switch, and `deleteAccount`). Documented as browser-profile-local storage; users on shared computers should sign out (which calls `clearUser`).
- **[10s timeout might abort a genuinely slow large query]** → Mitigation: `transactions` queries are already paginated to 1,000 rows per request with a composite index `(user_id, date_time DESC, id DESC)`, normally completing in <200ms; 10s per attempt (up to 3 attempts) is generous for legitimate queries while cutting 31s cold stalls down to ~10.3s worst case.
- **[Token refresh failure on expired session leaves `_signInMethodsReady` false]** → Mitigation: If refresh fails, Supabase emits `signedOut` (clearing user state) or the user remains on auth flow; `reloadSignInMethods()` remains callable from Settings if needed.
