import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nyaya_kural/data/remote/backend_auth.dart';
import 'package:nyaya_kural/data/remote/learner_api.dart';
import 'package:nyaya_kural/data/remote/token_store.dart';
import 'package:nyaya_kural/data/repositories/content_source.dart';
import 'package:nyaya_kural/features/home/chest_countdown.dart';
import 'package:nyaya_kural/state/app_state.dart';
import 'package:nyaya_kural/state/progress_state.dart' show Progress;
import 'package:nyaya_kural/state/daily_chest.dart';
import 'package:nyaya_kural/state/server_sync.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response json(Object body, [int status = 200]) => http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

DailyChestInfo info(String state, {Duration left = const Duration(hours: 5, minutes: 23, seconds: 41), bool enabled = true}) {
  final now = DateTime.utc(2026, 12, 25, 6, 0, 0);
  return DailyChestInfo(state: state, enabled: enabled, coins: 25, serverTime: now, resetAt: now.add(left));
}

/// A chest status the test controls.
class _FakeChest extends DailyChestNotifier {
  _FakeChest(this.initial);
  final DailyChestState initial;
  int refreshes = 0;
  @override
  DailyChestState build() => initial;
  @override
  Future<void> refresh() async => refreshes++;
}

void main() {
  group('the countdown is counted from the server clock', () {
    test('time left = reset time - server time - time since the reading', () {
      final st = DateTime.utc(2026, 12, 25, 6);
      final reset = DateTime.utc(2026, 12, 25, 18, 30);
      expect(chestRemaining(serverTime: st, resetAt: reset, elapsed: Duration.zero), const Duration(hours: 12, minutes: 30));
      expect(chestRemaining(serverTime: st, resetAt: reset, elapsed: const Duration(minutes: 30)), const Duration(hours: 12));
    });

    test('it never goes below zero, and does not depend on the phone clock at all', () {
      final st = DateTime.utc(2026, 12, 25, 6);
      expect(chestRemaining(serverTime: st, resetAt: st.add(const Duration(seconds: 5)), elapsed: const Duration(minutes: 2)), Duration.zero);
      // Same inputs, same answer: nothing reads DateTime.now().
      final a = chestRemaining(serverTime: st, resetAt: st.add(const Duration(hours: 1)), elapsed: const Duration(seconds: 10));
      final b = chestRemaining(serverTime: st, resetAt: st.add(const Duration(hours: 1)), elapsed: const Duration(seconds: 10));
      expect(a, b);
    });

    test('formatted as hours, minutes and seconds', () {
      expect(formatCountdown(const Duration(hours: 5, minutes: 23, seconds: 41)), '05:23:41');
      expect(formatCountdown(const Duration(seconds: 9)), '00:00:09');
      expect(formatCountdown(Duration.zero), '00:00:00');
      expect(formatCountdown(const Duration(seconds: -3)), '00:00:00');
    });
  });

  group('the card', () {
    Future<_FakeChest> pumpPanel(WidgetTester t, {required DailyChestState chest, bool openedOnDevice = false, VoidCallback? onOpen}) async {
      final fake = _FakeChest(chest);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await t.pumpWidget(ProviderScope(
        overrides: [prefsProvider.overrideWithValue(prefs), contentProvider.overrideWithValue(const MockContentSource().loadSync()), dailyChestProvider.overrideWith(() => fake)],
        child: MaterialApp(home: Scaffold(body: Center(child: DailyChestPanel(openedOnDevice: openedOnDevice, onOpen: onOpen ?? () {})))),
      ));
      await t.pump();
      return fake;
    }

    testWidgets('a chest that can be opened shows the button', (t) async {
      var opened = 0;
      await pumpPanel(t, chest: DailyChestState.fresh(info('available')), onOpen: () => opened++);
      expect(find.text('Open reward chest'), findsOneWidget);
      expect(find.byKey(const Key('chest-countdown')), findsNothing);
      await t.tap(find.text('Open reward chest'));
      expect(opened, 1);
    });

    testWidgets('after it was opened the card shows the time left, not a static "Chest opened"', (t) async {
      await pumpPanel(t, chest: DailyChestState(info: info('claimed'), elapsed: () => Duration.zero));
      expect(find.text('Chest opened'), findsNothing);
      expect(find.text('Open reward chest'), findsNothing);
      expect(find.text('Next reward chest in'), findsOneWidget);
      expect(find.text('05:23:41'), findsOneWidget);
    });

    testWidgets('the countdown ticks every second', (t) async {
      var elapsed = Duration.zero;
      await pumpPanel(t, chest: DailyChestState(info: info('claimed'), elapsed: () => elapsed));
      expect(find.text('05:23:41'), findsOneWidget);
      elapsed = const Duration(seconds: 3);
      await t.pump(const Duration(seconds: 1));
      expect(find.text('05:23:38'), findsOneWidget);
      elapsed = const Duration(hours: 1);
      await t.pump(const Duration(seconds: 1));
      expect(find.text('04:23:41'), findsOneWidget);
    });

    testWidgets('at zero the card asks the server again and says a new chest is waiting', (t) async {
      var elapsed = Duration.zero;
      final fake = await pumpPanel(t, chest: DailyChestState(info: info('claimed', left: const Duration(seconds: 10)), elapsed: () => elapsed));
      final before = fake.refreshes;
      elapsed = const Duration(seconds: 11);
      await t.pump(const Duration(seconds: 1));
      await t.pump();
      expect(find.text('A new reward chest is ready'), findsOneWidget);
      expect(find.textContaining('daily quiz'), findsOneWidget);
      expect(fake.refreshes, greaterThan(before), reason: 'the unlock is confirmed with the server, not assumed');
    });

    testWidgets('the card reads the server every time it appears (so a reopened app is right)', (t) async {
      final fake = await pumpPanel(t, chest: const DailyChestState());
      expect(fake.refreshes, 1);
    });

    testWidgets('with no server reading (rewards off), this device\'s own day is used', (t) async {
      await pumpPanel(t, chest: const DailyChestState(), openedOnDevice: true);
      expect(find.text('Next reward chest in'), findsOneWidget);
      final text = (t.widget(find.byKey(const Key('chest-countdown'))) as Text).data!;
      expect(RegExp(r'^\d\d:\d\d:\d\d$').hasMatch(text), isTrue);
      final h = int.parse(text.substring(0, 2));
      expect(h, lessThanOrEqualTo(24));
    });
  });

  group('talking to the server', () {
    late List<String> calls;
    Future<ProviderContainer> container(Map<String, http.Response Function()> routes) async {
      SharedPreferences.setMockInitialValues({});
      final p = await SharedPreferences.getInstance();
      calls = [];
      final client = MockClient((req) async {
        final path = req.url.path.replaceFirst('/api/v1', '');
        calls.add('${req.method} $path');
        if (path == '/auth/guest') {
          return json({'success': true, 'data': {'user': {'id': 'u-1', 'role': 'learner', 'isAnonymous': true}, 'accessToken': 'a', 'refreshToken': 'r', 'expiresIn': 900}}, 201);
        }
        final r = routes['${req.method} $path'];
        return r == null ? json({'success': true, 'data': {}}) : r();
      });
      final auth = BackendAuth(client: client, store: MemoryTokenStore(), baseUrl: 'http://api.test/api/v1');
      BackendAuth.instance = auth;
      await auth.ensureGuest();
      final c = ProviderContainer(overrides: [contentProvider.overrideWithValue(const MockContentSource().loadSync()), prefsProvider.overrideWithValue(p)]);
      addTearDown(c.dispose);
      c.read(serverSyncProvider.notifier).useApi(LearnerApi(auth: auth));
      return c;
    }

    http.Response ok(Map<String, Object> d) => json({'success': true, 'data': d});
    Map<String, Object> status(String state) => {'day': '2026-12-25', 'serverTime': '2026-12-25T06:00:00.000Z', 'resetAt': '2026-12-25T18:30:00.000Z', 'enabled': true, 'coins': 25, 'state': state};

    test('refresh reads the status and the countdown follows the server times', () async {
      final c = await container({'GET /me/daily-chest': () => ok(status('claimed'))});
      await c.read(dailyChestProvider.notifier).refresh();
      final s = c.read(dailyChestProvider);
      expect(s.claimed, isTrue);
      expect(s.remaining()!.inMinutes, closeTo(12 * 60 + 30, 1));
    });

    test('an unreachable server keeps what was known and never invents a countdown', () async {
      final c = await container({'GET /me/daily-chest': () => json({'success': false}, 503)});
      await c.read(dailyChestProvider.notifier).refresh();
      expect(c.read(dailyChestProvider).info, isNull);
      expect(c.read(dailyChestProvider).remaining(), isNull);
    });

    test('claiming: paid, and the status turns to claimed straight away', () async {
      final c = await container({'POST /me/daily-chest/claim': () => ok({...status('claimed'), 'claimed': true, 'alreadyClaimed': false, 'coinsTotal': 125})});
      final r = await c.read(dailyChestProvider.notifier).claim();
      expect((r.state, r.coins, r.coinsTotal), ('paid', 25, 125));
      expect(c.read(dailyChestProvider).claimed, isTrue);
      expect(c.read(dailyChestProvider).remaining(), isNotNull);
    });

    test('claiming again: the server says already, nothing is paid', () async {
      final c = await container({'POST /me/daily-chest/claim': () => ok({...status('claimed'), 'claimed': false, 'alreadyClaimed': true, 'coins': 0})});
      final r = await c.read(dailyChestProvider.notifier).claim();
      expect((r.state, r.coins), ('already', 0));
      expect(c.read(dailyChestProvider).claimed, isTrue);
    });

    test('the daily quiz is not finished: locked, nothing changes', () async {
      final c = await container({'POST /me/daily-chest/claim': () => json({'success': false, 'error': {'code': 'CHEST_LOCKED', 'message': 'x'}}, 409)});
      final r = await c.read(dailyChestProvider.notifier).claim();
      expect(r.state, 'locked');
      expect(c.read(dailyChestProvider).claimed, isFalse);
    });

    test('rewards are off on the server: not shown as paid', () async {
      final c = await container({'POST /me/daily-chest/claim': () => ok({...status('locked'), 'enabled': false, 'claimed': false, 'alreadyClaimed': false, 'coins': 0})});
      final r = await c.read(dailyChestProvider.notifier).claim();
      expect((r.state, r.coins), ('off', 0));
      expect(c.read(dailyChestProvider).claimed, isFalse);
    });

    test('a failing server is "offline", never paid', () async {
      final c = await container({'POST /me/daily-chest/claim': () => json({'success': false}, 500)});
      expect((await c.read(dailyChestProvider.notifier).claim()).state, 'offline');
    });

    test('a different account starts with no reading', () async {
      final c = await container({'GET /me/daily-chest': () => ok(status('claimed'))});
      await c.read(dailyChestProvider.notifier).refresh();
      expect(c.read(dailyChestProvider).info, isNotNull);
      c.invalidate(dailyChestProvider);
      expect(c.read(dailyChestProvider).info, isNull);
    });
  });

  test("yesterday's opened daily chest is not 'already opened' today", () {
    const p = Progress(openedChest: true);
    expect(Progress.fromJson(p.toJson(), sameDay: true).openedChest, isTrue, reason: 'same day: still opened');
    expect(Progress.fromJson(p.toJson(), sameDay: false).openedChest, isFalse, reason: 'a new day: the chest is available again');
  });
}
