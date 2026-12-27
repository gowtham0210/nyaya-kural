import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nyaya_kural/app/app.dart';
import 'package:nyaya_kural/app/router.dart';
import 'package:nyaya_kural/data/repositories/content_source.dart';
import 'package:nyaya_kural/features/home/reward_chest.dart';
import 'package:nyaya_kural/state/app_state.dart';
import 'package:nyaya_kural/state/progress_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<ProviderContainer> open(WidgetTester t) async {
    SharedPreferences.setMockInitialValues({'settings_v1': '{"onboarded":true,"signedIn":true,"sound":false,"haptics":false}'});
    final prefs = await SharedPreferences.getInstance();
    final content = const MockContentSource().loadSync();
    t.view.physicalSize = const Size(430, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [prefsProvider.overrideWithValue(prefs), contentProvider.overrideWithValue(content)],
      child: NyayaKuralApp(router: createRouter(initialLocation: '/learn/bns-body')),
    ));
    await t.pump(const Duration(milliseconds: 1500));
    return ProviderScope.containerOf(t.element(find.byType(NyayaKuralApp)));
  }

  Future<void> finishAllLessons(WidgetTester t, ProviderContainer c) async {
    final ch = const MockContentSource().loadSync().chapter('bns-body')!;
    for (final l in ch.lessons) {
      if (!c.read(progressProvider).completedLessons.contains(l.id)) c.read(progressProvider.notifier).finishQuiz(correct: 5, total: 5, xp: 20, lessonId: l.id, applyTotals: false);
    }
    await t.pump();
    for (var i = 0; i < 40; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('the chest is locked while lessons are left, and tapping it only explains why', (t) async {
    final c = await open(t);
    final n = const MockContentSource().loadSync().chapter('bns-body')!.lessons.length;
    expect(find.text('Finish all $n lessons to open'), findsOneWidget);
    final coins = c.read(userProvider).coins;
    await t.tap(find.byKey(const ValueKey('chapter-chest')));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Finish all $n lessons to open this chest'), findsOneWidget);
    expect(find.byType(ChestOpenDialog), findsNothing);
    expect(c.read(userProvider).coins, coins);
    await t.pump(const Duration(seconds: 4));
  });

  testWidgets('after the last lesson the chest opens once, pays its coins once, and stays opened', (t) async {
    final c = await open(t);
    await finishAllLessons(t, c);
    expect(find.text('Tap to open your reward'), findsOneWidget);
    final coins = c.read(userProvider).coins;

    await t.tap(find.byKey(const ValueKey('chapter-chest')));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byType(ChestOpenDialog), findsOneWidget);
    expect(c.read(userProvider).coins, coins, reason: 'coins are paid when Collect is tapped');
    await t.pump(const Duration(milliseconds: 100)); // the opening animation starts on its first frame
    await t.pump(const Duration(milliseconds: 2200));
    await t.tap(find.text('Collect'));
    await t.pump(const Duration(milliseconds: 600));

    expect(c.read(userProvider).coins, coins + chapterChestCoins);
    expect(c.read(progressProvider).claimedChests, contains('bns-body'));
    expect(find.text('Chest opened'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('chapter-chest')));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byType(ChestOpenDialog), findsNothing);
    expect(find.text('You already opened this chest'), findsOneWidget);
    expect(c.read(userProvider).coins, coins + chapterChestCoins, reason: 'never paid twice');
    await t.pump(const Duration(seconds: 4));
  });

  test('claiming a chapter chest is one-time and survives a save and reload', () {
    final p = const Progress(claimedChests: {'a'});
    final back = Progress.fromJson(p.toJson(), sameDay: false);
    expect(back.claimedChests, {'a'}, reason: 'not cleared by a new day');
  });
}
