import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/sym.dart';
import '../../state/daily_chest.dart';
import '../../state/server_sync.dart';

/// The bottom of the "Daily goal complete" card: the "Open reward chest" button while the chest can be opened, and a live
/// countdown to the next one once it has been. The countdown runs on the SERVER's clock (see [chestRemaining]), so it is
/// the same after closing and reopening the app and cannot be shortened by changing the phone's time. When it reaches
/// zero the card asks the server again and shows that a new chest is waiting.
class DailyChestPanel extends ConsumerStatefulWidget {
  const DailyChestPanel({super.key, required this.openedOnDevice, required this.onOpen});

  /// This device's own record that today's chest was opened. It is only used while the server is not paying rewards
  /// (then there is no server reading to count down from).
  final bool openedOnDevice;
  final VoidCallback onOpen;

  @override
  ConsumerState<DailyChestPanel> createState() => _DailyChestPanelState();
}

class _DailyChestPanelState extends ConsumerState<DailyChestPanel> {
  Timer? _tick;
  bool _askedAtZero = false;

  @override
  void initState() {
    super.initState();
    // A fresh reading from the server every time the card appears (also after the app was closed and reopened).
    Future.microtask(() {
      if (mounted) ref.read(dailyChestProvider.notifier).refresh();
    });
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  /// Time to the next chest, or null while this chest can still be opened.
  Duration? _left(DailyChestState chest) {
    final fromServer = chest.claimed ? chest.remaining() : null;
    if (fromServer != null) return fromServer;
    // No server reading: rewards are off or the server cannot be reached, so this device's own day is all there is.
    if (widget.openedOnDevice && !ref.read(serverSyncProvider.notifier).serverRewards) {
      final now = DateTime.now();
      return DateTime(now.year, now.month, now.day + 1).difference(now);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final chest = ref.watch(dailyChestProvider);
    final left = _left(chest);
    if (left == null) {
      _askedAtZero = false;
      return AppButton('Open reward chest', kind: BtnKind.dark, icon: 'redeem', onPressed: widget.onOpen);
    }
    if (left == Duration.zero) {
      if (!_askedAtZero) {
        _askedAtZero = true;
        Future.microtask(() {
          if (mounted) ref.read(dailyChestProvider.notifier).refresh();
        });
      }
      return const _ChestPill(icon: 'redeem', label: 'A new reward chest is ready', value: "Finish today's daily quiz to open it");
    }
    return _ChestPill(icon: 'schedule', label: 'Next reward chest in', value: formatCountdown(left), digits: true);
  }
}

class _ChestPill extends StatelessWidget {
  const _ChestPill({required this.icon, required this.label, required this.value, this.digits = false});
  final String icon, label, value;
  final bool digits;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: '$label $value',
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(16)),
        child: ExcludeSemantics(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              Sym(icon, size: 16, color: AppColors.yellow),
              const SizedBox(width: 6),
              Flexible(child: Text(label, textAlign: TextAlign.center, style: AppText.small(color: Colors.white.withValues(alpha: 0.85), w: FontWeight.w600))),
            ]),
            const SizedBox(height: 2),
            Text(
              value,
              key: const Key('chest-countdown'),
              textAlign: TextAlign.center,
              style: digits ? AppText.heading(26, color: AppColors.yellow).copyWith(fontFeatures: const [FontFeature.tabularFigures()]) : AppText.small(color: AppColors.yellow, w: FontWeight.w700),
            ),
          ]),
        ),
      ),
    );
  }
}
