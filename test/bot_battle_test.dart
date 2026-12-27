import 'dart:convert';
import 'dart:io';

// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nyaya_kural/data/remote/arena_api.dart';
import 'package:nyaya_kural/data/remote/quiz_server.dart';
import 'package:nyaya_kural/data/repositories/backend_content_source.dart';
import 'package:nyaya_kural/state/app_state.dart';
import 'package:nyaya_kural/state/arena_server_state.dart';
import 'package:nyaya_kural/state/battle_state.dart';
import 'package:nyaya_kural/state/progress_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Nobody is waiting for a match.
class _EmptyArena extends ArenaApi {
  _EmptyArena(this.code);
  final String code;
  @override
  Future<List<Map<String, dynamic>>?> openBattles(String? topic) async {
    lastCode = code;
    return code == '' ? <Map<String, dynamic>>[] : null;
  }

  @override
  Future<Map<String, dynamic>?> createBattle(String topic) async {
    lastCode = 'ACCOUNT_REQUIRED';
    return null;
  }
}

/// The backend marks answers: option 0 is right.
class _FakeQuiz extends QuizServer {
  final asked = <String>[];
  bool down = false;
  @override
  Future<ServerFeedback?> answer({
    required String kind,
    required String? lessonId,
    required String subjectId,
    required List<String> questionIds,
    required String questionId,
    required int chosenIndex,
  }) async {
    asked.add(questionId);
    if (down) return null;
    return ServerFeedback(correct: chosenIndex == 0, correctIndex: 0, explanation: '', refs: const [], memoryTrick: null);
  }
}

void main() {
  final bundle = jsonDecode(File('test/fixtures/backend_bundle.json').readAsStringSync()) as Map<String, dynamic>;

  // Production content: no question carries its answer.
  ProviderContainer boot(_FakeQuiz quiz, SharedPreferences p) {
    final c = ProviderContainer(overrides: [prefsProvider.overrideWithValue(p), contentProvider.overrideWithValue(BackendContentSource.fromBundle(bundle))]);
    c.read(battleProvider.notifier)
      ..useApi(_EmptyArena('ACCOUNT_REQUIRED'))
      ..useQuizServer(quiz);
    return c;
  }

  test('the stand-in opponent changes name every match and all names are used before one repeats', () async {
    SharedPreferences.setMockInitialValues({});
    final p = await SharedPreferences.getInstance();
    final c = boot(_FakeQuiz(), p);
    addTearDown(c.dispose);
    final n = c.read(battleProvider.notifier);
    final names = [for (var i = 0; i < 60; i++) n.nextBotOpponent().name];
    for (var i = 1; i < names.length; i++) {
      expect(names[i], isNot(names[i - 1]), reason: 'the same name twice in a row at match $i');
    }
    expect(names.toSet().length, greaterThan(10));
    expect(names.take(16).toSet().length, 16, reason: 'a full round uses every name once');
  });

  test('a bot match pays XP and coins by result, once, and a win counts', () async {
    SharedPreferences.setMockInitialValues({});
    final p = await SharedPreferences.getInstance();
    late ProviderContainer c;
    fakeAsync((fa) {
      c = boot(_FakeQuiz(), p);
      final n = c.read(battleProvider.notifier);
      n.findOnline('Mixed');
      fa.flushMicrotasks();
      final u0 = c.read(userProvider);
      final w0 = c.read(progressProvider).battleWinsToday;
      expect(n.payBotMatch('win'), botWinReward);
      expect(n.payBotMatch('win'), isNull, reason: 'paid once per match');
      final u1 = c.read(userProvider);
      expect(u1.lifetimeXp - u0.lifetimeXp, botWinReward.xp);
      expect(u1.coins - u0.coins, botWinReward.coins);
      expect(c.read(progressProvider).battleWinsToday, w0 + 1);
      expect(c.read(battleProvider)!.earnedXp, botWinReward.xp);
      n.clear();
      n.findOnline('Mixed');
      fa.flushMicrotasks();
      expect(n.payBotMatch('loss'), botLossReward);
      expect(c.read(progressProvider).botWon, 1);
      expect(c.read(progressProvider).botLost, 1);
      final first = c.read(achievementsProvider).firstWhere((x) => x.id == 'a2');
      expect(first.progress, first.target, reason: 'First victory is earned by beating the bot');
      expect(c.read(progressProvider).battleWinsToday, w0 + 1, reason: 'a loss is not a win');
    });
    c.dispose();
  });

  test('a bot match: the backend marks the learner, the bot is labelled, nothing is paid', () async {
    SharedPreferences.setMockInitialValues({});
    final p = await SharedPreferences.getInstance();
    final quiz = _FakeQuiz();
    late ProviderContainer c;
    fakeAsync((fa) {
      c = boot(quiz, p);
      final n = c.read(battleProvider.notifier);
      n.findOnline('Mixed');
      fa.flushMicrotasks();
      var s = c.read(battleProvider)!;
      expect(s.bot, isTrue);
      expect(s.opponent.name, isNotEmpty);
      expect(s.opponent.name, isNot('Owl Bot'));
      expect(s.online, isFalse);
      expect(s.phase, BattlePhase.found);
      expect(s.questionIds.length, BattleState.rounds);
      expect(c.read(contentProvider).question(s.questionIds.first)!.hasAnswer, isFalse);

      fa.elapse(const Duration(milliseconds: 1800)); // found -> countdown
      fa.elapse(const Duration(seconds: 3));
      expect(c.read(battleProvider)!.phase, BattlePhase.live);
      for (var r = 0; r < BattleState.rounds; r++) {
        n.select(r.isEven ? 0 : 1); // right, wrong, right, wrong, right
        fa.flushMicrotasks();
        s = c.read(battleProvider)!;
        expect(s.revealed, isTrue);
        expect(s.correctIndex, 0, reason: 'the right option comes from the backend');
        expect(s.results.last.meCorrect, r.isEven);
        fa.elapse(const Duration(milliseconds: 1700));
      }
      s = c.read(battleProvider)!;
      expect(s.phase, BattlePhase.verdict);
      expect(s.results.where((x) => x.meCorrect == true).length, 3);
      expect(s.earnedXp, 0);
      expect(s.earnedCoins, 0);
      expect(quiz.asked.length, BattleState.rounds);
      c.dispose();
    });
  });

  test('when the backend cannot mark an answer the round scores nothing and says so', () async {
    SharedPreferences.setMockInitialValues({});
    final p = await SharedPreferences.getInstance();
    final quiz = _FakeQuiz()..down = true;
    fakeAsync((fa) {
      final c = boot(quiz, p);
      final n = c.read(battleProvider.notifier);
      n.findOnline('Mixed');
      fa.flushMicrotasks();
      fa.elapse(const Duration(milliseconds: 1800));
      fa.elapse(const Duration(seconds: 3));
      n.select(0);
      fa.flushMicrotasks();
      final s = c.read(battleProvider)!;
      expect(s.results.single.meCorrect, isNull);
      expect(s.results.single.me, 0);
      expect(s.notice, contains('Could not mark'));
      c.dispose();
    });
  });

  test('leaving during the bot match stops it', () async {
    SharedPreferences.setMockInitialValues({});
    final p = await SharedPreferences.getInstance();
    fakeAsync((fa) {
      final c = boot(_FakeQuiz(), p);
      final n = c.read(battleProvider.notifier);
      n.findOnline('Mixed');
      fa.flushMicrotasks();
      n.clear();
      fa.elapse(const Duration(seconds: 30));
      expect(c.read(battleProvider), isNull);
      c.dispose();
    });
  });
}
