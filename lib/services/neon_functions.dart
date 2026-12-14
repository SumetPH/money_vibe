import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'neon_session.dart';

/// Optional extras use a single Neon Function. No privileged key is shipped.
class NeonFunctions {
  final NeonSession session;
  NeonFunctions(this.session);
  Future<Map<String, dynamic>> invoke(
    String action,
    Map<String, Object?> body,
  ) async {
    final base = session.config.function;
    if (base == null) throw StateError('ยังไม่ได้ตั้งค่า NEON_FUNCTION_URL');
    final token = await session.accessToken();
    final client = http.Client();
    try {
      final request = http.Request('POST', base.replace(path: '/$action'))
        ..followRedirects = false
        ..headers['Authorization'] = 'Bearer $token'
        ..headers['Content-Type'] = 'application/json'
        ..bodyBytes = utf8.encode(jsonEncode(body));
      final response = await client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        throw http.ClientException('Neon function failed');
      }
      return jsonDecode(utf8.decode(response.bodyBytes))
          as Map<String, dynamic>;
    } finally {
      client.close();
    }
  }

  Future<String?> upload(String bucket, Uint8List bytes, String type) async {
    if (bytes.isEmpty || bytes.length > 2 * 1024 * 1024) return null;
    try {
      final result = await invoke('upload', {
        'bucket': bucket,
        'bytes': base64Encode(bytes),
        'type': type,
      });
      return result['publicUrl'] as String?;
    } on Exception {
      return null;
    } on StateError {
      return null;
    }
  }
}
