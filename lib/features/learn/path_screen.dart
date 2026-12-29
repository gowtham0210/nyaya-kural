import 'dart:math' as math;

import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/routes.dart';
import '../../core/l10n/strings.dart';
import '../../core/motion/motion.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/widgets/feedback.dart';
import '../../core/widgets/media.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/scaffolds.dart';
import '../../core/widgets/sym.dart';
import '../../data/models/learning.dart';
import '../../state/app_state.dart';
import '../../state/learning_path.dart';
import '../../state/progress_state.dart';
import 'learn_screens.dart' show openChapterChest;
import 'lesson_sheet.dart';
import 'path_scenery.dart';

/// Where a stop on the road stands. [current] is the learner's next lesson (the only one not yet passed that can be
/// opened), and [ready] a chest waiting to be opened.
enum _Status { locked, current, ready, done }

/// One stop on the road: a lesson, or the reward chest that ends a chapter ([lesson] is null).
class _Stop {
  const _Stop(this.chapter, this.chapterIndex, this.lesson, this.status);
  final Chapter chapter;
  final int chapterIndex;
  final Lesson? lesson;
  final _Status status;

  String get id => lesson?.id ?? '${chapter.id}-chest';
}

/// The Path tab: a winding level map, climbing from the bottom up. Each chapter has a signpost, one stop per lesson and a
/// reward chest. Everything is read from the same content and progress the rest of the app uses.
class PathScreen extends ConsumerStatefulWidget {
  const PathScreen({super.key});

  @override
  ConsumerState<PathScreen> createState() => _PathScreenState();
}

class _PathScreenState extends ConsumerState<PathScreen> {
  final _scroll = ScrollController();
  _Layout? _layout;
  double _viewport = 0;
  int _focus = 0;

  /// The stop last scrolled to, so the map follows the learner when it changes.
  String? _followed;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToFocus({bool animate = true}) {
    final layout = _layout;
    if (!mounted || layout == null || !_scroll.hasClients) return;
    final target = layout.scrollOffsetFor(_focus, _viewport);
    if (animate && !reducedMotion(context)) {
      _scroll.animateTo(target, duration: const Duration(milliseconds: 700), curve: Curves.easeInOutCubic);
    } else {
      _scroll.jumpTo(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ref.watch(contentProvider);
    final prog = ref.watch(progressProvider);
    final p = context.p;

    final chapters = pathChapters(c);
    final next = nextLesson(c, prog.completedLessons);
    final currentChapter = continueChapter(c, prog.completedLessons);
    final stops = <_Stop>[];
    for (var i = 0; i < chapters.length; i++) {
      final ch = chapters[i];
      var unfinished = false;
      for (final l in ch.lessons) {
        final _Status status;
        if (prog.completedLessons.contains(l.id)) {
          status = _Status.done;
        } else {
          unfinished = true;
          status = l.id == next?.id ? _Status.current : _Status.locked;
        }
        stops.add(_Stop(ch, i, l, status));
      }
      final chest = prog.claimedChests.contains(ch.id) ? _Status.done : (unfinished ? _Status.locked : _Status.ready);
      stops.add(_Stop(ch, i, null, chest));
    }

    final currentAt = stops.indexWhere((s) => s.status == _Status.current);
    _focus = currentAt >= 0 ? currentAt : math.max(0, stops.length - 1);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            TabTitle('Learning path', actions: [
              _Trophy(onTap: () => context.go(R.arena)),
              const SizedBox(width: 12),
            ]),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Align(alignment: Alignment.centerLeft, child: Text(context.t('Short lessons, five questions each. Every answer cites the section.'), style: AppText.small(color: p.muted))),
            ),
            Expanded(
              child: stops.isEmpty
                  ? const EmptyState(title: 'No lessons yet')
                  : Stack(
                      children: [
                        LayoutBuilder(builder: (context, box) {
                          final layout = _Layout(width: box.maxWidth, stops: stops, textScale: MediaQuery.textScalerOf(context).scale(1));
                          _layout = layout;
                          _viewport = box.maxHeight;
                          final follow = stops[_focus].id;
                          if (_followed != follow) {
                            final first = _followed == null;
                            _followed = follow;
                            WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToFocus(animate: !first));
                          }
                          final props = placeScenery(
                            road: layout.samples,
                            width: box.maxWidth,
                            height: layout.height,
                            cards: [for (var i = 0; i < chapters.length; i++) Rect.fromLTWH(16, layout.bannerTop(i) + 14, box.maxWidth - 32, layout.bannerHeight - 28)],
                          );
                          return SingleChildScrollView(
                            key: const Key('path-map'),
                            controller: _scroll,
                            reverse: true,
                            child: SizedBox(
                              width: box.maxWidth,
                              height: layout.height,
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  // Painted once and kept: the pulsing stop must not repaint the whole scene.
                                  Positioned.fill(child: RepaintBoundary(child: CustomPaint(painter: PathBackdropPainter(props: props, palette: p)))),
                                  ...sceneryWidgets(context, props),
                                  Positioned.fill(child: CustomPaint(painter: _RoadPainter(layout: layout, travelled: _travelled(stops), palette: p))),
                                  for (var i = 0; i < chapters.length; i++)
                                    Positioned(
                                      left: 16,
                                      right: 16,
                                      top: layout.bannerTop(i) + 14,
                                      child: _ChapterSign(
                                        chapter: chapters[i],
                                        subject: c.subject(chapters[i].subjectId),
                                        done: chapters[i].lessons.where((l) => prog.completedLessons.contains(l.id)).length,
                                        active: chapters[i].id == currentChapter?.id,
                                        locked: !chapterUnlocked(c, prog.completedLessons, chapters[i]),
                                      ),
                                    ),
                                  for (var i = 0; i < stops.length; i++)
                                    Positioned(
                                      left: layout.centers[i].dx - _Node.box / 2,
                                      top: layout.centers[i].dy - _Node.box / 2,
                                      width: _Node.box,
                                      height: _Node.box,
                                      child: _Node(
                                        key: Key('path-stop-${stops[i].id}'),
                                        stop: stops[i],
                                        youOnLeft: layout.centers[i].dx > box.maxWidth / 2,
                                        onTap: () => _tap(stops[i]),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          );
                        }),
                        Positioned(
                          right: 16,
                          bottom: 16,
                          // Only offered once the current lesson has been scrolled away from, so it never sits on top of the map's foot.
                          child: ListenableBuilder(
                            listenable: _scroll,
                            builder: (context, child) {
                              final layout = _layout;
                              final away = layout != null && _scroll.hasClients && (_scroll.offset - layout.scrollOffsetFor(_focus, _viewport)).abs() > 160;
                              return away ? child! : const SizedBox.shrink();
                            },
                            child: Pressable(
                            key: const Key('path-jump'),
                            onTap: _scrollToFocus,
                            semanticLabel: 'Jump to your current lesson',
                            child: Container(
                              width: 52,
                              height: 52,
                              decoration: BoxDecoration(color: p.raised, shape: BoxShape.circle, border: Border.all(color: p.border), boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 12, offset: const Offset(0, 4))]),
                              child: Center(child: Sym('target', size: 28, color: p.primary)),
                            ),
                          ),
                        ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  void _tap(_Stop s) {
    final lesson = s.lesson;
    if (lesson == null) {
      openChapterChest(context, ref, s.chapter, unlocked: s.status == _Status.ready);
    } else if (s.status == _Status.locked) {
      showToast(context, lockedLessonMessage, icon: 'lock');
    } else {
      showLessonSheet(context, ref, lesson);
    }
  }

  /// The road segments (from stop i to i + 1) the learner has walked.
  static Set<int> _travelled(List<_Stop> stops) {
    bool complete(_Stop s) => s.status == _Status.done || s.status == _Status.ready;
    return {for (var i = 0; i + 1 < stops.length; i++) if (complete(stops[i]) && stops[i + 1].status != _Status.locked) i};
  }
}

/// Pure geometry of the road: the first stop sits at the bottom and the road snakes upward, chapter by chapter.
class _Layout {
  _Layout({required this.width, required List<_Stop> stops, double textScale = 1}) : bannerHeight = 124 + (math.max(1.0, textScale) - 1) * 140 {
    var d = bottomPad;
    var chapter = -1;
    final distance = <double>[];
    for (var i = 0; i < stops.length; i++) {
      if (stops[i].chapterIndex != chapter) {
        chapter = stops[i].chapterIndex;
        _banner.add(d + bannerHeight / 2);
        _first.add(i);
        d += bannerHeight;
      }
      d += spacing / 2;
      distance.add(d);
      d += spacing / 2;
    }
    _first.add(stops.length);
    height = d + topPad;
    _distance = distance;
    final amplitude = math.min(width * 0.27, 120.0);
    centers = [for (var i = 0; i < stops.length; i++) Offset(width / 2 + math.sin(i * 0.95 + 0.3) * amplitude, height - distance[i])];
  }

  // The chapter card sits well inside its band, so a negative bottom padding leaves it just above the bottom bar.
  static const spacing = 100.0, bottomPad = -10.0, topPad = 72.0;

  final double width, bannerHeight;
  late final double height;
  late final List<Offset> centers;
  late final List<double> _distance;
  final List<double> _banner = [];
  final List<int> _first = [];

  double bannerTop(int chapter) => height - _banner[chapter] - bannerHeight / 2;

  /// The stop centres of one chapter.
  List<Offset> chapterStops(int chapter) => centers.sublist(_first[chapter], _first[chapter + 1]);

  /// Points along the road's centre line, so the scenery can keep clear of it.
  late final List<Offset> samples = [
    for (var i = 0; i < centers.length - 1; i++)
      for (final m in segment(i).computeMetrics())
        for (var d = 0.0; d < m.length; d += 14) m.getTangentForOffset(d)!.position,
    if (centers.isNotEmpty) centers.last,
  ];

  /// The Catmull-Rom curve from stop [i] to the next one.
  Path segment(int i) {
    final p0 = centers[math.max(0, i - 1)], p1 = centers[i], p2 = centers[i + 1], p3 = centers[math.min(centers.length - 1, i + 2)];
    final a = p1 + (p2 - p0) / 6, b = p2 - (p3 - p1) / 6;
    return Path()
      ..moveTo(p1.dx, p1.dy)
      ..cubicTo(a.dx, a.dy, b.dx, b.dy, p2.dx, p2.dy);
  }

  /// Scroll offset (for a reversed scroll view) that centres stop [i].
  double scrollOffsetFor(int i, double viewport) => (_distance[i] - viewport / 2).clamp(0.0, math.max(0.0, height - viewport)).toDouble();
}

/// The road: a wide soft track with a dashed centre line. Stretches already walked are tinted so progress shows at a glance.
class _RoadPainter extends CustomPainter {
  _RoadPainter({required this.layout, required this.travelled, required this.palette});
  final _Layout layout;
  final Set<int> travelled;
  final Palette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final c = layout.centers;
    if (c.length < 2) return;
    Paint stroke(double w, Color color) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = w
      ..color = color;
    final segments = [for (var i = 0; i < c.length - 1; i++) layout.segment(i)];
    final edge = stroke(50, palette.outline.withValues(alpha: 0.55));
    for (final s in segments) {
      canvas.drawPath(s, edge);
    }
    final road = palette.dark ? palette.raised : palette.primaryTint;
    final walked = Color.lerp(road, AppColors.mint, palette.dark ? 0.45 : 0.55)!;
    for (var i = 0; i < segments.length; i++) {
      canvas.drawPath(segments[i], stroke(38, travelled.contains(i) ? walked : road));
    }
    final dash = stroke(3, Colors.white.withValues(alpha: palette.dark ? 0.35 : 0.9));
    for (final s in segments) {
      for (final m in s.computeMetrics()) {
        for (var d = 12.0; d < m.length - 12; d += 22) {
          canvas.drawPath(m.extractPath(d, math.min(d + 10, m.length)), dash);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_RoadPainter old) => true;
}

/// The grey outlined trophy at the head of the path: the way into the Arena and its leaderboard.
class _Trophy extends StatelessWidget {
  const _Trophy({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      key: const Key('path-trophy'),
      onTap: onTap,
      semanticLabel: 'Arena and leaderboard',
      child: SizedBox(width: 44, height: 44, child: Center(child: Sym('trophy', size: 34, color: context.p.iconMuted))),
    );
  }
}

/// Chapter signpost on the road; opens the chapter's own page. The chapter you are in is a calm light card, the others solid.
class _ChapterSign extends StatelessWidget {
  const _ChapterSign({required this.chapter, required this.subject, required this.done, required this.active, required this.locked});
  final Chapter chapter;
  final Subject? subject;
  final int done;
  final bool active, locked;

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    final ink = active ? p.ink : Colors.white;
    final soft = active ? p.muted : Colors.white.withValues(alpha: 0.85);
    final total = chapter.lessons.length;
    return Center(
      child: Pressable(
        key: Key('path-chapter-${chapter.id}'),
        onTap: () => locked ? showToast(context, 'Complete the earlier chapters to unlock ${chapter.title}', icon: 'lock') : context.push(R.chapter(chapter.id)),
        semanticLabel: '${chapter.title}, ${chapter.part}, $done of $total lessons${locked ? ', locked' : ''}',
        child: Container(
          constraints: const BoxConstraints(maxWidth: 380),
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          decoration: BoxDecoration(
            color: active ? p.surface : AppColors.primary,
            gradient: active ? null : const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF5B3FD9), Color(0xFF3A2A9E)]),
            borderRadius: BorderRadius.circular(22),
            border: active ? Border.all(color: p.primary, width: 1.5) : null,
            boxShadow: [BoxShadow(color: const Color(0xFF3A2A9E).withValues(alpha: active ? 0.12 : 0.28), blurRadius: 16, offset: const Offset(0, 7))],
          ),
          child: Row(children: [
            if (subject != null) ...[SubjectMark(subject!.code, size: 48), const SizedBox(width: 12)],
            Expanded(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${chapter.part} · $done/$total lessons', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.caption(color: active ? p.primary : AppColors.yellow, w: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(chapter.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppText.heading(17, color: ink, height: 1.2)),
                if (subject != null) Text(subject!.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.caption(color: soft, w: FontWeight.w500)),
              ]),
            ),
            Sym(locked ? 'lock' : 'chevron_right', size: 22, color: soft),
          ]),
        ),
      ),
    );
  }
}

/// A raised round stop (lesson or chest). The learner's current one is bigger, pulses and carries the "You" marker.
class _Node extends ConsumerWidget {
  const _Node({super.key, required this.stop, required this.youOnLeft, required this.onTap});
  final _Stop stop;
  final bool youOnLeft;
  final VoidCallback onTap;

  static const box = 140.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.p;
    final s = stop.status;
    final lesson = stop.lesson;
    final current = s == _Status.current;
    final still = reducedMotion(context);
    final size = current ? 80.0 : 64.0;
    final landmark = lesson != null && lesson.id == stop.chapter.lessons.last.id;

    final Color fill, lip, rim;
    switch (s) {
      case _Status.done:
        (fill, lip, rim) = (AppColors.mint, AppColors.mintTextDark, landmark ? AppColors.yellow : Colors.white);
      case _Status.current || _Status.ready:
        (fill, lip, rim) = (p.primary, AppColors.primaryDark, landmark ? AppColors.yellow : Colors.white);
      case _Status.locked:
        (fill, lip, rim) = (p.dark ? p.surface : p.bg, p.outline, p.dark ? p.outline : Colors.white);
    }
    final onFill = s == _Status.locked ? p.iconMuted : Colors.white;

    final Widget face;
    if (lesson == null) {
      face = Sym('redeem', size: size * 0.48, color: s == _Status.ready ? AppColors.yellow : onFill, fill: true);
    } else if (s == _Status.locked) {
      face = Sym('lock', size: size * 0.4, color: onFill);
    } else if (landmark) {
      face = Sym('gavel', size: size * 0.44, color: onFill, fill: true);
    } else {
      face = Text('${lesson.number}', style: AppText.heading(size * 0.4, color: onFill));
    }

    Widget disc = SizedBox(
      width: size,
      height: size + 6,
      child: Stack(children: [
        Positioned(
          top: 6,
          child: Container(width: size, height: size, decoration: BoxDecoration(shape: BoxShape.circle, color: lip, boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.14), blurRadius: 12, offset: const Offset(0, 6))])),
        ),
        Container(width: size, height: size, alignment: Alignment.center, decoration: BoxDecoration(shape: BoxShape.circle, color: fill, border: Border.all(color: rim, width: size > 70 ? 5 : 4)), child: face),
      ]),
    );
    final badge = s == _Status.done ? 'check' : (lesson == null && s == _Status.locked ? 'lock' : null);
    if (badge != null) {
      disc = Stack(clipBehavior: Clip.none, children: [
        disc,
        Positioned(
          right: -4,
          bottom: 0,
          child: Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, color: s == _Status.done ? AppColors.yellow : p.muted, border: Border.all(color: p.surface, width: 2)),
            child: Sym(badge, size: 14, color: s == _Status.done ? AppColors.ink : p.surface),
          ),
        ),
      ]);
    }
    if ((current || s == _Status.ready) && !still) {
      disc = disc.animate(onPlay: (c) => c.repeat(reverse: true)).moveY(begin: 0, end: -4, duration: 1100.ms, curve: Curves.easeInOut);
    }

    final state = switch (s) { _Status.done => 'done', _Status.current => 'up next', _Status.ready => 'ready to open', _Status.locked => 'locked' };
    final name = lesson == null ? 'Reward chest, ${stop.chapter.title}' : 'Lesson ${lesson.number}: ${lesson.title}';

    Widget pulse = Container(width: size + 18, height: size + 18, decoration: BoxDecoration(shape: BoxShape.circle, color: p.primary.withValues(alpha: 0.22)));
    if (!still) {
      pulse = pulse.animate(onPlay: (c) => c.repeat()).scale(begin: const Offset(0.85, 0.85), end: const Offset(1.3, 1.3), duration: 1600.ms).fadeOut(duration: 1600.ms);
    }

    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        if (current) ...[
          IgnorePointer(child: Container(width: size + 44, height: size + 44, decoration: BoxDecoration(shape: BoxShape.circle, color: p.primary.withValues(alpha: p.dark ? 0.18 : 0.08)))),
          IgnorePointer(child: pulse),
        ],
        Pressable(onTap: onTap, semanticLabel: '$name, $state', child: disc),
        // Beside the stop, not above it, so it never covers the stops before and after.
        if (current)
          Positioned(
            top: box / 2 - 16,
            left: youOnLeft ? null : box / 2 + size / 2 + 10,
            right: youOnLeft ? box / 2 + size / 2 + 10 : null,
            child: _You(name: ref.watch(userProvider).firstName),
          ),
      ],
    );
  }
}

class _You extends StatelessWidget {
  const _You({required this.name});
  final String name;

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    return ExcludeSemantics(
      child: Container(
        key: const Key('path-you'),
        padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
        decoration: BoxDecoration(color: p.raised, borderRadius: BorderRadius.circular(999), boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.14), blurRadius: 10, offset: const Offset(0, 3))]),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: const BoxDecoration(color: AppColors.primary, shape: BoxShape.circle),
            child: Text(name.isEmpty ? '·' : name.characters.first.toUpperCase(), style: AppText.heading(12, color: Colors.white)),
          ),
          const SizedBox(width: 6),
          Text('You', style: AppText.heading(13, color: p.ink)),
        ]),
      ),
    );
  }
}
