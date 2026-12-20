import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:money_vibe/config/neon_config.dart';
import 'package:money_vibe/providers/auth_provider.dart';
import 'package:money_vibe/services/ios_google_login.dart';
import 'package:money_vibe/services/neon_session.dart';

class _IosAuth extends AuthProvider {
  _IosAuth(super.session) : super.forTesting();

  @override
  bool get isGoogleAvailable => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // Exercise the real local callback socket. All Neon requests use MockClient.
  final overrides = HttpOverrides.current;
  setUpAll(() => HttpOverrides.global = null);
  tearDownAll(() => HttpOverrides.global = overrides);
  const channel = MethodChannel('money_vibe/google_login');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final config = NeonConfig.standalone(
    'https://ep-test.apirest.region.aws.neon.tech/db/rest/v1',
    'https://ep-test.neonauth.region.aws.neon.tech/db/auth',
    '',
  );
  const challenge = '__Secure-neon-auth.session_challenge=one';
  const legacy = '__Secure-neon-auth.session_challange=two';
  const sessionCookie = '__Secure-neon-auth.session_token=verified';
  final init = '${config.auth}/sign-in/social/init?token=example';
  const callback = 'http://127.0.0.1:41752/auth/test';
  late List<String?> writes;
  late Uri target;
  late NeonSession session;
  late String redirect;
  late String cookies;
  late http.Response exchange;
  late int exchanges;
  late int closes;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    writes = [];
    exchanges = closes = 0;
    redirect = init;
    cookies = '$challenge; Path=/; HttpOnly, unrelated=skip, $legacy; Secure';
    exchange = http.Response(
      '{"session":{},"user":{"id":"owner"}}',
      200,
      headers: {'set-cookie': '$sessionCookie; Secure'},
    );
    session = NeonSession(
      config,
      writeCookie: (_, value) async => writes.add(value),
      client: MockClient((request) async {
        expect(request.url.origin, config.auth.origin);
        if (request.url.path.endsWith('/sign-in/social')) {
          final body = jsonDecode(request.body) as Map<String, Object?>;
          target = Uri.parse(body['callbackURL']! as String);
          expect(target.host, '127.0.0.1');
          expect(request.headers['origin'], target.origin);
          expect(request.headers['cookie'], isNull);
          expect(body, {
            'provider': 'google',
            'disableRedirect': true,
            'callbackURL': target.toString(),
            'errorCallbackURL': target.toString(),
          });
          return http.Response(
            jsonEncode({'url': redirect, 'redirect': false}),
            200,
            headers: {'set-cookie': cookies},
          );
        }
        if (request.url.path.endsWith('/list-accounts')) {
          expect(request.headers['cookie'], sessionCookie);
          return http.Response('[{"providerId":"google"}]', 200);
        }
        exchanges++;
        expect(request.url.path, endsWith('/get-session'));
        expect(request.url.queryParameters, {
          NeonSession.verifierKey: 'proof+value',
        });
        expect(request.headers['origin'], target.origin);
        expect(request.headers['cookie'], '$challenge; $legacy');
        return exchange;
      }),
    );
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
    session.close();
  });

  void browser(Future<void> Function() onOpen) {
    final dismissed = Completer<void>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'close') {
        closes++;
        dismissed.complete();
      } else {
        expect(call.method, 'open');
        expect(call.arguments, init);
        await onOpen();
        await dismissed.future;
      }
      return null;
    });
  }

  Future<void> send(Uri url, int status) async {
    final response = await http.get(url);
    expect(response.statusCode, status);
    expect(response.body, isEmpty);
  }

  test(
    'iOS login ignores unrelated paths and exchanges only the matching callback',
    () async {
      browser(() async {
        await send(target.replace(path: '/unrelated'), 404);
        await send(
          target.replace(
            queryParameters: {NeonSession.verifierKey: 'proof+value'},
          ),
          204,
        );
      });
      final auth = _IosAuth(session);
      expect(await auth.signInWithGoogle(), isTrue, reason: auth.error);
      await Future<void>.delayed(Duration.zero);
      expect(auth.userId, 'owner');
      expect(auth.hasGoogle, isTrue);
      expect(writes, [sessionCookie]);
      expect(exchanges, 1);
      expect(closes, 1);
      await expectLater(http.get(target), throwsA(isA<http.ClientException>()));
    },
  );

  test('dismissal and timeout allow another attempt without a write', () async {
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    final auth = _IosAuth(session);
    expect(await auth.signInWithGoogle(), isFalse);
    expect(auth.error, contains('ยกเลิก'));
    expect(auth.isLoading, isFalse);
    browser(() async {});
    await expectLater(
      signInOnIos(session, timeout: const Duration(milliseconds: 20)),
      throwsA(
        isA<NeonAuthError>().having((e) => e.code, 'code', 'GOOGLE_TIMEOUT'),
      ),
    );
    expect(closes, 1);
    expect(writes, isEmpty);
    expect(exchanges, 0);
  });

  for (final (query, message) in [
    ('error=account_not_linked', 'อีเมลเดิม'),
    ('neon_auth_session_verifier=', 'ยืนยัน'),
    ('neon_auth_session_verifier=a&neon_auth_session_verifier=b', 'ยืนยัน'),
  ]) {
    test('rejects invalid callback $query', () async {
      browser(() => send(target.replace(query: query), 204));
      final auth = _IosAuth(session);
      expect(await auth.signInWithGoogle(), isFalse);
      expect(auth.error, contains(message));
      expect(writes, isEmpty);
      expect(exchanges, 0);
      expect(closes, 1);
    });
  }

  test(
    'refuses untrusted redirects and missing challenges before opening the sheet',
    () async {
      final auth = _IosAuth(session);
      redirect = 'https://example.org/';
      expect(await auth.signInWithGoogle(), isFalse);
      expect(auth.error, contains('ยืนยัน'));
      redirect = init;
      cookies = 'unrelated=one';
      expect(await auth.signInWithGoogle(), isFalse);
      expect(auth.error, contains('ยืนยัน'));
      expect(writes, isEmpty);
    },
  );

  test(
    'discard verifier if local session changed while Google was open',
    () async {
      await expectLater(
        session.signInWithGoogleRedirect(Uri.parse(callback), (_) async {
          await session.clear();
          return 'proof+value';
        }),
        throwsA(
          isA<NeonAuthError>().having((e) => e.code, 'code', 'SESSION_CHANGED'),
        ),
      );
      expect(exchanges, 0);
      expect(writes, [null]);
    },
  );

  test(
    'refuses incomplete sessions and failed exchanges without storing cookies',
    () async {
      for (exchange in [
        http.Response('{"code":"INVALID_ORIGIN"}', 403),
        http.Response('{"session":{},"user":{"id":"owner"}}', 200),
        http.Response('null', 200, headers: {'set-cookie': sessionCookie}),
      ]) {
        await expectLater(
          session.signInWithGoogleRedirect(
            Uri.parse(callback),
            (_) async => 'proof+value',
          ),
          throwsA(isA<NeonAuthError>()),
        );
        expect(session.userId, isNull);
        expect(writes, isEmpty);
      }
    },
  );
}
