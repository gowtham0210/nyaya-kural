import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../state/app_state.dart';
import '../state/progress_state.dart';
import '../state/reminder_state.dart';

/// Keeps the phone's reminder schedule up to date: when the app starts, when it returns to the front, when the reminder
/// settings change, and when the learner finishes today's practice. See [planReminders].
class ReminderSync extends ConsumerStatefulWidget {
  const ReminderSync({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<ReminderSync> createState() => _ReminderSyncState();
}

class _ReminderSyncState extends ConsumerState<ReminderSync> with WidgetsBindingObserver {
  void _sync({bool justEnabled = false}) => ref.read(reminderControllerProvider.notifier).sync(justEnabled: justEnabled);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _sync();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _sync();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(settingsProvider.select((s) => (s.onboarded, s.streakReminder, s.reminderHour, s.reminderMinute)), (prev, next) {
      _sync(justEnabled: prev != null && !prev.$2 && next.$2);
    });
    ref.listen(progressProvider.select((p) => p.activeToday), (_, _) => _sync());
    return widget.child;
  }
}
