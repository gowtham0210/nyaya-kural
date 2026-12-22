import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nyaya_kural/data/remote/backend_auth.dart';
import 'package:nyaya_kural/data/remote/quiz_server.dart';
import 'package:nyaya_kural/data/remote/token_store.dart';
import 'package:nyaya_kural/data/repositories/content_source.dart';
import 'package:nyaya_kural/state/app_state.dart';
import 'package:nyaya_kural/state/quiz_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final content = const MockContentSource().loadSync();

  Future<ProviderContainer> start(List<String> ids) async {
    SharedPreferences.setMockInitialValues({});
    final p = await SharedPreferences.getInstance();
    final c = ProviderContainer(overrides: [prefsProvider.overrideWithValue(p), contentProvider.overrideWithValue(content)]);
    addTearDown(c.dispose);
    c.read(quizProvider.notifier).start(QuizConfig(kind: QuizKind.warmup, title: 't', chip: 'c', questionIds: ids, backRoute: '/', xpPerCorrect: 5, minutes: 1));
    return c;
  }

  test('50-50 and Poll each start with two uses', () async {
    final c = await start(['coi-2', 'bns-5', 'coi-12']);
    final s = c.read(quizProvider)!;
    expect((s.fifty, s.poll), (2, 2));
  });

  // Both lifelines are decided by the backend now (see quiz_lifelines_test.dart for every outcome): the device no longer
  // works out the hidden options or the percentages itself, even for a question whose answer it knows.
  test('50-50 and Poll use the backend reply, one use each, even for a question this device knows', () async {
    final c = await start(['coi-2', 'bns-5']);
    final n = c.read(quizProvider.notifier);
    final auth = BackendAuth(
      client: MockClient((req) async {
        final path = req.url.path.replaceFirst('/api/v1', '');
        http.Response ok(Object d, [int st = 200]) => http.Response(jsonEncode({'success': true, 'data': d}), st, headers: {'content-type': 'application/json'});
        if (path == '/auth/guest') return ok({'user': {'id': 'u1', 'role': 'learner', 'isAnonymous': true}, 'accessToken': 'a', 'refreshToken': 'r', 'expiresIn': 900}, 201);
        if (path == '/quiz-sessions') return ok({'id': 's1', 'status': 'active'}, 201);
        if (path.endsWith('/fifty-fifty')) return ok({'hiddenIndexes': [(n.current!.answer + 1) % 4, (n.current!.answer + 2) % 4], 'usesLeft': 1});
        if (path.endsWith('/poll')) return ok({'percentages': [25, 25, 25, 25], 'sampleSize': 20, 'usesLeft': 1});
        return http.Response('{}', 404);
      }),
      store: MemoryTokenStore(),
      baseUrl: 'http://api.test/api/v1',
    );
    n.useServer(QuizServer(auth: auth));
    await n.useFifty();
    var s = c.read(quizProvider)!;
    expect(s.hidden.length, 2);
    expect(s.hidden.contains(n.current!.answer), isFalse);
    expect(s.fifty, 1);
    await n.usePoll();
    s = c.read(quizProvider)!;
    expect(s.pollPct, [25, 25, 25, 25]);
    expect(s.poll, 1);
  });
}
