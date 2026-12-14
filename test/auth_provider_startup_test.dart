import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:money_vibe/config/neon_config.dart';
import 'package:money_vibe/providers/auth_provider.dart';
import 'package:money_vibe/services/neon_session.dart';

String jwt(String user, int ttl) {
  final payload = jsonEncode({
    'sub': user,
    'exp': DateTime.now().millisecondsSinceEpoch ~/ 1000 + ttl,
  });
  return 'header.${base64Url.encode(utf8.encode(payload))}.sig';
}

void main() {
  final cfg = NeonConfig.standalone(
    'https://ep-example.apirest.region.aws.neon.tech/db/rest/v1',
    'https://ep-example.neonauth.region.aws.neon.tech/db/auth',
    '',
  );
  const cookie = '__Secure-neon-auth.session_token=sample';
  String? stored;
  setUp(() => stored = cookie);
  NeonSession create(MockClientHandler handler, {int ttl = 600}) {
    final session = NeonSession(
      cfg,
      client: MockClient((r) async {
        expect(r.url.host, cfg.auth.host);
        if (r.url.path.endsWith('/get-session')) {
          expect(r.headers['cookie'], cookie);
          return http.Response(
            '{"session":{},"user":{"id":"a","name":"Test"}}',
            200,
            headers: {'set-auth-jwt': jwt('a', ttl)},
          );
        }
        return handler(r);
      }),
      readCookie: (_) async => stored,
      writeCookie: (_, v) async {
        stored = v;
      },
    );
    addTearDown(session.close);
    return session;
  }

  test('valid restored session skips token refresh', () async {
    final session = create((r) async {
      expect(r.url.path, endsWith('/list-accounts'));
      return http.Response('[{"providerId":"credential"}]', 200);
    });
    final auth = AuthProvider.forTesting(session);
    await auth.init();
    expect(auth.isInitialized, true);
    expect(auth.userId, 'a');
    await session.accessToken();
    await Future<void>.delayed(Duration.zero);
    expect(auth.hasPassword, true);
  });
  test('no native session makes no calls', () async {
    stored = null;
    final auth = AuthProvider.forTesting(
      create((_) async => fail('unexpected request')),
    );
    await auth.init();
    expect(auth.isLoggedIn, false);
  });
  test('one token refresh for 12 simultaneous reads after idle', () async {
    var calls = 0;
    final session = create((r) async {
      expect(r.url.path, endsWith('/token'));
      calls++;
      return http.Response(jsonEncode({'token': jwt('a', 600)}), 200);
    }, ttl: -30);
    await session.restore();
    await Future.wait(List.generate(12, (_) => session.accessToken()));
    await session.accessToken();
    expect(calls, 1);
  });
  test('different subject cannot take over a pending session', () async {
    final session = create(
      (_) async => http.Response(jsonEncode({'token': jwt('b', 600)}), 200),
      ttl: -1,
    );
    await session.restore();
    await expectLater(session.accessToken(), throwsA(isA<NeonAuthError>()));
    expect(session.userId, isNull);
    expect(stored, isNull);
  });
  test('logout invalidates a late refresh', () async {
    final pending = Completer<http.Response>();
    final session = create((_) => pending.future, ttl: -1);
    await session.restore();
    final refresh = session.accessToken();
    await session.clear();
    pending.complete(http.Response(jsonEncode({'token': jwt('a', 600)}), 200));
    await expectLater(refresh, throwsA(isA<NeonAuthError>()));
    expect(session.userId, isNull);
  });
  test('unauthorized token clears session and notifies app', () async {
    final session = create((_) async => http.Response('{}', 401), ttl: -1);
    var expired = false;
    session.onExpired = () => expired = true;
    await session.restore();
    await expectLater(session.accessToken(), throwsA(isA<NeonAuthError>()));
    expect(expired, true);
    expect(stored, isNull);
  });
}
