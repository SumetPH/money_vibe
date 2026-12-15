import 'dart:async';
import 'package:http/http.dart' as http;
import '../config/neon_config.dart';

/// Only the current user's bearer token goes to Neon.
class NeonHttpClient extends http.BaseClient {
  final NeonConfig config;
  final Future<String> Function() accessToken;
  final http.Client _inner;
  final Duration deadline;
  final Duration readAttemptTimeout;

  NeonHttpClient(
    this.config,
    this.accessToken, {
    http.Client? inner,
    this.readAttemptTimeout = const Duration(seconds: 9),
    this.deadline = const Duration(seconds: 20),
  }) : _inner = inner ?? http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request is! http.Request ||
        request.url.origin != config.endpoint.origin ||
        !request.url.path.startsWith('${config.endpoint.path}/') ||
        request.url.userInfo.isNotEmpty) {
      throw StateError('Unexpected Neon request');
    }
    final read = request.method == 'GET' || request.method == 'HEAD';
    var expired = false;
    var abort = Completer<void>();
    Future<http.StreamedResponse> attempt(String token) async {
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

    Future<http.StreamedResponse> execute() async {
      final token = await accessToken();
      if (expired || token.trim().isEmpty) {
        throw StateError('No active session');
      }
      if (!read) return attempt(token);

      // Both attempts, token lookup and backoff share the outer deadline.
      try {
        final response = await attempt(token).timeout(readAttemptTimeout);
        if (!{502, 503, 504}.contains(response.statusCode)) return response;
      } on TimeoutException {
        if (!abort.isCompleted) abort.complete();
      } on http.ClientException {
        // A transient transport failure is safe to retry on reads only.
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
      if (expired) throw TimeoutException('Neon request timed out', deadline);
      abort = Completer<void>();
      return attempt(token).timeout(
        readAttemptTimeout,
        onTimeout: () {
          if (!abort.isCompleted) abort.complete();
          throw TimeoutException('Neon read timed out', readAttemptTimeout);
        },
      );
    }

    return execute().timeout(
      deadline,
      onTimeout: () {
        expired = true;
        if (!abort.isCompleted) abort.complete();
        throw TimeoutException('Neon request timed out', deadline);
      },
    );
  }

  @override
  void close() => _inner.close();
}
