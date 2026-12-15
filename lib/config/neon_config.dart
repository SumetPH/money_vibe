/// Only a public Data API endpoint belongs in the Flutter binary.
class NeonConfig {
  final Uri endpoint;
  final Uri auth;
  final Uri? function;
  const NeonConfig._(this.endpoint, this.auth, this.function);

  static NeonConfig standalone(
    String dataUrl,
    String authUrl,
    String functionUrl,
  ) {
    Uri validate(String value, String service, RegExp path, String key) {
      final u = Uri.tryParse(value);
      if (u == null ||
          u.scheme != 'https' ||
          u.userInfo.isNotEmpty ||
          u.port != 443 ||
          u.hasQuery ||
          u.hasFragment ||
          !u.host.endsWith('.neon.tech') ||
          !u.host.contains('.$service.') ||
          !path.hasMatch(u.path)) {
        throw FormatException('ตรวจสอบ $key ใน config/neon.json');
      }
      return u.replace(path: u.path.replaceFirst(RegExp(r'/$'), ''));
    }

    final data = validate(
      dataUrl,
      'apirest',
      RegExp(r'^/(?:[A-Za-z0-9_-]+/)?rest/v1/?$'),
      'NEON_DATA_API_URL',
    );
    final auth = validate(
      authUrl,
      'neonauth',
      RegExp(r'^/(?:[A-Za-z0-9_-]+/)?auth/?$'),
      'NEON_AUTH_BASE_URL',
    );
    if (data.host.replaceFirst('.apirest.', '.neonauth.') != auth.host ||
        data.path.replaceFirst(RegExp(r'/rest/v1$'), '') !=
            auth.path.replaceFirst(RegExp(r'/auth$'), '')) {
      throw const FormatException(
        'Neon Auth และ Data API ต้องอยู่ในฐานเดียวกัน',
      );
    }
    final function = functionUrl.isEmpty
        ? null
        : validate(
            functionUrl,
            'compute',
            RegExp(r'^/?$'),
            'NEON_FUNCTION_URL',
          );
    return NeonConfig._(data, auth, function);
  }

  bool allowsGoogleRedirect(Uri url) {
    if (url.scheme != 'https' || url.userInfo.isNotEmpty || url.port != 443) {
      return false;
    }
    if (url.host == 'accounts.google.com') return true;
    // Managed Better Auth may start OAuth on this branch before redirecting to Google.
    return url.origin == auth.origin &&
        url.path == '${auth.path}/sign-in/social/init' &&
        (url.queryParameters['token']?.isNotEmpty ?? false);
  }

  String get namespace =>
      'standalone_${endpoint.host}_${endpoint.pathSegments.join('_')}';
}
