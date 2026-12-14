/// Only a public Data API endpoint belongs in the Flutter binary.
class NeonConfig {
  final Uri endpoint;
  const NeonConfig._(this.endpoint);

  static NeonConfig? parse(String backend, String url) {
    if (backend == 'supabase' && url.isEmpty) return null;
    final uri = Uri.tryParse(url);
    if (backend != 'neon' ||
        uri == null ||
        uri.scheme != 'https' ||
        !RegExp(
          r'^[a-z0-9-]+\.apirest\.[a-z0-9.-]+\.neon\.tech$',
        ).hasMatch(uri.host) ||
        uri.userInfo.isNotEmpty ||
        uri.port != 443 ||
        uri.hasQuery ||
        uri.hasFragment ||
        !RegExp(r'^/(?:[A-Za-z0-9_-]+/)?rest/v1/?$').hasMatch(uri.path)) {
      throw const FormatException(
        'Check DATABASE_BACKEND and NEON_DATA_API_URL',
      );
    }
    return NeonConfig._(
      uri.replace(path: uri.path.replaceFirst(RegExp(r'/$'), '')),
    );
  }

  String get namespace =>
      'neon_${endpoint.host}_${endpoint.pathSegments.join('_')}';
}
