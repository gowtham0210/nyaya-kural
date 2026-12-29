import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/arena.dart';
import '../data/remote/api_config.dart';
import '../data/remote/arena_api.dart';
import '../data/remote/backend_auth.dart';
import '../data/remote/exam_server.dart';
import '../data/remote/learner_api.dart';
import '../data/models/exam.dart';
import 'achievement_state.dart';
import 'account.dart';
import '../data/remote/quiz_server.dart';
import 'app_state.dart';
import 'arena_server_state.dart';
import 'exam_state.dart';
import 'progress_state.dart';

/// Keeps the learner's server-owned data and this device in step.
///
/// * Totals (XP, coins, streak, accuracy) come from the backend. This device never adds to them once the backend
///   pays rewards (`rewardsEnabled` in `GET /me`); until then the app's old local totals stay as they were.
/// * Saved and read items and settings are written to the backend as they change and read back after sign-in, so
///   they survive logout, reinstall and a login on another device.
/// * When a different account signs in on this device, the previous account's local library is dropped first.
class ServerSync extends Notifier<int> {
  static const _kOwner = 'synced_user_id_v1';
  static const _kGoalPending = 'goal_pending_v1';
  static const _kSettingsPending = 'settings_pending_v1';

  LearnerApi _api = LearnerApi();
  ExamServer _exams = ExamServer();
  ArenaApi _arena = ArenaApi();
  ArenaApi get arena => _arena;
  Future<void>? _running;

  /// True once the backend has said it pays rewards. Then XP, coins and streak change only from its numbers.
  bool serverRewards = false;

  @override
  int build() => 0;

  /// Tests.
  // ignore: use_setters_to_change_properties
  void useApi(LearnerApi api, {ExamServer? exams, ArenaApi? arena}) {
    _api = api;
    if (arena != null) _arena = arena;
    if (exams != null) _exams = exams;
  }
  LearnerApi get api => _api;

  bool get _hasSession => BackendAuth.instance.signedIn;

  /// Opens a chapter chest on the backend. Without an account (demo and tests) there is no server to ask: `local`.
  Future<({String state, int coins, int? coinsTotal})> claimChapterChest(String chapterId) async {
    if (!_hasSession) return (state: 'local', coins: chapterChestCoinsLocal, coinsTotal: null);
    return _api.claimChapterChest(chapterId);
  }
  static const chapterChestCoinsLocal = 50;

  /// Reads everything back (single-flight). Safe to call often.
  Future<void> pull() => _running ??= _pull().whenComplete(() => _running = null);

  Future<void> _pull() async {
    final uid = BackendAuth.instance.userId;
    if (uid == null) return;
    final prefs = ref.read(prefsProvider);
    final previous = prefs.getString(_kOwner);
    final newAccount = previous != null && previous != uid;
    // First sync on this install: items the learner really saved here (the key exists only after a tap) are kept and
    // sent up. Without it the list is just the app's demo entries, which are not theirs. After that the server wins,
    // so an item removed on another device is not brought back.
    // Saved items are kept per account, so only this account's own key counts.
    final hadOwnLocal = previous == null && prefs.containsKey(scopedKey('library_saved_v1', uid));
    if (newAccount) {
      ref.read(serverLeagueProvider.notifier).set(null);
      ref.read(serverAchievementsProvider.notifier).set(null);
    }
    await _retryPendingQuizzes(uid);

    final me = await _api.me();
    if (me == null) return; // offline: keep what is on the device
    serverRewards = me['rewardsEnabled'] == true;
    ref.read(userProvider.notifier).syncFromServer(me);
    // A real account's profile comes from the server (a guest account keeps the on-device profile).
    if (!BackendAuth.instance.isAnonymous) ref.read(userProvider.notifier).adoptServerProfile(me);

    // Continue Learning: the lessons this account has passed come back from the backend, so progress follows the account
    // across logout, a reinstall and another device. The Daily Quiz has its own server-day rules and is not touched here.
    final passed = await _api.completedLessons();
    if (passed != null) ref.read(progressProvider.notifier).mergeCompletedLessons(passed);

    final lib = await _api.library();
    if (lib != null) {
      final notifier = ref.read(libraryProvider.notifier);
      if (hadOwnLocal) {
        // Items saved on this device that the server does not know yet are sent up (idempotent), not lost.
        final local = ref.read(libraryProvider);
        for (final k in local.saved.difference(lib.saved)) {
          unawaited(_api.setSaved(k, true));
        }
        unawaited(_api.readBulk(local.read.difference(lib.read)));
        notifier.replaceFromServer(saved: {...lib.saved, ...local.saved}, read: {...lib.read, ...local.read});
      } else {
        notifier.replaceFromServer(saved: lib.saved, read: lib.read);
      }
    }

    final st = await _api.settings();
    if (st != null) {
      final pending = prefs.getString(_kGoalPending);
      final pendingSettings = _pendingSettings();
      final send = ref.read(settingsProvider.notifier).applyServer(st, pendingGoal: pending, pendingSettings: pendingSettings);
      if (pendingSettings.isNotEmpty) {
        // Changes made here that the backend never received (offline, or before sign-up) win over its older copy, and go up now.
        if (await _api.patchSettings(pendingSettings)) await prefs.remove(_kSettingsPending);
      }
      if (send && pending != null) {
        if (await _api.patchSettings({'goalId': pending})) await prefs.remove(_kGoalPending);
      } else {
        await prefs.remove(_kGoalPending);
      }
    }
    await _pullExamHistory();
    await pullArena(firstLoad: true);
    await prefs.setString(_kOwner, uid);
    state++;
  }

  /// League standings and achievements, from the backend. Only used once the backend pays rewards: before that its
  /// weekly points are all zero and the app keeps showing its own sample table and achievement list.
  ///
  /// One read runs at a time. A call that arrives meanwhile (a second quiz finishing) asks for one more read straight after
  /// it, so the league shown is never an older answer arriving late, and each award is looked at in order.
  Future<void> pullArena({bool firstLoad = false}) {
    final running = _arenaRunning;
    if (running != null) {
      _arenaAgain = true;
      return running;
    }
    return _arenaRunning = _runArena(firstLoad).whenComplete(() => _arenaRunning = null);
  }

  Future<void>? _arenaRunning;
  bool _arenaAgain = false;

  Future<void> _runArena(bool firstLoad) async {
    do {
      _arenaAgain = false;
      await _pullArena(firstLoad: firstLoad);
      firstLoad = false;
    } while (_arenaAgain);
  }

  Future<void> _pullArena({bool firstLoad = false}) async {
    if (!serverRewards || !_hasSession) return;
    final list = await _arena.achievements();
    if (list != null) {
      final next = {for (final a in list) a['id'] as String: (progress: (a['progress'] as num?)?.toInt() ?? 0, earned: a['earned'] == true)};
      final announce = ref.read(achievementUnlockProvider.notifier);
      final fresh = [for (final e in next.entries) if (e.value.earned) e.key];
      // The first time this install sees the account, what is already earned is not announced again.
      if (firstLoad || ref.read(serverAchievementsProvider) == null) {
        announce.markKnown(fresh);
      } else {
        for (final id in fresh) {
          announce.unlock(id);
        }
      }
      ref.read(serverAchievementsProvider.notifier).set(next);
    }
    final mine = await _arena.myLeague();
    if (mine == null) return;
    final tier = ((mine['league'] as Map?)?['index'] as num?)?.toInt() ?? 0;
    ref.read(userProvider.notifier).setWeeklyXp((mine['points'] as num?)?.toInt() ?? 0);
    final board = await _arena.leagueBoard(tier);
    ref.read(serverLeagueProvider.notifier).set(ServerLeague(
          tierIndex: tier,
          rank: (mine['rank'] as num?)?.toInt(),
          points: (mine['points'] as num?)?.toInt() ?? 0,
          participants: (mine['participants'] as num?)?.toInt() ?? 0,
          secondsLeft: (((mine['season'] as Map?)?['secondsLeft']) as num?)?.toInt() ?? 0,
          zone: mine['zone'] as String? ?? 'safe',
          entries: [
            for (final x in board?.items ?? const <Map<String, dynamic>>[])
              // No points yet means no rank yet.
              LeagueEntry(rank: ((x['points'] as num?) ?? 0) > 0 ? (x['rank'] as num?)?.toInt() ?? 0 : 0, name: x['name'] as String? ?? 'Learner', city: x['city'] as String? ?? '', xp: (x['points'] as num?)?.toInt() ?? 0, you: x['isMe'] == true, avatarUrl: ApiConfig.avatarUrl(x['avatarUrl'] as String? ?? ''))
          ],
        ));
  }

  Future<void> _pullExamHistory() async {
    final list = await _exams.history();
    if (list == null) return;
    final content = ref.read(contentProvider);
    final attempts = ref.read(attemptsProvider.notifier);
    final known = {for (final a in ref.read(attemptsProvider)) a.id: a};
    final fetched = <MockAttempt>[];
    for (final item in list) {
      final id = item['attemptId'] as String;
      final r = await _exams.result(id);
      if (r == null) {
        if (known[id] != null) fetched.add(known[id]!); // keep what is already shown
        continue;
      }
      MockExam? exam;
      for (final e in content.exams) {
        if (e.id == r['examId']) exam = e;
      }
      fetched.add(ExamScoring.fromServer(r, exam: exam));
    }
    attempts.mergeServer(fetched, sampleIds: {for (final a in content.seedAttempts) a.id});
  }

  // ---- changes made on this device, sent to the backend (fire and forget; the next pull repairs any gap) ----
  void pushSaved(String key, bool saved) {
    if (_hasSession) unawaited(_api.setSaved(key, saved));
  }

  void pushRead(String key, bool read) {
    if (_hasSession) unawaited(_api.setRead(key, read));
  }

  void pushReadAll(Iterable<String> keys) {
    if (_hasSession) unawaited(_api.readBulk(keys));
  }

  /// Sends the learner's exam pick. With no account yet, or when the request fails, it is remembered and sent after sign-in.
  Future<void> pushGoal(String id) async {
    final prefs = ref.read(prefsProvider);
    if (_hasSession && await _api.patchSettings({'goalId': id})) {
      await prefs.remove(_kGoalPending);
    } else {
      await prefs.setString(_kGoalPending, id);
    }
  }

  /// Settings changed here that the backend has not confirmed yet (key to value).
  Map<String, Object?> _pendingSettings() {
    final raw = ref.read(prefsProvider).getString(_kSettingsPending);
    if (raw == null) return {};
    try {
      return {...(jsonDecode(raw) as Map).cast<String, Object?>()};
    } catch (_) {
      return {};
    }
  }

  /// Sends changed settings. One the backend did not accept (no connection, or no account yet) is remembered and sent after
  /// the next sign-in, instead of being replaced by the backend's older copy (a Sound or Haptics switch must stay as set).
  Future<void> pushSettings(Map<String, Object?> body) async {
    final prefs = ref.read(prefsProvider);
    final pending = _pendingSettings();
    if (_hasSession && await _api.patchSettings(body)) {
      for (final k in body.keys) {
        pending.remove(k);
      }
    } else {
      pending.addAll({for (final e in body.entries) if (e.key != 'goalId') e.key: e.value}); // the exam goal has its own handling
    }
    if (pending.isEmpty) {
      await prefs.remove(_kSettingsPending);
    } else {
      await prefs.setString(_kSettingsPending, jsonEncode(pending));
    }
  }

  /// Quiz sessions whose completion did not reach the backend earlier are finished now. Sessions the backend will
  /// never accept (gone, not this account's) are dropped; the rest stay queued for the next sync.
  Future<void> _retryPendingQuizzes(String uid) async {
    final prefs = ref.read(prefsProvider);
    final pending = AccountStore.pendingQuizzes(prefs, uid);
    if (pending.isEmpty) return;
    final server = QuizServer();
    final keep = <String>[];
    for (final sid in pending) {
      final status = await server.completeById(sid);
      if (status == 0 || status >= 500 || status == 401 || status == 429) keep.add(sid);
    }
    await AccountStore.setPendingQuizzes(prefs, uid, keep);
  }

  /// After a quiz has been completed on the backend: re-read the totals.
  Future<void> afterQuiz() async {
    if (!_hasSession) return;
    final me = await _api.me();
    if (me == null) return;
    serverRewards = me['rewardsEnabled'] == true;
    ref.read(userProvider.notifier).syncFromServer(me, announceCoins: true);
    await pullArena();
  }
}

final serverSyncProvider = NotifierProvider<ServerSync, int>(ServerSync.new);
