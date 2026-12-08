import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;

/// HTTP Client wrapper สำหรับ Supabase ที่เพิ่ม per-attempt timeout และ safe retry
/// เฉพาะ idempotent read requests (`GET` / `HEAD`) ใต้ `/rest/v1/`
/// และบังคับ bounded timeout (ไม่ retry) ให้ write requests (`POST`/`PATCH`/`PUT`/`DELETE`) ใต้ `/rest/v1/`
/// เพื่อกันอาการค้างเมื่อ connection pool / idle keep-alive socket ฝั่ง Supabase ถูกตัด
class SupabaseRetryHttpClient extends http.BaseClient {
  static const defaultAttemptTimeout = Duration(seconds: 10);
  static const defaultWriteAttemptTimeout = Duration(seconds: 15);
  static const defaultMaxRetries = 2;
  static const defaultRetryDelays = <Duration>[
    Duration(milliseconds: 300),
    Duration(milliseconds: 800),
  ];

  final http.Client _inner;
  final Duration attemptTimeout;
  final Duration writeAttemptTimeout;
  final int maxRetries;
  final List<Duration> retryDelays;
  final Future<void> Function(Duration) _delay;

  SupabaseRetryHttpClient({
    http.Client? inner,
    this.attemptTimeout = defaultAttemptTimeout,
    this.writeAttemptTimeout = defaultWriteAttemptTimeout,
    this.maxRetries = defaultMaxRetries,
    this.retryDelays = defaultRetryDelays,
    Future<void> Function(Duration)? delay,
  }) : _inner = inner ?? http.Client(),
       _delay = delay ?? Future<void>.delayed;

  static bool isRetriableRequest(http.BaseRequest request) {
    if (request is! http.Request) return false;
    final method = request.method.toUpperCase();
    if (method != 'GET' && method != 'HEAD') return false;
    return request.url.path.startsWith('/rest/v1/');
  }

  static bool isTimedRestWriteRequest(http.BaseRequest request) {
    final method = request.method.toUpperCase();
    if (method != 'POST' &&
        method != 'PATCH' &&
        method != 'PUT' &&
        method != 'DELETE') {
      return false;
    }
    return request.url.path.startsWith('/rest/v1/');
  }

  static bool isRetriableStatus(int statusCode) =>
      statusCode == 502 || statusCode == 503 || statusCode == 504;

  http.Request _cloneRequest(http.Request source) {
    final cloned = http.Request(source.method, source.url)
      ..headers.addAll(source.headers)
      ..followRedirects = source.followRedirects
      ..maxRedirects = source.maxRedirects
      ..persistentConnection = source.persistentConnection;
    if (source.bodyBytes.isNotEmpty) {
      cloned.bodyBytes = source.bodyBytes;
    }
    return cloned;
  }

  Duration _delayForAttempt(int attempt) {
    if (retryDelays.isEmpty) return Duration.zero;
    final index = attempt < retryDelays.length
        ? attempt
        : retryDelays.length - 1;
    return retryDelays[index];
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (!isRetriableRequest(request)) {
      if (isTimedRestWriteRequest(request)) {
        return _inner.send(request).timeout(writeAttemptTimeout);
      }
      return _inner.send(request);
    }

    final original = request as http.Request;
    for (var attempt = 0; attempt <= maxRetries; attempt++) {
      try {
        final cloned = _cloneRequest(original);
        final response = await _inner.send(cloned).timeout(attemptTimeout);

        if (isRetriableStatus(response.statusCode) && attempt < maxRetries) {
          // อ่านทิ้งเพื่อคืน connection กลับ pool ก่อนเริ่ม retry รอบถัดไป
          await response.stream.drain<void>().catchError((_) {});
          final wait = _delayForAttempt(attempt);
          debugPrint(
            '[SupabaseRetryHttpClient] ${original.method} ${original.url.path} '
            'returned ${response.statusCode}, retrying (${attempt + 1}/$maxRetries) '
            'after ${wait.inMilliseconds}ms',
          );
          if (wait > Duration.zero) await _delay(wait);
          continue;
        }

        return response;
      } on TimeoutException {
        if (attempt >= maxRetries) rethrow;
        final wait = _delayForAttempt(attempt);
        debugPrint(
          '[SupabaseRetryHttpClient] ${original.method} ${original.url.path} '
          'timed out after ${attemptTimeout.inSeconds}s, retrying '
          '(${attempt + 1}/$maxRetries) after ${wait.inMilliseconds}ms',
        );
        if (wait > Duration.zero) await _delay(wait);
      } on http.ClientException {
        if (attempt >= maxRetries) rethrow;
        final wait = _delayForAttempt(attempt);
        debugPrint(
          '[SupabaseRetryHttpClient] ${original.method} ${original.url.path} '
          'failed with transport error, retrying (${attempt + 1}/$maxRetries) '
          'after ${wait.inMilliseconds}ms',
        );
        if (wait > Duration.zero) await _delay(wait);
      }
    }

    // ไม่ควรมาถึงจุดนี้เพราะ loop จบด้วยการ return หรือ rethrow เสมอ
    throw StateError('SupabaseRetryHttpClient exited retry loop unexpectedly');
  }

  @override
  void close() {
    _inner.close();
  }
}
