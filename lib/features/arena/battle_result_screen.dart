import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../core/constants/assets.dart';
import '../../core/motion/motion.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/media.dart';
import '../../core/widgets/sym.dart';
import '../../state/app_state.dart';
import '../../state/battle_state.dart';
import '../../state/progress_state.dart';

enum BattleOutcome { win, loss, draw }

/// What the result screen shows, worked out only from the finished [BattleState] (nothing is made up here).
class BattleResultView {
  BattleResultView(this.s) {
    final tie = s.myScore == s.oppScore;
    outcome = s.online
        ? switch (s.outcome) { 'win' => BattleOutcome.win, 'draw' => BattleOutcome.draw, _ => BattleOutcome.loss }
        : (tie ? BattleOutcome.draw : (s.myScore > s.oppScore ? BattleOutcome.win : BattleOutcome.loss));
  }
  final BattleState s;
  late final BattleOutcome outcome;

  int get rounds => s.results.length;
  int get correct => s.results.where((r) => r.meCorrect == true).length;
  int get incorrect => rounds - correct;

  /// 0..1, or null when no round was played.
  double? get accuracy => rounds == 0 ? null : correct / rounds;

  /// Time from the first question to the verdict, when both moments were recorded.
  Duration? get duration => s.startedAt != null && s.finishedAt != null ? s.finishedAt!.difference(s.startedAt!) : null;

  static String clock(Duration d) {
    final m = d.inMinutes;
    final sec = d.inSeconds % 60;
    return m > 0 ? '${m}m ${sec.toString().padLeft(2, '0')}s' : '${d.inSeconds}s';
  }
}

class _Theme {
  const _Theme(this.colors, this.accent, this.title, this.badge, this.icon);
  final List<Color> colors;
  final Color accent;
  final String title;
  final String badge;
  final String icon;

  static const win = _Theme([Color(0xFF021F17), Color(0xFF064E3B), Color(0xFF0B7A55)], Color(0xFF5EEAD4), 'YOU WON!', 'WINNER', 'workspace_premium');
  static const loss = _Theme([Color(0xFF1F060B), Color(0xFF5C1020), Color(0xFF9B1C31)], Color(0xFFFF8A9B), 'YOU LOST!', 'DEFEATED', 'gavel');
  static const draw = _Theme([Color(0xFF150D33), Color(0xFF2F1B6B), Color(0xFF5B3FD9)], Color(0xFFFFC83D), "IT'S A DRAW!", 'DRAW', 'balance');

  static _Theme of(BattleOutcome o) => switch (o) { BattleOutcome.win => win, BattleOutcome.loss => loss, BattleOutcome.draw => draw };
}

/// Result of a battle: a dark, themed screen for a win, a loss and a draw.
class BattleVerdictScreen extends ConsumerStatefulWidget {
  const BattleVerdictScreen({super.key});

  @override
  ConsumerState<BattleVerdictScreen> createState() => _VerdictState();
}

class _VerdictState extends ConsumerState<BattleVerdictScreen> {
  late final BattleState? b = ref.read(battleProvider);

  @override
  void initState() {
    super.initState();
    final s = b;
    if (s == null) return;
    final v = BattleResultView(s);
    if (v.outcome == BattleOutcome.win) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) playFx(ref, Fx.gavel);
      });
      // A practice match pays nothing and never changes weekly XP or rankings. A real match was paid (or not) by
      // the backend, whose totals the controller has already read back.
      if (!s.bot) Future.microtask(() => ref.read(progressProvider.notifier).battleWon());
    }
  }

  void _leave(String route) {
    ref.read(battleProvider.notifier).clear();
    context.go(route);
  }

  void _rematch(BattleState s) {
    final n = ref.read(battleProvider.notifier);
    (s.online || s.bot) ? n.findOnline(s.topic) : n.findMatch(s.topic);
    context.pushReplacement(R.battleMatch);
  }

  @override
  Widget build(BuildContext context) {
    final s = b;
    if (s == null) {
      return Scaffold(
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('No battle found', style: AppText.heading(20, color: context.p.ink)),
            const SizedBox(height: 12),
            AppButton('Back to Arena', expand: false, onPressed: () => context.go(R.arena)),
          ]),
        ),
      );
    }
    final v = BattleResultView(s);
    final t = _Theme.of(v.outcome);
    final me = ref.watch(userProvider);
    final calm = reducedMotion(context);
    Widget later(int ms, Widget w) => calm ? w : w.animate(delay: Duration(milliseconds: ms)).fadeIn(duration: 300.ms).slideY(begin: 0.18, end: 0, curve: Curves.easeOutCubic);

    return Scaffold(
      backgroundColor: t.colors.first,
      body: Stack(children: [
        Positioned.fill(
          child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: t.colors))),
        ),
        if (!calm && v.outcome != BattleOutcome.loss) Positioned.fill(child: IgnorePointer(child: _Confetti(color: t.accent, gold: v.outcome == BattleOutcome.draw))),
        SafeArea(
          child: Column(children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                child: Column(children: [
                  _Hero(theme: t, outcome: v.outcome, calm: calm),
                  const SizedBox(height: 14),
                  _Headline(theme: t, calm: calm),
                  const SizedBox(height: 18),
                  later(500, _Scoreboard(view: v, theme: t, myName: me.name)),
                  if (v.outcome == BattleOutcome.loss) ...[
                    const SizedBox(height: 14),
                    later(800, Text('Keep practising. Your next victory is waiting!', textAlign: TextAlign.center, style: AppText.heading(16, color: Colors.white.withValues(alpha: 0.92)))),
                  ],
                  const SizedBox(height: 18),
                  later(900, _Stats(view: v, theme: t)),
                  const SizedBox(height: 12),
                  later(1050, _Rewards(view: v, theme: t)),
                ]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                AppButton(v.outcome == BattleOutcome.draw || v.outcome == BattleOutcome.win ? 'PLAY AGAIN' : 'REMATCH', kind: BtnKind.yellow, icon: 'replay', onPressed: () => _rematch(s)),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child: _GhostButton(label: 'BACK TO BATTLE', icon: 'swords', onTap: () => _leave(R.arena))),
                  const SizedBox(width: 10),
                  Expanded(child: _GhostButton(label: 'HOME', icon: 'home', onTap: () => _leave(R.home))),
                ]),
              ]),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _GhostButton extends StatelessWidget {
  const _GhostButton({required this.label, required this.icon, required this.onTap});
  final String label;
  final String icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        child: Material(
          color: Colors.white.withValues(alpha: 0.12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: Colors.white.withValues(alpha: 0.3))),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: SizedBox(
              height: 52,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Sym(icon, size: 20, color: Colors.white),
                const SizedBox(width: 6),
                Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.heading(13, color: Colors.white))),
              ]),
            ),
          ),
        ),
      );
}

class _Hero extends StatelessWidget {
  const _Hero({required this.theme, required this.outcome, required this.calm});
  final _Theme theme;
  final BattleOutcome outcome;
  final bool calm;

  @override
  Widget build(BuildContext context) {
    final glow = Container(
      width: 170,
      height: 170,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [theme.accent.withValues(alpha: 0.5), theme.accent.withValues(alpha: 0)]),
      ),
    );
    final icon = Container(
      width: 58,
      height: 58,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: outcome == BattleOutcome.loss ? const Color(0xFF3A0D16) : const Color(0xFFFFC83D),
        border: Border.all(color: Colors.white, width: 3),
        boxShadow: [BoxShadow(color: theme.accent.withValues(alpha: 0.6), blurRadius: 18)],
      ),
      child: Sym(theme.icon, size: 30, color: outcome == BattleOutcome.loss ? theme.accent : const Color(0xFF3B2A00), fill: true),
    );
    Widget body = SizedBox(
      width: 190,
      height: 190,
      child: Stack(alignment: Alignment.center, children: [
        if (calm) glow else glow.animate(onPlay: (c) => c.repeat(reverse: true)).scale(begin: const Offset(0.92, 0.92), end: const Offset(1.08, 1.08), duration: 1800.ms, curve: Curves.easeInOut),
        Pic(outcome == BattleOutcome.win ? Img.owlCelebrate : Img.owlThink, size: 138),
        Positioned(bottom: 4, right: 14, child: calm ? icon : icon.animate(delay: 350.ms).scale(begin: const Offset(0, 0), duration: 450.ms, curve: Curves.elasticOut)),
      ]),
    );
    if (!calm) body = body.animate().fadeIn(duration: 250.ms).scale(begin: const Offset(0.7, 0.7), duration: 500.ms, curve: Curves.easeOutBack);
    return body;
  }
}

class _Headline extends StatelessWidget {
  const _Headline({required this.theme, required this.calm});
  final _Theme theme;
  final bool calm;

  @override
  Widget build(BuildContext context) {
    final title = FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(theme.title, style: AppText.display(color: Colors.white).copyWith(fontSize: 40, letterSpacing: 1.2, shadows: [Shadow(color: theme.accent.withValues(alpha: 0.7), blurRadius: 18)])),
    );
    final badge = Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      decoration: BoxDecoration(color: theme.accent.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(99), border: Border.all(color: theme.accent, width: 1.5)),
      child: Text(theme.badge, style: AppText.heading(12, color: theme.accent).copyWith(letterSpacing: 2)),
    );
    return Column(children: [
      calm ? title : title.animate(delay: 200.ms).fadeIn(duration: 200.ms).scale(begin: const Offset(1.3, 1.3), end: const Offset(1, 1), duration: 380.ms, curve: Curves.easeOutCubic),
      const SizedBox(height: 8),
      calm ? badge : badge.animate(delay: 450.ms).fadeIn(duration: 300.ms).slideY(begin: 0.4, end: 0),
    ]);
  }
}

class _Scoreboard extends StatelessWidget {
  const _Scoreboard({required this.view, required this.theme, required this.myName});
  final BattleResultView view;
  final _Theme theme;
  final String myName;

  @override
  Widget build(BuildContext context) {
    final s = view.s;
    final o = view.outcome;
    // The leading side is highlighted: on a win the player's score, on a defeat the opponent's winning score.
    final meLead = o == BattleOutcome.win;
    final oppLead = o == BattleOutcome.loss;
    final draw = o == BattleOutcome.draw;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(22), border: Border.all(color: Colors.white.withValues(alpha: 0.18))),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: _Side(name: myName.isEmpty ? 'You' : myName, tag: 'YOU', score: s.myScore, highlight: meLead || draw, theme: theme)),
        Padding(padding: const EdgeInsets.only(top: 34), child: Text('VS', style: AppText.heading(14, color: Colors.white.withValues(alpha: 0.6)).copyWith(letterSpacing: 2))),
        Expanded(child: _Side(name: s.opponent.name, tag: s.online ? 'OPPONENT' : (s.bot ? 'OPPONENT' : 'PRACTICE'), score: s.oppScore, highlight: oppLead || draw, theme: theme)),
      ]),
    );
  }
}

class _Side extends StatelessWidget {
  const _Side({required this.name, required this.tag, required this.score, required this.highlight, required this.theme});
  final String name;
  final String tag;
  final int score;
  final bool highlight;
  final _Theme theme;

  @override
  Widget build(BuildContext context) {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Container(
        decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: highlight ? [BoxShadow(color: theme.accent.withValues(alpha: 0.7), blurRadius: 16)] : null),
        child: Avatar(name, size: 54, ring: highlight, color: Colors.white.withValues(alpha: 0.18), fg: Colors.white),
      ),
      const SizedBox(height: 8),
      Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: AppText.heading(14, color: Colors.white)),
      Text(tag, style: AppText.caption(color: Colors.white.withValues(alpha: 0.6))),
      const SizedBox(height: 6),
      CountUp(
        to: score,
        delay: const Duration(milliseconds: 600),
        duration: const Duration(milliseconds: 800),
        builder: (_, n) => Text('$n', style: AppText.display(color: highlight ? theme.accent : Colors.white.withValues(alpha: 0.7)).copyWith(fontSize: highlight ? 44 : 34, shadows: highlight ? [Shadow(color: theme.accent.withValues(alpha: 0.8), blurRadius: 14)] : null)),
      ),
    ]);
  }
}

class _Stats extends StatelessWidget {
  const _Stats({required this.view, required this.theme});
  final BattleResultView view;
  final _Theme theme;

  @override
  Widget build(BuildContext context) {
    if (view.rounds == 0) return const SizedBox.shrink();
    final acc = view.accuracy!;
    final items = <(String, String, String)>[
      ('check', '${view.correct}', 'Correct'),
      ('close', '${view.incorrect}', 'Incorrect'),
      ('target', '${(acc * 100).round()}%', 'Accuracy'),
      if (view.duration != null) ('timer', BattleResultView.clock(view.duration!), 'Duration'),
    ];
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 10,
      runSpacing: 10,
      children: [for (final i in items) _StatTile(icon: i.$1, value: i.$2, label: i.$3, theme: theme)],
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.icon, required this.value, required this.label, required this.theme});
  final String icon;
  final String value;
  final String label;
  final _Theme theme;

  @override
  Widget build(BuildContext context) {
    final w = (MediaQuery.sizeOf(context).width - 40 - 10) / 2;
    return Container(
      width: w.clamp(120, 220),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white.withValues(alpha: 0.14))),
      child: Row(children: [
        Sym(icon, size: 22, color: theme.accent),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: AppText.heading(18, color: Colors.white))),
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.caption(color: Colors.white.withValues(alpha: 0.65))),
          ]),
        ),
      ]),
    );
  }
}

class _Rewards extends StatelessWidget {
  const _Rewards({required this.view, required this.theme});
  final BattleResultView view;
  final _Theme theme;

  @override
  Widget build(BuildContext context) {
    final s = view.s;
    final muted = AppText.small(color: Colors.white.withValues(alpha: 0.7));
    if (!s.online) return Text(s.bot ? 'No XP, no ranking for this match' : 'Practice match · no XP, no ranking', textAlign: TextAlign.center, style: muted);
    // Only what the backend actually paid for this match is shown.
    if (s.earnedXp <= 0 && s.earnedCoins <= 0) return Text('No rewards were paid for this match.', textAlign: TextAlign.center, style: muted);
    return Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 8, children: [
      if (s.earnedXp > 0) _Reward(icon: const Sym('bolt', size: 20, color: Color(0xFF3B2A00), fill: true), text: '+${s.earnedXp} XP'),
      if (s.earnedCoins > 0) _Reward(icon: const Pic(Img.coin, size: 22), text: '+${s.earnedCoins} coins'),
    ]);
  }
}

class _Reward extends StatelessWidget {
  const _Reward({required this.icon, required this.text});
  final Widget icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(color: const Color(0xFFFFC83D), borderRadius: BorderRadius.circular(99)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [icon, const SizedBox(width: 6), Text(text, style: AppText.heading(15, color: const Color(0xFF3B2A00)))]),
      );
}

/// A light shower of confetti that plays once and fades away.
class _Confetti extends StatefulWidget {
  const _Confetti({required this.color, required this.gold});
  final Color color;
  final bool gold;

  @override
  State<_Confetti> createState() => _ConfettiState();
}

class _ConfettiState extends State<_Confetti> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 4))..forward();
  final _rng = math.Random(7);
  late final List<_Piece> _pieces = List.generate(34, (_) => _Piece(_rng));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = [widget.color, const Color(0xFFFFC83D), Colors.white, if (!widget.gold) const Color(0xFF34D399)];
    return AnimatedBuilder(animation: _c, builder: (_, _) => CustomPaint(painter: _ConfettiPainter(_pieces, _c.value, colors)));
  }
}

class _Piece {
  _Piece(math.Random r)
      : x = r.nextDouble(),
        delay = r.nextDouble() * 0.45,
        speed = 0.6 + r.nextDouble() * 0.5,
        size = 4 + r.nextDouble() * 5,
        spin = r.nextDouble() * 6,
        drift = (r.nextDouble() - 0.5) * 0.12,
        c = r.nextInt(4);
  final double x, delay, speed, size, spin, drift;
  final int c;
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.pieces, this.t, this.colors);
  final List<_Piece> pieces;
  final double t;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size s) {
    for (final p in pieces) {
      final k = ((t - p.delay) / (1 - p.delay)).clamp(0.0, 1.0);
      if (k <= 0) continue;
      final y = -20 + (s.height * 0.9) * k * p.speed;
      final x = s.width * (p.x + p.drift * math.sin(k * 8));
      final fade = k > 0.75 ? (1 - k) / 0.25 : 1.0;
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(p.spin + k * 7);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: p.size, height: p.size * 0.5), const Radius.circular(1.5)),
        Paint()..color = colors[p.c % colors.length].withValues(alpha: 0.85 * fade),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter o) => o.t != t;
}
