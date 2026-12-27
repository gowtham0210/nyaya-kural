import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nyaya_kural/data/models/arena.dart';
import 'package:nyaya_kural/data/repositories/content_source.dart';
import 'package:nyaya_kural/features/home/home_widgets.dart';
import 'package:nyaya_kural/state/app_state.dart';
import 'package:nyaya_kural/state/arena_server_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pump(WidgetTester t, List<LeagueEntry> entries, {int? rank}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final c = ProviderContainer(overrides: [contentProvider.overrideWithValue(const MockContentSource().loadSync()), prefsProvider.overrideWithValue(prefs)]);
  addTearDown(c.dispose);
  c.read(serverLeagueProvider.notifier).set(ServerLeague(tierIndex: 0, rank: rank, points: 0, participants: entries.length, secondsLeft: 3600, zone: 'safe', entries: entries));
  t.view.physicalSize = const Size(600, 1200);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(UncontrolledProviderScope(container: c, child: const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: LeagueSnippet())))));
  await t.pump();
}

void main() {
  testWidgets('does not crash when the server table has no row for the learner (no XP yet)', (t) async {
    await _pump(t, const [LeagueEntry(rank: 1, name: 'Asha', city: 'Chennai', xp: 40)]);
    expect(t.takeException(), isNull);
    expect(find.text('Earn XP this week to join the league table'), findsOneWidget);
    expect(find.text('Asha'), findsOneWidget);
  });

  testWidgets('does not crash when the server table is empty', (t) async {
    await _pump(t, const []);
    expect(t.takeException(), isNull);
    expect(find.text('Earn XP this week to join the league table'), findsOneWidget);
  });

  testWidgets('with a ranked learner it shows their zone message', (t) async {
    await _pump(t, const [LeagueEntry(rank: 1, name: 'You', city: '', xp: 40, you: true)], rank: 1);
    expect(t.takeException(), isNull);
    expect(find.text("You're in the promotion zone"), findsOneWidget);
  });
}
