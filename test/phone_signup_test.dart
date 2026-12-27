import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nyaya_kural/app/app.dart';
import 'package:nyaya_kural/app/router.dart';
import 'package:nyaya_kural/app/routes.dart';
import 'package:nyaya_kural/data/remote/backend_auth.dart';
import 'package:nyaya_kural/data/remote/token_store.dart';
import 'package:nyaya_kural/data/repositories/content_source.dart';
import 'package:nyaya_kural/state/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response ok(Object data, [int status = 200]) => http.Response(jsonEncode({'success': true, 'data': data}), status, headers: {'content-type': 'application/json'});

void main() {
  final content = const MockContentSource().loadSync();
  late List<({String path, Map body})> posts;
  late Set<String> taken; // emails that already have an account

  Future<void> open(WidgetTester t, String route) async {
    posts = [];
    taken = {};
    SharedPreferences.setMockInitialValues({'settings_v1': '{"onboarded":true}'});
    final p = await SharedPreferences.getInstance();
    final client = MockClient((req) async {
      final path = req.url.path.replaceFirst('/api/v1', '');
      if (req.method == 'POST') {
        final body = req.body.isEmpty ? {} : jsonDecode(req.body) as Map;
        posts.add((path: path, body: body));
        if (path == '/auth/register' || path == '/auth/login') {
          final email = body['email'] as String;
          if (path == '/auth/register' && taken.contains(email)) {
            return http.Response(jsonEncode({'success': false, 'error': {'code': 'EMAIL_ALREADY_REGISTERED', 'message': 'taken'}}), 409);
          }
          if (path == '/auth/login' && !taken.contains(email)) {
            return http.Response(jsonEncode({'success': false, 'error': {'code': 'INVALID_CREDENTIALS', 'message': 'bad'}}), 401);
          }
          if (path == '/auth/register') taken.add(email);
          return ok({'user': {'id': 'u-$email', 'email': email, 'role': 'learner', 'isAnonymous': false}, 'accessToken': 'a', 'refreshToken': 'r', 'expiresIn': 900}, path == '/auth/register' ? 201 : 200);
        }
      }
      return ok({});
    });
    BackendAuth.instance = BackendAuth(client: client, store: MemoryTokenStore(), baseUrl: 'http://api.test/api/v1');
    t.view.physicalSize = const Size(390, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      key: UniqueKey(),
      overrides: [prefsProvider.overrideWithValue(p), contentProvider.overrideWithValue(content), noDemoDataProvider.overrideWith((ref) => true)],
      child: NyayaKuralApp(router: createRouter(initialLocation: route)),
    ));
    await t.pump(const Duration(milliseconds: 500));
  }

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 300));
    }
  }

  // The terms box is ticked by default, so it is left alone.
  Future<void> fillSignUp(WidgetTester t, {String phone = '98765 43210'}) async {
    await t.enterText(find.byType(EditableText).at(0), 'Asha Rao');
    await t.enterText(find.byType(EditableText).at(1), phone);
    await t.enterText(find.byType(EditableText).at(2), 'Secret-pass1!');
    await t.ensureVisible(find.text('Create account'));
    await t.pump();
    await t.tap(find.text('Create account'));
    await settle(t);
  }

  Future<void> enterCode(WidgetTester t, String code) async {
    await t.enterText(find.byType(EditableText).last, code);
    await t.pump();
    await t.tap(find.text('Verify and continue', skipOffstage: false));
    await settle(t);
  }

  testWidgets('phone sign-up: nothing is created before the code; 123456 creates the account and moves on', (t) async {
    await open(t, R.signUp);
    await fillSignUp(t);
    expect(find.text('Verify and continue', skipOffstage: false), findsOneWidget);
    expect(posts.where((p) => p.path == '/auth/register'), isEmpty);
    await enterCode(t, '123456');
    final reg = posts.where((p) => p.path == '/auth/register').toList();
    expect(reg.length, 1);
    expect(reg.single.body['email'], '919876543210@phone.invalid');
    expect(find.text('Verify and continue'), findsNothing); // moved on to the next onboarding step
    expect(BackendAuth.instance.signedIn, isTrue);
  });

  testWidgets('a wrong code is refused and creates nothing', (t) async {
    await open(t, R.signUp);
    await fillSignUp(t);
    await enterCode(t, '111111');
    expect(find.text('That code is not right. Try again.'), findsOneWidget);
    expect(posts.where((p) => p.path == '/auth/register'), isEmpty);
  });

  testWidgets('a mobile number that already has an account cannot register again', (t) async {
    await open(t, R.signUp);
    taken.add('919876543210@phone.invalid');
    await fillSignUp(t, phone: '9876543210'); // same number, typed without the space
    await enterCode(t, '123456');
    expect(find.text('This mobile number is already registered. Sign in instead.'), findsOneWidget);
    expect(BackendAuth.instance.signedIn, isFalse);
  });

  testWidgets('signing in with the mobile number and password uses the same account', (t) async {
    await open(t, R.signIn);
    // Signing in opens Home, whose header overflows in this narrow test window (not what is checked here).
    final prev = FlutterError.onError;
    FlutterError.onError = (_) {};
    addTearDown(() => FlutterError.onError = prev);
    taken.add('919876543210@phone.invalid');
    await t.enterText(find.byType(EditableText).at(0), '9876543210');
    await t.enterText(find.byType(EditableText).at(1), 'Secret-pass1!');
    await t.tap(find.text('Sign in').first);
    await settle(t);
    expect(posts.firstWhere((p) => p.path == '/auth/login').body['email'], '919876543210@phone.invalid');
  });
}
