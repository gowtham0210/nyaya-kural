import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nyaya_kural/app/routes.dart';
import 'package:nyaya_kural/core/theme/app_theme.dart';
import 'package:nyaya_kural/data/repositories/content_source.dart';
import 'package:nyaya_kural/features/quiz/quiz_plans.dart';
import 'package:nyaya_kural/state/account.dart';
import 'package:nyaya_kural/state/app_state.dart';
import 'package:nyaya_kural/state/learning_path.dart';
import 'package:nyaya_kural/state/progress_state.dart';
import 'package:nyaya_kural/state/quiz_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'back_navigation_test.dart' show boot, where;

class _SignedIn extends AccountIdNotifier {
  @override
  String build() => 'u-1';
}

void main() {
  final content = const MockContentSource().loadSync();
  final chapters = pathChapters(content);
  final first = chapters[0];
  final second = chapters[1];
  final all = [for (final ch in chapters) ...ch.lessons];

  Set<String> open(Set<String> done) => {for (final l in all) if (lessonUnlocked(content, done, l.id)) l.id};

  group('the progression rule', () {
    test('a new learner can start only the first lesson', () {
      expect(open({}), {first.lessons[0].id});
    });

    test('completing the first lesson unlocks only the next one, and the first stays open', () {
      expect(open({first.lessons[0].id}), {first.lessons[0].id, first.lessons[1].id});
    });

    test('the third lesson is locked until the second is completed', () {
      expect(open({first.lessons[0].id}), isNot(contains(first.lessons[2].id)));
      expect(open({first.lessons[0].id, first.lessons[1].id}), contains(first.lessons[2].id));
    });

    test('the next chapter is locked until every lesson of the current one is completed', () {
      final allButLast = {for (final l in first.lessons.take(first.lessons.length - 1)) l.id};
      expect(chapterUnlocked(content, allButLast, second), isFalse);
      final done = {for (final l in first.lessons) l.id};
      expect(chapterUnlocked(content, done, second), isTrue);
      expect(open(done), {...done, second.lessons[0].id});
    });

    test('completed lessons stay open however far the learner goes', () {
      final done = {for (final l in all) l.id};
      expect(open(done), done);
    });
  });

  test('restarting the app keeps progress and does not unlock anything more', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    ProviderContainer launch() => ProviderContainer(overrides: [
          prefsProvider.overrideWithValue(prefs),
          contentProvider.overrideWithValue(content),
          accountIdProvider.overrideWith(_SignedIn.new),
          noDemoDataProvider.overrideWithValue(true),
        ]);

    final before = launch();
    before.read(progressProvider.notifier).finishQuiz(correct: 5, total: 5, xp: 0, lessonId: first.lessons[0].id, applyTotals: false);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    before.dispose();

    final after = launch();
    addTearDown(after.dispose);
    final done = after.read(progressProvider).completedLessons;
    expect(done, {first.lessons[0].id});
    expect(open(done), {first.lessons[0].id, first.lessons[1].id});
  });

  testWidgets('no entry point can start a locked lesson', (t) async {
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(overrides: [prefsProvider.overrideWithValue(prefs), contentProvider.overrideWithValue(content), noDemoDataProvider.overrideWithValue(true)]);
    addTearDown(c.dispose);
    await t.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Consumer(builder: (context, ref, _) => TextButton(onPressed: () => launchQuiz(context, ref, QuizPlans.lesson(content, second.lessons.first)), child: const Text('go'))),
        ),
      ),
    ));
    await t.tap(find.text('go'));
    await t.pump(const Duration(milliseconds: 300));
    expect(c.read(quizProvider), isNull, reason: 'the quiz was never started');
    expect(find.text(lockedLessonMessage), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('going straight to a locked chapter opens nothing from it', (t) async {
    final r = await boot(t, R.home, []);
    r.go(R.chapter(second.id));
    for (var i = 0; i < 3; i++) {
      await t.pump(const Duration(seconds: 1));
    }
    await t.tap(find.byKey(Key('lesson-node-${second.lessons.first.id}')));
    await t.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('Start lesson'), findsNothing);
    expect(find.text(lockedLessonMessage), findsOneWidget);
    expect(where(r), R.chapter(second.id), reason: 'no navigation to a quiz');
    await t.pump(const Duration(seconds: 5));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('a locked chapter on the Path does not open', (t) async {
    final r = await boot(t, R.path, []);
    final sign = find.byKey(Key('path-chapter-${second.id}'));
    await t.ensureVisible(sign);
    await t.pump(const Duration(milliseconds: 600));
    await t.tap(sign);
    await t.pump(const Duration(milliseconds: 600));
    expect(where(r), R.path);
    await t.pump(const Duration(seconds: 5));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });
}
