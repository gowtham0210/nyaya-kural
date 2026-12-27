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

  /// "Nyaya Kural - Legal FAQs", which shows what the CMS published (read from the backend; there is no bundled sample
  /// content). Off unless the build asks for it, in any mode:
  ///
  ///   flutter run --dart-define=LEGAL_FAQ_PREVIEW_ENABLED=true
  ///   flutter build apk --release --dart-define=LEGAL_FAQ_PREVIEW_ENABLED=true
  ///
  /// Without the flag the screen, its route and its Home card are left out of the build. Pass the flag to ship it.
  static const bool legalFaqPreview = bool.fromEnvironment('LEGAL_FAQ_PREVIEW_ENABLED');

  /// The official download link added to shared judgments ("Download the app: ..."). The project has no verified store
  /// listing to read it from, so it is supplied by the build and nothing is invented:
  ///
  ///   flutter build apk --release --dart-define=APP_DOWNLOAD_URL=https://play.google.com/store/apps/details?id=...
  ///
  /// Empty (or not an https link) leaves the "Download the app" line out of the shared message.
  static const String appDownloadUrl = String.fromEnvironment('APP_DOWNLOAD_URL');
}
