import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/faq/faq_models.dart';
import 'account.dart';
import 'app_state.dart';

/// Legal FAQs the learner bookmarked. The whole question is kept on the device (the FAQs are fetched a page at a time, so an
/// id alone could not be shown later). Kept per account, newest first, and never sent to the backend.
class SavedFaqsNotifier extends Notifier<List<LegalFaq>> {
  String get _key => scopedKey('faq_saved_v1', ref.read(accountIdProvider));

  @override
  List<LegalFaq> build() {
    ref.watch(accountIdProvider);
    final raw = ref.read(prefsProvider).getString(_key);
    if (raw == null) return const [];
    try {
      return [for (final x in jsonDecode(raw) as List) LegalFaq.fromJson((x as Map).cast<String, dynamic>())];
    } catch (_) {
      return const [];
    }
  }

  bool isSaved(String id) => state.any((f) => f.id == id);

  /// Returns true when the question is now saved.
  bool toggle(LegalFaq f) {
    final saved = isSaved(f.id);
    state = saved ? [for (final x in state) if (x.id != f.id) x] : [f, ...state];
    ref.read(prefsProvider).setString(_key, jsonEncode([for (final x in state) x.toJson()]));
    return !saved;
  }
}

final savedFaqsProvider = NotifierProvider<SavedFaqsNotifier, List<LegalFaq>>(SavedFaqsNotifier.new);
