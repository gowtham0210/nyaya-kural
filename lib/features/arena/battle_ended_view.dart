import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/sym.dart';

/// Why a battle ended before it began, in words for the learner (see `BattleState.endedBecause`).
class BattleEndedText {
  const BattleEndedText(this.headline, this.body, this.icon);
  final String headline;
  final String body;
  final String icon;

  static BattleEndedText of(String? reason) => switch (reason) {
        'declined' => const BattleEndedText('Battle rejected', 'The other player is no longer available, so this battle was cancelled before it started.', 'close'),
        'offline' => const BattleEndedText('Battle cancelled', "We couldn't reach the server, so the battle didn't start. Check your connection and try again.", 'info'),
        'account' => const BattleEndedText('Sign in to battle', 'Real opponents need an account. Practice matches are open to everyone.', 'shield'),
        'noOpponent' => const BattleEndedText('No opponent available', 'Nobody was ready to play right now. Try again in a moment.', 'search'),
        _ => const BattleEndedText('Battle cancelled', "The battle couldn't start. Nothing was lost; try again or play a practice match.", 'info'),
      };
}

/// The rejected / cancelled state of a battle: what happened, a reassurance that nothing changed, and the ways onward.
/// Dark and themed like the result screens (a calm rose accent instead of the win green).
class BattleEndedPanel extends StatelessWidget {
  const BattleEndedPanel({super.key, required this.reason, this.detail, this.onRetry, this.onPractice, required this.onLeave});
  final String? reason;

  /// The controller's own message, shown when it says more than the standard text.
  final String? detail;
  final VoidCallback? onRetry;
  final VoidCallback? onPractice;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    final t = BattleEndedText.of(reason);
    final extra = detail != null && detail!.trim().isNotEmpty && detail != t.body ? detail! : null;
    return Container(
      key: const Key('battle-ended'),
      margin: const EdgeInsets.symmetric(horizontal: 20),
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 14),
      decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(22), border: Border.all(color: p.border, width: 1.5)),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(shape: BoxShape.circle, color: p.primaryTint),
          child: Center(child: Sym(t.icon, size: 26, color: p.primary)),
        ),
        const SizedBox(height: 12),
        Text(t.headline, key: const Key('battle-ended-title'), textAlign: TextAlign.center, style: AppText.heading(22, color: p.ink)),
        const SizedBox(height: 6),
        Text(t.body, textAlign: TextAlign.center, style: AppText.body(14, color: p.muted)),
        if (extra != null) ...[
          const SizedBox(height: 6),
          Text(extra, textAlign: TextAlign.center, style: AppText.small(color: p.muted, w: FontWeight.w500)),
        ],
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(color: AppColors.amberWash, borderRadius: BorderRadius.circular(99)),
          child: Text('Your rank, XP and coins did not change.', textAlign: TextAlign.center, style: AppText.caption(color: AppColors.ink, w: FontWeight.w600)),
        ),
        const SizedBox(height: 14),
        if (onRetry != null) AppButton('Try again', icon: 'replay', height: 48, onPressed: onRetry),
        if (onPractice != null) ...[
          const SizedBox(height: 8),
          AppButton('Play a practice match', kind: BtnKind.outline, icon: 'school', height: 46, onPressed: onPractice),
        ],
        const SizedBox(height: 4),
        TextLink('Back to Arena', onTap: onLeave),
      ]),
    );
  }
}
