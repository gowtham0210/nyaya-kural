import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nyaya_kural/data/remote/arena_api.dart';
import 'package:nyaya_kural/data/remote/backend_auth.dart';
import 'package:nyaya_kural/data/remote/token_store.dart';
import 'package:nyaya_kural/data/repositories/backend_content_source.dart';
import 'package:nyaya_kural/data/repositories/content_source.dart';
import 'package:nyaya_kural/state/app_state.dart';
import 'package:nyaya_kural/state/arena_server_state.dart';
import 'package:nyaya_kural/state/battle_state.dart';
import 'package:nyaya_kural/state/rank_movement.dart';
import 'package:nyaya_kural/state/server_sync.dart';
import 'package:shared_preferences/shared_preferences.dart';

ServerLeague league(int? rank, {int tier = 2}) =>
    ServerLeague(tierIndex: tier, rank: rank, points: 10, participants: 100, secondsLeft: 1000, zone: 'safe', entries: const []);

/// The weekly league as the backend answers it; the rank can be changed between reads.
class _FakeArena extends ArenaApi {
  int? rank = 88;
  int reads = 0;
  int running = 0;
  int maxRunning = 0;
  Completer<void>? gate;

  @override
  Future<List<Map<String, dynamic>>?> achievements() async => <Map<String, dynamic>>[];

  @override
  Future<Map<String, dynamic>?> myLeague() async {
    reads++;
    running++;
    if (running > maxRunning) maxRunning = running;
    if (gate != null) await gate!.future;
    final r = rank;
    running--;
    return {
      'league': {'index': 2},
      'rank': r,
      'points': 50,
      'participants': 100,
      'zone': 'safe',
      'season': {'secondsLeft': 1000},
    };
  }

  @override
  Future<({List<Map<String, dynamic>> items, Map<String, dynamic> meta})?> leagueBoard(int tier) async =>
      (items: <Map<String, dynamic>>[], meta: const <String, dynamic>{});
}

void main() {
  late ProviderContainer c;
  setUp(() {
    c = ProviderContainer();
    addTearDown(c.dispose);
    c.read(rankMovementProvider); // starts watching, as the app does
  });

  void set(int? rank, {int tier = 2}) => c.read(serverLeagueProvider.notifier).set(rank == null ? null : league(rank, tier: tier));
  RankUp? pending() => c.read(rankMovementProvider).pending;

  test('ordinals read naturally', () {
    expect(
      [
        for (final n in [1, 2, 3, 4, 7, 11, 12, 13, 21, 22, 23, 88, 101, 111]) ordinal(n),
      ],
      ['1st', '2nd', '3rd', '4th', '7th', '11th', '12th', '13th', '21st', '22nd', '23rd', '88th', '101st', '111th'],
    );
  });

  test('the first league read only sets the baseline: no climb', () {
    set(88);
    expect(pending(), isNull);
    expect(c.read(rankMovementProvider).rank, 88);
  });

  test('rank 88 to 7 is a climb from 88th to 7th', () {
    set(88);
    set(7);
    expect(pending()?.from, 88);
    expect(pending()?.to, 7);
    expect(pending()?.notified, isFalse);
  });

  test('climbing one place counts', () {
    set(5);
    set(4);
    expect((pending()!.from, pending()!.to), (5, 4));
  });

  test('an unchanged rank is no climb', () {
    set(12);
    set(12);
    expect(pending(), isNull);
  });

  test('a lower rank is no climb', () {
    set(12);
    set(30);
    expect(pending(), isNull);
    expect(c.read(rankMovementProvider).rank, 30);
  });

  test('having no points yet, or no league, is never a climb, and the next rank is a new baseline', () {
    set(null); // signed out or unranked
    set(40);
    expect(pending(), isNull);
    c.read(serverLeagueProvider.notifier).set(league(null));
    set(10);
    expect(pending(), isNull, reason: 'from "no rank" there is nothing to climb from');
  });

  test('a different league never compares ranks', () {
    set(30, tier: 2);
    set(3, tier: 3); // promoted to the next court
    expect(pending(), isNull);
    set(2, tier: 3);
    expect((pending()!.from, pending()!.to), (3, 2));
  });

  test('several awards before the Arena is opened become one climb from the first starting rank', () {
    set(88);
    set(40);
    final first = pending()!.id;
    set(7);
    expect((pending()!.from, pending()!.to), (88, 7));
    expect(pending()!.id, isNot(first), reason: 'a new climb id, so listeners notice the change');
  });

  test('slipping back inside a climb keeps what is left of it; slipping below the start ends it', () {
    set(88);
    set(7);
    set(20);
    expect((pending()!.from, pending()!.to), (88, 20));
    set(95);
    expect(pending(), isNull);
  });

  test('the banner tells about a climb once, and again only when the learner climbs further', () {
    set(88);
    set(7);
    expect(pending()!.needsBanner, isTrue);
    expect(pending()!.bannerFrom, 88);
    c.read(rankMovementProvider.notifier).markTold();
    expect(pending()!.needsBanner, isFalse, reason: 'already told');
    set(7);
    expect(pending()!.needsBanner, isFalse);
    set(3);
    expect(pending()!.needsBanner, isTrue);
    expect((pending()!.bannerFrom, pending()!.to), (7, 3), reason: 'the second banner starts from where the first one ended');
    expect(pending()!.from, 88, reason: 'the Arena still animates the whole climb');
  });

  test('the Arena takes a climb once: it is not offered again', () {
    set(88);
    set(7);
    final id = pending()!.id;
    final taken = c.read(rankMovementProvider.notifier).consume(id);
    expect(taken?.to, 7);
    expect(pending(), isNull);
    expect(c.read(rankMovementProvider.notifier).consume(id), isNull);
    set(7);
    expect(pending(), isNull);
  });

  group('ServerSync', () {
    late _FakeArena arena;
    late ProviderContainer sc;
    late BackendAuth auth;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      auth = BackendAuth(
        client: MockClient(
          (r) async => http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'user': {'id': 'u1', 'email': 'a@b.co', 'role': 'learner'},
                'accessToken': 'a',
                'refreshToken': 'r',
                'expiresIn': 900,
              },
            }),
            200,
          ),
        ),
        store: MemoryTokenStore(),
        baseUrl: 'http://api.test/api/v1',
      );
      BackendAuth.instance = auth;
      expect(await auth.signIn('a@b.co', 'x'), isNull);
      arena = _FakeArena();
      sc = ProviderContainer(
        overrides: [prefsProvider.overrideWithValue(prefs), contentProvider.overrideWithValue(const MockContentSource().loadSync())],
      );
      addTearDown(sc.dispose);
      sc.read(serverSyncProvider.notifier)
        ..serverRewards = true
        ..useApi(sc.read(serverSyncProvider.notifier).api, arena: arena);
      sc.read(rankMovementProvider);
    });

    test('an XP award that improves the rank is noticed from the league read, with no extra request', () async {
      final sync = sc.read(serverSyncProvider.notifier);
      await sync.pullArena();
      expect(sc.read(rankMovementProvider).pending, isNull);
      arena.rank = 7;
      final before = arena.reads;
      await sync.pullArena();
      expect(arena.reads - before, 1);
      expect((sc.read(rankMovementProvider).pending!.from, sc.read(rankMovementProvider).pending!.to), (88, 7));
    });

    test('two awards finishing together never read the league at the same time, and the last answer wins', () async {
      final sync = sc.read(serverSyncProvider.notifier);
      await sync.pullArena();
      arena.gate = Completer<void>();
      final a = sync.pullArena();
      final b = sync.pullArena();
      final d = sync.pullArena();
      await Future<void>.delayed(Duration.zero);
      arena.rank = 7;
      arena.gate!.complete();
      await Future.wait([a, b, d]);
      expect(arena.maxRunning, 1, reason: 'one read at a time');
      expect(arena.reads, lessThanOrEqualTo(3), reason: 'calls that pile up share one follow-up read');
      expect(sc.read(serverLeagueProvider)!.rank, 7);
      expect(sc.read(rankMovementProvider).pending!.to, 7);
    });

    test('an unreachable server leaves the rank and the climb as they were', () async {
      final sync = sc.read(serverSyncProvider.notifier);
      await sync.pullArena();
      arena.rank = 7;
      await sync.pullArena();
      final climb = sc.read(rankMovementProvider).pending;
      final offline = _Offline();
      sync.useApi(sync.api, arena: offline);
      await sync.pullArena();
      expect(sc.read(serverLeagueProvider)!.rank, 7);
      expect(sc.read(rankMovementProvider).pending?.id, climb?.id);
    });
  });

  group('bot profile XP', () {
    final bundle = jsonDecode(File('test/fixtures/backend_bundle.json').readAsStringSync()) as Map<String, dynamic>;

    test('every bot name has a fixed, non-zero starting XP', () {
      for (final n in ['Naveen', 'Harini', 'Aditya', 'Nisha', 'Asha']) {
        expect(botBaseXp(n), botBaseXp(n));
        expect(botBaseXp(n), inInclusiveRange(200, 1495));
      }
    });

    test('a bot shows the XP it has earned from matches against it, and keeps it', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final bc = ProviderContainer(
        overrides: [prefsProvider.overrideWithValue(prefs), contentProvider.overrideWithValue(BackendContentSource.fromBundle(bundle))],
      );
      addTearDown(bc.dispose);
      final n = bc.read(battleProvider.notifier);
      final bot = n.nextBotOpponent();
      expect(bot.xp, botBaseXp(bot.name), reason: 'a bot that has not played starts with its profile XP, never 0');
      expect(bot.xp, greaterThan(0));
      // The bot earns what the learner's result leaves it with: it won when the learner lost.
      n.debugCreditBotForTest(bot.name, botWinReward.xp);
      n.debugCreditBotForTest(bot.name, botDrawReward.xp);
      final ledger = jsonDecode(prefs.getString('bot_xp_v1')!) as Map;
      expect(ledger[bot.name], botWinReward.xp + botDrawReward.xp);
      // A later match against the same bot shows that total.
      var again = n.nextBotOpponent();
      for (var i = 0; i < 40 && again.name != bot.name; i++) {
        again = n.nextBotOpponent();
      }
      expect(again.name, bot.name);
      expect(again.xp, botBaseXp(bot.name) + botWinReward.xp + botDrawReward.xp);
    });
  });
}

class _Offline extends ArenaApi {
  @override
  Future<List<Map<String, dynamic>>?> achievements() async => null;
  @override
  Future<Map<String, dynamic>?> myLeague() async => null;
}
