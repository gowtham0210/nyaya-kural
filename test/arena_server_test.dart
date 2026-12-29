import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nyaya_kural/data/remote/arena_api.dart';
import 'package:nyaya_kural/data/remote/backend_auth.dart';
import 'package:nyaya_kural/data/remote/exam_server.dart';
import 'package:nyaya_kural/data/remote/learner_api.dart';
import 'package:nyaya_kural/data/remote/token_store.dart';
import 'package:nyaya_kural/data/repositories/content_source.dart';
import 'package:nyaya_kural/state/achievement_state.dart';
import 'package:nyaya_kural/state/app_state.dart';
import 'package:nyaya_kural/state/arena_server_state.dart';
import 'package:nyaya_kural/state/battle_state.dart';
import 'package:nyaya_kural/state/league_state.dart';
import 'package:nyaya_kural/state/server_sync.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response ok(Object data, [int status = 200]) => http.Response(jsonEncode({'success': true, 'data': data}), status, headers: {'content-type': 'application/json'});
http.Response err(int s, String c) => http.Response(jsonEncode({'success': false, 'error': {'code': c, 'message': 'm'}}), s);

void main() {
  final content = const MockContentSource().loadSync();
  late List<http.Request> calls;
  late Map<String, dynamic> me;
  late List<dynamic> achievements;
  late Map<String, dynamic> myLeague;
  late List<dynamic> board;
  var round = 1;
  var openBattles = <dynamic>[];
  var joinFails = false;
  var accountRequired = false;
  var offline = false;
  var createDelay = Duration.zero; // how long the fake server takes to answer POST /battles
  var battleStatus = 'open';

  Future<ProviderContainer> boot() async {
    SharedPreferences.setMockInitialValues({});
    final p = await SharedPreferences.getInstance();
    final client = MockClient((req) async {
      calls.add(req);
      if (offline) throw http.ClientException('offline');
      final path = req.url.path.replaceFirst('/api/v1', '');
      if (path == '/auth/guest') return ok({'user': {'id': 'u1', 'role': 'learner', 'isAnonymous': true}, 'accessToken': 'a', 'refreshToken': 'r', 'expiresIn': 900}, 201);
      if (path == '/me') return ok(me);
      if (path == '/me/library') return ok({'saved': [], 'read': []});
      if (path == '/me/settings') return ok({});
      if (path == '/me/exam-attempts') return ok([]);
      if (path == '/me/achievements') return ok(achievements);
      if (path == '/me/league') return ok(myLeague);
      if (path.startsWith('/leagues/') && path.contains('/members')) return ok(board);
      if (path == '/battles' && req.method == 'GET') return accountRequired ? err(403, 'ACCOUNT_REQUIRED') : ok(openBattles);
      if (path == '/battles' && req.method == 'POST') {
        await Future<void>.delayed(createDelay);
      }
      if (path == '/battles' && req.method == 'POST') return accountRequired ? err(403, 'ACCOUNT_REQUIRED') : ok({'id': 'b-new', 'status': 'open'}, 201);
      if (path.endsWith('/join')) return joinFails ? err(409, 'BATTLE_NOT_OPEN') : ok({'id': 'b-1', 'status': 'active', 'opponent': {'name': 'Asha', 'city': 'Pune'}});
      if (path == '/battles/b-new' && req.method == 'GET') return ok({'id': 'b-new', 'status': battleStatus, 'opponent': {'name': 'Ravi', 'city': 'Delhi'}});
      if (path.endsWith('/question')) {
        if (round > 2) return ok({'finished': true});
        return ok({'finished': false, 'round': round, 'rounds': 2, 'secondsLeft': 15, 'question': {'id': 'q$round', 'subjectId': 'coi', 'topic': 'T', 'stem': 'Stem $round', 'options': ['a', 'b', 'c', 'd']}});
      }
      if (path.endsWith('/answers')) {
        final done = round >= 2;
        final r = {'round': round, 'correct': true, 'points': 10, 'score': 10 * round, 'correctIndex': 1, 'finished': done};
        round++;
        return ok(r);
      }
      if (path.endsWith('/result')) {
        return ok({
          'outcome': 'win',
          'rounds': [
            for (var i = 1; i <= 2; i++) {'questionId': 'q$i', 'me': {'points': 10, 'correct': true}, 'opponent': {'points': i == 1 ? 10 : 0, 'correct': i == 1}}
          ],
          'rewards': {'enabled': true, 'xp': 30, 'coins': 0},
        });
      }
      if (path.startsWith('/battles/') && req.method == 'GET') return ok({'id': 'b-1', 'status': 'completed'});
      if (path.endsWith('/cancel')) return ok({'status': 'cancelled'});
      return err(404, 'NOT_FOUND');
    });
    final auth = BackendAuth(client: client, store: MemoryTokenStore(), baseUrl: 'http://api.test/api/v1');
    BackendAuth.instance = auth;
    await auth.ensureGuest();
    final c = ProviderContainer(overrides: [contentProvider.overrideWithValue(content), prefsProvider.overrideWithValue(p)]);
    final arena = ArenaApi(auth: auth);
    c.read(serverSyncProvider.notifier).useApi(LearnerApi(auth: auth), exams: ExamServer(auth: auth), arena: arena);
    c.read(battleProvider.notifier)
      ..useApi(arena)
      ..pollEvery = const Duration(milliseconds: 5);
    return c;
  }

  setUp(() {
    calls = [];
    round = 1;
    openBattles = [];
    joinFails = false;
    accountRequired = false;
    offline = false;
    createDelay = Duration.zero;
    battleStatus = 'open';
    me = {'rewardsEnabled': true, 'lifetimeXp': 0, 'coins': 0, 'streak': 1, 'bestStreak': 1, 'questionsAnswered': 0, 'accuracy': 0, 'battlesWon': 0, 'battlesLost': 0, 'leagueIndex': 0};
    achievements = [
      {'id': 'a1', 'progress': 7, 'earned': true},
      {'id': 'a8', 'progress': 20, 'earned': false}
    ];
    myLeague = {'league': {'index': 0}, 'rank': 2, 'points': 40, 'participants': 3, 'zone': 'promotion', 'season': {'secondsLeft': 90000}};
    board = [
      {'rank': 1, 'name': 'Zed', 'city': 'X', 'points': 90, 'isMe': false},
      {'rank': 2, 'name': 'Me', 'city': 'Y', 'points': 40, 'isMe': true},
      {'rank': 3, 'name': 'Kit', 'city': 'Z', 'points': 10, 'isMe': false},
    ];
  });

  Future<void> until(bool Function() ok) async {
    for (var i = 0; i < 400 && !ok(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  group('leagues', () {
    test('at the start of a week members with no XP yet are still listed, without a rank', () async {
      final c = await boot();
      addTearDown(c.dispose);
      myLeague = {'league': {'index': 0}, 'rank': null, 'points': 0, 'participants': 1, 'zone': 'safe', 'season': {'secondsLeft': 600000}};
      board = [
        {'rank': 1, 'name': 'Zed', 'city': 'X', 'points': 20, 'isMe': false},
        {'rank': 2, 'name': 'Me', 'city': 'Y', 'points': 0, 'isMe': true},
        {'rank': 2, 'name': 'Kit', 'city': 'Z', 'points': 0, 'isMe': false},
      ];
      await c.read(serverSyncProvider.notifier).pull();
      final real = c.read(leagueTableProvider);
      expect(real.map((e) => e.name), ['Zed'], reason: 'names without XP are not listed, the learner\'s own included');
      expect(real.map((e) => e.rank), [1]);
      expect(calls.any((r) => r.url.path.endsWith('/leagues/0/members')), isTrue);
    });

    test('the table holds only the real learners, with the backend ranks: no sample profiles', () async {
      final c = await boot();
      addTearDown(c.dispose);
      await c.read(serverSyncProvider.notifier).pull();
      final t = c.read(leagueTableProvider);
      expect(t.map((e) => e.rank), [1, 2, 3]);
      expect(t.map((e) => e.name), ['Zed', 'Me', 'Kit']);
      expect(t.every((e) => !e.sample), isTrue);
      expect(c.read(myRankProvider), 2);
      expect(c.read(realLeagueCountProvider), 3, reason: 'only real learners are counted');
      expect(c.read(userProvider).weeklyXp, 40);
    });

    test('while the backend pays no rewards the app keeps its own table and sends nothing to the league', () async {
      me['rewardsEnabled'] = false;
      final c = await boot();
      addTearDown(c.dispose);
      await c.read(serverSyncProvider.notifier).pull();
      expect(c.read(serverLeagueProvider), isNull);
      expect(calls.any((r) => r.url.path.contains('/leaderboards')), isFalse);
    });

    test('the table is read-only: no write is ever made to a league endpoint', () async {
      final c = await boot();
      addTearDown(c.dispose);
      await c.read(serverSyncProvider.notifier).pull();
      expect(calls.where((r) => r.method != 'GET' && (r.url.path.contains('league') || r.url.path.contains('leaderboard'))), isEmpty);
    });
  });

  group('achievements', () {
    test('server progress replaces the built-in list and what is already earned is not announced again', () async {
      final c = await boot();
      addTearDown(c.dispose);
      await c.read(serverSyncProvider.notifier).pull();
      final list = c.read(achievementsProvider);
      expect(list.firstWhere((a) => a.id == 'a1').earned, isTrue);
      expect(list.firstWhere((a) => a.id == 'a8').progress, 20);
      expect(list.firstWhere((a) => a.id == 'a2').progress, 0, reason: 'not earned on the server means not earned');
      expect(c.read(achievementUnlockProvider), isNull, reason: 'first load: no animation for old unlocks');
    });

    test('a newly earned achievement is announced exactly once, however often the app refreshes', () async {
      final c = await boot();
      addTearDown(c.dispose);
      await c.read(serverSyncProvider.notifier).pull();
      achievements = [
        {'id': 'a1', 'progress': 7, 'earned': true},
        {'id': 'a8', 'progress': 1000, 'earned': true}
      ];
      await c.read(serverSyncProvider.notifier).afterQuiz();
      final first = c.read(achievementUnlockProvider)!;
      expect(first.id, 'a8');
      await c.read(serverSyncProvider.notifier).afterQuiz();
      await c.read(serverSyncProvider.notifier).afterQuiz();
      expect(c.read(achievementUnlockProvider)!.serial, first.serial, reason: 'no second animation');
    });
  });

  group('online battles', () {
    test('lists who is waiting, and playing one of them joins exactly that battle', () async {
      openBattles = [{'id': 'b-1', 'topicLabel': 'Mixed', 'creator': {'name': 'Asha', 'city': 'Pune'}}];
      final c = await boot();
      addTearDown(c.dispose);
      final api = c.read(battleProvider.notifier).api;
      final list = await api.openBattles(null);
      expect(list!.single['creator']['name'], 'Asha');
      expect(calls.where((r) => r.url.path.endsWith('/battles') && r.method == 'GET').last.url.query, 'limit=20', reason: 'no topic filter: everyone who is waiting');
      await c.read(battleProvider.notifier).joinOpen(list.single);
      final s = c.read(battleProvider)!;
      expect(s.phase, BattlePhase.found);
      expect(s.online, isTrue);
      expect(calls.any((r) => r.url.path == '/api/v1/battles/b-1/join' || r.url.path.endsWith('/battles/b-1/join')), isTrue);
      expect(calls.any((r) => r.url.path.endsWith('/battles') && r.method == 'POST'), isFalse, reason: 'it must not open a battle of its own');
    });

    test('an opponent who has just left: a clear message, nothing broken', () async {
      openBattles = [{'id': 'b-1', 'topicLabel': 'Mixed', 'creator': {'name': 'Asha', 'city': 'Pune'}}];
      joinFails = true;
      final c = await boot();
      addTearDown(c.dispose);
      await c.read(battleProvider.notifier).joinOpen(openBattles.first as Map<String, dynamic>);
      final s = c.read(battleProvider)!;
      expect(s.notice, contains('no longer waiting'));
      expect(s.phase, BattlePhase.lobby);
    });

    test('joins an open battle, plays server-scored rounds, hides the opponent score, and shows the backend result', () async {
      openBattles = [{'id': 'b-1'}];
      final c = await boot();
      addTearDown(c.dispose);
      final ctl = c.read(battleProvider.notifier);
      await ctl.findOnline('Mixed');
      var s = c.read(battleProvider)!;
      expect(s.online, isTrue);
      expect(s.opponent.name, 'Asha');
      expect(s.phase, BattlePhase.found);
      ctl.startCountdown();
      await until(() => c.read(battleProvider)?.phase == BattlePhase.live);
      s = c.read(battleProvider)!;
      expect(s.current!.stem, 'Stem 1');
      expect(s.current!.hasAnswer, isFalse, reason: 'the question arrives without its answer');
      ctl.select(0);
      await until(() => c.read(battleProvider)!.revealed);
      s = c.read(battleProvider)!;
      expect(s.correctIndex, 1, reason: 'revealed only after answering');
      expect(s.results.single.me, 10);
      expect(s.results.single.opp, 0, reason: 'the opponent\'s score is not known during the match');
      await until(() => c.read(battleProvider)?.phase == BattlePhase.live && c.read(battleProvider)!.index == 1, );
      ctl.select(2);
      await until(() => c.read(battleProvider)?.phase == BattlePhase.verdict);
      s = c.read(battleProvider)!;
      expect(s.outcome, 'win');
      expect(s.won, isTrue);
      expect((s.myScore, s.oppScore), (20, 10));
      expect(s.earnedXp, 30);
      final submitted = calls.where((r) => r.url.path.endsWith('/answers')).map((r) => jsonDecode(r.body) as Map).toList();
      expect(submitted.every((b) => (b.keys.map((k) => '$k').toList()..sort()).join(',') == 'chosenIndex,questionId'), isTrue, reason: 'the client sends only its choice: never a score or a reward');
    });

    test('with no open battle it opens one, waits, and starts when somebody joins', () async {
      final c = await boot();
      addTearDown(c.dispose);
      final ctl = c.read(battleProvider.notifier);
      final f = ctl.findOnline('Constitution');
      await until(() => calls.any((r) => r.method == 'POST' && r.url.path == '/api/v1/battles'));
      battleStatus = 'active';
      await f;
      final s = c.read(battleProvider)!;
      expect(s.phase, BattlePhase.found);
      expect(s.opponent.name, 'Ravi');
      expect(jsonDecode(calls.firstWhere((r) => r.method == 'POST' && r.url.path == '/api/v1/battles').body), {'topic': 'constitution', 'visibility': 'public'});
    });

    test('nobody joins: the open battle is cancelled and the learner plays Owl Bot', () async {
      final c = await boot();
      addTearDown(c.dispose);
      c.read(battleProvider.notifier).maxSearchPolls = 3;
      await c.read(battleProvider.notifier).findOnline('Mixed');
      final s = c.read(battleProvider)!;
      expect(s.bot, isTrue);
      expect(s.online, isFalse);
      expect(s.opponent.name, isNot('Owl Bot'));
      expect(s.opponent.name, isNotEmpty);
      expect(s.questionIds.length, BattleState.rounds);
      expect(s.notice, isNull);
      expect(calls.any((r) => r.url.path.endsWith('/b-new/cancel')), isTrue);
    });

    test('a guest account gets the same opponent screen with no notice; offline says so', () async {
      accountRequired = true;
      var c = await boot();
      await c.read(battleProvider.notifier).findOnline('Mixed');
      expect(c.read(battleProvider)!.notice, isNull);
      c.dispose();
      accountRequired = false;
      c = await boot();
      addTearDown(c.dispose);
      offline = true;
      await c.read(battleProvider.notifier).findOnline('Mixed');
      expect(c.read(battleProvider)!.notice, contains('Cannot reach'));
    });

    test('leaving while the battle is still being created does not leave an open battle behind', () async {
      createDelay = const Duration(milliseconds: 150);
      final c = await boot();
      addTearDown(c.dispose);
      final ctl = c.read(battleProvider.notifier);
      final f = ctl.findOnline('Mixed');
      await until(() => calls.any((r) => r.method == 'POST' && r.url.path == '/api/v1/battles')); // request sent, no answer yet
      ctl.clear();
      await f;
      expect(calls.any((r) => r.url.path.endsWith('/b-new/cancel')), isTrue, reason: 'the battle created after the learner left is cancelled');
      expect(c.read(battleProvider), isNull);
    });

    test('leaving a search cancels the open battle', () async {
      final c = await boot();
      addTearDown(c.dispose);
      final ctl = c.read(battleProvider.notifier);
      final f = ctl.findOnline('Mixed');
      await until(() => calls.any((r) => r.method == 'POST' && r.url.path == '/api/v1/battles'));
      ctl.clear();
      await f;
      // clear() sends the cancel without waiting for it, and a poll that was already in flight can finish first.
      await until(() => calls.any((r) => r.url.path.endsWith('/b-new/cancel')));
      expect(calls.any((r) => r.url.path.endsWith('/b-new/cancel')), isTrue);
      expect(c.read(battleProvider), isNull);
    });
  });

  group('practice battles', () {
    test('stay local: no backend call, and the verdict adds no XP, coins or weekly XP', () async {
      final c = await boot();
      addTearDown(c.dispose);
      calls.clear();
      final xp = c.read(userProvider).lifetimeXp;
      final weekly = c.read(userProvider).weeklyXp;
      c.read(battleProvider.notifier).findMatch('Mixed');
      expect(c.read(battleProvider)!.online, isFalse);
      expect(calls.where((r) => r.url.path.contains('/battles')), isEmpty);
      expect(c.read(userProvider).lifetimeXp, xp);
      expect(c.read(userProvider).weeklyXp, weekly);
    });
  });
}
