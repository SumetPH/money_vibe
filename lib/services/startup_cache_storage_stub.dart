import 'startup_cache_storage.dart';

/// Stub สำหรับ Web (ไม่เก็บ financial snapshot ลง local storage)
class _NoopStartupCacheStorage implements StartupCacheStorage {
  const _NoopStartupCacheStorage();

  @override
  Future<String?> readText(String userId, String fileName) async => null;

  @override
  Future<void> writeText(
    String userId,
    String fileName,
    String content,
  ) async {}

  @override
  Future<void> deleteFile(String userId, String fileName) async {}

  @override
  Future<void> clearUser(String userId) async {}
}

StartupCacheStorage createStartupCacheStorage() =>
    const _NoopStartupCacheStorage();
