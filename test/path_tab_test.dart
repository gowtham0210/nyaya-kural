import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nyaya_kural/app/routes.dart';
import 'package:nyaya_kural/data/repositories/content_source.dart';
import 'package:nyaya_kural/state/app_state.dart' show HomeDemo;

import 'back_navigation_test.dart' show boot, where;

void main() {
  final content = const MockContentSource().loadSync();

  testWidgets('the bottom bar has Path in the centre and no Arena tab', (t) async {
    await boot(t, R.home, []);
    for (final label in ['Home', 'Practice', 'Path', 'Discover', 'Profile']) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    final nav = t.getRect(find.text('Path').last);
    expect((nav.center.dx - 215).abs(), lessThan(30), reason: 'Path sits in the middle (screen is 430 wide)');
    expect(find.text('Arena'), findsNothing, reason: 'Arena is no longer a tab');
    await t.pump(const Duration(seconds: 2));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('Path opens the full learning journey with the Arena banner on top', (t) async {
    final r = await boot(t, R.home, []);
    await t.tap(find.text('Path').last);
    await t.pump(const Duration(milliseconds: 600));
    expect(where(r), R.path);
    expect(find.text('Learning path'), findsOneWidget);
    expect(find.text('ARENA & LEADERBOARD'), findsOneWidget);
    expect(find.text('Explore Arena'), findsOneWidget);
    expect(find.text('Complete quizzes, earn XP and coins, and compete with other learners.'), findsOneWidget);
    // The banner is above the learning content.
    final banner = t.getTopLeft(find.byKey(const Key('path-arena-banner'))).dy;
    final firstChapter = t.getTopLeft(find.byKey(Key('path-chapter-${content.chapters.first.id}')).first).dy;
    expect(banner, lessThan(firstChapter));
    // Every real chapter is on the page (scroll to the first one to check it exists).
    await t.scrollUntilVisible(find.byKey(Key('path-chapter-${content.chapters.first.id}')), 200, scrollable: find.byType(Scrollable).first);
    expect(find.byKey(Key('path-chapter-${content.chapters.first.id}')), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('a chapter on the Path opens that chapter\'s lesson path', (t) async {
    final r = await boot(t, R.path, []);
    final id = content.chapters.first.id;
    final card = find.byKey(Key('path-chapter-$id'));
    await t.scrollUntilVisible(card, 200, scrollable: find.byType(Scrollable).first);
    await t.tap(card);
    await t.pump(const Duration(milliseconds: 600));
    expect(where(r), R.chapter(id));
    await t.pump(const Duration(seconds: 2));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('Explore Arena opens the existing Arena, with the leaderboard tab, and Path stays selected', (t) async {
    final r = await boot(t, R.path, []);
    await t.tap(find.byKey(const Key('path-explore-arena')));
    await t.pump(const Duration(milliseconds: 600));
    expect(where(r), R.arena);
    expect(find.text('This week'), findsWidgets, reason: 'the weekly leaderboard tab');
    expect(find.text('All leagues'), findsOneWidget);
    expect(find.text('Battles'), findsOneWidget);
    // Back arrow returns to Path.
    await t.tap(find.byKey(const Key('title-back')));
    await t.pump(const Duration(milliseconds: 600));
    expect(where(r), R.path);
    await t.pump(const Duration(seconds: 2));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('the old /learn address still works and lands on the Path', (t) async {
    final r = await boot(t, R.home, []);
    r.go(R.learn);
    await t.pump(const Duration(milliseconds: 600));
    expect(where(r), R.path);
    await t.pump(const Duration(seconds: 2));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('Home keeps its Daily Quiz and Continue learning; Full path goes to the Path tab', (t) async {
    // Home's layout depends on the time of day (streak-at-risk after 6 pm), so the everyday one is pinned here.
    final r = await boot(t, R.home, [], settings: '{"onboarded":true,"signedIn":true,"sound":false,"haptics":false,"homeDemo":${HomeDemo.normal.index}}');
    expect(find.text('Start daily quiz'), findsOneWidget);
    expect(find.text('Continue learning'), findsOneWidget);
    await t.tap(find.text('Full path'));
    await t.pump(const Duration(milliseconds: 600));
    expect(where(r), R.path);
    await t.pump(const Duration(seconds: 2));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });
}
