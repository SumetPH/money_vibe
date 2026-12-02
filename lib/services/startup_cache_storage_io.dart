import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'startup_cache_storage.dart';

typedef DirectoryProvider = Future<Directory> Function();

/// Storage สำหรับแพลตฟอร์ม IO โดยเก็บเป็น JSON ราย user ใต้ Application Support
class StartupCacheStorageIo implements StartupCacheStorage {
  final DirectoryProvider _directoryProvider;

  StartupCacheStorageIo({DirectoryProvider? directoryProvider})
    : _directoryProvider = directoryProvider ?? getApplicationSupportDirectory;

  String _sanitizeSegment(String value) =>
      value.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');

  Future<Directory> _userDir(String userId) async {
    final baseDir = await _directoryProvider();
    return Directory(
      p.join(baseDir.path, 'startup_cache', 'v1', _sanitizeSegment(userId)),
    );
  }

  Future<File> _targetFile(String userId, String fileName) async {
    final dir = await _userDir(userId);
    return File(p.join(dir.path, _sanitizeSegment(fileName)));
  }

  @override
  Future<String?> readText(String userId, String fileName) async {
    final file = await _targetFile(userId, fileName);
    if (!await file.exists()) return null;
    return file.readAsString();
  }

  @override
  Future<void> writeText(String userId, String fileName, String content) async {
    final file = await _targetFile(userId, fileName);
    await file.parent.create(recursive: true);
    // เขียนลงไฟล์ชั่วคราวก่อน rename เพื่อกันไฟล์ขาดครึ่งหากแอปถูก OS ปิดกลางทาง
    final tempFile = File('${file.path}.tmp');
    await tempFile.writeAsString(content, flush: true);
    await tempFile.rename(file.path);
  }

  @override
  Future<void> deleteFile(String userId, String fileName) async {
    final file = await _targetFile(userId, fileName);
    if (await file.exists()) {
      await file.delete();
    }
    final tempFile = File('${file.path}.tmp');
    if (await tempFile.exists()) {
      await tempFile.delete();
    }
  }

  @override
  Future<void> clearUser(String userId) async {
    final dir = await _userDir(userId);
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  }
}

StartupCacheStorage createStartupCacheStorage() => StartupCacheStorageIo();
