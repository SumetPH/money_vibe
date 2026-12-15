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
            '{"session":{},"user":{"id":"a","name":"Test","email":"a@example.test"}}',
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

  test(
    'Google user sets first password via email OTP and retries invalid code',
    () async {
      const email = 'a@example.test';
      final paths = <String>[];
      final session = create((r) async {
        final path = r.url.path;
        paths.add(path);
        if (path.endsWith('/list-accounts')) {
          return http.Response(
            '[{"providerId":"google"},{"providerId":"credential"}]',
            200,
          );
        }
        expect(r.method, 'POST');
        final data = jsonDecode(r.body) as Map<String, Object?>;
        if (path.endsWith('/request-password-reset')) {
          expect(data, {'email': email});
        } else {
          expect(data, {
            'email': email,
            'otp': paths.length == 2 ? '000000' : '123456',
            'password': 'test-password',
          });
          if (data['otp'] == '000000') {
            return http.Response('{"code":"INVALID_OTP"}', 400);
          }
        }
        return http.Response('{"success":true}', 200);
      });
      await session.restore();
      final auth = AuthProvider.forTesting(session);
      expect(await auth.resetPassword(email), isTrue);
      Future<bool> submit(String code) => auth.resetPasswordWithCode(
        email: email,
        code: code,
        newPassword: 'test-password',
      );
      expect(await submit('000000'), isFalse);
      expect(auth.hasPassword, isFalse);
      expect(auth.error, 'รหัสไม่ถูกต้องหรือหมดอายุ');
      expect(await submit('123456'), isTrue);
      expect(auth.canUnlinkGoogle, isTrue);
      expect(paths, [
        '/db/auth/email-otp/request-password-reset',
        '/db/auth/email-otp/reset-password',
        '/db/auth/email-otp/reset-password',
        '/db/auth/list-accounts',
      ]);
    },
  );

  test('existing credentials use current password without OTP', () async {
    final paths = <String>[];
    final session = create((r) async {
      paths.add(r.url.path);
      if (r.url.path.endsWith('/list-accounts')) {
        return http.Response('[{"providerId":"credential"}]', 200);
      }
      expect(jsonDecode(r.body), {
        'currentPassword': 'old-password',
        'newPassword': 'new-password',
        'revokeOtherSessions': true,
      });
      return http.Response('{}', 200);
    });
    await session.restore();
    final auth = AuthProvider.forTesting(session);
    expect(await auth.changePassword('old-password', 'new-password'), isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(paths, ['/db/auth/change-password', '/db/auth/list-accounts']);
  });

  test(
    'web link uses the ID token and checks the original account methods',
    () async {
      var linked = false;
      final session = create((r) async {
        if (r.url.path.endsWith('/link-social')) {
          expect(jsonDecode(r.body), {
            'provider': 'google',
            'idToken': {'token': 'test-id-token'},
            'disableRedirect': true,
          });
          linked = true;
          return http.Response('{"status":true}', 200);
        }
        expect(r.url.path, endsWith('/list-accounts'));
        return http.Response(
          linked
              ? '[{"providerId":"credential"},{"providerId":"google"}]'
              : '[{"providerId":"credential"}]',
          200,
        );
      });
      await session.restore();
      final auth = AuthProvider.forTesting(session);
      expect(await auth.linkGoogleWeb('a', 'test-id-token'), isTrue);
      expect(auth.userId, 'a');
      expect(auth.hasGoogle, isTrue);
      expect(auth.hasPassword, isTrue);
    },
  );

  test('empty credential or changed account cannot start linking', () async {
    var requests = 0;
    final session = create((_) async {
      requests++;
      return http.Response('{}', 400);
    });
    await session.restore();
    final auth = AuthProvider.forTesting(session);
    expect(await auth.linkGoogleWeb('a', ' '), isFalse);
    expect(await auth.linkGoogleWeb('b', 'test-id-token'), isFalse);
    expect(requests, 0);
  });

  for (final status in [200, 403, 503]) {
    test(
      'no false link success when unconfirmed or rejected ($status)',
      () async {
        final session = create((r) async {
          if (r.url.path.endsWith('/link-social')) {
            return http.Response('{}', status);
          }
          return http.Response('[{"providerId":"credential"}]', 200);
        });
        await session.restore();
        final auth = AuthProvider.forTesting(session);
        expect(await auth.linkGoogleWeb('a', 'test-id-token'), isFalse);
        expect(auth.error, isNotNull);
        expect(auth.hasGoogle, isFalse);
        expect(auth.userId, 'a');
      },
    );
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
