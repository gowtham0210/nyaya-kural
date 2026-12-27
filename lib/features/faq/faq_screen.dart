import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/routes.dart';
import '../../state/faq_saved.dart';
import '../../core/widgets/feedback.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/widgets/buttons.dart';
import '../../core/constants/assets.dart';
import '../../core/widgets/media.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/scaffolds.dart';
import '../../core/widgets/surfaces.dart';
import '../../core/widgets/sym.dart';
import 'faq_actions.dart';
import 'faq_models.dart';
import 'faq_rich_text.dart';
import 'faq_state.dart';

/// Nyaya Kural - Legal FAQs: a category filter, a question-title search, an accordion (one open at a time) and pages.
/// The questions come from the backend (what the CMS published); this screen holds no FAQ text of its own.
class LegalFaqScreen extends ConsumerStatefulWidget {
  const LegalFaqScreen({super.key});

  @override
  ConsumerState<LegalFaqScreen> createState() => _LegalFaqScreenState();
}

class _LegalFaqScreenState extends ConsumerState<LegalFaqScreen> {
  final _search = TextEditingController();
  final _top = GlobalKey();
  Timer? _debounce;

  /// The category chosen in the dropdown (its id). It only takes effect when Apply is pressed.
  String? _pending;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _apply() => ref.read(faqViewProvider.notifier).applyCategory(_pending);

  /// Waits for a pause in typing, so the server is asked once and not for every letter.
  void _onSearch(String v) {
    setState(() {});
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => ref.read(faqViewProvider.notifier).setQuery(v));
  }

  void _clearSearch() {
    _debounce?.cancel();
    _search.clear();
    setState(() {});
    ref.read(faqViewProvider.notifier).setQuery('');
  }

  void _toPage(int page) {
    ref.read(faqViewProvider.notifier).goToPage(page);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _top.currentContext;
      if (c != null && c.mounted) Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    final cats = ref.watch(faqCategoriesProvider);
    final view = ref.watch(faqViewProvider);
    final page = ref.watch(faqPageProvider);
    final categories = cats.value ?? const <FaqCategory>[];
    final pendingValid = categories.any((c) => c.id == _pending);
    final appliedName = [for (final c in categories) if (c.id == view.categoryId) c.name].firstOrNull;

    return PageScaffold(
      title: "FAQ's",
      child: Column(
        key: _top,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Nyaya Kural · Legal FAQs', style: AppText.small(color: p.muted, w: FontWeight.w600)),
          const SizedBox(height: 14),
          Text('Category', style: AppText.small(color: p.ink, w: FontWeight.w600)),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: _CategoryDropdown(value: pendingValid ? _pending : null, categories: categories, onChanged: (v) => setState(() => _pending = v))),
              const SizedBox(width: 10),
              SizedBox(width: 96, child: AppButton('Apply', height: 52, fontSize: 15, onPressed: _apply)),
            ],
          ),
          if (cats.hasError && !cats.isLoading)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(children: [
                Expanded(child: Text('The categories could not be loaded.', style: AppText.small(color: p.muted))),
                Pressable(key: const ValueKey('faq-categories-retry'), onTap: () => ref.invalidate(faqCategoriesProvider), child: Padding(padding: const EdgeInsets.all(8), child: Text('Retry', style: AppText.body(14, w: FontWeight.w700, color: p.primary)))),
              ]),
            ),
          const SizedBox(height: 12),
          AppField(
            controller: _search,
            hint: 'Search questions',
            icon: 'search',
            textInputAction: TextInputAction.search,
            onChanged: _onSearch,
            suffix: _search.text.isEmpty
                ? null
                : Pressable(semanticLabel: 'Clear search', onTap: _clearSearch, child: Padding(padding: const EdgeInsets.all(6), child: Sym('close', size: 18, color: p.iconMuted))),
          ),
          const SizedBox(height: 16),
          ..._content(context, page, view, appliedName),
        ],
      ),
    );
  }

  List<Widget> _content(BuildContext context, AsyncValue<FaqPageResult> page, FaqView view, String? appliedName) {
    final data = page.value;
    if (data == null) {
      if (page.hasError && !page.isLoading) return [_LoadError(message: _messageOf(page.error), onRetry: () => ref.invalidate(faqPageProvider))];
      return [const Padding(key: ValueKey('faq-loading'), padding: EdgeInsets.symmetric(vertical: 40), child: Center(child: CircularProgressIndicator()))];
    }
    return [
      _Summary(page: data, category: appliedName, query: view.query, loading: page.isLoading),
      const SizedBox(height: 10),
      if (page.hasError && !page.isLoading) ...[_LoadError(message: _messageOf(page.error), onRetry: () => ref.invalidate(faqPageProvider)), const SizedBox(height: 10)],
      if (data.total == 0)
        _Empty(
          query: view.query.trim(),
          category: appliedName,
          onClear: () {
            _debounce?.cancel();
            _search.clear();
            setState(() => _pending = null);
            ref.read(faqViewProvider.notifier)
              ..setQuery('')
              ..applyCategory(null);
          },
        )
      else ...[
        for (final f in data.items)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: FaqTile(key: ValueKey(f.id), faq: f, open: view.expandedId == f.id, onTap: () => ref.read(faqViewProvider.notifier).toggle(f.id)),
          ),
        if (data.totalPages > 1) ...[
          const SizedBox(height: 8),
          FaqPager(page: data.page, count: data.totalPages, onPage: _toPage),
        ],
      ],
    ];
  }

  String _messageOf(Object? e) => e is FaqException ? e.message : 'The questions could not be loaded. Please try again.';
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    return AppCard(
      key: const ValueKey('faq-error'),
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
      child: Column(
        children: [
          Sym('warning', size: 34, color: p.iconMuted),
          const SizedBox(height: 10),
          Text("Couldn't load the questions", style: AppText.h2(color: p.ink)),
          const SizedBox(height: 6),
          Text(message, textAlign: TextAlign.center, style: AppText.bodyText(color: p.muted)),
          const SizedBox(height: 16),
          AppButton('Try again', kind: BtnKind.outline, height: 48, onPressed: onRetry),
        ],
      ),
    );
  }
}

class _CategoryDropdown extends StatelessWidget {
  const _CategoryDropdown({required this.value, required this.categories, required this.onChanged});
  final String? value;
  final List<FaqCategory> categories;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: p.border, width: 1.5)),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          key: const ValueKey('faq-category'),
          value: value ?? '',
          isExpanded: true,
          dropdownColor: p.surface,
          borderRadius: BorderRadius.circular(14),
          icon: Sym('expand_more', size: 22, color: p.iconMuted),
          style: AppText.body(15, w: FontWeight.w500, color: p.ink),
          items: [
            DropdownMenuItem(value: '', child: Text('All categories', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.body(15, color: p.muted))),
            for (final c in categories) DropdownMenuItem(value: c.id, child: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => onChanged(v == null || v.isEmpty ? null : v),
        ),
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.page, required this.category, required this.query, required this.loading});
  final FaqPageResult page;
  final String? category;
  final String query;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    final scope = category ?? 'All categories';
    final text = page.total == 0 ? '0 questions' : 'Showing ${page.from}-${page.to} of ${page.total}';
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(color: p.primaryTint, borderRadius: BorderRadius.circular(999)),
          child: Text(scope, style: AppText.caption(color: p.primaryText, w: FontWeight.w700)),
        ),
        Text(text, style: AppText.small(color: p.muted)),
        if (loading) const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
      ],
    );
  }
}

/// One question. Tapping it opens the answer; the parent keeps only one open.
class FaqTile extends ConsumerWidget {
  const FaqTile({super.key, required this.faq, required this.open, required this.onTap});
  final LegalFaq faq;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.p;
    final base = AppText.body(15, color: p.ink, height: 1.6);
    final bold = base.copyWith(fontWeight: FontWeight.w800, color: p.primaryText);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
      decoration: BoxDecoration(
        color: open ? p.primaryTintLight : p.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: open ? p.primary : p.border, width: open ? 1.5 : 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            button: true,
            expanded: open,
            label: faq.question,
            child: ExcludeSemantics(
              child: Pressable(
                onTap: onTap,
                scale: 0.99,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: Text(faq.question, style: AppText.heading(15, w: FontWeight.w700, color: p.ink, height: 1.4))),
                      const SizedBox(width: 8),
                      AnimatedRotation(turns: open ? 0.5 : 0, duration: const Duration(milliseconds: 220), child: Sym('expand_more', size: 24, color: open ? p.primary : p.iconMuted)),
                    ],
                  ),
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: open
                ? Padding(
                    key: ValueKey('faq-answer-${faq.id}'),
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Divider(height: 1, color: p.border),
                        const SizedBox(height: 12),
                        Text.rich(TextSpan(children: faqSpans(faq.answer, base: base, bold: bold))),
                        const SizedBox(height: 14),
                        FaqActions(faq: faq),
                      ],
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

/// Under an open answer: Save, Share, the source (when the CMS has published one) and Ask Senior.
class FaqActions extends ConsumerWidget {
  const FaqActions({super.key, required this.faq});
  final LegalFaq faq;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.p;
    final saved = ref.watch(savedFaqsProvider.select((l) => l.any((x) => x.id == faq.id)));

    Widget chip({required Key key, required String icon, required String label, required VoidCallback onTap, bool fill = false, Color? color}) => Pressable(
          key: key,
          onTap: onTap,
          semanticLabel: label,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(12), border: Border.all(color: p.border)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Sym(icon, size: 18, color: color ?? p.ink, fill: fill),
              const SizedBox(width: 6),
              Text(label, style: AppText.body(14, w: FontWeight.w700, color: color ?? p.ink)),
            ]),
          ),
        );

    Widget? chipSource() => chip(
            key: ValueKey('faq-source-${faq.id}'),
            icon: 'link',
            label: faq.sourceLabel,
            color: faq.sourceUri == null ? null : p.primary,
            onTap: () async {
              final u = faq.sourceUri;
              if (u == null) {
                showToast(context, 'Source: ${faq.sourceLabel}', icon: 'link');
                return;
              }
              final ok = await ref.read(faqOpenUrlProvider)(u);
              if (!ok && context.mounted) showToast(context, 'Could not open the link', icon: 'info');
            },
          );

    final source = faq.hasSource ? chipSource() : null;
    // Save, Share and Ask Senior always sit on one line: if the phone is narrow they shrink a little instead of wrapping.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            chip(
              key: ValueKey('faq-save-${faq.id}'),
              icon: 'bookmark',
              label: saved ? 'Saved' : 'Save',
              fill: saved,
              color: saved ? p.primary : null,
              onTap: () {
                final now = ref.read(savedFaqsProvider.notifier).toggle(faq);
                showToast(context, now ? 'Saved. Find it under Saved, FAQs' : 'Removed from Saved', icon: 'bookmark');
              },
            ),
            const SizedBox(width: 8),
            chip(
              key: ValueKey('faq-share-${faq.id}'),
              icon: 'ios_share',
              label: 'Share',
              onTap: () async {
                try {
                  await ref.read(faqShareProvider)(faqShareText(faq), faq.question);
                } catch (_) {
                  if (context.mounted) showToast(context, 'Could not open sharing on this device', icon: 'info');
                }
              },
            ),
            const SizedBox(width: 8),
            Pressable(
              key: ValueKey('faq-ask-${faq.id}'),
              onTap: () => context.push(R.ask, extra: faq),
              semanticLabel: 'Ask Senior',
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(12)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Pic(Img.owlAvatar, size: 26),
                  const SizedBox(width: 6),
                  Text('Ask Senior', style: AppText.body(14, w: FontWeight.w700, color: Colors.white)),
                ]),
              ),
            ),
          ]),
        ),
        if (source != null) ...[const SizedBox(height: 8), source],
      ],
    );
  }
}

/// `Previous  1  2  3  Next`, like search results.
class FaqPager extends StatelessWidget {
  const FaqPager({super.key, required this.page, required this.count, required this.onPage});
  final int page;
  final int count;
  final ValueChanged<int> onPage;

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    Widget text(String label, VoidCallback onTap, {Key? key}) => Pressable(
          key: key,
          onTap: onTap,
          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10), child: Text(label, style: AppText.body(14, w: FontWeight.w700, color: p.primary))),
        );
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (page > 1) text('Previous', () => onPage(page - 1), key: const ValueKey('faq-prev')),
        for (final n in faqPageWindow(page, count))
          if (n == null)
            Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: Text('…', style: AppText.body(14, color: p.muted)))
          else
            Pressable(
              key: ValueKey('faq-page-$n'),
              onTap: () => onPage(n),
              semanticLabel: 'Page $n',
              child: Container(
                width: 38,
                height: 38,
                margin: const EdgeInsets.symmetric(horizontal: 3, vertical: 3),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: n == page ? AppColors.primary : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text('$n', style: AppText.body(14, w: FontWeight.w700, color: n == page ? Colors.white : p.ink)),
              ),
            ),
        if (page < count) text('Next', () => onPage(page + 1), key: const ValueKey('faq-next')),
      ],
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.query, required this.category, required this.onClear});
  final String query;
  final String? category;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    final what = query.isNotEmpty ? 'No question titles match "$query"${category == null ? '' : ' in $category'}.' : 'There are no questions here yet.';
    return AppCard(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
      child: Column(
        children: [
          Sym('search', size: 36, color: p.iconMuted),
          const SizedBox(height: 10),
          Text('No questions found', style: AppText.h2(color: p.ink)),
          const SizedBox(height: 6),
          Text(what, textAlign: TextAlign.center, style: AppText.bodyText(color: p.muted)),
          const SizedBox(height: 16),
          AppButton('Clear search and category', kind: BtnKind.outline, height: 48, onPressed: onClear),
        ],
      ),
    );
  }
}
