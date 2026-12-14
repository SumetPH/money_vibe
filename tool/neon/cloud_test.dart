// Opt-in only. Uses a fresh test cash account on a dedicated trial project.
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_vibe/config/app_config.dart';
import 'package:money_vibe/models/account.dart';
import 'package:money_vibe/repositories/neon_repository.dart';
import 'package:money_vibe/services/neon_session.dart';

void main() {
  test('Neon trial session restore and financial round trip', () async {
    final config = AppConfig.fromEnvironment();
    expect(config.environment, AppEnvironment.dev);
    final email = Platform.environment['MV_TRIAL_EMAIL']!;
    final password = Platform.environment['MV_TRIAL_PASSWORD']!;
    String? cookie;
    NeonSession session() => NeonSession(
      config.neon,
      readCookie: (_) async => cookie,
      writeCookie: (_, value) async {
        cookie = value;
      },
    );
    final first = session();
    addTearDown(first.close);
    await first.call('sign-in/email', {'email': email, 'password': password});
    expect(await first.loadUser(), true);
    final auth = session();
    addTearDown(auth.close);
    await auth.restore();
    expect(auth.userId, first.userId);
    final repo = NeonRepository(neon: config.neon, session: auth);
    await repo.init();
    addTearDown(repo.close);
    final id = 'trial-${DateTime.now().microsecondsSinceEpoch}';
    await repo.insertAccount(
      Account(
        id: id,
        name: 'บัญชีทดสอบ',
        type: AccountType.cash,
        initialBalance: 150,
      ),
    );
    try {
      for (var run = 1; run <= 2; run++) {
        final timer = Stopwatch()..start();
        final rows = await Future.wait([
          for (final table in [
            'accounts',
            'sync_logs',
            'portfolio_investment_plans',
            'stock_trades',
            'portfolio_annual_reports',
            'planned_purchases',
            'fixed_cash_flow_items',
            'stock_purchases',
            'recurring_transactions',
            'budget_forecast_settings',
            'recurring_occurrences',
            'portfolio_allocation_targets',
          ])
            repo.client.from(table).select().limit(1),
        ]);
        expect(rows.length, 12);
        stdout.writeln(
          '12 reads round $run took ${timer.elapsedMilliseconds} ms',
        );
      }
      final account = (await repo.getAccounts()).singleWhere((a) => a.id == id);
      expect(account.name, 'บัญชีทดสอบ');
      expect(account.initialBalance, 150);
      await repo.updateAccount(account.copyWith(name: 'แก้ไขแล้ว'));
      expect(
        (await repo.getAccounts()).singleWhere((a) => a.id == id).name,
        'แก้ไขแล้ว',
      );
      expect((await repo.getSyncLogs()).containsKey('accounts'), true);
    } finally {
      await repo.deleteAccount(id);
    }
    expect((await repo.getAccounts()).any((a) => a.id == id), false);
    await auth.signOut();
    expect(cookie, isNull);
  });
}
