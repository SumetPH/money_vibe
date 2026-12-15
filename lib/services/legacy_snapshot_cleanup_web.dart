import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// This IndexedDB database held only financial startup snapshots.
Future<void> clearLegacySnapshots() async {
  try {
    final request = web.window.indexedDB.deleteDatabase(
      'money_vibe_startup_cache',
    );
    request.onerror = ((web.Event event) => event.preventDefault()).toJS;
  } catch (_) {
    // Browsers can block IndexedDB. Never gate startup on cleanup.
  }
}
