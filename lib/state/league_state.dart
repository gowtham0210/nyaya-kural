import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/arena.dart';
import 'arena_server_state.dart';

/// This week's table as the backend ranks it: real learners who have earned XP this week, no one else. Until the server sends one the table is empty and league
/// cards are hidden; no names or numbers are made up on the device.
final showLeagueProvider = Provider<bool>((ref) => ref.watch(serverLeagueProvider) != null);

final leagueTableProvider = Provider<List<LeagueEntry>>((ref) => [...?ref.watch(serverLeagueProvider)?.entries.where((e) => e.xp > 0)]);

const int promotionZoneSize = 7;
const int demotionZoneSize = 5;

/// The learner's rank; one past the last when not ranked yet, 0 when there is no league at all.
final myRankProvider = Provider<int>((ref) {
  final server = ref.watch(serverLeagueProvider);
  return server == null ? 0 : server.rank ?? server.participants + 1;
});

/// Learners in this week's table.
final realLeagueCountProvider = Provider<int>((ref) => ref.watch(leagueTableProvider).length);
