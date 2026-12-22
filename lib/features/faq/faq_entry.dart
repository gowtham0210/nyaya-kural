import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/routes.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/widgets/surfaces.dart';
import '../../core/widgets/sym.dart';

/// Home-screen entry for Nyaya Kural - Legal FAQs. Only built when `AppEnv.legalFaqPreview` is on.
class LegalFaqEntryCard extends StatelessWidget {
  const LegalFaqEntryCard({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    return AppCard(
      onTap: () => context.push(R.legalFaq),
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: p.primaryTint, borderRadius: BorderRadius.circular(14)),
            child: Center(child: Sym('quiz', size: 24, color: p.primary)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Nyaya Kural – Legal FAQs', style: AppText.heading(15, color: p.ink)),
                Text('Quick answers to common legal questions', style: AppText.small(color: p.muted, w: FontWeight.w400)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Sym('chevron_right', size: 22, color: p.iconMuted),
        ],
      ),
    );
  }
}
