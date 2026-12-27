import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/notifications/reminder_scheduler.dart';
import 'app_state.dart';
import 'progress_state.dart';

/// How the daily reminder works
///
/// The learner picks a time and switches "Streak reminder" on (onboarding or Settings). The phone is then given the next
/// [reminderDays] reminders at that time, as ordinary scheduled notifications, so they appear even when the app is closed.
/// Each time the app opens, comes back to the front, or anything that matters changes, the whole list is built again:
///
///  * the reminder for today is left out once the learner has practised today ("only if you haven't practised yet"),
///  * changing the time or switching the reminder off replaces or removes everything at once,
///  * if the app is not opened for [reminderDays] days the reminders simply run out. No spam.

const reminderDays = 7;

/// The moments (device local time) at which a reminder should fire, soonest first. Pure, so it can be tested.
List<DateTime> planReminders({required DateTime now, required int hour, required int minute, required bool practisedToday, int days = reminderDays}) {
  final out = <DateTime>[];
  for (var i = 0; out.length < days && i <= days; i++) {
    final at = DateTime(now.year, now.month, now.day + i, hour, minute);
    if (!at.isAfter(now)) continue; // today's time has already passed
    if (i == 0 && practisedToday) continue; // nothing to remind about
    out.add(at);
  }
  return out;
}

const reminderTitle = 'Time for today\'s practice';
const reminderBody = 'Two minutes of questions keeps your streak going.';

final reminderSchedulerProvider = Provider<ReminderScheduler>((ref) => LocalReminderScheduler());

class ReminderController extends Notifier<void> {
  static const _kAsked = 'reminder_permission_asked_v1';

  @override
  void build() {}

  /// Brings the phone's schedule in line with the settings. [justEnabled] is true when the learner has just switched
  /// the reminder on: the notification permission is asked for then (and once for anyone who already had it on).
  /// Settings > Notifications > "Send a test notification".
  Future<String> sendTest() => ref.read(reminderSchedulerProvider).sendTest(title: reminderTitle, body: reminderBody);

  Future<void> sync({bool justEnabled = false, DateTime? now}) async {
    final s = ref.read(settingsProvider);
    final scheduler = ref.read(reminderSchedulerProvider);
    if (!s.onboarded || !s.streakReminder) {
      await scheduler.cancelAll();
      return;
    }
    final prefs = ref.read(prefsProvider);
    if (justEnabled || !(prefs.getBool(_kAsked) ?? false)) {
      await prefs.setBool(_kAsked, true);
      if (!await scheduler.requestPermission()) {
        await scheduler.cancelAll();
        return; // the learner said no: nothing to schedule
      }
    }
    final plan = planReminders(now: now ?? DateTime.now(), hour: s.reminderHour, minute: s.reminderMinute, practisedToday: ref.read(progressProvider).activeToday);
    await scheduler.replace(plan, title: reminderTitle, body: reminderBody);
  }
}

final reminderControllerProvider = NotifierProvider<ReminderController, void>(ReminderController.new);
