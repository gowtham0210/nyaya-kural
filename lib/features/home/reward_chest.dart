import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/assets.dart';
import '../../core/motion/motion.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/media.dart';

/// Coins in the daily reward chest (Home, after the daily quiz).
const dailyChestCoins = 25;

/// Coins in the chest at the end of a chapter's lesson path.
const chapterChestCoins = 50;

/// Reward chest opening: glow, tremble, burst of light, then the reward.
class ChestOpenDialog extends ConsumerStatefulWidget {
  const ChestOpenDialog({super.key, required this.onCollect, this.coins = dailyChestCoins, this.title = 'Reward chest opened!'});
  final VoidCallback onCollect;

  /// The reward shown (the caller credits it in [onCollect]).
  final int coins;
  final String title;

  @override
  ConsumerState<ChestOpenDialog> createState() => _ChestOpenState();
}

class _ChestOpenState extends ConsumerState<ChestOpenDialog> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));
  bool _burst = false;
  bool _collected = false;

  @override
  void initState() {
    super.initState();
    _c.addListener(() {
      if (!_burst && _c.value >= 0.5) {
        _burst = true;
        playFx(ref, Fx.unlock);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (reducedMotion(context)) {
        _c.value = 1;
      } else {
        _c.forward();
      }
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  double _seg(double a, double b, [Curve curve = Curves.easeOutCubic]) => curve.transform(((_c.value - a) / (b - a)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    return PopScope(
      canPop: false,
      child: Dialog(
        backgroundColor: p.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _c.value = 1, // tap to skip
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: AnimatedBuilder(
              animation: _c,
              builder: (context, _) {
                final glow = _seg(0, 0.25);
                final trem = _seg(0.2, 0.5, Curves.linear);
                final pop = _seg(0.5, 0.64, Curves.easeOutBack);
                final done = _seg(0.62, 0.85);
                final angle = math.sin(_c.value * 38) * 0.06 * trem * (1 - _seg(0.48, 0.5, Curves.linear));
                final scale = 1 + 0.1 * glow + 0.12 * pop - (_c.value > 0.64 ? 0.06 * _seg(0.64, 0.8) : 0);
                return Column(mainAxisSize: MainAxisSize.min, children: [
                  SizedBox(
                    width: 190,
                    height: 160,
                    child: Stack(alignment: Alignment.center, children: [
                      CustomPaint(size: const Size(190, 160), painter: _RaysPainter(glow: glow, rays: _seg(0.5, 0.7), spin: _c.value)),
                      Transform.rotate(angle: angle, child: Transform.scale(scale: scale, child: const Pic(Img.rewardChest, size: 120))),
                    ]),
                  ),
                  const SizedBox(height: 8),
                  Opacity(
                    opacity: done,
                    child: Transform.translate(
                      offset: Offset(0, 10 * (1 - done)),
                      child: Column(children: [
                        Text(widget.title, style: AppText.h1(color: p.ink).copyWith(fontSize: 22)),
                        const SizedBox(height: 6),
                        Row(mainAxisSize: MainAxisSize.min, children: [
                          const Pic(Img.coin, size: 28),
                          const SizedBox(width: 6),
                          Text('+${(widget.coins * done).round()} coins', style: AppText.heading(20, color: AppColors.coinGold)),
                        ]),
                      ]),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Opacity(
                    opacity: _seg(0.7, 0.9),
                    child: AppButton('Collect', onPressed: _c.value >= 0.8 && !_collected ? () {
                      _collected = true;
                      widget.onCollect();
                    } : null),
                  ),
                ]);
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _RaysPainter extends CustomPainter {
  _RaysPainter({required this.glow, required this.rays, required this.spin});
  final double glow, rays, spin;

  @override
  void paint(Canvas canvas, Size s) {
    final c = Offset(s.width / 2, s.height / 2 + 6);
    if (glow > 0) {
      canvas.drawCircle(c, 70 + 14 * glow, Paint()..shader = RadialGradient(colors: [const Color(0xFFFFD84A).withValues(alpha: 0.45 * glow), const Color(0xFFFFD84A).withValues(alpha: 0)]).createShader(Rect.fromCircle(center: c, radius: 84)));
    }
    if (rays > 0) {
      final paint = Paint()..color = const Color(0xFFFFD84A).withValues(alpha: 0.38 * (1 - 0.35 * rays) * rays.clamp(0, 1));
      const n = 10;
      for (var i = 0; i < n; i++) {
        final a = spin * 1.2 + i * 2 * math.pi / n;
        final r = 40 + 56 * rays;
        final path = Path()
          ..moveTo(c.dx, c.dy)
          ..lineTo(c.dx + math.cos(a - 0.09) * r, c.dy + math.sin(a - 0.09) * r)
          ..lineTo(c.dx + math.cos(a + 0.09) * r, c.dy + math.sin(a + 0.09) * r)
          ..close();
        canvas.drawPath(path, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_RaysPainter o) => o.glow != glow || o.rays != rays || o.spin != spin;
}
