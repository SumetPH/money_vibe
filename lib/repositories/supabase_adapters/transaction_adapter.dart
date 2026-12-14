import 'package:supabase_flutter/supabase_flutter.dart';
import '../../models/transaction.dart';
import '../database_repository.dart';
import '../supabase_repository.dart';

/// Adapter สำหรับจัดการข้อมูลธุรกรรม (Transaction) บน Supabase
class SupabaseTransactionAdapter implements TransactionRepositoryInterface {
  final SupabaseRepository repo;

  SupabaseTransactionAdapter(this.repo);

  PostgrestClient get client => repo.client;
  String? get currentUserId => repo.currentUserId;

  void _requireAuth() {
    if (currentUserId == null) {
      throw StateError('User not authenticated. Please login first.');
    }
  }

  Map<String, dynamic> _transactionToSupabase(AppTransaction transaction) {
    return {
      'id': transaction.id,
      'user_id': currentUserId,
      'type': transaction.type.name,
      'amount': transaction.amount,
      'account_id': transaction.accountId,
      'category_id': transaction.categoryId,
      'to_account_id': transaction.toAccountId,
      'date_time': transaction.dateTime.toIso8601String(),
      'note': transaction.note,
      'to_amount': transaction.toAmount, // cross-currency exchange amount
      'foreign_amount': transaction.foreignAmount,
      'foreign_currency': transaction.foreignCurrency,
    };
  }

  AppTransaction _transactionFromSupabase(Map<String, dynamic> row) {
    final normalized = repo.normalizeRow(row);
    return AppTransaction.fromMap(normalized);
  }

  static const _selectColumns =
      'id,type,amount,account_id,category_id,to_account_id,date_time,note,to_amount,foreign_amount,foreign_currency';

  @override
  Future<List<AppTransaction>> getTransactions() async {
    _requireAuth();
    repo.log('Fetching transactions for user: $currentUserId');
    const int pageSize = 1000;
    const int batchSize = 3;

    // ดึงหน้าแรกโดยไม่ใช้ CountOption.exact เพื่อลดภาระ full count บน Postgres
    // หากได้ครบ pageSize จึงดึงหน้าถัดไปเป็นชุดพร้อมกันจนกว่าจะพบหน้าที่น้อยกว่า pageSize
    final firstPage = await _transactionPage(0, pageSize);
    final allRows = <Map<String, dynamic>>[...firstPage];

    var offset = pageSize;
    var hasMore = firstPage.length == pageSize;
    while (hasMore) {
      final batch = await Future.wait([
        for (var i = 0; i < batchSize; i++)
          _transactionPage(offset + i * pageSize, pageSize),
      ]);
      for (final page in batch) {
        allRows.addAll(page);
        if (page.length < pageSize) {
          hasMore = false;
          break;
        }
      }
      offset += batchSize * pageSize;
    }

    final allTransactions = [
      for (final row in allRows) _transactionFromSupabase(row),
    ];

    repo.log('Fetched ${allTransactions.length} transactions total');
    return allTransactions;
  }

  // เรียงตาม index (user_id, date_time DESC, id DESC) เพื่อให้ Postgres อ่านจาก index โดยตรง
  PostgrestTransformBuilder<PostgrestList> _transactionPage(
    int offset,
    int pageSize,
  ) => client
      .from('transactions')
      .select(_selectColumns)
      .eq('user_id', currentUserId!)
      .order('date_time', ascending: false)
      .order('id', ascending: false)
      .range(offset, offset + pageSize - 1);

  @override
  Future<void> insertTransaction(AppTransaction transaction) async {
    _requireAuth();
    repo.log(
      'Inserting transaction: ${transaction.id} for user: $currentUserId',
    );
    await client
        .from('transactions')
        .insert(_transactionToSupabase(transaction));
  }

  @override
  Future<void> updateTransaction(AppTransaction transaction) async {
    _requireAuth();
    repo.log(
      'Updating transaction: ${transaction.id} for user: $currentUserId',
    );
    await client
        .from('transactions')
        .update(_transactionToSupabase(transaction))
        .eq('id', transaction.id)
        .eq('user_id', currentUserId!);
  }

  @override
  Future<void> deleteTransaction(String id) async {
    _requireAuth();
    repo.log('Deleting transaction: $id for user: $currentUserId');
    await client
        .from('transactions')
        .delete()
        .eq('id', id)
        .eq('user_id', currentUserId!);
  }

  @override
  Future<Set<String>> getExistingTransactionIds() async {
    _requireAuth();
    final response = await client
        .from('transactions')
        .select('id')
        .eq('user_id', currentUserId!);
    return (response as List).map((r) => r['id'] as String).toSet();
  }

  @override
  Future<void> bulkInsertTransactions(List<AppTransaction> transactions) async {
    _requireAuth();
    repo.log(
      'Bulk inserting ${transactions.length} transactions for user: $currentUserId',
    );
    await repo.batchInsert(
      'transactions',
      // Backups restore account cash snapshots before their transactions.
      transactions
          .map(
            (t) => {
              ..._transactionToSupabase(t),
              'portfolio_cash_applied': true,
            },
          )
          .toList(),
    );
  }
}
