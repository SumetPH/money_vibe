import 'package:flutter/material.dart';

import '../../main.dart';
import '../../theme/app_colors.dart';
import 'transaction_list_models.dart';

const double kTransactionDayHeaderEpsilon = 0.005;

/// Formatted summary parts for a transaction day group header.
class TransactionDayHeaderSummary {
  final String? incomeText;
  final String? expenseText;
  final String? netText;
  final double netValue;

  const TransactionDayHeaderSummary({
    required this.incomeText,
    required this.expenseText,
    required this.netText,
    required this.netValue,
  });

  bool get hasBothSides => incomeText != null && expenseText != null;
}

/// Builds display text for a day's income, expense, and net total.
/// Returns `null` when both amounts are negligible (< 0.005).
TransactionDayHeaderSummary? buildTransactionDayHeaderSummary({
  required double income,
  required double expense,
}) {
  final hasIncome = income >= kTransactionDayHeaderEpsilon;
  final hasExpense = expense >= kTransactionDayHeaderEpsilon;
  if (!hasIncome && !hasExpense) return null;

  final dailyNet = income - expense;
  if (hasIncome && hasExpense) {
    final normalizedNet = dailyNet.abs() < kTransactionDayHeaderEpsilon
        ? 0.0
        : dailyNet;
    return TransactionDayHeaderSummary(
      incomeText: '+${formatAmount(income)}',
      expenseText: '-${formatAmount(expense)}',
      netText: formatAmount(normalizedNet, showSign: true),
      netValue: normalizedNet,
    );
  }

  if (hasIncome) {
    return TransactionDayHeaderSummary(
      incomeText: '+${formatAmount(income)}',
      expenseText: null,
      netText: null,
      netValue: income,
    );
  }

  return TransactionDayHeaderSummary(
    incomeText: null,
    expenseText: '-${formatAmount(expense)}',
    netText: null,
    netValue: -expense,
  );
}

/// Header row for a daily transaction group showing date and cash flow summary.
class TransactionDateGroupHeader extends StatelessWidget {
  final DateTime date;
  final double income;
  final double expense;
  final bool isDarkMode;

  const TransactionDateGroupHeader({
    super.key,
    required this.date,
    required this.income,
    required this.expense,
    required this.isDarkMode,
  });

  @override
  Widget build(BuildContext context) {
    final summary = buildTransactionDayHeaderSummary(
      income: income,
      expense: expense,
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          return Row(
            children: [
              Expanded(
                child: Text(
                  formatTransactionDate(date),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.textSecondaryFor(isDarkMode),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (summary != null) ...[
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth * 0.62,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text.rich(
                      TextSpan(children: _buildSummarySpans(summary)),
                      maxLines: 1,
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  List<InlineSpan> _buildSummarySpans(TransactionDayHeaderSummary summary) {
    final incomeColor = AppColors.incomeFor(isDarkMode);
    final expenseColor = AppColors.expenseFor(isDarkMode);
    final secondaryColor = AppColors.textSecondaryFor(isDarkMode);

    if (summary.hasBothSides) {
      return [
        TextSpan(
          text: summary.incomeText,
          style: TextStyle(
            color: incomeColor,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
        TextSpan(
          text: ' · ',
          style: TextStyle(
            color: secondaryColor,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
        TextSpan(
          text: summary.expenseText,
          style: TextStyle(
            color: expenseColor,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
        TextSpan(
          text: ' · ',
          style: TextStyle(
            color: secondaryColor,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
        TextSpan(
          text: summary.netText,
          style: TextStyle(
            color: AppColors.getAmountColor(summary.netValue, isDarkMode),
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
      ];
    }

    if (summary.incomeText != null) {
      return [
        TextSpan(
          text: summary.incomeText,
          style: TextStyle(
            color: incomeColor,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ];
    }

    return [
      TextSpan(
        text: summary.expenseText,
        style: TextStyle(
          color: expenseColor,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    ];
  }
}
