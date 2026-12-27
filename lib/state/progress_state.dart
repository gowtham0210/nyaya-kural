import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/exam.dart';
import 'account.dart';
import 'app_state.dart';
import 'server_sync.dart';

class MistakeEntry {
  const MistakeEntry({required this.questionId, required this.status, required this.when, this.kind = mistakePractice, this.lessonId, this.at});

  final String questionId;

  /// needsWork | checking | fixed
  final String status;

  /// Display text kept for older saved entries; [whenLabel] is worked out from [at] when that is known.
  final String when;

  /// Where the question was got wrong: [mistakeDaily], [mistakeLesson] or [mistakePractice].
  final String kind;

  /// The lesson it belongs to, when [kind] is [mistakeLesson].
  final String? lessonId;

  /// When it was last got wrong (ISO 8601).
  final String? at;

  static const mistakeDaily = 'daily';
  static const mistakeLesson = 'lesson';
  static const mistakePractice = 'practice';

  MistakeEntry copyWith({String? status, String? when, String? kind, String? lessonId, String? at}) =>
      MistakeEntry(questionId: questionId, status: status ?? this.status, when: when ?? this.when, kind: kind ?? this.kind, lessonId: lessonId ?? this.lessonId, at: at ?? this.at);

  /// "today", "1 day ago", "3 days ago".
  String whenLabel([DateTime? now]) {
    final t = at == null ? null : DateTime.tryParse(at!);
    if (t == null) return when;
    final n = now ?? DateTime.now();
    final days = DateTime(n.year, n.month, n.day).difference(DateTime(t.year, t.month, t.day)).inDays;
    return days <= 0 ? 'today' : (days == 1 ? '1 day ago' : '$days days ago');
  }
}

/// Learning progress for the current learner (local state only).
class Progress {
  const Progress({
    this.completedLessons = const {},
    this.dailyQuizDone = false,
    this.minutesToday = 6,
    this.xpToday = 30,
    this.activeToday = false,
    this.battleWinsToday = 0,
    this.questionsToday = 0,
    this.correctToday = 0,
    this.mistakes = const [],
    this.openedChest = false,
    this.claimedChests = const {},
    this.botWon = 0,
    this.botLost = 0,
    this.firstWin = false,
    this.stayOrders = 1,
    this.leaguePromotedSeen = false,
    this.dailyLimit = 3,
    this.setsUsed = 0,
  });

  final Set<String> completedLessons;
  final bool dailyQuizDone;
  final int minutesToday;
  final int xpToday;

  /// True once a quiz has been completed today (extends the streak).
  final bool activeToday;
  final int battleWinsToday;
  final int questionsToday;
  final int correctToday;
  final List<MistakeEntry> mistakes;
  final bool openedChest;

  /// Chapters whose end-of-path reward chest has been opened (kept for good, unlike the daily chest).
  final Set<String> claimedChests;

  /// Matches against the practice bot, kept on this device (the backend does not count them). Not reset daily.
  final int botWon;
  final int botLost;
  final bool firstWin;
  final int stayOrders;
  final bool leaguePromotedSeen;

  /// Free practice sets per day (Pro removes the limit).
  final int dailyLimit;
  final int setsUsed;

  Map<String, dynamic> toJson() => {
        'completedLessons': completedLessons.toList(),
        'dailyQuizDone': dailyQuizDone,
        'minutesToday': minutesToday,
        'xpToday': xpToday,
        'activeToday': activeToday,
        'battleWinsToday': battleWinsToday,
        'questionsToday': questionsToday,
        'correctToday': correctToday,
        'mistakes': [for (final m in mistakes) {'q': m.questionId, 's': m.status, 'w': m.when, 'k': m.kind, if (m.lessonId != null) 'l': m.lessonId, if (m.at != null) 't': m.at}],
        'openedChest': openedChest,
        'claimedChests': claimedChests.toList(),
        'botWon': botWon,
        'botLost': botLost,
        'firstWin': firstWin,
        'stayOrders': stayOrders,
        'leaguePromotedSeen': leaguePromotedSeen,
        'setsUsed': setsUsed,
      };

  /// [day] is the day the snapshot was taken; the "today" counters start again on a new day.
  static Progress fromJson(Map<String, dynamic> j, {required bool sameDay}) {
    int n(String k, int d) => (j[k] as num?)?.toInt() ?? d;
    bool b(String k) => j[k] == true;
    return Progress(
      completedLessons: {...?(j['completedLessons'] as List?)?.cast<String>()},
      dailyQuizDone: sameDay && b('dailyQuizDone'),
      minutesToday: sameDay ? n('minutesToday', 0) : 0,
      xpToday: sameDay ? n('xpToday', 0) : 0,
      activeToday: sameDay && b('activeToday'),
      battleWinsToday: sameDay ? n('battleWinsToday', 0) : 0,
      questionsToday: sameDay ? n('questionsToday', 0) : 0,
      correctToday: sameDay ? n('correctToday', 0) : 0,
      mistakes: [
        for (final m in (j['mistakes'] as List? ?? const []))
          MistakeEntry(questionId: (m as Map)['q'] as String, status: m['s'] as String, when: m['w'] as String, kind: m['k'] as String? ?? MistakeEntry.mistakePractice, lessonId: m['l'] as String?, at: m['t'] as String?),
      ],
      // Today's chest only: a chest opened on an earlier day must not read as "already opened" today.
      openedChest: sameDay && b('openedChest'),
      claimedChests: {...?(j['claimedChests'] as List?)?.cast<String>()},
      botWon: n('botWon', 0),
      botLost: n('botLost', 0),
      firstWin: b('firstWin'),
      stayOrders: n('stayOrders', 1),
      leaguePromotedSeen: b('leaguePromotedSeen'),
      setsUsed: sameDay ? n('setsUsed', 0) : 0,
    );
  }

  int get toReview => mistakes.where((m) => m.status != 'fixed').length;

  Progress copyWith({
    Set<String>? completedLessons,
    bool? dailyQuizDone,
    int? minutesToday,
    int? xpToday,
    bool? activeToday,
    int? battleWinsToday,
    int? questionsToday,
    int? correctToday,
    List<MistakeEntry>? mistakes,
    bool? openedChest,
    Set<String>? claimedChests,
    int? botWon,
    int? botLost,
    bool? firstWin,
    int? stayOrders,
    bool? leaguePromotedSeen,
    int? setsUsed,
  }) =>
      Progress(
        completedLessons: completedLessons ?? this.completedLessons,
        dailyQuizDone: dailyQuizDone ?? this.dailyQuizDone,
        minutesToday: minutesToday ?? this.minutesToday,
        xpToday: xpToday ?? this.xpToday,
        activeToday: activeToday ?? this.activeToday,
        battleWinsToday: battleWinsToday ?? this.battleWinsToday,
        questionsToday: questionsToday ?? this.questionsToday,
        correctToday: correctToday ?? this.correctToday,
        mistakes: mistakes ?? this.mistakes,
        openedChest: openedChest ?? this.openedChest,
        claimedChests: claimedChests ?? this.claimedChests,
        botWon: botWon ?? this.botWon,
        botLost: botLost ?? this.botLost,
        firstWin: firstWin ?? this.firstWin,
        stayOrders: stayOrders ?? this.stayOrders,
        leaguePromotedSeen: leaguePromotedSeen ?? this.leaguePromotedSeen,
        dailyLimit: dailyLimit,
        setsUsed: setsUsed ?? this.setsUsed,
      );
}

class ProgressNotifier extends Notifier<Progress> {
  @override
  Progress build() {
    // One learner's progress at a time: a different account starts from that account's own saved copy (or empty).
    final uid = ref.watch(accountIdProvider);
    if (!ref.watch(noDemoDataProvider) && uid == signedOutId) return _initial();
    final prefs = ref.read(prefsProvider);
    if (uid != signedOutId) {
      listenSelf((_, next) => AccountStore.saveProgress(prefs, uid, {...next.toJson(), 'day': dayKey()}));
    }
    final saved = uid == signedOutId ? null : AccountStore.loadProgress(prefs, uid);
    if (saved != null) {
      try {
        return Progress.fromJson(saved, sameDay: saved['day'] == dayKey());
      } catch (_) {}
    }
    return ref.watch(noDemoDataProvider) ? const Progress(minutesToday: 0, xpToday: 0) : _initial();
  }

  static Progress _initial() => const Progress(
        completedLessons: {'bns-body-1', 'bns-body-2'},
        mistakes: [
          MistakeEntry(questionId: 'bns-1', status: 'needsWork', when: 'today'),
          MistakeEntry(questionId: 'bns-2', status: 'needsWork', when: 'today'),
          MistakeEntry(questionId: 'bns-3', status: 'needsWork', when: 'today'),
          MistakeEntry(questionId: 'bns-4', status: 'needsWork', when: '4 days ago'),
          MistakeEntry(questionId: 'bnss-6', status: 'needsWork', when: '4 days ago'),
          MistakeEntry(questionId: 'coi-14', status: 'needsWork', when: '5 days ago'),
          MistakeEntry(questionId: 'ica-3', status: 'needsWork', when: '5 days ago'),
          MistakeEntry(questionId: 'tort-2', status: 'checking', when: '3 days ago'),
          MistakeEntry(questionId: 'bns-9', status: 'checking', when: '3 days ago'),
          MistakeEntry(questionId: 'coi-11', status: 'checking', when: '3 days ago'),
          MistakeEntry(questionId: 'bnss-5', status: 'fixed', when: '1 week ago'),
          MistakeEntry(questionId: 'ica-9', status: 'fixed', when: '1 week ago'),
        ],
      );

  /// Applies the outcome of a finished quiz. Returns the XP earned.
  int finishQuiz({
    required int correct,
    required int total,
    required int xp,
    String? lessonId,
    bool daily = false,
    int minutes = 3,
    bool applyTotals = true,
  }) {
    final p = state;
    state = p.copyWith(
      completedLessons: lessonId == null ? null : {...p.completedLessons, lessonId},
      dailyQuizDone: daily ? true : p.dailyQuizDone,
      minutesToday: p.minutesToday + minutes,
      xpToday: p.xpToday + xp,
      activeToday: true,
      questionsToday: p.questionsToday + total,
      correctToday: p.correctToday + correct,
      firstWin: true,
      setsUsed: p.setsUsed + 1,
    );
    // When the backend pays the rewards, XP, coins and streak come back from it instead (ServerSync.afterQuiz).
    if (!applyTotals) return xp;
    final u = ref.read(userProvider);
    // The streak grows once a day, on the first completed quiz.
    final newStreak = p.activeToday ? u.streak : u.streak + 1;
    ref.read(userProvider.notifier).applyProgress(xp: xp, weeklyXp: xp, streak: newStreak, coins: correct * 2);
    return xp;
  }

  /// Saves a wrong answer, with where it happened: [kind] is [MistakeEntry.mistakeDaily], [MistakeEntry.mistakeLesson]
  /// (with its [lessonId]) or [MistakeEntry.mistakePractice].
  void recordMistake(String qid, {String kind = MistakeEntry.mistakePractice, String? lessonId}) {
    final list = [...state.mistakes];
    final i = list.indexWhere((m) => m.questionId == qid);
    final now = DateTime.now().toIso8601String();
    if (i >= 0) {
      // Got wrong again: back to "needs work", filed under where it went wrong this time.
      list[i] = MistakeEntry(questionId: qid, status: 'needsWork', when: 'today', kind: kind, lessonId: lessonId, at: now);
    } else {
      list.insert(0, MistakeEntry(questionId: qid, status: 'needsWork', when: 'today', kind: kind, lessonId: lessonId, at: now));
    }
    state = state.copyWith(mistakes: list);
  }

  /// A question that was missed before is now answered correctly: it is fixed.
  void fixMistakeIfAny(String qid) {
    final i = state.mistakes.indexWhere((m) => m.questionId == qid && m.status != 'fixed');
    if (i < 0) return;
    setMistakeStatus(qid, 'fixed');
  }

  void setMistakeStatus(String qid, String status) {
    state = state.copyWith(
      mistakes: [for (final m in state.mistakes) m.questionId == qid ? m.copyWith(status: status) : m],
    );
  }

  void removeMistake(String qid) => state = state.copyWith(mistakes: [for (final m in state.mistakes) if (m.questionId != qid) m]);
  void openChest() => state = state.copyWith(openedChest: true);

  /// Marks a chapter's chest as opened. False when it already was (so the reward is never paid twice).
  bool claimChapterChest(String chapterId) {
    if (state.claimedChests.contains(chapterId)) return false;
    state = state.copyWith(claimedChests: {...state.claimedChests, chapterId});
    return true;
  }
  void promotedSeen() => state = state.copyWith(leaguePromotedSeen: true);
  void useStayOrder() => state = state.copyWith(stayOrders: (state.stayOrders - 1).clamp(0, 9));
  void resetDay() => state = state.copyWith(dailyQuizDone: false, xpToday: ref.read(noDemoDataProvider) ? 0 : 30, activeToday: false, battleWinsToday: 0, minutesToday: ref.read(noDemoDataProvider) ? 0 : 6, questionsToday: 0, correctToday: 0, setsUsed: 0);
  /// Lessons the backend knows this account has passed, added to what this device has. Never removes a lesson, so progress made
  /// here (or before the backend kept it) is not lost; the same account on another device gets back what was passed there.
  void mergeCompletedLessons(Set<String> fromServer) {
    final merged = {...state.completedLessons, ...fromServer};
    if (merged.length != state.completedLessons.length) state = state.copyWith(completedLessons: merged);
  }

  void battleWon() => state = state.copyWith(battleWinsToday: state.battleWinsToday + 1);

  /// A finished practice-bot match: counts toward the battle record shown on the Arena.
  void botMatchDone({required bool won, required bool lost}) => state = state.copyWith(botWon: state.botWon + (won ? 1 : 0), botLost: state.botLost + (lost ? 1 : 0));
  void resetAll() => state = ref.read(noDemoDataProvider) ? const Progress(minutesToday: 0, xpToday: 0) : _initial();
}

final progressProvider = NotifierProvider<ProgressNotifier, Progress>(ProgressNotifier.new);

/// Bookmarks (questions, laws, feed items, judgments, tips) and read/unread state.
class LibraryState {
  const LibraryState({this.saved = const {}, this.read = const {}});

  /// Keys look like `q:bns-1`, `law:bns-103`, `feed:hc-1`, `judg:puttaswamy`, `tip:tip-1`.
  final Set<String> saved;
  final Set<String> read;

  bool isSaved(String key) => saved.contains(key);
  bool isRead(String key) => read.contains(key);
  Iterable<String> ofType(String prefix) => saved.where((k) => k.startsWith('$prefix:')).map((k) => k.substring(prefix.length + 1));
}

class LibraryNotifier extends Notifier<LibraryState> {
  String get _kSaved => scopedKey('library_saved_v1', ref.read(accountIdProvider));
  String get _kRead => scopedKey('library_read_v1', ref.read(accountIdProvider));

  @override
  LibraryState build() {
    final uid = ref.watch(accountIdProvider);
    final p = ref.read(prefsProvider);
    // In production a new or signed-out account starts with nothing saved, never the sample items.
    if (ref.watch(noDemoDataProvider) && uid != signedOutId && p.getStringList(scopedKey('library_saved_v1', uid)) == null) return const LibraryState();
    if (ref.watch(noDemoDataProvider) && uid == signedOutId) return const LibraryState();
    final saved = p.getStringList(_kSaved);
    final read = p.getStringList(_kRead);
    return LibraryState(
      saved: saved == null ? {'q:bns-1', 'q:coi-3', 'feed:art-1', 'judg:puttaswamy', 'law:bns-103'} : saved.toSet(),
      read: read?.toSet() ?? {'feed:art-2', 'judg:maneka'},
    );
  }

  /// Returns true when the item is now saved.
  bool toggleSaved(String key) {
    final s = {...state.saved};
    final nowSaved = !s.remove(key);
    if (nowSaved) s.add(key);
    state = LibraryState(saved: s, read: state.read);
    ref.read(prefsProvider).setStringList(_kSaved, s.toList());
    ref.read(serverSyncProvider.notifier).pushSaved(key, nowSaved);
    return nowSaved;
  }

  void markRead(String key) {
    if (state.read.contains(key)) return;
    final r = {...state.read, key};
    state = LibraryState(saved: state.saved, read: r);
    ref.read(prefsProvider).setStringList(_kRead, r.toList());
    ref.read(serverSyncProvider.notifier).pushRead(key, true);
  }

  void toggleRead(String key) {
    final r = {...state.read};
    final nowRead = !r.remove(key);
    if (nowRead) r.add(key);
    state = LibraryState(saved: state.saved, read: r);
    ref.read(prefsProvider).setStringList(_kRead, r.toList());
    ref.read(serverSyncProvider.notifier).pushRead(key, nowRead);
  }

  void markAllRead(Iterable<String> keys) {
    final r = {...state.read, ...keys};
    state = LibraryState(saved: state.saved, read: r);
    ref.read(prefsProvider).setStringList(_kRead, r.toList());
    ref.read(serverSyncProvider.notifier).pushReadAll(keys);
  }

  /// The backend's lists replace what is shown (after sign-in or on a new device).
  void replaceFromServer({required Set<String> saved, required Set<String> read}) {
    state = LibraryState(saved: saved, read: read);
    final p = ref.read(prefsProvider);
    p.setStringList(_kSaved, saved.toList());
    p.setStringList(_kRead, read.toList());
  }

  /// Another account signed in: forget the previous one's saved and read items.
  Future<void> clearLocal() async {
    final p = ref.read(prefsProvider);
    await p.remove(_kSaved);
    await p.remove(_kRead);
    state = const LibraryState();
  }
}

final libraryProvider = NotifierProvider<LibraryNotifier, LibraryState>(LibraryNotifier.new);

/// Notification inbox read state.
class InboxNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() => {'n4', 'n5', 'n6', 'n7'};
  void markRead(String id) => state = {...state, id};
  void markAll(Iterable<String> ids) => state = {...state, ...ids};
}

final inboxReadProvider = NotifierProvider<InboxNotifier, Set<String>>(InboxNotifier.new);

/// Mock exam attempts (history).
class AttemptsNotifier extends Notifier<List<MockAttempt>> {
  @override
  List<MockAttempt> build() {
    ref.watch(accountIdProvider);
    return ref.watch(noDemoDataProvider) ? const [] : ref.read(contentProvider).seedAttempts;
  }

  void add(MockAttempt a) => state = [a, ...state];
  MockAttempt? byId(String id) {
    for (final a in state) {
      if (a.id == id) return a;
    }
    return null;
  }

  /// Swaps in the backend's graded copy of an attempt (same id).
  void replace(MockAttempt a) => state = [for (final x in state) x.id == a.id ? a : x];

  /// The learner's real history from the backend replaces the app's sample attempts. Attempts made offline on this
  /// device (ids starting `att-`) are kept until the backend has them.
  void mergeServer(List<MockAttempt> server, {required Set<String> sampleIds}) {
    final ids = {for (final a in server) a.id};
    state = [...server, for (final a in state) if (!ids.contains(a.id) && !sampleIds.contains(a.id) && a.id.startsWith('att-')) a]
      ..sort((x, y) => y.finishedAt.compareTo(x.finishedAt));
  }

  void clear() => state = [];
}

final attemptsProvider = NotifierProvider<AttemptsNotifier, List<MockAttempt>>(AttemptsNotifier.new);

String encodeJson(Object o) => jsonEncode(o);
