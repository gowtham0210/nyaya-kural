import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/boot.dart';
import 'core/app_env.dart';
import 'data/remote/backend_auth.dart';
import 'data/repositories/backend_content_source.dart';
import 'data/repositories/cms_content_source.dart';
import 'data/repositories/content_source.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  final prefs = await SharedPreferences.getInstance();
  await BackendAuth.instance.init(prefs: prefs);

  // Production (every release build) shows only what the backend provides. Development builds keep the built-in
  // sample content, overlaid with whatever the CMS has published.
  // The condition is a compile-time constant, so a release build does not even contain the sample content.
  final Future<AppContent> Function() loader = AppEnv.noDemoData
      ? () => BackendContentSource(prefs).load()
      : () => CmsContentSource(const MockContentSource(), prefs).load();
  runApp(NyayaBoot(prefs: prefs, loader: loader));
}
