/// One question and answer in Nyaya Kural - Legal FAQs, as published in the CMS.
///
/// [answer] is plain text with `**bold**` markers around the words to highlight, for example
/// `The **Act** empowers **citizens**.` The CMS stores exactly this string.
class LegalFaq {
  const LegalFaq({
    required this.id,
    required this.categoryId,
    required this.category,
    required this.question,
    required this.answer,
    this.sourceName = '',
    this.sourceUrl = '',
  });

  final String id;
  final String categoryId;

  /// The category's name.
  final String category;
  final String question;
  final String answer;

  /// Where the answer comes from, for example "India Code" (empty until the CMS publishes a source for the question).
  final String sourceName;

  /// A link to that source (empty when there is none). Only https links are ever opened.
  final String sourceUrl;

  bool get hasSource => sourceName.trim().isNotEmpty || sourceUri != null;

  /// The link as a safe https [Uri], or null.
  Uri? get sourceUri {
    final u = Uri.tryParse(sourceUrl.trim());
    return u != null && u.scheme == 'https' && u.host.isNotEmpty ? u : null;
  }

  /// What the Source chip shows: the name the CMS gave, otherwise "Official Source".
  String get sourceLabel => sourceName.trim().isEmpty ? 'Official Source' : sourceName.trim();

  Map<String, String> toJson() => {'id': id, 'categoryId': categoryId, 'category': category, 'question': question, 'answer': answer, 'sourceName': sourceName, 'sourceUrl': sourceUrl};

  static LegalFaq fromJson(Map<String, dynamic> m) => LegalFaq(
        id: '${m['id'] ?? ''}',
        categoryId: '${m['categoryId'] ?? ''}',
        category: '${m['category'] ?? ''}',
        question: '${m['question'] ?? ''}',
        answer: '${m['answer'] ?? ''}',
        sourceName: '${m['sourceName'] ?? ''}',
        sourceUrl: '${m['sourceUrl'] ?? ''}',
      );
}

/// A category a learner can pick (only active categories are sent by the server).
class FaqCategory {
  const FaqCategory({required this.id, required this.name, required this.faqCount});
  final String id;
  final String name;

  /// Published questions in it.
  final int faqCount;
}

/// One page of questions, with the totals the server counted for the applied category and search.
class FaqPageResult {
  const FaqPageResult({required this.items, required this.page, required this.limit, required this.total, required this.totalPages});
  final List<LegalFaq> items;
  final int page;
  final int limit;
  final int total;
  final int totalPages;

  /// 1-based number of the first and last question on this page (0 when there are none).
  int get from => total == 0 ? 0 : (page - 1) * limit + 1;
  int get to => total == 0 ? 0 : from + items.length - 1;
}

/// Why the questions could not be loaded, in words a learner can read.
class FaqException implements Exception {
  const FaqException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Where the FAQs come from: the backend (see LegalFaqApi). Tests give another implementation.
abstract class FaqSource {
  const FaqSource();

  /// The categories to offer, in the order the CMS set. Throws [FaqException].
  Future<List<FaqCategory>> categories();

  /// One page for the applied category and search (question titles only). [seed] keeps the order stable for a whole app
  /// session. Throws [FaqException].
  Future<FaqPageResult> page({String? categoryId, String search = '', required int page, required int limit, required String seed});
}
