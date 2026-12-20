import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../config/neon_config.dart';
import 'neon_auth_platform.dart'
    if (dart.library.js_interop) 'neon_auth_platform_web.dart'
    as platform;

class NeonAuthError implements Exception {
  final String code;
  const NeonAuthError(this.code);
  @override
  String toString() => 'NeonAuthError($code)';
}

/// One session per Auth origin. Persist only the native session cookie, never passwords or JWTs.
class NeonSession {
  NeonSession(
    this.config, {
    http.Client? client,
    this.deadline = const Duration(seconds: 10),
    Future<String?> Function(String)? readCookie,
    Future<void> Function(String, String?)? writeCookie,
  }) : _client = client ?? platform.authClient(),
       _read = readCookie ?? platform.readCookie,
       _write = writeCookie ?? platform.writeCookie;

  final NeonConfig config;
  final http.Client _client;
  final Duration deadline;
  final Future<String?> Function(String) _read;
  final Future<void> Function(String, String?) _write;
  String get _key => 'mv_session_${config.namespace}';
  String? _cookie;
  Map<String, dynamic>? _user;
  String? get userId => _user?['id'] as String?;
  String? get email => _user?['email'] as String?;
  String? get name => _user?['name'] as String?;
  String? get avatar => _user?['image'] as String?;
  VoidCallback? onExpired;
  int _generation = 0;
  String? _jwt;
  Future<String>? _refresh;
  static const verifierKey = 'neon_auth_session_verifier';

  Future<({Object? data, String? jwt, String cookies})> _request(
    String path, {
    Map<String, Object?>? body,
    Map<String, String>? query,
    Uri? googleCallback,
    String? challenge,
  }) async {
    final generation = _generation;
    final uri = config.auth.replace(
      path: '${config.auth.path}/$path',
      queryParameters: query,
    );
    final abort = Completer<void>();
    final request =
        http.AbortableRequest(
            body == null ? 'GET' : 'POST',
            uri,
            abortTrigger: abort.future,
          )
          ..followRedirects = false
          ..headers['Accept'] = 'application/json';
    if (!kIsWeb) {
      request.headers['Origin'] = googleCallback?.origin ?? config.auth.origin;
      final cookie = googleCallback == null ? _cookie : challenge;
      if (cookie != null) request.headers['Cookie'] = cookie;
    }
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.bodyBytes = utf8.encode(jsonEncode(body));
    }
    final response = await _client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(
          deadline,
          onTimeout: () {
            abort.complete();
            throw TimeoutException('Neon Auth', deadline);
          },
        );
    if (generation != _generation) throw const NeonAuthError('SESSION_CHANGED');
    final raw = utf8.decode(response.bodyBytes);
    final data = raw.isEmpty ? null : jsonDecode(raw);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      if (googleCallback == null &&
          response.statusCode == 401 &&
          (path == 'token' || path == 'get-session')) {
        await clear();
        onExpired?.call();
      }
      throw NeonAuthError(
        data is Map && data['code'] is String
            ? data['code'] as String
            : 'HTTP_${response.statusCode}',
      );
    }
    final cookies = response.headers['set-cookie'] ?? '';
    if (!kIsWeb && googleCallback == null) {
      final cookie = _sessionCookie(cookies);
      if (cookie != null && cookie != _cookie) {
        await _write(_key, cookie);
        _cookie = cookie;
      }
    }
    return (
      data: data,
      jwt: response.headers['set-auth-jwt'],
      cookies: cookies,
    );
  }

  static String? _sessionCookie(String cookies) => RegExp(
    r'(?:^|,\s*)(__Secure-neon-auth\.session_token=[^;,]+)',
  ).firstMatch(cookies)?.group(1);

  Future<void> signInWithGoogleRedirect(
    Uri callback,
    Future<String> Function(Uri) authorize,
  ) async {
    if (kIsWeb ||
        userId != null ||
        callback.scheme != 'http' ||
        callback.host != '127.0.0.1' ||
        callback.userInfo.isNotEmpty ||
        !callback.hasPort ||
        callback.hasQuery ||
        callback.hasFragment) {
      throw const NeonAuthError('GOOGLE_REDIRECT');
    }
    final generation = _generation;
    final start = await _request(
      'sign-in/social',
      googleCallback: callback,
      body: {
        'provider': 'google',
        'disableRedirect': true,
        'callbackURL': callback.toString(),
        'errorCallbackURL': callback.toString(),
      },
    );
    final data = start.data;
    final raw = data is Map ? data['url'] : null;
    final url = raw is String ? Uri.tryParse(raw) : null;
    // Neon issues both spellings. Keep these cookies local to this attempt.
    final challenge = RegExp(
      r'(?:^|,\s*)(__Secure-neon-auth\.session_chall[ea]nge=[^;,]+)',
    ).allMatches(start.cookies).map((m) => m[1]!).join('; ');
    if (url == null || !config.allowsGoogleRedirect(url) || challenge.isEmpty) {
      throw const NeonAuthError('GOOGLE_REDIRECT');
    }
    final verifier = await authorize(url);
    if (generation != _generation) throw const NeonAuthError('SESSION_CHANGED');
    if (verifier.isEmpty) throw const NeonAuthError('GOOGLE_VERIFIER');
    final result = await _request(
      'get-session',
      googleCallback: callback,
      challenge: challenge,
      query: {verifierKey: verifier},
    );
    final cookie = _sessionCookie(result.cookies);
    final user = _sessionUser(result.data);
    if (user == null || cookie == null) {
      throw const NeonAuthError('GOOGLE_VERIFIER');
    }
    await _write(_key, cookie);
    if (generation != _generation) throw const NeonAuthError('SESSION_CHANGED');
    _cookie = cookie;
    _setUser(user, result.jwt);
  }

  Future<Object?> call(String path, [Map<String, Object?>? body]) async =>
      (await _request(path, body: body)).data;

  Future<void> restore({Uri? callback}) async {
    if (!kIsWeb) {
      _cookie = await _read(_key);
      if (_cookie == null) return;
    }
    final verifier = callback?.queryParameters[verifierKey];
    try {
      await loadUser(verifier: verifier);
    } finally {
      if (verifier != null) platform.removeVerifier();
    }
  }

  Future<bool> loadUser({String? verifier}) async {
    final response = await _request(
      'get-session',
      query: verifier == null ? null : {verifierKey: verifier},
    );
    final user = _sessionUser(response.data);
    if (user == null) {
      await clear();
      return false;
    }
    _setUser(user, response.jwt);
    return true;
  }

  static Map<String, dynamic>? _sessionUser(Object? data) {
    if (data is! Map ||
        data['user'] is! Map<String, dynamic> ||
        data['session'] == null) {
      return null;
    }
    final user = data['user'] as Map<String, dynamic>;
    if (user['id'] is! String || (user['id'] as String).isEmpty) {
      throw const NeonAuthError('INVALID_USER');
    }
    return user;
  }

  void _setUser(Map<String, dynamic> user, String? jwt) {
    _generation++;
    _user = user;
    _jwt = jwt;
    _refresh = null;
  }

  // Claims are only a freshness/subject check. Neon verifies the signature and enforces RLS.
  bool _usable(String? jwt) {
    if (jwt == null || userId == null) return false;
    try {
      final parts = jwt.split('.');
      if (parts.length != 3) return false;
      final data = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      );
      return data is Map &&
          data['sub'] == userId &&
          data['exp'] is num &&
          (data['exp'] as num) >
              DateTime.now().millisecondsSinceEpoch ~/ 1000 + 20;
    } on FormatException {
      return false;
    }
  }

  Future<String> accessToken() {
    if (userId == null) return Future.error(const NeonAuthError('NO_SESSION'));
    if (_usable(_jwt)) return Future.value(_jwt!);
    return _refresh ??= _renew(_generation);
  }

  Future<String> _renew(int generation) async {
    try {
      final data = await call('token');
      final token = data is Map ? data['token'] as String? : null;
      if (generation != _generation) {
        throw const NeonAuthError('SESSION_CHANGED');
      }
      if (!_usable(token)) {
        await clear();
        onExpired?.call();
        throw const NeonAuthError('INVALID_TOKEN');
      }
      return _jwt = token!;
    } finally {
      if (generation == _generation) _refresh = null;
    }
  }

  Future<void> clear() async {
    _generation++;
    _user = null;
    _cookie = null;
    _jwt = null;
    _refresh = null;
    if (!kIsWeb) await _write(_key, null);
  }

  Future<void> signOut() async {
    try {
      await call('sign-out', {});
    } finally {
      await clear();
    }
  }

  void close() => _client.close();
}
