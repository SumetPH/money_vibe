import 'neon_config.dart';

enum AppEnvironment {
  dev,
  prod;

  static AppEnvironment fromName(String value) {
    switch (value.trim().toLowerCase()) {
      case 'dev':
      case 'development':
        return AppEnvironment.dev;
      case 'prod':
      case 'production':
        return AppEnvironment.prod;
      default:
        throw const AppConfigException(
          'APP_ENV must be either "dev" or "prod".',
        );
    }
  }
}

class AppConfigException implements Exception {
  final String message;

  const AppConfigException(this.message);

  @override
  String toString() => message;
}

class AppConfig {
  static const googleWebClientId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
  );
  static const googleIosClientId = String.fromEnvironment(
    'GOOGLE_IOS_CLIENT_ID',
  );

  /// build สำหรับ App Store / Play Store (`--dart-define=DISTRIBUTION=store`)
  /// ใช้ซ่อนฟีเจอร์ที่ใช้เฉพาะ build ส่วนตัว/sideload
  static const bool isStoreBuild =
      String.fromEnvironment('DISTRIBUTION') == 'store';

  // Feature toggles ต่อ build — แก้ที่นี่ที่เดียวเมื่อต้องการเปิด/ปิดแยกกัน

  /// ดึงราคาหุ้นจาก Yahoo (unofficial API) และให้ผู้ใช้สลับกลับจาก Finnhub ได้
  static const bool canUseYahooPrices = !isStoreBuild;

  /// ปิดการเตือนติดตั้งใหม่ทุกแพลตฟอร์ม รวมถึง build ที่ sideload
  static const bool showReinstallReminder = false;

  /// ฟีเจอร์หุ้นทั้งหมด: บันทึกการลงทุน, บัญชีพอร์ตหุ้น, ตั้งค่าราคาหุ้น/Finnhub
  static const bool showStockFeatures = !isStoreBuild;

  /// URL หน้า Privacy Policy (`--dart-define=PRIVACY_POLICY_URL=...`)
  static const String privacyPolicyUrl = String.fromEnvironment(
    'PRIVACY_POLICY_URL',
  );

  /// แสดงลิงก์ Privacy Policy ในหน้าตั้งค่า เมื่อกำหนด URL ไว้
  static const bool showPrivacyPolicy = privacyPolicyUrl != '';

  static const String _environment = String.fromEnvironment(
    'APP_ENV',
    defaultValue: 'dev',
  );
  static const googleEnabled = bool.fromEnvironment('NEON_GOOGLE_ENABLED');
  final NeonConfig neon;
  final AppEnvironment environment;
  const AppConfig._(this.environment, this.neon);

  static AppConfig fromEnvironment() {
    try {
      return AppConfig._(
        AppEnvironment.fromName(_environment),
        NeonConfig.standalone(
          const String.fromEnvironment('NEON_DATA_API_URL'),
          const String.fromEnvironment('NEON_AUTH_BASE_URL'),
          const String.fromEnvironment('NEON_FUNCTION_URL'),
        ),
      );
    } on FormatException catch (e) {
      throw AppConfigException(e.message);
    }
  }

  String get environmentName => environment.name;
}
