import 'dart:convert';
import 'dart:io';

/// Compare the values Flutter and Xcode will actually embed for this flavor.
bool matchesIosGoogleScheme(String dartDefines, String scheme) {
  final defines = <String, String>{};
  for (final encoded in dartDefines.split(',')) {
    final define = utf8.decode(base64Decode(encoded));
    final separator = define.indexOf('=');
    if (separator > 0) {
      defines[define.substring(0, separator)] = define.substring(separator + 1);
    }
  }

  if (defines['NEON_GOOGLE_ENABLED'] != 'true') return true;
  final clientId = defines['GOOGLE_IOS_CLIENT_ID'] ?? '';
  return clientId.isNotEmpty &&
      clientId.split('.').reversed.join('.').toLowerCase() ==
          scheme.toLowerCase();
}

void main() {
  final env = Platform.environment;
  try {
    if (matchesIosGoogleScheme(
      env['DART_DEFINES'] ?? '',
      env['GOOGLE_REVERSED_CLIENT_ID'] ?? '',
    )) {
      return;
    }
    stderr.writeln(
      'error: GOOGLE_IOS_CLIENT_ID does not match the iOS URL scheme. '
      'Check the selected Neon config and ios/Flutter/GoogleAuth.xcconfig '
      'for ${env['CONFIGURATION']}. See docs/setup/GOOGLE_AUTH_SETUP.md.',
    );
  } on FormatException {
    stderr.writeln('error: Unable to decode Flutter DART_DEFINES.');
  }
  exitCode = 1;
}
