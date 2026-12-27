import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nyaya_kural/app/routes.dart';
import 'package:nyaya_kural/features/home/home_widgets.dart';
import 'package:nyaya_kural/state/chat_state.dart';

void main() {
  Future<ProviderContainer> pumpFab(WidgetTester t, {bool reduced = false}) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, _) => const Scaffold(body: Align(alignment: Alignment.bottomRight, child: AskSeniorFab()))),
      GoRoute(path: R.ask, builder: (_, _) => const Scaffold(body: Text('chat-open'))),
    ]);
    await t.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MediaQuery(
        data: MediaQueryData(size: const Size(400, 800), disableAnimations: reduced),
        child: MaterialApp.router(routerConfig: router),
      ),
    ));
    await t.pump(const Duration(milliseconds: 300));
    return container;
  }

  Future<void> leave(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  }

  testWidgets('owl only: no visible text, but a tooltip and an accessibility label', (t) async {
    await pumpFab(t);
    expect(find.text('Ask Senior'), findsNothing);
    expect(find.byTooltip(askSeniorLabel), findsOneWidget);
    expect(find.bySemanticsLabel(askSeniorLabel), findsWidgets);
    expect(find.byKey(const Key('ask-senior-thinking')), findsNothing);
    await leave(t);
  });

  testWidgets('tapping it still opens the chat', (t) async {
    await pumpFab(t);
    await t.tap(find.byType(AskSeniorFab));
    await t.pump(const Duration(milliseconds: 600));
    expect(find.text('chat-open'), findsOneWidget);
    await leave(t);
  });

  testWidgets('a small thinking indicator shows while the assistant is processing, and goes away after', (t) async {
    final c = await pumpFab(t);
    c.read(chatProvider.notifier).send('what is zero fir?');
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('ask-senior-thinking')), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    expect(find.byKey(const Key('ask-senior-thinking')), findsNothing);
    await leave(t);
  });

  testWidgets('with reduced motion nothing keeps animating', (t) async {
    await pumpFab(t, reduced: true);
    expect(t.binding.hasScheduledFrame, isFalse);
    await leave(t);
  });
}
