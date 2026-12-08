import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/account.dart';
import '../../models/transaction.dart';
import '../../theme/app_colors.dart';
import '../../utils/user_error_message.dart';

/// บัญชีต้นทางที่เลือกได้ตามประเภทรายการ
List<Account> transactionSourceAccounts(
  TransactionType type,
  List<Account> visibleAccounts,
) {
  return switch (type) {
    TransactionType.debtTransfer =>
      visibleAccounts
          .where(
            (a) =>
                (a.type == AccountType.debt ||
                    a.type == AccountType.creditCard) &&
                !a.isPortfolio,
          )
          .toList(),
    TransactionType.income ||
    TransactionType.expense ||
    TransactionType.debtRepay =>
      visibleAccounts
          .where((a) => a.type != AccountType.debt && !a.isPortfolio)
          .toList(),
    TransactionType.increaseBalance || TransactionType.decreaseBalance =>
      visibleAccounts
          .where(
            (a) =>
                a.type == AccountType.cash ||
                a.type == AccountType.bankAccount ||
                a.type == AccountType.asset ||
                a.type == AccountType.debt,
          )
          .toList(),
    TransactionType.transfer || TransactionType.exchange => visibleAccounts,
  };
}

/// บัญชีปลายทางที่เลือกได้: แลกเงินต้องเป็นคนละสกุลกับต้นทาง
/// ส่วนโอน ชำระหนี้ และโอนหนี้ต้องเป็นสกุลเดียวกัน
List<Account> transactionTargetAccounts(
  TransactionType type,
  List<Account> candidates,
  Account? selectedSource,
) {
  if (selectedSource == null) return candidates;
  final currency = selectedSource.currency;
  return switch (type) {
    TransactionType.exchange =>
      candidates.where((a) => a.currency != currency).toList(),
    _ when type.requiresSameCurrency =>
      candidates.where((a) => a.currency == currency).toList(),
    _ => candidates,
  };
}

/// ตรวจข้อมูลการแปลงสกุลก่อนบันทึก; คืนข้อความ error หรือ null
/// [convertedAmount] คือยอดปลายทางของแลกเงิน หรือยอดสกุลต่างประเทศของรายรับ/รายจ่าย
String? validateTransactionConversion({
  required TransactionType type,
  required Account? source,
  required Account? target,
  required String? foreignCurrency,
  required double? convertedAmount,
}) {
  final hasAmount = convertedAmount != null && convertedAmount > 0;
  final isCrossCurrency =
      source != null && target != null && source.currency != target.currency;
  if (type == TransactionType.exchange) {
    if (target == null) return 'กรุณาเลือกบัญชีปลายทาง';
    if (!isCrossCurrency) return 'แลกเงินต้องเป็นบัญชีคนละสกุลเงิน';
    if (!hasAmount) return 'กรุณากรอกจำนวนที่ได้รับ';
  }
  if (type.requiresSameCurrency && isCrossCurrency) {
    return type == TransactionType.transfer
        ? 'โอนได้เฉพาะบัญชีสกุลเดียวกัน ใช้ "แลกเงิน" แทน'
        : 'บัญชีหนี้สินต้องเป็นสกุลเดียวกับบัญชีต้นทาง';
  }
  if (foreignCurrency != null) {
    if (foreignCurrency == source?.currency) {
      return 'สกุลต่างประเทศต้องไม่ตรงกับสกุลของบัญชี';
    }
    if (!hasAmount) return 'กรุณากรอกยอดสกุลต่างประเทศ';
  }
  return null;
}

/// เริ่ม persist transaction แบบเบื้องหลังหลังอัปเดต memory แล้ว
/// ถ้าล้มเหลวจะแจ้ง error บน [messenger] แม้ฟอร์มจะปิดไปแล้ว
void dispatchOptimisticTransactionSave({
  required Future<void> Function() persist,
  required VoidCallback onCloseForm,
  ScaffoldMessengerState? messenger,
  void Function(String message)? onErrorMessage,
}) {
  final future = persist();
  unawaited(
    future.catchError((Object e) {
      final message = userErrorMessage(e, action: 'บันทึก');
      if (onErrorMessage != null) {
        onErrorMessage(message);
        return;
      }
      messenger?.showSnackBar(
        SnackBar(content: Text(message), backgroundColor: AppColors.expense),
      );
    }),
  );
  onCloseForm();
}
