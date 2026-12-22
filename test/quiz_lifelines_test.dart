import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nyaya_kural/data/models/learning.dart';
import 'package:nyaya_kural/data/remote/backend_auth.dart';
import 'package:nyaya_kural/data/remote/quiz_server.dart';
import 'package:nyaya_kural/data/remote/token_store.dart';
import 'package:nyaya_kural/data/repositories/content_source.dart';
import 'package:nyaya_kural/state/app_state.dart';
import 'package:nyaya_kural/state/quiz_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response ok(Object data, [int status = 200]) => http.Response(jsonEncode({'success': true, 'data': data}), status, headers: {'content-type': 'application/json'});
http.Response err(int status, String code) => http.Response(jsonEncode({'success': false, 'error': {'code': code, 'message': 'm'}}), status, headers: {'content-type': 'application/json'});

/// 50-50 and Poll are answered by the backend. These tests use a fake backend, so they prove what the app does with each
/// reply (spend a use only on success, never show invented numbers, never learn the answer), not the backend's rules.
void main() {
  final content = const MockContentSource().loadSync();
  late List<http.Request> calls;
  late BackendAuth auth;
  late http.Response Function(String path, Map body) lifelineReply;
  var offline = false;

  setUp(() {
    calls = [];
    offline = false;
    lifelineReply = (_, _) => err(404, 'NOT_FOUND');
    auth = BackendAuth(
      client: MockClient((req) async {
        calls.add(req);
        final path = req.url.path.replaceFirst('/api/v1', '');
        if (path == '/auth/guest') return ok({'user': {'id': 'u1', 'role': 'learner', 'isAnonymous': true}, 'accessToken': 'a', 'refreshToken': 'r', 'expiresIn': 900}, 201);
        if (offline) throw const SocketException('offline');
        if (path == '/quiz-sessions') return ok({'id': 's1', 'status': 'active'}, 201);
        if (path.startsWith('/quiz-sessions/s1/lifelines/')) return lifelineReply(path, jsonDecode(req.body) as Map);
        return err(404, 'NOT_FOUND');
      }),
      store: MemoryTokenStore(),
      baseUrl: 'http://api.test/api/v1',
    );
  });

  // A question this device holds no answer for, with an authored chosenPct that must never be used.
  Question stripped(Question q) => Question(id: q.id, subjectId: q.subjectId, topic: q.topic, stem: q.stem, options: q.options, answer: -1, explanation: '', chosenPct: 90);

  AppContent withQuestions(List<Question> qs) => AppContent(
        goals: content.goals, subjects: content.subjects, chapters: content.chapters, questions: qs, passages: content.passages, flashcards: content.flashcards,
        oldNew: content.oldNew, tips: content.tips, acts: content.acts, judgments: content.judgments, feed: content.feed, rightsPacks: content.rightsPacks,
        stories: content.stories, maxims: content.maxims, achievements: content.achievements, caseCards: content.caseCards, league: content.league,
        opponents: content.opponents, notifications: content.notifications, exams: content.exams, seedAttempts: content.seedAttempts,
        clatSets: content.clatSets, aibeSets: content.aibeSets, user: content.user);

  Future<(ProviderContainer, QuizController, Question, Question)> setup() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final q1 = stripped(content.questions[0]);
    final q2 = stripped(content.questions[1]);
    final c = ProviderContainer(overrides: [contentProvider.overrideWithValue(withQuestions([q1, q2])), prefsProvider.overrideWithValue(prefs)]);
    addTearDown(c.dispose);
    final ctl = c.read(quizProvider.notifier)..start(QuizConfig(kind: QuizKind.practice, title: 't', chip: 'c', questionIds: [q1.id, q2.id]));
    ctl.useServer(QuizServer(auth: auth));
    return (c, ctl, q1, q2);
  }

  int lifelineCalls() => calls.where((r) => r.url.path.contains('/lifelines/')).length;

  test('50-50 hides exactly what the backend names, spends one use, and the learner cannot pick a hidden option', () async {
    final (c, ctl, q1, _) = await setup();
    lifelineReply = (path, body) {
      expect(path, '/quiz-sessions/s1/lifelines/fifty-fifty');
      expect(body, {'questionId': q1.id}, reason: 'only the question id is sent');
      return ok({'questionId': q1.id, 'hiddenIndexes': [0, 3], 'usesLeft': 1, 'repeated': false});
    };
    ctl.select(0);
    await ctl.useFifty();
    var s = c.read(quizProvider)!;
    expect(s.hidden, {0, 3});
    expect(s.fifty, 1);
    expect(s.selected, isNull, reason: 'a selected option that got hidden is cleared');
    expect(s.answerOf(q1), -1, reason: 'the answer is not revealed');
    ctl.select(3);
    expect(c.read(quizProvider)!.selected, isNull, reason: 'a hidden option cannot be chosen');
    ctl.select(1);
    expect(c.read(quizProvider)!.selected, 1);
    await ctl.useFifty();
    expect(lifelineCalls(), 1, reason: 'already used on this question: no second request');
  });

  test('50-50 offline: nothing is used up and the learner is told', () async {
    final (c, ctl, _, _) = await setup();
    offline = true;
    await ctl.useFifty();
    final s = c.read(quizProvider)!;
    expect(s.fifty, 2);
    expect(s.hidden, isEmpty);
    expect(s.notice, contains('connection'));
    expect(s.lifelineBusy, isFalse);
    offline = false;
    lifelineReply = (_, _) => ok({'hiddenIndexes': [1, 2], 'usesLeft': 1});
    await ctl.useFifty();
    expect(c.read(quizProvider)!.hidden, {1, 2}, reason: 'works on retry');
    expect(c.read(quizProvider)!.fifty, 1);
  });

  test('a server error spends nothing', () async {
    final (c, ctl, _, _) = await setup();
    lifelineReply = (_, _) => err(503, 'DOWN');
    await ctl.useFifty();
    await ctl.usePoll();
    final s = c.read(quizProvider)!;
    expect([s.fifty, s.poll], [2, 2]);
    expect(s.hidden, isEmpty);
    expect(s.pollPct, isNull);
  });

  test('Poll shows the backend percentages (never the authored chosenPct) and spends one use', () async {
    final (c, ctl, q1, _) = await setup();
    lifelineReply = (path, _) {
      expect(path, '/quiz-sessions/s1/lifelines/poll');
      return ok({'questionId': q1.id, 'available': true, 'percentages': [10, 20, 30, 40], 'sampleSize': 25, 'usesLeft': 1, 'repeated': false});
    };
    await ctl.usePoll();
    final s = c.read(quizProvider)!;
    expect(s.pollPct, [10, 20, 30, 40]);
    expect(s.poll, 1);
    expect(s.answerOf(q1), -1);
    expect(q1.chosenPct, 90, reason: 'the authored number is still there, and unused');
    await ctl.usePoll();
    expect(lifelineCalls(), 1, reason: 'shown for this question: no second request');
  });

  test('Poll with too few votes: a clear message, no invented percentages, nothing used up, retry allowed', () async {
    final (c, ctl, _, _) = await setup();
    lifelineReply = (_, _) => err(409, 'NOT_ENOUGH_VOTES');
    await ctl.usePoll();
    var s = c.read(quizProvider)!;
    expect(s.pollPct, isNull);
    expect(s.poll, 2);
    expect(s.notice, contains('Not enough'));
    await ctl.usePoll();
    await ctl.usePoll();
    s = c.read(quizProvider)!;
    expect(s.poll, 2, reason: 'failures never use anything up');
    expect(lifelineCalls(), 3);
  });

  test('duplicate use: the backend limit is shown and nothing changes; an already answered question is refused', () async {
    final (c, ctl, _, _) = await setup();
    lifelineReply = (_, _) => err(409, 'LIFELINE_LIMIT_REACHED');
    await ctl.useFifty();
    expect(c.read(quizProvider)!.notice, contains('used every'));
    expect(c.read(quizProvider)!.hidden, isEmpty);
    lifelineReply = (_, _) => err(409, 'ALREADY_ANSWERED');
    await ctl.usePoll();
    expect(c.read(quizProvider)!.notice, contains('already answered'));
    expect(c.read(quizProvider)!.poll, 2);
  });

  test('a lifeline reply that arrives after the learner moved on is ignored', () async {
    final (c, ctl, _, _) = await setup();
    lifelineReply = (_, _) => ok({'hiddenIndexes': [0, 1], 'usesLeft': 1});
    final pending = ctl.useFifty();
    ctl.state = c.read(quizProvider)!.copyWith(index: 1, selected: () => null, hidden: {}); // moved to question 2 meanwhile
    await pending;
    final s = c.read(quizProvider)!;
    expect(s.hidden, isEmpty, reason: 'question 1 result is not painted on question 2');
    expect(s.fifty, 2);
    expect(s.lifelineBusy, isFalse);
  });

  test('no lifeline code reads the authored chosenPct or computes percentages locally', () {
    final src = File('lib/state/quiz_state.dart').readAsStringSync();
    final from = src.indexOf('Future<LifelineResult?> _lifeline');
    final to = src.indexOf('Future<void> _finishOnServer');
    final lifelines = src.substring(from, to);
    expect(lifelines.contains('chosenPct'), isFalse);
    expect(lifelines.contains('shuffle'), isFalse, reason: 'options are no longer picked on the device');
    expect(File('lib/features/quiz/quiz_screen.dart').readAsStringSync().contains('% chose'), isFalse);
  });
}
