import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/arena.dart';
import '../data/models/learning.dart';
import '../data/remote/api_config.dart';
import '../data/remote/arena_api.dart';
import '../data/remote/quiz_server.dart';
import '../data/repositories/content_source.dart';
import 'app_state.dart';
import 'achievement_state.dart';
import 'progress_state.dart';
import 'server_sync.dart';

class RoundResult {
  const RoundResult({required this.questionId, required this.me, required this.opp, required this.meCorrect, required this.oppCorrect});
  final String questionId;
  final int me;
  final int opp;
  final bool? meCorrect;
  final bool? oppCorrect;
}

enum BattlePhase { lobby, found, countdown, live, verdict }

class BattleState {
  const BattleState({
    required this.opponent,
    required this.topic,
    required this.questionIds,
    this.phase = BattlePhase.found,
    this.index = 0,
    this.secondsLeft = 15,
    this.selected,
    this.locked = false,
    this.oppLocked = false,
    this.revealed = false,
    this.results = const [],
    this.countdown = 3,
    this.online = false,
    this.bot = false,
    this.battleId,
    this.current,
    this.correctIndex,
    this.waiting = false,
    this.outcome,
    this.notice,
    this.endedBecause,
    this.earnedXp = 0,
    this.earnedCoins = 0,
    this.startedAt,
    this.finishedAt,
  });

  final Opponent opponent;

  /// True for a real match against another learner, scored by the backend. False for a practice match against a
  /// sample opponent: that one is local, pays nothing and never touches rankings.
  final bool online;

  /// True for a match against Owl Bot, used when no real learner is waiting. The bot's moves are simulated, the
  /// learner's answers are still marked by the backend, and the match pays nothing and never touches rankings.
  final bool bot;
  final String? battleId;

  /// Online: the question the backend served for this round (no answer in it).
  final Question? current;

  /// Online: the right option, known only after this round was answered.
  final int? correctIndex;

  /// Online: every round answered, waiting for the opponent to finish.
  final bool waiting;

  /// Online: win | draw | loss once the backend has decided.
  final String? outcome;
  final String? notice;

  /// Set with [notice] when the battle ended before it began, so the screen can say what happened:
  /// `declined` (the opponent is gone or cancelled), `offline`, `account`, `noOpponent` or `error`.
  final String? endedBecause;
  final int earnedXp;
  final int earnedCoins;

  /// When the first question appeared and when the verdict arrived (for the match duration).
  final DateTime? startedAt;
  final DateTime? finishedAt;
  final String topic;
  final List<String> questionIds;
  final BattlePhase phase;
  final int index;
  final int secondsLeft;
  final int? selected;
  final bool locked;
  final bool oppLocked;
  final bool revealed;
  final List<RoundResult> results;
  final int countdown;

  static const rounds = 5;
  static const roundSeconds = 15;

  int get myScore => results.fold(0, (a, r) => a + r.me);
  int get oppScore => results.fold(0, (a, r) => a + r.opp);
  bool get won => online ? outcome == 'win' : myScore >= oppScore;

  /// The right option for [q] in this round.
  int answerOf(Question q) => q.answer >= 0 ? q.answer : (correctIndex ?? -1);

  BattleState copyWith({
    BattlePhase? phase,
    int? index,
    int? secondsLeft,
    int? Function()? selected,
    bool? locked,
    bool? oppLocked,
    bool? revealed,
    List<RoundResult>? results,
    int? countdown,
    Opponent? opponent,
    List<String>? questionIds,
    String? battleId,
    Question? Function()? current,
    int? Function()? correctIndex,
    bool? waiting,
    String? outcome,
    String? Function()? notice,
    String? Function()? endedBecause,
    int? earnedXp,
    int? earnedCoins,
    DateTime? startedAt,
    DateTime? finishedAt,
  }) => BattleState(
    online: online,
    bot: bot,
    battleId: battleId ?? this.battleId,
    current: current == null ? this.current : current(),
    correctIndex: correctIndex == null ? this.correctIndex : correctIndex(),
    waiting: waiting ?? this.waiting,
    outcome: outcome ?? this.outcome,
    notice: notice == null ? this.notice : notice(),
    endedBecause: endedBecause == null ? this.endedBecause : endedBecause(),
    earnedXp: earnedXp ?? this.earnedXp,
    earnedCoins: earnedCoins ?? this.earnedCoins,
    startedAt: startedAt ?? this.startedAt,
    finishedAt: finishedAt ?? this.finishedAt,
    opponent: opponent ?? this.opponent,
    topic: topic,
    questionIds: questionIds ?? this.questionIds,
    phase: phase ?? this.phase,
    index: index ?? this.index,
    secondsLeft: secondsLeft ?? this.secondsLeft,
    selected: selected == null ? this.selected : selected(),
    locked: locked ?? this.locked,
    oppLocked: oppLocked ?? this.oppLocked,
    revealed: revealed ?? this.revealed,
    results: results ?? this.results,
    countdown: countdown ?? this.countdown,
  );
}

/// 1v1 battles. Two modes share the screens:
///  * practice: local, against a sample opponent, pays nothing and never touches rankings (findMatch);
///  * online: a real learner, every question, answer, score and reward decided by the backend (findOnline).
const botWinReward = (xp: 30, coins: 15);
const botDrawReward = (xp: 15, coins: 8);
const botLossReward = (xp: 5, coins: 3);

/// The XP a bot's profile starts with, so it never shows "0 XP". It is a fixed profile value per bot name (the same every
/// time that bot appears, 200 to 1,495), not random; what the bot earns from matches against the learner is added on top.
int botBaseXp(String name) {
  var h = 0;
  for (final u in name.codeUnits) {
    h = (h * 31 + u) & 0x7fffffff;
  }
  return 200 + (h % 260) * 5;
}

class BattleController extends Notifier<BattleState?> {
  Timer? _timer;
  ArenaApi _api = ArenaApi();
  QuizServer Function() _newQuiz = QuizServer.new; // a bot match marks its answers in a session of its own
  late QuizServer _quiz = _newQuiz();
  int _ticket = 0;
  Duration pollEvery = const Duration(seconds: 2);
  int maxSearchPolls = 7; // 7 polls x 2 s, about 15 seconds with the requests, then Owl Bot steps in

  /// Tests.
  void useApi(ArenaApi a) => _api = a;
  void useQuizServer(QuizServer s) => _newQuiz = () => s;
  ArenaApi get api => _api;
  final _rng = Random();
  late List<({bool correct, int at})> _oppPlan;
  int _tickOfRound = 0;

  @override
  BattleState? build() {
    ref.onDispose(() => _timer?.cancel());
    return null;
  }

  AppContent get _c => ref.read(contentProvider);

  /// Picks an opponent and questions for [topic] ("Mixed", "BNS and BNSS", ...).
  void findMatch(String topic) {
    _timer?.cancel();
    _ticket++; // stops any online search still running
    if (_c.opponents.isEmpty) return; // production has no sample opponents: practice matches do not exist there
    final opp = _c.opponents[_rng.nextInt(_c.opponents.length)];
    final subjects = _subjectsOf(topic);
    final pool = <Question>[
      for (final q in _c.questions)
        if (q.hasAnswer && subjects.contains(q.subjectId)) q,
    ]..shuffle(_rng);
    state = BattleState(opponent: opp, topic: topic, questionIds: [for (final q in pool.take(BattleState.rounds)) q.id]);
  }

  List<String> _subjectsOf(String topic) => switch (topic) {
    'BNS and BNSS' => ['bns', 'bnss'],
    'Constitution' => ['coi'],
    'Contract' => ['ica'],
    _ => ['bns', 'bnss', 'coi', 'ica', 'torts'],
  };

  /// Names (and home cities) for the stand-in opponent. They are used one after another, in a shuffled order, so
  /// the same learner never meets the same name twice in a row and sees every name before one comes back.
  static const _botPeople = <(String, String)>[
    ('Karthik', 'Chennai'),
    ('Meera', 'Coimbatore'),
    ('Arjun', 'Madurai'),
    ('Divya', 'Bengaluru'),
    ('Rahul', 'Hyderabad'),
    ('Ananya', 'Pune'),
    ('Vikram', 'Delhi'),
    ('Sneha', 'Kochi'),
    ('Imran', 'Mumbai'),
    ('Lakshmi', 'Tiruchirappalli'),
    ('Siddharth', 'Jaipur'),
    ('Pooja', 'Salem'),
    ('Naveen', 'Mysuru'),
    ('Harini', 'Vellore'),
    ('Aditya', 'Lucknow'),
    ('Nisha', 'Thiruvananthapuram'),
  ];
  static List<(String, String)> _botQueue = [];
  static String? _lastBot;

  static const _kBotXp = 'bot_xp_v1';

  @visibleForTesting
  void debugCreditBotForTest(String name, int xp) => _creditBot(name, xp);

  /// The XP a bot has earned from the matches played against it on this device (name to XP).
  Map<String, int> _botXpLedger() {
    try {
      final raw = ref.read(prefsProvider).getString(_kBotXp);
      if (raw == null) return {};
      return {for (final e in (jsonDecode(raw) as Map).entries) e.key as String: (e.value as num).toInt()};
    } catch (_) {
      return {};
    }
  }

  /// A bot earns what the learner's result leaves it with (it won when the learner lost), by the same reward table. Its
  /// profile shows this total, so it is real and grows as it plays; nothing is made up.
  void _creditBot(String name, int xp) {
    final ledger = _botXpLedger();
    ledger[name] = (ledger[name] ?? 0) + xp;
    unawaited(ref.read(prefsProvider).setString(_kBotXp, jsonEncode(ledger)));
  }

  @visibleForTesting
  Opponent nextBotOpponent() {
    if (_botQueue.isEmpty) {
      _botQueue = [..._botPeople]..shuffle(_rng);
      // A new round of the list must not begin with the name used last.
      if (_botQueue.length > 1 && _botQueue.first.$1 == _lastBot) {
        _botQueue.add(_botQueue.removeAt(0));
      }
    }
    final p = _botQueue.removeAt(0);
    _lastBot = p.$1;
    return Opponent(name: p.$1, city: p.$2, xp: botBaseXp(p.$1) + (_botXpLedger()[p.$1] ?? 0), won: 0, lost: 0);
  }

  /// Nobody is waiting: the learner plays Owl Bot instead. The opponent is shown with a plain name (a product decision); its moves are
  /// simulated, and the learner's answers are marked by the backend when this device does not hold them.
  void _startBot(int ticket, String topicLabel, String why) {
    if (!_alive(ticket)) return;
    _timer?.cancel();
    final subjects = _subjectsOf(topicLabel);
    final pool = <Question>[
      for (final q in _c.questions)
        if (subjects.contains(q.subjectId)) q,
    ]..shuffle(_rng);
    if (pool.length < BattleState.rounds) {
      state = state!.copyWith(notice: () => 'No opponent was available right now. Please try again later.', endedBecause: () => 'noOpponent');
      return;
    }
    _ticket++; // the search is over
    _quiz = _newQuiz();
    state = BattleState(
      opponent: nextBotOpponent(),
      topic: topicLabel,
      questionIds: [for (final q in pool.take(BattleState.rounds)) q.id],
      bot: true,
      notice: why.isEmpty ? null : why,
    );
    _timer = Timer(const Duration(milliseconds: 1800), () {
      if (state?.bot == true && state!.phase == BattlePhase.found) startCountdown();
    });
  }

  /// The match screen shows the opponent coming to a stop before the countdown, so it takes over from the short automatic wait
  /// after "found" and calls [startCountdown] itself when the animation has finished. Does nothing outside that phase.
  void holdCountdown() {
    if (state?.phase == BattlePhase.found) _timer?.cancel();
  }

  void startCountdown() {
    final s = state;
    if (s == null) return;
    _timer?.cancel();
    state = s.copyWith(phase: BattlePhase.countdown, countdown: 3);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      final cur = state;
      if (cur == null) return t.cancel();
      if (cur.countdown <= 1) {
        t.cancel();
        if (cur.online) {
          _beginOnlineRound();
        } else {
          _beginRound(0);
        }
      } else {
        state = cur.copyWith(countdown: cur.countdown - 1);
      }
    });
  }

  void _beginRound(int i) {
    final s = state;
    if (s == null) return;
    final q = _c.question(s.questionIds[i]);
    _oppPlan = [(correct: _rng.nextDouble() < 0.62, at: 3 + _rng.nextInt(9))];
    _tickOfRound = 0;
    state = s.copyWith(
      startedAt: s.startedAt ?? DateTime.now(),
      phase: BattlePhase.live,
      index: i,
      secondsLeft: BattleState.roundSeconds,
      selected: () => null,
      locked: false,
      oppLocked: false,
      revealed: false,
      correctIndex: () => null,
      notice: () => null,
    );
    assert(q != null);
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  void _tick() {
    final s = state;
    if (s == null || s.phase != BattlePhase.live || s.revealed) return;
    _tickOfRound++;
    final left = s.secondsLeft - 1;
    final oppLocked = s.oppLocked || _tickOfRound >= _oppPlan.first.at;
    state = s.copyWith(secondsLeft: left, oppLocked: oppLocked);
    if (left <= 0) _reveal();
  }

  void select(int i) {
    final s = state;
    if (s == null || s.locked || s.revealed || s.phase != BattlePhase.live) return;
    if (s.online) {
      unawaited(_submitOnline(i));
      return;
    }
    state = s.copyWith(selected: () => i, locked: true);
    _reveal();
  }

  void _reveal() {
    final s = state;
    if (s == null || s.revealed) return;
    _timer?.cancel();
    final q = _c.question(s.questionIds[s.index])!;
    final mine = s.selected;
    if (s.bot && !q.hasAnswer && mine != null) {
      // This device does not hold the answer: the backend marks it (and reveals the right option afterwards).
      unawaited(_markOnServer(q, mine, s.index, _ticket));
      return;
    }
    _applyRound(q, mine == null ? null : mine == q.answer, null);
  }

  Future<void> _markOnServer(Question q, int chosen, int round, int ticket) async {
    final s = state!;
    final fb = await _quiz.answer(
      kind: 'other',
      lessonId: null,
      subjectId: q.subjectId,
      questionIds: s.questionIds,
      questionId: q.id,
      chosenIndex: chosen,
    );
    final cur = state;
    if (ticket != _ticket || cur == null || !cur.bot || cur.index != round || cur.revealed) return;
    // If the backend could not mark it, the round is left unmarked rather than guessed.
    _applyRound(q, fb?.correct, fb?.correctIndex);
  }

  void _applyRound(Question q, bool? meCorrect, int? serverIndex) {
    final s = state;
    if (s == null || s.revealed) return;
    final oppCorrect = _oppPlan.first.correct;
    final me = meCorrect == true ? 10 + (s.secondsLeft ~/ 3) : 0;
    final opp = oppCorrect ? 10 + ((BattleState.roundSeconds - _oppPlan.first.at) ~/ 3) : 0;
    state = s.copyWith(
      revealed: true,
      correctIndex: () => serverIndex,
      results: [
        ...s.results,
        RoundResult(questionId: q.id, me: me, opp: opp, meCorrect: meCorrect, oppCorrect: oppCorrect),
      ],
      notice: () => s.bot && s.selected != null && meCorrect == null ? 'Could not mark this answer. It scores nothing.' : null,
    );
    _timer = Timer(const Duration(milliseconds: 1600), () {
      final cur = state;
      if (cur == null) return;
      if (cur.index + 1 >= BattleState.rounds) {
        state = cur.copyWith(phase: BattlePhase.verdict, finishedAt: DateTime.now());
      } else {
        _beginRound(cur.index + 1);
      }
    });
  }

  // ---------------------------------------------------------------- online

  bool _alive(int t) => t == _ticket && state != null && state!.online;

  /// Finds a real opponent: joins an open battle on the topic, or opens one and waits for somebody to join.
  Future<void> findOnline(String topicLabel) async {
    _timer?.cancel();
    final ticket = ++_ticket;
    final topic = ArenaApi.topicIds[topicLabel] ?? 'mixed';
    state = BattleState(
      opponent: const Opponent(name: 'Looking for an opponent…', city: '', xp: 0, won: 0, lost: 0),
      topic: topicLabel,
      questionIds: const [],
      phase: BattlePhase.lobby,
      online: true,
    );
    final open = await _api.openBattles(topic);
    if (!_alive(ticket)) return;
    if (open == null) return _noHuman(ticket, topicLabel);
    for (final b in open) {
      final joined = await _api.joinBattle(b['id'] as String);
      if (!_alive(ticket)) return;
      if (joined != null) return _matched(ticket, joined);
      if (_api.lastCode == 'ACCOUNT_REQUIRED' || _api.lastCode == 'NETWORK') return _noHuman(ticket, topicLabel);
    }
    final created = await _api.createBattle(topic);
    if (!_alive(ticket)) {
      // The learner left while the request was still in flight: do not leave an open battle behind on the server.
      final orphan = created?['id'];
      if (orphan is String) await _api.cancelBattle(orphan);
      return;
    }
    if (created == null) return _noHuman(ticket, topicLabel);
    final id = created['id'] as String;
    state = state!.copyWith(battleId: id);
    for (var i = 0; i < maxSearchPolls; i++) {
      await Future<void>.delayed(pollEvery);
      if (!_alive(ticket)) return;
      final b = await _api.battle(id);
      if (!_alive(ticket)) return;
      if (b == null) continue; // a dropped request: keep looking
      if (b['status'] == 'active') return _matched(ticket, b);
      if (b['status'] != 'open') return _startBot(ticket, topicLabel, '');
    }
    await _api.cancelBattle(id);
    _startBot(ticket, topicLabel, '');
  }

  /// A real opponent could not be arranged. A learner without an account (or offline) still gets a bot match when
  /// there is a way to mark answers; any other failure is reported honestly.
  void _noHuman(int ticket, String topicLabel) {
    if (!_alive(ticket)) return;
    final code = _api.lastCode;
    if (code == 'ACCOUNT_REQUIRED') {
      return _startBot(ticket, topicLabel, '');
    }
    _fail(ticket);
  }

  /// Plays a specific learner from the "waiting for an opponent" list.
  Future<void> joinOpen(Map<String, dynamic> open) async {
    _timer?.cancel();
    final ticket = ++_ticket;
    final creator = (open['creator'] as Map?)?.cast<String, dynamic>() ?? const {};
    state = BattleState(
      opponent: Opponent(name: creator['name'] as String? ?? 'Opponent', city: creator['city'] as String? ?? '', xp: 0, won: 0, lost: 0, avatarUrl: ApiConfig.avatarUrl(creator['avatarUrl'] as String? ?? '')),
      topic: open['topicLabel'] as String? ?? 'Mixed',
      questionIds: const [],
      phase: BattlePhase.lobby,
      online: true,
    );
    final joined = await _api.joinBattle(open['id'] as String);
    if (!_alive(ticket)) return;
    if (joined == null) {
      const gone = {'BATTLE_NOT_OPEN', 'BATTLE_EXPIRED', 'NOT_FOUND', 'ALREADY_JOINED'};
      return _fail(
        ticket,
        gone.contains(_api.lastCode) ? 'That opponent is no longer waiting. Pick another, or find a new opponent.' : null,
      );
    }
    _matched(ticket, joined);
  }

  void _fail(int ticket, [String? message]) {
    if (!_alive(ticket)) return;
    final code = _api.lastCode;
    final text =
        message ??
        switch (code) {
          'ACCOUNT_REQUIRED' => 'Create an account to play real opponents. Practice matches are open to everyone.',
          'NETWORK' => 'Cannot reach the server. Check your connection, or play a practice match.',
          'UNAUTHORIZED' || 'NO_SESSION' => 'Sign in to play real opponents.',
          _ => 'Could not start a battle. Try again, or play a practice match.',
        };
    final why = message != null ? 'declined' : switch (code) { 'NETWORK' => 'offline', 'ACCOUNT_REQUIRED' || 'UNAUTHORIZED' || 'NO_SESSION' => 'account', _ => 'error' };
    state = state!.copyWith(notice: () => text, endedBecause: () => why);
  }

  void _matched(int ticket, Map<String, dynamic> b) {
    if (!_alive(ticket)) return;
    final o = (b['opponent'] as Map?)?.cast<String, dynamic>() ?? (b['creator'] as Map?)?.cast<String, dynamic>() ?? const {};
    state = state!.copyWith(
      phase: BattlePhase.found,
      battleId: b['id'] as String?,
      opponent: Opponent(name: o['name'] as String? ?? 'Opponent', city: o['city'] as String? ?? '', xp: 0, won: 0, lost: 0, avatarUrl: ApiConfig.avatarUrl(o['avatarUrl'] as String? ?? '')),
    );
    _timer = Timer(const Duration(milliseconds: 1400), () {
      if (_alive(ticket) && state!.phase == BattlePhase.found) startCountdown();
    });
  }

  Future<void> _beginOnlineRound() async {
    final ticket = _ticket;
    final s = state;
    if (s == null || !s.online || s.battleId == null) return;
    final q = await _api.currentQuestion(s.battleId!);
    if (!_alive(ticket)) return;
    if (q == null) {
      // A failed request must not strand the learner: try again shortly, the backend keeps the clock.
      _timer = Timer(const Duration(seconds: 1), _beginOnlineRound);
      return;
    }
    if (q['finished'] == true) return _awaitFinish(ticket);
    final raw = (q['question'] as Map).cast<String, dynamic>();
    final question = Question(
      id: raw['id'] as String,
      subjectId: raw['subjectId'] as String? ?? '',
      topic: raw['topic'] as String? ?? '',
      stem: raw['stem'] as String? ?? '',
      options: [for (final o in (raw['options'] as List? ?? const [])) '$o'],
      answer: -1,
      explanation: '',
    );
    final round = (q['round'] as num).toInt();
    state = state!.copyWith(
      startedAt: state!.startedAt ?? DateTime.now(),
      phase: BattlePhase.live,
      index: round - 1,
      secondsLeft: ((q['secondsLeft'] as num?)?.toInt() ?? BattleState.roundSeconds).clamp(1, BattleState.roundSeconds),
      selected: () => null,
      locked: false,
      oppLocked: false,
      revealed: false,
      current: () => question,
      correctIndex: () => null,
      notice: () => null,
    );
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _onlineTick());
  }

  void _onlineTick() {
    final s = state;
    if (s == null || !s.online || s.phase != BattlePhase.live || s.revealed || s.locked) return;
    final left = s.secondsLeft - 1;
    state = s.copyWith(secondsLeft: left < 0 ? 0 : left);
    if (left <= 0) _onlineTimeout();
  }

  /// No answer in time: the backend records the round as a timeout; asking for the question again moves on.
  Future<void> _onlineTimeout() async {
    final s = state;
    if (s == null || s.revealed) return;
    _timer?.cancel();
    state = s.copyWith(
      locked: true,
      revealed: true,
      results: [
        ...s.results,
        RoundResult(questionId: s.current?.id ?? '', me: 0, opp: 0, meCorrect: null, oppCorrect: null),
      ],
    );
    _timer = Timer(const Duration(milliseconds: 1600), _beginOnlineRound);
  }

  Future<void> _submitOnline(int i) async {
    final ticket = _ticket;
    final s = state!;
    final q = s.current;
    if (q == null || s.battleId == null) return;
    state = s.copyWith(selected: () => i, locked: true, notice: () => null);
    _timer?.cancel();
    final r = await _api.answer(s.battleId!, q.id, i);
    if (!_alive(ticket)) return;
    if (r == null) {
      final code = _api.lastCode;
      if (code == 'NOT_CURRENT_QUESTION' || code == 'BATTLE_COMPLETED' || code == 'ALREADY_FINISHED') {
        return _beginOnlineRound(); // the backend moved on without us
      }
      // A dropped request: let the learner tap again while there is time left.
      state = state!.copyWith(selected: () => null, locked: false, notice: () => 'Connection problem. Tap your answer again.');
      _timer = Timer.periodic(const Duration(seconds: 1), (_) => _onlineTick());
      return;
    }
    final correct = r['correct'] == true;
    state = state!.copyWith(
      revealed: true,
      correctIndex: () => (r['correctIndex'] as num?)?.toInt(),
      results: [
        ...state!.results,
        RoundResult(questionId: q.id, me: (r['points'] as num?)?.toInt() ?? 0, opp: 0, meCorrect: correct, oppCorrect: null),
      ],
    );
    final finished = r['finished'] == true;
    _timer = Timer(const Duration(milliseconds: 1600), () => finished ? _awaitFinish(ticket) : _beginOnlineRound());
  }

  /// Every round answered. The backend ends the battle once the opponent has finished (or their rounds have timed out).
  Future<void> _awaitFinish(int ticket) async {
    if (!_alive(ticket)) return;
    state = state!.copyWith(waiting: true);
    final id = state!.battleId!;
    for (var i = 0; i < 40; i++) {
      final b = await _api.battle(id);
      if (!_alive(ticket)) return;
      if (b != null && b['status'] == 'completed') break;
      await Future<void>.delayed(pollEvery);
      if (!_alive(ticket)) return;
    }
    final r = await _api.result(id);
    if (!_alive(ticket)) return;
    if (r == null) {
      state = state!.copyWith(notice: () => 'The result is not ready yet. Check your battle history in a moment.');
      return;
    }
    final rounds = [for (final x in (r['rounds'] as List? ?? const [])) (x as Map).cast<String, dynamic>()];
    final rewards = (r['rewards'] as Map?)?.cast<String, dynamic>() ?? const {};
    final results = [
      for (final x in rounds)
        RoundResult(
          questionId: x['questionId'] as String,
          me: ((x['me'] as Map?)?['points'] as num?)?.toInt() ?? 0,
          opp: ((x['opponent'] as Map?)?['points'] as num?)?.toInt() ?? 0,
          meCorrect: (x['me'] as Map?)?['timedOut'] == true ? null : (x['me'] as Map?)?['correct'] as bool?,
          oppCorrect: (x['opponent'] as Map?)?['correct'] as bool?,
        ),
    ];
    state = state!.copyWith(
      phase: BattlePhase.verdict,
      finishedAt: DateTime.now(),
      waiting: false,
      results: results,
      outcome: r['outcome'] as String? ?? 'loss',
      earnedXp: (rewards['xp'] as num?)?.toInt() ?? 0,
      earnedCoins: (rewards['coins'] as num?)?.toInt() ?? 0,
    );
    unawaited(ref.read(serverSyncProvider.notifier).afterQuiz()); // totals, league points and achievements come from the backend
  }

  /// A bot match is practice that still pays: XP and coins by result, kept on this device (the backend does not pay for bot matches).
  /// Pays once per match: a second call for the same match returns null.
  ({int xp, int coins})? payBotMatch(String outcome) {
    final s = state;
    if (s == null || !s.bot || s.earnedXp > 0 || s.earnedCoins > 0) return null;
    final r = switch (outcome) {
      'win' => botWinReward,
      'draw' => botDrawReward,
      _ => botLossReward,
    };
    state = s.copyWith(earnedXp: r.xp, earnedCoins: r.coins);
    _creditBot(s.opponent.name, switch (outcome) { 'win' => botLossReward.xp, 'draw' => botDrawReward.xp, _ => botWinReward.xp });
    final user = ref.read(userProvider.notifier);
    user.applyProgress(xp: r.xp, weeklyXp: r.xp, coins: r.coins);
    ref.read(progressProvider.notifier).botMatchDone(won: outcome == 'win', lost: outcome == 'loss');
    if (outcome == 'win') {
      ref.read(progressProvider.notifier).battleWon();
      ref.read(achievementUnlockProvider.notifier).unlock('a2'); // First victory
    }
    return r;
  }

  void clear() {
    _timer?.cancel();
    final s = state;
    _ticket++;
    // Leaving a search cancels the open battle. Leaving a running one forfeits it: the backend times the rounds out.
    if (s != null && s.online && s.battleId != null && s.phase != BattlePhase.verdict) unawaited(_api.cancelBattle(s.battleId!));
    state = null;
  }
}

final battleProvider = NotifierProvider<BattleController, BattleState?>(BattleController.new);
