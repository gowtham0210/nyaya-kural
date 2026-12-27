import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nyaya_kural/app/app.dart';
import 'package:nyaya_kural/app/router.dart';
import 'package:nyaya_kural/app/routes.dart';
import 'package:nyaya_kural/data/repositories/content_source.dart';
import 'package:nyaya_kural/state/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('after the daily goal is done, Home still offers Continue learning and Full path', (t) async {
    SharedPreferences.setMockInitialValues({'settings_v1': '{"onboarded":true,"signedIn":true,"homeDemo":${HomeDemo.goalDone.index}}'});
    final prefs = await SharedPreferences.getInstance();
    t.view.physicalSize = const Size(430, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [prefsProvider.overrideWithValue(prefs), contentProvider.overrideWithValue(const MockContentSource().loadSync())],
      child: NyayaKuralApp(router: createRouter(initialLocation: R.home)),
    ));
    await t.pump(const Duration(milliseconds: 800));
    expect(find.text('Daily goal complete'), findsOneWidget);
    expect(find.text('Continue learning'), findsOneWidget);
    expect(find.text('Full path'), findsOneWidget);
    expect(find.text('Keep the momentum'), findsOneWidget);
  });
}
