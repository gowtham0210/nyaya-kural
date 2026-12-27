import 'dart:math' as math;

import 'package:confetti/confetti.dart';
import 'package:flutter/services.dart';
import 'package:lottie/lottie.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/assets.dart';
import '../motion/motion.dart';
import '../theme/app_colors.dart';
import 'media.dart';

/// Where the custom owl celebration animation (a Lottie JSON file) lives. Replace the file, or build with
/// `--dart-define=OWL_CELEBRATION_LOTTIE=assets/animations/<name>.json`, to change it. See assets/animations/README.md.
const owlCelebrationLottie = String.fromEnvironment('OWL_CELEBRATION_LOTTIE', defaultValue: 'assets/animations/owl_celebration.json');

Future<bool>? _hasLottie;

/// True when the Lottie file is bundled with the app (checked once).
Future<bool> owlCelebrationLottieAvailable({AssetBundle? bundle}) {
  if (bundle != null) return _check(bundle);
  return _hasLottie ??= _check(rootBundle);
}

Future<bool> _check(AssetBundle bundle) async {
  try {
    final m = await AssetManifest.loadFromAssetBundle(bundle);
    return m.listAssets().contains(owlCelebrationLottie);
  } catch (_) {
    return false;
  }
}

/// The owl celebrating. Plays the custom Lottie animation when its file is in the app; until then it shows the app's own
/// celebrating owl picture with a small bounce (the same owl, not a stand-in design).
class OwlCelebration extends StatefulWidget {
  const OwlCelebration({super.key, this.size = 96, this.loop = false});
  final double size;

  /// Lottie only: keep playing instead of stopping on the last frame.
  final bool loop;

  @override
  State<OwlCelebration> createState() => _OwlCelebrationState();
}

class _OwlCelebrationState extends State<OwlCelebration> with SingleTickerProviderStateMixin {
  late final AnimationController _bounce = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  late final Future<bool> _lottie = owlCelebrationLottieAvailable();

  @override
  void dispose() {
    _bounce.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = reducedMotion(context);
    if (!still && !_bounce.isAnimating && _bounce.value == 0) _bounce.forward();
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: FutureBuilder<bool>(
        future: _lottie,
        builder: (context, snap) {
          if (snap.data == true) {
            return Lottie.asset(owlCelebrationLottie, repeat: widget.loop, animate: !still, errorBuilder: (_, _, _) => _picture());
          }
          return _picture();
        },
      ),
    );
  }

  Widget _picture() => AnimatedBuilder(
    animation: _bounce,
    builder: (context, child) {
      final t = Curves.elasticOut.transform(_bounce.value);
      final hop = math.sin(_bounce.value * math.pi) * 10;
      return Transform.translate(
        offset: Offset(0, -hop),
        child: Transform.scale(scale: 0.55 + 0.45 * t, child: child),
      );
    },
    child: Pic(Img.owlCelebrate, size: widget.size),
  );
}

/// A burst of confetti from the top centre of the space it is given. Fires once when built.
class ConfettiBurst extends StatefulWidget {
  const ConfettiBurst({super.key, this.particles = 12});
  final int particles;

  @override
  State<ConfettiBurst> createState() => _ConfettiBurstState();
}

class _ConfettiBurstState extends State<ConfettiBurst> {
  final _c = ConfettiController(duration: const Duration(milliseconds: 900));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !reducedMotion(context)) _c.play();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConfettiWidget(
      confettiController: _c,
      blastDirection: math.pi / 2,
      blastDirectionality: BlastDirectionality.explosive,
      emissionFrequency: 0.08,
      numberOfParticles: widget.particles,
      maxBlastForce: 22,
      minBlastForce: 8,
      gravity: 0.25,
      shouldLoop: false,
      colors: const [AppColors.yellow, AppColors.mint, AppColors.coral, Colors.white, AppColors.primary],
    ),
  );
}
