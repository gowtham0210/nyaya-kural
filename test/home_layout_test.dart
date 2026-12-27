import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nyaya_kural/app/app.dart';
import 'package:nyaya_kural/app/router.dart';
import 'package:nyaya_kural/app/routes.dart';
import 'package:nyaya_kural/data/repositories/content_source.dart';
import 'package:nyaya_kural/state/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Review items 2 and 3: Home no longer repeats what Practice already offers, and does not end in a block of empty space.
Future<void> leave(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 10));
}

void main() {
  Future<void> openHome(WidgetTester t) async {
    // Home's layout depends on the time of day (streak-at-risk after 6 pm), so the everyday one is pinned here.
    SharedPreferences.setMockInitialValues({'settings_v1': '{"onboarded":true,"signedIn":true,"homeDemo":${HomeDemo.normal.index}}'});
    final p = await SharedPreferences.getInstance();
    t.view.physicalSize = const Size(430, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final c = ProviderContainer(overrides: [prefsProvider.overrideWithValue(p), contentProvider.overrideWithValue(const MockContentSource().loadSync())]);
    addTearDown(c.dispose);
    await t.pumpWidget(UncontrolledProviderScope(container: c, child: NyayaKuralApp(router: createRouter(initialLocation: R.home))));
    await t.pump(const Duration(milliseconds: 900));
  }

  testWidgets('Home keeps one short quick-access row and no longer repeats Practice\'s tiles', (t) async {
    await openHome(t);
    final list = find.byType(Scrollable).first;
    await t.dragUntilVisible(find.text('Quick access'), list, const Offset(0, -300));
    expect(find.text('Quick access'), findsOneWidget);
    expect(find.text('Review mistakes'), findsOneWidget);
    expect(find.text('1v1 battle'), findsOneWidget);
    expect(find.text('Old → New law'), findsNothing);
    expect(find.text('Mock test'), findsNothing);
    expect(find.text('Law library'), findsNothing);
    expect(find.text('Quick practice'), findsNothing);
    await leave(t);
  });
}
