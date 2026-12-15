import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Remove only the retired v1 financial snapshots. Never delay Neon loading.
Future<void> clearLegacySnapshots({
  Future<Directory> Function()? supportDirectory,
}) async {
  try {
    final base = await (supportDirectory ?? getApplicationSupportDirectory)();
    final root = p.join(base.path, 'startup_cache');
    if (await FileSystemEntity.type(root, followLinks: false) !=
        FileSystemEntityType.directory) {
      return;
    }
    final legacy = Directory(p.join(root, 'v1'));
    if (await legacy.exists()) await legacy.delete(recursive: true);
  } catch (_) {
    // Storage may be unavailable. Retry on the next launch.
  }
}
