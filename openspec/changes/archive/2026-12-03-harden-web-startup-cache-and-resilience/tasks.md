# Tasks

## 1. Web Startup Cache (IndexedDB)

- [x] 1.1 Create `lib/services/startup_cache_storage_web.dart` implementing `StartupCacheStorage` using `package:web` (`window.indexedDB`) with database `money_vibe_startup_cache`, object store `snapshots`, `v1/<sanitizedUserId>/<sanitizedFileName>` keys, prefix-based `clearUser`, and graceful `try/catch` fallback to cache miss / no-op when IndexedDB is unavailable, blocked, or over quota; verify static analysis passes for Web and VM targets (`flutter analyze`).
- [x] 1.2 Wire `startup_cache_storage_web.dart` into `lib/services/startup_cache_service.dart` via conditional import (`if (dart.library.io)` → IO, `if (dart.library.js_interop)` → Web, fallback → stub) and verify `StartupCacheService` compiles cleanly across platforms (`flutter analyze`).
- [x] 1.3 Add unit tests in `test/startup_cache_service_test.dart` covering storage-level failure degradation (throwing/quota-exceeded storage returns cache miss on read and does not throw on write/delete/clearUser) and user-scoped key isolation/prefix cleanup semantics; verify `flutter test test/startup_cache_service_test.dart` passes.

## 2. Supabase REST Read Timeout & Retry Client

- [x] 2.1 Create `lib/services/supabase_retry_http_client.dart` extending `http.BaseClient` with bounded per-attempt timeout (default 10s), up to 2 retries with short backoff for idempotent `GET`/`HEAD` requests under `/rest/v1/` on `TimeoutException`, `http.ClientException`, and `502`/`503`/`504`, while passing through non-`/rest/v1/`, write methods (`POST`/`PATCH`/`PUT`/`DELETE`), and `4xx`/`500` responses without retry; verify `flutter analyze` passes.
- [x] 2.2 Inject `SupabaseRetryHttpClient` into `Supabase.initialize(..., httpClient: ...)` in `lib/repositories/supabase_repository.dart` and verify repository initialization compiles cleanly (`flutter analyze`).
- [x] 2.3 Add unit tests in `test/supabase_retry_http_client_test.dart` verifying timeout-then-success retry, `502`/`503`/`504` and transport-error retry, exhausted-retry error propagation, request header/URL preservation across retries, and non-retry guarantees for `POST`/`PATCH`/`PUT`/`DELETE`, non-`/rest/v1/` paths, and `4xx` responses; verify `flutter test test/supabase_retry_http_client_test.dart` passes.

## 3. Startup Auth Refresh Deferral for Expired Sessions

- [x] 3.1 Update `AuthProvider.init()` in `lib/providers/auth_provider.dart` so `_refreshAccount()` is scheduled immediately only when the persisted `currentSession` is non-null and not expired (`!session.isExpired`), deferring expired sessions to the `AuthChangeEvent.tokenRefreshed` listener; verify `flutter analyze` passes.
- [x] 3.2 Add unit tests in `test/auth_provider_startup_test.dart` verifying that valid persisted sessions schedule immediate background metadata refresh while expired persisted sessions defer metadata refresh until token refresh without firing a doomed request; verify `flutter test test/auth_provider_startup_test.dart` passes.

## 4. End-to-End Verification

- [x] 4.1 Run `dart format .` and `./tool/verify.sh` (`dart format --output=none --set-exit-if-changed .`, `flutter analyze`, `./tool/check_design.sh`, `flutter test`) and verify exit code `0` with all checks passing.
