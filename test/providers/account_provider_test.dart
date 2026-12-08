import 'package:flutter_test/flutter_test.dart';
import 'package:money_vibe/models/account.dart';
import 'package:money_vibe/models/investment_plan.dart';
import 'package:money_vibe/models/portfolio_annual_report.dart';
import 'package:money_vibe/models/stock_holding.dart';
import 'package:money_vibe/models/stock_purchase.dart';
import 'package:money_vibe/models/stock_trade.dart';
import 'package:money_vibe/providers/account_provider.dart';
import 'package:money_vibe/providers/sync_provider.dart';
import 'package:money_vibe/repositories/database_repository.dart';
import 'package:money_vibe/services/database_manager.dart';
import 'package:money_vibe/services/startup_cache_service.dart';
import 'package:money_vibe/services/startup_cache_storage.dart';

class _NoopCacheStorage implements StartupCacheStorage {
  @override
  Future<void> clearUser(String userId) async {}

  @override
  Future<void> deleteFile(String userId, String fileName) async {}

  @override
  Future<String?> readText(String userId, String fileName) async => null;

  @override
  Future<void> writeText(
    String userId,
    String fileName,
    String content,
  ) async {}
}

class _FakeDatabaseRepository implements DatabaseRepository {
  List<Account> accounts = [];
  List<StockHolding> holdings = [];
  int secondaryQueryCount = 0;
  int batchMarketRpcCalls = 0;
  int executeBuyRpcCalls = 0;
  int executeSellRpcCalls = 0;
  int legacySingleMarketUpdateCalls = 0;
  bool failNextRpc = false;
  Map<String, DateTime> rpcSyncResponse = {
    'accounts': DateTime.utc(2026, 12, 8, 8, 0, 0),
    'portfolio': DateTime.utc(2026, 12, 8, 8, 0, 1),
  };

  @override
  String? get currentUserId => 'user-1';

  @override
  Future<List<Account>> getAccounts() async => List.of(accounts);

  @override
  Future<List<StockHolding>> getPortfolioHoldings() async => List.of(holdings);

  @override
  Future<List<StockTrade>> getStockTrades() async {
    secondaryQueryCount++;
    return [];
  }

  @override
  Future<List<StockPurchase>> getStockPurchases() async {
    secondaryQueryCount++;
    return [];
  }

  @override
  Future<List<PortfolioAnnualReport>> getPortfolioAnnualReports() async {
    secondaryQueryCount++;
    return [];
  }

  @override
  Future<List<InvestmentPlanMonthStatus>>
  getInvestmentPlanMonthStatuses() async {
    secondaryQueryCount++;
    return [];
  }

  @override
  Future<List<PortfolioAllocationTarget>>
  getPortfolioAllocationTargets() async {
    secondaryQueryCount++;
    return [];
  }

  @override
  Future<void> updateHoldingMarketData(StockHolding holding) async {
    legacySingleMarketUpdateCalls++;
  }

  @override
  Future<Map<String, DateTime>> batchUpdatePortfolioMarketData({
    required String portfolioId,
    required List<StockHolding> holdings,
    double? exchangeRate,
  }) async {
    batchMarketRpcCalls++;
    if (failNextRpc) throw StateError('rpc failed');
    return rpcSyncResponse;
  }

  @override
  Future<Map<String, DateTime>> executeStockBuy({
    required StockPurchase purchase,
    required StockHolding holding,
    required bool isNewHolding,
    required double newCashBalance,
  }) async {
    executeBuyRpcCalls++;
    if (failNextRpc) throw StateError('buy rpc failed');
    return rpcSyncResponse;
  }

  @override
  Future<Map<String, DateTime>> executeStockSell({
    required StockTrade trade,
    required String holdingId,
    required bool isFullSell,
    required double remainingShares,
    required double remainingCostBasisUsd,
    required double? peakProfitPct,
    required double newCashBalance,
  }) async {
    executeSellRpcCalls++;
    if (failNextRpc) throw StateError('sell rpc failed');
    return rpcSyncResponse;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _FakeDatabaseRepository fakeRepo;
  late AccountProvider provider;
  late List<(Set<SyncModule>, Map<SyncModule, DateTime>?)> recordedMutations;

  final portfolioAccount = Account(
    id: 'port-1',
    name: 'US Portfolio',
    type: AccountType.portfolio,
    initialBalance: 0,
    currency: 'USD',
    cashBalance: 1000.0,
    exchangeRate: 34.0,
  );
  final holdingVoo = StockHolding(
    id: 'h-voo',
    portfolioId: 'port-1',
    ticker: 'VOO',
    name: 'Vanguard S&P 500',
    shares: 2.0,
    priceUsd: 500.0,
    costBasisUsd: 480.0,
    sortOrder: 0,
  );

  setUp(() {
    fakeRepo = _FakeDatabaseRepository()
      ..accounts = [portfolioAccount]
      ..holdings = [holdingVoo];
    DatabaseManager().repository = fakeRepo;
    recordedMutations = [];
    provider = AccountProvider(
      cacheService: StartupCacheService(storage: _NoopCacheStorage()),
      onLocalMutation: (modules, {serverTimestamps}) async {
        recordedMutations.add((modules, serverTimestamps));
      },
    );
  });

  test(
    'reloadPersistedData(includeSecondary: false) skips secondary portfolio queries after initial load',
    () async {
      await provider.init();
      // Let background secondary load finish
      await Future<void>.delayed(Duration.zero);
      expect(fakeRepo.secondaryQueryCount, 5);

      // Account-only reload must NOT re-query the 5 secondary portfolio tables
      await provider.reloadPersistedData(includeSecondary: false);
      await Future<void>.delayed(Duration.zero);
      expect(fakeRepo.secondaryQueryCount, 5);

      // Portfolio-triggered reload refreshes secondary tables
      await provider.reloadPersistedData(includeSecondary: true);
      await Future<void>.delayed(Duration.zero);
      expect(fakeRepo.secondaryQueryCount, 10);
    },
  );

  test(
    'updatePortfolioMarketData uses single batch RPC and skips unchanged data',
    () async {
      await provider.init();

      // Unchanged price and rate -> zero RPC calls
      await provider.updatePortfolioMarketData(
        portfolioId: 'port-1',
        holdings: [holdingVoo.copyWith(priceUsd: 500.0)],
        exchangeRate: 34.0,
      );
      expect(fakeRepo.batchMarketRpcCalls, 0);
      expect(fakeRepo.legacySingleMarketUpdateCalls, 0);

      // Changed price and rate -> exactly 1 batch RPC and forwards server timestamps
      await provider.updatePortfolioMarketData(
        portfolioId: 'port-1',
        holdings: [holdingVoo.copyWith(priceUsd: 520.0)],
        exchangeRate: 35.0,
      );
      expect(fakeRepo.batchMarketRpcCalls, 1);
      expect(fakeRepo.legacySingleMarketUpdateCalls, 0);
      expect(provider.getHoldings('port-1').first.priceUsd, 520.0);
      expect(provider.findById('port-1')!.exchangeRate, 35.0);
      expect(recordedMutations, hasLength(1));
      expect(recordedMutations.first.$1, {
        SyncModule.accounts,
        SyncModule.portfolio,
      });
      expect(
        recordedMutations.first.$2?[SyncModule.portfolio],
        fakeRepo.rpcSyncResponse['portfolio'],
      );
    },
  );

  test(
    'buyHolding executes single atomic RPC and rolls back cleanly on failure',
    () async {
      await provider.init();

      final purchase = StockPurchase(
        id: 'buy-1',
        portfolioId: 'port-1',
        holdingId: 'h-voo',
        ticker: 'VOO',
        sharesBought: 1.0,
        buyPriceUsd: 510.0,
        cashPaidUsd: 510.0,
        boughtAt: DateTime(2026, 12, 8, 10, 0),
        createdAt: DateTime(2026, 12, 8, 10, 0),
      );
      final updatedHolding = holdingVoo.copyWith(
        shares: 3.0,
        costBasisUsd: 490.0,
      );

      await provider.buyHolding(
        purchase: purchase,
        updatedHolding: updatedHolding,
      );
      expect(fakeRepo.executeBuyRpcCalls, 1);
      expect(provider.findById('port-1')!.cashBalance, 490.0);
      expect(provider.getHoldings('port-1').first.shares, 3.0);
      expect(recordedMutations.last.$1, {
        SyncModule.accounts,
        SyncModule.portfolio,
      });

      // Failure rolls back cash, holding, and purchase list
      fakeRepo.failNextRpc = true;
      final failedPurchase = StockPurchase(
        id: 'buy-2',
        portfolioId: 'port-1',
        holdingId: 'h-voo',
        ticker: 'VOO',
        sharesBought: 1.0,
        buyPriceUsd: 510.0,
        cashPaidUsd: 100.0,
        boughtAt: DateTime(2026, 12, 8, 10, 5),
        createdAt: DateTime(2026, 12, 8, 10, 5),
      );
      await expectLater(
        provider.buyHolding(
          purchase: failedPurchase,
          updatedHolding: updatedHolding.copyWith(shares: 4.0),
        ),
        throwsStateError,
      );
      expect(provider.findById('port-1')!.cashBalance, 490.0);
      expect(provider.getHoldings('port-1').first.shares, 3.0);
      expect(provider.stockPurchases.any((p) => p.id == 'buy-2'), isFalse);
    },
  );

  test(
    'sellHolding executes single atomic RPC, rejects invalid shares, and rolls back on failure',
    () async {
      await provider.init();

      // Rejects selling more than held without calling RPC
      await expectLater(
        provider.sellHolding(
          portfolioId: 'port-1',
          holdingId: 'h-voo',
          sharesSold: 5.0,
          sellPriceUsd: 520.0,
          cashReceivedUsd: 2600.0,
          remainingShares: 0,
          resetPeakProfit: false,
        ),
        throwsArgumentError,
      );
      expect(fakeRepo.executeSellRpcCalls, 0);

      // Valid partial sell calls single RPC
      await provider.sellHolding(
        portfolioId: 'port-1',
        holdingId: 'h-voo',
        sharesSold: 0.5,
        sellPriceUsd: 520.0,
        cashReceivedUsd: 260.0,
        remainingShares: 1.5,
        resetPeakProfit: false,
      );
      expect(fakeRepo.executeSellRpcCalls, 1);
      expect(provider.findById('port-1')!.cashBalance, 1260.0);
      expect(provider.getHoldings('port-1').first.shares, 1.5);

      // Failed full sell rolls back holding and cash
      fakeRepo.failNextRpc = true;
      await expectLater(
        provider.sellHolding(
          portfolioId: 'port-1',
          holdingId: 'h-voo',
          sharesSold: 1.5,
          sellPriceUsd: 520.0,
          cashReceivedUsd: 780.0,
          remainingShares: 0,
          resetPeakProfit: false,
        ),
        throwsStateError,
      );
      expect(provider.findById('port-1')!.cashBalance, 1260.0);
      expect(provider.getHoldings('port-1'), hasLength(1));
      expect(provider.getHoldings('port-1').first.shares, 1.5);
    },
  );
}
