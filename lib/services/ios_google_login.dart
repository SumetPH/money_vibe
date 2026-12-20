import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import 'neon_session.dart';

const _browser = MethodChannel('money_vibe/google_login');

Future<void> signInOnIos(
  NeonSession session, {
  Duration timeout = const Duration(minutes: 3),
}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final callback = Uri.http(
    '127.0.0.1:${server.port}',
    '/auth/${const Uuid().v4()}',
  );
  try {
    await session.signInWithGoogleRedirect(callback, (url) async {
      final received = Completer<Uri>();
      server.listen(
        (request) {
          final valid =
              request.method == 'GET' &&
              request.headers.value(HttpHeaders.hostHeader) ==
                  callback.authority &&
              request.uri.path == callback.path &&
              !received.isCompleted;
          request.response
            ..statusCode = valid ? HttpStatus.noContent : HttpStatus.notFound
            ..headers.set(HttpHeaders.cacheControlHeader, 'no-store')
            ..persistentConnection = false;
          request.response.close().ignore();
          if (valid) received.complete(request.uri);
        },
        onError: (Object error) {
          if (!received.isCompleted) received.completeError(error);
        },
      );
      try {
        final reply =
            await Future.any([
              received.future,
              _browser
                  .invokeMethod<void>('open', url.toString())
                  .then<Uri>(
                    (_) => throw const NeonAuthError('GOOGLE_CANCELLED'),
                  ),
            ]).timeout(
              timeout,
              onTimeout: () => throw const NeonAuthError('GOOGLE_TIMEOUT'),
            );
        final params = reply.queryParameters;
        if (params.containsKey('error')) {
          throw NeonAuthError(switch (params['error']) {
            'account_not_linked' => 'ACCOUNT_NOT_LINKED',
            'access_denied' => 'GOOGLE_CANCELLED',
            _ => 'GOOGLE_REDIRECT',
          });
        }
        final values = reply.queryParametersAll[NeonSession.verifierKey];
        if (values == null ||
            values.length != 1 ||
            values.single.trim().isEmpty) {
          throw const NeonAuthError('GOOGLE_VERIFIER');
        }
        return values.single;
      } on PlatformException {
        throw const NeonAuthError('GOOGLE_BROWSER');
      } finally {
        await _browser.invokeMethod<void>('close');
      }
    });
  } finally {
    await server.close(force: true);
  }
}
