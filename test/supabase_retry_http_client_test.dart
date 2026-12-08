import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:money_vibe/services/supabase_retry_http_client.dart';

void main() {
  final restUri = Uri.parse(
    'https://example.supabase.co/rest/v1/accounts?select=*&user_id=eq.u1',
  );

  test(
    'retries stalled GET /rest/v1/ after timeout and returns subsequent 200',
    () async {
      var attempts = 0;
      final recordedDelays = <Duration>[];
      final seenHeaders = <Map<String, String>>[];

      final mockInner = MockClient((request) async {
        attempts++;
        seenHeaders.add(Map<String, String>.from(request.headers));
        if (attempts == 1) {
          // จำลอง cold connection ที่ค้างเกิน attemptTimeout
          await Future<void>.delayed(const Duration(milliseconds: 120));
          return http.Response('too late', 200);
        }
        return http.Response('[{"id":"acc-1"}]', 200);
      });

      final client = SupabaseRetryHttpClient(
        inner: mockInner,
        attemptTimeout: const Duration(milliseconds: 30),
        maxRetries: 2,
        retryDelays: const [Duration(milliseconds: 5)],
        delay: (d) async => recordedDelays.add(d),
      );
      addTearDown(client.close);

      final response = await client.get(
        restUri,
        headers: {'Authorization': 'Bearer token-123', 'apikey': 'anon-key'},
      );

      expect(response.statusCode, 200);
      expect(response.body, '[{"id":"acc-1"}]');
      expect(attempts, 2);
      expect(recordedDelays, [const Duration(milliseconds: 5)]);
      expect(seenHeaders, hasLength(2));
      expect(seenHeaders[1]['Authorization'], 'Bearer token-123');
      expect(seenHeaders[1]['apikey'], 'anon-key');
    },
  );

  test(
    'retries transient gateway statuses (502, 503, 504) and transport errors',
    () async {
      var attempts = 0;
      final mockInner = MockClient((request) async {
        attempts++;
        if (attempts == 1) return http.Response('Bad Gateway', 502);
        if (attempts == 2) {
          throw http.ClientException('Connection reset', request.url);
        }
        return http.Response('[]', 200);
      });

      final client = SupabaseRetryHttpClient(
        inner: mockInner,
        maxRetries: 2,
        retryDelays: const [Duration.zero, Duration.zero],
        delay: (_) async {},
      );
      addTearDown(client.close);

      final response = await client.get(restUri);
      expect(response.statusCode, 200);
      expect(attempts, 3);
    },
  );

  test('retries HEAD /rest/v1/ on 503 and 504', () async {
    var attempts = 0;
    final mockInner = MockClient((request) async {
      attempts++;
      if (attempts == 1) return http.Response('', 503);
      if (attempts == 2) return http.Response('', 504);
      return http.Response('', 200);
    });

    final client = SupabaseRetryHttpClient(
      inner: mockInner,
      maxRetries: 2,
      delay: (_) async {},
    );
    addTearDown(client.close);

    final response = await client.head(restUri);
    expect(response.statusCode, 200);
    expect(attempts, 3);
  });

  test('propagates TimeoutException after exhausting retries', () async {
    var attempts = 0;
    final mockInner = MockClient((request) async {
      attempts++;
      await Future<void>.delayed(const Duration(milliseconds: 100));
      return http.Response('late', 200);
    });

    final client = SupabaseRetryHttpClient(
      inner: mockInner,
      attemptTimeout: const Duration(milliseconds: 20),
      maxRetries: 2,
      delay: (_) async {},
    );
    addTearDown(client.close);

    await expectLater(client.get(restUri), throwsA(isA<TimeoutException>()));
    expect(attempts, 3);
  });

  test('returns final 503 response after exhausting retries', () async {
    var attempts = 0;
    final mockInner = MockClient((request) async {
      attempts++;
      return http.Response('Service Unavailable', 503);
    });

    final client = SupabaseRetryHttpClient(
      inner: mockInner,
      maxRetries: 1,
      delay: (_) async {},
    );
    addTearDown(client.close);

    final response = await client.get(restUri);
    expect(response.statusCode, 503);
    expect(attempts, 2);
  });

  test('never retries 4xx or 500 responses on GET /rest/v1/', () async {
    for (final status in [400, 401, 403, 404, 500]) {
      var attempts = 0;
      final mockInner = MockClient((request) async {
        attempts++;
        return http.Response('err', status);
      });

      final client = SupabaseRetryHttpClient(
        inner: mockInner,
        maxRetries: 2,
        delay: (_) async {},
      );
      final response = await client.get(restUri);
      client.close();

      expect(response.statusCode, status);
      expect(attempts, 1, reason: 'Status $status must not be retried');
    }
  });

  test(
    'never retries non-idempotent write methods (POST, PATCH, PUT, DELETE)',
    () async {
      final rpcUri = Uri.parse(
        'https://example.supabase.co/rest/v1/rpc/has_password',
      );
      for (final method in ['POST', 'PATCH', 'PUT', 'DELETE']) {
        var attempts = 0;
        final mockInner = MockClient((request) async {
          attempts++;
          throw http.ClientException('network drop', request.url);
        });

        final client = SupabaseRetryHttpClient(
          inner: mockInner,
          maxRetries: 2,
          delay: (_) async {},
        );

        final req = http.Request(method, method == 'POST' ? rpcUri : restUri);
        await expectLater(
          client.send(req),
          throwsA(isA<http.ClientException>()),
        );
        client.close();

        expect(attempts, 1, reason: 'Method $method must not be retried');
      }
    },
  );

  test(
    'never retries non-/rest/v1/ paths such as /auth/v1/ or /storage/v1/',
    () async {
      for (final path in ['/auth/v1/user', '/storage/v1/object/public/a.png']) {
        var attempts = 0;
        final mockInner = MockClient((request) async {
          attempts++;
          return http.Response('Bad Gateway', 502);
        });

        final client = SupabaseRetryHttpClient(
          inner: mockInner,
          maxRetries: 2,
          delay: (_) async {},
        );

        final response = await client.get(
          Uri.parse('https://example.supabase.co$path'),
        );
        client.close();

        expect(response.statusCode, 502);
        expect(attempts, 1, reason: 'Path $path must not be retried');
      }
    },
  );

  test(
    'aborts stalled REST write requests on bounded writeAttemptTimeout without retrying',
    () async {
      final rpcUri = Uri.parse(
        'https://example.supabase.co/rest/v1/rpc/execute_stock_buy',
      );
      for (final method in ['POST', 'PATCH', 'PUT', 'DELETE']) {
        var attempts = 0;
        final mockInner = MockClient((request) async {
          attempts++;
          await Future<void>.delayed(const Duration(milliseconds: 120));
          return http.Response('too late', 200);
        });

        final client = SupabaseRetryHttpClient(
          inner: mockInner,
          writeAttemptTimeout: const Duration(milliseconds: 25),
          maxRetries: 2,
          delay: (_) async {},
        );

        final req = http.Request(method, method == 'POST' ? rpcUri : restUri);
        await expectLater(client.send(req), throwsA(isA<TimeoutException>()));
        client.close();

        expect(
          attempts,
          1,
          reason: 'Write $method must time out once without retry',
        );
      }
    },
  );

  test('never retries 502/503/504 responses on REST write methods', () async {
    for (final status in [502, 503, 504]) {
      var attempts = 0;
      final mockInner = MockClient((request) async {
        attempts++;
        return http.Response('gateway error', status);
      });

      final client = SupabaseRetryHttpClient(
        inner: mockInner,
        maxRetries: 2,
        delay: (_) async {},
      );

      final response = await client.post(restUri, body: '{}');
      client.close();

      expect(response.statusCode, status);
      expect(attempts, 1);
    }
  });
}
