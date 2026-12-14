import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

http.Client authClient() => http.Client();
Future<String?> readCookie(String key) =>
    const FlutterSecureStorage().read(key: key);
Future<void> writeCookie(String key, String? cookie) =>
    const FlutterSecureStorage().write(key: key, value: cookie);
void removeVerifier() {}
