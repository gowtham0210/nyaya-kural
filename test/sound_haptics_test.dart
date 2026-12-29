import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nyaya_kural/app/app.dart';
import 'package:nyaya_kural/app/router.dart';
import 'package:nyaya_kural/app/routes.dart';
import 'package:nyaya_kural/core/audio/sfx.dart';
import 'package:nyaya_kural/core/motion/motion.dart';
import 'package:nyaya_kural/core/widgets/pressable.dart';
import 'package:nyaya_kural/data/remote/backend_auth.dart';
import 'package:nyaya_kural/data/remote/learner_api.dart';
import 'package:nyaya_kural/data/remote/token_store.dart';
import 'package:nyaya_kural/data/repositories/content_source.dart';
import 'package:nyaya_kural/state/app_state.dart';
import 'package:nyaya_kural/state/learning_path.dart';
import 'package:nyaya_kural/state/progress_state.dart';
import 'package:nyaya_kural/state/server_sync.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CountingSfx extends SfxPlayer {
  final played = <Sfx>[];
  int stops = 0;
  @override
  Future<void> play(Sfx sfx, {double volume = 0.6, double rate = 1.0}) async => played.add(sfx);
  @override
  Future<void> stopAll() async => stops++;
}

http.Response ok(Object data, [int status = 200]) => http.Response(jsonEncode({'success': true, 'data': data}), status, headers: {'content-type': 'application/json'});

void main() {
  final content = const MockContentSource().loadSync();

  late int haptics;
  setUp(() {
    haptics = 0;
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') haptics++;
      return null;
    });
  });
  tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));

  Future<(ProviderContainer, _CountingSfx)> boot({bool sound = true, bool hapticsOn = true}) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final sfx = _CountingSfx();
    final c = ProviderContainer(overrides: [contentProvider.overrideWithValue(content), prefsProvider.overrideWithValue(prefs), sfxProvider.overrideWithValue(sfx)]);
    addTearDown(c.dispose);
    c.read(settingsProvider.notifier).update((s) => s.copyWith(sound: sound, haptics: hapticsOn));
    return (c, sfx);
  }

  Future<void> fx(WidgetTester t, ProviderContainer c, Fx f) async {
    await t.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(home: Consumer(builder: (context, ref, _) => TextButton(onPressed: () => playFx(ref, f), child: const Text('go')))),
    ));
    await t.tap(find.text('go'));
    await t.pump();
  }

  group('Sound effects and Haptics switches', () {
    testWidgets('both on: the sound plays and the phone vibrates', (t) async {
      final (c, sfx) = await boot();
      await fx(t, c, Fx.success);
      expect(sfx.played, [Sfx.correct]);
      expect(haptics, 1);
    });

    testWidgets('sound off: no sound, haptics still work', (t) async {
      final (c, sfx) = await boot(sound: false);
      await fx(t, c, Fx.error);
      expect(sfx.played, isEmpty);
      expect(haptics, 1);
    });

    testWidgets('haptics off: no vibration, sound still plays', (t) async {
      final (c, sfx) = await boot(hapticsOn: false);
      await fx(t, c, Fx.unlock);
      expect(haptics, 0);
      expect(sfx.played, [Sfx.unlock]);
    });

    testWidgets('both off: nothing at all, for every kind of effect', (t) async {
      final (c, sfx) = await boot(sound: false, hapticsOn: false);
      for (final f in Fx.values) {
        await fx(t, c, f);
      }
      expect(sfx.played, isEmpty);
      expect(haptics, 0);
    });

    testWidgets('a button that vibrates on tap respects the Haptics switch, and follows it when it changes', (t) async {
      final (c, _) = await boot();
      await t.pumpWidget(UncontrolledProviderScope(container: c, child: const MaterialApp(home: Pressable(haptic: true, onTap: _noop, child: Text('tap me')))));
      await t.tap(find.text('tap me'));
      expect(haptics, 1);
      c.read(settingsProvider.notifier).update((s) => s.copyWith(haptics: false));
      await t.tap(find.text('tap me'));
      expect(haptics, 1, reason: 'off: no more vibration');
      c.read(settingsProvider.notifier).update((s) => s.copyWith(haptics: true));
      await t.tap(find.text('tap me'));
      expect(haptics, 2);
    });
  });

  group('the switches survive sign-in', () {
    test('a Sound switch turned off before the account existed is not turned back on by the backend\'s copy', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final calls = <http.Request>[];
      final client = MockClient((req) async {
        calls.add(req);
        final path = req.url.path.replaceFirst('/api/v1', '');
        if (path == '/auth/guest') return ok({'user': {'id': 'u-1', 'role': 'learner', 'isAnonymous': true}, 'accessToken': 'a', 'refreshToken': 'r', 'expiresIn': 900}, 201);
        if (path == '/me') return ok({'rewardsEnabled': false});
        if (path == '/me/library') return ok({'saved': [], 'read': []});
        if (path == '/me/settings' && req.method == 'GET') return ok({'sound': true, 'haptics': true});
        return ok({});
      });
      final auth = BackendAuth(client: client, store: MemoryTokenStore(), baseUrl: 'http://api.test/api/v1');
      BackendAuth.instance = auth; // no session yet
      final c = ProviderContainer(overrides: [contentProvider.overrideWithValue(content), prefsProvider.overrideWithValue(prefs)]);
      addTearDown(c.dispose);
      c.read(serverSyncProvider.notifier).useApi(LearnerApi(auth: auth));

      c.read(settingsProvider.notifier).update((s) => s.copyWith(sound: false));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(calls.where((r) => r.method == 'PATCH'), isEmpty, reason: 'no account: nothing can be sent yet');

      await auth.ensureGuest();
      await c.read(serverSyncProvider.notifier).pull();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final s = c.read(settingsProvider);
      expect([s.sound, s.haptics], [false, true], reason: 'the backend said sound is on, but the learner turned it off');
      final patch = calls.lastWhere((r) => r.method == 'PATCH' && r.url.path.endsWith('/me/settings'));
      expect(jsonDecode(patch.body), {'sound': false});
      expect(prefs.getString('settings_pending_v1'), isNull, reason: 'sent, so no longer pending');
    });
  });

  group('Home "Continue learning" follows the learner along the path', () {
    final first = content.chapters.first; // the first chapter on the path
    final second = content.chapters[1];

    test('a started chapter is continued; a finished one moves on to the next', () {
      expect(continueChapter(content, {}), first);
      expect(continueChapter(content, {first.lessons.first.id}), first);
      final firstDone = {for (final l in first.lessons) l.id};
      expect(continueChapter(content, firstDone), second);
      expect(continueChapter(content, {...firstDone, second.lessons.first.id}), second);
    });

    test('progress in a later chapter does not skip the earlier one', () {
      expect(continueChapter(content, {second.lessons.first.id}), first, reason: 'chapters are learned in order');
    });

    test('with every chapter finished it shows the last one', () {
      final all = {for (final ch in content.chapters) ...ch.lessons.map((l) => l.id)};
      expect(continueChapter(content, all), content.chapters.last);
    });

    testWidgets('after finishing the first chapter, Home offers lesson 1 of the next chapter, not "Review lesson 5"', (t) async {
      SharedPreferences.setMockInitialValues({'settings_v1': '{"onboarded":true,"signedIn":true,"sound":false,"haptics":false}'});
      final prefs = await SharedPreferences.getInstance();
      t.view.physicalSize = const Size(430, 1600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(ProviderScope(
        overrides: [prefsProvider.overrideWithValue(prefs), contentProvider.overrideWithValue(content)],
        child: NyayaKuralApp(router: createRouter(initialLocation: R.home)),
      ));
      await t.pump(const Duration(milliseconds: 800));
      final c = ProviderScope.containerOf(t.element(find.byType(NyayaKuralApp)));
      for (final l in first.lessons) {
        c.read(progressProvider.notifier).finishQuiz(correct: 5, total: 5, xp: 0, lessonId: l.id, applyTotals: false);
      }
      await t.pump(const Duration(milliseconds: 800));
      expect(find.text(second.title), findsOneWidget);
      expect(find.textContaining('Review lesson'), findsNothing);
      final n = second.lessons.indexWhere((l) => !c.read(progressProvider).completedLessons.contains(l.id)) + 1;
      expect(find.text('Continue lesson $n'), findsOneWidget);
      await t.pump(const Duration(seconds: 1)); // let the entry animations of anything just built run
    });
  });
}

void _noop() {}
