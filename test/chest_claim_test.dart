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

http.Response json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

/// The chapter chest is decided by the backend: the app asks, and shows only what the backend answers.
void main() {
  Future<({String state, int coins, int? coinsTotal})> claim(http.Response Function() reply, {bool session = true}) async {
    SharedPreferences.setMockInitialValues({});
    final p = await SharedPreferences.getInstance();
    final client = MockClient((req) async {
      final path = req.url.path.replaceFirst('/api/v1', '');
      if (path == '/auth/guest') {
        return json({
          'success': true,
          'data': {
            'user': {'id': 'u-1', 'role': 'learner', 'isAnonymous': true},
            'accessToken': 'a',
            'refreshToken': 'r',
            'expiresIn': 900,
          },
        }, 201);
      }
      if (path == '/me/chapter-chests/bns-body/claim') {
        expect(req.method, 'POST');
        return reply();
      }
      return json({'success': true, 'data': {}});
    });
    final auth = BackendAuth(client: client, store: MemoryTokenStore(), baseUrl: 'http://api.test/api/v1');
    BackendAuth.instance = auth;
    if (session) await auth.ensureGuest();
    final c = ProviderContainer(
      overrides: [contentProvider.overrideWithValue(const MockContentSource().loadSync()), prefsProvider.overrideWithValue(p)],
    );
    addTearDown(c.dispose);
    c.read(serverSyncProvider.notifier).useApi(LearnerApi(auth: auth));
    return c.read(serverSyncProvider.notifier).claimChapterChest('bns-body');
  }

  http.Response ok(Map<String, Object> d) => json({'success': true, 'data': d});

  test('paid: shows the coins the backend paid', () async {
    final r = await claim(() => ok({'enabled': true, 'claimed': true, 'alreadyClaimed': false, 'coins': 50, 'coinsTotal': 196}));
    expect((r.state, r.coins, r.coinsTotal), ('paid', 50, 196));
  });

  test('already opened on the backend', () async {
    final r = await claim(() => ok({'enabled': true, 'claimed': false, 'alreadyClaimed': true, 'coins': 0, 'coinsTotal': 196}));
    expect((r.state, r.coins), ('already', 0));
  });

  test('rewards are off on the backend: nothing is paid and nothing is shown as paid', () async {
    final r = await claim(() => ok({'enabled': false, 'claimed': false, 'alreadyClaimed': false, 'coins': 0}));
    expect((r.state, r.coins), ('off', 0));
  });

  test('locked: the backend has not seen every lesson finished', () async {
    final r = await claim(
      () => json({
        'success': false,
        'error': {'code': 'CHEST_LOCKED', 'message': 'x'},
      }, 409),
    );
    expect(r.state, 'locked');
  });

  test('a failing backend is reported as offline, never as paid', () async {
    expect((await claim(() => json({'success': false}, 500))).state, 'offline');
  });

  test('no account (demo): the local chest is kept', () async {
    final r = await claim(() => json({}, 500), session: false);
    expect((r.state, r.coins), ('local', 50));
  });
}
