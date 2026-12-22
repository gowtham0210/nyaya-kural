import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nyaya_kural/data/remote/backend_auth.dart';
import 'package:nyaya_kural/data/remote/exam_server.dart';
import 'package:nyaya_kural/data/remote/learner_api.dart';
import 'package:nyaya_kural/data/remote/token_store.dart';
import 'package:nyaya_kural/data/repositories/backend_content_source.dart';
import 'package:nyaya_kural/state/app_state.dart';
import 'package:nyaya_kural/state/exam_state.dart';
import 'package:nyaya_kural/state/progress_state.dart';
import 'package:nyaya_kural/state/quiz_state.dart';
import 'package:nyaya_kural/state/server_sync.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response ok(Object data, [int status = 200]) => http.Response(jsonEncode({'success': true, 'data': data}), status, headers: {'content-type': 'application/json'});
http.Response err(int s, String c) => http.Response(jsonEncode({'success': false, 'error': {'code': c, 'message': 'm'}}), s);

void main() {
  final content = BackendContentSource.fromBundle(jsonDecode(File('test/fixtures/backend_bundle.json').readAsStringSync()) as Map<String, dynamic>);
  final exam = content.exams.firstWhere((e) => e.id == 'clat-legal');
  final qid = exam.questionIds.first;

  late List<http.Request> calls;
  var offline = false;
  var submitStatus = 200;

  Map<String, dynamic> graded() => {
        'attemptId': 'srv-att-1', 'examId': exam.id, 'kind': 'clat', 'title': exam.title, 'submittedAt': '2026-12-17T06:00:00.000Z', 'timeTakenSeconds': 60,
        'correct': 1, 'wrong': 0, 'skipped': exam.questionIds.length - 1, 'score': 1, 'maxScore': exam.questionIds.length,
        'sectionScores': [for (final s in exam.sections) {'name': s.name, 'correct': 1, 'wrong': 0, 'skipped': s.questionIds.length - 1, 'score': 1, 'max': s.questionIds.length}],
        'review': [
          {'questionId': qid, 'chosenIndex': 1, 'markedForReview': false, 'correct': true, 'correctIndex': 1, 'explanation': 'Because the server says so.', 'refs': ['BNS Sec. 303']},
          for (final id in exam.questionIds.skip(1)) {'questionId': id, 'chosenIndex': null, 'markedForReview': false, 'correct': null, 'correctIndex': 0, 'explanation': 'x', 'refs': []},
        ],
      };

  Future<ProviderContainer> boot() async {
    SharedPreferences.setMockInitialValues({});
    final p = await SharedPreferences.getInstance();
    final client = MockClient((req) async {
      calls.add(req);
      if (offline) throw http.ClientException('offline');
      final path = req.url.path.replaceFirst('/api/v1', '');
      if (path == '/auth/guest') return ok({'user': {'id': 'u1', 'role': 'learner', 'isAnonymous': true}, 'accessToken': 'a', 'refreshToken': 'r', 'expiresIn': 900}, 201);
      if (path.endsWith('/attempts') && req.method == 'POST') return ok({'id': 'srv-att-1', 'status': 'in_progress'}, 201);
      if (path.endsWith('/submit')) return submitStatus == 200 ? ok(graded()) : err(submitStatus, 'X');
      if (path.startsWith('/exam-attempts/') || path.contains('/answers')) return ok({});
      if (path == '/me') return ok({'rewardsEnabled': false});
      if (path == '/me/library') return ok({'saved': [], 'read': []});
      if (path == '/me/settings') return ok({});
      return err(404, 'NOT_FOUND');
    });
    final auth = BackendAuth(client: client, store: MemoryTokenStore(), baseUrl: 'https://api.test/api/v1');
    BackendAuth.instance = auth;
    await auth.ensureGuest();
    final c = ProviderContainer(overrides: [
      contentProvider.overrideWithValue(content),
      prefsProvider.overrideWithValue(p),
      noDemoDataProvider.overrideWith((ref) => true),
    ]);
    c.read(serverSyncProvider.notifier).useApi(LearnerApi(auth: auth), exams: ExamServer(auth: auth));
    return c;
  }

  setUp(() {
    calls = [];
    offline = false;
    submitStatus = 200;
  });

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 80));

  test('production exam: no local score; the result is the backend\'s, with its answer key', () async {
    final c = await boot();
    addTearDown(c.dispose);
    final ctl = c.read(examProvider.notifier);
    ctl.start(exam);
    await settle();
    ctl.answer(1);
    final id = ctl.submit();
    expect(id, isNotNull);
    expect(c.read(examProvider)!.grading, isTrue);
    expect(c.read(attemptsProvider), isEmpty, reason: 'nothing may be scored on the device while the backend marks it');
    await settle();
    await settle();
    final attempts = c.read(attemptsProvider);
    expect(attempts.length, 1);
    expect(attempts.single.id, 'srv-att-1');
    expect(attempts.single.correct, 1);
    expect(attempts.single.reviewItems[qid]!.correctIndex, 1);
    expect(attempts.single.reviewItems[qid]!.explanation, 'Because the server says so.');
    expect(c.read(examProvider)!.grading, isFalse);
    expect(c.read(examProvider)!.attemptId, 'srv-att-1');
  });

  test('production exam: backend unreachable at submit shows an error state and keeps the answers; retry works', () async {
    final c = await boot();
    addTearDown(c.dispose);
    final ctl = c.read(examProvider.notifier);
    ctl.start(exam);
    await settle();
    ctl.answer(1);
    submitStatus = 503;
    ctl.submit();
    await settle();
    await settle();
    expect(c.read(examProvider)!.gradeFailed, isTrue);
    expect(c.read(examProvider)!.answers, isNotEmpty);
    expect(c.read(attemptsProvider), isEmpty, reason: 'no invented result');
    submitStatus = 200;
    ctl.retryGrading();
    await settle();
    await settle();
    expect(c.read(examProvider)!.gradeFailed, isFalse);
    expect(c.read(attemptsProvider).length, 1);
  });

  test('production exam: even with the server down for the whole attempt there is no local result', () async {
    final c = await boot();
    addTearDown(c.dispose);
    offline = true;
    final ctl = c.read(examProvider.notifier);
    ctl.start(exam);
    await settle();
    ctl.answer(1);
    ctl.submit();
    await settle();
    await settle();
    expect(c.read(examProvider)!.gradeFailed, isTrue);
    expect(c.read(attemptsProvider), isEmpty);
  });

  test('production quiz: a question is scored only by the backend', () async {
    final c = await boot();
    addTearDown(c.dispose);
    final q = content.question(content.chapters.first.lessons.first.questionIds.first)!;
    expect(q.hasAnswer, isFalse);
    // The backend is not reachable for quiz sessions in this fake (404), so nothing may be recorded.
    final ctl = c.read(quizProvider.notifier);
    final cfg = QuizConfig(kind: QuizKind.lesson, title: 't', chip: 'c', questionIds: [q.id], lessonId: content.chapters.first.lessons.first.id);
    ctl.start(cfg);
    ctl.select(0);
    ctl.check();
    await settle();
    await settle();
    final s = c.read(quizProvider)!;
    expect(s.records, isEmpty);
    expect(s.checked, isFalse);
  });
}
