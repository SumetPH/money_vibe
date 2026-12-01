import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../models/account.dart';
import '../models/stock_holding.dart';
import '../models/transaction.dart';
import 'startup_cache_storage.dart';
import 'startup_cache_storage_stub.dart'
    if (dart.library.io) 'startup_cache_storage_io.dart'
    as storage_factory;

class CachedAccountsSnapshot {
  final List<Account> accounts;
  final List<StockHolding> holdings;
  final DateTime? syncedAt;

  const CachedAccountsSnapshot({
    required this.accounts,
    required this.holdings,
    required this.syncedAt,
  });
}

class CachedTransactionsSnapshot {
  final List<AppTransaction> transactions;
  final DateTime? syncedAt;

  const CachedTransactionsSnapshot({
    required this.transactions,
    required this.syncedAt,
  });
}

/// Service สำหรับเก็บ JSON snapshot ของข้อมูลหลัก (accounts, holdings, transactions)
/// แบบไม่ใช่ SQLite เพื่อเปิดแอปแล้วแสดงข้อมูลได้ทันทีระหว่างรอ sync เบื้องหลัง
class StartupCacheService {
  static const int schemaVersion = 1;
  static const _accountsFileName = 'accounts.json';
  static const _transactionsFileName = 'transactions.json';

  static final StartupCacheService instance = StartupCacheService();

  final StartupCacheStorage _storage;

  StartupCacheService({StartupCacheStorage? storage})
    : _storage = storage ?? storage_factory.createStartupCacheStorage();

  Future<CachedAccountsSnapshot?> readAccounts(String userId) async {
    if (userId.isEmpty) return null;
    try {
      final raw = await _storage.readText(userId, _accountsFileName);
      if (raw == null || raw.isEmpty) return null;

      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Invalid accounts cache root');
      }
      if (decoded['version'] != schemaVersion || decoded['userId'] != userId) {
        await _storage.deleteFile(userId, _accountsFileName);
        return null;
      }

      final rawAccounts = decoded['accounts'];
      final rawHoldings = decoded['holdings'];
      if (rawAccounts is! List || rawHoldings is! List) {
        throw const FormatException('Invalid accounts cache collections');
      }

      final accounts = rawAccounts
          .map(
            (item) => Account.fromMap(Map<String, dynamic>.from(item as Map)),
          )
          .toList();
      final holdings = rawHoldings
          .map(
            (item) =>
                StockHolding.fromMap(Map<String, dynamic>.from(item as Map)),
          )
          .toList();
      final syncedAtRaw = decoded['syncedAt'] as String?;
      final syncedAt = syncedAtRaw == null ? null : DateTime.parse(syncedAtRaw);

      return CachedAccountsSnapshot(
        accounts: accounts,
        holdings: holdings,
        syncedAt: syncedAt,
      );
    } catch (e) {
      debugPrint('[StartupCacheService] Failed to read accounts cache: $e');
      await _safeDeleteFile(userId, _accountsFileName);
      return null;
    }
  }

  Future<void> writeAccounts({
    required String userId,
    required List<Account> accounts,
    required List<StockHolding> holdings,
    DateTime? syncedAt,
  }) async {
    if (userId.isEmpty) return;
    try {
      final payload = <String, dynamic>{
        'version': schemaVersion,
        'userId': userId,
        'syncedAt': syncedAt?.toIso8601String(),
        'accounts': accounts.map((a) => a.toMap()).toList(),
        'holdings': holdings.map((h) => h.toMap()).toList(),
      };
      await _storage.writeText(userId, _accountsFileName, jsonEncode(payload));
    } catch (e) {
      debugPrint('[StartupCacheService] Failed to write accounts cache: $e');
    }
  }

  Future<CachedTransactionsSnapshot?> readTransactions(String userId) async {
    if (userId.isEmpty) return null;
    try {
      final raw = await _storage.readText(userId, _transactionsFileName);
      if (raw == null || raw.isEmpty) return null;

      final result = await compute(_decodeTransactionsPayload, (
        raw: raw,
        expectedUserId: userId,
        expectedVersion: schemaVersion,
      ));
      if (result.shouldDelete) {
        await _safeDeleteFile(userId, _transactionsFileName);
      }
      return result.snapshot;
    } catch (e) {
      debugPrint('[StartupCacheService] Failed to read transactions cache: $e');
      await _safeDeleteFile(userId, _transactionsFileName);
      return null;
    }
  }

  Future<void> writeTransactions({
    required String userId,
    required List<AppTransaction> transactions,
    DateTime? syncedAt,
  }) async {
    if (userId.isEmpty) return;
    try {
      // คัดลอกเป็น snapshot list ก่อนส่งเข้า isolate เพื่อกัน concurrent mutation
      final encoded = await compute(_encodeTransactionsPayload, (
        version: schemaVersion,
        userId: userId,
        syncedAtIso: syncedAt?.toIso8601String(),
        transactions: List<AppTransaction>.of(transactions),
      ));
      await _storage.writeText(userId, _transactionsFileName, encoded);
    } catch (e) {
      debugPrint(
        '[StartupCacheService] Failed to write transactions cache: $e',
      );
    }
  }

  Future<void> clearUserCache(String userId) async {
    if (userId.isEmpty) return;
    try {
      await _storage.clearUser(userId);
    } catch (e) {
      debugPrint('[StartupCacheService] Failed to clear user cache: $e');
    }
  }

  Future<void> _safeDeleteFile(String userId, String fileName) async {
    try {
      await _storage.deleteFile(userId, fileName);
    } catch (e) {
      debugPrint('[StartupCacheService] Failed to delete $fileName: $e');
    }
  }
}

({CachedTransactionsSnapshot? snapshot, bool shouldDelete})
_decodeTransactionsPayload(
  ({String raw, String expectedUserId, int expectedVersion}) input,
) {
  try {
    final decoded = jsonDecode(input.raw);
    if (decoded is! Map<String, dynamic>) {
      return (snapshot: null, shouldDelete: true);
    }
    if (decoded['version'] != input.expectedVersion ||
        decoded['userId'] != input.expectedUserId) {
      return (snapshot: null, shouldDelete: true);
    }
    final rawTransactions = decoded['transactions'];
    if (rawTransactions is! List) {
      return (snapshot: null, shouldDelete: true);
    }

    final transactions = rawTransactions
        .map(
          (item) =>
              AppTransaction.fromMap(Map<String, dynamic>.from(item as Map)),
        )
        .toList();
    final syncedAtRaw = decoded['syncedAt'] as String?;
    final syncedAt = syncedAtRaw == null ? null : DateTime.parse(syncedAtRaw);

    return (
      snapshot: CachedTransactionsSnapshot(
        transactions: transactions,
        syncedAt: syncedAt,
      ),
      shouldDelete: false,
    );
  } catch (_) {
    return (snapshot: null, shouldDelete: true);
  }
}

String _encodeTransactionsPayload(
  ({
    int version,
    String userId,
    String? syncedAtIso,
    List<AppTransaction> transactions,
  })
  input,
) {
  final payload = <String, dynamic>{
    'version': input.version,
    'userId': input.userId,
    'syncedAt': input.syncedAtIso,
    'transactions': input.transactions.map((t) => t.toMap()).toList(),
  };
  return jsonEncode(payload);
}
