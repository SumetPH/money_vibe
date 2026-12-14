import 'dart:typed_data';
import 'database_manager.dart';
import 'neon_functions.dart';

class AccountIconStorageService {
  static const bucketName = 'account-icons';
  final _session = DatabaseManager().session;
  bool get isAuthenticated => _session?.userId != null;
  bool isStoredIconUrl(String url) {
    final base = _session?.config.function;
    return base != null && url.startsWith('${base.origin}/image/$bucketName/');
  }

  Future<String?> uploadAccountIcon({
    required String accountId,
    required Uint8List bytes,
    required String extension,
    required String contentType,
  }) async {
    final session = _session;
    if (session == null || !isAuthenticated) return null;
    return NeonFunctions(session).upload(bucketName, bytes, contentType);
  }

  Future<bool> deleteAccountIcon(String url) async {
    if (!isAuthenticated || !isStoredIconUrl(url)) return false;
    try {
      await NeonFunctions(_session!).invoke('remove', {
        'key': Uri.parse(url).path.substring('/image/'.length),
      });
      return true;
    } catch (_) {
      return false;
    }
  }
}
