import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nyaya_kural/app/reminder_sync.dart';
import 'package:nyaya_kural/core/notifications/reminder_scheduler.dart';
import 'package:nyaya_kural/data/repositories/content_source.dart';
import 'package:nyaya_kural/state/app_state.dart';
import 'package:nyaya_kural/state/progress_state.dart';
import 'package:nyaya_kural/state/reminder_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeScheduler implements ReminderScheduler {
  @override
  Future<String> sendTest({required String title, required String body}) async => 'ok';

  bool allow = true;
  int permissionAsks = 0, cancels = 0;
  List<DateTime>? scheduled;
  String? title;

  @override
  Future<bool> requestPermission() async {
    permissionAsks++;
    return allow;
  }

  @override
  Future<void> replace(List<DateTime> at, {required String title, required String body}) async {
    scheduled = at;
    this.title = title;
  }

  @override
  Future<void> cancelAll() async {
    cancels++;
    scheduled = null;
  }
}

void main() {
  group('planReminders', () {
    test('today at the chosen time if it is still ahead, then the following days', () {
      final plan = planReminders(now: DateTime(2026, 12, 23, 9, 0), hour: 20, minute: 30, practisedToday: false);
      expect(plan.length, 7);
      expect(plan.first, DateTime(2026, 12, 23, 20, 30));
      expect(plan.last, DateTime(2026, 12, 29, 20, 30));
    });

    test('starts tomorrow when today\'s time has already passed', () {
      final plan = planReminders(now: DateTime(2026, 12, 23, 21, 0), hour: 20, minute: 30, practisedToday: false);
      expect(plan.first, DateTime(2026, 12, 24, 20, 30));
      expect(plan.length, 7);
    });

    test('skips today once the learner has practised, and nothing else', () {
      final plan = planReminders(now: DateTime(2026, 12, 23, 9, 0), hour: 20, minute: 30, practisedToday: true);
      expect(plan.first, DateTime(2026, 12, 24, 20, 30));
      expect(plan.length, 7);
    });

    test('a time exactly now is not scheduled in the past', () {
      final plan = planReminders(now: DateTime(2026, 12, 23, 20, 30), hour: 20, minute: 30, practisedToday: false);
      expect(plan.first, DateTime(2026, 12, 24, 20, 30));
    });

    test('rolls over month and year ends', () {
      final plan = planReminders(now: DateTime(2026, 12, 30, 22, 0), hour: 8, minute: 0, practisedToday: false, days: 3);
      expect(plan, [DateTime(2026, 12, 31, 8), DateTime(2027, 1, 1, 8), DateTime(2027, 1, 2, 8)]);
    });
  });

  group('ReminderController', () {
    late FakeScheduler fake;

    Future<ProviderContainer> boot({bool onboarded = true, bool reminder = true}) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      fake = FakeScheduler();
      final c = ProviderContainer(overrides: [
        contentProvider.overrideWithValue(const MockContentSource().loadSync()),
        prefsProvider.overrideWithValue(prefs),
        reminderSchedulerProvider.overrideWithValue(fake),
      ]);
      addTearDown(c.dispose);
      c.read(settingsProvider.notifier).update((s) => s.copyWith(onboarded: onboarded, streakReminder: reminder, reminderHour: 20, reminderMinute: 0));
      return c;
    }

    final morning = DateTime(2026, 12, 23, 9, 0);

    test('schedules the week of reminders at the chosen time, after asking for permission once', () async {
      final c = await boot();
      await c.read(reminderControllerProvider.notifier).sync(now: morning);
      expect(fake.permissionAsks, 1);
      expect(fake.scheduled?.length, 7);
      expect(fake.scheduled?.first, DateTime(2026, 12, 23, 20, 0));
      await c.read(reminderControllerProvider.notifier).sync(now: morning);
      expect(fake.permissionAsks, 1, reason: 'a later sync does not ask again');
    });

    test('nothing is scheduled when the learner refuses notifications', () async {
      final c = await boot();
      fake.allow = false;
      await c.read(reminderControllerProvider.notifier).sync(now: morning);
      expect(fake.scheduled, isNull);
    });

    test('switching the reminder off cancels everything; switching it on asks again and schedules', () async {
      final c = await boot();
      final n = c.read(reminderControllerProvider.notifier);
      await n.sync(now: morning);
      c.read(settingsProvider.notifier).update((s) => s.copyWith(streakReminder: false));
      await n.sync(now: morning);
      expect(fake.scheduled, isNull);
      expect(fake.cancels, greaterThan(0));
      c.read(settingsProvider.notifier).update((s) => s.copyWith(streakReminder: true));
      await n.sync(justEnabled: true, now: morning);
      expect(fake.permissionAsks, 2);
      expect(fake.scheduled?.length, 7);
    });

    test('changing the time replaces the schedule', () async {
      final c = await boot();
      final n = c.read(reminderControllerProvider.notifier);
      await n.sync(now: morning);
      c.read(settingsProvider.notifier).update((s) => s.copyWith(reminderHour: 7, reminderMinute: 15));
      await n.sync(now: morning);
      expect(fake.scheduled?.first, DateTime(2026, 12, 24, 7, 15), reason: '7:15 has passed at 9:00, so it starts tomorrow');
    });

    test('before onboarding is finished nothing is scheduled and no permission is asked', () async {
      final c = await boot(onboarded: false);
      await c.read(reminderControllerProvider.notifier).sync(now: morning);
      expect(fake.scheduled, isNull);
      expect(fake.permissionAsks, 0);
    });

    test('once today\'s practice is done, today\'s reminder is dropped', () async {
      final c = await boot();
      final n = c.read(reminderControllerProvider.notifier);
      await n.sync(now: morning);
      expect(fake.scheduled?.first, DateTime(2026, 12, 23, 20, 0));
      c.read(progressProvider.notifier).finishQuiz(correct: 3, total: 5, xp: 10, minutes: 2);
      expect(c.read(progressProvider).activeToday, isTrue);
      await n.sync(now: morning);
      expect(fake.scheduled?.first, DateTime(2026, 12, 24, 20, 0));
    });
  });

  group('ReminderSync widget', () {
    testWidgets('schedules on start, follows a change of time, and stops when the reminder is switched off', (t) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final fake = FakeScheduler();
      final c = ProviderContainer(overrides: [
        contentProvider.overrideWithValue(const MockContentSource().loadSync()),
        prefsProvider.overrideWithValue(prefs),
        reminderSchedulerProvider.overrideWithValue(fake),
      ]);
      addTearDown(c.dispose);
      c.read(settingsProvider.notifier).update((s) => s.copyWith(onboarded: true, streakReminder: true, reminderHour: 20, reminderMinute: 0));
      await t.pumpWidget(UncontrolledProviderScope(container: c, child: const ReminderSync(child: SizedBox())));
      await t.pump();
      await t.pump();
      expect(fake.scheduled, isNotNull, reason: 'scheduled when the app starts');
      expect(fake.scheduled!.first.hour, 20);

      c.read(settingsProvider.notifier).update((s) => s.copyWith(reminderHour: 6, reminderMinute: 45));
      await t.pump();
      expect([fake.scheduled!.first.hour, fake.scheduled!.first.minute], [6, 45]);

      c.read(settingsProvider.notifier).update((s) => s.copyWith(streakReminder: false));
      await t.pump();
      expect(fake.scheduled, isNull);
    });
  });
}
