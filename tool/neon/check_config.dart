import 'dart:convert';
import 'dart:io';

import 'package:money_vibe/config/neon_config.dart';

void validateBuildConfig(String source, String environment) {
  const publicKeys = {
    'APP_ENV',
    'DATABASE_BACKEND',
    'NEON_DATA_API_URL',
    'NEON_AUTH_BASE_URL',
    'NEON_FUNCTION_URL',
    'NEON_GOOGLE_ENABLED',
    'GOOGLE_WEB_CLIENT_ID',
    'GOOGLE_IOS_CLIENT_ID',
    'PRIVACY_POLICY_URL',
  };
  final config = jsonDecode(source);
  if (config is! Map<String, dynamic> ||
      config.keys.any((key) => !publicKeys.contains(key)) ||
      config.entries.any(
        (entry) => entry.key == 'NEON_GOOGLE_ENABLED'
            ? !{true, false, 'true', 'false'}.contains(entry.value)
            : entry.value is! String,
      )) {
    throw const FormatException('Expected public Neon build parameters only');
  }
  if (!{'dev', 'prod'}.contains(environment) ||
      config['APP_ENV'] != environment ||
      !{'neon', 'neondb'}.contains(config['DATABASE_BACKEND'] ?? 'neon')) {
    throw const FormatException('Unexpected environment or provider');
  }
  final neon = NeonConfig.standalone(
    config['NEON_DATA_API_URL'].toString(),
    config['NEON_AUTH_BASE_URL'].toString(),
    (config['NEON_FUNCTION_URL'] ?? '').toString(),
  );
  if (neon.endpoint.host.startsWith('ep-example.')) {
    throw const FormatException('Replace example endpoints');
  }
}

void main(List<String> args) {
  if (args.length != 2) {
    stderr.writeln('Usage: dart tool/neon/check_config.dart FILE dev|prod');
    exitCode = 64;
    return;
  }
  try {
    validateBuildConfig(File(args.first).readAsStringSync(), args.last);
  } on Exception {
    // JSON parse errors can include configuration values.
    stderr.writeln(
      'Check ${args.first} against the public ${args.last} Neon template.',
    );
    exitCode = 1;
  }
}
