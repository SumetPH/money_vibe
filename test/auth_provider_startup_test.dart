import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:money_vibe/providers/auth_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

String _buildJwtWithExp(int expSeconds) {
  String encodePart(Map<String, dynamic> map) =>
      base64Url.encode(utf8.encode(jsonEncode(map))).replaceAll('=', '');
  return '${encodePart({'alg': 'HS256', 'typ': 'JWT'})}.'
      '${encodePart({'sub': 'user-1', 'exp': expSeconds})}.sig';
}

Session _buildSession({
  required int expiresAtSeconds,
  String userId = 'user-1',
  String email = 'user@example.com',
}) {
  return Session.fromJson({
    'access_token': _buildJwtWithExp(expiresAtSeconds),
    'token_type': 'bearer',
    'refresh_token': 'refresh-token-1',
    'expires_in': 3600,
    'expires_at': expiresAtSeconds,
    'user': {
      'id': userId,
      'app_metadata': const <String, dynamic>{},
      'user_metadata': const <String, dynamic>{'username': 'tester'},
      'aud': 'authenticated',
      'email': email,
      'created_at': '2026-01-01T00:00:00.000Z',
    },
  })!;
}

class _FakeGoTrueClient extends GoTrueClient {
  Session? _session;
  final StreamController<AuthState> _controller =
      StreamController<AuthState>.broadcast();
  int getUserCalls = 0;

  _FakeGoTrueClient(this._session)
    : super(
        url: 'https://example.supabase.co/auth/v1',
        headers: const {'apikey': 'anon-key'},
        autoRefreshToken: false,
      );

  @override
  Session? get currentSession => _session;

  @override
  User? get currentUser => _session?.user;

  @override
  Stream<AuthState> get onAuthStateChange => _controller.stream;

  @override
  Future<UserResponse> getUser([String? jwt]) async {
    getUserCalls++;
    return UserResponse.fromJson({
      'id': _session!.user.id,
      'aud': 'authenticated',
      'email': _session!.user.email,
      'app_metadata': const <String, dynamic>{},
      'user_metadata': const <String, dynamic>{'username': 'tester'},
      'created_at': '2026-01-01T00:00:00.000Z',
    });
  }

  void emitTokenRefreshed(Session refreshed) {
    _session = refreshed;
    _controller.add(AuthState(AuthChangeEvent.tokenRefreshed, refreshed));
  }

  Future<void> disposeFake() async {
    await _controller.close();
  }
}

class _FakeSupabaseClient extends SupabaseClient {
  final _FakeGoTrueClient _fakeAuth;

  _FakeSupabaseClient(this._fakeAuth, http.Client httpClient)
    : super(
        'https://example.supabase.co',
        'anon-key',
        httpClient: httpClient,
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );

  @override
  GoTrueClient get auth => _fakeAuth;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('shouldRefreshAccountOnStartup reflects session expiration state', () {
    final nowSeconds = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final validSession = _buildSession(expiresAtSeconds: nowSeconds + 3600);
    final expiredSession = _buildSession(expiresAtSeconds: nowSeconds - 60);

    expect(AuthProvider.shouldRefreshAccountOnStartup(null), isFalse);
    expect(AuthProvider.shouldRefreshAccountOnStartup(validSession), isTrue);
    expect(AuthProvider.shouldRefreshAccountOnStartup(expiredSession), isFalse);
  });

  test(
    'init() schedules immediate background metadata refresh for valid session',
    () async {
      final nowSeconds = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final validSession = _buildSession(expiresAtSeconds: nowSeconds + 3600);
      final fakeAuth = _FakeGoTrueClient(validSession);
      var hasPasswordCalls = 0;
      final mockHttp = MockClient((request) async {
        if (request.url.path.endsWith('/rest/v1/rpc/has_password')) {
          hasPasswordCalls++;
          return http.Response(
            jsonEncode(true),
            200,
            request: request,
            headers: const {'content-type': 'application/json'},
          );
        }
        return http.Response('{}', 200, request: request);
      });
      final fakeClient = _FakeSupabaseClient(fakeAuth, mockHttp);
      addTearDown(() async {
        await fakeAuth.disposeFake();
        await fakeClient.dispose();
        mockHttp.close();
      });

      final provider = AuthProvider.forTesting(client: fakeClient);
      await provider.init();
      // รอ Timer.run(_refreshAccount) ทำงานจบ
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(provider.isInitialized, isTrue);
      expect(provider.isLoggedIn, isTrue);
      expect(fakeAuth.getUserCalls, 1);
      expect(hasPasswordCalls, 1);
      expect(
        provider.signInMethodsReady,
        isTrue,
        reason: 'error=${provider.error}',
      );
      expect(provider.hasPassword, isTrue);
    },
  );

  test(
    'init() defers metadata refresh for expired session until tokenRefreshed',
    () async {
      final nowSeconds = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final expiredSession = _buildSession(expiresAtSeconds: nowSeconds - 60);
      final fakeAuth = _FakeGoTrueClient(expiredSession);
      var hasPasswordCalls = 0;
      final mockHttp = MockClient((request) async {
        if (request.url.path.endsWith('/rest/v1/rpc/has_password')) {
          hasPasswordCalls++;
          return http.Response(
            jsonEncode(true),
            200,
            request: request,
            headers: const {'content-type': 'application/json'},
          );
        }
        return http.Response('{}', 200, request: request);
      });
      final fakeClient = _FakeSupabaseClient(fakeAuth, mockHttp);
      addTearDown(() async {
        await fakeAuth.disposeFake();
        await fakeClient.dispose();
        mockHttp.close();
      });

      final provider = AuthProvider.forTesting(client: fakeClient);
      await provider.init();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // ยังไม่ควรยิง getUser/has_password ด้วย token ที่หมดอายุแล้ว
      expect(provider.isInitialized, isTrue);
      expect(fakeAuth.getUserCalls, 0);
      expect(hasPasswordCalls, 0);

      // เมื่อ token refresh เสร็จ ค่อย trigger _refreshAccount
      fakeAuth.emitTokenRefreshed(
        _buildSession(expiresAtSeconds: nowSeconds + 3600),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(fakeAuth.getUserCalls, 1);
      expect(hasPasswordCalls, 1);
      expect(
        provider.signInMethodsReady,
        isTrue,
        reason: 'error=${provider.error}',
      );
      expect(provider.hasPassword, isTrue);
    },
  );
}
