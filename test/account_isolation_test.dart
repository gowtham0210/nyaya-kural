import 'dart:io';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nyaya_kural/data/remote/backend_auth.dart';
import 'package:nyaya_kural/data/remote/token_store.dart';
import 'package:nyaya_kural/data/repositories/backend_content_source.dart';
import 'package:nyaya_kural/state/account.dart';
import 'package:nyaya_kural/state/app_state.dart';
import 'package:nyaya_kural/state/progress_state.dart';
import 'package:nyaya_kural/state/server_sync.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response ok(Object data, [int status = 200]) => http.Response(jsonEncode({'success': true, 'data': data}), status, headers: {'content-type': 'application/json'});

/// Two registered learners, A and B, against one fake backend. Whatever the app shows must follow the signed-in id.
void main() {
  final content = BackendContentSource.fromBundle(jsonDecode(File('test/fixtures/backend_bundle.json').readAsStringSync()) as Map<String, dynamic>);
  late Map<String, Map<String, dynamic>> meById;
  late List<String> completes;
  var completeStatus = 200;
  late BackendAuth auth;
  late ProviderContainer c;
  late SharedPreferences prefs;

  Future<void> boot([Map<String, Object> initial = const {}]) async {
    SharedPreferences.setMockInitialValues(initial);
    prefs = await SharedPreferences.getInstance();
    String? current;
    final client = MockClient((req) async {
      final path = req.url.path.replaceFirst('/api/v1', '');
      if (path == '/auth/login') {
        final email = (jsonDecode(req.body) as Map)['email'] as String;
        current = 'u-${email.split('@').first}';
        return ok({'user': {'id': current, 'email': email, 'role': 'learner', 'isAnonymous': false}, 'accessToken': 'a-$current', 'refreshToken': 'r-$current', 'expiresIn': 900});
      }
      if (path == '/auth/logout') return ok({});
      if (path == '/me') return ok(meById[current] ?? {'rewardsEnabled': false});
      if (path.endsWith('/complete')) {
        completes.add(path);
        return completeStatus == 200 ? ok({'xp': 0}) : http.Response('x', completeStatus);
      }
      return ok({});
    });
    auth = BackendAuth(client: client, store: MemoryTokenStore(), baseUrl: 'http://api.test/api/v1');
    BackendAuth.instance = auth;
    c = ProviderContainer(overrides: [prefsProvider.overrideWithValue(prefs), contentProvider.overrideWithValue(content), noDemoDataProvider.overrideWith((ref) => true)]);
    addTearDown(c.dispose);
    // Read the notifiers once so they exist before accounts change.
    c.read(userProvider);
    c.read(progressProvider);
  }

  setUp(() {
    completes = [];
    completeStatus = 200;
    meById = {
      'u-a': {'rewardsEnabled': false, 'questionsAnswered': 10, 'accuracy': 0.7, 'battlesWon': 2, 'battlesLost': 1, 'name': 'Asha'},
      'u-b': {'rewardsEnabled': false, 'questionsAnswered': 0, 'accuracy': 0, 'name': 'Bala'},
    };
  });

  Future<void> signInAs(String who) async {
    expect(await auth.signIn('$who@test.dev', 'secret1'), isNull);
    await c.read(serverSyncProvider.notifier).pull();
  }

  test('profile accuracy follows the backend even when rewards are off (0.7 shows 70%)', () async {
    await boot();
    await signInAs('a');
    final u = c.read(userProvider);
    expect(u.accuracy, 0.7);
    expect((u.accuracy * 100).round(), 70);
    expect(u.questionsAnswered, 10);
    expect(u.battlesWon, 2);
    // Rewards are off: XP, coins and streak are not taken from the backend (they are 0 there).
    expect(u.lifetimeXp, 0);
  });

  test('accuracy sent as a percentage is understood too', () async {
    await boot();
    meById['u-a']!['accuracy'] = 70;
    await signInAs('a');
    expect(c.read(userProvider).accuracy, 0.7);
  });

  test('a new account B starts empty and shows nothing of A; A comes back exactly after signing in again', () async {
    await boot();
    await signInAs('a');
    c.read(userProvider.notifier).applyProgress(xp: 50, weeklyXp: 50, streak: 3, coins: 8);
    c.read(progressProvider.notifier).finishQuiz(correct: 4, total: 5, xp: 0, lessonId: 'lesson-1', applyTotals: false);
    expect(c.read(userProvider).lifetimeXp, 50);

    await auth.signOut();
    // Signed out: no account's totals or progress are on screen.
    expect(c.read(accountIdProvider), signedOutId);
    expect(c.read(userProvider).lifetimeXp, 0);
    expect(c.read(userProvider).streak, 0);
    expect(c.read(progressProvider).completedLessons, isEmpty);

    await signInAs('b');
    final b = c.read(userProvider);
    expect((b.lifetimeXp, b.coins, b.streak, b.questionsAnswered, b.accuracy), (0, 0, 0, 0, 0.0));
    expect(b.name, 'Bala');
    expect(c.read(progressProvider).completedLessons, isEmpty);
    expect(c.read(progressProvider).questionsToday, 0);

    await auth.signOut();
    await signInAs('a');
    final a = c.read(userProvider);
    expect((a.lifetimeXp, a.coins, a.streak), (50, 8, 3));
    expect(a.accuracy, 0.7);
    expect(c.read(progressProvider).completedLessons, contains('lesson-1'));
    expect(c.read(progressProvider).questionsToday, 5);
  });

  test('totals and progress survive an app restart for the same account and never leak to another', () async {
    await boot();
    await signInAs('a');
    c.read(userProvider.notifier).applyProgress(xp: 30, streak: 2, coins: 4);
    c.read(progressProvider.notifier).finishQuiz(correct: 1, total: 2, xp: 0, lessonId: 'l9', applyTotals: false);
    final saved = {for (final k in prefs.getKeys()) k: prefs.get(k)};

    // "Restart": a new container and a new session on the same stored preferences.
    c.dispose();
    await boot({
      for (final e in saved.entries)
        if (e.value is List) e.key: (e.value as List).cast<String>() else e.key: e.value!,
    });
    await signInAs('a');
    expect(c.read(userProvider).lifetimeXp, 30);
    expect(c.read(progressProvider).completedLessons, contains('l9'));
    await auth.signOut();
    await signInAs('b');
    expect(c.read(userProvider).lifetimeXp, 0);
    expect(c.read(progressProvider).completedLessons, isEmpty);
  });

  test('signed out (skipped sign-up): production shows an empty learner, no demo progress', () async {
    await boot();
    expect(c.read(accountIdProvider), signedOutId);
    expect(c.read(userProvider).lifetimeXp, 0);
    expect(c.read(progressProvider).completedLessons, isEmpty);
    expect(c.read(progressProvider).mistakes, isEmpty);
    expect(c.read(progressProvider).xpToday, 0);
  });

  test('a quiz whose completion cannot reach the backend is kept for this account and finished on the next sync', () async {
    await boot();
    await signInAs('a');
    await AccountStore.setPendingQuizzes(prefs, 'u-a', ['sess-1']);
    completeStatus = 503;
    await c.read(serverSyncProvider.notifier).pull();
    expect(AccountStore.pendingQuizzes(prefs, 'u-a'), ['sess-1']); // still queued
    completeStatus = 200;
    await c.read(serverSyncProvider.notifier).pull();
    expect(AccountStore.pendingQuizzes(prefs, 'u-a'), isEmpty);
    expect(completes.where((p) => p.contains('sess-1')).length, 2);
    // B never sees or sends A's queue.
    expect(AccountStore.pendingQuizzes(prefs, 'u-b'), isEmpty);
  });

  test('a session the backend refuses for good is dropped instead of retried forever', () async {
    await boot();
    await signInAs('a');
    await AccountStore.setPendingQuizzes(prefs, 'u-a', ['gone']);
    completeStatus = 404;
    await c.read(serverSyncProvider.notifier).pull();
    expect(AccountStore.pendingQuizzes(prefs, 'u-a'), isEmpty);
  });
}
