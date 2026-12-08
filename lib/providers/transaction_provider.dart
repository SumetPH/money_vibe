import 'dart:async';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../repositories/database_repository.dart';
import '../services/database_manager.dart';
import '../services/startup_cache_service.dart';
import '../models/transaction.dart';
import '../models/account.dart';

class TransactionProvider extends ChangeNotifier {
  final Future<void> Function()? onTransferChanged;
  Future<void> Function()? onLocalMutation;
  final StartupCacheService _cacheService;

  TransactionProvider({
    this.onTransferChanged,
    this.onLocalMutation,
    StartupCacheService? cacheService,
  }) : _cacheService = cacheService ?? StartupCacheService.instance;

  final _uuid = const Uuid();
  final DatabaseManager _dbManager = DatabaseManager();

  final List<AppTransaction> _transactions = [];
  bool _isLoading = false;
  int _stateVersion = 0;
  DateTime? _cachedSyncedAt;
  String? _hydratedUserId;

  bool get isLoading => _isLoading;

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

  Future<void> init() async {
    _setLoading(true);

    try {
      final loadVersion = _stateVersion;
      final transactions = await _db.getTransactions();
      if (_stateVersion != loadVersion) {
        throw StateError('Transaction state changed during refresh');
      }
      _transactions.clear();
      _transactions.addAll(transactions);
      _scheduleCachePersist();
    } catch (e) {
      debugPrint('TransactionProvider: Init error: $e');
      rethrow;
    } finally {
      _setLoading(false);
    }
  }

  Future<({bool hit, DateTime? syncedAt})> hydrateFromCache(
    String userId,
  ) async {
    final snapshot = await _cacheService.readTransactions(userId);
    if (snapshot == null) return (hit: false, syncedAt: null);
    if (_isLoading) return (hit: false, syncedAt: null);
    final currentUserId = _dbManager.repositoryOrNull?.currentUserId;
    if (currentUserId != null && currentUserId != userId) {
      return (hit: false, syncedAt: null);
    }

    _transactions
      ..clear()
      ..addAll(snapshot.transactions);
    _cachedSyncedAt = snapshot.syncedAt;
    _hydratedUserId = userId;
    notifyListeners();
    return (hit: true, syncedAt: snapshot.syncedAt);
  }

  Future<void> persistCache({DateTime? syncedAt}) async {
    if (syncedAt != null) {
      _cachedSyncedAt = syncedAt;
    }
    final userId =
        _dbManager.repositoryOrNull?.currentUserId ?? _hydratedUserId;
    if (userId == null || userId.isEmpty) return;

    await _cacheService.writeTransactions(
      userId: userId,
      transactions: _transactions,
      syncedAt: _cachedSyncedAt,
    );
  }

  void _scheduleCachePersist() {
    unawaited(persistCache());
  }

  void _notifyLocalMutation() {
    final callback = onLocalMutation;
    if (callback == null) return;
    unawaited(
      callback().catchError((Object e) {
        debugPrint('TransactionProvider: Error acknowledging mutation: $e');
      }),
    );
  }

  /// Reload transactions from database (used after restore/mode switch)
  Future<void> reload() async {
    debugPrint('TransactionProvider: Reloading...');
    return init(); // Same logic
  }

  // ── Getters ───────────────────────────────────────────────────────────────

  List<AppTransaction> get transactions => List.unmodifiable(_transactions);

  List<AppTransaction> getTransactionsForPeriod(DateTime from, DateTime to) {
    final fromDate = DateTime(from.year, from.month, from.day);
    final toExclusive = DateTime(to.year, to.month, to.day + 1);

    return _transactions
        .where(
          (t) =>
              !t.dateTime.isBefore(fromDate) &&
              t.dateTime.isBefore(toExclusive),
        )
        .toList()
      ..sort((a, b) => b.dateTime.compareTo(a.dateTime));
  }

  List<AppTransaction> getLast30Days() {
    final now = DateTime.now();
    final from = now.subtract(const Duration(days: 30));
    return getTransactionsForPeriod(from, now);
  }

  List<AppTransaction> getLast90Days() {
    final now = DateTime.now();
    final from = now.subtract(const Duration(days: 90));
    return getTransactionsForPeriod(from, now);
  }

  List<AppTransaction> getLast180Days() {
    final now = DateTime.now();
    final from = now.subtract(const Duration(days: 180));
    return getTransactionsForPeriod(from, now);
  }

  Map<DateTime, List<AppTransaction>> groupByDate(List<AppTransaction> txs) {
    final Map<DateTime, List<AppTransaction>> grouped = {};
    for (final tx in txs) {
      final date = DateTime(
        tx.dateTime.year,
        tx.dateTime.month,
        tx.dateTime.day,
      );
      grouped.putIfAbsent(date, () => []).add(tx);
    }
    return grouped;
  }

  double getTotalIncome(List<AppTransaction> txs) {
    return txs
        .where((t) => t.type == TransactionType.income)
        .fold(0.0, (sum, t) => sum + t.amount);
  }

  double getTotalExpense(List<AppTransaction> txs) {
    return txs
        .where((t) => t.type.isExpenseLike)
        .fold(0.0, (sum, t) => sum + t.amount);
  }

  /// คำนวณรายจ่าย โดยไม่รวมการชำระบัตรเครดิตที่นับตอนรูดแล้ว
  double getTotalActualExpense(
    List<AppTransaction> txs,
    List<Account> accounts,
  ) {
    return txs
        .where((t) => isActualExpense(t, accounts))
        .fold(0.0, (sum, t) => sum + t.amount);
  }

  static bool isActualExpense(AppTransaction tx, List<Account> accounts) {
    if (tx.type == TransactionType.expense) return true;
    if (tx.type == TransactionType.debtTransfer) return true;
    if (tx.type != TransactionType.debtRepay) return false;

    final toAccount = accounts.firstWhere(
      (account) => account.id == tx.toAccountId,
      orElse: () => Account(
        id: '',
        name: '',
        type: AccountType.debt,
        initialBalance: 0,
        currency: 'THB',
      ),
    );
    return toAccount.type != AccountType.creditCard;
  }

  /// ยอดเป็นบาทตาม exchangeRate ของบัญชีต้นทาง (สูตรเดียวกับหน้ารายการ)
  static double amountInThb(
    AppTransaction tx,
    Map<String, Account> accountsById,
  ) {
    final rate = accountsById[tx.accountId]?.exchangeRate ?? 1.0;
    return tx.amount * (rate > 0 ? rate : 1.0);
  }

  // ── CRUD ──────────────────────────────────────────────────────────────────

  Future<void> addTransaction(AppTransaction tx) async {
    _transactions.add(tx);
    notifyListeners();

    try {
      await _db.insertTransaction(tx);
      _scheduleCachePersist();
      _notifyLocalMutation();
    } catch (e) {
      debugPrint('TransactionProvider: Error adding transaction: $e');
      _transactions.removeWhere((t) => t.id == tx.id);
      notifyListeners();
      rethrow;
    }
    _refreshTransferAccounts(tx);
  }

  Future<void> updateTransaction(AppTransaction updated) async {
    final idx = _transactions.indexWhere((t) => t.id == updated.id);
    if (idx == -1) return;

    final oldTx = _transactions[idx];
    _transactions[idx] = updated;
    notifyListeners();

    try {
      await _db.updateTransaction(updated);
      _scheduleCachePersist();
      _notifyLocalMutation();
    } catch (e) {
      debugPrint('TransactionProvider: Error updating transaction: $e');
      _transactions[idx] = oldTx;
      notifyListeners();
      rethrow;
    }
    _refreshTransferAccounts(updated, previous: oldTx);
  }

  Future<void> deleteTransaction(String id) async {
    final idx = _transactions.indexWhere((t) => t.id == id);
    if (idx == -1) return;

    final oldTx = _transactions[idx];
    _transactions.removeAt(idx);
    notifyListeners();

    try {
      await _db.deleteTransaction(id);
      _scheduleCachePersist();
      _notifyLocalMutation();
    } catch (e) {
      debugPrint('TransactionProvider: Error deleting transaction: $e');
      _transactions.insert(idx, oldTx);
      notifyListeners();
      rethrow;
    }
    _refreshTransferAccounts(oldTx);
  }

  void _refreshTransferAccounts(AppTransaction tx, {AppTransaction? previous}) {
    final refresh = onTransferChanged;
    if (refresh == null ||
        (!tx.type.movesBetweenAccounts &&
            previous?.type.movesBetweenAccounts != true)) {
      return;
    }
    // Refresh in the background so saving never waits on the account reload;
    // the transaction is already committed, so a failure must not undo it.
    unawaited(
      refresh().catchError((Object e) {
        debugPrint(
          'TransactionProvider: Error refreshing transfer accounts: $e',
        );
      }),
    );
  }

  String generateId() => _uuid.v4();
}
