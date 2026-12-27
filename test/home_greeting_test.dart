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
  testWidgets('Home greets the learner by name, with no exam name and no days-to-exam countdown', (t) async {
    SharedPreferences.setMockInitialValues({'settings_v1': '{"onboarded":true,"signedIn":true,"goalId":"aibe","goalChosen":true,"examDays":52,"homeDemo":${HomeDemo.normal.index}}'});
    final prefs = await SharedPreferences.getInstance();
    t.view.physicalSize = const Size(430, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [prefsProvider.overrideWithValue(prefs), contentProvider.overrideWithValue(const MockContentSource().loadSync())],
      child: NyayaKuralApp(router: createRouter(initialLocation: R.home)),
    ));
    await t.pump(const Duration(milliseconds: 800));
    expect(find.textContaining(RegExp('Good (morning|afternoon|evening),')), findsOneWidget);
    expect(find.textContaining('days to exam'), findsNothing);
    expect(find.textContaining('AIBE goal'), findsNothing);
    expect(find.textContaining('52 days'), findsNothing);
  });
}
