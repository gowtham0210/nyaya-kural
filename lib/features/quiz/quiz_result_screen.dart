import 'package:confetti/confetti.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/routes.dart';
import '../../core/constants/assets.dart';
import '../../core/motion/motion.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/effects.dart';
import '../../core/widgets/media.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/surfaces.dart';
import '../../core/widgets/sym.dart';
import '../../state/app_state.dart';
import '../../state/server_sync.dart' show serverSyncProvider;
import '../../state/league_state.dart';
import '../../state/lesson_pass.dart';
import '../../state/progress_state.dart';
import '../../state/quiz_state.dart';
import '../home/home_widgets.dart' show fmtNum;
import 'quiz_plans.dart' show launchQuiz;

const _milestones = {7, 14, 30, 50, 100};

class QuizResultScreen extends ConsumerStatefulWidget {
  const QuizResultScreen({super.key});

  @override
  ConsumerState<QuizResultScreen> createState() => _QuizResultState();
}

class _QuizResultState extends ConsumerState<QuizResultScreen> {
  late final ConfettiController confetti = ConfettiController(duration: const Duration(seconds: 2));
  int rankBefore = 8;
  int streakBefore = 0;
  bool committed = false;

  @override
  void initState() {
    super.initState();
    rankBefore = ref.read(myRankProvider);
    streakBefore = ref.read(userProvider).streak;
    Future.microtask(() {
      if (!mounted || committed) return;
      committed = true;
      final q = ref.read(quizProvider);
      if (q == null) return;
      ref.read(quizProvider.notifier).commit();
      if (q.isLesson ? q.passed : (q.total > 0 && q.correct / q.total >= 0.6)) confetti.play();
      if (ref.read(settingsProvider).haptics) HapticFeedback.mediumImpact();
      final now = ref.read(userProvider).streak;
      if (now > streakBefore && _milestones.contains(now)) {
        Future.delayed(const Duration(milliseconds: 2600), () {
          if (!mounted) return;
          playFx(ref, Fx.unlock);
          showStreakMilestone(context, now);
        });
      }
    });
  }

  @override
  void dispose() {
    confetti.dispose();
    super.dispose();
  }

  void _done() {
    final back = ref.read(quizProvider)?.config.backRoute ?? R.home;
    ref.read(quizProvider.notifier).clear();
    if (back == R.home || back == R.practice) {
      context.go(back);
    } else {
      context.canPop() ? context.pop() : context.go(R.home);
      // Ensure we land on a sensible screen if the stack was replaced.
    }
  }

  /// Starts the same lesson again. The quiz screen replaces this one, so Back from it returns to where the lesson began.
  void _retry() {
    final cfg = ref.read(quizProvider)?.config;
    if (cfg == null) return;
    launchQuiz(context, ref, cfg, replace: true);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(quizProvider);
    final p = context.p;
    if (s == null) {
      return Scaffold(body: EmptyState(title: 'Nothing to show', action: 'Go to Home', onAction: () => context.go(R.home)));
    }
    final user = ref.watch(userProvider);
    final rank = ref.watch(myRankProvider);
    // A lesson is judged by the pass mark (50% of its marks); every other quiz keeps the old 60% "went well" feel.
    final good = s.isLesson ? s.passed : (s.total > 0 && s.correct / s.total >= 0.6);
    final mistakes = ref.watch(progressProvider).mistakes.where((m) => s.records.any((r) => r.questionId == m.questionId && !r.correct)).toList();
    final c = ref.watch(contentProvider);
    final up = (rankBefore - rank).clamp(0, 30);

    return Scaffold(
      body: SafeArea(
        child: Stack(
          alignment: Alignment.topCenter,
          children: [
            Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    child: Column(
                      children: [
                        Pic(good ? Img.owlCelebrate : Img.owlThink, size: 150).animate().scale(begin: const Offset(0.8, 0.8), curve: Curves.easeOutBack, duration: 450.ms),
                        Text(s.isLesson && !good ? 'Not passed yet' : (good ? 'Lesson complete!' : 'Tricky topic, ${user.firstName}'), style: AppText.display(color: p.ink).copyWith(fontSize: 28)),
                        const SizedBox(height: 4),
                        Text(s.isLesson && !good ? 'The next level opens when you reach the pass mark. Try this one again.' : (good ? s.config.chip : 'Most people slip here. Fix it now while it is fresh.'), textAlign: TextAlign.center, style: AppText.small(color: p.muted, w: FontWeight.w400)),
                        if (s.isLesson) ...[const SizedBox(height: 14), _PassCard(s)],
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            Expanded(child: good ? StatTile(value: '${s.correct}/${s.total}', label: 'Correct', color: AppColors.mint, fg: AppColors.ink, countTo: s.correct, suffix: '/${s.total}', countDelay: const Duration(milliseconds: 200)) : StatTile(value: '${s.correct}/${s.total}', label: 'Correct', countTo: s.correct, suffix: '/${s.total}', countDelay: const Duration(milliseconds: 200))),
                            const SizedBox(width: 8),
                            Expanded(child: StatTile(value: '+${s.totalXp}', label: 'XP earned', color: AppColors.yellow, fg: AppColors.ink, countTo: s.totalXp, prefix: '+', countDelay: const Duration(milliseconds: 320))),
                            const SizedBox(width: 8),
                            Expanded(child: StatTile(value: '${user.streak}', label: good ? 'Day streak' : 'Streak safe', color: AppColors.primary, fg: Colors.white, icon: FlameIcon(size: 22, igniteAfter: user.streak > streakBefore ? const Duration(milliseconds: 450) : null), countTo: user.streak, countFrom: streakBefore, roll: true, countDelay: const Duration(milliseconds: 900))),
                          ],
                        ),
                        const SizedBox(height: 14),
                        if (good) ...[
                          AppCard(
                            child: Column(
                              children: [
                                _Row('${s.correct} correct × ${s.config.xpPerCorrect}', '${s.baseXp} XP', p, n: s.baseXp, delay: 1100),
                                if (s.comboXp > 0) _Row('Combo bonus (${s.maxCombo} in a row)', '+${s.comboXp} XP', p, n: s.comboXp, prefix: '+', delay: 1200),
                                if (s.dailyBonus > 0) _Row('Daily goal complete', '+${s.dailyBonus} XP', p, n: s.dailyBonus, prefix: '+', delay: 1300),
                                Divider(color: p.divider),
                                _Row('Total', '${s.totalXp} XP', p, bold: true, n: s.totalXp, delay: 1450, long: true),
                              ],
                            ),
                          ),
                          if (ref.watch(noDemoDataProvider) && !ref.read(serverSyncProvider.notifier).serverRewards)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text('XP is saved on this device only. The server does not confirm rewards yet.', textAlign: TextAlign.center, style: AppText.caption(color: p.muted, w: FontWeight.w500)),
                            ),
                          // Production shows a league card only when the server really ranks the learner.
                          if (ref.watch(showLeagueProvider)) ...[
                          const SizedBox(height: 10),
                          AppCard(
                            onTap: () => context.go(R.arena),
                            child: Row(
                              children: [
                                const LeagueBadge(LeagueTier.high, size: 42),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(up > 0 ? 'Up $up place${up == 1 ? '' : 's'} to #$rank' : 'You are #$rank', style: AppText.heading(16, color: p.ink)),
                                      Text(rank <= promotionZoneSize ? 'High Court League · promotion zone' : 'High Court League · ${fmtNum(user.weeklyXp)} XP this week', style: AppText.small(color: p.muted, w: FontWeight.w400)),
                                    ],
                                  ),
                                ),
                                if (up > 0)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                    decoration: BoxDecoration(color: AppColors.mint, borderRadius: BorderRadius.circular(999)),
                                    child: Row(mainAxisSize: MainAxisSize.min, children: [const Sym('arrow_upward', size: 14, color: Colors.white), Text('$up', style: AppText.heading(13, color: Colors.white))]),
                                  ),
                              ],
                            ),
                          ),
                          ],
                          if (mistakes.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            AppCard(
                              onTap: () => context.push(R.review),
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                              child: Row(children: [
                                const Pic(Img.reviewMistakes, size: 34),
                                const SizedBox(width: 12),
                                Expanded(child: Text('${mistakes.length} mistake${mistakes.length == 1 ? '' : 's'} saved for review', style: AppText.body(15, w: FontWeight.w600, color: p.ink))),
                                Text('Review', style: AppText.heading(14, w: FontWeight.w700, color: p.primary)),
                              ]),
                            ),
                          ],
                        ] else ...[
                          AppCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(children: [
                                  const Pic(Img.reviewMistakes, size: 30),
                                  const SizedBox(width: 10),
                                  Text('${mistakes.length} mistake${mistakes.length == 1 ? '' : 's'} saved', style: AppText.heading(16, color: p.ink)),
                                ]),
                                const SizedBox(height: 8),
                                for (final m in mistakes.take(4))
                                  Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 5),
                                    child: Row(children: [
                                      const StatusDot(AppColors.wrong),
                                      const SizedBox(width: 10),
                                      Expanded(child: Text(c.question(m.questionId)?.topic ?? '', style: AppText.body(14, w: FontWeight.w500, color: p.ink))),
                                      Text((c.question(m.questionId)?.refs.isNotEmpty ?? false) ? c.question(m.questionId)!.refs.first.replaceAll('Constitution ', '') : '', style: AppText.caption(color: p.muted, w: FontWeight.w500)),
                                    ]),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                          Pressable(
                            onTap: () => context.push(R.ask, extra: 'Give me a 2-minute recap of ${mistakes.map((m) => c.question(m.questionId)?.topic).whereType<String>().take(3).join(', ')}'),
                            child: Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(16)),
                              child: Row(children: [
                                const ClipOval(child: Pic(Img.owlAvatar, size: 40)),
                                const SizedBox(width: 12),
                                Expanded(child: Text('Want a 2-minute recap of these from Senior?', style: AppText.body(14, w: FontWeight.w600, color: Colors.white))),
                                const Sym('arrow_forward', size: 22, color: Colors.white),
                              ]),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                  child: Column(
                    children: [
                      if (good)
                        AppButton('Continue', onPressed: _done)
                      else if (s.isLesson) ...[
                        // A failed level can be tried again straight away; nothing is unlocked and nothing is lost.
                        AppButton('Retry level', icon: 'replay', onPressed: _retry),
                        if (mistakes.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          AppButton('Review ${mistakes.length} mistake${mistakes.length == 1 ? '' : 's'}', kind: BtnKind.outline, height: 48, onPressed: () => context.push(R.review)),
                        ],
                        TextLink('Back to the path', onTap: _done),
                      ] else ...[
                        AppButton(mistakes.isEmpty ? 'Continue' : 'Review ${mistakes.length} mistake${mistakes.length == 1 ? '' : 's'}', onPressed: mistakes.isEmpty ? _done : () => context.push(R.review)),
                        TextLink('Continue to Home', onTap: _done),
                      ],
                      if (good) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            // "Share result" is switched off until the app has real public result links.
                            Expanded(child: AppButton('Challenge', kind: BtnKind.outline, height: 48, iconWidget: const Sym('sports_mma', size: 20),  onPressed: () => context.push(R.battle))),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            ConfettiWidget(confettiController: confetti, blastDirectionality: BlastDirectionality.explosive, numberOfParticles: 24, gravity: 0.25, colors: const [AppColors.yellow, AppColors.primary, AppColors.mint, AppColors.coral]),
          ],
        ),
      ),
    );
  }
}

/// Lesson result: the learner's marks, the pass mark and the verdict.
class _PassCard extends StatelessWidget {
  const _PassCard(this.s);
  final QuizState s;

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    final ok = s.passed;
    return AppCard(
      key: const Key('lesson-pass-card'),
      color: ok ? (p.dark ? const Color(0xFF14382C) : AppColors.mintWash) : (p.dark ? const Color(0xFF3A1F27) : AppColors.coralWash),
      child: Column(children: [
        Row(children: [
          Sym(ok ? 'check_circle' : 'info', size: 22, color: ok ? AppColors.mint : AppColors.coral, fill: true),
          const SizedBox(width: 8),
          Expanded(child: Text(ok ? 'Passed' : 'Not passed', style: AppText.heading(16, color: p.ink))),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: Text('Your score', style: AppText.body(14, color: p.muted))),
          Text('${s.marksScored} / ${s.marksAvailable}', key: const Key('lesson-score'), style: AppText.heading(15, color: p.ink)),
        ]),
        const SizedBox(height: 4),
        Row(children: [
          Expanded(child: Text('Needed to pass ($lessonPassPercent%)', style: AppText.body(14, color: p.muted))),
          Text('${s.marksRequired} / ${s.marksAvailable}', key: const Key('lesson-required'), style: AppText.heading(15, color: p.ink)),
        ]),
      ]),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.l, this.r, this.p, {this.bold = false, this.n, this.prefix = '', this.delay = 0, this.long = false});
  final String l;
  final String r;
  final Palette p;
  final bool bold;

  /// When set, the amount counts up to [n] (shown as prefix + n + " XP").
  final int? n;
  final String prefix;

  /// Reveal time in ms from the screen opening.
  final int delay;
  final bool long;

  @override
  Widget build(BuildContext context) {
    final style = AppText.heading(14, w: FontWeight.w700, color: bold ? p.primary : p.ink);
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        Expanded(child: Text(l, style: AppText.body(14, w: bold ? FontWeight.w700 : FontWeight.w500, color: bold ? p.ink : p.muted))),
        n == null
            ? Text(r, style: style)
            : CountUp(to: n!, delay: Duration(milliseconds: delay), duration: Duration(milliseconds: long ? 600 : 450), builder: (_, v) => Text('$prefix$v XP', style: style)),
      ]),
    );
    if (n == null || reducedMotion(context)) return row;
    return row.animate(delay: Duration(milliseconds: delay)).fadeIn(duration: 260.ms).slideY(begin: 0.25, end: 0, curve: Curves.easeOutCubic);
  }
}

/// Calm milestone moment for 7, 14, 30, 50 and 100 day streaks.
void showStreakMilestone(BuildContext context, int days) {
  showDialog<void>(
    context: context,
    builder: (ctx) {
      final p = ctx.p;
      final dots = days >= 7 ? 7 : days;
      return Dialog(
        backgroundColor: p.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const FlameIcon(size: 84, igniteAfter: Duration(milliseconds: 150)),
            const SizedBox(height: 14),
            Text('$days-day streak', style: AppText.h1(color: p.ink).copyWith(fontSize: 24)),
            const SizedBox(height: 4),
            Text('You have studied $days days in a row. Keep it going.', textAlign: TextAlign.center, style: AppText.small(color: p.muted, w: FontWeight.w400)),
            const SizedBox(height: 16),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (var i = 0; i < dots; i++)
                Container(
                  width: 28,
                  height: 28,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  decoration: const BoxDecoration(color: AppColors.coral, shape: BoxShape.circle),
                  child: AnimatedCheck(size: 28, color: Colors.white, stroke: 2.4, delay: Duration(milliseconds: 500 + i * 90)),
                ),
            ]),
            const SizedBox(height: 20),
            AppButton('Continue', onPressed: () => Navigator.pop(ctx)),
          ]),
        ),
      );
    },
  );
}
