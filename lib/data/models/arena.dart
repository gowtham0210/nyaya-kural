class LeagueEntry {
  const LeagueEntry({required this.rank, required this.name, required this.city, required this.xp, this.you = false, this.sample = false, this.avatarUrl = ''});

  /// The learner's profile picture as the server reports it ("" when they have none).
  final String avatarUrl;

  /// A labelled demo profile shown to fill an empty league. Never a real learner and never ranked.
  final bool sample;
  final int rank;
  final String name;
  final String city;
  final int xp;
  final bool you;
}

class Opponent {
  const Opponent({required this.name, required this.city, required this.xp, required this.won, required this.lost, this.avatarUrl = ''});
  final String name;

  /// The opponent's profile picture as the server reports it ("" when they have none).
  final String avatarUrl;
  final String city;
  final int xp;
  final int won;
  final int lost;
}
