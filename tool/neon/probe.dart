import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

const datasets = [
  'portfolio_investment_plans',
  'stock_trades',
  'portfolio_annual_reports',
  'planned_purchases',
  'fixed_cash_flow_items',
  'stock_purchases',
  'recurring_transactions',
  'budget_forecast_settings',
  'recurring_occurrences',
  'sync_logs',
  'portfolio_allocation_targets',
  'accounts',
];

Future<Map<String, Object>> probe(
  http.Client client,
  String url,
  String token, {
  Duration deadline = const Duration(seconds: 60),
}) async {
  final base = Uri.tryParse(url);
  if (base == null ||
      base.scheme != 'https' ||
      !base.host.endsWith('.neon.tech') ||
      !base.host.contains('.apirest.') ||
      base.userInfo.isNotEmpty ||
      base.port != 443 ||
      base.hasQuery ||
      base.hasFragment ||
      !RegExp(r'^/(?:[A-Za-z0-9_-]+/)?rest/v1/?$').hasMatch(base.path) ||
      token.trim().isEmpty) {
    throw const FormatException(
      'Expected Neon Data API URL and a test user JWT',
    );
  }
  final batch = Stopwatch()..start();
  Future<Map<String, Object>> read(String name) async {
    final timer = Stopwatch()..start();
    final abort = Completer<void>();
    final uri = base.replace(
      path: "${base.path.replaceFirst(RegExp(r'/$'), '')}/mv_probe_$name",
      queryParameters: {'select': 'id,amount,label', 'order': 'id.asc'},
    );
    final request =
        http.AbortableRequest('GET', uri, abortTrigger: abort.future)
          ..followRedirects = false
          ..headers['Authorization'] = 'Bearer $token';
    int? status;
    Future<String> send() async {
      final response = await client.send(request);
      status = response.statusCode;
      if (status != 200) {
        await response.stream.drain<void>();
        return 'http_error';
      }
      final rows = jsonDecode(await response.stream.bytesToString());
      if (rows is! List || rows.length != 100) return 'invalid_data';
      for (var i = 0; i < rows.length; i++) {
        final row = rows[i];
        if (row is! Map ||
            row['id'] != i + 1 ||
            row['label'] != name ||
            row['amount'] != (i + 1) * 0.75) {
          return 'invalid_data';
        }
      }
      return 'ok';
    }

    String result;
    try {
      result = await send().timeout(
        deadline,
        onTimeout: () {
          abort.complete();
          return 'timeout';
        },
      );
    } on FormatException {
      result = 'invalid_data';
    } on Exception {
      result = 'network_error';
    }
    return {
      'dataset': name,
      'ms': timer.elapsedMilliseconds,
      'status': ?status,
      'result': result,
    };
  }

  final reads = await Future.wait(datasets.map(read));
  return {
    'wall_ms': batch.elapsedMilliseconds,
    'ok': reads.every((r) => r['result'] == 'ok'),
    'reads': reads,
  };
}

Future<void> main() async {
  final client = http.Client();
  try {
    final report = await probe(
      client,
      Platform.environment['NEON_DATA_API_URL'] ?? '',
      Platform.environment['NEON_TEST_JWT'] ?? '',
    );
    stdout.writeln(jsonEncode(report));
    if (report['ok'] != true) exitCode = 1;
  } on FormatException catch (e) {
    stderr.writeln(e.message);
    exitCode = 64;
  } finally {
    client.close();
  }
}
