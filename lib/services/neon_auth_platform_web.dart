import 'package:http/browser_client.dart';
import 'package:web/web.dart' as web;

// Only the auth origin gets credentialed fetches. The browser owns the HttpOnly cookie.
BrowserClient authClient() => BrowserClient()..withCredentials = true;
Future<String?> readCookie(String key) async => null;
Future<void> writeCookie(String key, String? cookie) async {}
void removeVerifier() {
  final url = Uri.base;
  final params = Map.of(url.queryParameters)
    ..remove('neon_auth_session_verifier');
  web.window.history.replaceState(
    null,
    '',
    url.replace(queryParameters: params).toString(),
  );
}
