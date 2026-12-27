import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nyaya_kural/app/app.dart';
import 'package:nyaya_kural/app/router.dart';
import 'package:nyaya_kural/app/routes.dart';
import 'package:nyaya_kural/data/remote/backend_auth.dart';
import 'package:nyaya_kural/data/repositories/content_source.dart';
import 'package:nyaya_kural/state/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final content = const MockContentSource().loadSync();

  Future<void> open(WidgetTester t, String route, {bool production = true, String settings = '{"onboarded":true}'}) async {
    SharedPreferences.setMockInitialValues({'settings_v1': settings});
    final p = await SharedPreferences.getInstance();
    BackendAuth.instance = BackendAuth();
    t.view.physicalSize = const Size(430, 932);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      key: UniqueKey(),
      overrides: [prefsProvider.overrideWithValue(p), contentProvider.overrideWithValue(content), noDemoDataProvider.overrideWith((ref) => production)],
      child: NyayaKuralApp(router: createRouter(initialLocation: route)),
    ));
    await t.pump(const Duration(milliseconds: 600));
  }

  testWidgets('production: profile and arena ask a visitor without an account to sign in', (t) async {
    for (final r in [R.profile, R.arena]) {
      await open(t, r);
      expect(find.text('Sign in to continue'), findsOneWidget, reason: r);
      expect(find.text('Create an account'), findsOneWidget);
    }
  });

  testWidgets('development build keeps the sample profile (no gate)', (t) async {
    await open(t, R.profile, production: false);
    expect(find.text('Sign in to continue'), findsNothing);
  });

  testWidgets('sign-in screen has no Google button; email and password sign-in is still there', (t) async {
    await open(t, R.signIn);
    expect(find.text('Continue with Google'), findsNothing);
    expect(find.textContaining('Google'), findsNothing);
    expect(find.text('Sign in'), findsWidgets);
    expect(find.text('Forgot password?'), findsOneWidget);
  });

  testWidgets('sign-up screen has no Google button', (t) async {
    await open(t, R.signUp);
    expect(find.textContaining('Google'), findsNothing);
    expect(find.text('Create account'), findsOneWidget);
  });

  testWidgets('first-win screen offers phone and email only (no Google)', (t) async {
    await open(t, R.firstWin);
    expect(find.text('Continue with Google'), findsNothing);
    expect(find.text('Continue with phone number'), findsOneWidget);
    expect(find.text('Sign up with email'), findsOneWidget);
  });

  testWidgets('first-win screen has no "Skip for now": registering or signing in is required', (t) async {
    await open(t, R.firstWin);
    expect(find.text('Skip for now'), findsNothing);
    expect(find.text('Continue with phone number'), findsOneWidget);
    expect(find.text('Sign up with email'), findsOneWidget);
  });

  testWidgets('"Just curious" is not asked when its exam is', (t) async {
    await open(t, R.plan, settings: '{"onboarded":false,"goalId":"me"}');
    expect(find.text('When is your exam?'), findsNothing);
    expect(find.text('Daily goal'), findsOneWidget);
  });

  testWidgets('an exam goal is asked for its exam date', (t) async {
    await open(t, R.plan, settings: '{"onboarded":false,"goalId":"clat"}');
    expect(find.text('When is your exam?'), findsOneWidget);
  });
}
