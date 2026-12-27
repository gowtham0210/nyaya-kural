import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_env.dart';
import '../discover/judgment_share.dart' show validDownloadUrl;
import 'faq_models.dart';
import 'faq_rich_text.dart';

/// How much of the answer goes into a shared message: enough to be useful, short enough to read in a chat.
const faqShareAnswerLimit = 280;

/// The first part of [text] (at most [limit] characters), cut at the end of a sentence or at a word, with "…" when shortened.
String faqBrief(String text, {int limit = faqShareAnswerLimit}) {
  final t = text.trim().replaceAll(RegExp(r'\s*\n\s*'), ' ');
  if (t.length <= limit) return t;
  final head = t.substring(0, limit);
  final stop = head.lastIndexOf(RegExp(r'[.!?](\s|$)'));
  if (stop >= limit ~/ 2) return head.substring(0, stop + 1);
  final sp = head.lastIndexOf(' ');
  return '${(sp > 0 ? head.substring(0, sp) : head).trimRight()}…';
}

/// The message a learner shares for one FAQ, written for WhatsApp (single asterisks are bold there) and readable anywhere:
/// the question and a short answer taken from the FAQ itself, the source when the CMS has one, a line about the app and the
/// official download link. The link line is left out, never invented, when the build has no valid https link configured.
String faqShareText(LegalFaq f, {String downloadUrl = AppEnv.appDownloadUrl}) {
  final link = validDownloadUrl(downloadUrl);
  final b = StringBuffer()
    ..writeln('⚖️ *Legal FAQ – Nyaya Kural*')
    ..writeln()
    ..writeln('*Question:* ${f.question.trim()}')
    ..writeln()
    ..writeln('*Answer:* ${faqBrief(faqPlain(f.answer))}');
  if (f.hasSource) {
    b
      ..writeln()
      ..write('Source: ${f.sourceLabel}');
    if (f.sourceUri != null) b.write(' (${f.sourceUri})');
    b.writeln();
  }
  b
    ..writeln()
    ..writeln('Want to learn more about Indian law?')
    ..writeln()
    ..write('Explore daily legal updates, quizzes, judgments and more with Nyaya Kural.');
  if (link != null) {
    b
      ..writeln()
      ..writeln()
      ..write('📲 Download Nyaya Kural: $link');
  }
  return b.toString();
}

/// Opens the system share sheet. Tests replace it.
final faqShareProvider = Provider<Future<void> Function(String text, String subject)>((ref) {
  return (text, subject) async {
    await SharePlus.instance.share(ShareParams(text: text, subject: subject));
  };
});

/// Opens a link outside the app (the browser). False when nothing could open it. Tests replace it.
final faqOpenUrlProvider = Provider<Future<bool> Function(Uri url)>((ref) {
  return (url) async {
    try {
      return await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  };
});
