import 'dart:convert';

import 'package:flutter/foundation.dart' hide Category;

import 'database_manager.dart';
import '../models/account.dart';
import '../models/budget.dart';
import '../models/category.dart';
import '../models/stock_holding.dart';
import '../models/transaction.dart';
import 'startup_cache_storage.dart';
import 'startup_cache_storage_stub.dart'
    if (dart.library.io) 'startup_cache_storage_io.dart'
    if (dart.library.js_interop) 'startup_cache_storage_web.dart'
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

class CachedCategoriesSnapshot {
  final List<Category> categories;
  final DateTime? syncedAt;

  const CachedCategoriesSnapshot({
    required this.categories,
    required this.syncedAt,
  });
}

class CachedBudgetsSnapshot {
  final List<Budget> budgets;
  final DateTime? syncedAt;

  const CachedBudgetsSnapshot({required this.budgets, required this.syncedAt});
}

/// Service สำหรับเก็บ JSON snapshot ของข้อมูลหลัก (accounts, holdings, transactions,
/// categories, budgets) แบบไม่ใช่ SQLite เพื่อเปิดแอปแล้วแสดงข้อมูลได้ทันทีระหว่างรอ sync เบื้องหลัง
class StartupCacheService {
  static const int schemaVersion = 1;
  static const _accountsFileName = 'accounts.json';
  static const _transactionsFileName = 'transactions.json';
  static const _categoriesFileName = 'categories.json';
  static const _budgetsFileName = 'budgets.json';

  static final StartupCacheService instance = StartupCacheService(
    namespace: DatabaseManager().config?.neon?.namespace,
  );

  final StartupCacheStorage _storage;
  final String? namespace;
  String _key(String userId) =>
      namespace == null ? userId : '${namespace}_$userId';

  StartupCacheService({StartupCacheStorage? storage, this.namespace})
    : _storage = storage ?? storage_factory.createStartupCacheStorage();

  Future<CachedAccountsSnapshot?> readAccounts(String userId) {
    return _readSnapshot(
      userId: userId,
      fileName: _accountsFileName,
      label: 'accounts',
      parse: (decoded, syncedAt) {
        final accounts = _decodeList(
          decoded['accounts'],
          Account.fromMap,
          'Invalid accounts cache collections',
        );
        final holdings = _decodeList(
          decoded['holdings'],
          StockHolding.fromMap,
          'Invalid accounts cache collections',
        );
        return CachedAccountsSnapshot(
          accounts: accounts,
          holdings: holdings,
          syncedAt: syncedAt,
        );
      },
    );
  }

  Future<void> writeAccounts({
    required String userId,
    required List<Account> accounts,
    required List<StockHolding> holdings,
    DateTime? syncedAt,
  }) {
    return _writePayload(
      userId: userId,
      fileName: _accountsFileName,
      label: 'accounts',
      syncedAt: syncedAt,
      fields: {
        'accounts': accounts.map((a) => a.toMap()).toList(),
        'holdings': holdings.map((h) => h.toMap()).toList(),
      },
    );
  }

  Future<CachedTransactionsSnapshot?> readTransactions(String userId) async {
    if (userId.isEmpty) return null;
    try {
      final raw = await _storage.readText(_key(userId), _transactionsFileName);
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
      await _storage.writeText(_key(userId), _transactionsFileName, encoded);
    } catch (e) {
      debugPrint(
        '[StartupCacheService] Failed to write transactions cache: $e',
      );
    }
  }

  Future<CachedCategoriesSnapshot?> readCategories(String userId) {
    return _readSnapshot(
      userId: userId,
      fileName: _categoriesFileName,
      label: 'categories',
      parse: (decoded, syncedAt) {
        final categories = _decodeList(
          decoded['categories'],
          Category.fromMap,
          'Invalid categories cache collection',
        );
        return CachedCategoriesSnapshot(
          categories: categories,
          syncedAt: syncedAt,
        );
      },
    );
  }

  Future<void> writeCategories({
    required String userId,
    required List<Category> categories,
    DateTime? syncedAt,
  }) {
    return _writePayload(
      userId: userId,
      fileName: _categoriesFileName,
      label: 'categories',
      syncedAt: syncedAt,
      fields: {'categories': categories.map((c) => c.toMap()).toList()},
    );
  }

  Future<CachedBudgetsSnapshot?> readBudgets(String userId) {
    return _readSnapshot(
      userId: userId,
      fileName: _budgetsFileName,
      label: 'budgets',
      parse: (decoded, syncedAt) {
        final budgets = _decodeList(
          decoded['budgets'],
          Budget.fromMap,
          'Invalid budgets cache collection',
        );
        return CachedBudgetsSnapshot(budgets: budgets, syncedAt: syncedAt);
      },
    );
  }

  Future<void> writeBudgets({
    required String userId,
    required List<Budget> budgets,
    DateTime? syncedAt,
  }) {
    return _writePayload(
      userId: userId,
      fileName: _budgetsFileName,
      label: 'budgets',
      syncedAt: syncedAt,
      fields: {'budgets': budgets.map((b) => b.toMap()).toList()},
    );
  }

  Future<T?> _readSnapshot<T>({
    required String userId,
    required String fileName,
    required String label,
    required T Function(Map<String, dynamic> decoded, DateTime? syncedAt) parse,
  }) async {
    if (userId.isEmpty) return null;
    try {
      final raw = await _storage.readText(_key(userId), fileName);
      if (raw == null || raw.isEmpty) return null;

      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        throw FormatException('Invalid $label cache root');
      }
      if (decoded['version'] != schemaVersion || decoded['userId'] != userId) {
        await _storage.deleteFile(_key(userId), fileName);
        return null;
      }

      final syncedAtRaw = decoded['syncedAt'] as String?;
      final syncedAt = syncedAtRaw == null ? null : DateTime.parse(syncedAtRaw);
      return parse(decoded, syncedAt);
    } catch (e) {
      debugPrint('[StartupCacheService] Failed to read $label cache: $e');
      await _safeDeleteFile(userId, fileName);
      return null;
    }
  }

  List<T> _decodeList<T>(
    Object? rawList,
    T Function(Map<String, dynamic>) fromMap,
    String errorMessage,
  ) {
    if (rawList is! List) {
      throw FormatException(errorMessage);
    }
    return rawList
        .map((item) => fromMap(Map<String, dynamic>.from(item as Map)))
        .toList();
  }

  Future<void> _writePayload({
    required String userId,
    required String fileName,
    required String label,
    required DateTime? syncedAt,
    required Map<String, dynamic> fields,
  }) async {
    if (userId.isEmpty) return;
    try {
      final payload = <String, dynamic>{
        'version': schemaVersion,
        'userId': userId,
        'syncedAt': syncedAt?.toIso8601String(),
        ...fields,
      };
      await _storage.writeText(_key(userId), fileName, jsonEncode(payload));
    } catch (e) {
      debugPrint('[StartupCacheService] Failed to write $label cache: $e');
    }
  }

  Future<void> clearUserCache(String userId) async {
    if (userId.isEmpty) return;
    try {
      await _storage.clearUser(_key(userId));
    } catch (e) {
      debugPrint('[StartupCacheService] Failed to clear user cache: $e');
    }
  }

  Future<void> _safeDeleteFile(String userId, String fileName) async {
    try {
      await _storage.deleteFile(_key(userId), fileName);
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
