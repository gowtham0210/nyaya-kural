import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nyaya_kural/data/remote/backend_auth.dart';
import 'package:nyaya_kural/data/remote/learner_api.dart';
import 'package:nyaya_kural/data/remote/token_store.dart';
import 'package:nyaya_kural/data/repositories/content_source.dart';
import 'package:nyaya_kural/state/app_state.dart';
import 'package:nyaya_kural/state/server_sync.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response ok(Object data, [int status = 200]) => http.Response(jsonEncode({'success': true, 'data': data}), status, headers: {'content-type': 'application/json'});

/// The exam a learner picks must reach the backend and survive sign-up. The backend creates every account with goal "clat",
/// and the pick is made in onboarding, before the account exists.
void main() {
  final content = const MockContentSource().loadSync();
  late List<http.Request> calls;
  late String serverGoal;
  late BackendAuth auth;

  Future<ProviderContainer> boot({bool session = true, Map<String, Object> prefs = const {}}) async {
    SharedPreferences.setMockInitialValues(prefs);
    final p = await SharedPreferences.getInstance();
    final client = MockClient((req) async {
      calls.add(req);
      final path = req.url.path.replaceFirst('/api/v1', '');
      if (path == '/auth/guest') return ok({'user': {'id': 'u-1', 'role': 'learner', 'isAnonymous': true}, 'accessToken': 'a', 'refreshToken': 'r', 'expiresIn': 900}, 201);
      if (path == '/me') return ok({'rewardsEnabled': false});
      if (path == '/me/library') return ok({'saved': [], 'read': []});
      if (path == '/me/settings' && req.method == 'GET') return ok({'goalId': serverGoal, 'sound': true});
      return ok({});
    });
    auth = BackendAuth(client: client, store: MemoryTokenStore(), baseUrl: 'http://api.test/api/v1');
    BackendAuth.instance = auth;
    if (session) await auth.ensureGuest();
    final c = ProviderContainer(overrides: [contentProvider.overrideWithValue(content), prefsProvider.overrideWithValue(p)]);
    c.read(serverSyncProvider.notifier).useApi(LearnerApi(auth: auth));
    addTearDown(c.dispose);
    return c;
  }

  Iterable<http.Request> goalPatches() => calls.where((r) => r.method == 'PATCH' && r.url.path.endsWith('/me/settings') && (jsonDecode(r.body) as Map).containsKey('goalId'));

  setUp(() {
    calls = [];
    serverGoal = 'clat';
  });

  test('nothing is chosen until the learner picks an exam, even though the default id is clat', () async {
    final c = await boot();
    expect(c.read(settingsProvider).goalChosen, isFalse);
    c.read(settingsProvider.notifier).chooseGoal('clat');
    expect(c.read(settingsProvider).goalChosen, isTrue);
  });

  test('a pick made while signed in is sent to the backend at once, even when it is the default goal', () async {
    final c = await boot();
    c.read(settingsProvider.notifier).chooseGoal('llb');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(jsonDecode(goalPatches().single.body), {'goalId': 'llb'});
    expect(c.read(prefsProvider).getString('goal_pending_v1'), isNull);
  });

  test('a pick made before the account exists is kept, and is sent after sign-up instead of the backend default', () async {
    final c = await boot(session: false);
    c.read(settingsProvider.notifier).chooseGoal('llb');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(goalPatches(), isEmpty);
    expect(c.read(prefsProvider).getString('goal_pending_v1'), 'llb');

    await auth.ensureGuest(); // the account now exists; the backend says "clat" (its default)
    await c.read(serverSyncProvider.notifier).pull();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final s = c.read(settingsProvider);
    expect([s.goalId, s.goalChosen], ['llb', true]);
    expect(jsonDecode(goalPatches().single.body), {'goalId': 'llb'});
    expect(c.read(prefsProvider).getString('goal_pending_v1'), isNull);
  });

  test('an exam the learner set on another device wins over a pending pick here', () async {
    serverGoal = 'aibe';
    final c = await boot(prefs: {'goal_pending_v1': 'llb'});
    await c.read(serverSyncProvider.notifier).pull();
    final s = c.read(settingsProvider);
    expect([s.goalId, s.goalChosen], ['aibe', true]);
    expect(goalPatches(), isEmpty);
    expect(c.read(prefsProvider).getString('goal_pending_v1'), isNull);
  });

  test('the backend default alone does not count as a choice', () async {
    final c = await boot();
    await c.read(serverSyncProvider.notifier).pull();
    expect(c.read(settingsProvider).goalChosen, isFalse);
  });
}
