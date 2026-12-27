import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/routes.dart';
import '../../core/motion/motion.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/widgets/owl_celebration.dart';
import '../../core/widgets/sym.dart';
import '../../state/achievement_state.dart';
import '../../state/rank_movement.dart';

/// Screens where a banner must not appear: an active quiz, battle, exam or review. It waits until the learner is somewhere else.
bool rankBannerBlocked(String location) {
  if (location == R.quiz || location == R.battleMatch || location == R.battleLive || location == R.reviewSession) return true;
  return location.startsWith('/mock/attempt/');
}

/// Tells the learner, on whatever screen they are on, that they have climbed the Arena table. Sits above the whole app, next
/// to the achievement banner. Each climb is shown once: it is marked as told, and the Arena then only shows the movement.
class RankUpBannerHost extends ConsumerStatefulWidget {
  const RankUpBannerHost({super.key, required this.child, this.router});
  final Widget child;

  /// Tells which screen is open. Without it the banner is never held back.
  final GoRouter? router;

  @override
  ConsumerState<RankUpBannerHost> createState() => _RankUpBannerHostState();
}

class _RankUpBannerHostState extends ConsumerState<RankUpBannerHost> with SingleTickerProviderStateMixin {
  static const _hold = Duration(milliseconds: 4400);
  late final AnimationController _c = AnimationController(vsync: this, duration: _hold);
  RankUp? _shown;
  DateTime _lastAchievement = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _retry;

  @override
  void initState() {
    super.initState();
    widget.router?.routerDelegate.addListener(_maybeShow);
  }

  @override
  void dispose() {
    widget.router?.routerDelegate.removeListener(_maybeShow);
    _retry?.cancel();
    _c.dispose();
    super.dispose();
  }

  String get _location {
    final r = widget.router;
    if (r == null) return '';
    try {
      return r.routerDelegate.currentConfiguration.last.matchedLocation;
    } catch (_) {
      return '';
    }
  }

  void _maybeShow() {
    if (!mounted || _shown != null) return;
    final m = ref.read(rankMovementProvider);
    final up = m.pending;
    if (up == null || !up.needsBanner || m.arenaVisible) return;
    if (rankBannerBlocked(_location)) return; // tried again when the learner moves on
    // Not on top of an achievement banner that is still on screen.
    final wait = const Duration(milliseconds: 4800) - DateTime.now().difference(_lastAchievement);
    if (wait > Duration.zero) {
      _retry?.cancel();
      _retry = Timer(wait, _maybeShow);
      return;
    }
    ref.read(rankMovementProvider.notifier).markTold();
    setState(() => _shown = up);
    playFx(ref, Fx.unlock);
    _c.forward(from: 0).whenComplete(() {
      if (mounted) setState(() => _shown = null);
      // Another climb may have come in meanwhile.
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShow());
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<RankMovement>(rankMovementProvider, (_, _) => _maybeShow());
    ref.listen<AchievementUnlock?>(achievementUnlockProvider, (_, u) {
      if (u != null) _lastAchievement = DateTime.now();
    });
    final shown = _shown;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        if (shown != null)
          Positioned(
            top: MediaQuery.paddingOf(context).top + 8,
            left: 16,
            right: 16,
            child: AnimatedBuilder(
              animation: _c,
              builder: (context, _) {
                final t = _c.value;
                final inK = Curves.easeOutBack.transform((t / 0.09).clamp(0.0, 1.0));
                final outK = Curves.easeInCubic.transform(((t - 0.9) / 0.1).clamp(0.0, 1.0));
                return Opacity(
                  opacity: (1 - outK).clamp(0.0, 1.0),
                  child: Transform.translate(
                    offset: Offset(0, -90 * (1 - inK) - 90 * outK),
                    child: GestureDetector(onTap: () => _c.value = 0.9, child: _RankUpCard(shown)),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

class _RankUpCard extends StatelessWidget {
  const _RankUpCard(this.up);
  final RankUp up;

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    return Material(
      color: Colors.transparent,
      child: Container(
        key: const ValueKey('rank-up-banner'),
        padding: const EdgeInsets.fromLTRB(10, 8, 16, 10),
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.yellow, width: 1.5),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.28), blurRadius: 18, offset: const Offset(0, 6))],
        ),
        child: Row(
          children: [
            const OwlCelebration(size: 60),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text("You're climbing the Arena!", style: AppText.heading(16, color: p.ink)),
                  const SizedBox(height: 2),
                  // The arrow is an icon: the bundled text fonts have no "→" glyph, so it could come out blank on a phone.
                  Row(
                    key: const ValueKey('rank-up-ranks'),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(ordinal(up.bannerFrom), style: AppText.heading(20, color: p.muted)),
                      const SizedBox(width: 8),
                      const Sym('arrow_forward', size: 22, color: AppColors.coinGold),
                      const SizedBox(width: 8),
                      Text(ordinal(up.to), style: AppText.heading(22, color: AppColors.coinGold)),
                    ],
                  ),
                  Text(
                    'Your XP increased. Keep going!',
                    style: AppText.small(color: p.muted, w: FontWeight.w400),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
