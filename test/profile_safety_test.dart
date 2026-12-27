import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nyaya_kural/app/app.dart';
import 'package:nyaya_kural/app/router.dart';
import 'package:nyaya_kural/app/routes.dart';
import 'package:nyaya_kural/data/mock/mock_user_arena.dart';
import 'package:nyaya_kural/data/remote/backend_auth.dart';
import 'package:nyaya_kural/data/remote/learner_sync.dart';
import 'package:nyaya_kural/data/remote/token_store.dart';
import 'package:nyaya_kural/data/repositories/content_source.dart';
import 'package:nyaya_kural/state/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Everything here runs against an in-memory fake server. No real network, database or account is involved.

http.Response ok(Object data, [int s = 200]) => http.Response(jsonEncode({'success': true, 'data': data}), s);
Map<String, dynamic> session({bool anon = false, String? email = 'a@example.com'}) => {
      'user': {'id': '11111111-1111-4111-8111-111111111111', 'email': email, 'role': 'learner', 'isAnonymous': anon},
      'accessToken': 'access-1',
      'refreshToken': 'refresh-1',
      'expiresIn': 900,
    };

/// The values the demo profile carries. None of them may reach a real account.
final demo = [mockUser.city, mockUser.college, mockUser.bio, mockUser.phone, mockUser.name, mockUser.handle];

void main() {
  final content = const MockContentSource().loadSync();
  late List<http.Request> calls;
  late Map<String, dynamic> serverProfile; // what the fake backend holds for the account

  Future<ProviderContainer> container({Map<String, Object> prefs = const {}}) async {
    SharedPreferences.setMockInitialValues(prefs);
    final p = await SharedPreferences.getInstance();
    calls = [];
    serverProfile = {};
    BackendAuth.instance = BackendAuth(
      store: MemoryTokenStore(),
      baseUrl: 'http://api.test/api/v1',
      client: MockClient((req) async {
        calls.add(req);
        final path = req.url.path.replaceFirst('/api/v1', '');
        final key = '${req.method} $path';
        if (key == 'POST /auth/guest') return ok(session(anon: true, email: null), 201);
        if (key == 'POST /auth/register') return ok(session(), 201);
        if (key == 'POST /auth/login') return ok(session());
        if (key == 'PATCH /me') {
          serverProfile = {...serverProfile, ...(jsonDecode(req.body) as Map).cast<String, dynamic>()};
          return ok(serverProfile);
        }
        if (key == 'GET /me') return ok(serverProfile);
        return ok({});
      }),
    );
    return ProviderContainer(overrides: [prefsProvider.overrideWithValue(p), contentProvider.overrideWithValue(content)]);
  }

  Iterable<http.Request> patches() => calls.where((r) => r.method == 'PATCH' && r.url.path.endsWith('/me'));

  group('what is uploaded', () {
    test('a fresh install with the demo profile has nothing to upload', () async {
      final c = await container();
      addTearDown(c.dispose);
      expect(c.read(userProvider).city, mockUser.city, reason: 'the demo profile is still what a guest sees');
      expect(c.read(userProvider.notifier).typedProfile(), isEmpty);
    });

    test('saving the edit screen with one changed field marks only that field, not the demo values next to it', () async {
      final c = await container();
      addTearDown(c.dispose);
      final u = c.read(userProvider);
      // The edit screen passes every field, including the ones that still hold demo values.
      c.read(userProvider.notifier).edit(name: 'Asha Rao', handle: u.handle, city: u.city, bio: u.bio, college: u.college, email: u.email, phone: u.phone);
      expect(c.read(userProvider.notifier).typedProfile(), {'name': 'Asha Rao'});
    });

    test('a field the learner really typed is sent; once uploaded it is no longer pending', () async {
      final c = await container();
      addTearDown(c.dispose);
      final n = c.read(userProvider.notifier);
      n.edit(city: 'Chennai');
      expect(n.typedProfile(), {'city': 'Chennai'});
      n.edit(city: 'Madurai'); // changed again while the first upload was in flight
      n.markUploaded({'city': 'Chennai'});
      expect(n.typedProfile(), {'city': 'Madurai'}, reason: 'a newer edit is not forgotten');
      n.markUploaded({'city': 'Madurai'});
      expect(n.typedProfile(), isEmpty);
    });

    testWidgets('LearnerSync with the demo profile sends nothing and creates no account', (t) async {
      final c = await container();
      addTearDown(c.dispose);
      await t.pumpWidget(UncontrolledProviderScope(container: c, child: const LearnerSync(child: SizedBox())));
      await t.pump(const Duration(seconds: 5));
      expect(calls, isEmpty);
    });

    testWidgets('LearnerSync uploads only the typed field, never the demo city, college, bio or phone', (t) async {
      final c = await container();
      addTearDown(c.dispose);
      await t.pumpWidget(UncontrolledProviderScope(container: c, child: const LearnerSync(child: SizedBox())));
      c.read(userProvider.notifier).edit(name: 'Asha Rao');
      await t.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await t.pump(const Duration(seconds: 3));
      await t.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await t.pump(const Duration(seconds: 1));
      final sent = patches().map((r) => jsonDecode(r.body) as Map).toList();
      expect(sent, [
        {'name': 'Asha Rao'}
      ]);
      final everything = calls.map((r) => r.body).join(' ');
      for (final v in [mockUser.city, mockUser.college, mockUser.bio, mockUser.phone]) {
        expect(everything.contains(v), isFalse, reason: 'demo value "$v" must never be sent');
      }
      expect(c.read(userProvider.notifier).typedProfile(), isEmpty);
    });
  });

  group('a signed-in learner', () {
    test('a new account starts empty: no demo city, college, bio, phone, name or handle', () async {
      final c = await container();
      addTearDown(c.dispose);
      c.read(userProvider.notifier).startAccount(name: ' Asha Rao ', email: 'a@example.com');
      final u = c.read(userProvider);
      expect([u.name, u.email], ['Asha Rao', 'a@example.com']);
      expect([u.handle, u.city, u.college, u.bio, u.phone, u.joined], ['', '', '', '', '', '']);
      expect(c.read(userProvider.notifier).typedProfile(), isEmpty);
      for (final v in demo) {
        expect([u.name, u.handle, u.city, u.college, u.bio, u.phone].contains(v), isFalse);
      }
    });

    test('without a name the placeholder is used, never the demo name', () async {
      final c = await container();
      addTearDown(c.dispose);
      c.read(userProvider.notifier).startAccount();
      expect(c.read(userProvider).name, UserNotifier.defaultName);
    });

    test('the server profile replaces the local one, empty fields included', () async {
      final c = await container();
      addTearDown(c.dispose);
      final n = c.read(userProvider.notifier);
      expect(n.adoptServerProfile({'name': 'Asha Rao', 'handle': '@asha', 'city': '', 'college': 'NLSIU', 'bio': '', 'phone': '', 'email': 'a@example.com', 'joined': 'Dec 2026'}), isTrue);
      final u = c.read(userProvider);
      expect([u.name, u.handle, u.city, u.college, u.bio, u.phone, u.joined], ['Asha Rao', '@asha', '', 'NLSIU', '', '', 'Dec 2026']);
    });

    test('edits waiting to upload are not overwritten by the server copy', () async {
      final c = await container();
      addTearDown(c.dispose);
      final n = c.read(userProvider.notifier);
      n.startAccount(name: 'Asha Rao');
      n.edit(city: 'Chennai');
      expect(n.adoptServerProfile({'name': 'Asha Rao', 'city': ''}), isFalse);
      expect(c.read(userProvider).city, 'Chennai');
    });

    test('after a restart a signed-in learner with no saved profile gets an empty one, not the demo one', () async {
      final c = await container();
      addTearDown(c.dispose);
      await BackendAuth.instance.signIn('a@example.com', 'x');
      final c2 = ProviderContainer(overrides: [prefsProvider.overrideWithValue(c.read(prefsProvider)), contentProvider.overrideWithValue(content)]);
      addTearDown(c2.dispose);
      final u = c2.read(userProvider);
      expect([u.city, u.college, u.bio, u.phone], ['', '', '', '']);
      expect(u.email, 'a@example.com');
    });
  });

  group('sign-in and registration read the profile from the server', () {
    Future<ProviderContainer> open(WidgetTester t, String route) async {
      final c = await container();
      t.view.physicalSize = const Size(430, 932);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      addTearDown(c.dispose);
      await t.pumpWidget(UncontrolledProviderScope(container: c, child: NyayaKuralApp(router: createRouter(initialLocation: route))));
      await t.pump(const Duration(milliseconds: 600));
      return c;
    }

    Future<void> type(WidgetTester t, int field, String text) async {
      await t.enterText(find.byType(EditableText).at(field), text);
      await t.pump();
    }

    Future<void> tap(WidgetTester t, String label) async {
      await t.tap(find.text(label).first);
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 300));
    }

    testWidgets('registering: the profile is pulled from the server and the demo values never appear or leave', (t) async {
      final c = await open(t, R.signUp);
      await type(t, 0, 'Asha Rao');
      await type(t, 1, 'a@example.com');
      await type(t, 2, 'Long-enough-1!');
      // The backend stored the name at registration and has nothing else for this new account.
      serverProfile = {'name': 'Asha Rao', 'handle': '', 'city': '', 'college': '', 'bio': '', 'phone': '', 'email': 'a@example.com', 'joined': 'Dec 2026'};
      await tap(t, 'Create account');
      await t.pump(const Duration(seconds: 1));

      expect(BackendAuth.instance.signedIn, isTrue);
      expect(calls.any((r) => r.method == 'GET' && r.url.path.endsWith('/me')), isTrue, reason: 'the profile is pulled after registering, as after signing in');
      final u = c.read(userProvider);
      expect([u.name, u.city, u.college, u.bio, u.phone, u.joined], ['Asha Rao', '', '', '', '', 'Dec 2026']);
      // The only thing the app itself will upload is what the learner typed: the name (already on the server) and the handle derived from it.
      final typed = c.read(userProvider.notifier).typedProfile();
      expect(typed.keys.toSet().difference({'handle'}), isEmpty);
      final everything = calls.map((r) => r.body).join(' ');
      for (final v in [mockUser.city, mockUser.college, mockUser.bio, mockUser.phone]) {
        expect(everything.contains(v), isFalse);
      }
    });

    testWidgets('signing in: the server profile replaces the demo one, even where the server value is empty', (t) async {
      final c = await open(t, R.signIn);
      serverProfile = {'name': 'Asha Rao', 'handle': '@asha', 'city': '', 'college': '', 'bio': '', 'phone': '', 'joined': 'Dec 2026'};
      await type(t, 0, 'a@example.com');
      await type(t, 1, 'secret-pw');
      await tap(t, 'Sign in');
      await t.pump(const Duration(seconds: 1));
      final u = c.read(userProvider);
      expect([u.name, u.handle, u.city, u.college, u.bio, u.phone], ['Asha Rao', '@asha', '', '', '', '']);
      expect(patches(), isEmpty, reason: 'signing in never writes the profile');
    });

    testWidgets('signing in while the server is unreachable shows an empty profile, not the demo one', (t) async {
      final c = await open(t, R.signIn);
      BackendAuth.instance = BackendAuth(
        store: MemoryTokenStore(),
        baseUrl: 'http://api.test/api/v1',
        client: MockClient((req) async => req.url.path.endsWith('/auth/login') ? ok(session()) : throw http.ClientException('offline')),
      );
      await type(t, 0, 'a@example.com');
      await type(t, 1, 'secret-pw');
      await tap(t, 'Sign in');
      await t.pump(const Duration(seconds: 1));
      final u = c.read(userProvider);
      expect([u.city, u.college, u.bio, u.phone], ['', '', '', '']);
    });
  });
}
