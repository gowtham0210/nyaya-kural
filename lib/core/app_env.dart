import 'package:flutter/foundation.dart';

/// Build-time switches.
class AppEnv {
  const AppEnv._();

  /// Production mode: the backend is the only source of content. No bundled sample content, sample learner, sample
  /// league, sample opponents or sample exam attempts are loaded, and nothing is scored with answers stored in the app.
  ///
  /// Always true in a release build. In debug/profile builds it is off (so the app runs offline with sample content)
  /// unless you ask for it: `flutter run --dart-define=NO_DEMO_DATA=true`.
  static const bool noDemoData = kReleaseMode || bool.fromEnvironment('NO_DEMO_DATA');

  /// Internal preview of "Nyaya Kural - Legal FAQs", which shows what the CMS published (read from the backend; there is no
  /// bundled sample content). Off by default.
  ///
  /// Switch it on for development only: `flutter run --dart-define=LEGAL_FAQ_PREVIEW_ENABLED=true`.
  /// A release build can never turn it on, even if the flag is passed: `kReleaseMode` is a compile-time constant, so the
  /// screen, its route and its entry point are removed from a release build by the compiler.
  static const bool legalFaqPreview = !kReleaseMode && bool.fromEnvironment('LEGAL_FAQ_PREVIEW_ENABLED');
}
