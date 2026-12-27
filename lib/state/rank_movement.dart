import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'arena_server_state.dart';

/// "1st", "2nd", "3rd", "7th", "11th", "88th".
String ordinal(int n) {
  final mod100 = n % 100;
  if (mod100 >= 11 && mod100 <= 13) return '${n}th';
  return switch (n % 10) {
    1 => '${n}st',
    2 => '${n}nd',
    3 => '${n}rd',
    _ => '${n}th',
  };
}

/// One climb up this week's table, from [from] to [to] (1 is the top). [id] is new for every distinct climb.
class RankUp {
  const RankUp({required this.id, required this.from, required this.to, required this.tier, this.told});
  final int id;

  /// Where the learner was before the first award of this climb (what the Arena animates from).
  final int from;
  final int to;

  /// The league the two ranks belong to. Ranks of different leagues are never compared.
  final int tier;

  /// The rank the global banner last told the learner about, or null while it has not told them anything.
  final int? told;

  /// The banner has already celebrated this climb, so the Arena only shows the movement.
  bool get notified => told != null;

  /// The banner has something new to say: nothing told yet, or the learner has climbed further since.
  bool get needsBanner => told == null || to < told!;

  /// The rank the banner starts from: where the learner was when it last spoke, otherwise where the climb began.
  int get bannerFrom => told ?? from;

  RankUp copyWith({int? id, int? to, int? told}) =>
      RankUp(id: id ?? this.id, from: from, to: to ?? this.to, tier: tier, told: told ?? this.told);
}

class RankMovement {
  const RankMovement({this.rank, this.tier, this.pending, this.arenaVisible = false});

  /// The learner's rank at the last league update, in league [tier]. Null while the learner has no points or no league data.
  final int? rank;
  final int? tier;

  /// A climb nobody has been shown in the Arena yet.
  final RankUp? pending;

  /// The Arena's weekly table is on screen, so it shows the climb itself and the global banner stays away.
  final bool arenaVisible;

  RankMovement copyWith({int? rank, int? tier, RankUp? Function()? pending, bool? arenaVisible}) => RankMovement(
    rank: rank ?? this.rank,
    tier: tier ?? this.tier,
    pending: pending == null ? this.pending : pending(),
    arenaVisible: arenaVisible ?? this.arenaVisible,
  );
}

/// Notices when the learner climbs the weekly league.
///
/// Every XP award (quiz, exam, battle) ends in `ServerSync.afterQuiz`, which re-reads the learner's league into
/// [serverLeagueProvider]. This watches that one provider, so a climb is found wherever the XP was earned, with no extra
/// requests. The previous rank is the one from the update before, in the same league: a new league, a new week with no
/// points yet, or the first load only set the baseline and never count as a climb.
class RankMovementNotifier extends Notifier<RankMovement> {
  int _seq = 0;

  @override
  RankMovement build() {
    ref.listen(serverLeagueProvider, (_, next) => _onLeague(next));
    final cur = ref.read(serverLeagueProvider);
    return RankMovement(rank: cur?.rank, tier: cur?.tierIndex);
  }

  void _onLeague(ServerLeague? next) {
    final s = state;
    final rank = next?.rank;
    if (next == null || rank == null) {
      state = RankMovement(tier: next?.tierIndex, arenaVisible: s.arenaVisible); // signed out, or no points yet: start over
      return;
    }
    if (s.rank == null || s.tier != next.tierIndex) {
      state = RankMovement(rank: rank, tier: next.tierIndex, arenaVisible: s.arenaVisible); // baseline
      return;
    }
    final before = s.rank!;
    final pending = s.pending;
    if (rank < before) {
      // Several awards in a row become one climb from where the learner was before the first of them.
      state = s.copyWith(
        rank: rank,
        pending: () => RankUp(id: ++_seq, from: pending?.from ?? before, to: rank, tier: next.tierIndex, told: pending?.told),
      );
    } else if (rank > before) {
      RankUp? still = pending;
      if (still != null) still = rank < still.from ? still.copyWith(to: rank) : null; // slipped back: only what is left of the climb counts
      state = s.copyWith(rank: rank, pending: () => still);
    }
  }

  /// The global banner has just told the learner about the pending climb, up to its current rank.
  void markTold() {
    final p = state.pending;
    if (p != null) state = state.copyWith(pending: () => p.copyWith(told: p.to));
  }

  /// The Arena took this climb to animate it; it is not offered again.
  RankUp? consume(int id) {
    final p = state.pending;
    if (p == null || p.id != id) return null;
    state = state.copyWith(pending: () => null);
    return p;
  }

  void setArenaVisible(bool v) {
    if (state.arenaVisible != v) state = state.copyWith(arenaVisible: v);
  }
}

final rankMovementProvider = NotifierProvider<RankMovementNotifier, RankMovement>(RankMovementNotifier.new);
