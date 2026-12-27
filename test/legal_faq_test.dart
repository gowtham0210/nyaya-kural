import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nyaya_kural/app/app.dart';
import 'package:nyaya_kural/app/router.dart';
import 'package:nyaya_kural/app/routes.dart';
import 'package:nyaya_kural/core/app_env.dart';
import 'package:nyaya_kural/data/remote/backend_auth.dart';
import 'package:nyaya_kural/data/remote/legal_faq_api.dart';
import 'package:nyaya_kural/data/remote/token_store.dart';
import 'package:nyaya_kural/data/repositories/content_source.dart';
import 'package:nyaya_kural/features/faq/faq_models.dart';
import 'package:nyaya_kural/features/faq/faq_rich_text.dart';
import 'package:nyaya_kural/features/faq/faq_screen.dart';
import 'package:nyaya_kural/features/faq/faq_state.dart';
import 'package:nyaya_kural/state/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ---------------------------------------------------------------------------------------------------------------------
// Test data. These are fixtures for the tests only: the app itself holds no FAQ text, it reads the CMS content from the
// backend. The fake behaves like the server's public API: published FAQs only, search on question titles, a stable order
// per seed, and pages.
// ---------------------------------------------------------------------------------------------------------------------
const alpha = FaqCategory(id: 'c-alpha', name: 'Alpha law', faqCount: 12);
const beta = FaqCategory(id: 'c-beta', name: 'Beta law', faqCount: 8);
const gamma = FaqCategory(id: 'c-gamma', name: 'Gamma law', faqCount: 5);

List<LegalFaq> _fixtures() {
  final out = <LegalFaq>[];
  void add(FaqCategory c, int n) {
    for (var i = 1; i <= n; i++) {
      out.add(LegalFaq(
        id: '${c.id}-$i',
        categoryId: c.id,
        category: c.name,
        question: 'What is rule $i of ${c.name}${i % 4 == 0 ? ' (2005)' : ''}?',
        answer: 'Rule $i says the **${c.name}** applies to **everyone**. It is the answer text of ${c.id}-$i.',
      ));
    }
  }

  add(alpha, 12);
  add(beta, 8);
  add(gamma, 5);
  return out;
}

class FakeFaqSource extends FaqSource {
  FakeFaqSource({List<FaqCategory>? categories, List<LegalFaq>? faqs}) : cats = categories ?? const [alpha, beta, gamma], faqs = faqs ?? _fixtures();
  final List<FaqCategory> cats;
  final List<LegalFaq> faqs;
  final pageCalls = <({String? categoryId, String search, int page, int limit, String seed})>[];
  int categoryCalls = 0;
  Completer<void>? gate;
  Object? failure;

  @override
  Future<List<FaqCategory>> categories() async {
    categoryCalls++;
    if (failure != null) throw failure!;
    return cats;
  }

  @override
  Future<FaqPageResult> page({String? categoryId, String search = '', required int page, required int limit, required String seed}) async {
    pageCalls.add((categoryId: categoryId, search: search, page: page, limit: limit, seed: seed));
    if (gate != null) await gate!.future;
    if (failure != null) throw failure!;
    final ordered = [...faqs]..shuffle(Random(seed.hashCode)); // the same seed, the same order
    final q = search.trim().toLowerCase();
    final list = [for (final f in ordered) if ((categoryId == null || f.categoryId == categoryId) && (q.isEmpty || f.question.toLowerCase().contains(q))) f];
    final pages = list.isEmpty ? 1 : (list.length + limit - 1) ~/ limit;
    return FaqPageResult(items: list.skip((page - 1) * limit).take(limit).toList(), page: page, limit: limit, total: list.length, totalPages: pages);
  }
}

ProviderContainer _container(FakeFaqSource source, {int seed = 1, SharedPreferences? prefs}) {
  final c = ProviderContainer(overrides: [
    faqSourceProvider.overrideWithValue(source),
    faqRandomProvider.overrideWithValue(Random(seed)),
    if (prefs != null) prefsProvider.overrideWithValue(prefs),
  ]);
  addTearDown(c.dispose);
  return c;
}

Future<ProviderContainer> _pump(WidgetTester t, FakeFaqSource source, {Size size = const Size(390, 900), int seed = 1}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({});
  final c = _container(source, seed: seed, prefs: await SharedPreferences.getInstance());
  await t.pumpWidget(UncontrolledProviderScope(container: c, child: const MaterialApp(home: LegalFaqScreen())));
  await t.pumpAndSettle();
  return c;
}

Finder get _tiles => find.byType(FaqTile);
List<String> _questions(WidgetTester t) => [for (final w in t.widgetList<FaqTile>(_tiles)) w.faq.question];

Future<void> _choose(WidgetTester t, String category) async {
  await t.tap(find.byKey(const ValueKey('faq-category')));
  await t.pumpAndSettle();
  await t.tap(find.text(category).last);
  await t.pumpAndSettle();
}

Future<void> _type(WidgetTester t, String text) async {
  await t.enterText(find.byType(TextField), text);
  await t.pump(const Duration(milliseconds: 400)); // the search waits for a pause in typing
  await t.pumpAndSettle();
}

// ----------------------------------------------------------------------------------- the real client against a fake HTTP
class _Http {
  final calls = <http.Request>[];
  Future<http.Response> Function(http.Request) reply = (_) async => http.Response('{}', 200);
  late final client = MockClient((req) async {
    calls.add(req);
    return reply(req);
  });
  LegalFaqApi api() => LegalFaqApi(auth: BackendAuth(client: client, store: MemoryTokenStore(), baseUrl: 'http://api.test/api/v1'));
}

http.Response _json(Object body, [int status = 200]) => http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});
Map<String, dynamic> _faqJson(int i, {String cat = 'Consumer rights'}) => {
      'id': 'f$i',
      'categoryId': 'c1',
      'categoryName': cat,
      'categorySlug': 'consumer-rights',
      'question': 'Question $i?',
      'answer': 'The **answer** $i.',
    };

void main() {
  group('the backend client (LegalFaqApi)', () {
    test('categories: asks the public endpoint without a token, and reads id, name and count', () async {
      final h = _Http()
        ..reply = (_) async => _json({
              'success': true,
              'data': [
                {'id': 'c1', 'name': 'Consumer rights', 'slug': 'consumer-rights', 'faqCount': 3},
                {'id': 'c2', 'name': 'Tenancy', 'faqCount': 0},
              ],
            });
      final cats = await h.api().categories();
      expect(cats.map((c) => (c.id, c.name, c.faqCount)), [('c1', 'Consumer rights', 3), ('c2', 'Tenancy', 0)]);
      expect(h.calls.single.method, 'GET');
      expect(h.calls.single.url.toString(), 'http://api.test/api/v1/legal-faqs/categories');
      expect(h.calls.single.headers.containsKey('Authorization'), isFalse, reason: 'public content needs no sign-in');
    });

    test('a page: sends page, limit, seed, category and the search text; reads the questions and the totals', () async {
      final h = _Http()
        ..reply = (_) async => _json({
              'success': true,
              'data': [_faqJson(1), _faqJson(2)],
              'meta': {'page': 2, 'limit': 10, 'total': 12, 'totalPages': 2, 'seed': 'abc123'},
            });
      final r = await h.api().page(categoryId: 'c1', search: '  tax & fees ', page: 2, limit: 10, seed: 'abc123');
      final u = h.calls.single.url;
      expect(u.path, '/api/v1/legal-faqs');
      expect(u.queryParameters, {'page': '2', 'limit': '10', 'seed': 'abc123', 'category_id': 'c1', 'search': 'tax & fees'});
      expect(h.calls.single.headers.containsKey('Authorization'), isFalse);
      expect((r.total, r.page, r.totalPages, r.items.length), (12, 2, 2, 2));
      expect(r.items.first.question, 'Question 1?');
      expect(r.items.first.answer, 'The **answer** 1.', reason: 'wording and bold markers arrive untouched');
      expect((r.from, r.to), (11, 12));
    });

    test('no category and a blank search send neither parameter', () async {
      final h = _Http()..reply = (_) async => _json({'success': true, 'data': [], 'meta': {'page': 1, 'limit': 10, 'total': 0, 'totalPages': 1}});
      final r = await h.api().page(search: '   ', page: 1, limit: 10, seed: 's');
      expect(h.calls.single.url.queryParameters.keys.toSet(), {'page', 'limit', 'seed'});
      expect(r.total, 0);
      expect(r.items, isEmpty);
      expect((r.from, r.to), (0, 0));
    });

    test('every failure becomes a readable FaqException, never another exception', () async {
      Future<String> msg(Future<http.Response> Function(http.Request) reply) async {
        final h = _Http()..reply = reply;
        try {
          await h.api().page(page: 1, limit: 10, seed: 's');
        } on FaqException catch (e) {
          return e.message;
        }
        return 'no error';
      }

      expect(await msg((_) async => throw const SocketException('down')), contains('Cannot reach the server'));
      expect(await msg((_) async => _json({'success': false, 'error': {'code': 'INTERNAL_ERROR', 'message': 'x'}}, 500)), contains('server had a problem'));
      expect(await msg((_) async => _json({'success': false, 'error': {'code': 'RATE_LIMITED', 'message': 'x'}}, 429)), contains('Too many requests'));
      expect(await msg((_) async => _json({'success': false, 'error': {'code': 'VALIDATION_ERROR', 'message': 'seed is wrong'}}, 400)), 'seed is wrong');
      expect(await msg((_) async => _json({'success': true, 'data': {'not': 'a list'}})), contains('unexpected'));
      expect(await msg((_) async => http.Response('<html>', 200)), contains('unexpected'));
      expect(await msg((_) async => _json({'success': false, 'error': {'code': 'NOT_FOUND'}}, 404)), contains('could not be loaded'));
    });
  });

  group('rich text', () {
    TextStyle b(bool bold) => TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w400);
    test('bold only the marked words', () {
      final spans = faqSpans('The **Right to Information Act, 2005** empowers **citizens**.', base: b(false), bold: b(true)).cast<TextSpan>();
      expect([for (final s in spans) s.text], ['The ', 'Right to Information Act, 2005', ' empowers ', 'citizens', '.']);
      expect([for (final s in spans) s.style!.fontWeight == FontWeight.w800], [false, true, false, true, false]);
    });

    test('an unmatched marker is left as written', () {
      final spans = faqSpans('a **b', base: b(false), bold: b(true)).cast<TextSpan>();
      expect(spans.single.text, 'a **b');
    });

    test('HTML is never interpreted: it stays visible as plain text', () {
      final spans = faqSpans('a <b>tag</b> and **bold**', base: b(false), bold: b(true)).cast<TextSpan>();
      expect(spans.map((s) => s.text).join(), 'a <b>tag</b> and bold');
      expect(faqPlain('a **b** c'), 'a b c');
    });
  });

  group('state', () {
    test('ten per page, the server counts the pages, and filters go back to page 1', () async {
      final fake = FakeFaqSource();
      final c = _container(fake);
      var r = await c.read(faqPageProvider.future);
      expect((r.items.length, r.total, r.totalPages), (10, 25, 3));
      c.read(faqViewProvider.notifier).goToPage(3);
      r = await c.read(faqPageProvider.future);
      expect((r.items.length, r.page), (5, 3));
      c.read(faqViewProvider.notifier).applyCategory('c-alpha');
      expect(c.read(faqViewProvider).page, 1);
      r = await c.read(faqPageProvider.future);
      expect((r.total, r.totalPages), (12, 2));
      c.read(faqViewProvider.notifier).goToPage(1);
      c.read(faqViewProvider.notifier).setQuery('2005');
      expect(c.read(faqViewProvider).page, 1);
      r = await c.read(faqPageProvider.future);
      expect(r.items.every((f) => f.question.contains('2005') && f.categoryId == 'c-alpha'), isTrue);
    });

    test('one session seed goes with every request, so the order never changes while the app runs', () async {
      final fake = FakeFaqSource();
      final c = _container(fake, seed: 7);
      final first = (await c.read(faqPageProvider.future)).items.map((f) => f.id).toList();
      c.read(faqViewProvider.notifier).applyCategory('c-beta');
      await c.read(faqPageProvider.future);
      c.read(faqViewProvider.notifier).applyCategory(null);
      expect((await c.read(faqPageProvider.future)).items.map((f) => f.id).toList(), first, reason: 'the same mixed order comes back');
      expect(fake.pageCalls.map((x) => x.seed).toSet().length, 1);
      expect(RegExp(r'^[0-9a-f]{16}$').hasMatch(fake.pageCalls.first.seed), isTrue);
    });

    test('a new session gets a new seed', () {
      final a = _container(FakeFaqSource(), seed: 1).read(faqSessionSeedProvider);
      final b = _container(FakeFaqSource(), seed: 2).read(faqSessionSeedProvider);
      expect(a, isNot(b));
      final x = ProviderContainer();
      final y = ProviderContainer();
      addTearDown(x.dispose);
      addTearDown(y.dispose);
      expect(x.read(faqSessionSeedProvider), isNot(y.read(faqSessionSeedProvider)));
    });

    test('a page past the end (the content shrank) shows the last page instead', () async {
      final c = _container(FakeFaqSource());
      c.read(faqViewProvider.notifier).goToPage(99);
      final r = await c.read(faqPageProvider.future);
      expect((r.page, r.items.length), (3, 5));
    });

    test('a failure is reported, not hidden, and a retry asks again', () async {
      final fake = FakeFaqSource()..failure = const FaqException('Cannot reach the server.');
      final c = _container(fake);
      await expectLater(c.read(faqPageProvider.future), throwsA(isA<FaqException>()));
      fake.failure = null;
      c.invalidate(faqPageProvider);
      expect((await c.read(faqPageProvider.future)).total, 25);
    });

    test('page buttons', () {
      expect(faqPageWindow(1, 3), [1, 2, 3]);
      expect(faqPageWindow(1, 12), [1, 2, null, 12]);
      expect(faqPageWindow(6, 12), [1, null, 5, 6, 7, null, 12]);
      expect(faqPageWindow(12, 12), [1, null, 11, 12]);
    });
  });

  group('screen', () {
    testWidgets('opens with ten questions from the server, its categories and pages', (t) async {
      final fake = FakeFaqSource();
      await _pump(t, fake);
      expect(find.text("FAQ's"), findsOneWidget);
      expect(find.text('Category'), findsOneWidget);
      expect(find.text('Apply'), findsOneWidget);
      expect(find.text('Search questions'), findsOneWidget);
      expect(_tiles, findsNWidgets(10));
      expect(find.text('Showing 1-10 of 25'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('faq-category')));
      await t.pumpAndSettle();
      for (final n in ['Alpha law', 'Beta law', 'Gamma law']) {
        expect(find.text(n), findsWidgets);
      }
      await t.tap(find.text('All categories').last);
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.byKey(const ValueKey('faq-next')), 300, scrollable: find.byType(Scrollable).first);
      expect(find.byKey(const ValueKey('faq-page-2')), findsOneWidget);
      expect(find.byKey(const ValueKey('faq-prev')), findsNothing, reason: 'no Previous on page 1');
      expect(fake.categoryCalls, 1);
      expect(t.takeException(), isNull);
    });

    testWidgets('the category list offers only categories that have questions', (t) async {
      const empty = FaqCategory(id: 'c-empty', name: 'Empty law', faqCount: 0);
      await _pump(t, FakeFaqSource(categories: const [alpha, empty, beta]));
      await t.tap(find.byKey(const ValueKey('faq-category')));
      await t.pumpAndSettle();
      expect(find.text('Alpha law'), findsWidgets);
      expect(find.text('Beta law'), findsWidgets);
      expect(find.text('Empty law'), findsNothing);
    });

    testWidgets('shows a loading indicator until the server answers', (t) async {
      final fake = FakeFaqSource()..gate = Completer<void>();
      t.view.physicalSize = const Size(390, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final c = _container(fake);
      await t.pumpWidget(UncontrolledProviderScope(container: c, child: const MaterialApp(home: LegalFaqScreen())));
      await t.pump();
      expect(find.byKey(const ValueKey('faq-loading')), findsOneWidget);
      expect(_tiles, findsNothing);
      fake.gate!.complete();
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('faq-loading')), findsNothing);
      expect(_tiles, findsNWidgets(10));
    });

    testWidgets('a failed load says so and Try again loads it', (t) async {
      final fake = FakeFaqSource()..failure = const FaqException('Cannot reach the server. Check your connection and try again.');
      await _pump(t, fake);
      expect(find.byKey(const ValueKey('faq-error')), findsOneWidget);
      expect(find.text("Couldn't load the questions"), findsOneWidget);
      expect(find.textContaining('Cannot reach the server'), findsOneWidget);
      expect(find.byKey(const ValueKey('faq-categories-retry')), findsOneWidget);
      fake.failure = null;
      await t.tap(find.text('Try again'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('faq-error')), findsNothing);
      expect(_tiles, findsNWidgets(10));
    });

    testWidgets('only one question stays open, and its answer is the CMS text with the bold words', (t) async {
      final c = await _pump(t, FakeFaqSource());
      final items = (await c.read(faqPageProvider.future)).items;
      Finder answer(String id) => find.byKey(ValueKey('faq-answer-$id'));
      await t.tap(find.text(items[0].question));
      await t.pumpAndSettle();
      expect(answer(items[0].id), findsOneWidget);
      expect(find.textContaining('It is the answer text of ${items[0].id}'), findsOneWidget);
      expect(find.textContaining('**'), findsNothing, reason: 'the markers are never shown');
      await t.tap(find.text(items[1].question));
      await t.pumpAndSettle();
      expect(answer(items[0].id), findsNothing, reason: 'the first closes');
      expect(answer(items[1].id), findsOneWidget);
      await t.tap(find.text(items[1].question));
      await t.pumpAndSettle();
      expect(answer(items[1].id), findsNothing, reason: 'tapping the open one closes it');
    });

    testWidgets('choosing a category does nothing until Apply; Apply asks the server for that category; clearing returns the mix', (t) async {
      final fake = FakeFaqSource();
      final c = await _pump(t, fake);
      final mixed = _questions(t);
      final calls = fake.pageCalls.length;
      await _choose(t, 'Alpha law');
      expect(_questions(t), mixed, reason: 'not applied yet');
      expect(fake.pageCalls.length, calls, reason: 'the server is not asked before Apply');
      await t.tap(find.text('Apply'));
      await t.pumpAndSettle();
      expect(fake.pageCalls.last.categoryId, 'c-alpha');
      expect(t.widgetList<FaqTile>(_tiles).every((w) => w.faq.category == 'Alpha law'), isTrue);
      expect(find.text('Showing 1-10 of 12'), findsOneWidget);

      await _choose(t, 'All categories');
      await t.tap(find.text('Apply'));
      await t.pumpAndSettle();
      expect(c.read(faqViewProvider).categoryId, isNull);
      expect(_questions(t), mixed, reason: 'the same mixed order comes back, not a new shuffle');
    });

    testWidgets('search asks the server once after a pause, narrows the applied category, and shows an empty state', (t) async {
      final fake = FakeFaqSource();
      await _pump(t, fake);
      final calls = fake.pageCalls.length;
      await t.enterText(find.byType(TextField), '2');
      await t.enterText(find.byType(TextField), '20');
      await t.enterText(find.byType(TextField), '2005');
      await t.pump(const Duration(milliseconds: 100));
      expect(fake.pageCalls.length, calls, reason: 'still typing: nothing sent');
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(fake.pageCalls.length, calls + 1, reason: 'one request for the whole word');
      expect(fake.pageCalls.last.search, '2005');
      expect(_tiles, findsWidgets);
      expect(_questions(t).every((q) => q.contains('2005')), isTrue);

      await _choose(t, 'Beta law');
      await t.tap(find.text('Apply'));
      await t.pumpAndSettle();
      expect(t.widgetList<FaqTile>(_tiles).every((w) => w.faq.category == 'Beta law' && w.faq.question.contains('2005')), isTrue);

      await _type(t, 'zzzz');
      expect(find.text('No questions found'), findsOneWidget);
      await t.tap(find.text('Clear search and category'));
      await t.pumpAndSettle();
      expect(_tiles, findsNWidgets(10));
    });

    testWidgets('a slow answer to an earlier search never overwrites the newer one', (t) async {
      final fake = FakeFaqSource();
      await _pump(t, fake);
      fake.gate = Completer<void>();
      await t.enterText(find.byType(TextField), 'Gamma');
      await t.pump(const Duration(milliseconds: 400));
      final slow = fake.gate!;
      fake.gate = null; // the next request answers at once
      await t.enterText(find.byType(TextField), 'Beta');
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(_questions(t).every((q) => q.contains('Beta')), isTrue);
      slow.complete(); // the old "Gamma" answer arrives late
      await t.pumpAndSettle();
      expect(_questions(t).every((q) => q.contains('Beta')), isTrue);
    });

    testWidgets('pages: Next, a number and Previous; opening a page closes the open question', (t) async {
      final fake = FakeFaqSource();
      final c = await _pump(t, fake);
      final page1 = _questions(t);
      await t.tap(find.text(page1.first));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.byKey(const ValueKey('faq-next')), 300, scrollable: find.byType(Scrollable).first);
      await t.tap(find.byKey(const ValueKey('faq-next')));
      await t.pumpAndSettle();
      expect(c.read(faqViewProvider).page, 2);
      expect(c.read(faqViewProvider).expandedId, isNull);
      expect(fake.pageCalls.last.page, 2);
      expect(_questions(t), isNot(page1));
      await t.scrollUntilVisible(find.byKey(const ValueKey('faq-prev')), 300, scrollable: find.byType(Scrollable).first);
      await t.tap(find.byKey(const ValueKey('faq-prev')));
      await t.pumpAndSettle();
      expect(_questions(t), page1, reason: 'going back shows the same questions');
      await t.scrollUntilVisible(find.byKey(const ValueKey('faq-page-3')), 300, scrollable: find.byType(Scrollable).first);
      await t.tap(find.byKey(const ValueKey('faq-page-3')));
      await t.pumpAndSettle();
      expect(c.read(faqViewProvider).page, 3);
      expect(_tiles, findsNWidgets(5));
    });

    testWidgets('a CMS with no published FAQs shows the empty state, not an error', (t) async {
      await _pump(t, FakeFaqSource(categories: const [], faqs: const []));
      expect(find.text('No questions found'), findsOneWidget);
      expect(find.text('There are no questions here yet.'), findsOneWidget);
      expect(find.byKey(const ValueKey('faq-error')), findsNothing);
    });

    testWidgets('an ordinary rebuild does not reshuffle or ask the server again', (t) async {
      final fake = FakeFaqSource();
      final c = await _pump(t, fake);
      final before = _questions(t);
      final calls = fake.pageCalls.length;
      await t.pumpWidget(UncontrolledProviderScope(container: c, child: const MaterialApp(home: LegalFaqScreen(), debugShowCheckedModeBanner: true)));
      await t.pumpAndSettle();
      expect(_questions(t), before);
      expect(fake.pageCalls.length, calls);
    });

    for (final size in const [Size(320, 640), Size(360, 740), Size(412, 915), Size(800, 1000)]) {
      testWidgets('no overflow at ${size.width.toInt()}x${size.height.toInt()}, with an answer open', (t) async {
        final c = await _pump(t, FakeFaqSource(), size: size);
        await t.tap(find.text((await c.read(faqPageProvider.future)).items.first.question));
        await t.pumpAndSettle();
        await _choose(t, 'Gamma law');
        expect(t.takeException(), isNull);
      });
    }
  });

  group('no mock content, and release exclusion', () {
    test('the bundled sample FAQ list is gone and nothing refers to it', () {
      expect(File('lib/features/faq/faq_mock_data.dart').existsSync(), isFalse);
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
        final text = f.readAsStringSync();
        expect(text.contains('faq_mock_data') || text.contains('MockFaqSource'), isFalse, reason: f.path);
      }
    });

    test('the FAQ feature holds no question or answer text', () {
      for (final f in Directory('lib/features/faq').listSync().whereType<File>()) {
        final text = f.readAsStringSync();
        expect(text.contains('Right to Information'), isFalse, reason: f.path);
        expect(text.contains('Hindu Marriage Act'), isFalse, reason: f.path);
      }
    });

    test('the screen reads from the backend client', () {
      expect(File('lib/features/faq/faq_state.dart').readAsStringSync(), contains('LegalFaqApi()'));
      final api = File('lib/data/remote/legal_faq_api.dart').readAsStringSync();
      expect(api, contains("'/legal-faqs/categories'"));
      expect(api, contains('/legal-faqs?'));
    });

    test('the flag is off unless the build asks for it (in any mode, release included)', () {
      final env = File('lib/core/app_env.dart').readAsStringSync();
      expect(env, contains("bool.fromEnvironment('LEGAL_FAQ_PREVIEW_ENABLED')"));
      expect(env, isNot(contains('!kReleaseMode && bool.fromEnvironment')));
      expect(env.contains('defaultValue: true'), isFalse);
    });

    test('both the Home entry and the route sit behind the compile-time flag', () {
      expect(File('lib/features/home/home_screen.dart').readAsStringSync(), contains('if (AppEnv.legalFaqPreview) ...['));
      expect(File('lib/app/router.dart').readAsStringSync(), contains('if (AppEnv.legalFaqPreview) _r(R.legalFaq'));
    });

    testWidgets('Home has no Legal FAQs entry when the preview is off', (t) async {
      SharedPreferences.setMockInitialValues({'settings_v1': '{"onboarded":true,"signedIn":true}'});
      final prefs = await SharedPreferences.getInstance();
      t.view.physicalSize = const Size(430, 932);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(ProviderScope(
        overrides: [prefsProvider.overrideWithValue(prefs), contentProvider.overrideWithValue(const MockContentSource().loadSync())],
        child: NyayaKuralApp(router: createRouter(initialLocation: R.home)),
      ));
      await t.pump(const Duration(milliseconds: 800));
      expect(find.textContaining('Legal FAQs'), findsNothing);
    }, skip: AppEnv.legalFaqPreview);
  });

  // Run with: flutter test --dart-define=LEGAL_FAQ_PREVIEW_ENABLED=true test/legal_faq_test.dart
  group('preview enabled', () {
    testWidgets('the Home card opens the Legal FAQs screen, below the quick-access tiles', (t) async {
      SharedPreferences.setMockInitialValues({'settings_v1': '{"onboarded":true,"signedIn":true}'});
      final prefs = await SharedPreferences.getInstance();
      t.view.physicalSize = const Size(430, 1400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(ProviderScope(
        overrides: [
          prefsProvider.overrideWithValue(prefs),
          contentProvider.overrideWithValue(const MockContentSource().loadSync()),
          faqSourceProvider.overrideWithValue(FakeFaqSource()),
        ],
        child: NyayaKuralApp(router: createRouter(initialLocation: R.home)),
      ));
      await t.pump(const Duration(milliseconds: 800));
      final card = find.text('Nyaya Kural – Legal FAQs');
      final scrollable = find.byType(Scrollable).first;
      bool above(Finder a, Finder b) => a.evaluate().isEmpty || (b.evaluate().isNotEmpty && t.getTopLeft(a).dy < t.getTopLeft(b).dy);
      await t.scrollUntilVisible(card, 100, scrollable: scrollable);
      expect(above(find.text('1v1 battle'), card), isTrue, reason: 'below the quick-access cards');
      expect(find.text('Law library'), findsNothing, reason: 'the law library lives on the Practice tab, not on Home');
      expect(find.byKey(const ValueKey('faq-logo')), findsOneWidget, reason: 'the Legal FAQs logo is on the card');
      await t.scrollUntilVisible(card, -100, scrollable: scrollable);
      // Bring it fully clear of the floating navigation, as a learner scrolling to the end of Home would.
      await t.drag(scrollable, const Offset(0, -400));
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(card);
      await t.pumpAndSettle();
      expect(find.text("FAQ's"), findsOneWidget);
      expect(_tiles, findsNWidgets(10));
    }, skip: !AppEnv.legalFaqPreview);
  });
}
