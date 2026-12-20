import 'dart:async';

import 'package:flutter/foundation.dart';
import '../config/app_config.dart';
import '../services/database_manager.dart';
import '../services/google_auth_service.dart';
import '../services/ios_google_login_stub.dart'
    if (dart.library.io) '../services/ios_google_login.dart';
import '../services/neon_session.dart';
import '../services/neon_functions.dart';
import '../utils/web_redirect.dart';

class AuthProvider extends ChangeNotifier {
  static final _instance = AuthProvider._();
  factory AuthProvider() => _instance;
  AuthProvider._();
  @visibleForTesting
  AuthProvider.forTesting(NeonSession session) : _session = session;

  NeonSession? _session;
  NeonSession get _auth =>
      _session ?? (throw const NeonAuthError('NO_SESSION'));
  final _google = GoogleAuthService();
  bool get isGoogleAvailable => AppConfig.googleEnabled && _google.isAvailable;
  bool hasPassword = false;
  bool signInMethodsReady = false;
  bool isLoadingSignInMethods = false;

  bool returnToSettings = false;
  bool _linked = false;
  bool get hasGoogle => _linked;
  String? get avatarUrl => _linked ? _session?.avatar : null;
  bool get canUnlinkGoogle => _linked && hasPassword;
  bool isLoading = false;
  bool isUpdatingUsername = false;
  bool isSendingResetCode = false;
  bool isDeletingAccount = false;
  String? error;
  bool isInitialized = false;
  String? emailNeedingConfirmation;
  bool get isLoggedIn => userId != null;
  String? get userId => _session?.userId;
  String? get userEmail => _session?.email;
  String? get username => _session?.name;

  Future<void> init({Uri? callbackUri}) async {
    _session ??= DatabaseManager().session;
    _auth.onExpired = _signedOut;
    try {
      await _auth.restore(callback: callbackUri);
      if (isLoggedIn) unawaited(reloadSignInMethods());
    } catch (e) {
      error = _message(e);
    } finally {
      isInitialized = true;
      notifyListeners();
    }
  }

  void _signedOut() {
    _linked = false;
    hasPassword = false;
    signInMethodsReady = false;
    isLoadingSignInMethods = false;
    notifyListeners();
  }

  void clearError() {
    error = null;
    emailNeedingConfirmation = null;
    notifyListeners();
  }

  String _message(Object e) {
    if (e is TimeoutException) return 'Neon ตอบช้า กรุณาลองใหม่';
    if (e is NeonAuthError) {
      return switch (e.code) {
        'INVALID_EMAIL_OR_PASSWORD' ||
        'INVALID_PASSWORD' => 'อีเมลหรือรหัสผ่านไม่ถูกต้อง',
        'USER_ALREADY_EXISTS' ||
        'USER_ALREADY_EXISTS_USE_ANOTHER_EMAIL' => 'อีเมลนี้ถูกใช้แล้ว',
        'PASSWORD_TOO_SHORT' => 'รหัสผ่านต้องมีอย่างน้อย 8 ตัวอักษร',
        'EMAIL_NOT_VERIFIED' => 'กรุณายืนยันอีเมลก่อนเข้าสู่ระบบ',
        'INVALID_OTP' || 'OTP_EXPIRED' => 'รหัสไม่ถูกต้องหรือหมดอายุ',
        'NO_SESSION' || 'INVALID_TOKEN' => 'กรุณาเข้าสู่ระบบใหม่',
        'COOKIE' =>
          'ไม่พบเซสชัน กรุณาตรวจสอบการอนุญาตคุกกี้แล้วเข้าสู่ระบบใหม่',
        'DELETE_PENDING' => 'ตรวจอีเมลเพื่อยืนยันการลบบัญชี',
        'ACCOUNT_NOT_LINKED' =>
          'กรุณาเข้าสู่ระบบด้วยอีเมลเดิม แล้วเชื่อม Google ในตั้งค่า > ช่องทางเข้าสู่ระบบ',
        'INVALID_ORIGIN' || 'INVALID_CALLBACKURL' || 'MISSING_ORIGIN' =>
          'Neon ไม่อนุญาตที่อยู่รับผลการเข้าสู่ระบบ กรุณาตรวจสอบ Trusted Domains',
        'GOOGLE_CANCELLED' => 'ยกเลิกการเข้าสู่ระบบด้วย Google แล้ว',
        'GOOGLE_TIMEOUT' => 'หมดเวลาเข้าสู่ระบบด้วย Google กรุณาลองใหม่',
        'GOOGLE_BROWSER' => 'เปิดหน้าลงชื่อเข้าใช้ Google ไม่สำเร็จ',
        'GOOGLE_REDIRECT' || 'GOOGLE_VERIFIER' =>
          'ยืนยันการเข้าสู่ระบบด้วย Google ไม่สำเร็จ กรุณาลองใหม่',
        'GOOGLE_LINK_UNCONFIRMED' =>
          'ยังยืนยันการเชื่อม Google ไม่ได้ กรุณาตรวจสอบช่องทางเข้าสู่ระบบอีกครั้ง',
        'GOOGLE_LINK_FAILED' =>
          'เชื่อม Google ไม่สำเร็จ กรุณาเลือกบัญชีที่ใช้อีเมลเดียวกัน',
        _ => 'ดำเนินการไม่สำเร็จ กรุณาตรวจสอบการตั้งค่า Neon Auth',
      };
    }
    return 'ติดต่อ Neon ไม่สำเร็จ กรุณาลองใหม่';
  }

  Future<bool> _perform(Future<void> Function() action, {String? email}) async {
    if (isLoading) return false;
    isLoading = true;
    clearError();
    try {
      await action();
      return true;
    } catch (e) {
      if (e is NeonAuthError && e.code == 'EMAIL_NOT_VERIFIED') {
        emailNeedingConfirmation = email;
      }
      error = _message(e);
      return false;
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<void> _establish() async {
    if (!await _auth.loadUser()) throw const NeonAuthError('COOKIE');
    emailNeedingConfirmation = null;
    unawaited(reloadSignInMethods());
  }

  Future<bool> signUp({
    required String email,
    required String password,
    required String username,
  }) => _perform(() async {
    final data = await _auth.call('sign-up/email', {
      'email': email,
      'password': password,
      'name': username,
    });
    if (data is Map && data['token'] == null) {
      emailNeedingConfirmation = email;
      return;
    }
    await _establish();
  }, email: email);

  Future<bool> signIn({required String email, required String password}) =>
      _perform(() async {
        await _auth.call('sign-in/email', {
          'email': email,
          'password': password,
        });
        await _establish();
      }, email: email);

  Future<void> reloadSignInMethods() async {
    final id = userId;
    if (id == null) return;
    isLoadingSignInMethods = true;
    notifyListeners();
    try {
      final methods = await _auth.call('list-accounts');
      if (id != userId || methods is! List) return;
      final names = methods.whereType<Map>().map((m) => m['providerId']);
      hasPassword = names.contains('credential');
      _linked = names.contains('google');
      signInMethodsReady = true;
    } catch (_) {
      if (id == userId) signInMethodsReady = false;
    } finally {
      if (id == userId) {
        isLoadingSignInMethods = false;
        notifyListeners();
      }
    }
  }

  Future<bool> _social(bool linking) => _perform(() async {
    if (!isGoogleAvailable) throw const NeonAuthError('GOOGLE_DISABLED');
    if (!linking && !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      await signInOnIos(_auth);
      emailNeedingConfirmation = null;
      unawaited(reloadSignInMethods());
      return;
    }
    final body = <String, Object?>{
      'provider': 'google',
      'disableRedirect': true,
    };
    if (kIsWeb) {
      if (linking) throw const NeonAuthError('GOOGLE_LINK_FAILED');
      body['callbackURL'] = Uri.base.origin;
    } else {
      final google = await _google.authenticate();
      body['idToken'] = {
        'token': google.idToken,
        'accessToken': google.accessToken,
      };
    }
    final result = await _auth.call(
      linking ? 'link-social' : 'sign-in/social',
      body,
    );
    if (kIsWeb) {
      final url = result is Map
          ? Uri.tryParse(result['url'] as String? ?? '')
          : null;
      if (url == null || !_auth.config.allowsGoogleRedirect(url)) {
        throw const NeonAuthError('GOOGLE_REDIRECT');
      }
      redirectWebTo(url.toString());
    } else {
      await _establish();
    }
  });
  Future<bool> signInWithGoogle() => _social(false);
  Future<bool> linkGoogle() => _social(true);
  Future<bool> linkGoogleWeb(String owner, String idToken) =>
      _perform(() async {
        if (owner != userId || owner.isEmpty || idToken.trim().isEmpty) {
          throw const NeonAuthError('GOOGLE_LINK_FAILED');
        }
        // Another tab may have replaced the browser session during the picker.
        final current = await _auth.call('get-session');
        if (current is! Map ||
            current['user'] is! Map ||
            (current['user'] as Map)['id'] != owner ||
            current['session'] == null ||
            userId != owner) {
          throw const NeonAuthError('NO_SESSION');
        }
        try {
          await _auth.call('link-social', {
            'provider': 'google',
            'idToken': {'token': idToken},
            'disableRedirect': true,
          });
        } on NeonAuthError {
          throw const NeonAuthError('GOOGLE_LINK_FAILED');
        }
        await reloadSignInMethods();
        if (owner != userId || !signInMethodsReady || !hasGoogle) {
          throw const NeonAuthError('GOOGLE_LINK_UNCONFIRMED');
        }
      });
  Future<bool> unlinkGoogle() => _perform(() async {
    if (!canUnlinkGoogle) throw const NeonAuthError('REQUIRE_PASSWORD');
    await _auth.call('unlink-account', {'providerId': 'google'});
    await _establish();
  });

  Future<void> signOut() async {
    await _perform(() async {
      try {
        await _auth.signOut();
      } finally {
        _signedOut();
        if (isGoogleAvailable) await _google.signOut();
      }
    });
  }

  Future<bool> verifySignUpCode(String email, String code) => _perform(
    () async {
      await _auth.call('email-otp/verify-email', {'email': email, 'otp': code});
      await _establish();
    },
  );

  Future<bool> resendSignUpCode(String email) => _perform(() async {
    await _auth.call('email-otp/send-verification-otp', {
      'email': email,
      'type': 'email-verification',
    });
  });

  Future<bool> resetPassword(String email) async {
    isSendingResetCode = true;
    try {
      return await _perform(() async {
        await _auth.call('email-otp/request-password-reset', {'email': email});
      });
    } finally {
      isSendingResetCode = false;
      notifyListeners();
    }
  }

  Future<bool> resetPasswordWithCode({
    required String email,
    required String code,
    required String newPassword,
  }) => _perform(() async {
    final id = userId;
    await _auth.call('email-otp/reset-password', {
      'email': email,
      'otp': code,
      'password': newPassword,
    });
    if (id != null && id == userId && userEmail == email) {
      await reloadSignInMethods();
    }
  });

  Future<bool> changePassword(String currentPassword, String newPassword) =>
      _perform(() async {
        await _auth.call('change-password', {
          'currentPassword': currentPassword,
          'newPassword': newPassword,
          'revokeOtherSessions': true,
        });
        await _establish();
      });

  Future<bool> updateUsername(String name) async {
    isUpdatingUsername = true;
    try {
      return await _perform(() async {
        await _auth.call('update-user', {'name': name});
        await _establish();
      });
    } finally {
      isUpdatingUsername = false;
      notifyListeners();
    }
  }

  Future<bool> deleteAccount() async {
    isDeletingAccount = true;
    final id = userId;
    try {
      return await _perform(() async {
        if (id == null) throw const NeonAuthError('NO_SESSION');
        if (_auth.config.function != null) {
          await NeonFunctions(_auth).invoke('purge', {});
        }
        // The FK to neon_auth.user cascades only after Auth confirms deletion.
        final result = await _auth.call('delete-user', {});
        if (result is! Map ||
            result['success'] != true ||
            result['message'] == 'Verification email sent') {
          throw const NeonAuthError('DELETE_PENDING');
        }
        await _auth.clear();
        _signedOut();
      });
    } finally {
      isDeletingAccount = false;
      notifyListeners();
    }
  }
}
