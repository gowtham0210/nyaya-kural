import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/motion/motion.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/widgets/media.dart';
import '../../core/widgets/sym.dart';

/// A real learner shown on the matchmaking strip: someone from the Arena's league table, or the opponent the matchmaking
/// answer named. Nothing on the strip is ever invented.
class MatchPerson {
  const MatchPerson({required this.name, this.sub = '', this.picture = ''});
  final String name;
  final String sub;
  final String picture;

  /// The same learner (same name, and the same picture when both have one).
  bool sameAs(MatchPerson o) => name.trim().toLowerCase() == o.name.trim().toLowerCase() && (picture.isEmpty || o.picture.isEmpty || picture == o.picture);
}

/// How the strip slows to a stop on a chosen slot: it speeds up from its search speed, runs at [vPeak] and eases to a stop
/// with no jump in speed at the start or the end (so the circles never seem to jerk or reset).
///
/// Pure arithmetic: the stage uses it, and the tests check it.
class ConveyorSettle {
  ConveyorSettle({required this.from, required this.to, required double v0, double vPeak = 520, this.rampUp = 0.6, this.decel = 1.8})
      : v0 = v0,
        vPeak = math.max(vPeak, v0) {
    distRamp = (this.v0 + this.vPeak) / 2 * rampUp;
    distDecel = this.vPeak * decel / 3;
    final cruise = (to - from) - distRamp - distDecel;
    cruiseTime = cruise <= 0 ? 0 : cruise / this.vPeak;
  }

  final double from, to, v0, vPeak, rampUp, decel;
  late final double distRamp, distDecel, cruiseTime;

  /// The least distance this plan needs between its start and its end.
  static double minDistance({required double v0, double vPeak = 520, double rampUp = 0.6, double decel = 1.8}) {
    final p = math.max(vPeak, v0);
    return (v0 + p) / 2 * rampUp + p * decel / 3;
  }

  double get duration => rampUp + cruiseTime + decel;

  /// Where the strip is [t] seconds after the start.
  double positionAt(double t) {
    if (t <= 0) return from;
    if (t >= duration) return to;
    if (t < rampUp) return from + v0 * t + (vPeak - v0) * t * t / (2 * rampUp);
    final tc = t - rampUp;
    if (tc < cruiseTime) return from + distRamp + vPeak * tc;
    final s = ((tc - cruiseTime) / decel).clamp(0.0, 1.0);
    return from + distRamp + vPeak * cruiseTime + distDecel * (1 - math.pow(1 - s, 3));
  }
}

/// The stage of the 1v1 matchmaking screen.
///
/// The learner's own profile sits at the top. Below it a strip of real Arena learners ([pool]) flows sideways without a break, a
/// circle with its username, like a conveyor belt. When the controller reports a real opponent ([matched]), the strip speeds
/// on, then slows smoothly and stops with that opponent's circle in the highlighted middle place; it stays there, and
/// [onSettled] is called once so the battle can go on to its countdown.
///
/// The strip only shows learners it was given, and only the opponent in [opponentName] is ever chosen: the animation never
/// decides who plays. With nobody to show ([pool] empty) the strip is replaced by a quiet scanning ring, and the matched
/// opponent simply appears in it.
class MatchStage extends StatefulWidget {
  const MatchStage({
    super.key,
    required this.myName,
    required this.mySub,
    this.myPicture = '',
    required this.matched,
    this.paused = false,
    this.pool = const [],
    this.opponentName = '',
    this.opponentSub = '',
    this.opponentPicture = '',
    this.onCollide,
    this.onSettled,
  });

  final String myName;
  final String mySub;
  final String myPicture;

  /// True when there is an opponent to show (found, counting down). False while still searching.
  final bool matched;

  /// True when the search ended without an opponent (timeout or an error): the strip stops and the stage says so.
  final bool paused;

  /// Real Arena learners to flow past while searching (the learner themself and sample profiles are left out by the caller).
  final List<MatchPerson> pool;

  final String opponentName;
  final String opponentSub;
  final String opponentPicture;

  /// Called once, at the moment the strip stops on the opponent (the screen plays its impact sound here).
  final VoidCallback? onCollide;

  /// Called once, when the strip has stopped and the opponent is highlighted. Starts the existing battle countdown.
  final VoidCallback? onSettled;

  @override
  State<MatchStage> createState() => _MatchStageState();
}

enum _Mode { scrolling, settling, settled, stopping, still }

class _MatchStageState extends State<MatchStage> with SingleTickerProviderStateMixin {
  static const double _height = 318;
  static const double _slotW = 104; // one circle and its gap
  static const double _circle = 66;
  static const double _searchSpeed = 70; // px per second while searching
  static const double _cy = 214; // vertical middle of the strip

  late final Ticker _ticker = createTicker(_tick);
  final ValueNotifier<double> _off = ValueNotifier<double>(0);

  List<MatchPerson> _pool = const [];
  _Mode _mode = _Mode.scrolling;
  double _speed = 0; // current speed, px per second
  Duration _last = Duration.zero;
  double _width = 360;

  ConveyorSettle? _plan;
  double _planT = 0;
  int? _target; // the slot that ends in the middle
  MatchPerson? _override; // the opponent, when the strip's own people do not include them

  bool _didSettle = false;
  bool _started = false;
  bool _still = false; // reduced motion: no movement at all
  double _glow = 0; // 0..1 highlight once settled

  @override
  void initState() {
    super.initState();
    _pool = List.of(widget.pool);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _still = reducedMotion(context);
    if (widget.matched) {
      _begin();
    } else if (!widget.paused && !_still && _pool.isNotEmpty) {
      _speed = _searchSpeed;
      _startTicker();
    } else if (widget.paused) {
      _mode = _Mode.still;
    }
  }

  @override
  void didUpdateWidget(MatchStage old) {
    super.didUpdateWidget(old);
    if (widget.matched && !old.matched) {
      _begin();
    } else if (!widget.matched && old.matched) {
      _restart();
    } else if (!widget.matched) {
      if (widget.paused && !old.paused) {
        _mode = _Mode.stopping; // ease to a stop, never a freeze in mid-air
        _startTicker();
      } else if (!widget.paused && old.paused) {
        _restart();
      }
      // The strip's people are only replaced while searching, so a refresh can never move circles under a running settle.
      if (!_samePool(old.pool, widget.pool) && _mode == _Mode.scrolling) {
        setState(() => _pool = List.of(widget.pool));
        if (_pool.isNotEmpty && !_still && !_ticker.isActive) _startTicker();
      }
    }
  }

  static bool _samePool(List<MatchPerson> a, List<MatchPerson> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].name != b[i].name || a[i].picture != b[i].picture) return false;
    }
    return true;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _off.dispose();
    super.dispose();
  }

  void _startTicker() {
    _last = Duration.zero;
    if (!_ticker.isActive) _ticker.start();
  }

  MatchPerson get _opponent => MatchPerson(name: widget.opponentName, sub: widget.opponentSub, picture: widget.opponentPicture);

  /// The person standing in an absolute slot of the endless strip. Slot k shows pool[k mod N], except the one chosen to end in the middle.
  MatchPerson? _personAt(int k) {
    if (_target != null && k == _target && _override != null) return _override;
    if (_pool.isEmpty) return null;
    return _pool[((k % _pool.length) + _pool.length) % _pool.length];
  }

  void _begin() {
    _didSettle = false;
    _glow = 0;
    final opp = _opponent;
    if (_still || _pool.isEmpty) {
      // Nothing to flow past (or motion is off): the opponent is simply in the middle.
      _target = 0;
      _override = opp;
      _off.value = 0;
      _mode = _Mode.settling;
      _plan = null;
      _planT = 0;
      if (_still) {
        _finish();
      } else {
        _startTicker(); // a short pop-in
      }
      return;
    }
    // Choose the slot that will end in the middle: far enough ahead for a smooth slow-down; if the opponent is already one of the
    // strip's people, use their own slot (no one appears twice), otherwise a slot still out of sight on the right.
    final v0 = _mode == _Mode.stopping || _mode == _Mode.still ? 0.0 : _speed;
    final cx = _width / 2;
    final planMin = ConveyorSettle.minDistance(v0: v0);
    final idx = _pool.indexWhere((p) => p.sameAs(opp));
    var minDist = planMin + 8;
    bool Function(int) accepts = (k) => true;
    if (idx >= 0) {
      accepts = (k) => ((k % _pool.length) + _pool.length) % _pool.length == idx;
    } else {
      minDist = math.max(minDist, (_width - cx) + _slotW);
    }
    final off = _off.value;
    var k = ((off + minDist) / _slotW).ceil();
    for (var i = 0; i < _pool.length + 1; i++, k++) {
      if (accepts(k) && k * _slotW - off >= minDist) break;
    }
    _target = k;
    _override = idx >= 0 ? null : opp;
    _plan = ConveyorSettle(from: off, to: k * _slotW, v0: v0);
    _planT = 0;
    _mode = _Mode.settling;
    _startTicker();
    if (mounted) setState(() {});
  }

  void _restart() {
    _target = null;
    _override = null;
    _plan = null;
    _didSettle = false;
    _glow = 0;
    _pool = List.of(widget.pool);
    if (widget.paused) {
      _mode = _Mode.still;
      if (mounted) setState(() {});
      return;
    }
    _mode = _Mode.scrolling;
    _speed = 0;
    if (!_still && _pool.isNotEmpty) _startTicker();
    if (mounted) setState(() {});
  }

  void _finish() {
    if (_didSettle) return;
    _didSettle = true;
    _mode = _Mode.settled;
    _glow = 1;
    if (_target != null) _off.value = _target! * _slotW;
    _ticker.stop();
    if (mounted) setState(() {});
    widget.onCollide?.call();
    widget.onSettled?.call();
  }

  void _tick(Duration now) {
    final dt = _last == Duration.zero ? 0.0 : (now - _last).inMicroseconds / 1e6;
    _last = now;
    final d = math.min(dt, 0.05); // a long frame never makes the strip leap
    switch (_mode) {
      case _Mode.scrolling:
        _speed = math.min(_searchSpeed, _speed + 220 * d); // speeds up gently when a search (re)starts
        _off.value += _speed * d;
      case _Mode.stopping:
        _speed *= math.exp(-4 * d);
        _off.value += _speed * d;
        if (_speed < 1) {
          _mode = _Mode.still;
          _ticker.stop();
        }
      case _Mode.settling:
        final plan = _plan;
        if (plan == null) {
          // The short pop-in used when there is no strip.
          _planT += d;
          _glow = (_planT / 0.5).clamp(0.0, 1.0);
          if (_planT >= 0.5) {
            _finish();
          } else if (mounted) {
            setState(() {});
          }
          return;
        }
        _planT += d;
        _off.value = plan.positionAt(_planT);
        final g = ((_planT - (plan.duration - 0.7)) / 0.7).clamp(0.0, 1.0);
        if (g != _glow) {
          _glow = g;
          if (mounted) setState(() {});
        }
        if (_planT >= plan.duration) _finish();
      case _Mode.settled:
      case _Mode.still:
        _ticker.stop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final found = widget.matched;
    return Semantics(
      container: true,
      label: found ? '${widget.myName} versus ${widget.opponentName}' : 'Searching for an opponent',
      child: SizedBox(
        height: _height,
        child: LayoutBuilder(builder: (context, box) {
          _width = box.maxWidth;
          final w = box.maxWidth;
          final cx = w / 2;
          final empty = _pool.isEmpty && !found;
          return Stack(clipBehavior: Clip.none, children: [
            // Soft rings behind the strip while searching.
            if (!found && !widget.paused) Positioned.fill(child: _Rings(cx: cx, cy: _cy, animate: !_still)),
            // Me, at the top.
            Positioned(top: 0, left: 0, right: 0, child: _Me(name: widget.myName, sub: widget.mySub, picture: widget.myPicture)),
            // "VS" between me and the opponent once there is one.
            Positioned(
              top: 116,
              left: 0,
              right: 0,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 300),
                opacity: found ? 1 : 0,
                child: Center(child: Text('VS', style: AppText.heading(22, color: AppColors.yellow).copyWith(letterSpacing: 3))),
              ),
            ),
            // The highlighted middle place: a soft glow behind it.
            Positioned(
              left: cx - 90,
              top: _cy - 96,
              child: IgnorePointer(
                child: Opacity(
                  opacity: found ? (0.35 + 0.65 * _glow) : 0.35,
                  child: Container(
                    width: 180,
                    height: 180,
                    decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [AppColors.primary.withValues(alpha: 0.55), AppColors.primary.withValues(alpha: 0)])),
                  ),
                ),
              ),
            ),
            if (empty)
              Positioned(left: cx - 48, top: _cy - 54, child: _ScanSlot(animate: !_still))
            else
              Positioned.fill(
                child: ValueListenableBuilder<double>(
                  valueListenable: _off,
                  builder: (context, off, _) => _strip(off, w, cx),
                ),
              ),
            // Where the search stands, under the middle place.
            Positioned(left: 16, right: 16, top: _cy + 52, child: _caption(found)),
          ]);
        }),
      ),
    );
  }

  Widget _caption(bool found) {
    if (widget.paused && !found) return Center(child: Text('No one yet', style: AppText.small(color: Colors.white.withValues(alpha: 0.65), w: FontWeight.w600)));
    if (!found) return Center(child: Text('Searching…', key: const Key('match-caption'), style: AppText.small(color: Colors.white.withValues(alpha: 0.75), w: FontWeight.w600)));
    return Opacity(
      opacity: (_glow * 1.4).clamp(0.0, 1.0),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(widget.opponentName, key: const Key('match-opponent-name'), maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: AppText.heading(17, color: Colors.white).copyWith(height: 1.15)),
        if (widget.opponentSub.isNotEmpty) Text(widget.opponentSub, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: AppText.caption(color: Colors.white.withValues(alpha: 0.7))),
      ]),
    );
  }

  Widget _strip(double off, double w, double cx) {
    final first = ((off - cx - _slotW) / _slotW).floor();
    final last = ((off + (w - cx) + _slotW) / _slotW).ceil();
    final children = <Widget>[];
    for (var k = first; k <= last; k++) {
      final person = _personAt(k);
      if (person == null) continue;
      final x = cx + (k * _slotW - off); // this circle's centre
      final dist = (x - cx).abs() / _slotW; // 0 in the middle, 1 one slot away
      final near = math.exp(-dist * dist * 1.4); // 1 in the middle, falls off smoothly
      final isOpponent = widget.matched && k == _target;
      final scale = 0.74 + 0.5 * near;
      // Fades at both ends of the strip, so circles come and go softly instead of being cut off.
      final edge = ((w / 2 - (x - cx).abs()) / (_slotW * 0.9)).clamp(0.0, 1.0);
      final fade = (0.32 + 0.68 * near) * edge;
      children.add(Positioned(
        left: x - _slotW / 2,
        top: _cy - _circle / 2 - 6,
        width: _slotW,
        child: Opacity(
          opacity: fade.clamp(0.0, 1.0),
          child: Transform.scale(
            scale: scale,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Avatar(person.name, size: _circle, color: AppColors.primary.withValues(alpha: 0.55), fg: Colors.white, imageUrl: person.picture),
              const SizedBox(height: 6),
              // Names under the small circles are short; the opponent is named in full in the caption below.
              if (!isOpponent)
                Text(person.name, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: AppText.caption(color: Colors.white.withValues(alpha: 0.85), w: FontWeight.w600)),
            ]),
          ),
        ),
      ));
    }
    return Stack(clipBehavior: Clip.hardEdge, children: children);
  }
}

/// The learner themself, at the top of the stage: picture, name and XP. No outline, no glow.
class _Me extends StatelessWidget {
  const _Me({required this.name, required this.sub, required this.picture});
  final String name, sub, picture;

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        Avatar(name, size: 64, color: AppColors.primary, fg: Colors.white, imageUrl: picture),
        const SizedBox(height: 6),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 260),
          child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: AppText.heading(16, color: Colors.white)),
        ),
        if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: AppText.caption(color: Colors.white.withValues(alpha: 0.65))),
      ]);
}

/// The quiet ring shown when there is nobody to flow past: a person glyph and a slowly sweeping arc.
class _ScanSlot extends StatefulWidget {
  const _ScanSlot({required this.animate});
  final bool animate;

  @override
  State<_ScanSlot> createState() => _ScanSlotState();
}

class _ScanSlotState extends State<_ScanSlot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));

  @override
  void initState() {
    super.initState();
    if (widget.animate) _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 96,
        height: 96,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, _) => CustomPaint(
            painter: _ScanRingPainter(_c.value),
            child: Center(child: Opacity(opacity: 0.45 + 0.25 * math.sin(_c.value * 2 * math.pi), child: const Sym('person', size: 44, color: Colors.white))),
          ),
        ),
      );
}

class _ScanRingPainter extends CustomPainter {
  _ScanRingPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size s) {
    final c = s.center(Offset.zero);
    final r = s.width / 2 - 3;
    canvas.drawCircle(c, r, Paint()..style = PaintingStyle.fill..color = Colors.white.withValues(alpha: 0.06));
    canvas.drawCircle(c, r, Paint()..style = PaintingStyle.stroke..strokeWidth = 2.5..color = Colors.white.withValues(alpha: 0.18));
    canvas.drawArc(Rect.fromCircle(center: c, radius: r), t * 2 * math.pi, math.pi / 2, false, Paint()..style = PaintingStyle.stroke..strokeWidth = 4..strokeCap = StrokeCap.round..color = AppColors.yellow);
  }

  @override
  bool shouldRepaint(_ScanRingPainter o) => o.t != t;
}

/// Soft pulses spreading from the middle of the strip while the search runs.
class _Rings extends StatefulWidget {
  const _Rings({required this.cx, required this.cy, required this.animate});
  final double cx, cy;
  final bool animate;

  @override
  State<_Rings> createState() => _RingsState();
}

class _RingsState extends State<_Rings> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 3000));

  @override
  void initState() {
    super.initState();
    if (widget.animate) _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: AnimatedBuilder(animation: _c, builder: (_, _) => CustomPaint(painter: _RingsPainter(_c.value, Offset(widget.cx, widget.cy)))),
      );
}

class _RingsPainter extends CustomPainter {
  _RingsPainter(this.t, this.center);
  final double t;
  final Offset center;

  @override
  void paint(Canvas canvas, Size s) {
    final maxR = math.min(s.width / 2, 170.0);
    for (var i = 0; i < 3; i++) {
      final k = (t + i / 3) % 1;
      final r = 52 + (maxR - 52) * k;
      canvas.drawCircle(center, r, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.6..color = AppColors.yellow.withValues(alpha: 0.2 * (1 - k)));
    }
  }

  @override
  bool shouldRepaint(_RingsPainter o) => o.t != t || o.center != center;
}
