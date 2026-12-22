import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/remote/legal_faq_api.dart';
import 'faq_models.dart';

/// Where the FAQs come from: the backend, which serves what the CMS published. Tests override this one provider.
final faqSourceProvider = Provider<FaqSource>((ref) => LegalFaqApi());

/// The random source for the session seed (tests give it a seed).
final faqRandomProvider = Provider<Random>((ref) => Random());

/// Sent with every page request. The server uses it to put the questions in one stable, shuffled order, so the order
/// stays the same across pages, categories and searches, and only changes when the app is started again. The provider
/// is never invalidated by filters, pages or rebuilds.
final faqSessionSeedProvider = Provider<String>((ref) {
  final r = ref.watch(faqRandomProvider);
  return [for (var i = 0; i < 16; i++) r.nextInt(16).toRadixString(16)].join();
});

/// The categories to offer. Loaded again when the learner presses Retry.
final faqCategoriesProvider = FutureProvider.autoDispose<List<FaqCategory>>((ref) async {
  final all = await ref.watch(faqSourceProvider).categories();
  // The server lists every active category, even one with no published FAQs. Offer only categories that have questions.
  return [for (final c in all) if (c.faqCount > 0 && c.name.trim().isNotEmpty) c];
}, retry: (_, _) => null);

const faqPageSize = 10;

/// What the learner has applied on the Legal FAQs screen.
class FaqView {
  const FaqView({this.categoryId, this.query = '', this.page = 1, this.expandedId});

  /// The applied category, or null for every category mixed together.
  final String? categoryId;

  /// The search text. The server matches it against question titles only, never against answers.
  final String query;
  final int page;

  /// The one question that is open (null when all are closed).
  final String? expandedId;
}

class FaqController extends Notifier<FaqView> {
  @override
  FaqView build() => const FaqView();

  /// Apply: show only [categoryId] (null returns to the mixed list). Starts again from page 1.
  void applyCategory(String? categoryId) {
    state = FaqView(categoryId: categoryId, query: state.query);
  }

  void setQuery(String query) {
    if (query == state.query) return;
    state = FaqView(categoryId: state.categoryId, query: query);
  }

  void goToPage(int page) {
    state = FaqView(categoryId: state.categoryId, query: state.query, page: page);
  }

  /// Opens [id], closing whichever question was open. Tapping the open one closes it.
  void toggle(String id) {
    state = FaqView(categoryId: state.categoryId, query: state.query, page: state.page, expandedId: state.expandedId == id ? null : id);
  }
}

final faqViewProvider = NotifierProvider.autoDispose<FaqController, FaqView>(FaqController.new);

/// The page the view asks for, fetched from the server. A newer view replaces an older one, so a slow answer to an
/// earlier search can never overwrite the current one. If the page asked for is past the end (the content shrank), the
/// last page is shown instead.
final faqPageProvider = FutureProvider.autoDispose<FaqPageResult>((ref) async {
  final v = ref.watch(faqViewProvider);
  final source = ref.watch(faqSourceProvider);
  final seed = ref.watch(faqSessionSeedProvider);
  var r = await source.page(categoryId: v.categoryId, search: v.query, page: v.page, limit: faqPageSize, seed: seed);
  if (r.items.isEmpty && r.total > 0 && v.page > r.totalPages) {
    r = await source.page(categoryId: v.categoryId, search: v.query, page: r.totalPages, limit: faqPageSize, seed: seed);
  }
  return r;
}, retry: (_, _) => null);

/// The page buttons to show, Google style: `1 2 3 ... 9`. A null entry is the gap.
List<int?> faqPageWindow(int current, int count) {
  if (count <= 7) return [for (var i = 1; i <= count; i++) i];
  final shown = <int>{1, count, current - 1, current, current + 1}..removeWhere((n) => n < 1 || n > count);
  final sorted = shown.toList()..sort();
  final out = <int?>[];
  for (var i = 0; i < sorted.length; i++) {
    if (i > 0 && sorted[i] - sorted[i - 1] > 1) out.add(null);
    out.add(sorted[i]);
  }
  return out;
}
