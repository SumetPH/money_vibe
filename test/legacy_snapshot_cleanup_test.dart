import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_vibe/services/legacy_snapshot_cleanup_io.dart';

void main() {
  test('cleanup removes only v1 financial snapshots and can repeat', () async {
    final base = await Directory.systemTemp.createTemp('money_vibe_test');
    addTearDown(() => base.delete(recursive: true));
    final old = File('${base.path}/startup_cache/v1/user/transactions.json');
    final other = File('${base.path}/startup_cache/v2/other');
    await old.create(recursive: true);
    await other.create(recursive: true);
    for (var i = 0; i < 2; i++) {
      await clearLegacySnapshots(supportDirectory: () async => base);
    }
    expect(await old.exists(), isFalse);
    expect(await other.exists(), isTrue);
  });

  test('storage failures do not interrupt startup', () async {
    await clearLegacySnapshots(
      supportDirectory: () async => throw FileSystemException(),
    );
  });
}
