import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// Puts the daily practice reminder on the phone's own notification schedule, so it appears even when the app is closed.
/// Tests replace it with a fake.
abstract class ReminderScheduler {
  /// Asks the learner to allow notifications (Android 13 and later show a system prompt). True when they are allowed.
  Future<bool> requestPermission();

  /// Cancels every reminder this app scheduled, then schedules one notification at each of [at] (device local time).
  Future<void> replace(List<DateTime> at, {required String title, required String body});

  Future<void> cancelAll();

  /// Shows a notification now and schedules a second one about a minute later, so a learner can check that both work.
  /// Returns a plain-words result: what worked, or what is wrong (for example notifications are blocked).
  Future<String> sendTest({required String title, required String body});
}

/// The real scheduler (flutter_local_notifications). It does nothing on the web, and never throws: a reminder that cannot
/// be scheduled must not break the app.
class LocalReminderScheduler implements ReminderScheduler {
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  static const _channel = AndroidNotificationDetails(
    'daily_reminder',
    'Daily practice reminder',
    channelDescription: 'One reminder a day, only if you have not practised yet.',
    importance: Importance.defaultImportance,
    priority: Priority.defaultPriority,
  );

  bool get _supported => !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  Future<bool> _init() async {
    if (!_supported) return false;
    if (_ready) return true;
    try {
      tzdata.initializeTimeZones();
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          iOS: DarwinInitializationSettings(requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
        ),
      );
      _ready = true;
    } catch (e) {
      debugPrint('Reminder setup failed: $e');
    }
    return _ready;
  }

  @override
  Future<bool> requestPermission() async {
    if (!await _init()) return false;
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        final a = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
        return await a?.requestNotificationsPermission() ?? false;
      }
      final i = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
      return await i?.requestPermissions(alert: true, sound: true) ?? false;
    } catch (e) {
      debugPrint('Reminder permission request failed: $e');
      return false;
    }
  }

  @override
  Future<void> replace(List<DateTime> at, {required String title, required String body}) async {
    if (!await _init()) return;
    try {
      await _plugin.cancelAll();
      for (var i = 0; i < at.length; i++) {
        await _plugin.zonedSchedule(
          id: 1000 + i,
          title: title,
          body: body,
          // An exact moment, so the zone it is written in does not matter: the phone shows it at that instant.
          scheduledDate: tz.TZDateTime.from(at[i], tz.UTC),
          notificationDetails: const NotificationDetails(android: _channel, iOS: DarwinNotificationDetails()),
          // Inexact: no special "alarms" permission, and the phone may move it by a few minutes to save battery.
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
      }
    } catch (e) {
      debugPrint('Scheduling the reminder failed: $e');
    }
  }

  @override
  Future<String> sendTest({required String title, required String body}) async {
    if (!await _init()) return 'Notifications are not available on this device.';
    try {
      final a = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      if (a != null && await a.areNotificationsEnabled() == false) {
        return 'Notifications are switched off for this app. Turn them on in your phone settings (App info, Notifications).';
      }
      const details = NotificationDetails(android: _channel, iOS: DarwinNotificationDetails());
      await _plugin.show(id: 999, title: title, body: body, notificationDetails: details);
      try {
        await _plugin.zonedSchedule(
          id: 998,
          title: title,
          body: 'Scheduled test: this one was set up a minute ago.',
          scheduledDate: tz.TZDateTime.from(DateTime.now().add(const Duration(minutes: 1)), tz.UTC),
          notificationDetails: details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
      } catch (e) {
        return 'A notification was shown, but scheduling one failed: $e';
      }
      return 'Test sent. A second one should arrive in about a minute. If it does not, the phone is delaying scheduled notifications (check battery saver for this app).';
    } catch (e) {
      return 'Could not show a notification: $e';
    }
  }

  @override
  Future<void> cancelAll() async {
    if (!await _init()) return;
    try {
      await _plugin.cancelAll();
    } catch (e) {
      debugPrint('Cancelling reminders failed: $e');
    }
  }
}
