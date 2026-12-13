import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_vibe/models/account.dart';
import 'package:money_vibe/models/category.dart';
import 'package:money_vibe/models/transaction.dart';
import 'package:money_vibe/providers/account_provider.dart';
import 'package:money_vibe/providers/category_provider.dart';
import 'package:money_vibe/providers/settings_provider.dart';
import 'package:money_vibe/providers/transaction_provider.dart';
import 'package:money_vibe/screens/transaction/transaction_form_screen.dart';
import 'package:provider/provider.dart';

class _Accounts extends AccountProvider {
  final cash = Account(id: 'cash', name: 'Cash', type: AccountType.cash);

  @override
  List<Account> get visibleAccounts => [cash];

  @override
  Account? findById(String id) => id == cash.id ? cash : null;
}

class _Categories extends CategoryProvider {
  final items = [
    for (final type in CategoryType.values)
      Category(
        id: type.name,
        name: type.name,
        icon: Icons.star,
        color: Colors.blue,
        type: type,
      ),
  ];

  @override
  List<Category> categoriesOfType(CategoryType type) =>
      items.where((item) => item.type == type).toList();

  @override
  Category? findById(String id) =>
      items.where((item) => item.id == id).firstOrNull;
}

class _Transactions extends TransactionProvider {
  final added = <AppTransaction>[];
  final updated = <AppTransaction>[];

  @override
  Future<void> addTransaction(AppTransaction tx) async => added.add(tx);

  @override
  Future<void> updateTransaction(AppTransaction tx) async => updated.add(tx);
}

void main() {
  test('only income and expense require categories', () {
    expect(
      TransactionType.values.where((type) => type.requiresCategory),
      unorderedEquals([TransactionType.income, TransactionType.expense]),
    );
  });

  for (final scenario in [
    (name: 'create expense', edit: false, switchType: false, category: null),
    (name: 'edit legacy income', edit: true, switchType: false, category: null),
    (
      name: 'switch expense to income',
      edit: false,
      switchType: true,
      category: 'expense',
    ),
    (
      name: 'replace deleted category',
      edit: true,
      switchType: false,
      category: 'deleted',
    ),
  ]) {
    testWidgets(scenario.name, (tester) async {
      final transactions = _Transactions();
      final callbacks = <String>[];
      final tx = AppTransaction(
        id: 'original',
        accountId: 'cash',
        amount: 125,
        type: scenario.edit ? TransactionType.income : TransactionType.expense,
        categoryId: scenario.category,
        note: 'keep',
      );
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => SettingsProvider()),
            ChangeNotifierProvider<AccountProvider>(create: (_) => _Accounts()),
            ChangeNotifierProvider<CategoryProvider>(
              create: (_) => _Categories(),
            ),
            ChangeNotifierProvider<TransactionProvider>(
              create: (_) => transactions,
            ),
          ],
          child: MaterialApp(
            home: const Scaffold(),
            initialRoute: '/form',
            routes: {
              '/form': (_) => TransactionFormScreen(
                transaction: scenario.edit ? tx : null,
                initialValues: scenario.edit ? null : tx,
                onSaved: scenario.edit ? callbacks.add : null,
              ),
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      if (scenario.switchType) {
        expect(find.text('expense'), findsOneWidget);
        await tester.tap(find.text('รายรับ'));
        await tester.pumpAndSettle();
        expect(find.text('expense'), findsNothing);
      }
      final picker = find.text('เลือกหมวดหมู่');
      expect(picker, findsOneWidget);
      await tester.tap(find.text('บันทึก'));
      await tester.pumpAndSettle();
      expect(find.text('กรุณาเลือกหมวดหมู่'), findsOneWidget);
      expect(transactions.added, isEmpty);
      expect(transactions.updated, isEmpty);
      expect(callbacks, isEmpty);

      await tester.ensureVisible(picker);
      await tester.tap(picker);
      await tester.pumpAndSettle();
      final expected = scenario.edit || scenario.switchType
          ? TransactionType.income
          : TransactionType.expense;
      await tester.tap(find.text(expected.name));
      await tester.pumpAndSettle();
      expect(find.text('หมวดหมู่รายการ'), findsOneWidget);
      await tester.tap(find.text('บันทึก'));
      await tester.pumpAndSettle();
      final saved =
          (scenario.edit ? transactions.updated : transactions.added).single;
      expect(saved.type, expected);
      expect(saved.categoryId, expected.name);
      expect(saved.amount, 125);
      expect(saved.note, 'keep');
      expect(callbacks, scenario.edit ? ['original'] : isEmpty);
      expect(find.byType(TransactionFormScreen), findsNothing);
    });
  }
}
