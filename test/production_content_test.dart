import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nyaya_kural/app/boot.dart';
import 'package:nyaya_kural/app/app.dart';
import 'package:nyaya_kural/app/router.dart';
import 'package:nyaya_kural/app/routes.dart';
import 'package:nyaya_kural/data/remote/backend_auth.dart';
import 'package:nyaya_kural/data/remote/token_store.dart';
import 'package:nyaya_kural/data/repositories/backend_content_source.dart';
import 'package:nyaya_kural/data/repositories/content_source.dart';
import 'package:nyaya_kural/state/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> fixture() => jsonDecode(File('test/fixtures/backend_bundle.json').readAsStringSync()) as Map<String, dynamic>;

String envelope(Object? data) => jsonEncode({'success': true, 'data': data});

/// A fake backend serving [b] the way the real public endpoints do.
MockClient fakeBackend(Map<String, dynamic> b, {int? failStatus, bool offline = false, void Function(Uri)? onRequest}) => MockClient((req) async {
      onRequest?.call(req.url);
      if (offline) throw http.ClientException('offline');
      if (failStatus != null) return http.Response('{}', failStatus);
      final path = req.url.path.replaceFirst('/api/v1', '');
      Object? data;
      if (path == '/cms/content') {
        data = b['cms'] == null ? null : {'version': 1, 'data': b['cms']};
      } else if (path == '/goals') {
        data = b['goals'];
      } else if (path == '/subjects') {
        data = b['subjects'];
      } else if (path == '/chapters') {
        data = [for (final c in (b['chapters'] as List)) {'id': (c as Map)['id'], 'subjectId': c['subjectId']}];
      } else if (path.startsWith('/chapters/')) {
        data = (b['chapters'] as List).firstWhere((c) => (c as Map)['id'] == path.substring(10));
      } else if (path == '/maxims') {
        data = b['maxims'];
      } else if (path == '/case-stories') {
        data = b['stories'];
      } else if (path == '/rights-packs') {
        data = [for (final r in (b['rights'] as List)) {'id': (r as Map)['id']}];
      } else if (path.startsWith('/rights-packs/')) {
        data = (b['rights'] as List).firstWhere((r) => (r as Map)['id'] == path.substring(14));
      } else if (path == '/achievements') {
        data = b['achievements'];
      } else {
        return http.Response('{}', 404);
      }
      return http.Response(envelope(data), 200, headers: {'content-type': 'application/json; charset=utf-8'});
    });

Future<SharedPreferences> prefs([Map<String, Object> v = const {}]) async {
  SharedPreferences.setMockInitialValues(v);
  return SharedPreferences.getInstance();
}

BackendContentSource source(SharedPreferences p, MockClient c) => BackendContentSource(p, client: c, baseUrl: 'https://api.test/api/v1');

void main() {
  group('production content comes from the backend only', () {
    test('the published document\'s sample user, league and opponents are ignored', () {
      final b = fixture();
      final cms = b['cms'] as Map;
      expect((cms['user'] as Map)['name'], 'Aarav Sharma', reason: 'the live document does carry a sample learner');
      expect((cms['league'] as List), isNotEmpty);
      expect((cms['opponents'] as List), isNotEmpty);

      final c = BackendContentSource.fromBundle(b);
      expect(c.user.name, 'Learner');
      expect(c.user.coins, 0);
      expect(c.user.lifetimeXp, 0);
      expect(c.user.streak, 0);
      expect(c.user.city, '');
      expect(c.user.email, '');
      expect(c.league, isEmpty);
      expect(c.opponents, isEmpty);
      expect(c.seedAttempts, isEmpty);
      expect(c.notifications, isEmpty);
      expect(c.caseCards, isEmpty);
      expect(c.clatSets, isEmpty);
      expect(c.aibeSets, isEmpty);
      expect(c.passages, isEmpty);
    });

    test('the catalogue is the backend\'s', () {
      final c = BackendContentSource.fromBundle(fixture());
      expect(c.goals.length, 6);
      expect(c.subjects.length, 6);
      expect(c.chapters.length, 6);
      expect(c.chapters.first.lessons, isNotEmpty);
      expect(c.chapters.first.lessons.first.questionIds, isNotEmpty);
      expect(c.maxims.length, 4);
      expect(c.stories.length, 5);
      expect(c.rightsPacks.length, 3);
      expect(c.rightsPacks.first.items, isNotEmpty);
      expect(c.rightsPacks.first.title.hi, isNotNull);
      expect(c.achievements.length, 9);
      expect(c.achievements.every((a) => a.progress == 0), isTrue);
      expect(c.questions.length, 83);
      expect(c.judgments.length, 6);
      expect(c.flashcards, isNotEmpty);
      expect(c.tips, isNotEmpty);
      expect(c.oldNew, isNotEmpty);
      expect(c.exams, isNotEmpty);
      expect(c.dailyQuizzes, isNotEmpty);
    });

    test('no question carries an answer, so none can be scored on the device', () {
      final c = BackendContentSource.fromBundle(fixture());
      expect(c.questions, isNotEmpty);
      expect(c.questions.every((q) => !q.hasAnswer), isTrue);
      expect(c.questions.every((q) => q.explanation.isEmpty), isTrue);
    });

    test('nothing in the content mentions the sample people', () {
      final c = BackendContentSource.fromBundle(fixture());
      final text = [c.user.name, for (final e in c.league) e.name, for (final o in c.opponents) o.name].join(' ');
      expect(text.contains('Aarav'), isFalse);
    });

    test('the app source does not ship a share link that does not exist', () {
      final hits = <String>[];
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
        if (f.readAsStringSync().contains('nyayakural.app')) hits.add(f.path);
      }
      expect(hits, isEmpty);
    });

    test('main chooses the backend by a compile-time constant', () {
      final main = File('lib/main.dart').readAsStringSync();
      expect(main, contains('AppEnv.noDemoData'));
      expect(main, contains('BackendContentSource'));
      final env = File('lib/core/app_env.dart').readAsStringSync();
      expect(env, contains('kReleaseMode'));
    });
  });

  group('loading from the backend', () {
    test('fetches every public endpoint it relies on, and nothing else', () async {
      final seen = <String>{};
      final p = await prefs();
      final c = await source(p, fakeBackend(fixture(), onRequest: (u) => seen.add(u.path.replaceFirst('/api/v1', '')))).load();
      expect(c.chapters, isNotEmpty);
      expect(seen, containsAll(['/cms/content', '/goals', '/subjects', '/chapters', '/maxims', '/case-stories', '/rights-packs', '/achievements']));
      expect(seen.every((s) => RegExp(r'^/(cms/content|goals|subjects|chapters(/[^/]+)?|maxims|case-stories|rights-packs(/[^/]+)?|achievements)$').hasMatch(s)), isTrue, reason: '$seen');
    });

    test('a successful load is kept as a copy of the backend\'s content', () async {
      final p = await prefs();
      await source(p, fakeBackend(fixture())).load();
      expect(p.getString(BackendContentSource.cacheKey), isNotNull);
    });

    test('offline with a kept copy: that copy is used', () async {
      final p = await prefs();
      await source(p, fakeBackend(fixture())).load();
      final c = await source(p, fakeBackend(fixture(), offline: true)).load();
      expect(c.chapters.length, 6);
    });

    test('offline with no copy: an honest error, never sample content', () async {
      final p = await prefs();
      expect(() => source(p, fakeBackend(fixture(), offline: true)).load(), throwsA(isA<ContentUnavailable>()));
    });

    test('server error with no copy: an error that says so', () async {
      final p = await prefs();
      await expectLater(source(p, fakeBackend(fixture(), failStatus: 503)).load(), throwsA(isA<ContentUnavailable>().having((e) => e.message, 'message', contains('server'))));
    });

    test('a 404 or 500 on any one endpoint fails the whole load', () async {
      final p = await prefs();
      final client = MockClient((req) async => req.url.path.endsWith('/maxims') ? http.Response('{}', 500) : fakeBackend(fixture()).get(req.url));
      await expectLater(source(p, client).load(), throwsA(isA<ContentUnavailable>()));
    });

    test('nothing published yet (no chapters): an error, not an empty app', () async {
      final p = await prefs();
      final b = fixture()..['chapters'] = [];
      await expectLater(source(p, fakeBackend(b)).load(), throwsA(isA<ContentUnavailable>().having((e) => e.message, 'message', contains('not been published'))));
    });

    test('optional collections may be empty and the app still loads', () async {
      final p = await prefs();
      final b = fixture()
        ..['maxims'] = []
        ..['stories'] = []
        ..['rights'] = []
        ..['achievements'] = []
        ..['cms'] = null;
      final c = await source(p, fakeBackend(b)).load();
      expect(c.chapters, isNotEmpty);
      expect(c.maxims, isEmpty);
      expect(c.rightsPacks, isEmpty);
      expect(c.tips, isEmpty);
      expect(c.exams, isEmpty);
      expect(c.questions, isEmpty);
    });

    test('a malformed document is an error and the bad copy is dropped', () async {
      final p = await prefs();
      final b = fixture()..['cms'] = {'questions': 'nope'};
      await expectLater(source(p, fakeBackend(b)).load(), throwsA(isA<ContentUnavailable>()));
      expect(p.getString(BackendContentSource.cacheKey), isNull);
    });

    test('the content fetch waits up to 15 seconds by default', () {
      final s = BackendContentSource(SharedPreferencesPlaceholder.instance);
      expect(s.timeout, const Duration(seconds: 15));
    }, skip: false);
  });

  group('start-up screen', () {
    testWidgets('shows the reason and Try again when content cannot be loaded, then loads on retry', (t) async {
      final p = await prefs({'settings_v1': '{"onboarded":true,"signedIn":true}'});
      var fail = true;
      t.view.physicalSize = const Size(430, 932);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(NyayaBoot(
        prefs: p,
        loader: () async {
          if (fail) throw const ContentUnavailable('Cannot reach the server. Check your connection and try again.');
          return BackendContentSource.fromBundle(fixture());
        },
      ));
      await t.pump();
      await t.pump();
      expect(find.text('Could not load'), findsOneWidget);
      expect(find.textContaining('Cannot reach the server'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      fail = false;
      await t.tap(find.text('Try again'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      expect(find.text('Could not load'), findsNothing);
      expect(find.byType(NyayaKuralApp), findsOneWidget);
    });
  });

  group('screens with production content', () {
    Future<void> open(WidgetTester t, String route, AppContent content) async {
      // A registered account is signed in: the profile and arena are not shown to anyone else.
      final auth = BackendAuth(
        client: MockClient((req) async => http.Response(jsonEncode({'success': true, 'data': {'user': {'id': 'u-reg', 'email': 'a@test.dev', 'role': 'learner', 'isAnonymous': false}, 'accessToken': 'a', 'refreshToken': 'r', 'expiresIn': 900}}), 200, headers: {'content-type': 'application/json'})),
        store: MemoryTokenStore(),
        baseUrl: 'http://api.test/api/v1',
      );
      BackendAuth.instance = auth;
      await auth.signIn('a@test.dev', 'secret1');
      addTearDown(() => BackendAuth.instance = BackendAuth());
      final p = await prefs({'settings_v1': '{"onboarded":true,"signedIn":true}'});
      t.view.physicalSize = const Size(430, 932);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [prefsProvider.overrideWithValue(p), contentProvider.overrideWithValue(content), noDemoDataProvider.overrideWith((ref) => true)],
        child: NyayaKuralApp(router: createRouter(initialLocation: route)),
      ));
      await t.pump(const Duration(milliseconds: 600));
    }

    final emptyOptional = fixture()
      ..['maxims'] = []
      ..['stories'] = []
      ..['rights'] = []
      ..['achievements'] = []
      ..['cms'] = null;

    const routes = [
      R.home, R.practice, R.arena, R.discover, R.profile, R.learn, R.mistakes, R.flashcards, R.oldNew, R.clatHub, R.aibeHub,
      R.laws, R.ask, R.review, R.highCourt, R.news, R.tips, R.saved, R.battle, R.mock, R.mockHistory, R.collection, R.editProfile,
      R.settings, R.notifications, R.promotion,
    ];
    for (final (name, bundle) in [('full backend content', null), ('empty optional collections', emptyOptional)]) {
      for (final r in routes) {
        testWidgets('$name: renders $r', (t) async {
          final errors = <FlutterErrorDetails>[];
          final prev = FlutterError.onError;
          FlutterError.onError = errors.add;
          addTearDown(() => FlutterError.onError = prev);
          await open(t, r, BackendContentSource.fromBundle(bundle ?? fixture()));
          FlutterError.onError = prev;
          expect(errors.map((e) => e.exception.toString().split('\n').first).toList(), isEmpty, reason: 'while rendering $r');
        });
      }
    }

    testWidgets('the arena offers no sample opponents', (t) async {
      await open(t, R.arena, BackendContentSource.fromBundle(fixture()));
      expect(find.textContaining('sample opponent'), findsNothing);
    });

    testWidgets('the arena shows no invented league table', (t) async {
      await open(t, R.arena, BackendContentSource.fromBundle(fixture()));
      expect(find.textContaining('Sample profiles'), findsNothing);
      expect(find.textContaining('Week ends in 3 days'), findsNothing);
      expect(find.text('The weekly league is not open yet'), findsOneWidget);
    });

    testWidgets('home shows no invented league card', (t) async {
      await open(t, R.home, BackendContentSource.fromBundle(fixture()));
      expect(find.text('High Court League'), findsNothing);
      expect(find.textContaining('promotion zone'), findsNothing);
    });
  });
}

/// Only used to read a constructor default; never touched.
class SharedPreferencesPlaceholder {
  static final SharedPreferences instance = _Fake();
}

class _Fake implements SharedPreferences {
  @override
  dynamic noSuchMethod(Invocation i) => null;
}
