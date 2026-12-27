import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/remote/backend_auth.dart';
import '../data/remote/learner_api.dart';
import 'account.dart';
import 'server_sync.dart';

/// The time left until the daily chest resets, counted from the SERVER's clock.
///
/// [serverTime] and [resetAt] come from the server; [elapsed] is a monotonic stopwatch that started when that reading
/// arrived. Changing the phone's date or time therefore changes nothing while the app is open, and a fresh reading is
/// taken every time the app starts.
Duration chestRemaining({required DateTime serverTime, required DateTime resetAt, required Duration elapsed}) {
  final left = resetAt.difference(serverTime) - elapsed;
  return left.isNegative ? Duration.zero : left;
}

/// "05:23:41" (hours may pass 24 only if the server says so).
String formatCountdown(Duration d) {
  final s = d.inSeconds < 0 ? 0 : d.inSeconds;
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(s ~/ 3600)}:${two((s % 3600) ~/ 60)}:${two(s % 60)}';
}

/// What the app last heard from the server about the daily chest.
class DailyChestState {
  const DailyChestState({this.info, this.elapsed});
  final DailyChestInfo? info;

  /// Time since [info] was read, from a monotonic stopwatch (never the phone's date or time). Null when there is no reading.
  final Duration Function()? elapsed;

  /// A reading taken now.
  factory DailyChestState.fresh(DailyChestInfo info) {
    final sw = Stopwatch()..start();
    return DailyChestState(info: info, elapsed: () => sw.elapsed);
  }

  /// The server's countdown, or null when there is no server reading (offline, signed out, or rewards off).
  Duration? remaining() => info == null || elapsed == null ? null : chestRemaining(serverTime: info!.serverTime, resetAt: info!.resetAt, elapsed: elapsed!());

  bool get claimed => info?.state == 'claimed';
}

/// Daily chest status from the backend. The backend decides the day, whether the daily quiz was finished and that the chest
/// is paid once; this only shows it.
class DailyChestNotifier extends Notifier<DailyChestState> {
  @override
  DailyChestState build() {
    ref.watch(accountIdProvider); // a different account starts with no reading
    return const DailyChestState();
  }

  bool get _hasSession => BackendAuth.instance.signedIn;

  /// Reads the server's status. Keeps the previous reading when the server cannot be reached.
  Future<void> refresh() async {
    if (!_hasSession) return;
    final info = await ref.read(serverSyncProvider.notifier).api.dailyChest();
    if (info != null) state = DailyChestState.fresh(info);
  }

  /// Opens the chest on the server. On `paid` and `already` the status becomes `claimed` straight away.
  Future<({String state, int coins, int? coinsTotal})> claim() async {
    if (!_hasSession) return (state: 'offline', coins: 0, coinsTotal: null);
    final r = await ref.read(serverSyncProvider.notifier).api.claimDailyChest();
    if (r.info != null && (r.state == 'paid' || r.state == 'already')) state = DailyChestState.fresh(r.info!);
    return (state: r.state, coins: r.coins, coinsTotal: r.coinsTotal);
  }
}

final dailyChestProvider = NotifierProvider<DailyChestNotifier, DailyChestState>(DailyChestNotifier.new);
