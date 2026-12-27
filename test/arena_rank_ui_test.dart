import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nyaya_kural/app/app.dart';
import 'package:nyaya_kural/app/router.dart';
import 'package:nyaya_kural/app/routes.dart';
import 'package:nyaya_kural/core/audio/sfx.dart';
import 'package:nyaya_kural/data/models/arena.dart';
import 'package:nyaya_kural/data/remote/arena_api.dart';
import 'package:nyaya_kural/data/remote/backend_auth.dart';
import 'package:nyaya_kural/data/remote/token_store.dart';
import 'package:nyaya_kural/data/repositories/content_source.dart';
import 'package:lottie/lottie.dart';
import 'package:nyaya_kural/core/widgets/media.dart';
import 'package:nyaya_kural/core/widgets/owl_celebration.dart';
import 'package:nyaya_kural/features/arena/rank_banner.dart';
import 'package:nyaya_kural/state/app_state.dart';
import 'package:nyaya_kural/state/arena_server_state.dart';
import 'package:nyaya_kural/state/battle_state.dart';
import 'package:nyaya_kural/state/rank_movement.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _names = [
  'Anil',
  'Bina',
  'Chitra',
  'Dev',
  'Esha',
  'Farid',
  'Gita',
  'Hari',
  'Indu',
  'Jai',
  'Kavi',
  'Lata',
  'Manu',
  'Nila',
  'Om',
  'Pria',
  'Qadir',
  'Rhea',
  'Sam',
  'Tara',
];

/// A league table of 20 real learners with the signed-in learner at [rank] (no row for them when [rank] is above 20 or null).
ServerLeague league(int? rank, {int tier = 2, bool listed = true}) {
  final entries = <LeagueEntry>[];
  var other = 0;
  for (var r = 1; r <= 20; r++) {
    if (listed && r == rank) {
      entries.add(LeagueEntry(rank: r, name: 'Asha Rao', city: 'Chennai', xp: 900 - r * 10, you: true));
    } else {
      entries.add(LeagueEntry(rank: r, name: _names[other++ % _names.length], city: 'Madurai', xp: 900 - r * 10));
    }
  }
  return ServerLeague(tierIndex: tier, rank: rank, points: 100, participants: 100, secondsLeft: 100000, zone: 'safe', entries: entries);
}

class _Sfx extends SfxPlayer {
  final played = <Sfx>[];
  @override
  Future<void> play(Sfx sfx, {double volume = 0.6, double rate = 1.0}) async => played.add(sfx);
  @override
  Future<void> stopAll() async {}
}

class _NoBots extends ArenaApi {
  @override
  Future<List<Map<String, dynamic>>?> openBattles(String? topic) async {
    lastCode = 'ACCOUNT_REQUIRED';
    return null;
  }

  @override
  Future<Map<String, dynamic>?> createBattle(String topic) async {
    lastCode = 'ACCOUNT_REQUIRED';
    return null;
  }
}

void main() {
  final content = const MockContentSource().loadSync();
  late ProviderContainer c;
  late GoRouter router;
  late _Sfx sfx;

  Future<void> open(WidgetTester t, {String route = R.arena, GoRouter? custom}) async {
    SharedPreferences.setMockInitialValues({'settings_v1': '{"onboarded":true}'});
    final prefs = await SharedPreferences.getInstance();
    t.view.physicalSize = const Size(420, 1100);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    // Arena needs an account: a signed-in learner (the server is a stand-in that answers every call with an empty success).
    BackendAuth.instance = BackendAuth(
      client: MockClient(
        (r) async => http.Response(
          jsonEncode({
            'success': true,
            'data': r.url.path.endsWith('/auth/login')
                ? {
                    'user': {'id': 'u1', 'email': 'a@b.co', 'role': 'learner'},
                    'accessToken': 'a',
                    'refreshToken': 'r',
                    'expiresIn': 900,
                  }
                : {},
          }),
          200,
        ),
      ),
      store: MemoryTokenStore(),
      baseUrl: 'http://api.test/api/v1',
    );
    await BackendAuth.instance.signIn('a@b.co', 'x');
    sfx = _Sfx();
    router = custom ?? createRouter(initialLocation: route);
    // Home overflows in this window and some screens log layout noise; only overflow is ignored.
    final prev = FlutterError.onError;
    FlutterError.onError = (d) {
      if (!d.exceptionAsString().contains('overflowed')) prev?.call(d);
    };
    addTearDown(() => FlutterError.onError = prev);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          prefsProvider.overrideWithValue(prefs),
          contentProvider.overrideWithValue(content),
          noDemoDataProvider.overrideWith((ref) => true),
          sfxProvider.overrideWithValue(sfx),
        ],
        child: NyayaKuralApp(router: router),
      ),
    );
    await t.pump(const Duration(milliseconds: 400));
    c = ProviderScope.containerOf(t.element(find.byType(NyayaKuralApp)));
    c.read(userProvider.notifier).edit(name: 'Asha Rao');
  }

  void setLeague(ServerLeague? l) => c.read(serverLeagueProvider.notifier).set(l);

  Future<void> advance(WidgetTester t, int ms) async {
    for (var i = 0; i < ms ~/ 100; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  // "88th → 7th": the two ranks of the banner, in order.
  String shown(WidgetTester t) => t.widgetList<Text>(find.descendant(of: find.byKey(const ValueKey('rank-up-ranks')), matching: find.byType(Text))).map((x) => x.data!).where((d) => d.length > 1).join(' → ');

  final banner = find.byKey(const ValueKey('rank-up-banner'));
  final celebration = find.byKey(const ValueKey('rank-celebration'));
  final climbing = find.byKey(const ValueKey('rank-climb'));

  group('Arena names', () {
    testWidgets('leaderboard rows show only the username: no city, and the learner sees their own profile name, not "You"', (t) async {
      await open(t);
      setLeague(league(7));
      await advance(t, 300);
      expect(find.text('Asha Rao (you)'), findsWidgets);
      expect(find.text('Asha Rao'), findsNothing);
      expect(find.text('You'), findsNothing);
      expect(find.text('Anil'), findsOneWidget);
      expect(find.textContaining('Madurai'), findsNothing);
      expect(find.textContaining('Chennai'), findsNothing);
      expect(find.textContaining('Sample profile ·'), findsNothing);
      // ranks and XP are still there
      expect(find.text('870 XP'), findsWidgets);
    });

    testWidgets('the name on the learner row follows the profile', (t) async {
      await open(t);
      setLeague(league(7));
      c.read(userProvider.notifier).edit(name: 'Meera Nair');
      await advance(t, 300);
      expect(find.text('Meera Nair (you)'), findsWidgets);
      expect(find.text('You'), findsNothing);
    });
  });

  group('Arena climb', () {
    testWidgets('88th to 7th: the row slides up with a highlight, then the owl and confetti celebrate; it does not replay', (t) async {
      await open(t);
      setLeague(league(88, listed: false));
      await advance(t, 300);
      expect(climbing, findsNothing);
      setLeague(league(7));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(climbing, findsOneWidget);
      expect(banner, findsNothing, reason: 'the Arena shows it itself');
      await advance(t, 600);
      expect(climbing, findsOneWidget, reason: 'mid-way');
      await advance(t, 1500);
      expect(climbing, findsNothing);
      expect(celebration, findsOneWidget);
      expect(find.text('You reached 7th!'), findsOneWidget);
      await advance(t, 3200);
      expect(celebration, findsNothing);
      expect(c.read(rankMovementProvider).pending, isNull);
      // Leave and come back: nothing plays again.
      router.go(R.home);
      await advance(t, 600);
      router.go(R.arena);
      await advance(t, 800);
      expect(climbing, findsNothing);
      expect(celebration, findsNothing);
    });

    testWidgets('climbing one place also animates', (t) async {
      await open(t);
      setLeague(league(5));
      await advance(t, 300);
      setLeague(league(4));
      await t.pump(const Duration(milliseconds: 100));
      expect(climbing, findsOneWidget);
      await advance(t, 2500);
      expect(find.text('You reached 4th!'), findsOneWidget);
    });

    testWidgets('an unchanged or lower rank does not celebrate', (t) async {
      await open(t);
      setLeague(league(10));
      await advance(t, 300);
      setLeague(league(10));
      setLeague(league(14));
      await advance(t, 500);
      expect(climbing, findsNothing);
      expect(celebration, findsNothing);
      expect(banner, findsNothing);
    });

    testWidgets('after the Arena tab has been opened once and left, a climb still gets its banner and waits for the Arena to be seen', (t) async {
      await open(t);
      setLeague(league(88, listed: false));
      await advance(t, 300);
      router.go(R.home); // the Arena tab stays alive in the background
      await advance(t, 600);
      setLeague(league(7));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      expect(banner, findsOneWidget, reason: 'the hidden Arena must not hold the banner back');
      expect(climbing, findsNothing, reason: 'and must not play (or use up) the climb out of sight');
      await advance(t, 5200);
      router.go(R.arena);
      await advance(t, 600);
      expect(climbing, findsOneWidget);
      await advance(t, 2500);
      expect(find.text('You reached 7th!'), findsOneWidget);
    });

    testWidgets('a climb made elsewhere plays when the Arena is opened, and the banner already celebrated it', (t) async {
      await open(t, route: R.profile);
      setLeague(league(88, listed: false));
      await advance(t, 200);
      setLeague(league(7));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      expect(banner, findsOneWidget);
      expect(find.text("You're climbing the Arena!"), findsOneWidget);
      await advance(t, 5000);
      expect(banner, findsNothing);
      router.go(R.arena);
      await advance(t, 500);
      expect(climbing, findsOneWidget, reason: 'the row still moves');
      await advance(t, 2500);
      expect(climbing, findsNothing);
      expect(celebration, findsOneWidget, reason: 'the owl and confetti still celebrate in the Arena after the banner');
      expect(find.text('You reached 7th!'), findsOneWidget);
      expect(banner, findsNothing);
    });
  });

  group('Global banner', () {
    testWidgets('88th to 7th appears on another screen with both ranks and the message, once', (t) async {
      await open(t, route: R.profile);
      setLeague(league(88, listed: false));
      await advance(t, 200);
      expect(banner, findsNothing);
      setLeague(league(7));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      expect(banner, findsOneWidget);
      expect(find.text("You're climbing the Arena!"), findsOneWidget);
      expect(shown(t), '88th → 7th');
      expect(find.text('Your XP increased. Keep going!'), findsOneWidget);
      await advance(t, 5200);
      expect(banner, findsNothing);
      // The same update arriving again, or a rebuild, shows nothing more.
      setLeague(league(7));
      await advance(t, 1500);
      expect(banner, findsNothing);
    });

    testWidgets('a second award that climbs further gets its own banner, from where the first ended', (t) async {
      await open(t, route: R.profile);
      setLeague(league(88, listed: false));
      await advance(t, 200);
      setLeague(league(40, listed: false));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      expect(shown(t), '88th → 40th');
      setLeague(league(7));
      await advance(t, 6000);
      expect(shown(t), '40th → 7th');
      await advance(t, 6000);
      expect(banner, findsNothing);
    });

    testWidgets('no banner for an unchanged rank, a lower rank or a different league', (t) async {
      await open(t, route: R.profile);
      setLeague(league(20, listed: false));
      await advance(t, 200);
      setLeague(league(20, listed: false));
      setLeague(league(30, listed: false));
      setLeague(league(2, tier: 3, listed: false));
      await advance(t, 1200);
      expect(banner, findsNothing);
    });

    testWidgets('it waits while a quiz is open and appears after the learner leaves it', (t) async {
      final r = GoRouter(
        initialLocation: R.quiz,
        routes: [
          GoRoute(
            path: R.quiz,
            builder: (_, _) => const Scaffold(body: Text('quiz in progress')),
          ),
          GoRoute(
            path: R.home,
            builder: (_, _) => const Scaffold(body: Text('home')),
          ),
        ],
      );
      await open(t, custom: r);
      setLeague(league(88, listed: false));
      await advance(t, 200);
      setLeague(league(7));
      await advance(t, 1500);
      expect(find.text('quiz in progress'), findsOneWidget);
      expect(banner, findsNothing);
      r.go(R.home);
      await advance(t, 800);
      expect(banner, findsOneWidget);
      expect(shown(t), '88th → 7th');
    });

    test('the screens where a banner is held back', () {
      for (final l in [R.quiz, R.battleMatch, R.battleLive, R.reviewSession, R.mockAttempt('x')]) {
        expect(rankBannerBlocked(l), isTrue, reason: l);
      }
      for (final l in [R.home, R.arena, R.quizResult, R.profile, R.mock, R.battleVerdict, R.mockResult('x')]) {
        expect(rankBannerBlocked(l), isFalse, reason: l);
      }
    });

    testWidgets('losing the league data (signing out) shows nothing and does not break', (t) async {
      await open(t, route: R.profile);
      setLeague(league(30, listed: false));
      setLeague(null);
      await advance(t, 800);
      expect(banner, findsNothing);
      expect(c.read(rankMovementProvider).rank, isNull);
    });
  });

  group('Bot battle profile', () {
    testWidgets('the bot shows its XP under its name instead of its city', (t) async {
      await open(t, route: R.home);
      final n = c.read(battleProvider.notifier)..useApi(_NoBots());
      // Every bot has earned 45 XP from earlier matches against it, on top of its starting XP.
      final names = {for (var i = 0; i < 60; i++) n.nextBotOpponent().name};
      for (final name in names) {
        n.debugCreditBotForTest(name, 45);
      }
      n.findOnline('Mixed');
      await advance(t, 600);
      final bot = c.read(battleProvider)!.opponent;
      expect(c.read(battleProvider)!.bot, isTrue);
      expect(bot.xp, botBaseXp(bot.name) + 45);
      router.go(R.battleMatch);
      await advance(t, 1500);
      expect(find.text(bot.name), findsOneWidget);
      expect(find.text('${botBaseXp(bot.name) + 45} XP'), findsOneWidget);
      expect(find.text(bot.city), findsNothing);
      expect(find.text('Asha Rao'), findsOneWidget, reason: 'the learner is shown by name, not "You"');
      expect(find.text('You'), findsNothing);
      // The ledger is real data in preferences, not a constant.
      final prefs = c.read(prefsProvider);
      expect((jsonDecode(prefs.getString('bot_xp_v1')!) as Map)[bot.name], 45);
    });
  });

  group('Owl celebration component', () {
    testWidgets('with no Lottie file in the app it shows the normal celebrating owl picture', (t) async {
      await t.pumpWidget(const MaterialApp(home: Scaffold(body: OwlCelebration(size: 80))));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byType(Pic), findsOneWidget);
      expect(find.byType(Lottie), findsNothing);
    });

    test('the animation file location is configurable and defaults to the documented place', () {
      expect(owlCelebrationLottie, 'assets/animations/owl_celebration.json');
    });
  });
}
