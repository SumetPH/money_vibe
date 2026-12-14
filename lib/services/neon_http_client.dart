import 'dart:async';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config/neon_config.dart';

/// Auth stays on Supabase. Only the current user's bearer token goes to Neon.
class NeonHttpClient extends http.BaseClient {
  final NeonConfig config;
  final Future<String> Function() accessToken;
  final http.Client _inner;
  final Duration deadline;

  NeonHttpClient(
    this.config,
    this.accessToken, {
    http.Client? inner,
    this.deadline = const Duration(seconds: 20),
  }) : _inner = inner ?? http.Client();

  factory NeonHttpClient.forAuth(NeonConfig config, GoTrueClient auth) {
    return NeonHttpClient(config, () async {
      final session = auth.currentSession;
      if (session == null) throw StateError('Sign in required');
      if (session.isExpired) await auth.refreshSession();
      final current = auth.currentSession;
      if (current == null ||
          current.isExpired ||
          current.user.id != session.user.id) {
        throw StateError('Session changed');
      }
      return current.accessToken;
    });
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request is! http.Request ||
        request.url.origin != config.endpoint.origin ||
        !request.url.path.startsWith('${config.endpoint.path}/') ||
        request.url.userInfo.isNotEmpty) {
      throw StateError('Unexpected Neon request');
    }
    final abort = Completer<void>();
    Future<http.StreamedResponse> execute() async {
      final token = await accessToken();
      if (abort.isCompleted || token.trim().isEmpty) {
        throw StateError('No active session');
      }
      final outgoing =
          http.AbortableRequest(
              request.method,
              request.url,
              abortTrigger: abort.future,
            )
            ..followRedirects = false
            ..headers.addAll(request.headers)
            ..bodyBytes = request.bodyBytes;
      outgoing.headers.remove('apikey');
      outgoing.headers['Authorization'] = 'Bearer $token';
      final response = await _inner.send(outgoing);
      // PostgREST consumes the full JSON body. Bound that wait too.
      final bytes = await response.stream.toBytes();
      return http.StreamedResponse(
        Stream.value(bytes),
        response.statusCode,
        request: request,
        headers: response.headers,
        reasonPhrase: response.reasonPhrase,
        contentLength: bytes.length,
      );
    }

    return execute().timeout(
      deadline,
      onTimeout: () {
        abort.complete();
        throw TimeoutException('Neon request timed out', deadline);
      },
    );
  }

  @override
  void close() => _inner.close();
}
