import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/theme/app_colors.dart';
import '../data/remote/learner_sync.dart';
import '../data/repositories/backend_content_source.dart';
import '../data/repositories/content_source.dart';
import '../state/app_state.dart';
import 'app.dart';
import 'reminder_sync.dart';

/// Loads the content, then starts the app.
///
/// While the content loads it shows a spinner. If it cannot be loaded (and no earlier copy of the backend's content is
/// on the device) it shows the reason and a Try again button, never sample content in its place.
class NyayaBoot extends StatefulWidget {
  const NyayaBoot({super.key, required this.prefs, required this.loader});
  final SharedPreferences prefs;
  final Future<AppContent> Function() loader;

  @override
  State<NyayaBoot> createState() => _BootState();
}

class _BootState extends State<NyayaBoot> {
  AppContent? _content;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final c = await widget.loader();
      if (mounted) setState(() => _content = c);
    } on ContentUnavailable catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Something went wrong while loading. Please try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _content;
    if (c != null) {
      return ProviderScope(
        overrides: [prefsProvider.overrideWithValue(widget.prefs), contentProvider.overrideWithValue(c)],
        child: const LearnerSync(child: ReminderSync(child: NyayaKuralApp())),
      );
    }
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: AppColors.primary),
      home: Scaffold(
        backgroundColor: const Color(0xFFF6F5FF),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Image.asset('assets/app/owl-think-256.png', width: 120, height: 120),
              const SizedBox(height: 20),
              if (_error == null) ...[
                const CircularProgressIndicator(),
                const SizedBox(height: 16),
                const Text('Loading Nyaya Kural…', style: TextStyle(color: AppColors.ink, fontSize: 15)),
              ] else ...[
                const Text('Could not load', style: TextStyle(color: AppColors.ink, fontSize: 20, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.ink, fontSize: 15)),
                const SizedBox(height: 20),
                FilledButton(onPressed: _load, child: const Text('Try again')),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}
