import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import '../tool/neon/check_ios_google.dart';

void main() {
  String encode(List<String> defines) =>
      defines.map((value) => base64Encode(utf8.encode(value))).join(',');

  final enabled = encode([
    'NEON_GOOGLE_ENABLED=true',
    'GOOGLE_WEB_CLIENT_ID=web.apps.googleusercontent.com',
    'GOOGLE_IOS_CLIENT_ID=dev.apps.googleusercontent.com',
  ]);

  test('accepts the reversed iOS client ID for the selected flavor', () {
    expect(
      matchesIosGoogleScheme(enabled, 'com.googleusercontent.apps.dev'),
      isTrue,
    );
  });

  test('rejects a different flavor, web client or fallback scheme', () {
    for (final scheme in [
      'com.googleusercontent.apps.prod',
      'com.googleusercontent.apps.web',
      'moneyvibe-google-disabled-dev',
      '',
    ]) {
      expect(matchesIosGoogleScheme(enabled, scheme), isFalse);
    }
  });

  test('requires an iOS client ID only when Google is enabled', () {
    expect(
      matchesIosGoogleScheme(encode(['NEON_GOOGLE_ENABLED=true']), ''),
      isFalse,
    );
    expect(
      matchesIosGoogleScheme(encode(['NEON_GOOGLE_ENABLED=false']), ''),
      isTrue,
    );
    expect(matchesIosGoogleScheme('', ''), isTrue);
  });
}
