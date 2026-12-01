/// Interface สำหรับอ่าน/เขียนไฟล์ cache ตอนเปิดแอปแยกตามแพลตฟอร์ม
abstract class StartupCacheStorage {
  Future<String?> readText(String userId, String fileName);

  Future<void> writeText(String userId, String fileName, String content);

  Future<void> deleteFile(String userId, String fileName);

  Future<void> clearUser(String userId);
}
