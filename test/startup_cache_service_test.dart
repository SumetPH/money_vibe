import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_vibe/models/account.dart';
import 'package:money_vibe/models/budget.dart';
import 'package:money_vibe/models/category.dart';
import 'package:money_vibe/models/stock_holding.dart';
import 'package:money_vibe/models/transaction.dart';
import 'package:money_vibe/services/startup_cache_service.dart';
import 'package:money_vibe/services/startup_cache_storage.dart';
import 'package:money_vibe/services/startup_cache_storage_io.dart';

void main() {
  late Directory tempDir;
  late StartupCacheStorageIo storage;
  late StartupCacheService cacheService;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('money_vibe_cache_test_');
    storage = StartupCacheStorageIo(directoryProvider: () async => tempDir);
    cacheService = StartupCacheService(storage: storage);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'Neon snapshots stay isolated from the same user in the default namespace',
    () async {
      final neon = StartupCacheService(
        storage: storage,
        namespace: 'neon_test',
      );
      await cacheService.writeBudgets(userId: 'u', budgets: []);
      expect(await neon.readBudgets('u'), isNull);
      await neon.writeBudgets(userId: 'u', budgets: []);
      expect(await neon.readBudgets('u'), isNotNull);
      await neon.clearUserCache('u');
      expect(await neon.readBudgets('u'), isNull);
      expect(await cacheService.readBudgets('u'), isNotNull);
    },
  );

  test('round-trips accounts and holdings with syncedAt', () async {
    final syncedAt = DateTime.utc(2026, 12, 1, 4, 30, 15);
    final account = Account(
      id: 'acc-1',
      name: 'Main Wallet',
      type: AccountType.cash,
      initialBalance: 1500.5,
      currency: 'USD',
      startDate: DateTime(2026, 1, 1, 9, 0),
      icon: Icons.account_balance_wallet,
      color: const Color(0xFF1E88E5),
      sortOrder: 2,
      cashBalance: 250.25,
      exchangeRate: 34.5,
      autoUpdateRate: false,
      isExcludedFromCashForecast: true,
      isExcludedFromNetWorthFilter: true,
    );
    final holding = StockHolding(
      id: 'hold-1',
      portfolioId: 'acc-1',
      ticker: 'VOO',
      name: 'Vanguard S&P 500',
      shares: 3.5,
      priceUsd: 520.1,
      costBasisUsd: 480.0,
      sortOrder: 1,
      sellPlanEnabled: true,
      takeProfitPct: 25.0,
    );

    await cacheService.writeAccounts(
      userId: 'user-a',
      accounts: [account],
      holdings: [holding],
      syncedAt: syncedAt,
    );

    final loaded = await cacheService.readAccounts('user-a');
    expect(loaded, isNotNull);
    expect(loaded!.syncedAt, syncedAt);
    expect(loaded.accounts, hasLength(1));
    expect(loaded.accounts.first.id, 'acc-1');
    expect(loaded.accounts.first.name, 'Main Wallet');
    expect(loaded.accounts.first.exchangeRate, 34.5);
    expect(loaded.accounts.first.autoUpdateRate, isFalse);
    expect(loaded.accounts.first.isExcludedFromCashForecast, isTrue);
    expect(loaded.accounts.first.isExcludedFromNetWorthFilter, isTrue);
    expect(loaded.holdings, hasLength(1));
    expect(loaded.holdings.first.ticker, 'VOO');
    expect(loaded.holdings.first.shares, 3.5);
    expect(loaded.holdings.first.sellPlanEnabled, isTrue);
  });

  test('round-trips transactions via compute isolate', () async {
    final syncedAt = DateTime.utc(2026, 12, 1, 5, 0, 0);
    final tx = AppTransaction(
      id: 'tx-1',
      type: TransactionType.expense,
      amount: 345.67,
      accountId: 'acc-1',
      categoryId: 'cat-food',
      dateTime: DateTime(2026, 12, 1, 10, 15, 30),
      note: 'Lunch',
      foreignAmount: 10.0,
      foreignCurrency: 'USD',
    );

    await cacheService.writeTransactions(
      userId: 'user-a',
      transactions: [tx],
      syncedAt: syncedAt,
    );

    final loaded = await cacheService.readTransactions('user-a');
    expect(loaded, isNotNull);
    expect(loaded!.syncedAt, syncedAt);
    expect(loaded.transactions, hasLength(1));
    expect(loaded.transactions.first.id, 'tx-1');
    expect(loaded.transactions.first.type, TransactionType.expense);
    expect(loaded.transactions.first.amount, 345.67);
    expect(loaded.transactions.first.note, 'Lunch');
    expect(loaded.transactions.first.foreignAmount, 10.0);
    expect(loaded.transactions.first.foreignCurrency, 'USD');
    expect(
      loaded.transactions.first.dateTime,
      DateTime(2026, 12, 1, 10, 15, 30),
    );
  });

  test('round-trips categories with syncedAt', () async {
    final syncedAt = DateTime.utc(2026, 12, 1, 6, 0, 0);
    final category = Category(
      id: 'cat-1',
      name: 'อาหาร',
      icon: Icons.restaurant,
      color: const Color(0xFFFF7043),
      type: CategoryType.expense,
      parentId: 'cat-parent',
      note: 'มื้อหลัก',
      sortOrder: 20,
    );

    await cacheService.writeCategories(
      userId: 'user-a',
      categories: [category],
      syncedAt: syncedAt,
    );

    final loaded = await cacheService.readCategories('user-a');
    expect(loaded, isNotNull);
    expect(loaded!.syncedAt, syncedAt);
    expect(loaded.categories, hasLength(1));
    expect(loaded.categories.first.id, 'cat-1');
    expect(loaded.categories.first.name, 'อาหาร');
    expect(loaded.categories.first.type, CategoryType.expense);
    expect(loaded.categories.first.icon.codePoint, Icons.restaurant.codePoint);
    expect(loaded.categories.first.color.toARGB32(), 0xFFFF7043);
    expect(loaded.categories.first.parentId, 'cat-parent');
    expect(loaded.categories.first.note, 'มื้อหลัก');
    expect(loaded.categories.first.sortOrder, 20);
  });

  test('round-trips budgets with syncedAt', () async {
    final syncedAt = DateTime.utc(2026, 12, 1, 6, 30, 0);
    final budget = Budget(
      id: 'bud-1',
      name: 'ค่าอาหารรายเดือน',
      amount: 8500.0,
      categoryIds: const ['cat-1', 'cat-2'],
      icon: Icons.savings,
      color: const Color(0xFF26A69A),
      sortOrder: 30,
      groupName: 'ค่าใช้จ่ายจำเป็น',
      type: BudgetType.savings,
      isHidden: true,
    );

    await cacheService.writeBudgets(
      userId: 'user-a',
      budgets: [budget],
      syncedAt: syncedAt,
    );

    final loaded = await cacheService.readBudgets('user-a');
    expect(loaded, isNotNull);
    expect(loaded!.syncedAt, syncedAt);
    expect(loaded.budgets, hasLength(1));
    expect(loaded.budgets.first.id, 'bud-1');
    expect(loaded.budgets.first.name, 'ค่าอาหารรายเดือน');
    expect(loaded.budgets.first.amount, 8500.0);
    expect(loaded.budgets.first.categoryIds, ['cat-1', 'cat-2']);
    expect(loaded.budgets.first.icon.codePoint, Icons.savings.codePoint);
    expect(loaded.budgets.first.color.toARGB32(), 0xFF26A69A);
    expect(loaded.budgets.first.sortOrder, 30);
    expect(loaded.budgets.first.groupName, 'ค่าใช้จ่ายจำเป็น');
    expect(loaded.budgets.first.type, BudgetType.savings);
    expect(loaded.budgets.first.isHidden, isTrue);
  });

  test('isolates snapshots per user and clears user cache', () async {
    final txA = AppTransaction(
      id: 'tx-a',
      type: TransactionType.income,
      amount: 100,
      accountId: 'acc-a',
    );
    final txB = AppTransaction(
      id: 'tx-b',
      type: TransactionType.expense,
      amount: 50,
      accountId: 'acc-b',
    );
    final catA = Category(
      id: 'cat-a',
      name: 'Cat A',
      icon: Icons.category,
      color: const Color(0xFF000000),
      type: CategoryType.expense,
    );
    final budA = Budget(
      id: 'bud-a',
      name: 'Budget A',
      amount: 1000,
      categoryIds: const ['cat-a'],
      icon: Icons.savings,
      color: const Color(0xFF000000),
    );

    await cacheService.writeTransactions(userId: 'user-a', transactions: [txA]);
    await cacheService.writeTransactions(userId: 'user-b', transactions: [txB]);
    await cacheService.writeCategories(userId: 'user-a', categories: [catA]);
    await cacheService.writeBudgets(userId: 'user-a', budgets: [budA]);

    expect(
      (await cacheService.readTransactions('user-a'))!.transactions.single.id,
      'tx-a',
    );
    expect(
      (await cacheService.readTransactions('user-b'))!.transactions.single.id,
      'tx-b',
    );
    expect(
      (await cacheService.readCategories('user-a'))!.categories.single.id,
      'cat-a',
    );
    expect(
      (await cacheService.readBudgets('user-a'))!.budgets.single.id,
      'bud-a',
    );

    await cacheService.clearUserCache('user-a');

    expect(await cacheService.readTransactions('user-a'), isNull);
    expect(await cacheService.readCategories('user-a'), isNull);
    expect(await cacheService.readBudgets('user-a'), isNull);
    expect(
      (await cacheService.readTransactions('user-b'))!.transactions.single.id,
      'tx-b',
    );
  });

  test(
    'recovers from corrupt JSON by deleting file and returning null',
    () async {
      await storage.writeText('user-a', 'accounts.json', '{not-valid-json');
      await storage.writeText('user-a', 'transactions.json', '{broken');
      await storage.writeText('user-a', 'categories.json', '{broken');
      await storage.writeText('user-a', 'budgets.json', '{broken');

      expect(await cacheService.readAccounts('user-a'), isNull);
      expect(await cacheService.readTransactions('user-a'), isNull);
      expect(await cacheService.readCategories('user-a'), isNull);
      expect(await cacheService.readBudgets('user-a'), isNull);
      expect(await storage.readText('user-a', 'accounts.json'), isNull);
      expect(await storage.readText('user-a', 'transactions.json'), isNull);
      expect(await storage.readText('user-a', 'categories.json'), isNull);
      expect(await storage.readText('user-a', 'budgets.json'), isNull);
    },
  );

  test('rejects mismatched schema version and deletes stale cache', () async {
    await storage.writeText(
      'user-a',
      'accounts.json',
      '{"version":999,"userId":"user-a","accounts":[],"holdings":[]}',
    );
    await storage.writeText(
      'user-a',
      'transactions.json',
      '{"version":999,"userId":"user-a","transactions":[]}',
    );
    await storage.writeText(
      'user-a',
      'categories.json',
      '{"version":999,"userId":"user-a","categories":[]}',
    );
    await storage.writeText(
      'user-a',
      'budgets.json',
      '{"version":999,"userId":"user-a","budgets":[]}',
    );

    expect(await cacheService.readAccounts('user-a'), isNull);
    expect(await cacheService.readTransactions('user-a'), isNull);
    expect(await cacheService.readCategories('user-a'), isNull);
    expect(await cacheService.readBudgets('user-a'), isNull);
    expect(await storage.readText('user-a', 'accounts.json'), isNull);
    expect(await storage.readText('user-a', 'transactions.json'), isNull);
    expect(await storage.readText('user-a', 'categories.json'), isNull);
    expect(await storage.readText('user-a', 'budgets.json'), isNull);
  });

  test(
    'degrades gracefully when storage throws (e.g. blocked or quota exceeded)',
    () async {
      final failingService = StartupCacheService(
        storage: _FailingStartupCacheStorage(),
      );

      expect(await failingService.readAccounts('user-a'), isNull);
      expect(await failingService.readTransactions('user-a'), isNull);
      expect(await failingService.readCategories('user-a'), isNull);
      expect(await failingService.readBudgets('user-a'), isNull);

      await expectLater(
        failingService.writeAccounts(
          userId: 'user-a',
          accounts: const [],
          holdings: const [],
          syncedAt: DateTime.utc(2026, 12, 3),
        ),
        completes,
      );
      await expectLater(
        failingService.writeTransactions(
          userId: 'user-a',
          transactions: const [],
          syncedAt: DateTime.utc(2026, 12, 3),
        ),
        completes,
      );
      await expectLater(
        failingService.writeCategories(
          userId: 'user-a',
          categories: const [],
          syncedAt: DateTime.utc(2026, 12, 3),
        ),
        completes,
      );
      await expectLater(
        failingService.writeBudgets(
          userId: 'user-a',
          budgets: const [],
          syncedAt: DateTime.utc(2026, 12, 3),
        ),
        completes,
      );
      await expectLater(failingService.clearUserCache('user-a'), completes);
    },
  );

  test(
    'isolates users by prefix and evicts only corrupted entry in key-value storage',
    () async {
      final kvStorage = _PrefixMemoryStartupCacheStorage();
      final kvService = StartupCacheService(storage: kvStorage);
      final syncedAt = DateTime.utc(2026, 12, 3, 14, 42);

      await kvService.writeCategories(
        userId: 'user/a:1',
        categories: [
          Category(
            id: 'cat-1',
            name: 'Food',
            type: CategoryType.expense,
            icon: Icons.restaurant,
            color: const Color(0xFFE53935),
          ),
        ],
        syncedAt: syncedAt,
      );
      await kvService.writeBudgets(
        userId: 'user/a:1',
        budgets: [
          Budget(
            id: 'bud-1',
            name: 'Monthly Food',
            amount: 5000,
            type: BudgetType.expense,
            icon: Icons.restaurant,
            color: const Color(0xFFE53935),
            categoryIds: const ['cat-1'],
            sortOrder: 0,
          ),
        ],
        syncedAt: syncedAt,
      );
      await kvService.writeCategories(
        userId: 'user/b:2',
        categories: [
          Category(
            id: 'cat-2',
            name: 'Salary',
            type: CategoryType.income,
            icon: Icons.payments,
            color: const Color(0xFF43A047),
          ),
        ],
        syncedAt: syncedAt,
      );

      // ทำให้ budgets ของ user/a:1 เสีย แต่ categories ของ user/a:1 ยังต้องอ่านได้ปกติ
      await kvStorage.writeText('user/a:1', 'budgets.json', '{corrupt');
      expect(await kvService.readBudgets('user/a:1'), isNull);
      expect(await kvStorage.readText('user/a:1', 'budgets.json'), isNull);
      expect(
        (await kvService.readCategories('user/a:1'))!.categories.single.id,
        'cat-1',
      );

      // clearUserCache ลบเฉพาะ prefix ของ user/a:1 ไม่กระทบ user/b:2
      await kvService.clearUserCache('user/a:1');
      expect(await kvService.readCategories('user/a:1'), isNull);
      expect(
        (await kvService.readCategories('user/b:2'))!.categories.single.id,
        'cat-2',
      );
    },
  );
}

class _FailingStartupCacheStorage implements StartupCacheStorage {
  @override
  Future<String?> readText(String userId, String fileName) async =>
      throw StateError('IndexedDB blocked');

  @override
  Future<void> writeText(
    String userId,
    String fileName,
    String content,
  ) async => throw StateError('QuotaExceededError');

  @override
  Future<void> deleteFile(String userId, String fileName) async =>
      throw StateError('IndexedDB delete failed');

  @override
  Future<void> clearUser(String userId) async =>
      throw StateError('IndexedDB clear failed');
}

class _PrefixMemoryStartupCacheStorage implements StartupCacheStorage {
  final Map<String, String> _entries = {};

  static String _sanitize(String value) =>
      value.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');

  static String _key(String userId, String fileName) =>
      'v1/${_sanitize(userId)}/${_sanitize(fileName)}';

  static String _prefix(String userId) => 'v1/${_sanitize(userId)}/';

  @override
  Future<String?> readText(String userId, String fileName) async =>
      _entries[_key(userId, fileName)];

  @override
  Future<void> writeText(String userId, String fileName, String content) async {
    _entries[_key(userId, fileName)] = content;
  }

  @override
  Future<void> deleteFile(String userId, String fileName) async {
    _entries.remove(_key(userId, fileName));
  }

  @override
  Future<void> clearUser(String userId) async {
    final prefix = _prefix(userId);
    _entries.removeWhere((key, _) => key.startsWith(prefix));
  }
}
