import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_env.dart';
import '../../data/models/discover.dart';
import '../faq/faq_actions.dart' show faqShareProvider;

/// The official download link used in shared messages, or null when the build was not given a valid https one.
String? validDownloadUrl(String raw) {
  final u = Uri.tryParse(raw.trim());
  return u != null && u.isScheme('https') && u.host.isNotEmpty ? u.toString() : null;
}

/// The message shared from a judgment: its own title and summary (never hard-coded), a short line about the app and the
/// download link. The link line is left out, not faked, when the build has no official link configured.
String judgmentShareText(Judgment j, {String downloadUrl = AppEnv.appDownloadUrl}) {
  final summary = (j.summary.trim().isNotEmpty ? j.summary : j.held).trim();
  final link = validDownloadUrl(downloadUrl);
  final b = StringBuffer()
    ..writeln('⚖️ Daily Judgment – ${j.title.trim()}')
    ..writeln();
  if (summary.isNotEmpty) {
    b
      ..writeln(summary)
      ..writeln();
  }
  b
    ..writeln('Learn Indian law. One case a day.')
    ..writeln()
    ..write('Explore more daily judgments and legal updates on Nyaya Kural.');
  if (link != null) {
    b
      ..writeln()
      ..writeln()
      ..write('Download the app: $link');
  }
  return b.toString();
}

/// Opens the system share sheet (WhatsApp and every other app that accepts text). Tests replace
/// [faqShareProvider], which this uses, so no real sheet opens.
final judgmentShareProvider = Provider<Future<void> Function(Judgment j)>((ref) {
  final share = ref.watch(faqShareProvider);
  return (j) => share(judgmentShareText(j), j.title);
});
