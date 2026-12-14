import 'dart:typed_data';
import 'database_manager.dart';
import 'neon_functions.dart';

class StockLogoStorageService {
  static const bucketName = 'stock-logos';
  final _session = DatabaseManager().session;
  final Uri? _endpoint;
  StockLogoStorageService({Uri? endpoint})
    : _endpoint = endpoint ?? DatabaseManager().config?.neon.function;
  bool get isAuthenticated => _session?.userId != null;
  bool isStoredLogoUrl(String url) =>
      _endpoint != null &&
      url.startsWith('${_endpoint.origin}/image/$bucketName/');

  Future<String?> uploadLogoBytes({
    required String ticker,
    required Uint8List bytes,
    required String extension,
    required String contentType,
  }) async {
    if (!isAuthenticated || ticker.trim().isEmpty) return null;
    return NeonFunctions(_session!).upload(bucketName, bytes, contentType);
  }

  Future<String?> mirrorLogo({
    required String ticker,
    required String sourceUrl,
  }) async {
    if (!isAuthenticated || sourceUrl.isEmpty || _endpoint == null) return null;
    try {
      final result = await NeonFunctions(
        _session!,
      ).invoke('mirror', {'sourceUrl': sourceUrl});
      return result['publicUrl'] as String?;
    } catch (_) {
      return null;
    }
  }
}
