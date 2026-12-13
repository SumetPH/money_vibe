import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_vibe/services/recurring_notification_service.dart';
import 'package:money_vibe/services/reinstall_reminder_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  IOSFlutterLocalNotificationsPlugin.registerWith();

  const channel = MethodChannel('dexterous.com/flutter/local_notifications');
  const timezoneChannel = MethodChannel('flutter_timezone');
  const installation = MethodChannel('money_vibe/installation');
  const firstLaunch = 'reinstall_reminder_first_launch';
  final calls = <MethodCall>[];

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    calls.clear();
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(installation, (call) async {
          calls.add(call);
          return null;
        });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          timezoneChannel,
          (call) async =>
              call.method == 'getLocalTimezone' ? 'Asia/Bangkok' : null,
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return switch (call.method) {
            'getNotificationAppLaunchDetails' => null,
            'pendingNotificationRequests' => <Map<String, Object?>>[
              {
                'id': 1,
                'title': 'รายการประจำ',
                'body': 'ครบกำหนด',
                'payload': 'recurring:one',
              },
              {
                'id': 713740101,
                'title': 'ติดตั้งใหม่',
                'body': 'ครบ 5 วัน',
                'payload': '',
              },
            ],
            'requestPermissions' => true,
            _ => null,
          };
        });
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
  });

  test(
    'rescheduling recurring items preserves the reinstall reminder',
    () async {
      await RecurringNotificationService.instance.rescheduleAllNotifications(
        recurring: const [],
        occurrences: const [],
      );

      expect(calls.where((call) => call.method == 'cancelAll'), isEmpty);
      expect(
        calls
            .where((call) => call.method == 'cancel')
            .map((call) => call.arguments),
        contains(1),
      );
      expect(
        calls
            .where((call) => call.method == 'cancel')
            .map((call) => call.arguments),
        isNot(contains(713740101)),
      );
    },
  );

  test('all platforms keep reinstall reminders disabled', () async {
    for (final platform in TargetPlatform.values) {
      debugDefaultTargetPlatformOverride = platform;
      final service = ReinstallReminderService.instance;
      await service.initialize();
      await service.setNotificationEnabled(true);
      expect(service.isSupported, isFalse);
      expect(service.notificationEnabled, isFalse);
      expect(service.state, isNull);
      expect(service.needsExpiredBadge, isFalse);
      expect(
        await RecurringNotificationService.instance.scheduleReinstallReminder(
          DateTime.now().add(const Duration(hours: 1)),
        ),
        isFalse,
      );
      expect(calls, isEmpty);
    }
  });

  test('iOS clears only the legacy reminder and badge once', () async {
    SharedPreferences.setMockInitialValues({firstLaunch: 'invalid'});
    final service = ReinstallReminderService.instance;
    await service.initialize();
    await service.initialize();
    expect(
      calls
          .where((call) => call.method == 'cancel')
          .map((call) => call.arguments),
      [713740101],
    );
    expect(
      calls.where((call) => call.method == 'clearAppIconBadge'),
      hasLength(1),
    );
    expect(calls.map((call) => call.method), isNot(contains('zonedSchedule')));
    expect(service.isSupported, isFalse);
  });

  test('failed badge cleanup retains the marker for retry', () async {
    SharedPreferences.setMockInitialValues({firstLaunch: '2025-01-01'});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(installation, (call) async {
          throw PlatformException(code: 'unavailable');
        });
    await ReinstallReminderService.instance.initialize();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey(firstLaunch), isTrue);
    expect(ReinstallReminderService.instance.isSupported, isFalse);
  });
}
