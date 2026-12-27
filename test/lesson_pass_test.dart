import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:nyaya_kural/app/app.dart';
import 'package:nyaya_kural/app/router.dart';
import 'package:nyaya_kural/app/routes.dart';
import 'package:nyaya_kural/data/repositories/content_source.dart';
import 'package:nyaya_kural/state/app_state.dart';
import 'package:nyaya_kural/state/lesson_pass.dart';
import 'package:nyaya_kural/state/progress_state.dart';
import 'package:nyaya_kural/state/quiz_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Fixed extends QuizController {
  _Fixed(this.fixed);
  final QuizState fixed;
  @override
  QuizState? build() => fixed;
}

QuizState lessonRun(int total, int right, {QuizKind kind = QuizKind.lesson}) => QuizState(
      config: QuizConfig(kind: kind, title: 'Level 1', chip: 'x', questionIds: [for (var i = 0; i < total; i++) 'q$i'], lessonId: 'les-1'),
      finished: true,
      records: [for (var i = 0; i < total; i++) AnswerRecord(questionId: 'q$i', chosen: 0, correct: i < right, xp: i < right ? 10 : 0)],
    );

/// Leaves the screen and lets the celebration's timers run out.
Future<void> leave(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 10));
}

void main() {
  group('the pass mark is half of the level\'s marks, worked out from the level', () {
    test('rounds up and is never a fixed number', () {
      expect(lessonRequiredMarks(1), 1);
      expect(lessonRequiredMarks(2), 1);
      expect(lessonRequiredMarks(3), 2);
      expect(lessonRequiredMarks(4), 2);
      expect(lessonRequiredMarks(5), 3);
      expect(lessonRequiredMarks(10), 5);
      expect(lessonRequiredMarks(20), 10);
      expect(lessonRequiredMarks(7, percent: 60), 5);
    });

    test('passed or not', () {
      expect(lessonPassed(scored: 2, totalMarks: 5), isFalse);
      expect(lessonPassed(scored: 3, totalMarks: 5), isTrue);
      expect(lessonPassed(scored: 5, totalMarks: 10), isTrue, reason: 'exactly 50% passes');
      expect(lessonPassed(scored: 4, totalMarks: 10), isFalse);
      expect(lessonPassed(scored: 0, totalMarks: 0), isFalse, reason: 'nothing to answer is never a pass');
    });
  });

  group('the quiz state', () {
    test('marks and the verdict follow the questions of this level', () {
      final s = lessonRun(5, 2);
      expect((s.marksAvailable, s.marksScored, s.marksRequired, s.passed), (5, 2, 3, false));
      final t = lessonRun(5, 3);
      expect((t.marksScored, t.passed), (3, true));
      final u = lessonRun(8, 4);
      expect((u.marksRequired, u.passed), (4, true));
    });

    test('other kinds of quiz are not held to the lesson pass mark', () {
      expect(lessonRun(5, 0, kind: QuizKind.daily).passed, isTrue);
      expect(lessonRun(5, 0, kind: QuizKind.daily).isLesson, isFalse);
    });
  });

  group('the result screen', () {
    Future<ProviderContainer> open(WidgetTester t, QuizState s) async {
      SharedPreferences.setMockInitialValues({'settings_v1': '{"onboarded":true,"signedIn":true}'});
      final p = await SharedPreferences.getInstance();
      t.view.physicalSize = const Size(430, 1800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final c = ProviderContainer(overrides: <Override>[prefsProvider.overrideWithValue(p), contentProvider.overrideWithValue(const MockContentSource().loadSync()), quizProvider.overrideWith(() => _Fixed(s))]);
      addTearDown(c.dispose);
      await t.pumpWidget(UncontrolledProviderScope(container: c, child: NyayaKuralApp(router: createRouter(initialLocation: R.quizResult))));
      addTearDown(() async {
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 10));
      });
      await t.pump(const Duration(milliseconds: 900));
      return c;
    }

    testWidgets('below the pass mark: says so, shows the score and what was needed, offers a retry', (t) async {
      await open(t, lessonRun(5, 2));
      expect(find.text('Not passed yet'), findsOneWidget);
      expect(find.byKey(const Key('lesson-pass-card')), findsOneWidget);
      expect(find.byKey(const Key('lesson-score')), findsOneWidget);
      expect(find.byKey(const Key('lesson-required')), findsOneWidget);
      expect(find.textContaining('2 / 5'), findsWidgets);
      expect(find.textContaining('3 / 5'), findsWidgets, reason: 'the marks needed');
      expect(find.text('Retry level'), findsOneWidget);
    });

    testWidgets('at the pass mark: no \'not passed\' message and no retry', (t) async {
      await open(t, lessonRun(5, 3));
      expect(find.text('Not passed yet'), findsNothing);
      expect(find.text('Retry level'), findsNothing);
      expect(find.text('Continue'), findsOneWidget);
      await leave(t);
    });

    testWidgets('a failed level does not unlock the next one', (t) async {
      final c = await open(t, lessonRun(5, 2));
      expect(c.read(progressProvider).completedLessons, isNot(contains('les-1')));
    });

    testWidgets('a passed level is recorded', (t) async {
      final c = await open(t, lessonRun(5, 4));
      expect(c.read(progressProvider).completedLessons, contains('les-1'));
      await leave(t);
    });
  });
}
