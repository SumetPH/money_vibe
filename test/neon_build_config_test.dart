import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import '../tool/neon/check_config.dart';

void main() {
  const dev = {
    'APP_ENV': 'dev',
    'NEON_DATA_API_URL':
        'https://ep-test.apirest.region.aws.neon.tech/db/rest/v1',
    'NEON_AUTH_BASE_URL':
        'https://ep-test.neonauth.region.aws.neon.tech/db/auth',
  };

  test('personal builds need only matching endpoints and environment', () {
    for (final env in ['dev', 'prod']) {
      validateBuildConfig(jsonEncode({...dev, 'APP_ENV': env}), env);
      validateBuildConfig(
        jsonEncode({...dev, 'APP_ENV': env, 'DATABASE_BACKEND': 'neondb'}),
        env,
      );
    }
  });

  test('invalid, private and mismatched config fails before packaging', () {
    for (final source in [
      '',
      '[]',
      '{}',
      '{',
      jsonEncode({...dev, 'APP_ENV': 'prod'}),
      jsonEncode({...dev, 'DATABASE_BACKEND': 'legacy'}),
      jsonEncode({...dev, 'DATABASE_URL': 'private'}),
      jsonEncode({...dev, 'NEON_AUTH_BASE_URL': ''}),
      jsonEncode(dev).replaceFirst('ep-test.', 'ep-other.'),
      jsonEncode(dev).replaceAll('ep-test.', 'ep-example.'),
    ]) {
      expect(() => validateBuildConfig(source, 'dev'), throwsFormatException);
    }
  });
}
