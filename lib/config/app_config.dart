import 'dart:convert';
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
  static const String _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const String _supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
  );

  final NeonConfig? neon;
  final AppEnvironment environment;
  final String supabaseUrl;
  final String supabaseAnonKey;

  const AppConfig._({
    required this.environment,
    required this.neon,
    required this.supabaseUrl,
    required this.supabaseAnonKey,
  });

  static AppConfig fromEnvironment() {
    final NeonConfig? neon;
    try {
      neon = NeonConfig.parse(
        const String.fromEnvironment(
          'DATABASE_BACKEND',
          defaultValue: 'supabase',
        ),
        const String.fromEnvironment('NEON_DATA_API_URL'),
      );
    } on FormatException catch (e) {
      throw AppConfigException(e.message);
    }
    final environment = AppEnvironment.fromName(_environment);
    final supabaseUrl = _normalizeUrl(_supabaseUrl);
    final supabaseAnonKey = _supabaseAnonKey.trim();

    final errors = <String>[
      if (supabaseUrl == null) 'SUPABASE_URL is required.',
      if (supabaseAnonKey.isEmpty) 'SUPABASE_ANON_KEY is required.',
      if (supabaseUrl != null && Uri.tryParse(supabaseUrl)?.hasScheme != true)
        'SUPABASE_URL must be a valid URL.',
      if (environment == AppEnvironment.prod &&
          supabaseUrl != null &&
          !supabaseUrl.startsWith('https://'))
        'Production SUPABASE_URL must use HTTPS.',
      if (supabaseAnonKey.isNotEmpty &&
          !_looksLikeAllowedSupabaseAnonKey(supabaseAnonKey))
        'SUPABASE_ANON_KEY must be an anon/public key, not a service role key.',
    ];

    if (errors.isNotEmpty) {
      throw AppConfigException(errors.join(' '));
    }

    return AppConfig._(
      environment: environment,
      neon: neon,
      supabaseUrl: supabaseUrl!,
      supabaseAnonKey: supabaseAnonKey,
    );
  }

  String get environmentName => environment.name;

  static String? _normalizeUrl(String value) {
    var normalized = value.trim();
    if (normalized.isEmpty) return null;

    if (!normalized.startsWith('http://') &&
        !normalized.startsWith('https://')) {
      normalized = 'https://$normalized';
    }

    while (normalized.endsWith('/')) {
      normalized = normalized.substring(0, normalized.length - 1);
    }

    return normalized;
  }

  static bool _looksLikeAllowedSupabaseAnonKey(String value) {
    final parts = value.split('.');
    if (parts.length != 3) {
      return false;
    }

    try {
      final payload = utf8.decode(
        base64Url.decode(base64Url.normalize(parts[1])),
      );
      final claims = jsonDecode(payload);
      if (claims is! Map<String, dynamic>) return false;

      final role = claims['role'];
      return role == null || role == 'anon';
    } catch (_) {
      return false;
    }
  }
}
