import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_vibe/models/transaction.dart';
import 'package:money_vibe/providers/transaction_provider.dart';
import 'package:money_vibe/repositories/database_repository.dart';
import 'package:money_vibe/screens/transaction/transaction_form_accounts.dart';
import 'package:money_vibe/services/database_manager.dart';
import 'package:money_vibe/services/startup_cache_service.dart';
import 'package:money_vibe/services/startup_cache_storage.dart';

class _InMemoryCacheStorage implements StartupCacheStorage {
  final Map<String, String> files = {};

  @override
  Future<void> clearUser(String userId) async {
    files.removeWhere((key, _) => key.startsWith('$userId/'));
  }

  @override
  Future<void> deleteFile(String userId, String fileName) async {
    files.remove('$userId/$fileName');
  }

  @override
  Future<String?> readText(String userId, String fileName) async =>
      files['$userId/$fileName'];

  @override
  Future<void> writeText(String userId, String fileName, String content) async {
    files['$userId/$fileName'] = content;
  }
}

class _FakeTxRepository implements DatabaseRepository {
  bool failWrites = false;
  int insertCount = 0;
  int updateCount = 0;

  @override
  String? get currentUserId => 'user-1';

  @override
  Future<List<AppTransaction>> getTransactions() async => [];

  @override
  Future<void> insertTransaction(AppTransaction transaction) async {
    insertCount++;
    if (failWrites) throw StateError('network offline');
  }

  @override
  Future<void> updateTransaction(AppTransaction transaction) async {
    updateCount++;
    if (failWrites) throw StateError('network timeout');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _FakeTxRepository fakeRepo;
  late _InMemoryCacheStorage cacheStorage;
  late TransactionProvider provider;
  late int mutationCallbacks;

  setUp(() {
    fakeRepo = _FakeTxRepository();
    DatabaseManager().repository = fakeRepo;
    cacheStorage = _InMemoryCacheStorage();
    mutationCallbacks = 0;
    provider = TransactionProvider(
      cacheService: StartupCacheService(storage: cacheStorage),
      onLocalMutation: () async => mutationCallbacks++,
    );
  });

  test(
    'optimistic addTransaction persists and notifies local mutation',
    () async {
      final tx = AppTransaction(
        id: 'tx-1',
        type: TransactionType.expense,
        amount: 120,
        accountId: 'acc-1',
        dateTime: DateTime(2026, 12, 8, 12, 0),
      );

      await provider.addTransaction(tx);
      await provider.persistCache();

      expect(fakeRepo.insertCount, 1);
      expect(provider.transactions, hasLength(1));
      expect(mutationCallbacks, 1);
      expect(
        cacheStorage.files.containsKey('user-1/transactions.json'),
        isTrue,
      );
    },
  );

  test(
    'failed addTransaction rolls back memory and does not pollute local cache',
    () async {
      fakeRepo.failWrites = true;
      final tx = AppTransaction(
        id: 'tx-fail',
        type: TransactionType.expense,
        amount: 500,
        accountId: 'acc-1',
        dateTime: DateTime(2026, 12, 8, 12, 5),
      );

      await expectLater(provider.addTransaction(tx), throwsStateError);
      await Future<void>.delayed(Duration.zero);

      expect(provider.transactions, isEmpty);
      expect(mutationCallbacks, 0);
      expect(cacheStorage.files, isEmpty);
    },
  );

  test(
    'failed updateTransaction restores previous transaction state',
    () async {
      final original = AppTransaction(
        id: 'tx-1',
        type: TransactionType.expense,
        amount: 100,
        accountId: 'acc-1',
        dateTime: DateTime(2026, 12, 8, 12, 0),
        note: 'before',
      );
      await provider.addTransaction(original);

      fakeRepo.failWrites = true;
      final edited = original.copyWith(amount: 999, note: 'after');
      await expectLater(provider.updateTransaction(edited), throwsStateError);

      expect(provider.transactions.single.amount, 100);
      expect(provider.transactions.single.note, 'before');
      expect(mutationCallbacks, 1);
    },
  );

  test(
    'dispatchOptimisticTransactionSave closes form immediately before persistence finishes and reports background error',
    () async {
      final completer = Completer<void>();
      var formClosed = false;
      String? reportedError;

      dispatchOptimisticTransactionSave(
        persist: () => completer.future,
        onCloseForm: () => formClosed = true,
        onErrorMessage: (msg) => reportedError = msg,
      );

      // Form closes immediately without awaiting remote completion
      expect(formClosed, isTrue);
      expect(reportedError, isNull);

      // Background failure surfaces user error message
      completer.completeError(StateError('offline'));
      await Future<void>.delayed(Duration.zero);
      expect(reportedError, isNotNull);
      expect(reportedError, contains('บันทึก'));
    },
  );
}
