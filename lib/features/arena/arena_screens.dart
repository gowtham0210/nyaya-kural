import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/routes.dart';
import '../../core/motion/motion.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/domain_widgets.dart';
import '../../core/widgets/feedback.dart';
import 'battle_ended_view.dart';
import 'matchmaking_view.dart';
import '../../core/widgets/effects.dart';
import '../../core/widgets/media.dart';
import '../../core/widgets/owl_celebration.dart';
import '../../core/widgets/progress.dart';
import '../../core/widgets/scaffolds.dart';
import '../../core/widgets/surfaces.dart';
import '../../core/widgets/sym.dart';
import '../../data/models/arena.dart';
import '../../state/app_state.dart';
import '../../state/arena_server_state.dart';
import '../../state/battle_state.dart';
import '../../state/league_state.dart';
import '../../state/progress_state.dart';
import '../../state/rank_movement.dart';
export 'battle_result_screen.dart' show BattleVerdictScreen;

/// Arena tab: weekly league, all leagues, battles.
class ArenaScreen extends ConsumerStatefulWidget {
  const ArenaScreen({super.key});

  @override
  ConsumerState<ArenaScreen> createState() => _ArenaState();
}

class _ArenaState extends ConsumerState<ArenaScreen> {
  int tab = 0;
  RankUp? _celebrating;
  Timer? _celebrationTimer;

  @override
  void dispose() {
    _celebrationTimer?.cancel();
    super.dispose();
  }

  /// The owl and confetti for a climb the learner has just watched finish.
  void _celebrate(RankUp up) {
    if (!mounted) return;
    playFx(ref, Fx.success);
    setState(() => _celebrating = up);
    _celebrationTimer?.cancel();
    _celebrationTimer = Timer(const Duration(milliseconds: 2800), () {
      if (mounted) setState(() => _celebrating = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    final up = _celebrating;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              children: [
                TabTitle('Arena', onBack: () => context.go(R.path)),
                SegTabs(labels: const ['This week', 'All leagues', 'Battles'], index: tab, onChanged: (i) => setState(() => tab = i)),
                const SizedBox(height: 16),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: KeyedSubtree(key: ValueKey(tab), child: switch (tab) { 0 => _WeekTab(onCelebrate: _celebrate), 1 => const _LeaguesTab(), _ => const _BattlesTab() }),
                ),
              ],
            ),
            if (up != null)
              Positioned.fill(
                child: IgnorePointer(
                  child: Stack(key: const ValueKey('rank-celebration'), children: [
                    const Positioned.fill(child: ConfettiBurst()),
                    Align(
                      alignment: const Alignment(0, -0.2),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        const OwlCelebration(size: 150),
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.yellow, width: 1.5)),
                          child: Text('You reached ${ordinal(up.to)}!', style: AppText.heading(18, color: p.ink)),
                        ),
                      ]),
                    ),
                  ]),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _WeekTab extends ConsumerStatefulWidget {
  const _WeekTab({required this.onCelebrate});

  /// Called when a climb has finished animating.
  final void Function(RankUp up) onCelebrate;

  @override
  ConsumerState<_WeekTab> createState() => _WeekTabState();
}

class _WeekTabState extends ConsumerState<_WeekTab> {
  final _youKey = GlobalKey();
  late final ProviderContainer _container;
  RankUp? _climb;

  @override
  void initState() {
    super.initState();
    _container = ProviderScope.containerOf(context, listen: false);
  }

  /// The tabs stay alive while another tab is open (StatefulShellRoute), so being mounted does not mean being seen. A tab that
  /// is not on screen has its tickers switched off; that is what tells whether the standings are really in front of the learner.
  bool _active = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final on = TickerMode.valuesOf(context).enabled;
    if (on == _active) return;
    _active = on;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _active != on) return;
      ref.read(rankMovementProvider.notifier).setArenaVisible(on);
      if (on) _checkPending();
    });
  }

  @override
  void dispose() {
    // After this frame: a provider must not change while the tree is being taken apart.
    final c = _container;
    Future.microtask(() {
      try {
        c.read(rankMovementProvider.notifier).setArenaVisible(false);
      } catch (_) {} // the whole app is already gone
    });
    super.dispose();
  }

  /// Takes a climb nobody has watched yet and plays it. A climb is handed over once, so opening the Arena again does not replay it.
  void _checkPending() {
    if (!mounted || !_active || _climb != null) return; // a climb is only played while the standings are on screen
    final up = ref.read(rankMovementProvider).pending;
    if (up == null) return;
    final notifier = ref.read(rankMovementProvider.notifier);
    final server = ref.read(serverLeagueProvider);
    notifier.consume(up.id);
    if (server == null || server.tierIndex != up.tier) return;
    final shown = server.entries.any((e) => e.you); // outside the listed standings there is no row to move
    if (!shown || reducedMotion(context)) {
      widget.onCelebrate(up);
      return;
    }
    setState(() {
      _climb = up;
    });
  }

  void _climbDone() {
    final up = _climb;
    if (!mounted || up == null) return;
    setState(() => _climb = null);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _youKey.currentContext;
      if (ctx != null && ctx.mounted) Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 350), curve: Curves.easeOut, alignment: 0.4);
    });
    widget.onCelebrate(up); // the owl and confetti always close the climb, even if the banner already announced it
  }

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    ref.listen(rankMovementProvider.select((m) => m.pending?.id), (_, id) {
      if (id != null) _checkPending();
    });
    // Production: no league table until the server ranks learners (nothing is made up on the device).
    if (!ref.watch(showLeagueProvider)) {
      return const Padding(
        padding: EdgeInsets.only(top: 24),
        child: EmptyState(title: 'The weekly league is not open yet', message: 'The ranking of top learners appears here once learners start earning league points. Keep practising!'),
      );
    }
    final table = ref.watch(leagueTableProvider);
    final user = ref.watch(userProvider);
    final rank = ref.watch(myRankProvider);
    final tier = LeagueTier.values[user.leagueIndex.clamp(0, 5)];
    final real = table.where((e) => !e.sample).toList();
    final server = ref.watch(serverLeagueProvider);
    // With no points this week the learner has no rank yet, so is in no zone.
    final unranked = server != null && server.rank == null;
    final inZone = !unranked && rank <= promotionZoneSize;
    final cutoff = real.length >= promotionZoneSize ? real[promotionZoneSize - 1].xp : 0;
    final gap = (cutoff - user.weeklyXp + 1).clamp(0, 99999);
    final climb = _climb;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(20)),
          child: Row(children: [
            LeagueBadge(tier, size: 64),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${tier.title} league', style: AppText.heading(20, color: Colors.white)),
                const SizedBox(height: 2),
                Text(unranked ? 'Not ranked yet' : 'Rank #$rank of ${real.length} · ${user.weeklyXp} XP', style: AppText.small(color: Colors.white.withValues(alpha: 0.8))),
                const SizedBox(height: 4),
                Text(server == null ? 'Week ends in 3 days' : _weekEnds(server.secondsLeft), style: AppText.caption(color: AppColors.yellow)),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        AppCard(
          onTap: () => context.push(R.promotion),
          color: inZone ? (p.dark ? const Color(0xFF14382C) : AppColors.mintWash) : p.surface,
          child: Row(children: [
            Sym(inZone ? 'trending_up' : 'flag', size: 26, color: inZone ? AppColors.mintTextDark : p.primary, fill: true),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(inZone ? 'You are in the promotion zone' : 'Earn $gap XP to enter the top $promotionZoneSize', style: AppText.heading(15, color: p.ink)),
                Text(inZone ? 'Hold your spot until Sunday night.' : 'Top $promotionZoneSize move up to the next court.', style: AppText.small(color: p.muted, w: FontWeight.w400)),
              ]),
            ),
            Sym('chevron_right', size: 22, color: p.iconMuted),
          ]),
        ),
        const SizedBox(height: 18),
        Text('Standings', style: AppText.h2(color: p.ink)),
        const SizedBox(height: 8),
        if (table.isEmpty)
          AppCard(child: Text('No one has earned XP this week yet. Take a quiz to be the first.', style: AppText.small(color: p.muted)))
        else if (climb != null)
          GroupCard(children: [_ClimbStandings(key: ValueKey(climb.id), entries: real, up: climb, myName: user.name, youKey: _youKey, onDone: _climbDone)])
        else
          GroupCard(children: [
            for (final e in table) ...[
              _LeagueRow(e, myName: user.name, rowKey: e.you ? _youKey : null),
              if (!e.sample && e.rank == promotionZoneSize) const _ZoneDivider('Promotion zone', AppColors.mint, 'arrow_upward'),
              if (!e.sample && e.rank == real.length - demotionZoneSize) const _ZoneDivider('Demotion zone', AppColors.wrong, 'arrow_downward'),
            ],
          ]),
      ],
    );
  }
}

/// The standings while the learner's row climbs from [RankUp.from] to [RankUp.to]. The row starts where the learner was
/// (at the bottom of the list when that was below everyone shown, as with 88th in a table of 50), lifts, glows and slides up
/// past the others, whose rows make room, with its rank number counting down along the way. Over in about a second and a half.
class _ClimbStandings extends StatefulWidget {
  const _ClimbStandings({super.key, required this.entries, required this.up, required this.myName, required this.youKey, required this.onDone});
  final List<LeagueEntry> entries;
  final RankUp up;
  final String myName;
  final GlobalKey youKey;
  final VoidCallback onDone;

  @override
  State<_ClimbStandings> createState() => _ClimbStandingsState();
}

class _ClimbStandingsState extends State<_ClimbStandings> with SingleTickerProviderStateMixin {
  static const rowHeight = 56.0;
  late final AnimationController _c;
  static const _lead = 0.14; // a short hold at the start so the learner sees where they were

  @override
  void initState() {
    super.initState();
    final distance = (widget.up.from - widget.up.to).clamp(1, 60);
    _c = AnimationController(vsync: this, duration: Duration(milliseconds: 900 + (distance * 12).clamp(0, 600)));
    _c.addStatusListener((s) {
      if (s == AnimationStatus.completed) widget.onDone();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.entries;
    final n = entries.length;
    final youEnd = entries.indexWhere((e) => e.you);
    final startIdx = (widget.up.from - 1).clamp(0, n - 1);
    return SizedBox(
      key: const ValueKey('rank-climb'),
      height: n * rowHeight,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final move = Interval(_lead, 1, curve: Curves.easeInOutCubic).transform(_c.value);
          final lift = (_c.value / _lead).clamp(0.0, 1.0);
          final rows = <Widget>[];
          var others = 0;
          for (final (i, e) in entries.indexed) {
            if (i == youEnd) continue;
            final startPos = others < startIdx ? others : others + 1;
            others++;
            final top = (startPos + (i - startPos) * move) * rowHeight;
            rows.add(Positioned(top: top, left: 0, right: 0, height: rowHeight, child: _LeagueRow(e, myName: widget.myName)));
          }
          final you = entries[youEnd];
          final top = (startIdx + (youEnd - startIdx) * move) * rowHeight;
          final shownRank = (widget.up.from + (widget.up.to - widget.up.from) * move).round();
          rows.add(Positioned(
            top: top,
            left: 0,
            right: 0,
            height: rowHeight,
            child: Transform.scale(scale: 1 + 0.035 * lift, child: _LeagueRow(you, myName: widget.myName, shownRank: shownRank, glow: lift, rowKey: widget.youKey)),
          ));
          return Stack(clipBehavior: Clip.none, children: rows);
        },
      ),
    );
  }
}

String _weekEnds(int seconds) {
  if (seconds <= 0) return 'Week ends soon';
  final d = seconds ~/ 86400;
  final h = (seconds % 86400) ~/ 3600;
  return d > 0 ? 'Week ends in $d day${d == 1 ? '' : 's'}' : 'Week ends in ${h < 1 ? 1 : h} hour${h <= 1 ? '' : 's'}';
}

class _ZoneDivider extends StatelessWidget {
  const _ZoneDivider(this.label, this.color, this.icon);
  final String label;
  final Color color;
  final String icon;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 14),
        color: color.withValues(alpha: 0.12),
        child: Row(children: [Sym(icon, size: 14, color: color), const SizedBox(width: 6), Text(label.toUpperCase(), style: AppText.caption(color: color).copyWith(letterSpacing: 0.9))]),
      );
}

class _LeagueRow extends StatelessWidget {
  const _LeagueRow(this.e, {required this.myName, this.shownRank, this.glow = 0, this.rowKey});
  final LeagueEntry e;

  /// The signed-in learner's own name, shown on their row. Other rows show the name the server gives them.
  final String myName;

  /// A rank to show instead of [LeagueEntry.rank] (while the row is climbing).
  final int? shownRank;

  /// 0..1: how strongly the row is highlighted while it moves.
  final double glow;
  final Key? rowKey;

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    final rank = shownRank ?? e.rank;
    final medal = switch (rank) { 1 => AppColors.yellow, 2 => const Color(0xFFB8BEC9), 3 => const Color(0xFFD9A066), _ => null };
    // Only the username is shown (no city). The learner's own row carries their profile name, not "You".
    final own = e.you && myName.trim().isNotEmpty && myName != UserNotifier.defaultName ? myName : e.name;
    final name = e.you ? '$own (you)' : own; // the learner's own row is marked, e.g. "Keerthu (you)"

    return Container(
      key: rowKey,
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: e.you ? Color.alphaBlend(p.primary.withValues(alpha: 0.18 * glow), p.primaryTint.withValues(alpha: 0.7)) : null,
        boxShadow: glow > 0 ? [BoxShadow(color: p.primary.withValues(alpha: 0.45 * glow), blurRadius: 18 * glow, spreadRadius: 1)] : null,
      ),
      child: Row(children: [
        SizedBox(
          width: 30,
          child: e.sample || rank == 0
              ? Text('–', style: AppText.heading(14, w: FontWeight.w700, color: p.muted))
              : medal != null
              ? Container(width: 24, height: 24, alignment: Alignment.center, decoration: BoxDecoration(color: medal, shape: BoxShape.circle), child: Text('$rank', style: AppText.heading(12, w: FontWeight.w800, color: AppColors.ink)))
              : Text('$rank', style: AppText.heading(14, w: FontWeight.w700, color: p.muted)),
        ),
        if (e.you)
          Consumer(builder: (_, ref, _) => Avatar(own, size: 34, color: p.primary, fg: Colors.white, imageUrl: ref.watch(userProvider.select((u) => u.pictureUrl))))
        else
          Avatar(own, size: 34, imageUrl: e.avatarUrl),
        const SizedBox(width: 10),
        Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.body(15, w: e.you ? FontWeight.w800 : FontWeight.w600, color: p.ink))),
        Text(e.xp > 0 ? '${e.xp} XP' : '', style: AppText.heading(14, w: FontWeight.w700, color: e.you ? p.primaryText : p.ink)),
      ]),
    );
  }
}

class _LeaguesTab extends ConsumerWidget {
  const _LeaguesTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.p;
    final cur = ref.watch(userProvider.select((u) => u.leagueIndex));
    const reqs = ['Start here', 'Top 10 in Tribunal', 'Top 10 in District', 'Top 7 in Sessions', 'Top 7 in High Court', 'Top 3 in Supreme Court'];
    return Column(children: [
      for (final (i, t) in LeagueTier.values.indexed) ...[
        AppCard(
          color: i == cur ? p.primaryTint.withValues(alpha: 0.6) : p.surface,
          borderColor: i == cur ? p.primary : null,
          borderWidth: i == cur ? 2 : 1,
          child: Row(children: [
            LeagueBadge(t, size: 52, locked: i > cur),
            const SizedBox(width: 14),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(t.title, style: AppText.heading(17, color: i > cur ? p.muted : p.ink)), Text(i == cur ? 'Your league now' : (i < cur ? 'Completed' : reqs[i]), style: AppText.small(color: p.muted, w: FontWeight.w400))])),
            if (i < cur) const Sym('check_circle', size: 24, color: AppColors.mint, fill: true),
          ]),
        ),
        const SizedBox(height: 10),
      ],
    ]);
  }
}

/// Public battles other learners have opened and are waiting in (existing `GET /battles`).
final openBattlesProvider = FutureProvider.autoDispose<({List<Map<String, dynamic>>? items, String code})>((ref) async {
  final api = ref.read(battleProvider.notifier).api;
  final items = await api.openBattles(null);
  return (items: items, code: api.lastCode);
});

class _WaitingOpponents extends ConsumerWidget {
  const _WaitingOpponents();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.p;
    final open = ref.watch(openBattlesProvider);
    String note(String text) => text;
    Widget message(String text) => Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(note(text), style: AppText.small(color: p.muted, w: FontWeight.w400)));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 18),
      Row(children: [
        Expanded(child: Text('Waiting for an opponent', style: AppText.h2(color: p.ink))),
        TextLink('Refresh', onTap: () => ref.invalidate(openBattlesProvider)),
      ]),
      const SizedBox(height: 4),
      ...open.when(
        loading: () => [const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))))],
        error: (_, _) => [message('Could not load opponents. Pull to refresh or try again.')],
        data: (r) {
          if (r.items == null) {
            return [
              message(switch (r.code) {
                'ACCOUNT_REQUIRED' => 'Create an account to play real opponents.',
                'NETWORK' => 'Cannot reach the server. Check your connection and refresh.',
                'UNAUTHORIZED' || 'NO_SESSION' => 'Sign in to see who is waiting.',
                _ => 'Could not load opponents. Try again.',
              })
            ];
          }
          if (r.items!.isEmpty) return [message('No one is waiting right now. Tap "Find a real opponent" and you will be matched as soon as someone joins.')];
          return [
            for (final b in r.items!)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AppCard(
                  padding: const EdgeInsets.all(12),
                  child: Row(children: [
                    Avatar(((b['creator'] as Map?)?['name'] as String?) ?? 'Learner', size: 42),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(((b['creator'] as Map?)?['name'] as String?) ?? 'Learner', style: AppText.heading(15, color: p.ink)),
                        Text([
                          if ((((b['creator'] as Map?)?['city'] as String?) ?? '').isNotEmpty) (b['creator'] as Map)['city'] as String,
                          (b['topicLabel'] as String?) ?? 'Mixed',
                        ].join(' · '), style: AppText.caption(color: p.muted, w: FontWeight.w500)),
                      ]),
                    ),
                    AppButton('Battle', kind: BtnKind.tint, height: 40, expand: false, fontSize: 13, onPressed: () {
                      ref.read(battleProvider.notifier).joinOpen(b);
                      context.push(R.battleMatch);
                    }),
                  ]),
                ),
              ),
          ];
        },
      ),
    ]);
  }
}

class _BattlesTab extends ConsumerWidget {
  const _BattlesTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.p;
    final user = ref.watch(userProvider);
    final c = ref.watch(contentProvider);
    final prog = ref.watch(progressProvider);
    final won = user.battlesWon + prog.botWon;
    final lost = user.battlesLost + prog.botLost;
    final total = won + lost;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(22)),
        child: Row(children: [
          const GloveBadge(size: 84),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('1 v 1 Battle', style: AppText.heading(22, color: Colors.white)),
              const SizedBox(height: 2),
              Text('5 rounds · 15 seconds each. Faster correct answers score more.', style: AppText.small(color: Colors.white.withValues(alpha: 0.85), w: FontWeight.w400)),
              const SizedBox(height: 12),
              AppButton('Find a real opponent', kind: BtnKind.yellow, height: 46, expand: false, fontSize: 14, onPressed: () => context.push(R.battle)),
            ]),
          ),
        ]),
      ),
      const SizedBox(height: 14),
      Row(children: [
        Expanded(child: StatTile(value: '$won', label: 'Won')),
        const SizedBox(width: 10),
        Expanded(child: StatTile(value: '$lost', label: 'Lost')),
        const SizedBox(width: 10),
        Expanded(child: StatTile(value: total == 0 ? '0%' : '${(won / total * 100).round()}%', label: 'Win rate')),
      ]),
      const _WaitingOpponents(),
      if (c.opponents.isNotEmpty) ...[
        const SizedBox(height: 18),
        Text('Practice against a sample opponent', style: AppText.h2(color: p.ink)),
        Text('Sample profiles, not real learners. Practice matches do not count for rankings.', style: AppText.small(color: p.muted, w: FontWeight.w400)),
        const SizedBox(height: 8),
      ],
      for (final o in c.opponents)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: AppCard(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Avatar(o.name, size: 42),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(o.name, style: AppText.heading(15, color: p.ink)), Text('${o.city} · ${o.won}W ${o.lost}L · ${o.xp} XP', style: AppText.caption(color: p.muted, w: FontWeight.w500))])),
              AppButton('Battle', kind: BtnKind.tint, height: 40, expand: false, fontSize: 13, onPressed: () => context.push(R.battle)),
            ]),
          ),
        ),
    ]);
  }
}

/// Promotion / demotion status for the week.
class PromotionScreen extends ConsumerWidget {
  const PromotionScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.p;
    final user = ref.watch(userProvider);
    final rank = ref.watch(myRankProvider);
    final prog = ref.watch(progressProvider);
    final table = ref.watch(leagueTableProvider);
    final tier = LeagueTier.values[user.leagueIndex.clamp(0, 5)];
    final next = LeagueTier.values[(user.leagueIndex + 1).clamp(0, 5)];
    final real = table.where((e) => !e.sample).toList();
    final inZone = rank <= promotionZoneSize;
    final cutoff = real.length >= promotionZoneSize ? real[promotionZoneSize - 1].xp : 0;
    final gap = (cutoff - user.weeklyXp + 1).clamp(0, 99999);
    return PageScaffold(
      title: 'Promotion',
      bottom: inZone
          ? AppButton('Keep earning XP', onPressed: () => context.go(R.practice))
          : Column(mainAxisSize: MainAxisSize.min, children: [
              AppButton('Take a quiz · +20 XP', onPressed: () => context.go(R.practice)),
              if (prog.stayOrders > 0) ...[
                const SizedBox(height: 8),
                AppButton('Use a stay order (${prog.stayOrders} left)', kind: BtnKind.outline, height: 48, icon: 'gavel', onPressed: () async {
                  final ok = await confirmDialog(context, title: 'Use a stay order?', message: 'It protects you from demotion this week. You have ${prog.stayOrders}.', confirm: 'Use it');
                  if (ok && context.mounted) {
                    ref.read(progressProvider.notifier).useStayOrder();
                    showToast(context, 'Demotion paused for this week', icon: 'gavel');
                  }
                }),
              ],
            ]),
      child: Column(children: [
        const SizedBox(height: 10),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          LeagueBadge(tier, size: 84),
          const SizedBox(width: 16),
          Sym('arrow_forward', size: 28, color: p.iconMuted),
          const SizedBox(width: 16),
          LeagueBadge(next, size: 84, locked: !inZone),
        ]),
        const SizedBox(height: 18),
        Text(inZone ? 'On track for ${next.title}' : 'Close to the promotion zone', textAlign: TextAlign.center, style: AppText.h1(color: p.ink)),
        const SizedBox(height: 6),
        Text(inZone ? 'You are #$rank. The top $promotionZoneSize at week end move up.' : 'You are #$rank. Earn $gap more XP to reach the top $promotionZoneSize.', textAlign: TextAlign.center, style: AppText.bodyText(color: p.muted)),
        const SizedBox(height: 22),
        AppCard(
          child: Column(children: [
            Row(children: [Text('Weekly XP', style: AppText.heading(14, color: p.muted)), const Spacer(), Text('${user.weeklyXp} / ${cutoff + 1}', style: AppText.heading(14, color: p.ink))]),
            const SizedBox(height: 10),
            BarProgress(value: (user.weeklyXp / (cutoff + 1)).clamp(0.0, 1.0), height: 12, color: inZone ? AppColors.mint : AppColors.primary),
          ]),
        ),
        if (ref.watch(serverLeagueProvider) != null) ...[
          const SizedBox(height: 10),
          Text('Standings are live. Moving between leagues at the end of the week is not switched on yet.', textAlign: TextAlign.center, style: AppText.small(color: p.muted, w: FontWeight.w400)),
        ],
        const SizedBox(height: 12),
        GroupCard(children: [
          const ListRow(icon: 'quiz', title: 'Daily quiz', trailingText: '+20 XP', chevron: false),
          const ListRow(icon: 'sports_mma', title: 'Win a battle', trailingText: 'No XP yet', chevron: false),
          const ListRow(icon: 'workspace_premium', title: 'Mock exam section', trailingText: '+40 XP', chevron: false),
        ]),
      ]),
    );
  }
}

/// Battle lobby: choose a topic, find an opponent.
class BattleLobbyScreen extends ConsumerStatefulWidget {
  const BattleLobbyScreen({super.key});

  @override
  ConsumerState<BattleLobbyScreen> createState() => _LobbyState();
}

class _LobbyState extends ConsumerState<BattleLobbyScreen> {
  String topic = 'Mixed';
  static const topics = [('Mixed', 'shuffle'), ('BNS and BNSS', 'gavel'), ('Constitution', 'account_balance'), ('Contract', 'handshake')];

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    final user = ref.watch(userProvider);
    return PageScaffold(
      title: 'Battle',
      bottom: Column(mainAxisSize: MainAxisSize.min, children: [
        AppButton('Find a real opponent', icon: 'search', onPressed: () {
          ref.read(battleProvider.notifier).findOnline(topic);
          context.push(R.battleMatch);
        }),
        if (ref.watch(contentProvider).opponents.isNotEmpty) ...[
          const SizedBox(height: 8),
          AppButton('Practice vs sample opponent', kind: BtnKind.outline, height: 48, icon: 'school', onPressed: () {
            ref.read(battleProvider.notifier).findMatch(topic);
            context.push(R.battleMatch);
          }),
        ],
      ]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF5B3FD9), Color(0xFF3A2A9E)]),
            boxShadow: [BoxShadow(color: const Color(0xFF3A2A9E).withValues(alpha: 0.28), blurRadius: 16, offset: const Offset(0, 7))],
          ),
          child: Column(children: [
            const GloveBadge(size: 128),
            const SizedBox(height: 6),
            Text('Pick your battlefield', textAlign: TextAlign.center, style: AppText.h1(color: Colors.white)),
          ]),
        ),
        const SizedBox(height: 20),
        Wrap(spacing: 10, runSpacing: 10, children: [
          for (final t in topics) FilterPill(t.$1, icon: t.$2, selected: topic == t.$1, onTap: () => setState(() => topic = t.$1)),
        ]),
        const SizedBox(height: 22),
        AppCard(
          child: Row(children: [
            Avatar(user.name, size: 44, imageUrl: user.pictureUrl),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(user.name, style: AppText.heading(16, color: p.ink)), Text('${user.battlesWon + ref.watch(progressProvider.select((p) => p.botWon))}W ${user.battlesLost + ref.watch(progressProvider.select((p) => p.botLost))}L ${user.weeklyXp > 0 ? ' · ${user.weeklyXp} XP this week' : ''}', style: AppText.caption(color: p.muted, w: FontWeight.w500))])),
          ]),
        ),
      ]),
    );
  }
}

/// "Opponent found" then the 3-2-1 countdown.
class BattleMatchScreen extends ConsumerStatefulWidget {
  const BattleMatchScreen({super.key});

  @override
  ConsumerState<BattleMatchScreen> createState() => _MatchState();
}

class _MatchState extends ConsumerState<BattleMatchScreen> {
  Timer? _backup;
  Timer? _beat;
  bool _countdownStarted = false;

  @override
  void initState() {
    super.initState();
    if (ref.read(battleProvider)?.phase == BattlePhase.found) _holdForAnimation();
  }

  @override
  void dispose() {
    _backup?.cancel();
    _beat?.cancel();
    super.dispose();
  }

  /// An opponent was found: let the strip finish coming to a stop on them, and only then start the countdown. The countdown is started
  /// once (by the stage when it has settled, or by this backup if that never happens), and only while the battle is still in "found".
  void _holdForAnimation() {
    ref.read(battleProvider.notifier).holdCountdown();
    _backup?.cancel();
    _backup = Timer(const Duration(seconds: 8), _startCountdown);
  }

  void _startCountdown() {
    if (_countdownStarted || !mounted) return;
    if (ref.read(battleProvider)?.phase != BattlePhase.found) return;
    _countdownStarted = true;
    _backup?.cancel();
    ref.read(battleProvider.notifier).startCountdown();
  }

  /// Real Arena learners for the strip: this week's league table from the backend, without the learner and without sample
  /// profiles. Nothing is made up; with no table (offline, signed out) the strip is empty and the stage shows a scanning ring.
  List<MatchPerson> _arenaPool() {
    final league = ref.read(serverLeagueProvider);
    if (league == null) return const [];
    return [
      for (final e in league.entries)
        if (!e.you && !e.sample && e.name.trim().isNotEmpty) MatchPerson(name: e.name.trim(), picture: e.avatarUrl),
    ].take(10).toList();
  }

  void _leave() {
    // Leaving a search cancels the open battle on the server (see BattleController.clear).
    ref.read(battleProvider.notifier).clear();
    context.go(R.arena);
  }

  @override
  Widget build(BuildContext context) {
    final b = ref.watch(battleProvider);
    final user = ref.watch(userProvider);
    ref.listen(battleProvider, (prev, next) {
      if (next?.phase == BattlePhase.live) context.pushReplacement(R.battleLive);
      // A new opponent was found (or a new search began): arm the countdown once per match.
      if (next?.phase == BattlePhase.found && prev?.phase != BattlePhase.found) {
        _countdownStarted = false;
        _holdForAnimation();
      }
    });
    if (b == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? context.go(R.arena) : null);
      return const Scaffold();
    }
    final searching = b.phase == BattlePhase.lobby;
    final counting = b.phase == BattlePhase.countdown;
    // The search ended without an opponent (timeout, no connection ...): the controller says why in `notice`.
    final failed = searching && b.notice != null;
    ref.listen(battleProvider.select((x) => x?.countdown), (prev, now) {
      if (now != null && now != prev && ref.read(battleProvider)?.phase == BattlePhase.countdown) playFx(ref, Fx.tick);
    });
    final title = counting ? 'Get ready' : (searching ? (failed ? 'Battle ended' : 'Finding an Opponent…') : (b.online || b.bot ? 'Opponent found' : 'Practice opponent'));
    final subtitle = counting ? 'The battle starts in…' : (searching ? (failed ? 'Nothing was lost.' : "Let's see who's ready to battle!") : 'Get ready to battle!');
    return Scaffold(
      backgroundColor: _matchBg.last,
      body: Container(
        decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: _matchBg)),
        child: Stack(children: [
          // Faint courtroom scenery behind everything: scales at the top right, a court building at the bottom.
          Positioned(top: 40, right: -18, child: IgnorePointer(child: Sym('balance', size: 150, color: Colors.white.withValues(alpha: 0.05)))),
          Positioned(left: 0, right: 0, bottom: 0, height: 190, child: IgnorePointer(child: CustomPaint(painter: _CourtPainter()))),
          SafeArea(
            // Fills the screen and centres its content; on a short phone (or with the ended panel showing) it scrolls instead of overflowing.
            child: CustomScrollView(slivers: [SliverFillRemaining(hasScrollBody: false, child: Column(children: [
              Row(children: [
                RoundIconButton('close', label: 'Cancel', color: Colors.white, onTap: _leave),
                const Expanded(child: _Brand()),
                const SizedBox(width: 48),
              ]),
              const Spacer(),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: Text(title, key: ValueKey(title), textAlign: TextAlign.center, style: AppText.display(color: AppColors.yellow).copyWith(fontSize: 28)),
              ),
              const SizedBox(height: 6),
              Text(subtitle, textAlign: TextAlign.center, style: AppText.body(15, color: Colors.white.withValues(alpha: 0.85))),
              if (b.topic.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(b.topic, style: AppText.small(color: Colors.white.withValues(alpha: 0.55), w: FontWeight.w600)),
              ],
              const SizedBox(height: 14),
              MatchStage(
                myName: user.name.trim().isEmpty ? 'You' : user.name,
                mySub: user.weeklyXp > 0 ? '${user.weeklyXp} XP' : '',
                myPicture: user.pictureUrl,
                matched: !searching,
                paused: failed,
                pool: _arenaPool(),
                opponentName: b.opponent.name,
                opponentSub: b.bot ? '${b.opponent.xp} XP' : (b.online ? b.opponent.city : '${b.opponent.city} · ${b.opponent.xp} XP · sample'),
                opponentPicture: b.opponent.avatarUrl,
                onCollide: () {
                  playFx(ref, Fx.impact);
                },
                // The strip has stopped on the opponent: a short moment to take it in, then the existing countdown.
                onSettled: () {
                  _beat?.cancel();
                  _beat = Timer(const Duration(milliseconds: 700), _startCountdown);
                },
              ),
              const SizedBox(height: 16),
              if (counting)
                _CountdownNumber(key: ValueKey(b.countdown), value: b.countdown)
              else if (failed)
                BattleEndedPanel(
                  reason: b.endedBecause,
                  detail: b.notice,
                  // A learner without an account cannot play real opponents, so "Try again" would only fail the same way.
                  onRetry: b.endedBecause == 'account' ? null : () => ref.read(battleProvider.notifier).findOnline(b.topic),
                  onPractice: ref.watch(contentProvider).opponents.isNotEmpty ? () => ref.read(battleProvider.notifier).findMatch(b.topic) : null,
                  onLeave: _leave,
                )
              else if (searching) ...[
                // No stopwatch: the moving rings already say it is looking, and a running clock only adds pressure.
                Container(
                  key: const Key('match-searching'),
                  padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                  decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.28), borderRadius: BorderRadius.circular(99), border: Border.all(color: AppColors.yellow.withValues(alpha: 0.55), width: 1.5)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Sym('search', size: 20, color: AppColors.yellow),
                    const SizedBox(width: 10),
                    Flexible(child: Text('Searching for opponent…', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.body(15, w: FontWeight.w600, color: Colors.white))),
                  ]),
                ),
                const SizedBox(height: 14),
                Pressable(
                  onTap: _leave,
                  semanticLabel: 'Cancel search',
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 13),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), border: Border.all(color: AppColors.yellow, width: 1.8)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Sym('close', size: 18, color: AppColors.yellow),
                      const SizedBox(width: 8),
                      Flexible(child: Text('Cancel search', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.heading(15, color: Colors.white))),
                    ]),
                  ),
                ),
              ] else
                Text(b.online ? 'Matched! The battle starts in a moment.' : 'Starting in a moment.', style: AppText.small(color: Colors.white.withValues(alpha: 0.8), w: FontWeight.w600)),
              const Spacer(flex: 2),
            ]))]),
          ),
        ]),
      ),
    );
  }
}

/// The deep indigo the finding screen sits on: the app's primary, taken darker.
const _matchBg = [Color(0xFF1B1250), Color(0xFF120B38), Color(0xFF0B0724)];

/// "Nyaya Kural" with the scales between two thin lines.
class _Brand extends StatelessWidget {
  const _Brand();

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        Text.rich(TextSpan(children: [
          TextSpan(text: 'Nyaya ', style: AppText.display(color: Colors.white).copyWith(fontSize: 22)),
          TextSpan(text: 'Kural', style: AppText.display(color: AppColors.yellow).copyWith(fontSize: 22)),
        ])),
        const SizedBox(height: 4),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Container(width: 56, height: 1, color: AppColors.yellow.withValues(alpha: 0.5)),
          const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Sym('balance', size: 16, color: AppColors.yellow)),
          Container(width: 56, height: 1, color: AppColors.yellow.withValues(alpha: 0.5)),
        ]),
      ]);
}

/// A faint court building (pediment, columns, steps) in the bottom corner of the screen.
class _CourtPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    final fill = Paint()..color = Colors.white.withValues(alpha: 0.045);
    final w = s.width * 0.62;
    final x0 = (s.width - w) / 2;
    final base = s.height;
    final top = base - 150;
    canvas.drawPath(Path()..moveTo(x0 - 10, top + 34)..lineTo(s.width / 2, top)..lineTo(x0 + w + 10, top + 34)..close(), fill);
    canvas.drawRect(Rect.fromLTWH(x0, top + 38, w, 8), fill);
    const n = 6;
    for (var i = 0; i < n; i++) {
      final cx = x0 + 10 + (w - 20) * i / (n - 1);
      canvas.drawRect(Rect.fromLTWH(cx - 7, top + 50, 14, 64), fill);
    }
    canvas.drawRect(Rect.fromLTWH(x0 - 8, base - 34, w + 16, 10), fill);
    canvas.drawRect(Rect.fromLTWH(x0 - 18, base - 24, w + 36, 24), fill);
  }

  @override
  bool shouldRepaint(_CourtPainter o) => false;
}

/// Big countdown digit with a ring that empties over the second.
class _CountdownNumber extends StatelessWidget {
  const _CountdownNumber({super.key, required this.value});
  final int value;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 120,
      height: 120,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 1, end: reducedMotion(context) ? 1 : 0),
        duration: const Duration(seconds: 1),
        builder: (_, v, child) => CustomPaint(painter: _CountRingPainter(v), child: child),
        child: Center(child: Text('$value', style: AppText.heading(72, color: AppColors.yellow))),
      ),
    );
  }
}

class _CountRingPainter extends CustomPainter {
  _CountRingPainter(this.v);
  final double v;

  @override
  void paint(Canvas canvas, Size s) {
    final r = Rect.fromCircle(center: s.center(Offset.zero), radius: s.width / 2 - 4);
    canvas.drawCircle(r.center, r.width / 2, Paint()..style = PaintingStyle.stroke..strokeWidth = 5..color = Colors.white.withValues(alpha: 0.12));
    canvas.drawArc(r, -math.pi / 2, 2 * math.pi * v, false, Paint()..style = PaintingStyle.stroke..strokeWidth = 5..strokeCap = StrokeCap.round..color = AppColors.yellow);
  }

  @override
  bool shouldRepaint(_CountRingPainter o) => o.v != v;
}

/// Live round.
class BattleLiveScreen extends ConsumerWidget {
  const BattleLiveScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.p;
    final b = ref.watch(battleProvider);
    final c = ref.watch(contentProvider);
    ref.listen(battleProvider, (prev, next) {
      if (next?.phase == BattlePhase.verdict) context.go(R.battleVerdict);
    });
    if (b == null || b.phase == BattlePhase.verdict) {
      // A finished match goes to its result screen. (It used to be sent to the Arena here as well, which raced with
      // the move to the result and could win, so the result was never shown.) With no battle at all, go to the Arena.
      final target = b == null ? R.arena : R.battleVerdict;
      WidgetsBinding.instance.addPostFrameCallback((_) => context.mounted ? context.go(target) : null);
      return const Scaffold();
    }
    final q = b.current ?? c.question(b.questionIds[b.index])!;
    final last = b.results.isNotEmpty && b.revealed ? b.results.last : null;
    final low = b.secondsLeft <= 5;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final ok = await confirmDialog(context, title: 'Forfeit battle?', message: 'You will lose this match.', confirm: 'Forfeit', danger: true);
        if (ok && context.mounted) {
          ref.read(battleProvider.notifier).clear();
          context.go(R.arena);
        }
      },
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: _ScoreBox(label: ref.watch(userProvider.select((u) => u.name.trim().isEmpty ? 'You' : u.name)), score: b.myScore, locked: b.locked, color: p.primary)),
                const SizedBox(width: 12),
                Ring(value: b.secondsLeft / BattleState.roundSeconds, size: 64, stroke: 6, color: low ? AppColors.wrong : AppColors.primary, track: p.border, child: Text('${b.secondsLeft}', style: AppText.heading(20, color: low ? AppColors.wrongText : p.ink))),
                const SizedBox(width: 12),
                Expanded(child: _ScoreBox(label: b.opponent.name, score: b.oppScore, locked: b.oppLocked, color: AppColors.coral, right: true, hidden: b.online)),
              ]),
              const SizedBox(height: 14),
              Text('Round ${b.index + 1} of ${BattleState.rounds}', style: AppText.caption(color: p.muted)),
              const SizedBox(height: 6),
              BarProgress(value: (b.index + (b.revealed ? 1 : 0)) / BattleState.rounds, height: 6),
              const SizedBox(height: 16),
              Expanded(
                child: SingleChildScrollView(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(q.stem, style: AppText.heading(19, color: p.ink, height: 1.35)),
                    const SizedBox(height: 16),
                    for (final (i, o) in q.options.indexed) Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: OptionTile(
                        letter: String.fromCharCode(65 + i),
                        text: o,
                        state: b.revealed ? (i == b.answerOf(q) ? OptionState.correct : (i == b.selected ? OptionState.wrong : OptionState.dim)) : (i == b.selected ? OptionState.selected : OptionState.idle),
                        onTap: b.locked || b.revealed ? null : () => ref.read(battleProvider.notifier).select(i),
                      ),
                    ),
                    if (b.waiting) Padding(padding: const EdgeInsets.only(top: 8), child: Text('All rounds answered. Waiting for ${b.opponent.name} to finish…', style: AppText.body(14, w: FontWeight.w600, color: p.muted))),
                    if (b.notice != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(b.notice!, style: AppText.body(14, w: FontWeight.w600, color: AppColors.wrongText))),
                    if (last != null && b.online)
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: AppColors.amberWash, borderRadius: BorderRadius.circular(14)),
                        child: Text(last.meCorrect == true ? 'Correct! +${last.me} points. The final score is shown when ${b.opponent.name} finishes.' : (last.meCorrect == null ? 'Time up. The final score is shown when ${b.opponent.name} finishes.' : 'Not this time. The final score is shown when ${b.opponent.name} finishes.'), style: AppText.body(14, w: FontWeight.w600, color: AppColors.ink)),
                      )
                    else if (last != null)
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: AppColors.amberWash, borderRadius: BorderRadius.circular(14)),
                        child: Text(last.meCorrect == true ? 'Correct! +${last.me} points. ${b.opponent.name} ${last.oppCorrect == true ? 'also scored +${last.opp}' : 'missed'}.' : (last.meCorrect == null ? 'Time up. ${b.opponent.name} ${last.oppCorrect == true ? 'scored +${last.opp}' : 'missed too'}.' : 'Not this time. ${b.opponent.name} ${last.oppCorrect == true ? 'scored +${last.opp}' : 'missed too'}.'), style: AppText.body(14, w: FontWeight.w600, color: AppColors.ink)),
                      ),
                  ]),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _ScoreBox extends StatelessWidget {
  const _ScoreBox({required this.label, required this.score, required this.locked, required this.color, this.right = false, this.hidden = false});
  final bool hidden;
  final String label;
  final int score;
  final bool locked;
  final Color color;
  final bool right;

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    return Column(crossAxisAlignment: right ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
      Row(mainAxisSize: MainAxisSize.min, children: [
        if (right) ...[if (locked) const Sym('lock', size: 14, color: AppColors.mint, fill: true), const SizedBox(width: 4)],
        Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.caption(color: p.muted))),
        if (!right) ...[const SizedBox(width: 4), if (locked) const Sym('lock', size: 14, color: AppColors.mint, fill: true)],
      ]),
      Text(hidden ? '?' : '$score', style: AppText.heading(30, color: color)),
    ]);
  }
}
