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
import 'package:nyaya_kural/features/arena/battle_ended_view.dart';
import 'package:nyaya_kural/features/arena/matchmaking_view.dart';

class _Ctl extends BattleController {
  _Ctl(this.first);
  final BattleState first;
  bool cleared = false;
  @override
  BattleState? build() => first;
  @override
  void clear() {
    cleared = true;
    state = null;
  }
}

Widget host(Widget w, {bool reduced = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: const Size(430, 900), disableAnimations: reduced),
        child: Scaffold(body: SingleChildScrollView(child: Center(child: w))),
      ),
    );

Future<void> leave(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 2));
}

void main() {
  group('the matchmaking stage', () {
    const people = [
      MatchPerson(name: 'Ravi', sub: '120 XP'),
      MatchPerson(name: 'Meena', sub: '90 XP'),
      MatchPerson(name: 'Karthik', sub: '60 XP'),
      MatchPerson(name: 'Divya', sub: '30 XP'),
    ];

    testWidgets('while searching: my profile, the real people flowing past, and no opponent', (t) async {
      await t.pumpWidget(host(const MatchStage(myName: 'Asha', mySub: 'League: Gold', matched: false, pool: people)));
      await t.pump(const Duration(milliseconds: 600));
      expect(find.text('Asha'), findsOneWidget);
      expect(find.text('Searching…'), findsOneWidget);
      expect(find.text('Meena'), findsWidgets, reason: 'usernames show under the circles');
      await leave(t);
    });

    testWidgets('the strip moves continuously: no frame jumps back or leaps', (t) async {
      await t.pumpWidget(host(const MatchStage(myName: 'Asha', mySub: 'Gold', matched: false, pool: people)));
      await t.pump(const Duration(milliseconds: 100));
      double x() => t.getCenter(find.text('Ravi').first).dx;
      var prev = x();
      for (var i = 0; i < 30; i++) {
        await t.pump(const Duration(milliseconds: 100));
        final cur = x();
        // Moves left only, except when the strip wraps round to the next copy of the same person (a whole number of slots).
        if (cur > prev) {
          expect(((cur - prev) / 104 * 1).round() >= 1 || cur - prev < 0.01, isTrue);
        } else {
          expect(prev - cur, lessThan(20), reason: 'a smooth drift, no jump');
        }
        prev = cur;
      }
      await leave(t);
    });

    testWidgets('on a match it stops on the real opponent: highlighted, announced once, settled once', (t) async {
      var collided = 0, settled = 0;
      Widget w(bool matched) => host(MatchStage(
            myName: 'Asha',
            mySub: 'Gold',
            matched: matched,
            pool: people,
            opponentName: 'Karthik',
            opponentSub: '60 XP',
            onCollide: () => collided++,
            onSettled: () => settled++,
          ));
      await t.pumpWidget(w(false));
      await t.pump(const Duration(milliseconds: 300));
      await t.pumpWidget(w(true));
      expect(settled, 0, reason: 'the animation has only begun');
      for (var i = 0; i < 80; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(settled, 1);
      expect(collided, 1, reason: 'one impact however long the stage stays');
      expect(find.byKey(const Key('match-opponent-name')), findsOneWidget);
      expect(t.widget<Text>(find.byKey(const Key('match-opponent-name'))).data, 'Karthik');
      final stageBox = t.getRect(find.byType(MatchStage));
      // The matched circle is frozen in the middle, and it stays there.
      final avatar = find.byKey(const Key('match-opponent-name'));
      expect((t.getCenter(avatar).dx - stageBox.center.dx).abs(), lessThan(stageBox.width * 0.4));
      final before = t.getCenter(find.text('Karthik').first);
      await t.pump(const Duration(seconds: 3));
      expect(t.getCenter(find.text('Karthik').first), before, reason: 'frozen');
      expect(settled, 1);
      await leave(t);
    });

    testWidgets('an opponent who is not in the strip is still the one highlighted (the response decides, not the strip)', (t) async {
      var settled = 0;
      await t.pumpWidget(host(MatchStage(myName: 'Asha', mySub: 'Gold', matched: true, pool: people, opponentName: 'Zoya', opponentSub: '10 XP', onSettled: () => settled++)));
      for (var i = 0; i < 80; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(settled, 1);
      expect(t.widget<Text>(find.byKey(const Key('match-opponent-name'))).data, 'Zoya');
      await leave(t);
    });

    testWidgets('an empty Arena shows the scanning ring, and the opponent simply appears', (t) async {
      var settled = 0;
      Widget w(bool m) => host(MatchStage(myName: 'Asha', mySub: 'Gold', matched: m, opponentName: 'Ravi', opponentSub: 'Silver', onSettled: () => settled++));
      await t.pumpWidget(w(false));
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text('Searching…'), findsOneWidget);
      expect(find.text('Ravi'), findsNothing);
      await t.pumpWidget(w(true));
      for (var i = 0; i < 12; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Ravi'), findsOneWidget);
      expect(settled, 1);
      await leave(t);
    });

    testWidgets('a search that ended with no one says so instead of looking for ever', (t) async {
      await t.pumpWidget(host(const MatchStage(myName: 'Asha', mySub: 'Gold', matched: false, paused: true, pool: people)));
      await t.pump(const Duration(milliseconds: 600));
      expect(find.text('No one yet'), findsOneWidget);
      expect(find.text('Searching…'), findsNothing);
      await leave(t);
    });

    testWidgets('cancelling mid-settle (the stage leaves) disposes cleanly and never reports a settle', (t) async {
      var settled = 0;
      await t.pumpWidget(host(MatchStage(myName: 'Asha', mySub: 'Gold', matched: true, pool: people, opponentName: 'Ravi', onSettled: () => settled++)));
      await t.pump(const Duration(milliseconds: 400));
      await leave(t);
      expect(settled, 0);
    });

    testWidgets('with reduced motion the match is shown at once, without movement', (t) async {
      var settled = 0;
      await t.pumpWidget(host(MatchStage(myName: 'Asha', mySub: 'Gold', matched: true, pool: people, opponentName: 'Ravi', opponentSub: 'Silver', onSettled: () => settled++), reduced: true));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('Ravi'), findsWidgets);
      expect(settled, 1);
      await leave(t);
    });

    testWidgets('fits a 320 px wide screen with long names', (t) async {
      t.view.physicalSize = const Size(320, 700);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: MatchStage(
            myName: 'A very long learner name indeed',
            mySub: 'Gold',
            matched: true,
            pool: const [MatchPerson(name: 'Extraordinarily Long Username'), MatchPerson(name: 'Ravi')],
            opponentName: 'Extraordinarily Long Username',
            opponentSub: '999,999 XP',
          ),
        ),
      ));
      for (var i = 0; i < 80; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(t.takeException(), isNull);
      await leave(t);
    });
  });

  group('the conveyor settle', () {
    test('starts at the search speed and ends at rest, exactly on the target, without a jump', () {
      const v0 = 70.0;
      final plan = ConveyorSettle(from: 0, to: 2000, v0: v0);
      expect(plan.positionAt(0), 0);
      expect(plan.positionAt(plan.duration), 2000);
      expect(plan.positionAt(plan.duration + 5), 2000);
      const h = 0.001;
      expect((plan.positionAt(h) - plan.positionAt(0)) / h, closeTo(v0, 2), reason: 'same speed as the search drift');
      expect((plan.positionAt(plan.duration) - plan.positionAt(plan.duration - h)) / h, lessThan(2), reason: 'comes to rest');
      var last = 0.0;
      for (var s = 0.0; s <= plan.duration; s += 0.02) {
        final p = plan.positionAt(s);
        expect(p, greaterThanOrEqualTo(last), reason: 'never moves backwards');
        last = p;
      }
    });

    test('minDistance is the least the plan needs', () {
      final min = ConveyorSettle.minDistance(v0: 70);
      final plan = ConveyorSettle(from: 0, to: min, v0: 70);
      expect(plan.cruiseTime, 0);
      expect(plan.positionAt(plan.duration), closeTo(min, 0.001));
    });
  });

  group('rejected / cancelled battles', () {
    Future<void> show(WidgetTester t, String? reason, {VoidCallback? onRetry, VoidCallback? onPractice, VoidCallback? onLeave}) =>
        t.pumpWidget(host(BattleEndedPanel(reason: reason, onRetry: onRetry, onPractice: onPractice, onLeave: onLeave ?? () {})));

    testWidgets('each reason has its own plain headline', (t) async {
      final heads = {
        'declined': 'Battle rejected',
        'offline': 'Battle cancelled',
        'account': 'Sign in to battle',
        'noOpponent': 'No opponent available',
        'error': 'Battle cancelled',
        null: 'Battle cancelled',
      };
      for (final e in heads.entries) {
        await show(t, e.key);
        expect(find.byKey(const Key('battle-ended-title')), findsOneWidget);
        expect(find.text(e.value), findsOneWidget, reason: '${e.key}');
      }
    });

    testWidgets('it tells the learner nothing was lost and offers the ways onward', (t) async {
      var retried = 0, practised = 0, left = 0;
      await show(t, 'noOpponent', onRetry: () => retried++, onPractice: () => practised++, onLeave: () => left++);
      expect(find.text('Your rank, XP and coins did not change.'), findsOneWidget);
      await t.tap(find.text('Try again'));
      await t.tap(find.text('Play a practice match'));
      await t.tap(find.text('Back to Arena'));
      expect((retried, practised, left), (1, 1, 1));
    });

    testWidgets('without a retry or practice action those buttons are not shown', (t) async {
      await show(t, 'account');
      expect(find.text('Try again'), findsNothing);
      expect(find.text('Play a practice match'), findsNothing);
      expect(find.text('Back to Arena'), findsOneWidget);
    });
  });

  group('the finding-an-opponent screen', () {
    Future<_Ctl> open(WidgetTester t, BattleState b) async {
      SharedPreferences.setMockInitialValues({'settings_v1': '{"onboarded":true,"signedIn":true}'});
      final p = await SharedPreferences.getInstance();
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final ctl = _Ctl(b);
      final c = ProviderContainer(overrides: [prefsProvider.overrideWithValue(p), contentProvider.overrideWithValue(const MockContentSource().loadSync()), battleProvider.overrideWith(() => ctl)]);
      addTearDown(c.dispose);
      await t.pumpWidget(UncontrolledProviderScope(container: c, child: NyayaKuralApp(router: createRouter(initialLocation: R.battleMatch))));
      await t.pump(const Duration(milliseconds: 800));
      return ctl;
    }

    const opp = Opponent(name: 'Meera Rao', city: '', xp: 0, won: 0, lost: 0);
    BattleState lobby({String? notice}) => BattleState(opponent: opp, topic: 'all', questionIds: const [], online: true, phase: BattlePhase.lobby, notice: notice);

    testWidgets('searching: the title, the line, the status and Cancel, and no running seconds', (t) async {
      await open(t, lobby());
      expect(find.text('Finding an Opponent…'), findsOneWidget);
      expect(find.text("Let's see who's ready to battle!"), findsOneWidget);
      expect(find.text('Nyaya '), findsNothing, reason: 'the brand is one rich text, not a plain text');
      expect(find.byKey(const Key('match-searching')), findsOneWidget);
      expect(find.text('Searching for opponent…'), findsOneWidget);
      expect(find.text('Cancel search'), findsOneWidget);
      // Wait a few seconds: nothing that looks like a clock (0:02, 1:05 ...) appears.
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(seconds: 1));
      }
      final clock = RegExp(r'^\d+:\d\d$|\d+\s?s(ec)?$|Searching\s*·');
      final texts = t.widgetList<Text>(find.byType(Text)).map((e) => e.data ?? e.textSpan?.toPlainText() ?? '').where((e) => clock.hasMatch(e));
      expect(texts, isEmpty);
      expect(find.byKey(const Key('match-elapsed')), findsNothing);
      await leave(t);
    });

    testWidgets('Cancel search leaves the search and goes back to the Arena', (t) async {
      final ctl = await open(t, lobby());
      await t.tap(find.text('Cancel search'));
      await t.pump(const Duration(milliseconds: 600));
      expect(ctl.cleared, isTrue);
      await leave(t);
    });

    testWidgets('a search that ended shows the rejected / cancelled panel and no search status', (t) async {
      await open(t, lobby(notice: 'No connection'));
      expect(find.byKey(const Key('battle-ended')), findsOneWidget);
      expect(find.byKey(const Key('match-searching')), findsNothing);
      expect(find.text('Cancel search'), findsNothing);
      await leave(t);
    });
  });
}
