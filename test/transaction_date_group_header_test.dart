import 'package:flutter_test/flutter_test.dart';
import 'package:money_vibe/screens/transaction/transaction_date_group_header.dart';

void main() {
  group('buildTransactionDayHeaderSummary', () {
    test('returns null when both income and expense are zero', () {
      final summary = buildTransactionDayHeaderSummary(income: 0, expense: 0);

      expect(summary, isNull);
    });

    test('returns null when both amounts are below epsilon', () {
      final summary = buildTransactionDayHeaderSummary(
        income: 0.004,
        expense: 0.004,
      );

      expect(summary, isNull);
    });

    test('shows only income when expense is zero', () {
      final summary = buildTransactionDayHeaderSummary(
        income: 5000,
        expense: 0,
      );

      expect(summary, isNotNull);
      expect(summary!.incomeText, '+5,000.00');
      expect(summary.expenseText, isNull);
      expect(summary.netText, isNull);
      expect(summary.netValue, 5000);
      expect(summary.hasBothSides, isFalse);
    });

    test('shows only expense when income is zero', () {
      final summary = buildTransactionDayHeaderSummary(
        income: 0,
        expense: 1200.5,
      );

      expect(summary, isNotNull);
      expect(summary!.incomeText, isNull);
      expect(summary.expenseText, '-1,200.50');
      expect(summary.netText, isNull);
      expect(summary.netValue, -1200.5);
      expect(summary.hasBothSides, isFalse);
    });

    test('shows income, expense, and positive net when both sides exist', () {
      final summary = buildTransactionDayHeaderSummary(
        income: 5000,
        expense: 1200,
      );

      expect(summary, isNotNull);
      expect(summary!.incomeText, '+5,000.00');
      expect(summary.expenseText, '-1,200.00');
      expect(summary.netText, '+3,800.00');
      expect(summary.netValue, 3800.0);
      expect(summary.hasBothSides, isTrue);
    });

    test('shows income, expense, and negative net when both sides exist', () {
      final summary = buildTransactionDayHeaderSummary(
        income: 1200,
        expense: 5000,
      );

      expect(summary, isNotNull);
      expect(summary!.incomeText, '+1,200.00');
      expect(summary.expenseText, '-5,000.00');
      expect(summary.netText, '-3,800.00');
      expect(summary.netValue, -3800.0);
      expect(summary.hasBothSides, isTrue);
    });

    test('shows 0.00 net when income equals expense', () {
      final summary = buildTransactionDayHeaderSummary(
        income: 5000,
        expense: 5000,
      );

      expect(summary, isNotNull);
      expect(summary!.incomeText, '+5,000.00');
      expect(summary.expenseText, '-5,000.00');
      expect(summary.netText, '0.00');
      expect(summary.netValue, 0.0);
      expect(summary.hasBothSides, isTrue);
    });

    test('normalizes floating-point cancellation noise to 0.00', () {
      final summary = buildTransactionDayHeaderSummary(
        income: 100.1 + 200.2,
        expense: 300.3,
      );

      expect(summary, isNotNull);
      expect(summary!.netText, '0.00');
      expect(summary.netValue, 0.0);
      expect(summary.hasBothSides, isTrue);
    });
  });
}
