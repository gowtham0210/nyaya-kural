import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nyaya_kural/app/routes.dart';
import 'package:nyaya_kural/data/repositories/content_source.dart';
import 'package:nyaya_kural/features/learn/path_scenery.dart';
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

  testWidgets('Path is a level map with a trophy and no leaderboard card', (t) async {
    final r = await boot(t, R.home, []);
    await t.tap(find.text('Path').last);
    await t.pump(const Duration(milliseconds: 600));
    expect(where(r), R.path);
    expect(find.text('Learning path'), findsOneWidget);
    expect(find.byKey(const Key('path-trophy')), findsOneWidget);
    expect(find.text('ARENA & LEADERBOARD'), findsNothing);
    expect(find.text('Explore Arena'), findsNothing);
    // One stop for every lesson and one chest for every chapter.
    for (final ch in content.chapters.where((c) => c.lessons.isNotEmpty)) {
      for (final l in ch.lessons) {
        expect(find.byKey(Key('path-stop-${l.id}')), findsOneWidget);
      }
      expect(find.byKey(Key('path-stop-${ch.id}-chest')), findsOneWidget);
    }
    // The learner is marked once, and the road climbs: a chapter's first lesson is below its second.
    expect(find.byKey(const Key('path-you')), findsOneWidget);
    final lessons = content.chapters.first.lessons;
    expect(t.getCenter(find.byKey(Key('path-stop-${lessons[0].id}'))).dy, greaterThan(t.getCenter(find.byKey(Key('path-stop-${lessons[1].id}'))).dy));
    await t.pump(const Duration(seconds: 2));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });

  test('the scenery uses every picture at most once, and objects keep clear of the road, cards and each other', () {
    for (final (width, height) in [(360.0, 1800.0), (430.0, 3200.0), (800.0, 6000.0)]) {
      final road = [for (var y = 0.0; y < height; y += 10) Offset(width / 2 + 100 * (y % 660 < 330 ? (y % 330) / 165 - 1 : 1 - (y % 330) / 165), y)];
      final cards = [for (var y = 300.0; y < height; y += 700) Rect.fromLTWH(16, y, width - 32, 96)];
      final all = placeScenery(road: road, width: width, height: height, cards: cards);
      final names = [for (final o in all) o.name];
      expect(names.toSet().length, names.length, reason: 'no picture is repeated');
      final objects = [for (final o in all) if (!o.backdrop) o.rect];
      expect(objects.length, greaterThanOrEqualTo(6), reason: 'a ${width}x$height map is richly filled');
      for (var i = 0; i < objects.length; i++) {
        expect(cards.any(objects[i].overlaps), isFalse);
        expect(road.any((p) => objects[i].deflate(2).contains(p)), isFalse, reason: 'never over the road');
        expect(objects.skip(i + 1).any(objects[i].overlaps), isFalse);
      }
    }
  });

  testWidgets('a chapter on the Path opens that chapter\'s lesson path', (t) async {
    final r = await boot(t, R.path, []);
    final id = content.chapters.first.id;
    final card = find.byKey(Key('path-chapter-$id'));
    await t.ensureVisible(card);
    await t.pump(const Duration(milliseconds: 600));
    await t.tap(card);
    await t.pump(const Duration(milliseconds: 600));
    expect(where(r), R.chapter(id));
    await t.pump(const Duration(seconds: 2));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('the trophy opens the Arena every time, and back returns to Path', (t) async {
    final r = await boot(t, R.path, []);
    for (var i = 0; i < 2; i++) {
      await t.tap(find.byKey(const Key('path-trophy')));
      await t.pump(const Duration(milliseconds: 600));
      expect(where(r), R.arena);
      expect(find.text('All leagues'), findsOneWidget);
      await t.tap(find.byKey(const Key('title-back')));
      await t.pump(const Duration(milliseconds: 600));
      expect(where(r), R.path);
    }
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
