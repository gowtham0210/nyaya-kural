import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/routes.dart';
import '../../core/l10n/strings.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/widgets/media.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/progress.dart';
import '../../core/widgets/scaffolds.dart';
import '../../core/widgets/surfaces.dart';
import '../../core/widgets/sym.dart';
import '../../data/models/learning.dart';
import '../../state/app_state.dart';
import '../../state/learning_path.dart';
import '../../state/progress_state.dart';
import '../home/home_widgets.dart' show ContinueLearningCard;
import 'lesson_sheet.dart';

/// The Path tab: the learner's whole journey.
///
/// From the top: the way into Arena and the leaderboard, then where to carry on learning, then every subject with its chapters
/// (each opens the existing chapter path with its lessons, questions and chest). Everything is read from the same content and
/// progress the rest of the app uses; this screen keeps no progress of its own.
class PathScreen extends ConsumerWidget {
  const PathScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.watch(contentProvider);
    final prog = ref.watch(progressProvider);
    final p = context.p;
    final current = continueChapter(c, prog.completedLessons);
    final started = prog.completedLessons.isNotEmpty;

    // Chapters grouped by subject, in path order.
    final groups = <String, List<Chapter>>{};
    for (final ch in c.chapters) {
      if (ch.lessons.isEmpty) continue;
      groups.putIfAbsent(ch.subjectId, () => []).add(ch);
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            const TabTitle('Learning path'),
            const ArenaLeaderboardBanner(),
            const SizedBox(height: 22),
            if (current != null) ...[
              SectionHeader(context.t(started ? 'Continue learning' : 'Start learning'), padding: EdgeInsets.zero),
              const SizedBox(height: 8),
              ContinueLearningCard(
                chapter: current,
                subject: c.subject(current.subjectId)!,
                done: prog.completedLessons,
                onStart: (l) => showLessonSheet(context, ref, l),
                onLesson: (l) => showLessonSheet(context, ref, l),
              ),
              const SizedBox(height: 22),
            ],
            Text(context.t('Short lessons, five questions each. Every answer cites the section.'), style: AppText.bodyText(color: p.muted)),
            const SizedBox(height: 14),
            for (final e in groups.entries) ...[
              _SubjectHeader(subject: c.subject(e.key), chapters: e.value, done: prog.completedLessons),
              const SizedBox(height: 8),
              for (final ch in e.value) ...[
                _ChapterCard(chapter: ch, subject: c.subject(ch.subjectId), done: prog.completedLessons, isCurrent: ch.id == current?.id && started).animate(delay: (60 * e.value.indexOf(ch)).ms).fadeIn(duration: 300.ms).slideY(begin: 0.08, curve: Curves.easeOutCubic),
                const SizedBox(height: 10),
              ],
              const SizedBox(height: 8),
            ],
          ],
        ),
      ),
    );
  }
}

/// The way into Arena and the leaderboard. Gold on deep indigo, with a clear call to action; the page below stays about learning.
class ArenaLeaderboardBanner extends StatelessWidget {
  const ArenaLeaderboardBanner({super.key});

  @override
  Widget build(BuildContext context) {
    const gold = AppColors.yellow;
    return Semantics(
      container: true,
      label: 'Arena and leaderboard',
      child: Container(
        key: const Key('path-arena-banner'),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.ink,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: gold.withValues(alpha: 0.35)),
          boxShadow: [BoxShadow(color: AppColors.ink.withValues(alpha: 0.25), blurRadius: 16, offset: const Offset(0, 6))],
        ),
        child: Row(children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(shape: BoxShape.circle, color: gold.withValues(alpha: 0.14), border: Border.all(color: gold.withValues(alpha: 0.5))),
            child: const Center(child: Sym('trophy', size: 28, color: gold, fill: true)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(context.t('ARENA & LEADERBOARD'), maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.caption(color: gold, w: FontWeight.w800).copyWith(letterSpacing: 1.2)),
              const SizedBox(height: 4),
              Text(context.t('Complete quizzes, earn XP and coins, and compete with other learners.'), style: AppText.small(color: Colors.white.withValues(alpha: 0.85), w: FontWeight.w500).copyWith(height: 1.35)),
              const SizedBox(height: 10),
              Pressable(
                onTap: () => context.go(R.arena),
                semanticLabel: 'Explore Arena',
                child: Container(
                  key: const Key('path-explore-arena'),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(color: gold, borderRadius: BorderRadius.circular(999)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Flexible(child: Text(context.t('Explore Arena'), maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.heading(13, w: FontWeight.w800, color: AppColors.ink))),
                    const SizedBox(width: 6),
                    const Sym('arrow_forward', size: 16, color: AppColors.ink),
                  ]),
                ),
              ),
            ]),
          ),
        ]),
      ).animate().fadeIn(duration: 350.ms).slideY(begin: 0.06, curve: Curves.easeOutCubic),
    );
  }
}

class _SubjectHeader extends StatelessWidget {
  const _SubjectHeader({required this.subject, required this.chapters, required this.done});
  final Subject? subject;
  final List<Chapter> chapters;
  final Set<String> done;

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    final total = chapters.fold<int>(0, (n, c) => n + c.lessons.length);
    final have = chapters.fold<int>(0, (n, c) => n + c.lessons.where((l) => done.contains(l.id)).length);
    return Row(children: [
      Expanded(child: Semantics(header: true, child: Text(subject?.title ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.heading(15, color: p.ink)))),
      Text('$have/$total lessons', style: AppText.caption(color: p.muted)),
    ]);
  }
}

class _ChapterCard extends StatelessWidget {
  const _ChapterCard({required this.chapter, required this.subject, required this.done, required this.isCurrent});
  final Chapter chapter;
  final Subject? subject;
  final Set<String> done;
  final bool isCurrent;

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    final ch = chapter;
    final n = ch.lessons.where((l) => done.contains(l.id)).length;
    final complete = n == ch.lessons.length;
    return AppCard(
      key: Key('path-chapter-${ch.id}'),
      onTap: () => context.push(R.chapter(ch.id)),
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          if (subject != null) SubjectMark(subject!.code, size: 48),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(ch.part, style: AppText.caption(color: p.muted, w: FontWeight.w500)), Text(ch.title, style: AppText.heading(17, color: p.ink))])),
          if (complete)
            Container(width: 28, height: 28, decoration: const BoxDecoration(color: AppColors.mint, shape: BoxShape.circle), child: const Sym('check', size: 18, color: Colors.white))
          else if (n > 0 || isCurrent)
            Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5), decoration: BoxDecoration(color: p.primaryTint, borderRadius: BorderRadius.circular(999)), child: Text('Continue', style: AppText.caption(color: p.primaryText)))
          else
            Sym('chevron_right', size: 22, color: p.iconMuted),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: BarProgress(value: n / ch.lessons.length, height: 8, color: complete ? AppColors.mint : AppColors.primary)),
          const SizedBox(width: 10),
          Text('$n/${ch.lessons.length} lessons', style: AppText.caption(color: p.muted)),
        ]),
      ]),
    );
  }
}
