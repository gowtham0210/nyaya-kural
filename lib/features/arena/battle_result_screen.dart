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
        ? switch (s.outcome) {
            'win' => BattleOutcome.win,
            'draw' => BattleOutcome.draw,
            _ => BattleOutcome.loss,
          }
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

/// The wording of each outcome. A battle ends like a judgment: the result is told in words and a small icon, not by colour,
/// so a win, a loss and a draw all sit in the same calm layout.
class _Words {
  const _Words(this.title, this.line, this.icon);
  final String title;
  final String line;
  final String icon;

  static const win = _Words('You won', 'Judgment in your favour', 'workspace_premium');
  static const loss = _Words('Case adjourned', 'Review it, then come back stronger', 'balance');
  static const draw = _Words('Matter settled', 'Equal scores. Well argued by both', 'handshake');

  static _Words of(BattleOutcome o) => switch (o) {
    BattleOutcome.win => win,
    BattleOutcome.loss => loss,
    BattleOutcome.draw => draw,
  };
}

/// Result of a battle, in the app's own light/dark palette: a white scorecard, plain stat rows and the usual buttons.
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
    if (s.bot) {
      Future.microtask(() => ref.read(battleProvider.notifier).payBotMatch(v.outcome.name));
    }
    if (v.outcome == BattleOutcome.win) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) playFx(ref, Fx.gavel);
      });
      // A real match was paid (or not) by the backend, whose totals the controller has already read back. A bot
      // match is paid on this device by payBotMatch above (which also counts the win).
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
    final p = context.p;
    final s = ref.watch(battleProvider) ?? b;
    if (s == null) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('No battle found', style: AppText.heading(20, color: p.ink)),
              const SizedBox(height: 12),
              AppButton('Back to Arena', expand: false, onPressed: () => context.go(R.arena)),
            ],
          ),
        ),
      );
    }
    final v = BattleResultView(s);
    final w = _Words.of(v.outcome);
    final me = ref.watch(userProvider);
    final calm = reducedMotion(context);
    Widget later(int ms, Widget c) => calm
        ? c
        : c.animate(delay: Duration(milliseconds: ms)).fadeIn(duration: 300.ms).slideY(begin: 0.12, end: 0, curve: Curves.easeOutCubic);

    return Scaffold(
      backgroundColor: p.bg,
      body: Stack(
        children: [
          if (!calm && v.outcome != BattleOutcome.loss)
            Positioned.fill(
              child: IgnorePointer(child: _Confetti(color: p.primary, gold: v.outcome == BattleOutcome.draw)),
            ),
          SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
                    child: Column(
                      children: [
                        later(0, _Hero(outcome: v.outcome)),
                        const SizedBox(height: 10),
                        later(150, Text(w.title, key: const Key('battle-result-title'), textAlign: TextAlign.center, style: AppText.display(color: p.ink).copyWith(fontSize: 32))),
                        const SizedBox(height: 4),
                        later(250, Text(w.line, textAlign: TextAlign.center, style: AppText.small(color: p.muted, w: FontWeight.w500))),
                        const SizedBox(height: 18),
                        later(400, _Scoreboard(view: v, myName: me.name, myPicture: me.pictureUrl)),
                        const SizedBox(height: 12),
                        later(600, _Stats(view: v)),
                        const SizedBox(height: 14),
                        later(800, _Rewards(view: v)),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // The two actions side by side, the same height, so the screen is shorter and nothing is left to scroll to.
                      Row(
                        children: [
                          Expanded(child: AppButton(v.outcome == BattleOutcome.loss ? 'Rematch' : 'Play again', key: const Key('battle-play-again'), icon: 'replay', height: 52, onPressed: () => _rematch(s))),
                          const SizedBox(width: 10),
                          Expanded(child: AppButton('Back to Arena', key: const Key('battle-back-arena'), kind: BtnKind.outline, icon: 'swords', height: 52, onPressed: () => _leave(R.arena))),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The owl, with a small icon for the outcome: a crown for a win, scales for a loss, a handshake for a draw.
class _Hero extends StatelessWidget {
  const _Hero({required this.outcome});
  final BattleOutcome outcome;

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    final w = _Words.of(outcome);
    return SizedBox(
      width: 120,
      height: 112,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: 104,
            height: 104,
            decoration: BoxDecoration(shape: BoxShape.circle, color: p.primaryTint),
            clipBehavior: Clip.antiAlias,
            child: Pic(outcome == BattleOutcome.win ? Img.owlCelebrate : Img.owlThink, size: 104),
          ),
          Positioned(
            bottom: 0,
            right: 6,
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.yellow, border: Border.all(color: p.bg, width: 3)),
              child: Sym(w.icon, size: 19, color: const Color(0xFF3B2A00), fill: true),
            ),
          ),
        ],
      ),
    );
  }
}

/// Both players, the score between them, and a WINNER tag under whoever won (nobody on a draw).
class _Scoreboard extends StatelessWidget {
  const _Scoreboard({required this.view, required this.myName, this.myPicture = ''});
  final BattleResultView view;
  final String myName;
  final String myPicture;

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    final s = view.s;
    final o = view.outcome;
    final meWon = o == BattleOutcome.win;
    final oppWon = o == BattleOutcome.loss;
    Widget score(int n, bool lead) => CountUp(
      to: n,
      delay: const Duration(milliseconds: 500),
      duration: const Duration(milliseconds: 700),
      builder: (_, v) => Text('$v', style: AppText.display(color: lead || o == BattleOutcome.draw ? p.ink : p.muted).copyWith(fontSize: 36)),
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 18),
      decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(22), border: Border.all(color: p.border, width: 1.5)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The names get as much room as the score leaves them (and wrap to a second line), so a long username is read in full.
          Expanded(flex: 3, child: _Side(name: myName.isEmpty ? 'You' : myName, tag: 'You', winner: meWon, picture: myPicture)),
          Expanded(
            flex: 4,
            child: Padding(
              padding: const EdgeInsets.only(top: 0),
              // Shrinks a little on a narrow phone or with large text instead of overflowing.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Said in words, so two big numbers are never mistaken for a time or a ratio.
                    Text('SCORE', key: const Key('battle-score-label'), style: AppText.caption(color: p.muted).copyWith(fontWeight: FontWeight.w800, letterSpacing: 2)),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        score(s.myScore, meWon),
                        Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Text('–', style: AppText.display(color: p.muted).copyWith(fontSize: 30))),
                        score(s.oppScore, oppWon),
                      ],
                    ),
                    Text('points', style: AppText.caption(color: p.muted, w: FontWeight.w500)),
                  ],
                ),
              ),
            ),
          ),
          Expanded(flex: 3, child: _Side(name: s.opponent.name, tag: s.online || s.bot ? 'Opponent' : 'Practice', winner: oppWon, picture: s.opponent.avatarUrl)),
        ],
      ),
    );
  }
}

class _Side extends StatelessWidget {
  const _Side({required this.name, required this.tag, required this.winner, this.picture = ''});
  final String name;
  final String tag;
  final bool winner;
  final String picture;

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Avatar(name, size: 56, imageUrl: picture),
        const SizedBox(height: 8),
        Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: AppText.heading(15, color: p.ink).copyWith(height: 1.15)),
        Text(tag, style: AppText.caption(color: p.muted)),
        const SizedBox(height: 6),
        SizedBox(
          height: 22,
          child: winner
              ? Container(
                  key: const Key('battle-winner'),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(color: AppColors.yellow, borderRadius: BorderRadius.circular(99)),
                  child: Text('WINNER', style: AppText.caption(color: const Color(0xFF3B2A00)).copyWith(fontWeight: FontWeight.w800, letterSpacing: 1)),
                )
              : null,
        ),
      ],
    );
  }
}

/// Plain label-and-value rows, like the Profile stats. Only what was really played is shown.
class _Stats extends StatelessWidget {
  const _Stats({required this.view});
  final BattleResultView view;

  @override
  Widget build(BuildContext context) {
    if (view.rounds == 0) return const SizedBox.shrink();
    final p = context.p;
    final rows = <(String, String, String)>[
      ('check', 'Correct', '${view.correct}'),
      ('close', 'Incorrect', '${view.incorrect}'),
      ('target', 'Accuracy', '${(view.accuracy! * 100).round()}%'),
      if (view.duration != null) ('timer', 'Duration', BattleResultView.clock(view.duration!)),
    ];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(20), border: Border.all(color: p.border, width: 1.5)),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: 1, color: p.divider),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(color: p.primaryTint, borderRadius: BorderRadius.circular(10)),
                    child: Sym(rows[i].$1, size: 17, color: p.primary),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text(rows[i].$2, style: AppText.body(14, color: p.muted))),
                  Text(rows[i].$3, style: AppText.heading(16, color: p.ink)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Rewards extends StatelessWidget {
  const _Rewards({required this.view});
  final BattleResultView view;

  @override
  Widget build(BuildContext context) {
    final s = view.s;
    final muted = AppText.small(color: context.p.muted);
    if (!s.online && !s.bot) return Text('Practice match · no XP, no ranking', textAlign: TextAlign.center, style: muted);
    // Only what the backend actually paid for this match is shown.
    if (s.earnedXp <= 0 && s.earnedCoins <= 0) {
      return Text('No rewards were paid for this match.', textAlign: TextAlign.center, style: muted);
    }
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 10,
      runSpacing: 8,
      children: [
        if (s.earnedXp > 0) _Reward(icon: const Sym('bolt', size: 20, color: Color(0xFF3B2A00), fill: true), text: '+${s.earnedXp} XP'),
        if (s.earnedCoins > 0) _Reward(icon: const Pic(Img.coin, size: 22), text: '+${s.earnedCoins} coins'),
      ],
    );
  }
}

class _Reward extends StatelessWidget {
  const _Reward({required this.icon, required this.text});
  final Widget icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
    decoration: BoxDecoration(color: AppColors.yellow, borderRadius: BorderRadius.circular(99)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        icon,
        const SizedBox(width: 6),
        Text(text, style: AppText.heading(15, color: const Color(0xFF3B2A00))),
      ],
    ),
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
    final colors = [widget.color, AppColors.yellow, const Color(0xFF8B7FD0), if (!widget.gold) AppColors.primaryTint];
    return AnimatedBuilder(
      animation: _c,
      builder: (_, _) => CustomPaint(painter: _ConfettiPainter(_pieces, _c.value, colors)),
    );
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
