import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:google_sign_in_web/web_only.dart' as google_web;
import '../../config/app_config.dart';
import '../../widgets/app_modal_bottom_sheet.dart';

Future<String?> pickGoogleLinkToken(BuildContext context) =>
    showAppModalBottomSheet<String>(
      context: context,
      builder: (_) => const SettingsGoogleLinkSheet(),
    );

class SettingsGoogleLinkSheet extends StatefulWidget {
  const SettingsGoogleLinkSheet({super.key});

  @override
  State<SettingsGoogleLinkSheet> createState() =>
      _SettingsGoogleLinkSheetState();
}

class _SettingsGoogleLinkSheetState extends State<SettingsGoogleLinkSheet> {
  static final _ready = GoogleSignIn.instance.initialize(
    clientId: AppConfig.googleWebClientId,
  );
  late final StreamSubscription<GoogleSignInAuthenticationEvent> _events;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _events = GoogleSignIn.instance.authenticationEvents.listen(
      (event) {
        if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
        if (event is GoogleSignInAuthenticationEventSignIn) {
          final token = event.user.authentication.idToken;
          if (token == null || token.isEmpty) {
            setState(() => _failed = true);
            return;
          }
          Navigator.pop(context, token);
        }
      },
      onError: (Object _) {
        if (mounted) setState(() => _failed = true);
      },
    );
  }

  @override
  void dispose() {
    _events.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const AppModalBottomSheetHeader(title: 'เชื่อม Google'),
          const Text('เลือกบัญชี Google ที่ใช้อีเมลเดียวกับ Money Vibe'),
          Padding(
            padding: const EdgeInsets.all(16),
            child: FutureBuilder<void>(
              future: _ready,
              builder: (_, snapshot) {
                if (_failed || snapshot.hasError) {
                  return const Text(
                    'ยืนยันบัญชี Google ไม่สำเร็จ กรุณาปิดแล้วลองใหม่',
                  );
                }
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Text('กำลังโหลด Google…');
                }
                return SizedBox(
                  width: 260,
                  height: 44,
                  child: google_web.renderButton(),
                );
              },
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('ยกเลิก'),
          ),
        ],
      ),
    ),
  );
}
