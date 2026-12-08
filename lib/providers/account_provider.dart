import 'dart:async';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../repositories/database_repository.dart';
import '../services/database_manager.dart';
import '../services/exchange_rate_service.dart';
import '../services/legacy_net_worth_filter_store.dart';
import '../services/startup_cache_service.dart';
import '../models/account.dart';
import '../models/stock_holding.dart';
import '../models/stock_trade.dart';
import '../models/stock_purchase.dart';
import '../models/transaction.dart';
import '../models/portfolio_annual_report.dart';
import '../models/investment_plan.dart';
import 'sync_provider.dart';

typedef AccountLocalMutationCallback =
    Future<void> Function(
      Set<SyncModule> modules, {
      Map<SyncModule, DateTime>? serverTimestamps,
    });

class AccountProvider extends ChangeNotifier {
  AccountLocalMutationCallback? onLocalMutation;

  AccountProvider({StartupCacheService? cacheService, this.onLocalMutation})
    : _cacheService = cacheService ?? StartupCacheService.instance;

  final _uuid = const Uuid();
  final DatabaseManager _dbManager = DatabaseManager();
  final StartupCacheService _cacheService;
  final List<Account> _accounts = [];
  final Map<String, List<StockHolding>> _holdings =
      {}; // portfolioId → holdings
  final List<StockTrade> _stockTrades = [];
  final List<StockPurchase> _stockPurchases = [];
  final List<PortfolioAnnualReport> _portfolioAnnualReports = [];
  final Map<String, Map<String, InvestmentPlanMonthStatus>>
  _investmentPlanMonthStatuses = {};
  final Map<String, List<PortfolioAllocationTarget>> _allocationTargets = {};

  bool _showHiddenAccounts = false;
  bool _isLoading = false;
  bool _hasLoadedSecondaryData = false;
  int _stateVersion = 0;
  int _secondaryLoadVersion = 0;
  Future<void>? _activeLoad;
  Future<void>? _activeMarketDataUpdate;
  DateTime? _cachedSyncedAt;
  String? _hydratedUserId;

  bool get showHiddenAccounts => _showHiddenAccounts;
  bool get isLoading => _isLoading;

  void toggleShowHiddenAccounts() {
    _showHiddenAccounts = !_showHiddenAccounts;
    notifyListeners();
  }

  // ── Helper ────────────────────────────────────────────────────────────────

  DatabaseRepository get _db => _dbManager.repository;

  void _setLoading(bool value) {
    _isLoading = value;
    notifyListeners();
  }

  @override
  void notifyListeners() {
    _stateVersion++;
    super.notifyListeners();
  }

  // ── Init ──────────────────────────────────────────────────────────────────

  Future<void> init() =>
      _load(refreshExchangeRate: false, reloadSecondary: true);

  Future<void> _load({
    required bool refreshExchangeRate,
    required bool reloadSecondary,
  }) async {
    final activeLoad = _activeLoad;
    if (activeLoad != null) return activeLoad;

    final load = _runLoad(
      refreshExchangeRate: refreshExchangeRate,
      reloadSecondary: reloadSecondary,
    );
    _activeLoad = load;
    return load;
  }

  Future<void> _runLoad({
    required bool refreshExchangeRate,
    required bool reloadSecondary,
  }) async {
    try {
      await _loadData(
        _activeMarketDataUpdate,
        refreshExchangeRate: refreshExchangeRate,
        reloadSecondary: reloadSecondary,
      );
    } finally {
      _activeLoad = null;
    }
  }

  Future<void> waitForIdle() async {
    final activeLoad = _activeLoad;
    if (activeLoad != null) await activeLoad;
  }

  Future<void> _loadData(
    Future<void>? pendingMarketDataUpdate, {
    required bool refreshExchangeRate,
    required bool reloadSecondary,
  }) async {
    debugPrint('AccountProvider: Initializing...');
    _setLoading(true);

    try {
      if (pendingMarketDataUpdate != null) {
        await pendingMarketDataUpdate;
      }
      final loadVersion = _stateVersion;
      final results = await Future.wait<Object>([
        _db.getAccounts(),
        _db.getPortfolioHoldings(),
      ]);
      if (_stateVersion != loadVersion) {
        throw StateError('Account state changed during refresh');
      }
      final accounts = results[0] as List<Account>;
      final holdings = results[1] as List<StockHolding>;

      _applyAccountsSnapshot(accounts, holdings);

      debugPrint(
        'AccountProvider: Loaded ${_accounts.length} accounts, ${holdings.length} holdings',
      );

      if (reloadSecondary) {
        final secondaryLoadVersion = ++_secondaryLoadVersion;
        // ไม่ await: โหลดข้อมูลพอร์ตเชิงลึกเบื้องหลังหลังข้อมูลหลักพร้อม
        unawaited(_loadSecondaryPortfolioData(secondaryLoadVersion));
      }
      if (refreshExchangeRate) unawaited(_refreshForeignExchangeRates());
      unawaited(_migrateLegacyNetWorthFilter());
      _scheduleCachePersist();
    } catch (e) {
      debugPrint('AccountProvider: Init error: $e');
      rethrow;
    } finally {
      _setLoading(false);
    }
  }

  void _applyAccountsSnapshot(
    List<Account> accounts,
    List<StockHolding> holdings,
  ) {
    final sortedAccounts = List<Account>.of(accounts)
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    _accounts
      ..clear()
      ..addAll(sortedAccounts);
    _holdings.clear();
    for (final holding in holdings) {
      _holdings.putIfAbsent(holding.portfolioId, () => []).add(holding);
    }
    for (final portfolioId in _holdings.keys) {
      _holdings[portfolioId]!.sort(
        (a, b) => a.sortOrder.compareTo(b.sortOrder),
      );
    }
  }

  Future<({bool hit, DateTime? syncedAt})> hydrateFromCache(
    String userId,
  ) async {
    final snapshot = await _cacheService.readAccounts(userId);
    if (snapshot == null) return (hit: false, syncedAt: null);
    if (_activeLoad != null) return (hit: false, syncedAt: null);
    final currentUserId = _dbManager.repositoryOrNull?.currentUserId;
    if (currentUserId != null && currentUserId != userId) {
      return (hit: false, syncedAt: null);
    }

    _applyAccountsSnapshot(snapshot.accounts, snapshot.holdings);
    _cachedSyncedAt = snapshot.syncedAt;
    _hydratedUserId = userId;
    notifyListeners();

    final secondaryLoadVersion = ++_secondaryLoadVersion;
    unawaited(_loadSecondaryPortfolioData(secondaryLoadVersion));
    return (hit: true, syncedAt: snapshot.syncedAt);
  }

  Future<void> persistCache({DateTime? syncedAt}) async {
    if (syncedAt != null) {
      _cachedSyncedAt = syncedAt;
    }
    final userId =
        _dbManager.repositoryOrNull?.currentUserId ?? _hydratedUserId;
    if (userId == null || userId.isEmpty) return;

    final allHoldings = [for (final list in _holdings.values) ...list];
    await _cacheService.writeAccounts(
      userId: userId,
      accounts: List<Account>.of(_accounts),
      holdings: allHoldings,
      syncedAt: _cachedSyncedAt,
    );
  }

  void _scheduleCachePersist() {
    unawaited(persistCache());
  }

  void _notifyLocalMutation(
    Set<SyncModule> modules, {
    Map<SyncModule, DateTime>? serverTimestamps,
  }) {
    final callback = onLocalMutation;
    if (callback == null || modules.isEmpty) return;
    unawaited(
      callback(modules, serverTimestamps: serverTimestamps).catchError((
        Object e,
      ) {
        debugPrint('AccountProvider: Error acknowledging mutation: $e');
      }),
    );
  }

  Future<void> _loadSecondaryPortfolioData(int loadVersion) async {
    try {
      final results = await Future.wait<Object>([
        _db.getStockTrades(),
        _db.getStockPurchases(),
        _db.getPortfolioAnnualReports(),
        _db.getInvestmentPlanMonthStatuses(),
        _db.getPortfolioAllocationTargets(),
      ]);
      if (loadVersion != _secondaryLoadVersion) return;

      final stockTrades = results[0] as List<StockTrade>;
      final stockPurchases = results[1] as List<StockPurchase>;
      final annualReports = results[2] as List<PortfolioAnnualReport>;
      final investmentPlanStatuses =
          results[3] as List<InvestmentPlanMonthStatus>;
      final allocationTargets = results[4] as List<PortfolioAllocationTarget>;

      _stockTrades
        ..clear()
        ..addAll(stockTrades)
        ..sort((a, b) => b.soldAt.compareTo(a.soldAt));
      _stockPurchases
        ..clear()
        ..addAll(stockPurchases);
      _sortStockPurchases();
      _portfolioAnnualReports
        ..clear()
        ..addAll(annualReports)
        ..sort((a, b) => b.year.compareTo(a.year));
      _investmentPlanMonthStatuses.clear();
      for (final status in investmentPlanStatuses) {
        _investmentPlanMonthStatuses
            .putIfAbsent(status.portfolioId, () => {})
            .addAll({status.dcaMonth: status});
      }
      _allocationTargets.clear();
      for (final target in allocationTargets) {
        _allocationTargets
            .putIfAbsent(target.portfolioId, () => [])
            .add(target);
      }
      for (final portfolioId in _allocationTargets.keys) {
        _sortAllocationTargets(portfolioId);
      }

      _hasLoadedSecondaryData = true;
      debugPrint(
        'AccountProvider: Loaded secondary portfolio data '
        '(${stockTrades.length} trades, ${stockPurchases.length} purchases, '
        '${annualReports.length} annual reports, '
        '${investmentPlanStatuses.length} plan statuses, '
        '${allocationTargets.length} allocation targets)',
      );
      notifyListeners();
    } catch (e) {
      debugPrint('AccountProvider: Secondary portfolio load error: $e');
    }
  }

  /// Reload accounts from database (used after restore/mode switch)
  Future<void> reload() async {
    debugPrint('AccountProvider: Reloading...');
    return _load(refreshExchangeRate: true, reloadSecondary: true);
  }

  Future<void> reloadPersistedData({bool includeSecondary = false}) async {
    debugPrint(
      'AccountProvider: Reloading persisted data (includeSecondary=$includeSecondary)...',
    );
    return _load(
      refreshExchangeRate: false,
      reloadSecondary: includeSecondary || !_hasLoadedSecondaryData,
    );
  }

  /// Fetch rate เทียบ THB และ update ทุกบัญชีสกุลต่างประเทศที่ autoUpdateRate == true
  /// ดึงครั้งเดียวต่อสกุล แม้มีหลายบัญชีสกุลเดียวกัน
  Future<bool> refreshForeignExchangeRates() => _refreshForeignExchangeRates();

  Future<bool> _refreshForeignExchangeRates() async {
    final currencies = _accounts
        .where((a) => a.isForeignCurrency && a.autoUpdateRate)
        .map((a) => a.currency)
        .toSet();
    if (currencies.isEmpty) return false;
    final results = await Future.wait(currencies.map(_refreshExchangeRateFor));
    return results.any((updated) => updated);
  }

  Future<bool> _refreshExchangeRateFor(String currency) async {
    try {
      final rate = await const ExchangeRateService().fetchRateToThb(currency);
      debugPrint('AccountProvider: $currency/THB rate fetched: $rate');
      // อ่าน account ล่าสุดจาก _accounts เพราะอาจถูก reload ระหว่างรอ API
      final targets = _accounts
          .where((a) => a.currency == currency && a.autoUpdateRate)
          .toList();
      if (targets.isEmpty) return false;

      // กรองเฉพาะบัญชีที่เรทเปลี่ยนจริง เพื่อไม่ให้ UI กระตุก และลด write ไป DB ซ้ำซ้อน
      final changedTargets = targets
          .where((acc) => (acc.exchangeRate - rate).abs() >= 0.0001)
          .toList();
      if (changedTargets.isEmpty) {
        debugPrint(
          'AccountProvider: $currency/THB rate unchanged ($rate), skipping update.',
        );
        return false;
      }

      for (final acc in changedTargets) {
        final idx = _accounts.indexWhere((a) => a.id == acc.id);
        if (idx != -1) {
          _accounts[idx] = _accounts[idx].copyWith(exchangeRate: rate);
        }
      }
      notifyListeners();
      await Future.wait(
        changedTargets.map(
          (acc) => _db.updateAccountExchangeRate(acc.id, exchangeRate: rate),
        ),
      );
      _scheduleCachePersist();
      _notifyLocalMutation({SyncModule.accounts});
      return true;
    } catch (e) {
      // Silently fail — ใช้ rate เก่าต่อไป (offline-safe)
      debugPrint('AccountProvider: Failed to fetch $currency/THB rate: $e');
      return false;
    }
  }

  // ── Getters ───────────────────────────────────────────────────────────────

  List<Account> get accounts => List.unmodifiable(_accounts);

  List<Account> get visibleAccounts {
    if (_showHiddenAccounts) {
      return List.unmodifiable(_accounts);
    }
    return _accounts.where((a) => !a.isHidden).toList();
  }

  List<Account> get debtAccounts => _accounts
      .where(
        (a) =>
            (a.type == AccountType.debt || a.type == AccountType.creditCard) &&
            !a.isHidden,
      )
      .toList();

  Account? findById(String id) {
    try {
      return _accounts.firstWhere((a) => a.id == id);
    } catch (_) {
      return null;
    }
  }

  List<StockHolding> getHoldings(String portfolioId) =>
      List.unmodifiable(_holdings[portfolioId] ?? []);

  List<StockTrade> get stockTrades => List.unmodifiable(_stockTrades);
  List<StockPurchase> get stockPurchases => List.unmodifiable(_stockPurchases);

  List<StockTrade> getStockTradesForPortfolio(String portfolioId) =>
      List.unmodifiable(
        _stockTrades.where((trade) => trade.portfolioId == portfolioId),
      );

  List<PortfolioAnnualReport> get portfolioAnnualReports =>
      List.unmodifiable(_portfolioAnnualReports);

  InvestmentPlanMonthStatus? getInvestmentPlanMonthStatus(
    String portfolioId, {
    String? dcaMonth,
  }) {
    final month = dcaMonth ?? currentInvestmentMonthKey();
    return _investmentPlanMonthStatuses[portfolioId]?[month];
  }

  bool isInvestmentPlanDcaCompleted(String portfolioId, {String? dcaMonth}) =>
      getInvestmentPlanMonthStatus(
        portfolioId,
        dcaMonth: dcaMonth,
      )?.dcaCompleted ??
      false;

  List<PortfolioAllocationTarget> getPortfolioAllocationTargets(
    String portfolioId,
  ) => List.unmodifiable(_allocationTargets[portfolioId] ?? []);

  PortfolioAllocationTarget? findPortfolioAllocationTarget({
    required String portfolioId,
    required String ticker,
  }) {
    final normalizedTicker = ticker.trim().toUpperCase();
    for (final target in _allocationTargets[portfolioId] ?? const []) {
      if (target.ticker.trim().toUpperCase() == normalizedTicker) {
        return target;
      }
    }
    return null;
  }

  List<PortfolioAnnualReport> getPortfolioAnnualReportsForPortfolio(
    String portfolioId,
  ) => List.unmodifiable(
    _portfolioAnnualReports.where((r) => r.portfolioId == portfolioId),
  );

  Future<void> setInvestmentPlanDcaCompleted({
    required String portfolioId,
    required bool completed,
    String? dcaMonth,
  }) async {
    _secondaryLoadVersion++;
    final month = dcaMonth ?? currentInvestmentMonthKey();
    final previous = Map<String, InvestmentPlanMonthStatus>.from(
      _investmentPlanMonthStatuses[portfolioId] ?? {},
    );
    final existing = previous[month];
    final updated =
        existing?.copyWith(dcaCompleted: completed) ??
        InvestmentPlanMonthStatus(
          id: generateId(),
          portfolioId: portfolioId,
          dcaMonth: month,
          dcaCompleted: completed,
        );

    _investmentPlanMonthStatuses.putIfAbsent(portfolioId, () => {}).addAll({
      month: updated,
    });
    notifyListeners();

    try {
      await _db.upsertInvestmentPlanMonthStatus(updated);
      _notifyLocalMutation({SyncModule.portfolio});
    } catch (e) {
      debugPrint('AccountProvider: Error updating DCA status: $e');
      if (previous.isEmpty) {
        _investmentPlanMonthStatuses.remove(portfolioId);
      } else {
        _investmentPlanMonthStatuses[portfolioId] = previous;
      }
      notifyListeners();
      rethrow;
    }
  }

  Future<void> upsertPortfolioAllocationTarget(
    PortfolioAllocationTarget target,
  ) async {
    _secondaryLoadVersion++;
    final previous = List<PortfolioAllocationTarget>.from(
      _allocationTargets[target.portfolioId] ?? const [],
    );
    final list = _allocationTargets.putIfAbsent(target.portfolioId, () => []);
    final idx = list.indexWhere((item) => item.id == target.id);
    if (idx == -1) {
      final tickerIdx = list.indexWhere(
        (item) =>
            item.ticker.trim().toUpperCase() ==
            target.ticker.trim().toUpperCase(),
      );
      if (tickerIdx == -1) {
        list.add(target);
      } else {
        list[tickerIdx] = target;
      }
    } else {
      list[idx] = target;
    }
    _sortAllocationTargets(target.portfolioId);
    notifyListeners();

    try {
      await _db.upsertPortfolioAllocationTarget(target);
      _notifyLocalMutation({SyncModule.portfolio});
    } catch (e) {
      debugPrint('AccountProvider: Error updating allocation target: $e');
      if (previous.isEmpty) {
        _allocationTargets.remove(target.portfolioId);
      } else {
        _allocationTargets[target.portfolioId] = previous;
      }
      notifyListeners();
      rethrow;
    }
  }

  Future<void> updateAllocationTargetForHolding({
    required String portfolioId,
    required StockHolding holding,
    required double targetPercent,
    required bool isEnabled,
  }) {
    final existing = findPortfolioAllocationTarget(
      portfolioId: portfolioId,
      ticker: holding.ticker,
    );
    final target =
        existing?.copyWith(
          holdingId: holding.id,
          targetPercent: targetPercent < 0 ? 0 : targetPercent,
          isEnabled: isEnabled,
          sortOrder: holding.sortOrder,
        ) ??
        PortfolioAllocationTarget(
          id: generateId(),
          portfolioId: portfolioId,
          holdingId: holding.id,
          ticker: holding.ticker,
          targetPercent: targetPercent < 0 ? 0 : targetPercent,
          isEnabled: isEnabled,
          sortOrder: holding.sortOrder,
        );
    return upsertPortfolioAllocationTarget(target);
  }

  Future<void> addPortfolioAnnualReport(PortfolioAnnualReport report) async {
    _validatePortfolioAnnualReport(report);
    _secondaryLoadVersion++;

    await _db.insertPortfolioAnnualReport(report);
    _portfolioAnnualReports.add(report);
    _portfolioAnnualReports.sort((a, b) => b.year.compareTo(a.year));
    notifyListeners();
    _notifyLocalMutation({SyncModule.portfolio});
  }

  Future<void> updatePortfolioAnnualReport(PortfolioAnnualReport report) async {
    _validatePortfolioAnnualReport(report);
    _secondaryLoadVersion++;

    await _db.updatePortfolioAnnualReport(report);
    final idx = _portfolioAnnualReports.indexWhere((r) => r.id == report.id);
    if (idx != -1) {
      _portfolioAnnualReports[idx] = report;
      _portfolioAnnualReports.sort((a, b) => b.year.compareTo(a.year));
      notifyListeners();
    }
    _notifyLocalMutation({SyncModule.portfolio});
  }

  Future<void> deletePortfolioAnnualReport(String id) async {
    _secondaryLoadVersion++;
    await _db.deletePortfolioAnnualReport(id);
    _portfolioAnnualReports.removeWhere((r) => r.id == id);
    notifyListeners();
    _notifyLocalMutation({SyncModule.portfolio});
  }

  double getRemainingPrincipalPool(
    String portfolioId,
    List<AppTransaction> transactions, {
    int? targetYear,
  }) {
    final portfolio = findById(portfolioId);
    if (portfolio == null) return 0.0;

    // Hybrid Logic: Calculate Total Inflows (Deposits) to the portfolio
    // 1. Get annual reports for this portfolio
    final annualReports = getPortfolioAnnualReportsForPortfolio(portfolioId)
        .where((report) => targetYear == null || report.year <= targetYear)
        .toList();
    final reportedYears = annualReports.map((r) => r.year).toSet();

    double totalInflows = portfolio.initialBalance;

    // 2. Add inflows from annual reports
    for (final report in annualReports) {
      totalInflows += report.inflowUsd;
    }

    // 3. Add inflows from transactions ONLY for years NOT in reportedYears
    for (final tx in transactions) {
      if (targetYear != null && tx.dateTime.year > targetYear) continue;
      if (reportedYears.contains(tx.dateTime.year)) continue;

      if (tx.toAccountId == portfolioId && tx.type.usesDestinationAccount) {
        if (tx.toAmount != null && tx.toAmount! > 0) {
          totalInflows += tx.toAmount!;
        } else {
          final sourceAcc = findById(tx.accountId);
          if (sourceAcc != null && sourceAcc.currency != portfolio.currency) {
            // Fallback: convert using current exchange rate if missing
            final rate = portfolio.exchangeRate > 0
                ? portfolio.exchangeRate
                : 35.0;
            totalInflows += tx.amount / rate;
          } else {
            totalInflows += tx.amount;
          }
        }
      } else if (tx.accountId == portfolioId &&
          tx.type == TransactionType.increaseBalance) {
        totalInflows += tx.amount;
      }
    }

    // 2. Calculate Total Remitted from annual broker reports.
    final totalRemitted = annualReports.fold(
      0.0,
      (sum, report) => sum + report.remittedUsd,
    );

    final totalPrincipalRepatriated = totalRemitted > totalInflows
        ? totalInflows
        : totalRemitted;
    double remaining = totalInflows - totalPrincipalRepatriated;
    return remaining < 0 ? 0.0 : remaining;
  }

  String resolveStockLogoUrl({
    required String portfolioId,
    required String ticker,
    String fallback = '',
  }) {
    if (fallback.trim().isNotEmpty) return fallback.trim();
    final normalizedTicker = ticker.trim().toUpperCase();
    if (normalizedTicker.isEmpty) return '';

    final portfolioHoldings = _holdings[portfolioId] ?? const <StockHolding>[];
    for (final holding in portfolioHoldings) {
      if (holding.ticker.trim().toUpperCase() == normalizedTicker &&
          holding.logoUrl.trim().isNotEmpty) {
        return holding.logoUrl.trim();
      }
    }

    for (final holdings in _holdings.values) {
      for (final holding in holdings) {
        if (holding.ticker.trim().toUpperCase() == normalizedTicker &&
            holding.logoUrl.trim().isNotEmpty) {
          return holding.logoUrl.trim();
        }
      }
    }

    return '';
  }

  // ── Balance computation ───────────────────────────────────────────────────

  double getBalance(String accountId, List<AppTransaction> transactions) {
    final account = findById(accountId);
    if (account == null) return 0;

    // Portfolio: balance = cash balance + holdings value in the portfolio currency
    if (account.isPortfolio) {
      double total = account.cashBalance;
      for (final h in (_holdings[accountId] ?? [])) {
        total += h.shares * h.priceUsd;
      }
      return total;
    }

    // Regular accounts: computed from transactions (in account's native currency)
    double balance = account.initialBalance;

    for (final tx in transactions) {
      if (tx.accountId == accountId) {
        if (tx.type == TransactionType.income ||
            tx.type == TransactionType.increaseBalance) {
          balance += tx.amount;
        }
        if (tx.type != TransactionType.income &&
            tx.type != TransactionType.increaseBalance) {
          balance -= tx.amount;
        }
      }
      // destination account: ใช้ toAmount ถ้ามี (cross-currency) ไม่งั้นใช้ amount เดิม
      if (tx.toAccountId == accountId && tx.type.usesDestinationAccount) {
        balance += tx.toAmount ?? tx.amount;
      }
    }

    return balance;
  }

  /// คืนค่า balance แปลงเป็น THB เสมอ (สำหรับ net worth และ group totals)
  double getBalanceInThb(String accountId, List<AppTransaction> transactions) {
    final account = findById(accountId);
    if (account == null) return 0;
    final balance = getBalance(accountId, transactions);
    return account.toBaseAmount(balance);
  }

  double getTotalNetWorth(
    List<AppTransaction> transactions, {
    Set<String>? filterIds,
  }) {
    return _accounts
        .where(
          (a) =>
              !a.excludeFromNetWorth &&
              (filterIds == null || filterIds.contains(a.id)),
        )
        .fold(0.0, (sum, a) => sum + getBalanceInThb(a.id, transactions));
  }

  /// บัญชีที่นับในยอดเงินสุทธิหน้า account list; null = ทุกบัญชี
  Set<String>? get netWorthFilterIds {
    if (!_accounts.any((a) => a.isExcludedFromNetWorthFilter)) return null;
    return Set.unmodifiable(
      _accounts.where((a) => !a.isExcludedFromNetWorthFilter).map((a) => a.id),
    );
  }

  /// บันทึกตัวกรองยอดเงินสุทธิลง database; [ids] null = ทุกบัญชี
  Future<void> setNetWorthFilterIds(Set<String>? ids) async {
    bool shouldExclude(Account a) => ids != null && !ids.contains(a.id);
    final changed = _accounts
        .where((a) => a.isExcludedFromNetWorthFilter != shouldExclude(a))
        .toList();
    if (changed.isEmpty) return;

    final previous = List<Account>.from(_accounts);
    _accounts
      ..clear()
      ..addAll(
        previous.map(
          (a) => a.copyWith(isExcludedFromNetWorthFilter: shouldExclude(a)),
        ),
      );
    notifyListeners();

    try {
      await Future.wait([
        _db.updateAccountsNetWorthFilter(
          changed.where(shouldExclude).map((a) => a.id).toList(),
          isExcluded: true,
        ),
        _db.updateAccountsNetWorthFilter(
          changed.where((a) => !shouldExclude(a)).map((a) => a.id).toList(),
          isExcluded: false,
        ),
      ]);
      _scheduleCachePersist();
      _notifyLocalMutation({SyncModule.accounts});
    } catch (e) {
      debugPrint('AccountProvider: Error saving net worth filter: $e');
      _accounts
        ..clear()
        ..addAll(previous);
      notifyListeners();
      rethrow;
    }
  }

  /// ย้ายตัวกรองที่เคยเก็บในเครื่องขึ้น database ครั้งเดียว
  /// ถ้า database มีการเลือกไว้แล้วให้ยึดค่าใน database
  Future<void> _migrateLegacyNetWorthFilter() async {
    final legacyIds = await LegacyNetWorthFilterStore.read();
    if (legacyIds == null) return;
    try {
      if (netWorthFilterIds == null) {
        await setNetWorthFilterIds(legacyIds);
      }
      await LegacyNetWorthFilterStore.clear();
    } catch (e) {
      debugPrint('AccountProvider: Legacy net worth filter migration: $e');
    }
  }

  Map<String, double> getGroupTotals(List<AppTransaction> transactions) {
    final Map<String, double> totals = {};
    final accountsToShow = _showHiddenAccounts
        ? _accounts
        : _accounts.where((a) => !a.isHidden);
    for (final account in accountsToShow) {
      final group = accountTypeDisplayGroup(account.type);
      totals[group] =
          (totals[group] ?? 0) + getBalanceInThb(account.id, transactions);
    }
    return totals;
  }

  // ── Account CRUD ──────────────────────────────────────────────────────────

  Future<void> addAccount(Account account) async {
    // Calculate new sortOrder (max + 10)
    final sortOrder = _accounts.isEmpty
        ? 0
        : (_accounts.map((a) => a.sortOrder).reduce((a, b) => a > b ? a : b) +
              10);
    final updated = account.copyWith(sortOrder: sortOrder);

    _accounts.add(updated);
    // Keep list sorted in memory
    _accounts.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    notifyListeners();

    try {
      await _db.insertAccount(updated);
      _scheduleCachePersist();
      _notifyLocalMutation({SyncModule.accounts});
    } catch (e) {
      debugPrint('AccountProvider: Error adding account: $e');
      _accounts.removeWhere((a) => a.id == updated.id);
      notifyListeners();
      rethrow;
    }
    _refreshRateIfAuto(updated);
  }

  void _refreshRateIfAuto(Account account) {
    if (account.isForeignCurrency && account.autoUpdateRate) {
      unawaited(_refreshExchangeRateFor(account.currency));
    }
  }

  Future<void> updateAccount(Account updated) async {
    final idx = _accounts.indexWhere((a) => a.id == updated.id);
    if (idx == -1) return;

    final oldAccount = _accounts[idx];
    _accounts[idx] = updated;
    // Keep list sorted in memory
    _accounts.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    notifyListeners();

    try {
      await _db.updateAccount(updated);
      _scheduleCachePersist();
      _notifyLocalMutation({SyncModule.accounts});
    } catch (e) {
      debugPrint('AccountProvider: Error updating account: $e');
      _accounts[idx] = oldAccount;
      notifyListeners();
      rethrow;
    }
    // ดึง rate ใหม่เฉพาะตอนเปลี่ยนสกุลหรือเพิ่งเปิด auto-update
    if (oldAccount.currency != updated.currency || !oldAccount.autoUpdateRate) {
      _refreshRateIfAuto(updated);
    }
  }

  Future<void> updateAccountCashBalance(String id, double cashBalance) async {
    final idx = _accounts.indexWhere((a) => a.id == id);
    if (idx == -1) return;

    final oldAccount = _accounts[idx];
    final updated = oldAccount.copyWith(cashBalance: cashBalance);
    _accounts[idx] = updated;
    notifyListeners();

    try {
      await _db.updateAccountCashBalance(id, cashBalance);
      _scheduleCachePersist();
      _notifyLocalMutation({SyncModule.accounts});
    } catch (e) {
      debugPrint('AccountProvider: Error updating account cash balance: $e');
      _accounts[idx] = oldAccount;
      notifyListeners();
      rethrow;
    }
  }

  Future<void> updateAccountExchangeRate(
    String id, {
    required double exchangeRate,
    bool? autoUpdateRate,
  }) async {
    final idx = _accounts.indexWhere((a) => a.id == id);
    if (idx == -1) return;

    final oldAccount = _accounts[idx];
    final updated = oldAccount.copyWith(
      exchangeRate: exchangeRate,
      autoUpdateRate: autoUpdateRate,
    );
    _accounts[idx] = updated;
    notifyListeners();

    try {
      await _db.updateAccountExchangeRate(
        id,
        exchangeRate: exchangeRate,
        autoUpdateRate: autoUpdateRate,
      );
      _scheduleCachePersist();
      _notifyLocalMutation({SyncModule.accounts});
    } catch (e) {
      debugPrint('AccountProvider: Error updating account exchange rate: $e');
      _accounts[idx] = oldAccount;
      notifyListeners();
      rethrow;
    }
  }

  Future<void> deleteAccount(String id) async {
    final idx = _accounts.indexWhere((a) => a.id == id);
    if (idx == -1) return;

    final oldAccount = _accounts[idx];
    final oldHoldings = _holdings[id]?.toList() ?? [];

    _accounts.removeAt(idx);
    _holdings.remove(id);
    notifyListeners();

    try {
      await _db.deleteAccount(id);
      await _db.deleteHoldingsByPortfolio(id);
      _scheduleCachePersist();
      _notifyLocalMutation({SyncModule.accounts, SyncModule.portfolio});
    } catch (e) {
      debugPrint('AccountProvider: Error deleting account: $e');
      _accounts.insert(idx, oldAccount);
      _holdings[id] = oldHoldings;
      notifyListeners();
      rethrow;
    }
  }

  Future<void> reorderAccounts(int oldIndex, int newIndex) async {
    if (oldIndex < newIndex) {
      newIndex -= 1;
    }
    final account = _accounts.removeAt(oldIndex);
    _accounts.insert(newIndex, account);

    // Update sort order for all affected accounts
    for (int i = 0; i < _accounts.length; i++) {
      _accounts[i] = _accounts[i].copyWith(sortOrder: i * 10);
    }
    notifyListeners();

    try {
      await _db.updateAccountSortOrders(_accounts);
      _scheduleCachePersist();
      _notifyLocalMutation({SyncModule.accounts});
    } catch (e) {
      debugPrint('AccountProvider: Error reordering accounts: $e');
      // Note: Full rollback is complex, just reload on error
      await reload();
      rethrow;
    }
  }

  Future<void> reorderAccountsInGroup(
    String groupName,
    int oldIndex,
    int newIndex,
  ) async {
    // Get visible accounts
    final visible = visibleAccounts;

    // Get accounts in this group
    final groupAccounts = visible
        .where((a) => accountTypeDisplayGroup(a.type) == groupName)
        .toList();

    if (groupAccounts.isEmpty) return;
    if (oldIndex < 0 || oldIndex >= groupAccounts.length) return;

    // Clamp to valid range
    if (newIndex < 0) newIndex = 0;
    if (newIndex >= groupAccounts.length) newIndex = groupAccounts.length - 1;

    // If same position, nothing to do
    if (oldIndex == newIndex) return;

    // Find the account being moved
    final movedAccount = groupAccounts[oldIndex];

    // Find target account (where to insert after)
    final targetAccount = groupAccounts[newIndex];

    // Find actual indices in _accounts
    final actualOldIndex = _accounts.indexWhere((a) => a.id == movedAccount.id);
    final actualTargetIndex = _accounts.indexWhere(
      (a) => a.id == targetAccount.id,
    );

    if (actualOldIndex == -1 || actualTargetIndex == -1) return;

    // Calculate new index (after the target)
    var actualNewIndex = actualTargetIndex;
    if (actualOldIndex < actualNewIndex) {
      actualNewIndex += 1;
    }

    // Perform the reorder
    await reorderAccounts(actualOldIndex, actualNewIndex);
  }

  Future<void> reorderAccountGroups(int oldIndex, int newIndex) async {
    final groupedAccounts = <String, List<Account>>{};
    for (final account in _accounts) {
      (groupedAccounts[accountTypeDisplayGroup(account.type)] ??= []).add(
        account,
      );
    }

    final visibleGroupNames = <String>[];
    for (final account in visibleAccounts) {
      final groupName = accountTypeDisplayGroup(account.type);
      if (!visibleGroupNames.contains(groupName)) {
        visibleGroupNames.add(groupName);
      }
    }

    if (oldIndex < 0 || oldIndex >= visibleGroupNames.length) return;
    if (newIndex < 0 || newIndex >= visibleGroupNames.length) return;
    if (oldIndex == newIndex) return;

    final movedGroup = visibleGroupNames.removeAt(oldIndex);
    visibleGroupNames.insert(newIndex, movedGroup);

    final visibleGroups = visibleGroupNames.toSet();
    final reorderedVisibleGroups = visibleGroupNames.iterator;
    final allGroupNames = groupedAccounts.keys.map(
      (groupName) => visibleGroups.contains(groupName)
          ? (reorderedVisibleGroups..moveNext()).current
          : groupName,
    );
    final reorderedAccounts = [
      for (final groupName in allGroupNames) ...groupedAccounts[groupName]!,
    ];

    for (var i = 0; i < reorderedAccounts.length; i++) {
      reorderedAccounts[i] = reorderedAccounts[i].copyWith(sortOrder: i * 10);
    }

    _accounts
      ..clear()
      ..addAll(reorderedAccounts);
    notifyListeners();

    try {
      await _db.updateAccountSortOrders(_accounts);
      _scheduleCachePersist();
      _notifyLocalMutation({SyncModule.accounts});
    } catch (e) {
      debugPrint('AccountProvider: Error reordering account groups: $e');
      await reload();
      rethrow;
    }
  }

  // ── Holdings CRUD ──────────────────────────────────────────────────────────

  Future<void> addHolding(StockHolding holding) async {
    final list = _holdings.putIfAbsent(holding.portfolioId, () => []);

    // Calculate new sortOrder (max + 10) for this portfolio
    final updated = holding.copyWith(sortOrder: _nextHoldingSortOrder(list));

    list.add(updated);
    // Keep list sorted in memory
    list.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    notifyListeners();

    try {
      await _db.insertHolding(updated);
      _scheduleCachePersist();
      _notifyLocalMutation({SyncModule.portfolio});
    } catch (e) {
      debugPrint('AccountProvider: Error adding holding: $e');
      _holdings[holding.portfolioId]?.removeWhere((h) => h.id == updated.id);
      notifyListeners();
      rethrow;
    }
  }

  Future<void> updateHolding(StockHolding updated) async {
    final list = _holdings[updated.portfolioId];
    if (list == null) return;

    final idx = list.indexWhere((h) => h.id == updated.id);
    if (idx == -1) return;

    final oldHolding = list[idx];
    list[idx] = updated;
    // Keep list sorted in memory
    list.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    notifyListeners();

    try {
      await _db.updateHolding(updated);
      _scheduleCachePersist();
      _notifyLocalMutation({SyncModule.portfolio});
    } catch (e) {
      debugPrint('AccountProvider: Error updating holding: $e');
      list[idx] = oldHolding;
      notifyListeners();
      rethrow;
    }
  }

  Future<void> updateHoldingsBatch(List<StockHolding> holdings) async {
    if (holdings.isEmpty) return;
    final portfolioId = holdings.first.portfolioId;
    final list = _holdings[portfolioId];
    if (list == null) return;

    // Update all in memory at once
    for (final h in holdings) {
      final idx = list.indexWhere((e) => e.id == h.id);
      if (idx != -1) list[idx] = h;
    }
    list.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    notifyListeners();

    // Fire all Supabase updates in parallel
    await Future.wait(
      holdings.map(
        (h) => _db.updateHolding(h).catchError((e) {
          debugPrint('AccountProvider: Error updating holding ${h.id}: $e');
        }),
      ),
    );
    _scheduleCachePersist();
    _notifyLocalMutation({SyncModule.portfolio});
  }

  Future<void> updateHoldingsMarketDataBatch(List<StockHolding> holdings) =>
      updatePortfolioMarketData(
        portfolioId: holdings.isEmpty ? '' : holdings.first.portfolioId,
        holdings: holdings,
      );

  Future<void> updatePortfolioMarketData({
    required String portfolioId,
    required List<StockHolding> holdings,
    double? exchangeRate,
  }) {
    if (portfolioId.isEmpty || (holdings.isEmpty && exchangeRate == null)) {
      return Future.value();
    }

    final update = _applyPortfolioMarketData(
      portfolioId: portfolioId,
      holdings: holdings,
      exchangeRate: exchangeRate,
      pendingLoad: _activeLoad,
      pendingMarketDataUpdate: _activeMarketDataUpdate,
    );
    _activeMarketDataUpdate = update;
    update.whenComplete(() {
      if (identical(_activeMarketDataUpdate, update)) {
        _activeMarketDataUpdate = null;
      }
    });
    return update;
  }

  Future<void> _applyPortfolioMarketData({
    required String portfolioId,
    required List<StockHolding> holdings,
    required double? exchangeRate,
    required Future<void>? pendingLoad,
    required Future<void>? pendingMarketDataUpdate,
  }) async {
    if (pendingLoad != null) await pendingLoad;
    if (pendingMarketDataUpdate != null) await pendingMarketDataUpdate;

    final list = _holdings[portfolioId];
    if (list == null) return;

    Account? updatedAccount;
    if (exchangeRate != null) {
      final accountIndex = _accounts.indexWhere(
        (account) => account.id == portfolioId,
      );
      if (accountIndex != -1) {
        final currentAccount = _accounts[accountIndex];
        if ((currentAccount.exchangeRate - exchangeRate).abs() >= 0.0001) {
          updatedAccount = currentAccount.copyWith(exchangeRate: exchangeRate);
          _accounts[accountIndex] = updatedAccount;
        }
      }
    }

    final mergedHoldings = <StockHolding>[];
    for (final h in holdings) {
      final idx = list.indexWhere((e) => e.id == h.id);
      if (idx != -1) {
        final current = list[idx];
        final canApplyPeak = _hasSameSellPlanBasis(current, h);
        final nextPeak = canApplyPeak ? h.peakProfitPct : current.peakProfitPct;
        final changed =
            (current.priceUsd - h.priceUsd).abs() >= 0.000001 ||
            current.logoUrl != h.logoUrl ||
            current.peakProfitPct != nextPeak;
        if (!changed) continue;
        final merged = current.copyWith(
          priceUsd: h.priceUsd,
          logoUrl: h.logoUrl,
          peakProfitPct: nextPeak,
        );
        list[idx] = merged;
        mergedHoldings.add(merged);
      }
    }
    if (mergedHoldings.isEmpty && updatedAccount == null) {
      return;
    }

    list.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    notifyListeners();

    try {
      final serverRaw = await _db.batchUpdatePortfolioMarketData(
        portfolioId: portfolioId,
        holdings: mergedHoldings,
        exchangeRate: updatedAccount?.exchangeRate,
      );
      _scheduleCachePersist();
      final affectedModules = <SyncModule>{
        if (updatedAccount != null) SyncModule.accounts,
        if (mergedHoldings.isNotEmpty) SyncModule.portfolio,
      };
      _notifyLocalMutation(
        affectedModules,
        serverTimestamps: _parseServerSyncTimestamps(serverRaw),
      );
    } catch (e) {
      debugPrint(
        'AccountProvider: Error batch updating portfolio market data: $e',
      );
    }
  }

  Map<SyncModule, DateTime>? _parseServerSyncTimestamps(
    Map<String, DateTime> raw,
  ) {
    if (raw.isEmpty) return null;
    final mapped = <SyncModule, DateTime>{};
    for (final entry in raw.entries) {
      final module = SyncModule.fromKey(entry.key);
      if (module != null) mapped[module] = entry.value;
    }
    return mapped.isEmpty ? null : mapped;
  }

  bool _hasSameSellPlanBasis(StockHolding a, StockHolding b) {
    return a.sellPlanEnabled == b.sellPlanEnabled &&
        a.takeProfitPct == b.takeProfitPct &&
        a.trailingStopPct == b.trailingStopPct &&
        a.stopLossPct == b.stopLossPct &&
        a.shares == b.shares &&
        a.costBasisUsd == b.costBasisUsd;
  }

  Future<void> deleteHolding(String id, String portfolioId) async {
    final list = _holdings[portfolioId];
    if (list == null) return;

    final idx = list.indexWhere((h) => h.id == id);
    if (idx == -1) return;

    final oldHolding = list[idx];
    list.removeAt(idx);
    notifyListeners();

    try {
      await _db.deleteHolding(id);
      _scheduleCachePersist();
      _notifyLocalMutation({SyncModule.portfolio});
    } catch (e) {
      debugPrint('AccountProvider: Error deleting holding: $e');
      list.insert(idx, oldHolding);
      notifyListeners();
      rethrow;
    }
  }

  Future<StockTrade> sellHolding({
    required String portfolioId,
    required String holdingId,
    required double sharesSold,
    required double sellPriceUsd,
    required double cashReceivedUsd,
    required double remainingShares,
    required bool resetPeakProfit,
    double? remainingCostBasisUsd,
    double? grossProceedsUsd,
    double? brokerFeeUsd,
    double? exchangeFeeUsd,
    double? taxFeeUsd,
    DateTime? soldAt,
  }) async {
    if (sharesSold <= 0) {
      throw ArgumentError.value(sharesSold, 'sharesSold', 'ต้องมากกว่า 0');
    }
    if (sellPriceUsd < 0) {
      throw ArgumentError.value(sellPriceUsd, 'sellPriceUsd', 'ต้องไม่ติดลบ');
    }
    if (cashReceivedUsd < 0) {
      throw ArgumentError.value(
        cashReceivedUsd,
        'cashReceivedUsd',
        'ต้องไม่ติดลบ',
      );
    }
    if (remainingCostBasisUsd != null && remainingCostBasisUsd < 0) {
      throw ArgumentError.value(
        remainingCostBasisUsd,
        'remainingCostBasisUsd',
        'ต้องไม่ติดลบ',
      );
    }
    if (remainingShares < 0) {
      throw ArgumentError.value(
        remainingShares,
        'remainingShares',
        'ต้องไม่ติดลบ',
      );
    }

    final accountIndex = _accounts.indexWhere((a) => a.id == portfolioId);
    if (accountIndex == -1) {
      throw StateError('ไม่พบพอร์ตที่ต้องการขายหุ้น');
    }

    final holdings = _holdings[portfolioId];
    if (holdings == null) {
      throw StateError('ไม่พบหุ้นในพอร์ตนี้');
    }

    final holdingIndex = holdings.indexWhere((h) => h.id == holdingId);
    if (holdingIndex == -1) {
      throw StateError('ไม่พบหุ้นที่ต้องการขาย');
    }

    final holding = holdings[holdingIndex];
    if (sharesSold > holding.shares + 0.0000001) {
      throw ArgumentError.value(
        sharesSold,
        'sharesSold',
        'จำนวนขายมากกว่าจำนวนที่ถือ',
      );
    }
    if (remainingShares > holding.shares + 0.0000001) {
      throw ArgumentError.value(
        remainingShares,
        'remainingShares',
        'จำนวนคงเหลือมากกว่าจำนวนที่ถือ',
      );
    }

    final trade = StockTrade(
      id: generateId(),
      portfolioId: portfolioId,
      holdingId: holding.id,
      ticker: holding.ticker,
      name: holding.name,
      logoUrl: holding.logoUrl,
      sharesSold: sharesSold,
      sellPriceUsd: sellPriceUsd,
      cashReceivedUsd: cashReceivedUsd,
      costBasisUsd: holding.costBasisUsd,
      grossProceedsUsd: grossProceedsUsd,
      brokerFeeUsd: brokerFeeUsd,
      taxFeeUsd: taxFeeUsd,
      exchangeFeeUsd: exchangeFeeUsd,
      costMethod: CostMethod.average,
      pnlSource: PnlSource.estimated,
      soldAt: soldAt,
    );

    final oldAccount = _accounts[accountIndex];
    final oldHolding = holding;
    final oldTrades = List<StockTrade>.from(_stockTrades);
    final isFullSell = remainingShares <= 0.0000001;
    final updatedAccount = oldAccount.copyWith(
      cashBalance:
          ((oldAccount.cashBalance * 100).round() +
              (cashReceivedUsd * 100).round()) /
          100,
    );

    _secondaryLoadVersion++;
    _accounts[accountIndex] = updatedAccount;
    final nextCostBasisUsd = remainingCostBasisUsd ?? holding.costBasisUsd;
    final nextPeakProfitPct = resetPeakProfit
        ? _resolveResetPeakProfitPct(
            holding: holding.copyWith(costBasisUsd: nextCostBasisUsd),
            shares: remainingShares,
          )
        : holding.peakProfitPct;
    if (isFullSell) {
      holdings.removeAt(holdingIndex);
    } else {
      holdings[holdingIndex] = holding.copyWith(
        shares: remainingShares,
        costBasisUsd: nextCostBasisUsd,
        peakProfitPct: nextPeakProfitPct,
      );
    }
    _stockTrades.insert(0, trade);
    notifyListeners();

    try {
      final serverRaw = await _db.executeStockSell(
        trade: trade,
        holdingId: holding.id,
        isFullSell: isFullSell,
        remainingShares: remainingShares,
        remainingCostBasisUsd: nextCostBasisUsd,
        peakProfitPct: nextPeakProfitPct,
        newCashBalance: updatedAccount.cashBalance,
      );
      _scheduleCachePersist();
      _notifyLocalMutation({
        SyncModule.accounts,
        SyncModule.portfolio,
      }, serverTimestamps: _parseServerSyncTimestamps(serverRaw));
      return trade;
    } catch (e) {
      debugPrint('AccountProvider: Error selling holding: $e');
      _accounts[accountIndex] = oldAccount;
      if (isFullSell) {
        holdings.insert(holdingIndex, oldHolding);
      } else {
        holdings[holdingIndex] = oldHolding;
      }
      _stockTrades
        ..clear()
        ..addAll(oldTrades);
      notifyListeners();
      rethrow;
    }
  }

  Future<void> buyHolding({
    required StockPurchase purchase,
    required StockHolding updatedHolding,
  }) async {
    final accountIndex = _accounts.indexWhere(
      (account) => account.id == purchase.portfolioId && account.isPortfolio,
    );
    if (accountIndex == -1) throw StateError('ไม่พบพอร์ตที่ต้องการซื้อหุ้น');
    if (purchase.sharesBought <= 0 || purchase.cashPaidUsd < 0) {
      throw ArgumentError('จำนวนหุ้นและเงินสดที่จ่ายต้องถูกต้อง');
    }

    final holdings = _holdings.putIfAbsent(purchase.portfolioId, () => []);
    final holdingIndex = holdings.indexWhere((h) => h.id == updatedHolding.id);
    final isNewHolding = holdingIndex == -1;
    final persistedHolding = isNewHolding
        ? updatedHolding.copyWith(sortOrder: _nextHoldingSortOrder(holdings))
        : updatedHolding;

    final oldAccount = _accounts[accountIndex];
    final oldHolding = isNewHolding ? null : holdings[holdingIndex];
    final updatedAccount = oldAccount.copyWith(
      cashBalance:
          ((oldAccount.cashBalance * 100).round() -
              (purchase.cashPaidUsd * 100).round()) /
          100,
    );
    _secondaryLoadVersion++;
    _accounts[accountIndex] = updatedAccount;
    if (isNewHolding) {
      holdings.add(persistedHolding);
      holdings.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    } else {
      holdings[holdingIndex] = persistedHolding;
    }
    _stockPurchases.insert(0, purchase);
    notifyListeners();

    try {
      final serverRaw = await _db.executeStockBuy(
        purchase: purchase,
        holding: persistedHolding,
        isNewHolding: isNewHolding,
        newCashBalance: updatedAccount.cashBalance,
      );
      _scheduleCachePersist();
      _notifyLocalMutation({
        SyncModule.accounts,
        SyncModule.portfolio,
      }, serverTimestamps: _parseServerSyncTimestamps(serverRaw));
    } catch (e) {
      _accounts[accountIndex] = oldAccount;
      if (isNewHolding) {
        holdings.removeWhere((holding) => holding.id == persistedHolding.id);
      } else {
        holdings[holdingIndex] = oldHolding!;
      }
      _stockPurchases.removeWhere((item) => item.id == purchase.id);
      notifyListeners();
      rethrow;
    }
  }

  Future<void> updateStockPurchase(StockPurchase purchase) async {
    final index = _stockPurchases.indexWhere((item) => item.id == purchase.id);
    if (index == -1) return;
    _secondaryLoadVersion++;
    final previous = _stockPurchases[index];
    _stockPurchases[index] = purchase;
    _sortStockPurchases();
    notifyListeners();
    try {
      await _db.updateStockPurchase(purchase);
      _notifyLocalMutation({SyncModule.portfolio});
    } catch (e) {
      _stockPurchases[index] = previous;
      _sortStockPurchases();
      notifyListeners();
      rethrow;
    }
  }

  Future<void> deleteStockPurchase(String id) async {
    final index = _stockPurchases.indexWhere((item) => item.id == id);
    if (index == -1) return;
    _secondaryLoadVersion++;
    final purchase = _stockPurchases.removeAt(index);
    notifyListeners();
    try {
      await _db.deleteStockPurchase(id);
      _notifyLocalMutation({SyncModule.portfolio});
    } catch (e) {
      _stockPurchases.insert(index, purchase);
      notifyListeners();
      rethrow;
    }
  }

  double? _resolveResetPeakProfitPct({
    required StockHolding holding,
    required double shares,
  }) {
    if (!holding.sellPlanEnabled || holding.costBasisUsd <= 0 || shares <= 0) {
      return null;
    }

    final totalCostUsd = shares * holding.costBasisUsd;
    if (totalCostUsd <= 0) return null;

    final currentValueUsd = shares * holding.priceUsd;
    final currentPnlPct =
        ((currentValueUsd - totalCostUsd) / totalCostUsd) * 100;
    final shouldTrackPeak = holding.takeProfitPct <= 0
        ? currentPnlPct > 0
        : currentPnlPct >= holding.takeProfitPct;

    if (!shouldTrackPeak) return null;
    return double.parse(currentPnlPct.toStringAsFixed(2));
  }

  Future<void> addStockTrade(StockTrade trade) async {
    final normalized = _normalizeStockTrade(trade);
    _validateStockTrade(normalized);
    _secondaryLoadVersion++;

    _stockTrades.add(normalized);
    _sortStockTrades();
    notifyListeners();

    try {
      await _db.insertStockTrade(normalized);
      _notifyLocalMutation({SyncModule.portfolio});
    } catch (e) {
      debugPrint('AccountProvider: Error adding stock trade: $e');
      _stockTrades.removeWhere((t) => t.id == normalized.id);
      notifyListeners();
      rethrow;
    }
  }

  Future<void> updateStockTrade(StockTrade updated) async {
    final normalized = _normalizeStockTrade(updated);
    _validateStockTrade(normalized);

    final index = _stockTrades.indexWhere((trade) => trade.id == normalized.id);
    if (index == -1) return;
    _secondaryLoadVersion++;

    final oldTrade = _stockTrades[index];
    _stockTrades[index] = normalized;
    _sortStockTrades();
    notifyListeners();

    try {
      await _db.updateStockTrade(normalized);
      _notifyLocalMutation({SyncModule.portfolio});
    } catch (e) {
      debugPrint('AccountProvider: Error updating stock trade: $e');
      final rollbackIndex = _stockTrades.indexWhere(
        (trade) => trade.id == oldTrade.id,
      );
      if (rollbackIndex == -1) {
        _stockTrades.add(oldTrade);
      } else {
        _stockTrades[rollbackIndex] = oldTrade;
      }
      _sortStockTrades();
      notifyListeners();
      rethrow;
    }
  }

  Future<void> deleteStockTrade(String id) async {
    final index = _stockTrades.indexWhere((trade) => trade.id == id);
    if (index == -1) return;
    _secondaryLoadVersion++;

    final oldTrade = _stockTrades[index];
    _stockTrades.removeAt(index);
    notifyListeners();

    try {
      await _db.deleteStockTrade(id);
      _notifyLocalMutation({SyncModule.portfolio});
    } catch (e) {
      debugPrint('AccountProvider: Error deleting stock trade: $e');
      _stockTrades.insert(index, oldTrade);
      notifyListeners();
      rethrow;
    }
  }

  StockTrade _normalizeStockTrade(StockTrade trade) {
    final ticker = trade.ticker.trim().toUpperCase();
    return trade.copyWith(
      ticker: ticker,
      name: trade.name.trim(),
      logoUrl: resolveStockLogoUrl(
        portfolioId: trade.portfolioId,
        ticker: ticker,
        fallback: trade.logoUrl,
      ),
    );
  }

  void _validateStockTrade(StockTrade trade) {
    if (_accounts.every((account) => account.id != trade.portfolioId)) {
      throw StateError('ไม่พบพอร์ตของรายการขาย');
    }
    if (trade.ticker.trim().isEmpty) {
      throw ArgumentError.value(trade.ticker, 'ticker', 'ต้องระบุ ticker');
    }
    if (trade.sharesSold <= 0) {
      throw ArgumentError.value(
        trade.sharesSold,
        'sharesSold',
        'ต้องมากกว่า 0',
      );
    }
    if (trade.sellPriceUsd < 0) {
      throw ArgumentError.value(
        trade.sellPriceUsd,
        'sellPriceUsd',
        'ต้องไม่ติดลบ',
      );
    }
    if (trade.cashReceivedUsd < 0) {
      throw ArgumentError.value(
        trade.cashReceivedUsd,
        'cashReceivedUsd',
        'ต้องไม่ติดลบ',
      );
    }
    if (trade.costBasisUsd < 0) {
      throw ArgumentError.value(
        trade.costBasisUsd,
        'costBasisUsd',
        'ต้องไม่ติดลบ',
      );
    }
  }

  void _validatePortfolioAnnualReport(PortfolioAnnualReport report) {
    if (_accounts.every((account) => account.id != report.portfolioId)) {
      throw StateError('ไม่พบพอร์ตของรายงาน Broker');
    }
    if (report.year < 1900 || report.year > 2100) {
      throw ArgumentError.value(report.year, 'year', 'ปีไม่ถูกต้อง');
    }
    if (report.inflowUsd < 0) {
      throw ArgumentError.value(report.inflowUsd, 'inflowUsd', 'ต้องไม่ติดลบ');
    }
    if (report.inflowThb < 0) {
      throw ArgumentError.value(report.inflowThb, 'inflowThb', 'ต้องไม่ติดลบ');
    }
    if (report.dividendGrossUsd < 0) {
      throw ArgumentError.value(
        report.dividendGrossUsd,
        'dividendGrossUsd',
        'ต้องไม่ติดลบ',
      );
    }
    if (report.dividendTaxWithheldUsd < 0) {
      throw ArgumentError.value(
        report.dividendTaxWithheldUsd,
        'dividendTaxWithheldUsd',
        'ต้องไม่ติดลบ',
      );
    }
    if (report.dividendNetUsd < 0) {
      throw ArgumentError.value(
        report.dividendNetUsd,
        'dividendNetUsd',
        'ต้องไม่ติดลบ',
      );
    }
    if (report.remittedUsd < 0) {
      throw ArgumentError.value(
        report.remittedUsd,
        'remittedUsd',
        'ต้องไม่ติดลบ',
      );
    }
    if (report.remittedThb < 0) {
      throw ArgumentError.value(
        report.remittedThb,
        'remittedThb',
        'ต้องไม่ติดลบ',
      );
    }
  }

  void _sortStockTrades() {
    _stockTrades.sort((a, b) => b.soldAt.compareTo(a.soldAt));
  }

  void _sortStockPurchases() =>
      _stockPurchases.sort((a, b) => b.boughtAt.compareTo(a.boughtAt));

  int _nextHoldingSortOrder(List<StockHolding> holdings) => holdings.isEmpty
      ? 0
      : holdings
                .map((holding) => holding.sortOrder)
                .reduce(
                  (maxOrder, sortOrder) =>
                      sortOrder > maxOrder ? sortOrder : maxOrder,
                ) +
            10;

  void _sortAllocationTargets(String portfolioId) {
    _allocationTargets[portfolioId]?.sort((a, b) {
      final orderCompare = a.sortOrder.compareTo(b.sortOrder);
      if (orderCompare != 0) return orderCompare;
      return a.ticker.compareTo(b.ticker);
    });
  }

  Future<void> reorderHoldings(
    String portfolioId,
    int oldIndex,
    int newIndex,
  ) async {
    final holdings = _holdings[portfolioId];
    if (holdings == null) return;
    if (oldIndex < 0 || oldIndex >= holdings.length) return;
    if (newIndex < 0 || newIndex > holdings.length) return;

    // Adjust newIndex for the remove-then-insert operation
    if (newIndex > oldIndex) {
      newIndex--;
    }

    // Remove and re-insert
    final movedHolding = holdings.removeAt(oldIndex);
    holdings.insert(newIndex, movedHolding);

    // Update sortOrder for all holdings in this portfolio
    for (var i = 0; i < holdings.length; i++) {
      holdings[i].sortOrder = i * 10; // Use multiples of 10 for flexibility
    }
    notifyListeners();

    try {
      for (var i = 0; i < holdings.length; i++) {
        await _db.updateHoldingSortOrder(holdings[i].id, holdings[i].sortOrder);
      }
      _scheduleCachePersist();
      _notifyLocalMutation({SyncModule.portfolio});
    } catch (e) {
      debugPrint('AccountProvider: Error reordering holdings: $e');
      await reload();
      rethrow;
    }
  }

  String generateId() => _uuid.v4();
}
