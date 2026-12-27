import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nyaya_kural/app/routes.dart';
import 'package:nyaya_kural/core/widgets/media.dart';
import 'package:nyaya_kural/core/widgets/sym.dart';
import 'package:nyaya_kural/data/remote/backend_auth.dart';
import 'package:nyaya_kural/data/remote/legal_faq_api.dart';
import 'package:nyaya_kural/data/remote/token_store.dart';
import 'package:nyaya_kural/features/chat/chat_widgets.dart';
import 'package:nyaya_kural/features/faq/faq_actions.dart';
import 'package:nyaya_kural/features/faq/faq_models.dart';
import 'package:nyaya_kural/features/faq/faq_screen.dart';
import 'package:nyaya_kural/state/app_state.dart';
import 'package:nyaya_kural/state/faq_saved.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nyaya_kural/state/chat_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

const rti = LegalFaq(
  id: 'f1',
  categoryId: 'c1',
  category: 'Consumer rights',
  question: 'What is the RTI Act 2005?',
  answer: 'The **Right to Information** Act gives citizens a right to seek information.',
  sourceName: 'India Code',
  sourceUrl: 'https://www.indiacode.nic.in/',
);
const noSource = LegalFaq(id: 'f2', categoryId: 'c1', category: 'Consumer rights', question: 'Plain question?', answer: 'Plain answer.');

void main() {
  late List<String> shared;
  late List<Uri> opened;

  Future<ProviderContainer> show(WidgetTester t, LegalFaq faq, {bool open = true}) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    shared = [];
    opened = [];
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: SingleChildScrollView(
              child: FaqTile(faq: faq, open: open, onTap: () {}),
            ),
          ),
        ),
        GoRoute(
          path: R.ask,
          builder: (_, s) =>
              AskSeniorScreen(initial: s.extra is String ? s.extra as String : null, faq: s.extra is LegalFaq ? s.extra as LegalFaq : null),
        ),
      ],
    );
    final c = ProviderContainer(
      overrides: [
        prefsProvider.overrideWithValue(prefs),
        faqShareProvider.overrideWithValue((text, subject) async => shared.add(text)),
        faqOpenUrlProvider.overrideWithValue((u) async {
          opened.add(u);
          return true;
        }),
      ],
    );
    addTearDown(c.dispose);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp.router(
          routerConfig: router,
          theme: ThemeData(snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating)),
        ),
      ),
    );
    await t.pumpAndSettle();
    return c;
  }

  testWidgets('an open answer shows Save, Share, the source and Ask Senior', (t) async {
    await show(t, rti);
    expect(find.byKey(const ValueKey('faq-save-f1')), findsOneWidget);
    expect(find.byKey(const ValueKey('faq-share-f1')), findsOneWidget);
    expect(find.byKey(const ValueKey('faq-source-f1')), findsOneWidget);
    expect(find.text('India Code'), findsOneWidget);
    expect(find.text('Ask Senior'), findsOneWidget);
    expect(find.textContaining('Nyaya Kural AI'), findsNothing);
  });

  testWidgets('on a narrow phone Save, Share and Ask Senior stay on one line, and Ask Senior carries the owl', (t) async {
    t.view.physicalSize = const Size(320, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await show(t, noSource);
    final y = [for (final k in ['faq-save-f2', 'faq-share-f2', 'faq-ask-f2']) t.getCenter(find.byKey(ValueKey(k))).dy];
    expect(y[1], closeTo(y[0], 1));
    expect(y[2], closeTo(y[0], 1));
    expect(find.descendant(of: find.byKey(const ValueKey('faq-ask-f2')), matching: find.byType(Pic)), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('faq-ask-f2')), matching: find.byType(Sym)), findsNothing, reason: 'no chat icon');
  });

  testWidgets('no source published: the Source chip is not shown, the rest still is', (t) async {
    await show(t, noSource);
    expect(find.byKey(const ValueKey('faq-source-f2')), findsNothing);
    expect(find.byKey(const ValueKey('faq-save-f2')), findsOneWidget);
    expect(find.byKey(const ValueKey('faq-share-f2')), findsOneWidget);
    expect(find.text('Ask Senior'), findsOneWidget);
  });

  testWidgets('Save keeps the question for later and Save again removes it', (t) async {
    final c = await show(t, rti);
    await t.tap(find.byKey(const ValueKey('faq-save-f1')));
    await t.pumpAndSettle();
    expect(c.read(savedFaqsProvider).map((f) => f.id), ['f1']);
    expect(c.read(savedFaqsProvider).single.sourceName, 'India Code');
    expect(find.text('Saved'), findsOneWidget);
    await t.pump(const Duration(seconds: 6));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('faq-save-f1')));
    await t.pumpAndSettle();
    expect(c.read(savedFaqsProvider), isEmpty);
  });

  test('saved questions survive a restart, per account', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final a = ProviderContainer(overrides: [prefsProvider.overrideWithValue(prefs)]);
    a.read(savedFaqsProvider.notifier).toggle(rti);
    a.dispose();
    final b = ProviderContainer(overrides: [prefsProvider.overrideWithValue(prefs)]);
    addTearDown(b.dispose);
    expect(b.read(savedFaqsProvider).single.question, rti.question);
  });

  testWidgets('Share sends the question, the plain answer and the source', (t) async {
    await show(t, rti);
    await t.tap(find.byKey(const ValueKey('faq-share-f1')));
    await t.pumpAndSettle();
    expect(shared, hasLength(1));
    final text = shared.single;
    expect(text, contains('What is the RTI Act 2005?'));
    expect(text, contains('The Right to Information Act gives citizens'));
    expect(text, isNot(contains('**')));
    expect(text, contains('Source: India Code (https://www.indiacode.nic.in/)'));
    expect(text, contains('Nyaya Kural'));
    expect(text, contains('*Question:*'));
  });

  testWidgets('the Source chip opens the link', (t) async {
    await show(t, rti);
    await t.tap(find.byKey(const ValueKey('faq-source-f1')));
    await t.pumpAndSettle();
    expect(opened, [Uri.parse('https://www.indiacode.nic.in/')]);
  });

  test('only https links are ever opened', () {
    for (final u in ['http://x.test/a', 'javascript:alert(1)', 'intent://x', 'not a url', '']) {
      expect(
        LegalFaq(id: 'x', categoryId: '', category: '', question: 'q', answer: 'a', sourceName: 'Src', sourceUrl: u).sourceUri,
        isNull,
        reason: u,
      );
    }
    expect(
      const LegalFaq(id: 'x', categoryId: '', category: '', question: 'q', answer: 'a', sourceUrl: 'https://a.test/x').sourceUri,
      isNotNull,
    );
  });

  testWidgets('Ask Senior opens the chat with the question in the input box, edited-ready, and sends nothing', (t) async {
    final c = await show(t, rti);
    await t.tap(find.text('Ask Senior'));
    await t.pump();
    await t.pump(const Duration(seconds: 2));
    final field = find.byType(EditableText);
    expect(field, findsOneWidget);
    final editable = t.widget<EditableText>(field);
    expect(editable.controller.text, 'What is the RTI Act 2005? Elaborate this briefly.');
    expect(editable.focusNode.hasFocus, isTrue, reason: 'the keyboard opens with the cursor in the box');
    expect(editable.controller.selection.baseOffset, editable.controller.text.length, reason: 'cursor at the end');
    final chat = c.read(chatProvider);
    expect(chat.messages, isEmpty, reason: 'nothing was sent or answered');
    expect(chat.typing, isFalse);
    expect(chat.contextLabel, startsWith('Legal FAQ'));
    expect(find.textContaining('The Right to Information Act gives citizens'), findsNothing);
  });

  testWidgets('a long question is shown in full: the box grows with the text instead of scrolling', (t) async {
    const long = LegalFaq(
        id: 'lg', categoryId: 'c', category: 'C',
        question: 'What does the Hindu Succession (Amendment) Act, 2005 say about a daughter\'s right in property, and does it apply to daughters born before the amendment?',
        answer: 'a');
    await show(t, long);
    await t.tap(find.text('Ask Senior'));
    await t.pump();
    await t.pump(const Duration(seconds: 2));
    final box = t.getSize(find.byType(EditableText));
    expect(box.height, greaterThan(40), reason: 'several lines are visible, not one');
    final text = t.widget<EditableText>(find.byType(EditableText)).controller.text;
    expect(text, contains('Elaborate this briefly.'));
    // Every line of the text is laid out inside the box: nothing is hidden above or below.
    final render = t.renderObject<RenderBox>(find.byType(EditableText));
    expect(render.size.height, greaterThanOrEqualTo(3 * 15.0));
    // And a short text goes back to one line.
    await t.enterText(find.byType(EditableText), 'Hi');
    await t.pump();
    expect(t.getSize(find.byType(EditableText)).height, lessThan(box.height));
  });

  testWidgets('the text can be edited, and only Send puts it in the chat', (t) async {
    final c = await show(t, rti);
    await t.tap(find.text('Ask Senior'));
    await t.pump();
    await t.pump(const Duration(seconds: 2));
    await t.enterText(find.byType(EditableText), 'What is the RTI Act 2005? Explain for a farmer.');
    await t.pump();
    expect(c.read(chatProvider).messages, isEmpty);
    await t.tap(find.bySemanticsLabel('Send'));
    await t.pump();
    final msgs = c.read(chatProvider).messages;
    expect(msgs, hasLength(1));
    expect(msgs.single.fromUser, isTrue);
    expect(msgs.single.text, 'What is the RTI Act 2005? Explain for a farmer.');
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('going back and opening it again never doubles the text', (t) async {
    await show(t, rti);
    for (var i = 0; i < 2; i++) {
      await t.tap(find.text('Ask Senior'));
      await t.pump();
      await t.pump(const Duration(seconds: 2));
      expect(t.widget<EditableText>(find.byType(EditableText)).controller.text, 'What is the RTI Act 2005? Elaborate this briefly.');
      await t.tap(find.bySemanticsLabel('Back'));
      await t.pumpAndSettle();
    }
  });

  group('the shared message', () {
    test('has the question, a brief answer, the app promo and the official link, in a WhatsApp-friendly layout', () {
      final text = faqShareText(rti, downloadUrl: 'https://example.org/get-nyaya');
      expect(text, startsWith('⚖️ *Legal FAQ – Nyaya Kural*\n\n*Question:* What is the RTI Act 2005?\n\n*Answer:* The Right to Information Act gives citizens'));
      expect(text, contains('Want to learn more about Indian law?'));
      expect(text, contains('Explore daily legal updates, quizzes, judgments and more with Nyaya Kural.'));
      expect(text, endsWith('📲 Download Nyaya Kural: https://example.org/get-nyaya'));
      expect(text, isNot(contains('**')));
    });

    test('with no official link configured, no link line is made up', () {
      for (final u in ['', 'http://insecure.example', 'not a link', 'javascript:alert(1)']) {
        final text = faqShareText(rti, downloadUrl: u);
        expect(text, isNot(contains('Download Nyaya Kural')), reason: u);
        expect(text, isNot(contains('http://insecure')), reason: u);
        expect(text, endsWith('with Nyaya Kural.'), reason: u);
      }
    });

    test('a long answer is cut to a brief one at a sentence or word, and a short one is kept whole', () {
      final long = LegalFaq(id: 'l', categoryId: 'c', category: 'C', question: 'Q?', answer: List.filled(60, 'This is a sentence about rights.').join(' '));
      final text = faqShareText(long, downloadUrl: '');
      final answer = text.split('*Answer:* ')[1].split('\n\n').first;
      expect(answer.length, lessThanOrEqualTo(faqShareAnswerLimit + 1));
      expect(answer, endsWith('.'));
      final noStops = LegalFaq(id: 'n', categoryId: 'c', category: 'C', question: 'Q?', answer: List.filled(120, 'word').join(' '));
      expect(faqBrief(noStops.answer), endsWith('…'));
      expect(faqBrief('Short answer.'), 'Short answer.');
    });

    test('the content comes from the FAQ, not from fixed text', () {
      const other = LegalFaq(id: 'o', categoryId: 'c', category: 'C', question: 'Can a tenant be evicted?', answer: 'Only by due process of law.');
      final text = faqShareText(other, downloadUrl: '');
      expect(text, contains('Can a tenant be evicted?'));
      expect(text, contains('Only by due process of law.'));
      expect(text, isNot(contains('RTI')));
    });
  });

  test('the API reads the source fields when the CMS sends them, and tolerates their absence', () async {
    final client = MockClient(
      (req) async => http.Response(
        '{"success":true,"data":[{"id":"1","categoryId":"c","categoryName":"C","question":"Q?","answer":"A","sourceName":"India Code","sourceUrl":"https://www.indiacode.nic.in/"},{"id":"2","categoryId":"c","categoryName":"C","question":"Q2?","answer":"A2"}],"meta":{"total":2,"page":1,"totalPages":1}}',
        200,
        headers: {'content-type': 'application/json'},
      ),
    );
    final api = LegalFaqApi(
      auth: BackendAuth(client: client, store: MemoryTokenStore(), baseUrl: 'http://api.test/api/v1'),
    );
    final r = await api.page(page: 1, limit: 10, seed: 's');
    expect(r.items[0].hasSource, isTrue);
    expect(r.items[0].sourceLabel, 'India Code');
    expect(r.items[1].hasSource, isFalse);
  });
}
