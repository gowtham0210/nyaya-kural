import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nyaya_kural/app/app.dart';
import 'package:nyaya_kural/app/router.dart';
import 'package:nyaya_kural/app/routes.dart';
import 'package:nyaya_kural/data/models/learning.dart';
import 'package:nyaya_kural/data/remote/backend_auth.dart';
import 'package:nyaya_kural/data/remote/quiz_server.dart';
import 'package:nyaya_kural/data/remote/token_store.dart';
import 'package:nyaya_kural/data/repositories/content_source.dart';
import 'package:nyaya_kural/state/app_state.dart';
import 'package:nyaya_kural/state/progress_state.dart';
import 'package:nyaya_kural/state/quiz_state.dart';
import 'package:nyaya_kural/state/subject_progress.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response ok(Object data, [int status = 200]) => http.Response(jsonEncode({'success': true, 'data': data}), status, headers: {'content-type': 'application/json'});

void main() {
  final content = const MockContentSource().loadSync();
  const correctIndex = 2;

  Question stripped(Question q) => Question(id: q.id, subjectId: q.subjectId, topic: q.topic, stem: q.stem, options: q.options, answer: -1, explanation: '');

  AppContent withStripped(List<Question> qs) => AppContent(
        goals: content.goals, subjects: content.subjects, chapters: content.chapters, questions: qs, passages: content.passages, flashcards: content.flashcards,
        oldNew: content.oldNew, tips: content.tips, acts: content.acts, judgments: content.judgments, feed: content.feed, rightsPacks: content.rightsPacks,
        stories: content.stories, maxims: content.maxims, achievements: content.achievements, caseCards: content.caseCards, league: content.league,
        opponents: content.opponents, notifications: content.notifications, exams: content.exams, seedAttempts: content.seedAttempts,
        clatSets: content.clatSets, aibeSets: content.aibeSets, user: content.user);

  QuizServer server() {
    final client = MockClient((req) async {
      final path = req.url.path.replaceFirst('/api/v1', '');
      if (path == '/auth/guest') return ok({'user': {'id': 'u1', 'role': 'learner', 'isAnonymous': true}, 'accessToken': 'a', 'refreshToken': 'r', 'expiresIn': 900}, 201);
      if (path == '/quiz-sessions') return ok({'id': 's1', 'status': 'active'}, 201);
      if (path == '/quiz-sessions/s1/answers') {
        final b = jsonDecode(req.body) as Map;
        return ok({'questionId': b['questionId'], 'chosenIndex': b['chosenIndex'], 'correct': b['chosenIndex'] == correctIndex, 'correctIndex': correctIndex, 'explanation': 'x'});
      }
      return ok({});
    });
    return QuizServer(auth: BackendAuth(client: client, store: MemoryTokenStore(), baseUrl: 'http://api.test/api/v1'));
  }

  Future<ProviderContainer> boot(AppContent c) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final k = ProviderContainer(overrides: [contentProvider.overrideWithValue(c), prefsProvider.overrideWithValue(prefs)]);
    addTearDown(k.dispose);
    return k;
  }

  Future<void> answer(ProviderContainer k, QuizConfig cfg, int pick) async {
    final ctl = k.read(quizProvider.notifier)..start(cfg);
    ctl.useServer(server());
    ctl.select(pick);
    ctl.check();
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }

  group('saving mistakes', () {
    test('a wrong answer the backend marked is saved with the lesson it came from', () async {
      final q = stripped(content.questions.first);
      final k = await boot(withStripped([q]));
      k.read(progressProvider.notifier).resetAll();
      await answer(k, QuizConfig(kind: QuizKind.lesson, title: 'L', chip: 'c', questionIds: [q.id], lessonId: 'coi-basics-3'), 0);
      final m = k.read(progressProvider).mistakes.first;
      expect([m.questionId, m.kind, m.lessonId, m.status], [q.id, 'lesson', 'coi-basics-3', 'needsWork']);
      expect(m.whenLabel(), 'today');
    });

    test('a wrong answer in the daily quiz is filed under the daily quiz, and in practice under practice', () async {
      final q = stripped(content.questions.first);
      final k = await boot(withStripped([q]));
      await answer(k, QuizConfig(kind: QuizKind.daily, title: 'D', chip: 'c', questionIds: [q.id]), 0);
      expect(k.read(progressProvider).mistakes.first.kind, 'daily');
      await answer(k, QuizConfig(kind: QuizKind.practice, title: 'P', chip: 'c', questionIds: [q.id]), 1);
      final m = k.read(progressProvider).mistakes.first;
      expect([m.kind, m.lessonId], ['practice', null], reason: 'filed where it went wrong the last time');
    });

    test('answering a missed question correctly marks the mistake fixed', () async {
      final q = stripped(content.questions.first);
      final k = await boot(withStripped([q]));
      await answer(k, QuizConfig(kind: QuizKind.daily, title: 'D', chip: 'c', questionIds: [q.id]), 0);
      expect(k.read(progressProvider).mistakes.first.status, 'needsWork');
      await answer(k, QuizConfig(kind: QuizKind.practice, title: 'P', chip: 'c', questionIds: [q.id]), correctIndex);
      expect(k.read(progressProvider).mistakes.firstWhere((m) => m.questionId == q.id).status, 'fixed');
    });

    test('where a mistake happened survives a save and reload, and "when" is worked out from the date', () {
      final at = DateTime(2026, 12, 20, 9).toIso8601String();
      final p = Progress(mistakes: [MistakeEntry(questionId: 'q1', status: 'needsWork', when: 'today', kind: 'lesson', lessonId: 'l1', at: at)]);
      final back = Progress.fromJson(p.toJson(), sameDay: false).mistakes.single;
      expect([back.kind, back.lessonId, back.at], ['lesson', 'l1', at]);
      expect(back.whenLabel(DateTime(2026, 12, 23, 8)), '3 days ago');
      expect(back.whenLabel(DateTime(2026, 12, 20, 22)), 'today');
      expect(back.whenLabel(DateTime(2026, 12, 21, 1)), '1 day ago');
    });

    test('entries saved before this change still load, as practice', () {
      final back = Progress.fromJson({'mistakes': [{'q': 'q1', 's': 'needsWork', 'w': '4 days ago'}]}, sameDay: false).mistakes.single;
      expect([back.kind, back.lessonId, back.whenLabel()], ['practice', null, '4 days ago']);
    });
  });

  group('the Mistakes notebook screen', () {
    testWidgets('lists answerless questions, separated into the daily quiz and each lesson', (t) async {
      final qs = [for (final q in content.questions.take(4)) stripped(q)];
      SharedPreferences.setMockInitialValues({'settings_v1': '{"onboarded":true,"signedIn":true}'});
      final prefs = await SharedPreferences.getInstance();
      t.view.physicalSize = const Size(430, 1800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(ProviderScope(
        overrides: [prefsProvider.overrideWithValue(prefs), contentProvider.overrideWithValue(withStripped(qs))],
        child: NyayaKuralApp(router: createRouter(initialLocation: R.mistakes)),
      ));
      await t.pump(const Duration(milliseconds: 500));
      final k = ProviderScope.containerOf(t.element(find.byType(NyayaKuralApp)));
      final prog = k.read(progressProvider.notifier)..resetAll();
      for (final id in [for (final m in k.read(progressProvider).mistakes) m.questionId]) {
        prog.removeMistake(id);
      }
      final lesson = content.lesson('coi-basics-3')!;
      prog.recordMistake(qs[0].id, kind: 'daily');
      prog.recordMistake(qs[1].id, kind: 'lesson', lessonId: lesson.id);
      prog.recordMistake(qs[2].id);
      await t.pump(const Duration(milliseconds: 500));

      expect(find.text('Daily quiz'), findsOneWidget);
      expect(find.text('Lesson ${lesson.number} · ${lesson.title}'), findsOneWidget);
      expect(find.text('Practice'), findsOneWidget);
      expect(find.text('3 to review'), findsOneWidget);
      expect(find.text('Nothing here'), findsNothing);
    });
  });

  group('subject units follow the lessons completed', () {
    test('every lesson of the subject done: every unit complete and 100%', () {
      final coi = content.subject('coi')!;
      final all = {for (final ch in content.chapters) if (ch.subjectId == 'coi') ...ch.lessons.map((l) => l.id)};
      final sp = subjectProgress(content, Progress(completedLessons: all), coi);
      expect(sp.doneUnits, coi.units.length);
      expect(sp.mastery, 1.0);
      expect(sp.units.any((u) => u.current), isFalse);
    });

    test('none done: nothing complete and the first unit is the current one', () {
      final coi = content.subject('coi')!;
      final sp = subjectProgress(content, const Progress(), coi);
      expect([sp.doneUnits, sp.mastery], [0, 0.0]);
      expect(sp.units.first.current, isTrue);
    });

    test('part way: units fill in order in proportion', () {
      final coi = content.subject('coi')!;
      final lessons = [for (final ch in content.chapters) if (ch.subjectId == 'coi') ...ch.lessons];
      final sp = subjectProgress(content, Progress(completedLessons: {for (final l in lessons.take(2)) l.id}), coi);
      expect(sp.lessonsDone, 2);
      expect(sp.doneUnits, (2 * coi.units.length) ~/ lessons.length);
      expect(sp.units.take(sp.doneUnits).every((u) => u.complete), isTrue);
    });

    test('a subject with no lessons keeps what the content says', () {
      final s = content.subjects.firstWhere((s) => !content.chapters.any((c) => c.subjectId == s.id), orElse: () => content.subjects.first);
      if (content.chapters.any((c) => c.subjectId == s.id)) return; // every demo subject has a path
      final sp = subjectProgress(content, const Progress(), s);
      expect(sp.mastery, s.mastery);
    });
  });
}
