import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nyaya_kural/app/app.dart';
import 'package:nyaya_kural/app/router.dart';
import 'package:nyaya_kural/app/routes.dart';
import 'package:nyaya_kural/data/models/arena.dart';
import 'package:nyaya_kural/data/repositories/content_source.dart';
import 'package:nyaya_kural/state/app_state.dart';
import 'package:nyaya_kural/state/battle_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Ctl extends BattleController {
  _Ctl(this.first);
  final BattleState first;
  @override
  BattleState? build() => first;
  void set(BattleState s) => state = s;
  @override
  void clear() => state = null;
}

/// The real path: the live screen is open, the match finishes, and the screen that appears must be the new result UI.
void main() {
  final content = const MockContentSource().loadSync();
  final q = content.questions.first;

  for (final (outcome, headline, badge) in [('win', 'YOU WON!', 'WINNER'), ('loss', 'YOU LOST!', 'DEFEATED'), ('draw', "IT'S A DRAW!", 'DRAW')]) {
    testWidgets('finishing an online battle ($outcome) lands on the new result screen', (t) async {
      SharedPreferences.setMockInitialValues({});
      final p = await SharedPreferences.getInstance();
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      const opp = Opponent(name: 'Meera Rao', city: '', xp: 0, won: 0, lost: 0);
      final live = BattleState(opponent: opp, topic: 'all', questionIds: [q.id], online: true, battleId: 'b1', phase: BattlePhase.live, current: q);
      late _Ctl ctl;
      final container = ProviderContainer(overrides: [
        prefsProvider.overrideWithValue(p),
        contentProvider.overrideWithValue(content),
        battleProvider.overrideWith(() => ctl = _Ctl(live)),
      ]);
      addTearDown(container.dispose);
      await t.pumpWidget(UncontrolledProviderScope(container: container, child: NyayaKuralApp(router: createRouter(initialLocation: R.battleLive))));
      await t.pump(const Duration(milliseconds: 500));
      ctl.set(BattleState(
        opponent: opp,
        topic: 'all',
        questionIds: [q.id],
        online: true,
        battleId: 'b1',
        phase: BattlePhase.verdict,
        outcome: outcome,
        results: [RoundResult(questionId: q.id, me: outcome == 'loss' ? 0 : 10, opp: outcome == 'win' ? 0 : 10, meCorrect: outcome != 'loss', oppCorrect: true)],
      ));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 500));
      }
      expect(find.text(headline), findsOneWidget);
      expect(find.text(badge), findsOneWidget);
      expect(find.text('Verdict'), findsNothing); // the old screen's title
    });
  }
}
