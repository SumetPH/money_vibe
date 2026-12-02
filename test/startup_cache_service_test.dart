import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_vibe/models/account.dart';
import 'package:money_vibe/models/stock_holding.dart';
import 'package:money_vibe/models/transaction.dart';
import 'package:money_vibe/services/startup_cache_service.dart';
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

    await cacheService.writeTransactions(userId: 'user-a', transactions: [txA]);
    await cacheService.writeTransactions(userId: 'user-b', transactions: [txB]);

    expect(
      (await cacheService.readTransactions('user-a'))!.transactions.single.id,
      'tx-a',
    );
    expect(
      (await cacheService.readTransactions('user-b'))!.transactions.single.id,
      'tx-b',
    );

    await cacheService.clearUserCache('user-a');

    expect(await cacheService.readTransactions('user-a'), isNull);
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

      expect(await cacheService.readAccounts('user-a'), isNull);
      expect(await cacheService.readTransactions('user-a'), isNull);
      expect(await storage.readText('user-a', 'accounts.json'), isNull);
      expect(await storage.readText('user-a', 'transactions.json'), isNull);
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

    expect(await cacheService.readAccounts('user-a'), isNull);
    expect(await cacheService.readTransactions('user-a'), isNull);
    expect(await storage.readText('user-a', 'accounts.json'), isNull);
    expect(await storage.readText('user-a', 'transactions.json'), isNull);
  });
}
