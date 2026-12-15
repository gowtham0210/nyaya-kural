import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/app_state.dart';
import '../../state/server_sync.dart';
import 'backend_auth.dart';
import 'cms_remote.dart';

/// Uploads the profile fields the learner typed on this device (debounced) and reads the account's server-side data
/// back. It never sends demo profile values or the app's local totals.
class LearnerSync extends ConsumerStatefulWidget {
  const LearnerSync({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<LearnerSync> createState() => _LearnerSyncState();
}

class _LearnerSyncState extends ConsumerState<LearnerSync> {
  Timer? _t;

  void _schedule([Duration d = const Duration(seconds: 2)]) {
    _t?.cancel();
    _t = Timer(d, _send);
  }

  Future<void> _send() async {
    final users = ref.read(userProvider.notifier);
    // Only what the learner typed is uploaded. Demo profile values (city, college, bio, phone) and the app's local
    // totals are never sent, and nothing is sent (and no guest account is created) when there is nothing typed.
    final typed = users.typedProfile();
    if (typed.isNotEmpty) {
      final ok = await const CmsRemote().registerUser(typed);
      if (!ok) return; // keep the typed fields; the next change or sign-in retries
      users.markUploaded(typed);
    }
    // Once this install has an account, read its server-side data back (profile, saved/read items, settings).
    if (mounted && BackendAuth.instance.signedIn) await ref.read(serverSyncProvider.notifier).pull();
  }

  void _authChanged() {
    if (BackendAuth.instance.signedIn) _schedule(const Duration(milliseconds: 300));
  }

  @override
  void initState() {
    super.initState();
    _schedule(const Duration(seconds: 1));
    BackendAuth.instance.changes.addListener(_authChanged);
  }

  @override
  void dispose() {
    BackendAuth.instance.changes.removeListener(_authChanged);
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Only profile edits trigger a send; server-synced totals changing must not (that would loop).
    ref.listen(userProvider.select((u) => [u.name, u.handle, u.phone, u.city, u.college, u.bio].join('\u0000')), (_, _) => _schedule());
    return widget.child;
  }
}
