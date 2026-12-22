import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/exam.dart';
import '../data/remote/exam_server.dart';
import '../data/repositories/content_source.dart';
import 'app_state.dart';
import 'progress_state.dart';
import 'server_sync.dart';

/// Pure scoring, kept free of UI so it can be unit-tested and later swapped
/// for server-side scoring.
abstract final class ExamScoring {
  /// Rank and percentile are an illustrative estimate (the backend defines no ranking rule for exams).
  static ({double percentile, int rank}) estimate(MockExam exam, double score) {
    final ratio = exam.maxMarks == 0 ? 0.0 : (score / exam.maxMarks).clamp(0.0, 1.0);
    final percentile = (8 + ratio * 90).clamp(1.0, 99.0).roundToDouble();
    return (percentile: percentile, rank: (exam.participants * (1 - percentile / 100)).round() + 1);
  }

  /// An attempt rebuilt from the backend's graded result. [examFor] finds the exam definition for rank estimates.
  static MockAttempt fromServer(Map<String, dynamic> r, {MockExam? exam}) {
    final review = [for (final x in (r['review'] as List? ?? const [])) (x as Map).cast<String, dynamic>()];
    final answers = <String, int>{for (final x in review) if (x['chosenIndex'] is int) x['questionId'] as String: x['chosenIndex'] as int};
    final marked = <String>{for (final x in review) if (x['markedForReview'] == true) x['questionId'] as String};
    final sections = <String, SectionScore>{
      for (final s in (r['sectionScores'] as List? ?? const []))
        (s as Map)['name'] as String: SectionScore(
          correct: (s['correct'] as num).toInt(),
          wrong: (s['wrong'] as num).toInt(),
          skipped: (s['skipped'] as num).toInt(),
          score: (s['score'] as num).toDouble(),
          max: (s['max'] as num).toDouble(),
        )
    };
    final score = (r['score'] as num).toDouble();
    final maxScore = (r['maxScore'] as num).toDouble();
    final ratio = maxScore == 0 ? 0.0 : (score / maxScore).clamp(0.0, 1.0);
    final percentile = (8 + ratio * 90).clamp(1.0, 99.0).roundToDouble();
    final kind = ExamKind.values.firstWhere((k) => k.name == r['kind'], orElse: () => ExamKind.clat);
    return MockAttempt(
      id: r['attemptId'] as String,
      examId: r['examId'] as String,
      title: r['title'] as String? ?? '',
      kind: kind,
      finishedAt: DateTime.tryParse('${r['submittedAt']}')?.toLocal() ?? DateTime.now(),
      answers: answers,
      marked: marked,
      secondsUsed: (r['timeTakenSeconds'] as num?)?.toInt() ?? 0,
      correct: (r['correct'] as num).toInt(),
      wrong: (r['wrong'] as num).toInt(),
      skipped: (r['skipped'] as num).toInt(),
      score: score,
      maxScore: maxScore,
      rank: exam == null ? 0 : (exam.participants * (1 - percentile / 100)).round() + 1,
      percentile: percentile,
      sectionScores: sections,
      questionIds: [for (final x in review) x['questionId'] as String],
      reviewItems: {
        for (final x in review)
          if (x['correctIndex'] is num)
            x['questionId'] as String: ReviewItem(
              correctIndex: (x['correctIndex'] as num).toInt(),
              explanation: x['explanation'] as String? ?? '',
              refs: [for (final r in (x['refs'] as List? ?? const [])) '$r'],
              correct: x['correct'] as bool?,
            )
      },
    );
  }

  static MockAttempt score({
    required MockExam exam,
    required AppContent content,
    required Map<String, int> answers,
    required Set<String> marked,
    required int secondsUsed,
    required String id,
    DateTime? now,
  }) {
    var correct = 0, wrong = 0, skipped = 0;
    var score = 0.0;
    final sections = <String, SectionScore>{};
    for (final sec in exam.sections) {
      var c = 0, w = 0, s = 0;
      for (final qid in sec.questionIds) {
        final q = content.question(qid);
        final a = answers[qid];
        if (q == null || a == null) {
          s++;
        } else if (a == q.answer) {
          c++;
        } else {
          w++;
        }
      }
      final sc = c * exam.correctMarks - w * exam.negativeMarks;
      sections[sec.name] = SectionScore(correct: c, wrong: w, skipped: s, score: sc, max: sec.questionIds.length * exam.correctMarks);
      correct += c;
      wrong += w;
      skipped += s;
      score += sc;
    }
    final est = estimate(exam, score);
    final percentile = est.percentile, rank = est.rank;
    return MockAttempt(
      id: id,
      examId: exam.id,
      title: exam.title,
      kind: exam.kind,
      finishedAt: now ?? DateTime.now(),
      answers: answers,
      marked: marked,
      secondsUsed: secondsUsed,
      correct: correct,
      wrong: wrong,
      skipped: skipped,
      score: score,
      maxScore: exam.maxMarks,
      rank: rank,
      percentile: percentile,
      sectionScores: sections,
      questionIds: exam.questionIds,
    );
  }
}

enum QStatus { notVisited, notAnswered, answered, marked, answeredMarked }

class ExamState {
  const ExamState({
    required this.exam,
    required this.order,
    this.answers = const {},
    this.marked = const {},
    this.visited = const {},
    this.index = 0,
    required this.remaining,
    this.attemptId,
    this.timedOut = false,
    this.grading = false,
    this.gradeFailed = false,
  });

  final MockExam exam;
  final List<String> order;
  final Map<String, int> answers;
  final Set<String> marked;
  final Set<String> visited;
  final int index;
  final int remaining;

  /// Set once submitted.
  final String? attemptId;
  final bool timedOut;

  /// Server-marked exams (production): the answers have been handed in and the backend is marking them. [gradeFailed]
  /// means it could not be reached; the learner can try again. No score exists on this device in the meantime.
  final bool grading;
  final bool gradeFailed;

  String get currentId => order[index];
  int get total => order.length;
  int get answeredCount => answers.length;
  int get markedCount => marked.length;
  int get unansweredCount => total - answers.length;
  int get totalSeconds => exam.durationMin * 60;
  bool get submitted => attemptId != null;

  QStatus statusOf(String id) {
    final a = answers.containsKey(id);
    final m = marked.contains(id);
    if (a && m) return QStatus.answeredMarked;
    if (m) return QStatus.marked;
    if (a) return QStatus.answered;
    return visited.contains(id) ? QStatus.notAnswered : QStatus.notVisited;
  }

  ExamState copyWith({
    Map<String, int>? answers,
    Set<String>? marked,
    Set<String>? visited,
    int? index,
    int? remaining,
    String? attemptId,
    bool? timedOut,
    bool? grading,
    bool? gradeFailed,
  }) =>
      ExamState(
        exam: exam,
        order: order,
        answers: answers ?? this.answers,
        marked: marked ?? this.marked,
        visited: visited ?? this.visited,
        index: index ?? this.index,
        remaining: remaining ?? this.remaining,
        attemptId: attemptId ?? this.attemptId,
        timedOut: timedOut ?? this.timedOut,
        grading: grading ?? this.grading,
        gradeFailed: gradeFailed ?? this.gradeFailed,
      );
}

class ExamController extends Notifier<ExamState?> {
  Timer? _timer;
  ExamServer _server = ExamServer();

  /// Tests.
  void useServer(ExamServer s) => _server = s;

  /// Why the backend could not mark the last submission (shown next to "Try again").
  String? get gradeFailure => _server.lastFailure;

  @override
  ExamState? build() {
    ref.onDispose(() => _timer?.cancel());
    return null;
  }

  void start(MockExam exam) {
    _timer?.cancel();
    _server = ExamServer();
    unawaited(_server.start(exam.id)); // the backend keeps the clock and the answers; the local exam runs regardless
    final order = exam.questionIds;
    state = ExamState(exam: exam, order: order, visited: {order.first}, remaining: exam.durationMin * 60);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  void _tick() {
    final s = state;
    if (s == null || s.submitted) return;
    if (s.remaining <= 1) {
      state = s.copyWith(remaining: 0, timedOut: true);
      submit();
      return;
    }
    state = s.copyWith(remaining: s.remaining - 1);
  }

  void goTo(int i) {
    final s = state;
    if (s == null || i < 0 || i >= s.total) return;
    state = s.copyWith(index: i, visited: {...s.visited, s.order[i]});
  }

  void next() => goTo((state?.index ?? 0) + 1);
  void prev() => goTo((state?.index ?? 0) - 1);

  void answer(int option) {
    final s = state;
    if (s == null || s.submitted) return;
    state = s.copyWith(answers: {...s.answers, s.currentId: option});
    unawaited(_server.mirror(s.currentId, chosen: option));
  }

  void clearAnswer() {
    final s = state;
    if (s == null) return;
    final a = {...s.answers}..remove(s.currentId);
    state = s.copyWith(answers: a);
    unawaited(_server.mirror(s.currentId, clear: true));
  }

  void toggleMark() {
    final s = state;
    if (s == null) return;
    final m = {...s.marked};
    if (!m.remove(s.currentId)) m.add(s.currentId);
    state = s.copyWith(marked: m);
    unawaited(_server.mirror(s.currentId, marked: m.contains(s.currentId)));
  }

  /// Scores the attempt, stores it in history and stops the timer.
  String? submit() {
    final s = state;
    if (s == null || s.submitted) return s?.attemptId;
    _timer?.cancel();
    final content = ref.read(contentProvider);
    // An exam with any question whose answer this device does not hold (every production exam) is marked by the backend
    // only: no local score is made, and nothing is shown as a result until the backend has graded it.
    final serverMarked = ref.read(noDemoDataProvider) || s.exam.questionIds.any((q) => !(content.question(q)?.hasAnswer ?? false));
    if (serverMarked) {
      final pendingId = _server.attemptId ?? 'pending-${DateTime.now().millisecondsSinceEpoch}';
      state = s.copyWith(attemptId: pendingId, grading: true, gradeFailed: false);
      unawaited(_gradeOnServer());
      return pendingId;
    }
    final id = _server.attemptId ?? 'att-${DateTime.now().millisecondsSinceEpoch}';
    final attempt = ExamScoring.score(
      exam: s.exam,
      content: ref.read(contentProvider),
      answers: s.answers,
      marked: s.marked,
      secondsUsed: s.totalSeconds - s.remaining,
      id: id,
    );
    ref.read(attemptsProvider.notifier).add(attempt);
    final serverPays = ref.read(serverSyncProvider.notifier).serverRewards;
    ref.read(progressProvider.notifier).finishQuiz(
          correct: attempt.correct,
          total: attempt.correct + attempt.wrong + attempt.skipped,
          xp: attempt.correct * 5,
          minutes: (attempt.secondsUsed / 60).ceil(),
          applyTotals: !serverPays,
        );
    state = s.copyWith(attemptId: id);
    unawaited(_finishOnServer(id, s.exam, s.answers, s.marked, serverPays));
    return id;
  }

  /// The backend grades the attempt. Its score, section scores and review replace the provisional local grading
  /// (the same attempt id), and its totals are read back when it pays rewards. Retrying is safe.
  Future<void> _finishOnServer(String id, MockExam exam, Map<String, int> answers, Set<String> marked, bool serverPays) async {
    final r = await _server.submit(answers, marked);
    if (r == null || !ref.mounted) return;
    ref.read(attemptsProvider.notifier).replace(ExamScoring.fromServer(r, exam: exam));
    await ref.read(serverSyncProvider.notifier).afterQuiz();
  }

  /// Hands the answers to the backend and shows its result. Safe to repeat (the backend marks an attempt once).
  Future<void> _gradeOnServer() async {
    var s = state;
    if (s == null) return;
    if (_server.attemptId == null) await _server.start(s.exam.id); // the first start never got through: try once more
    final r = await _server.submit(s.answers, s.marked);
    if (!ref.mounted) return;
    s = state;
    if (s == null) return;
    if (r == null) {
      state = s.copyWith(grading: false, gradeFailed: true);
      return;
    }
    final attempt = ExamScoring.fromServer(r, exam: s.exam);
    ref.read(attemptsProvider.notifier).add(attempt);
    final serverPays = ref.read(serverSyncProvider.notifier).serverRewards;
    ref.read(progressProvider.notifier).finishQuiz(
          correct: attempt.correct,
          total: attempt.correct + attempt.wrong + attempt.skipped,
          xp: attempt.correct * 5,
          minutes: (attempt.secondsUsed / 60).ceil(),
          applyTotals: !serverPays,
        );
    state = s.copyWith(attemptId: attempt.id, grading: false, gradeFailed: false);
    await ref.read(serverSyncProvider.notifier).afterQuiz();
  }

  /// Try again after the backend could not be reached.
  void retryGrading() {
    final s = state;
    if (s == null || !s.gradeFailed) return;
    state = s.copyWith(grading: true, gradeFailed: false);
    unawaited(_gradeOnServer());
  }

  void clear() {
    _timer?.cancel();
    state = null;
  }
}

final examProvider = NotifierProvider<ExamController, ExamState?>(ExamController.new);
