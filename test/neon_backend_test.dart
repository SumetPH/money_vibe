import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:money_vibe/config/neon_config.dart';
import 'package:money_vibe/services/neon_http_client.dart';
import 'package:postgrest/postgrest.dart';

void main() {
  const url =
      'https://ep-test.apirest.ap-southeast-1.aws.neon.tech/neondb/rest/v1';
  const auth =
      'https://ep-test.neonauth.ap-southeast-1.aws.neon.tech/neondb/auth';
  final config = NeonConfig.standalone('$url/', auth, '');
  test('explicit configuration and no silent fallback', () {
    expect(() => NeonConfig.standalone(url, '', ''), throwsFormatException);
    expect(config.endpoint.toString(), url);
    for (final value in [
      '',

      url.replaceFirst('https', 'http'),
      '$url?key=secret',
      url.replaceFirst('neon.tech', 'neon.tech.invalid'),
      'postgres://user:password@host/db',
    ]) {
      expect(
        () => NeonConfig.standalone(value, auth, ""),
        throwsFormatException,
      );
    }
  });
  test(
    'PostgREST reads, writes and RPCs use the current bearer on Neon',
    () async {
      var calls = 0;
      final transport = NeonHttpClient(
        config,
        () async => 'token-$calls',
        inner: MockClient((r) async {
          expect(r.headers['authorization'], 'Bearer token-$calls');
          expect(r.headers.containsKey('apikey'), false);
          expect(r.followRedirects, false);
          expect(r.url.toString(), startsWith('$url/'));
          switch (calls++) {
            case 0:
              expect(r.url.path, endsWith('/sync_logs'));
              expect(r.url.queryParameters['user_id'], 'eq.owner');
              return http.Response('[]', 200);
            case 1:
              expect(r.method, 'PATCH');
              expect(jsonDecode(r.body), {'name': 'updated'});
              return http.Response('', 204);
            default:
              expect(
                r.url.path,
                endsWith('/rpc/batch_update_holding_market_data'),
              );
              expect(jsonDecode(r.body), {'p_portfolio_id': 'a'});
              return http.Response('{}', 200);
          }
        }),
      );
      final rest = PostgrestClient(
        url,
        httpClient: transport,
        headers: {'apikey': 'must-not-leak'},
        retryEnabled: false,
      );
      addTearDown(rest.dispose);
      await rest.from('sync_logs').select().eq('user_id', 'owner');
      await rest.from('accounts').update({'name': 'updated'}).eq('id', 'a');
      await rest.rpc(
        'batch_update_holding_market_data',
        params: {'p_portfolio_id': 'a'},
      );
      expect(calls, 3);
    },
  );
  test(
    'rejects invalid session and foreign destinations before sending',
    () async {
      final client = NeonHttpClient(
        config,
        () async => '',
        inner: MockClient((_) async => fail('sent request')),
      );
      await expectLater(
        client.get(Uri.parse('$url/accounts')),
        throwsStateError,
      );
      await expectLater(
        client.get(Uri.parse('https://example.com/rest/v1/accounts')),
        throwsStateError,
      );
    },
  );
  test('slow token cannot cause a late write after timeout', () async {
    final token = Completer<String>();
    var calls = 0;
    final client = NeonHttpClient(
      config,
      () => token.future,
      deadline: const Duration(milliseconds: 10),
      inner: MockClient((_) async {
        calls++;
        return http.Response('', 200);
      }),
    );
    await expectLater(
      client.post(Uri.parse('$url/accounts')),
      throwsA(isA<TimeoutException>()),
    );
    token.complete('late');
    await Future<void>.delayed(Duration.zero);
    expect(calls, 0);
  });
  test('response body timeout aborts the underlying request', () async {
    final body = StreamController<List<int>>();
    final aborted = Completer<void>();
    final client = NeonHttpClient(
      config,
      () async => 'user',
      deadline: const Duration(milliseconds: 20),
      inner: MockClient.streaming((request, stream) async {
        (request as http.AbortableRequest).abortTrigger!.then((_) {
          aborted.complete();
        });
        return http.StreamedResponse(body.stream, 200);
      }),
    );
    await expectLater(
      client.get(Uri.parse('$url/accounts')),
      throwsA(isA<TimeoutException>()),
    );
    await aborted.future.timeout(const Duration(seconds: 1));
    await body.close();
  });
  test('only safe reads retry once on transient failures', () async {
    for (final method in ['GET', 'HEAD', 'POST', 'PATCH', 'PUT', 'DELETE']) {
      for (final status in [401, 502, 503, 504, 0]) {
        var calls = 0;
        final client = NeonHttpClient(
          config,
          () async => 'token',
          inner: MockClient((_) async {
            calls++;
            if (status == 0) throw http.ClientException('offline');
            return http.Response('', status);
          }),
        );
        addTearDown(client.close);
        final result = client.send(
          http.Request(method, Uri.parse('$url/accounts')),
        );
        if (status == 0) {
          await expectLater(result, throwsA(isA<http.ClientException>()));
        } else {
          expect((await result).statusCode, status);
        }
        expect(
          calls,
          {'GET', 'HEAD'}.contains(method) && status != 401 ? 2 : 1,
        );
      }
    }
  });

  test('stalled first read is aborted before retry', () async {
    var calls = 0;
    var aborted = false;
    final client = NeonHttpClient(
      config,
      () async => 'token',
      readAttemptTimeout: const Duration(milliseconds: 20),
      inner: MockClient.streaming((request, _) async {
        if (++calls == 1) {
          await (request as http.AbortableRequest).abortTrigger;
          aborted = true;
        }
        return http.StreamedResponse(const Stream.empty(), 200);
      }),
    );
    addTearDown(client.close);
    expect((await client.get(Uri.parse('$url/accounts'))).statusCode, 200);
    expect(calls, 2);
    expect(aborted, isTrue);
  });
}
