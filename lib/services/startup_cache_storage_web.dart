import 'dart:async';
import 'dart:js_interop';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:web/web.dart' as web;

import 'startup_cache_storage.dart';

/// Storage สำหรับแพลตฟอร์ม Web โดยเก็บ JSON snapshot ราย user ลง IndexedDB
/// หากเบราว์เซอร์บล็อก IndexedDB หรือพื้นที่เต็ม จะ fallback เป็น cache miss / no-op
class StartupCacheStorageWeb implements StartupCacheStorage {
  static const _dbName = 'money_vibe_startup_cache';
  static const _dbVersion = 1;
  static const _storeName = 'snapshots';

  Future<web.IDBDatabase?>? _dbFuture;
  bool _degraded = false;

  static String _sanitizeSegment(String value) =>
      value.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');

  static String buildKey(String userId, String fileName) =>
      'v1/${_sanitizeSegment(userId)}/${_sanitizeSegment(fileName)}';

  static String userPrefix(String userId) => 'v1/${_sanitizeSegment(userId)}/';

  Future<web.IDBDatabase?> _openDb() async {
    if (_degraded) return null;
    final existing = _dbFuture;
    if (existing != null) return existing;

    final future = _openDbInternal();
    _dbFuture = future;
    final db = await future;
    if (db == null) {
      _dbFuture = null;
      _degraded = true;
    }
    return db;
  }

  Future<web.IDBDatabase?> _openDbInternal() async {
    try {
      final factory = web.window.indexedDB;
      final openRequest = factory.open(_dbName, _dbVersion);
      final completer = Completer<web.IDBDatabase?>();

      openRequest.onupgradeneeded = (web.Event _) {
        try {
          final db = openRequest.result as web.IDBDatabase;
          if (!db.objectStoreNames.contains(_storeName)) {
            db.createObjectStore(_storeName);
          }
        } catch (e) {
          debugPrint('[StartupCacheStorageWeb] Failed to upgrade DB: $e');
        }
      }.toJS;

      openRequest.onsuccess = (web.Event _) {
        if (!completer.isCompleted) {
          final db = openRequest.result as web.IDBDatabase?;
          if (db != null) {
            // หากมีแท็บอื่นอัปเกรดเวอร์ชัน DB ให้ปิด connection เดิมอย่างสุภาพ
            db.onversionchange = (web.Event _) {
              db.close();
              _dbFuture = null;
            }.toJS;
          }
          completer.complete(db);
        }
      }.toJS;

      openRequest.onerror = (web.Event _) {
        debugPrint(
          '[StartupCacheStorageWeb] Failed to open IndexedDB: ${openRequest.error}',
        );
        if (!completer.isCompleted) completer.complete(null);
      }.toJS;

      openRequest.onblocked = (web.Event _) {
        debugPrint('[StartupCacheStorageWeb] IndexedDB open blocked');
        if (!completer.isCompleted) completer.complete(null);
      }.toJS;

      return await completer.future;
    } catch (e) {
      debugPrint('[StartupCacheStorageWeb] IndexedDB unavailable: $e');
      return null;
    }
  }

  Future<T?> _runRequest<T>(web.IDBRequest request, T? Function(JSAny?) map) {
    final completer = Completer<T?>();
    request.onsuccess = (web.Event _) {
      if (!completer.isCompleted) {
        try {
          completer.complete(map(request.result));
        } catch (e) {
          debugPrint('[StartupCacheStorageWeb] Failed to decode result: $e');
          completer.complete(null);
        }
      }
    }.toJS;
    request.onerror = (web.Event _) {
      debugPrint('[StartupCacheStorageWeb] Request failed: ${request.error}');
      if (!completer.isCompleted) completer.complete(null);
    }.toJS;
    return completer.future;
  }

  Future<void> _awaitTransaction(web.IDBTransaction tx) {
    final completer = Completer<void>();
    tx.oncomplete = (web.Event _) {
      if (!completer.isCompleted) completer.complete();
    }.toJS;
    tx.onerror = (web.Event _) {
      debugPrint('[StartupCacheStorageWeb] Transaction failed: ${tx.error}');
      if (!completer.isCompleted) completer.complete();
    }.toJS;
    tx.onabort = (web.Event _) {
      debugPrint('[StartupCacheStorageWeb] Transaction aborted: ${tx.error}');
      if (!completer.isCompleted) completer.complete();
    }.toJS;
    return completer.future;
  }

  @override
  Future<String?> readText(String userId, String fileName) async {
    final db = await _openDb();
    if (db == null) return null;
    try {
      final tx = db.transaction(_storeName.toJS, 'readonly');
      final store = tx.objectStore(_storeName);
      final request = store.get(buildKey(userId, fileName).toJS);
      return await _runRequest<String>(request, (result) {
        if (result == null || !result.isA<JSString>()) return null;
        return (result as JSString).toDart;
      });
    } catch (e) {
      debugPrint('[StartupCacheStorageWeb] Failed to read $fileName: $e');
      return null;
    }
  }

  @override
  Future<void> writeText(String userId, String fileName, String content) async {
    final db = await _openDb();
    if (db == null) return;
    try {
      final tx = db.transaction(_storeName.toJS, 'readwrite');
      final store = tx.objectStore(_storeName);
      store.put(content.toJS, buildKey(userId, fileName).toJS);
      await _awaitTransaction(tx);
    } catch (e) {
      debugPrint('[StartupCacheStorageWeb] Failed to write $fileName: $e');
    }
  }

  @override
  Future<void> deleteFile(String userId, String fileName) async {
    final db = await _openDb();
    if (db == null) return;
    try {
      final tx = db.transaction(_storeName.toJS, 'readwrite');
      final store = tx.objectStore(_storeName);
      store.delete(buildKey(userId, fileName).toJS);
      await _awaitTransaction(tx);
    } catch (e) {
      debugPrint('[StartupCacheStorageWeb] Failed to delete $fileName: $e');
    }
  }

  @override
  Future<void> clearUser(String userId) async {
    final db = await _openDb();
    if (db == null) return;
    try {
      final prefix = userPrefix(userId);
      final range = web.IDBKeyRange.bound(prefix.toJS, '$prefix\uffff'.toJS);
      final tx = db.transaction(_storeName.toJS, 'readwrite');
      final store = tx.objectStore(_storeName);
      store.delete(range);
      await _awaitTransaction(tx);
    } catch (e) {
      debugPrint('[StartupCacheStorageWeb] Failed to clear user cache: $e');
    }
  }
}

StartupCacheStorage createStartupCacheStorage() => StartupCacheStorageWeb();
