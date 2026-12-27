import '../../features/faq/faq_models.dart';
import 'backend_auth.dart';

/// Nyaya Kural - Legal FAQs from the backend (the content the CMS publishes). Public and read-only: no sign-in is needed.
///
///   GET /legal-faqs/categories            active categories, with the number of published FAQs
///   GET /legal-faqs?category_id&search&page&limit&seed   published FAQs, in a stable per-session order
///
/// The server decides what a learner may see (published FAQs of active categories only); nothing here filters or reorders.
class LegalFaqApi extends FaqSource {
  LegalFaqApi({BackendAuth? auth}) : _authOverride = auth;
  final BackendAuth? _authOverride;
  BackendAuth get _auth => _authOverride ?? BackendAuth.instance;

  @override
  Future<List<FaqCategory>> categories() async {
    final r = await _auth.publicGet('/legal-faqs/categories');
    _check(r.status, r.code, r.message);
    final d = r.data;
    if (d is! List) throw const FaqException('The server sent something unexpected. Please try again.');
    return [for (final x in d) _category(x)];
  }

  @override
  Future<FaqPageResult> page({String? categoryId, String search = '', required int page, required int limit, required String seed}) async {
    final q = <String, String>{
      'page': '$page',
      'limit': '$limit',
      'seed': seed,
      if (categoryId != null && categoryId.isNotEmpty) 'category_id': categoryId,
      if (search.trim().isNotEmpty) 'search': search.trim(),
    };
    final r = await _auth.publicGet('/legal-faqs?${Uri(queryParameters: q).query}');
    _check(r.status, r.code, r.message);
    final d = r.data;
    if (d is! List) throw const FaqException('The server sent something unexpected. Please try again.');
    final total = (r.meta['total'] as num?)?.toInt() ?? d.length;
    final pages = (r.meta['totalPages'] as num?)?.toInt() ?? (total == 0 ? 1 : (total + limit - 1) ~/ limit);
    return FaqPageResult(items: [for (final x in d) _faq(x)], page: (r.meta['page'] as num?)?.toInt() ?? page, limit: limit, total: total, totalPages: pages);
  }

  void _check(int status, String code, String message) {
    if (status >= 200 && status < 300) return;
    if (status == 0) throw FaqException(code == 'TIMEOUT' ? 'The server took too long to answer. Try again.' : 'Cannot reach the server. Check your connection and try again.');
    if (status == 429) throw const FaqException('Too many requests. Please wait a moment and try again.');
    if (status >= 500) throw const FaqException('The server had a problem. Please try again shortly.');
    throw FaqException(message.isEmpty ? 'The questions could not be loaded.' : message);
  }

  FaqCategory _category(dynamic x) {
    final m = x is Map ? x : const {};
    return FaqCategory(id: '${m['id'] ?? ''}', name: '${m['name'] ?? ''}', faqCount: (m['faqCount'] as num?)?.toInt() ?? 0);
  }

  LegalFaq _faq(dynamic x) {
    final m = x is Map ? x : const {};
    return LegalFaq(id: '${m['id'] ?? ''}', categoryId: '${m['categoryId'] ?? ''}', category: '${m['categoryName'] ?? ''}', question: '${m['question'] ?? ''}',
      answer: '${m['answer'] ?? ''}',
      // The CMS will publish these two fields; until then they are absent and the Source chip is simply not shown.
      sourceName: '${m['sourceName'] ?? m['source'] ?? ''}',
      sourceUrl: '${m['sourceUrl'] ?? ''}',
    );
  }
}
