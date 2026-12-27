import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:nyaya_kural/app/app.dart';
import 'package:nyaya_kural/app/router.dart';
import 'package:nyaya_kural/app/routes.dart';
import 'package:nyaya_kural/core/account_email.dart';
import 'package:nyaya_kural/core/l10n/strings.dart' show greetingFor;
import 'package:nyaya_kural/data/repositories/content_source.dart';
import 'package:nyaya_kural/features/discover/judgment_share.dart';
import 'package:nyaya_kural/features/faq/faq_actions.dart' show faqShareProvider;
import 'package:nyaya_kural/features/profile/profile_screens.dart' show careerRankLabel;
import 'package:nyaya_kural/state/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The small fixes from the QA review: greeting (1), Daily Judgment sharing (8), no voice input (9), email shown
/// only if real (11), Law Student chip (12) and no Case cards on the profile (13).
void main() {
  final content = const MockContentSource().loadSync();

  Future<ProviderContainer> pump(WidgetTester t, String route, {Map<String, Object> prefs = const {'settings_v1': '{"onboarded":true,"signedIn":true}'}, List<Override> overrides = const []}) async {
    SharedPreferences.setMockInitialValues(prefs);
    final p = await SharedPreferences.getInstance();
    t.view.physicalSize = const Size(430, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final container = ProviderContainer(overrides: [prefsProvider.overrideWithValue(p), contentProvider.overrideWithValue(content), ...overrides]);
    addTearDown(container.dispose);
    await t.pumpWidget(UncontrolledProviderScope(container: container, child: NyayaKuralApp(router: createRouter(initialLocation: route))));
    addTearDown(() => t.pumpWidget(const SizedBox())); // unmount before the container goes
    await t.pump(const Duration(milliseconds: 800));
    return container;
  }

  group('1 · greeting', () {
    testWidgets('the language screen greets in the selected language (English: Hi)', (t) async {
      await pump(t, R.language, prefs: {});
      expect(find.textContaining('Hi!'), findsOneWidget);
      expect(find.textContaining('Vanakkam'), findsNothing);
      expect(find.textContaining('Namaste'), findsNothing);
    });

    testWidgets('Hindi greets with Namaste', (t) async {
      await pump(t, R.language, prefs: {'settings_v1': '{"lang":"hi"}'});
      expect(find.textContaining('नमस्ते!'), findsOneWidget);
    });

    test('greetingFor knows Tamil already, and falls back to English for any other code', () {
      expect(greetingFor('en'), 'Hi');
      expect(greetingFor('hi'), 'नमस्ते');
      expect(greetingFor('ta'), 'வணக்கம்');
      expect(greetingFor('xx'), 'Hi');
    });
  });

  group('8 · Daily Judgment sharing', () {
    final j = content.judgments.first;

    test('the message is built from the judgment itself and ends with the download link', () {
      final text = judgmentShareText(j, downloadUrl: 'https://play.google.com/store/apps/details?id=dev.example.app');
      expect(text, startsWith('⚖️ Daily Judgment – ${j.title}'));
      expect(text, contains(j.summary));
      expect(text, contains('Learn Indian law. One case a day.'));
      expect(text, contains('Explore more daily judgments and legal updates on Nyaya Kural.'));
      expect(text, endsWith('Download the app: https://play.google.com/store/apps/details?id=dev.example.app'));
    });

    test('a different judgment gives a different message (nothing is hard-coded)', () {
      final other = content.judgments[1];
      expect(judgmentShareText(j), isNot(judgmentShareText(other)));
      expect(judgmentShareText(other), contains(other.title));
    });

    test('without an official link the line is left out, never invented', () {
      expect(judgmentShareText(j, downloadUrl: ''), isNot(contains('Download the app')));
      expect(judgmentShareText(j, downloadUrl: 'not a link'), isNot(contains('Download the app')));
      expect(judgmentShareText(j, downloadUrl: 'http://insecure.example'), isNot(contains('Download the app')), reason: 'only https links');
    });

    testWidgets('the Share button opens the share sheet with that message', (t) async {
      final shared = <(String, String)>[];
      await pump(t, R.judgment(j.id), overrides: [faqShareProvider.overrideWithValue((text, subject) async => shared.add((text, subject)))]);
      await t.tap(find.bySemanticsLabel('Share'));
      await t.pump();
      expect(shared, hasLength(1));
      expect(shared.single.$1, startsWith('⚖️ Daily Judgment – ${j.title}'));
      expect(shared.single.$2, j.title);
      expect(find.text('Citation copied'), findsNothing, reason: 'it no longer just copies');
    });

    testWidgets('if the share sheet cannot open, the learner is told', (t) async {
      await pump(t, R.judgment(j.id), overrides: [faqShareProvider.overrideWithValue((text, subject) async => throw Exception('no share target'))]);
      await t.tap(find.bySemanticsLabel('Share'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.textContaining("Couldn't open the share sheet"), findsOneWidget);
    });
  });

  group('9 · no voice input', () {
    testWidgets('Ask Senior has a text box and a send button but no microphone', (t) async {
      await pump(t, R.ask);
      expect(find.byType(EditableText), findsOneWidget);
      expect(find.bySemanticsLabel('Send'), findsOneWidget);
      expect(find.bySemanticsLabel('Voice input'), findsNothing);
      expect(find.textContaining('Voice input'), findsNothing);
    });
  });

  group('11 · email only if the learner has one', () {
    test('the generated mobile-account address is never an email', () {
      expect(displayEmail('919876543210@phone.invalid'), '');
      expect(displayEmail('anything@example.invalid'), '');
      expect(displayEmail(null), '');
      expect(displayEmail(' asha@example.com '), 'asha@example.com');
    });

    test('a profile that comes back from the server with the generated address shows no email', () async {
      SharedPreferences.setMockInitialValues({});
      final p = await SharedPreferences.getInstance();
      final c = ProviderContainer(overrides: [prefsProvider.overrideWithValue(p), contentProvider.overrideWithValue(content)]);
      addTearDown(c.dispose);
      c.read(userProvider.notifier).adoptServerProfile({'name': 'Asha', 'email': '919876543210@phone.invalid', 'phone': '+91 9876543210'});
      expect(c.read(userProvider).email, '');
      expect(c.read(userProvider).phone, '+91 9876543210');
      c.read(userProvider.notifier).adoptServerProfile({'name': 'Asha', 'email': 'asha@example.com'});
      expect(c.read(userProvider).email, 'asha@example.com', reason: 'a real address is kept');
    });

    test('an older save that already holds the generated address is cleaned on load', () async {
      SharedPreferences.setMockInitialValues({'profile_v1': '{"name":"Asha","email":"919876543210@phone.invalid"}'});
      final p = await SharedPreferences.getInstance();
      final c = ProviderContainer(overrides: [prefsProvider.overrideWithValue(p), contentProvider.overrideWithValue(content)]);
      addTearDown(c.dispose);
      expect(c.read(userProvider).email, isNot(contains('invalid')));
    });
  });

  group('12 · Law Student chip', () {
    test('the entry rank is hidden unless the learner chose the law-student goal', () {
      expect(careerRankLabel(lifetimeXp: 0, goalChosen: false, goalCode: 'CLAT'), isNull, reason: 'nothing chosen');
      expect(careerRankLabel(lifetimeXp: 0, goalChosen: true, goalCode: 'ME'), isNull, reason: 'just curious');
      expect(careerRankLabel(lifetimeXp: 0, goalChosen: true, goalCode: 'AIBE'), isNull);
      expect(careerRankLabel(lifetimeXp: 100, goalChosen: true, goalCode: 'LLB'), 'Law Student');
    });

    test('ranks earned with XP always show', () {
      expect(careerRankLabel(lifetimeXp: 4000, goalChosen: false, goalCode: 'CLAT'), 'Junior Advocate');
    });

    testWidgets('a new learner with no goal chosen does not see a Law Student card', (t) async {
      final c = await pump(t, R.profile);
      c.read(userProvider.notifier).startAccount(name: 'Asha');
      c.read(userProvider.notifier).syncFromServer({'rewardsEnabled': true, 'lifetimeXp': 0});
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('Law Student'), findsNothing);
    });

    testWidgets('a learner who chose the law-student goal sees it', (t) async {
      final c = await pump(t, R.profile);
      c.read(userProvider.notifier).startAccount(name: 'Asha');
      c.read(userProvider.notifier).syncFromServer({'rewardsEnabled': true, 'lifetimeXp': 0});
      c.read(settingsProvider.notifier).chooseGoal('llb');
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('Law Student'), findsOneWidget);
    });
  });

  group('13 · no Case cards on the profile', () {
    testWidgets('the profile keeps Achievements and has no case-card entry', (t) async {
      await pump(t, R.profile);
      expect(find.text('Achievements'), findsOneWidget);
      expect(find.textContaining('Case card'), findsNothing);
      expect(find.textContaining('case card'), findsNothing);
    });

    testWidgets('See all opens achievements only', (t) async {
      await pump(t, R.collection);
      expect(find.text('Achievements'), findsOneWidget);
      expect(find.text('Case cards'), findsNothing);
      expect(find.textContaining('collected'), findsNothing);
    });
  });
}
