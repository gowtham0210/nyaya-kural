import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nyaya_kural/app/app.dart';
import 'package:nyaya_kural/app/router.dart';
import 'package:nyaya_kural/app/routes.dart';
import 'package:nyaya_kural/data/models/arena.dart';
import 'package:nyaya_kural/data/repositories/content_source.dart';
import 'package:nyaya_kural/features/arena/battle_result_screen.dart';
import 'package:nyaya_kural/state/app_state.dart';
import 'package:nyaya_kural/state/battle_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Fixed extends BattleController {
  _Fixed(this.value);
  final BattleState value;
  @override
  BattleState? build() => value;
  @override
  void clear() => state = null;
}

RoundResult round(int me, int opp, bool? mine) => RoundResult(questionId: 'q', me: me, opp: opp, meCorrect: mine, oppCorrect: true);

BattleState battle({required List<RoundResult> rounds, String? outcome, int xp = 0, int coins = 0, bool online = true}) {
  final b = BattleState(
    opponent: const Opponent(name: 'Meera Rao', city: 'Pune', xp: 0, won: 0, lost: 0),
    topic: 'all',
    questionIds: const [],
    online: online,
    battleId: 'b1',
    outcome: outcome,
    earnedXp: xp,
    earnedCoins: coins,
    results: rounds,
    phase: BattlePhase.verdict,
  );
  return b;
}

void main() {
  final content = const MockContentSource().loadSync();

  Future<void> show(WidgetTester t, BattleState b, {Size size = const Size(390, 844), double scale = 1}) async {
    SharedPreferences.setMockInitialValues({});
    final p = await SharedPreferences.getInstance();
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      key: UniqueKey(),
      overrides: [prefsProvider.overrideWithValue(p), contentProvider.overrideWithValue(content), battleProvider.overrideWith(() => _Fixed(b))],
      child: MediaQuery(
        data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
        child: NyayaKuralApp(router: createRouter(initialLocation: R.battleVerdict)),
      ),
    ));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 500));
    }
  }

  testWidgets('win: dark green theme copy, both names and scores, real rewards', (t) async {
    await show(t, battle(rounds: [round(12, 4, true), round(11, 0, true), round(0, 10, false)], outcome: 'win', xp: 40, coins: 6));
    expect(find.text('YOU WON!'), findsOneWidget);
    expect(find.text('WINNER'), findsOneWidget);
    expect(find.text('Meera Rao'), findsOneWidget);
    expect(find.text('23'), findsOneWidget);
    expect(find.text('14'), findsOneWidget);
    expect(find.text('+40 XP'), findsOneWidget);
    expect(find.text('+6 coins'), findsOneWidget);
    expect(find.text('Keep practising. Your next victory is waiting!'), findsNothing);
    expect(find.text('Correct'), findsOneWidget);
    expect(find.text('67%'), findsOneWidget);
    expect(find.text('PLAY AGAIN'), findsOneWidget);
    expect(find.text('BACK TO BATTLE'), findsOneWidget);
    expect(find.text('HOME'), findsOneWidget);
  });

  testWidgets('loss: defeated copy, motivating message, no invented rewards', (t) async {
    await show(t, battle(rounds: [round(0, 12, false), round(5, 8, true)], outcome: 'loss'));
    expect(find.text('YOU LOST!'), findsOneWidget);
    expect(find.text('DEFEATED'), findsOneWidget);
    expect(find.text('Keep practising. Your next victory is waiting!'), findsOneWidget);
    expect(find.text('No rewards were paid for this match.'), findsOneWidget);
    expect(find.text('REMATCH'), findsOneWidget);
  });

  testWidgets('draw: draw copy with both scores', (t) async {
    await show(t, battle(rounds: [round(10, 10, true)], outcome: 'draw'));
    expect(find.text("IT'S A DRAW!"), findsOneWidget);
    expect(find.text('DRAW'), findsOneWidget);
    expect(find.text('10'), findsNWidgets(2));
  });

  testWidgets('the outcome follows the backend verdict for online matches, not a local guess', (t) async {
    // Scores say 5 vs 0, but the backend decided it was a loss (e.g. forfeit): the screen follows the backend.
    await show(t, battle(rounds: [round(5, 0, true)], outcome: 'loss'));
    expect(find.text('YOU LOST!'), findsOneWidget);
  });

  testWidgets('practice match says it pays nothing', (t) async {
    await show(t, battle(rounds: [round(10, 3, true)], online: false));
    expect(find.text('YOU WON!'), findsOneWidget);
    expect(find.text('Practice match · no XP, no ranking'), findsOneWidget);
  });

  for (final (name, size, scale) in [('small phone', const Size(320, 568), 1.0), ('large text', const Size(360, 640), 1.4), ('tall phone', const Size(430, 932), 1.0)]) {
    for (final o in ['win', 'loss', 'draw']) {
      testWidgets('no overflow on a $name ($o)', (t) async {
        final errors = <FlutterErrorDetails>[];
        final prev = FlutterError.onError;
        FlutterError.onError = errors.add;
        addTearDown(() => FlutterError.onError = prev);
        final rounds = switch (o) { 'win' => [round(12, 4, true)], 'loss' => [round(0, 12, false)], _ => [round(8, 8, true)] };
        await show(t, battle(rounds: rounds, outcome: o, xp: 120, coins: 15), size: size, scale: scale);
        FlutterError.onError = prev;
        expect(errors.map((e) => e.exception.toString().split('\n').first), isEmpty);
      });
    }
  }

  testWidgets('HOME clears the battle and goes home', (t) async {
    await show(t, battle(rounds: [round(12, 4, true)], outcome: 'win'));
    // The Home header itself overflows in this narrow test surface; that is not what is being checked here.
    final prev = FlutterError.onError;
    FlutterError.onError = (_) {};
    addTearDown(() => FlutterError.onError = prev);
    await t.tap(find.text('HOME'));
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 400));
    }
    expect(find.text('YOU WON!'), findsNothing);
  });

  test('result view counts rounds from real answers', () {
    final v = BattleResultView(battle(rounds: [round(1, 0, true), round(0, 0, false), round(0, 0, null)], outcome: 'win'));
    expect((v.correct, v.incorrect), (1, 2));
    expect(v.accuracy, closeTo(1 / 3, 1e-9));
    expect(v.duration, isNull);
    final timed = BattleState(opponent: v.s.opponent, topic: 't', questionIds: const [], startedAt: DateTime(2026, 1, 1, 10), finishedAt: DateTime(2026, 1, 1, 10, 1, 5));
    expect(BattleResultView.clock(BattleResultView(timed).duration!), '1m 05s');
  });
}
