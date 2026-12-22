import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../core/constants/assets.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/media.dart';
import '../../data/remote/backend_auth.dart';
import '../../state/account.dart';
import '../../state/app_state.dart';

/// True when a registered (not guest) account is signed in on this device.
bool hasRealAccount() => BackendAuth.instance.signedIn && !BackendAuth.instance.isAnonymous;

/// Profile, rewards and battles belong to a registered account. In the production app a visitor who skipped sign-up
/// sees an invitation to register or sign in instead; nothing is shown from, or written to, any other account.
class AccountGate extends ConsumerWidget {
  const AccountGate({super.key, required this.child, this.reason = 'Create a free account to keep your progress, rewards and battles.'});
  final Widget child;
  final String reason;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(accountIdProvider); // rebuilds on sign-in, registration and sign-out
    if (!ref.watch(noDemoDataProvider) || hasRealAccount()) return child;
    final p = context.p;
    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Pic(Img.owlPoint, size: 150),
                const SizedBox(height: 12),
                Text('Sign in to continue', textAlign: TextAlign.center, style: AppText.heading(24, color: p.ink)),
                const SizedBox(height: 8),
                Text(reason, textAlign: TextAlign.center, style: AppText.bodyText(color: p.muted)),
                const SizedBox(height: 22),
                AppButton('Create an account', onPressed: () => context.push(R.signUp)),
                const SizedBox(height: 8),
                AppButton('Sign in', kind: BtnKind.outline, onPressed: () => context.push(R.signIn)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
