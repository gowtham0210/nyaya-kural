import 'backend_auth.dart';

/// What the backend reveals about a question once an answer has been submitted.
class ServerFeedback {
  const ServerFeedback({required this.correct, required this.correctIndex, required this.explanation, this.refs = const [], this.memoryTrick});
  final bool correct;
  final int correctIndex;
  final String explanation;
  final List<String> refs;
  final String? memoryTrick;
}

/// How a lifeline request ended. Only [ok] spends a use; every other outcome leaves the lifeline untouched.
enum LifelineStatus { ok, notEnoughVotes, limitReached, alreadyAnswered, unavailable, offline }

class LifelineResult {
  const LifelineResult(this.status, {this.hiddenIndexes = const [], this.percentages = const [], this.usesLeft = 0, this.sampleSize = 0, this.minVotes = 0});
  final LifelineStatus status;

  /// 50-50: the two wrong options to hide.
  final List<int> hiddenIndexes;

  /// Poll: real audience percentages, one per option (adding to 100).
  final List<int> percentages;
  final int usesLeft;
  final int sampleSize;
  final int minVotes;
}

/// One quiz played against the backend's quiz-session API.
///
/// The backend decides whether an answer is right and only then reveals the correct option and the explanation, so a
/// question this device holds no answer for (the public content document has none) can still be played. Answers the
/// device does know are mirrored here too, so the account's XP, coins, streak and progress are recorded server-side.
///
/// Requests run one after another (a session must exist before it can be answered). Every method returns null/false
/// instead of throwing when the backend cannot be used (offline, limit reached, session expired).
class QuizServer {
  QuizServer({BackendAuth? auth}) : _authOverride = auth;

  final BackendAuth? _authOverride;
  BackendAuth get _auth => _authOverride ?? BackendAuth.instance;

  /// kind: daily | lesson | other (explicit question list). [subjectId] is only used for "other".
  String? _sessionId;
  bool _failed = false;
  Future<void> _chain = Future.value();
  final Set<String> _answered = {};

  bool get hasSession => _sessionId != null;
  String? get sessionId => _sessionId;

  /// Completes a session by id (a quiz finished earlier whose completion did not reach the backend). The backend
  /// completes a session once and hands back the stored result if asked again, so this is safe to repeat.
  /// Returns the HTTP status: 200 done, 0 or 5xx try again later, anything else will never succeed.
  Future<int> completeById(String sid) async {
    final r = await _auth.call('POST', '/quiz-sessions/$sid/complete', timeout: const Duration(seconds: 45));
    return r.status;
  }

  Future<T> _serial<T>(Future<T> Function() job) {
    final next = _chain.then((_) => job());
    _chain = next.then((_) {}, onError: (_) {});
    return next;
  }

  Future<String?> _start(Map<String, Object?> native, Map<String, Object?> explicit) async {
    if (_sessionId != null) return _sessionId;
    if (_failed) return null;
    if (!await _auth.ensureGuest()) return null; // offline: do not mark failed, try again on the next answer
    for (final body in [native, explicit]) {
      final r = await _auth.call('POST', '/quiz-sessions', body: body);
      if (r.status == 201 && r.data is Map) {
        _sessionId = (r.data as Map)['id'] as String?;
        return _sessionId;
      }
      if (r.status == 0 || r.status >= 500) return null;
      if (r.status == 403 || r.status == 429) break; // free limit / rate limit: the explicit list would hit it too
    }
    _failed = true;
    return null;
  }

  Map<String, Object?> _native(String kind, String? lessonId, String subjectId, List<String> ids) => switch (kind) {
        'daily' => {'kind': 'daily'},
        'lesson' when lessonId != null => {'kind': 'lesson', 'lessonId': lessonId},
        _ => {'kind': 'subject', 'subjectId': subjectId, 'questionIds': ids.take(20).toList()},
      };

  /// Submits one answer. Null when the backend cannot score it right now.
  Future<ServerFeedback?> answer({
    required String kind,
    required String? lessonId,
    required String subjectId,
    required List<String> questionIds,
    required String questionId,
    required int chosenIndex,
  }) =>
      _serial(() async {
        if (_answered.contains(questionId)) return null;
        final sid = await _start(_native(kind, lessonId, subjectId, questionIds), {'kind': 'subject', 'subjectId': subjectId, 'questionIds': questionIds.take(20).toList()});
        if (sid == null) return null;
        final r = await _auth.call('POST', '/quiz-sessions/$sid/answers', body: {'questionId': questionId, 'chosenIndex': chosenIndex});
        if (r.status != 200 || r.data is! Map) {
          if (r.status == 409) _answered.add(questionId);
          return null;
        }
        _answered.add(questionId);
        final d = r.data as Map;
        return ServerFeedback(
          correct: d['correct'] == true,
          correctIndex: (d['correctIndex'] as num).toInt(),
          explanation: d['explanation'] as String? ?? '',
          refs: [for (final x in (d['refs'] as List? ?? const [])) '$x'],
          memoryTrick: d['memoryTrick'] as String?,
        );
      });

  /// 50-50 ([poll] false) or Poll ([poll] true) for [questionId]. The backend picks the hidden options and counts the
  /// real votes, so no answer is needed here. A session is started first when none exists. Never throws.
  Future<LifelineResult> lifeline({
    required bool poll,
    required String kind,
    required String? lessonId,
    required String subjectId,
    required List<String> questionIds,
    required String questionId,
  }) =>
      _serial(() async {
        final sid = await _start(_native(kind, lessonId, subjectId, questionIds), {'kind': 'subject', 'subjectId': subjectId, 'questionIds': questionIds.take(20).toList()});
        if (sid == null) return const LifelineResult(LifelineStatus.offline);
        final r = await _auth.call('POST', '/quiz-sessions/$sid/lifelines/${poll ? 'poll' : 'fifty-fifty'}', body: {'questionId': questionId});
        List<int> ints(Object? v) => [for (final x in (v as List? ?? const [])) (x as num).toInt()];
        if (r.status == 200 && r.data is Map) {
          final d = r.data as Map;
          return LifelineResult(LifelineStatus.ok,
              hiddenIndexes: ints(d['hiddenIndexes']), percentages: ints(d['percentages']), usesLeft: (d['usesLeft'] as num?)?.toInt() ?? 0, sampleSize: (d['sampleSize'] as num?)?.toInt() ?? 0);
        }
        if (r.status == 0 || r.status >= 500) return const LifelineResult(LifelineStatus.offline);
        switch (r.code) {
          case 'NOT_ENOUGH_VOTES':
            return const LifelineResult(LifelineStatus.notEnoughVotes);
          case 'LIFELINE_LIMIT_REACHED':
            return const LifelineResult(LifelineStatus.limitReached);
          case 'ALREADY_ANSWERED':
            return const LifelineResult(LifelineStatus.alreadyAnswered);
        }
        return const LifelineResult(LifelineStatus.unavailable);
      });

  /// Finishes the session so the backend records XP, coins and streak. Returns the backend's result map, or null.
  Future<Map<String, dynamic>?> complete() => _serial(() async {
        final sid = _sessionId;
        if (sid == null || _answered.isEmpty) return null;
        final r = await _auth.call('POST', '/quiz-sessions/$sid/complete', timeout: const Duration(seconds: 45));
        return r.status == 200 && r.data is Map ? (r.data as Map).cast<String, dynamic>() : null;
      });
}
