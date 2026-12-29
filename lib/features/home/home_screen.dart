import 'dart:async';

import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/routes.dart';
import '../../core/app_env.dart';
import '../../core/constants/assets.dart';
import '../../core/l10n/strings.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/domain_widgets.dart';
import '../../core/widgets/feedback.dart';
import '../../core/widgets/effects.dart';
import '../../core/widgets/media.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/surfaces.dart';
import '../../core/widgets/sym.dart';
import '../../data/models/learning.dart';
import '../../data/remote/backend_auth.dart';
import '../../state/arena_server_state.dart';
import '../../state/app_state.dart';
import '../../state/daily_chest.dart';
import '../../state/server_sync.dart';
import '../../state/league_state.dart';
import '../../state/learning_path.dart';
import '../../state/progress_state.dart';
import '../discover/discover_widgets.dart';
import '../faq/faq_entry.dart';
import '../learn/lesson_sheet.dart';
import '../quiz/quiz_plans.dart';
import 'chest_countdown.dart';
import 'home_widgets.dart';
import 'reward_chest.dart';

enum HomeVariant { day1, streakRisk, goalDone, normal }

HomeVariant resolveHomeVariant(AppSettings s, Progress p, DateTime now) {
  switch (s.homeDemo) {
    case HomeDemo.day1:
      return HomeVariant.day1;
    case HomeDemo.streakRisk:
      return HomeVariant.streakRisk;
    case HomeDemo.goalDone:
      return HomeVariant.goalDone;
    case HomeDemo.normal:
      return HomeVariant.normal;
    case HomeDemo.auto:
      if (p.dailyQuizDone) return HomeVariant.goalDone;
      if (now.hour >= 18 && !p.activeToday) return HomeVariant.streakRisk;
      return HomeVariant.normal;
  }
}

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final prog = ref.watch(progressProvider);
    final user = ref.watch(userProvider);
    final c = ref.watch(contentProvider);
    final now = DateTime.now();
    final v = resolveHomeVariant(s, prog, now);
    final p = context.p;

    final greeting = now.hour < 12 ? 'Good morning' : (now.hour < 17 ? 'Good afternoon' : 'Good evening');

    final day1 = v == HomeVariant.day1;
    // The chapter the learner is on (the first one on day 1; the next one once a chapter is done).
    final chapter = continueChapter(c, day1 ? const {} : prog.completedLessons) ?? c.chapters.first;
    final subject = c.subject(chapter.subjectId)!;
    final done = day1 ? <String>{} : prog.completedLessons;

    void startLesson(Lesson l) => showLessonSheet(context, ref, l);

    final children = <Widget>[
      HeaderStats(
        leagueLocked: day1,
        streakAtRisk: v == HomeVariant.streakRisk,
        streakOverride: day1 ? 1 : null,
        coinsOverride: day1 ? 50 : null,
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(header: true, child: Text(day1 ? 'Welcome, ${user.firstName}' : '${context.t(greeting)}, ${user.firstName}', style: AppText.h1(color: p.ink).copyWith(fontSize: 26))),
            // Only the greeting: no exam name and no countdown (the real exam date is not known).
            if (day1) ...[
              const SizedBox(height: 2),
              Text('Day 1 of your journey. Nice first step.', style: AppText.bodyText(color: p.muted)),
            ],
          ],
        ),
      ),
      const SizedBox(height: 16),
    ];

    switch (v) {
      case HomeVariant.normal:
        children.addAll([
          _pad(DailyQuizHero(
            minutes: prog.minutesToday,
            goalMin: s.dailyGoalMin,
            title: c.todaysDailyQuiz()?.title ?? '5 questions on BNS and Constitution',
            xp: c.todaysDailyQuiz()?.xp ?? 50,
            onStart: () => launchQuiz(context, ref, QuizPlans.daily(c)),
          )),
          const SizedBox(height: 22),
          _pad(SectionHeader(context.t('Continue learning'), action: context.t('Full path'), onAction: () => context.go(R.path))),
          const SizedBox(height: 8),
          _pad(ContinueLearningCard(chapter: chapter, subject: subject, done: done, onStart: startLesson, onLesson: startLesson)),
          if (ref.watch(showLeagueProvider)) ...[
            const SizedBox(height: 14),
            _pad(const LeagueSnippet()),
          ],
          const SizedBox(height: 22),
          _pad(SectionHeader('Daily quests', trailingText: 'Resets in ${24 - now.hour}h')),
          const SizedBox(height: 8),
          _pad(const QuestsCard()),
        ]);
      case HomeVariant.streakRisk:
        children.addAll([
          _pad(_StreakRiskCard(streak: user.streak, stayOrders: prog.stayOrders, onSave: () => launchQuiz(context, ref, QuizPlans.daily(c)))),
          if (ref.watch(showLeagueProvider)) ...[
            const SizedBox(height: 14),
            _pad(_LeagueEndsCard()),
          ],
          const SizedBox(height: 22),
          _pad(SectionHeader(context.t('Continue learning'), action: context.t('Full path'), onAction: () => context.go(R.path))),
          const SizedBox(height: 8),
          _pad(ContinueLearningCard(chapter: chapter, subject: subject, done: done, onStart: startLesson, onLesson: startLesson)),
        ]);
      case HomeVariant.goalDone:
        children.addAll([
          _pad(_GoalDoneCard(streak: user.streak, xp: prog.xpToday, correct: prog.correctToday == 0 ? 4 : prog.correctToday, total: prog.questionsToday == 0 ? 5 : prog.questionsToday, chestOpen: prog.openedChest, onChest: () => _openChest(context, ref))),
          // Finishing the daily quiz does not finish the lesson path: it stays available.
          const SizedBox(height: 22),
          _pad(SectionHeader(context.t('Continue learning'), action: context.t('Full path'), onAction: () => context.go(R.path))),
          const SizedBox(height: 8),
          _pad(ContinueLearningCard(chapter: chapter, subject: subject, done: done, onStart: startLesson, onLesson: startLesson)),
          const SizedBox(height: 22),
          _pad(SectionHeader(context.t('Keep the momentum'))),
          const SizedBox(height: 8),
          _pad(_MomentumList()),
        ]);
      case HomeVariant.day1:
        children.addAll([
          _pad(_StartHereCard(lesson: chapter.lessons.first, onStart: () => startLesson(chapter.lessons.first))),
          const SizedBox(height: 16),
          _pad(_FirstWeekCard(done: prog.firstWin)),
        ]);
    }

    if (v != HomeVariant.day1) {
      final j = c.judgmentOfTheDay;
      children.addAll([
        if (j != null) ...[
          const SizedBox(height: 22),
          _pad(JudgmentOfDayCard(judgment: j, onRead: () => context.push(R.judgment(j.id)), onQuiz: () => launchQuiz(context, ref, QuizPlans.judgment(j)))),
        ],
        if (c.tips.isNotEmpty) ...[
          const SizedBox(height: 14),
          _pad(TipOfDayCard(tip: c.tips.first, onTap: () => context.push(R.tip(c.tips.first.id)))),
        ],
        const SizedBox(height: 22),
        // Home keeps only the two quick actions that are about today. Old to New law, mock tests and the law library live on
        // the Practice tab (Study tools, Exam prep and "Constitution and Indian laws"), so they are not repeated here.
        _pad(SectionHeader('Quick access', action: 'More practice', onAction: () => context.go(R.practice))),
        const SizedBox(height: 8),
        _pad(
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 1.32,
            children: [
              QuickTile(asset: Img.reviewMistakes, title: 'Review mistakes', subtitle: '${prog.toReview} waiting', onTap: () => context.push(R.review)),
              QuickTile(vs: true, title: '1v1 battle', subtitle: 'Find an opponent', onTap: () => context.push(R.battle)),
            ],
          ),
        ),
        if (AppEnv.legalFaqPreview) ...[
          const SizedBox(height: 14),
          _pad(const LegalFaqEntryCard()),
        ],
        if (c.feed.any((f) => f.court.isNotEmpty)) ...[
          const SizedBox(height: 22),
          _pad(LiveSectionHeader('Latest High Court updates', action: context.t('See all'), onAction: () => context.push(R.highCourt))),
          const SizedBox(height: 8),
          _pad(CourtUpdatesCarousel(items: c.feed.where((f) => f.court.isNotEmpty).take(4).toList())),
        ],
      ]);
    } else {
      children.addAll([
        const SizedBox(height: 16),
        _pad(_MeetSeniorCard()),
      ]);
    }
    // The page ends where its content ends. The court updates finish with a row of dots, so a little room is enough there to keep
    // their Read button clear of the floating Ask Senior button; other endings are full-width cards and need its height.
    final endsWithDots = v == HomeVariant.normal && c.feed.any((f) => f.court.isNotEmpty);
    children.add(SizedBox(height: endsWithDots ? 24 : 68));

    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            ListView(padding: EdgeInsets.zero, children: children),
            const Positioned(right: 16, bottom: 8, child: AskSeniorFab()),
          ],
        ),
      ),
    );
  }

  static Widget _pad(Widget w) => Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: w);

  static Future<void> _openChest(BuildContext context, WidgetRef ref) async {
    var coins = dailyChestCoins;
    // Once the server pays rewards it alone decides: the day (its clock, not the phone's), that today's daily quiz was
    // finished, the amount and that it is paid once. This device's own record must not block the request then (it can be
    // left over from an earlier day). Before that, this device keeps its own record, as it always did.
    final serverDecides = ref.read(serverSyncProvider.notifier).serverRewards && BackendAuth.instance.signedIn;
    if (!serverDecides && ref.read(progressProvider).openedChest) {
      showToast(context, 'Chest already opened today', icon: 'redeem');
      return;
    }
    if (serverDecides) {
      final r = await ref.read(dailyChestProvider.notifier).claim();
      if (!context.mounted) return;
      switch (r.state) {
        case 'already':
          ref.read(progressProvider.notifier).openChest();
          showToast(context, 'Chest already opened today', icon: 'redeem');
          return;
        case 'locked':
          showToast(context, "Finish today's daily quiz to open the chest", icon: 'lock');
          return;
        case 'offline':
          showToast(context, 'Could not open the chest. Check your connection and try again', icon: 'redeem');
          return;
        case 'off':
          showToast(context, 'Chest rewards are not active yet', icon: 'redeem');
          return;
      }
      coins = r.coins;
    }
    ref.read(progressProvider.notifier).openChest();
    // The coins are credited when the user taps Collect (the dialog can only be
    // left that way), so the coin animation plays as the reward is claimed.
    unawaited(showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => ChestOpenDialog(coins: coins, onCollect: () {
        ref.read(userProvider.notifier).applyProgress(coins: coins);
        Navigator.pop(ctx);
      }),
    ));
  }
}

class _StreakRiskCard extends StatelessWidget {
  const _StreakRiskCard({required this.streak, required this.stayOrders, required this.onSave});
  final int streak;
  final int stayOrders;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    final now = DateTime.now();
    final left = DateTime(now.year, now.month, now.day + 1).difference(now);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: p.dark ? const Color(0xFF3A1F27) : AppColors.coralWash, borderRadius: BorderRadius.circular(22), border: Border.all(color: AppColors.coral.withValues(alpha: 0.5), width: 1.5)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const FlameIcon(size: 56),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Your $streak-day streak ends tonight', style: AppText.heading(19, color: p.dark ? Colors.white : AppColors.wrongText, height: 1.2)),
                    const SizedBox(height: 6),
                    Row(children: [
                      Sym('schedule', size: 16, color: p.dark ? Colors.white70 : AppColors.wrongText),
                      const SizedBox(width: 4),
                      Flexible(child: Text('${left.inHours}h ${left.inMinutes % 60}m left · one quiz saves it', style: AppText.small(color: p.dark ? Colors.white70 : AppColors.wrongText))),
                    ]),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          AppButton('Save my streak · 2 min quiz', kind: BtnKind.dark, onPressed: onSave),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Sym('shield', size: 16, color: AppColors.wrongText, fill: true),
              const SizedBox(width: 6),
              Flexible(child: Text('$stayOrders Stay Order available if you miss today', textAlign: TextAlign.center, style: AppText.caption(color: p.dark ? Colors.white70 : AppColors.wrongText, w: FontWeight.w500))),
            ],
          ),
        ],
      ),
    );
  }
}

class _LeagueEndsCard extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.p;
    final server = ref.watch(serverLeagueProvider);
    final table = ref.watch(leagueTableProvider);
    final rank = server?.rank;
    final tier = LeagueTier.values[(server?.tierIndex ?? 0).clamp(0, LeagueTier.values.length - 1)];
    // The points of the last learner in the promotion zone, when there is one and the learner is below it.
    final gap = table.length >= promotionZoneSize && (rank == null || rank > promotionZoneSize) ? table[promotionZoneSize - 1].xp - (server?.points ?? 0) + 1 : 0;
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              LeagueBadge(tier, size: 48),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('League ends Sunday', style: AppText.heading(17, color: p.ink)),
                    Text(rank == null ? 'Not ranked yet · top $promotionZoneSize get promoted' : "You're #$rank · top $promotionZoneSize get promoted", style: AppText.small(color: p.muted, w: FontWeight.w400)),
                  ],
                ),
              ),
            ],
          ),
          if (gap > 0) ...[
            const SizedBox(height: 10),
            Text('Earn $gap XP to enter the promotion zone.', style: AppText.small(color: p.muted, w: FontWeight.w400)),
          ],
          const SizedBox(height: 12),
          AppButton('View league table', kind: BtnKind.tint, height: 48, onPressed: () => context.go(R.arena)),
        ],
      ),
    );
  }
}

class _GoalDoneCard extends StatelessWidget {
  const _GoalDoneCard({required this.streak, required this.xp, required this.correct, required this.total, required this.chestOpen, required this.onChest});
  final int streak;
  final int xp;
  final int correct;
  final int total;
  final bool chestOpen;
  final VoidCallback onChest;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 26, 18, 18),
      decoration: BoxDecoration(color: AppColors.mint, borderRadius: BorderRadius.circular(24)),
      child: Column(
        children: [
          Container(
            width: 96,
            height: 96,
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 6)),
            child: const Sym('check', size: 56, color: Colors.white),
          ).animate().scale(begin: const Offset(0.6, 0.6), duration: 600.ms, curve: Curves.elasticOut),
          const SizedBox(height: 14),
          Text(context.t('Daily goal complete'), style: AppText.heading(26, color: AppColors.ink)),
          const SizedBox(height: 6),
          Text('$streak-day streak · +$xp XP earned · $correct of $total correct', textAlign: TextAlign.center, style: AppText.small(color: AppColors.ink.withValues(alpha: 0.8), w: FontWeight.w600)),
          const SizedBox(height: 18),
          DailyChestPanel(openedOnDevice: chestOpen, onOpen: onChest),
        ],
      ),
    );
  }
}

class _MomentumList extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.p;
    final rank = ref.watch(myRankProvider);
    final rows = [
      ('bolt', 'Double XP round', 'Next 15 minutes only · climb the league', () => launchQuiz(context, ref, QuizPlans.mixed(ref.read(contentProvider), count: 5, title: 'Double XP round'))),
      ('replay', "Fix today's mistake", 'BNS 101 vs 103 · ask Senior why', () => context.push(R.review)),
      ('swords', 'Challenge a friend', '1v1 Courtroom Battle · 5 questions', () => context.push(R.battle)),
    ];
    return Column(
      children: [
        for (final r in rows) ...[
          AppCard(
            onTap: r.$4,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(color: p.primaryTint, borderRadius: BorderRadius.circular(12)),
                  child: Sym(r.$1 == 'swords' ? 'swords' : r.$1, size: 24, color: p.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(r.$2, style: AppText.heading(16, w: FontWeight.w700, color: p.ink)),
                      Text(r.$3, style: AppText.small(color: p.muted, w: FontWeight.w400)),
                    ],
                  ),
                ),
                Sym('chevron_right', size: 22, color: p.iconMuted),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
        AppCard(
          onTap: () => context.go(R.arena),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              const LeagueBadge(LeagueTier.high, size: 30),
              const SizedBox(width: 12),
              Expanded(child: Text(rank <= promotionZoneSize ? 'Now #$rank · promotion zone' : 'Now #$rank · ${rank - promotionZoneSize} to the promotion zone', style: AppText.body(14, w: FontWeight.w500, color: p.ink))),
              Text(rank <= promotionZoneSize ? 'Up 2' : 'View', style: AppText.heading(14, w: FontWeight.w700, color: AppColors.mintText)),
            ],
          ),
        ),
      ],
    );
  }
}

class _StartHereCard extends StatelessWidget {
  const _StartHereCard({required this.lesson, required this.onStart});
  final Lesson lesson;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(24)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('START HERE', style: AppText.caption(color: Colors.white.withValues(alpha: 0.8)).copyWith(letterSpacing: 1.1)),
          const SizedBox(height: 6),
          Text('Constitution basics · Lesson ${lesson.number}: ${lesson.title}', style: AppText.heading(22, color: Colors.white, height: 1.2)),
          const SizedBox(height: 6),
          Text('5 short questions · ${lesson.minutes} min · +${lesson.xp} XP', style: AppText.small(color: Colors.white.withValues(alpha: 0.85), w: FontWeight.w500)),
          const SizedBox(height: 16),
          AppButton('Start lesson ${lesson.number}', kind: BtnKind.yellow, onPressed: onStart),
        ],
      ),
    );
  }
}

class _FirstWeekCard extends StatelessWidget {
  const _FirstWeekCard({required this.done});
  final bool done;

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    final items = [('Finish your first quiz', done), ('Save your progress', false), ('Finish lesson 1 to unlock leagues', false), ('Come back tomorrow for a 2-day streak', false)];
    final n = items.where((e) => e.$2).length;
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(child: Text('Your first week', style: AppText.heading(17, color: p.ink))),
            Text('$n of 4 · 100 coins', style: AppText.small(color: p.muted)),
          ]),
          const SizedBox(height: 10),
          for (final it in items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(children: [
                it.$2
                    ? Container(width: 24, height: 24, decoration: const BoxDecoration(color: AppColors.mint, shape: BoxShape.circle), child: const Sym('check', size: 16, color: Colors.white))
                    : Container(width: 24, height: 24, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: p.outline, width: 2))),
                const SizedBox(width: 12),
                Expanded(child: Text(it.$1, style: AppText.body(15, color: it.$2 ? p.muted : p.ink).copyWith(decoration: it.$2 ? TextDecoration.lineThrough : null))),
              ]),
            ),
        ],
      ),
    );
  }
}

class _MeetSeniorCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(22)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Pic(Img.owlWave, size: 64),
              const SizedBox(width: 10),
              Expanded(child: Text('Meet Senior, your AI study buddy', style: AppText.heading(18, color: Colors.white, height: 1.25))),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final q in const ['Explain Article 21 simply', "What's IPC 420 in BNS?"])
                Pressable(
                  onTap: () => context.push(R.ask, extra: q),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(999), border: Border.all(color: Colors.white24)),
                    child: Text(q, style: AppText.caption(color: Colors.white)),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

