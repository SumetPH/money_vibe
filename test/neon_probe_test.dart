import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../tool/neon/probe.dart';

const endpoint =
    'https://ep-test.apirest.ap-southeast-1.aws.neon.tech/neondb/rest/v1';
const token = 'test-subject-token';

http.Response fixture(http.Request request) {
  final name = request.url.pathSegments.last.replaceFirst('mv_probe_', '');
  return http.Response(
    jsonEncode(
      List.generate(
        100,
        (i) => {'id': i + 1, 'label': name, 'amount': (i + 1) * 0.75},
      ),
    ),
    200,
  );
}

void main() {
  test(
    'rejects missing credentials and foreign endpoints before sending',
    () async {
      final client = MockClient((_) async => fail('unexpected request'));
      for (final (url, key) in [
        (endpoint, ''),
        ('$endpoint?key=secret', token),
        (endpoint.replaceFirst('https', 'http'), token),
        (endpoint.replaceFirst('neon.tech', 'neon.tech.example.com'), token),
      ]) {
        await expectLater(probe(client, url, key), throwsFormatException);
      }
    },
  );
  test(
    'launches 12 reads concurrently and validates the SQL fixture names',
    () async {
      final seen = <String>{};
      final ready = Completer<void>();
      final sql = File('tool/neon/fixture.sql').readAsStringSync();
      final client = MockClient((request) async {
        expect(request.headers['Authorization'], 'Bearer $token');
        expect(request.followRedirects, isFalse);
        expect(request.method, 'GET');
        expect(request.url.path, startsWith('/neondb/rest/v1/mv_probe_'));
        final dataset = request.url.pathSegments.last.replaceFirst(
          'mv_probe_',
          '',
        );
        expect(sql, contains("'$dataset'"));
        seen.add(dataset);
        if (seen.length == 12) ready.complete();
        await ready.future;
        return fixture(request);
      });
      final result = await probe(
        client,
        endpoint,
        token,
        deadline: const Duration(seconds: 2),
      );
      expect(result['ok'], true);
      expect(seen, hasLength(12));
      expect(jsonEncode(result), isNot(contains(token)));
    },
  );
  test(
    'retains successful results without retrying or logging sensitive failures',
    () async {
      var calls = 0;
      final client = MockClient(
        (request) async => switch (calls++) {
          0 => http.Response(token, 401),
          1 => http.Response('[]', 200),
          2 => http.Response('{', 200),
          3 => throw http.ClientException(token),
          _ => fixture(request),
        },
      );
      final result = await probe(client, endpoint, token);
      expect(calls, 12);
      expect(result['ok'], false);
      expect(jsonEncode(result), isNot(contains(token)));
      final reads = result['reads'] as List<Map<String, Object>>;
      expect(reads.map((r) => r['result']), [
        'http_error',
        'invalid_data',
        'invalid_data',
        'network_error',
        ...List.filled(8, 'ok'),
      ]);
    },
  );
  test('deadline covers stalled response bodies', () async {
    final body = StreamController<List<int>>.broadcast();
    final client = MockClient.streaming(
      (request, stream) async => http.StreamedResponse(body.stream, 200),
    );
    final result = await probe(
      client,
      endpoint,
      token,
      deadline: const Duration(milliseconds: 20),
    );
    await body.close();
    expect(result['ok'], false);
    final reads = result['reads'] as List<Map<String, Object>>;
    expect(reads.every((r) => r['result'] == 'timeout'), true);
  });
}
