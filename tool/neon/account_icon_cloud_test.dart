// Opt-in dev integration test. Use a dedicated trial user, never a personal account.
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:money_vibe/config/app_config.dart';
import 'package:money_vibe/models/account.dart';
import 'package:money_vibe/repositories/neon_repository.dart';
import 'package:money_vibe/services/account_icon_storage_service.dart';
import 'package:money_vibe/services/database_manager.dart';
import 'package:money_vibe/services/neon_session.dart';

void main() {
  test('account icon upload, accounts write, reload and image read', () async {
    final config = AppConfig.fromEnvironment();
    expect(config.environment, AppEnvironment.dev);
    expect(config.neon.function, isNotNull);
    final session = NeonSession(
      config.neon,
      readCookie: (_) async => null,
      writeCookie: (_, _) async {},
    );
    addTearDown(session.close);
    await session.call('sign-in/email', {
      'email': Platform.environment['MV_TRIAL_EMAIL']!,
      'password': Platform.environment['MV_TRIAL_PASSWORD']!,
    });
    expect(await session.loadUser(), isTrue);
    addTearDown(session.signOut);
    DatabaseManager().session = session;
    addTearDown(() {
      DatabaseManager().session = null;
    });
    final repo = NeonRepository(neon: config.neon, session: session);
    await repo.init();
    addTearDown(repo.close);
    final storage = AccountIconStorageService();
    final bytes = await File('web/icons/Icon-512.png').readAsBytes();
    final id = 'icon-test-${DateTime.now().microsecondsSinceEpoch}';
    final timer = Stopwatch()..start();
    final url = await storage.uploadAccountIcon(
      accountId: id,
      bytes: bytes,
      extension: 'png',
      contentType: 'image/png',
    );
    stdout.writeln('Account icon upload: ${timer.elapsedMilliseconds} ms');
    expect(url, isNotNull);
    expect(storage.isStoredIconUrl(url!), isTrue);
    expect(Uri.parse(url).pathSegments[2] == session.userId, isTrue);
    addTearDown(() async {
      expect(await storage.deleteAccountIcon(url), isTrue);
    });
    final account = Account(
      id: id,
      name: 'Icon trial',
      type: AccountType.cash,
      initialBalance: 0,
    );
    await repo.insertAccount(account);
    addTearDown(() => repo.deleteAccount(id));
    await repo.updateAccount(account.copyWith(iconUrl: url));
    final saved = (await repo.getAccounts()).singleWhere((a) => a.id == id);
    expect(saved.iconUrl == url, isTrue);
    final image = await http
        .get(Uri.parse(saved.iconUrl))
        .timeout(const Duration(seconds: 15));
    expect(image.statusCode, 200);
    expect(image.bodyBytes, bytes);
    stdout.writeln('accounts.icon_url and PNG bytes verified');
  }, timeout: const Timeout(Duration(minutes: 1)));
}
