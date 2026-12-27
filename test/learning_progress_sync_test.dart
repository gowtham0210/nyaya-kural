import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nyaya_kural/data/remote/backend_auth.dart';
import 'package:nyaya_kural/data/remote/learner_api.dart';
import 'package:nyaya_kural/data/remote/token_store.dart';
import 'package:nyaya_kural/data/repositories/content_source.dart';
import 'package:nyaya_kural/state/app_state.dart';
import 'package:nyaya_kural/state/learning_path.dart';
import 'package:nyaya_kural/state/progress_state.dart';
import 'package:nyaya_kural/state/server_sync.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response json(Object body, [int status = 200]) => http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

/// Continue Learning follows the account: the lessons passed are read back from the backend after sign-in, so a logout,
/// a reinstall or another device no longer starts again from the first chapter.
void main() {
  final content = const MockContentSource().loadSync();
  final chapters = [for (final c in content.chapters) if (c.lessons.isNotEmpty) c];
  Set<String> lessonsOf(Iterable<int> chapterIdx) => {for (final i in chapterIdx) ...chapters[i].lessons.map((l) => l.id)};

  /// A learner opening the app: `serverIds` is what the backend says they passed (null = the server cannot be reached).
  Future<ProviderContainer> signIn({Set<String>? serverIds, Map<String, Object> prefs = const {}, List<String>? log, SharedPreferences? shared}) async {
    if (shared == null) SharedPreferences.setMockInitialValues(prefs);
    final p = shared ?? await SharedPreferences.getInstance();
    final client = MockClient((req) async {
      final path = req.url.path.replaceFirst('/api/v1', '');
      log?.add('${req.method} $path');
      if (path == '/auth/guest') {
        return json({'success': true, 'data': {'user': {'id': 'u-1', 'role': 'learner', 'isAnonymous': true}, 'accessToken': 'a', 'refreshToken': 'r', 'expiresIn': 900}}, 201);
      }
      if (path == '/me/learning-progress') {
        return serverIds == null ? json({'success': false}, 503) : json({'success': true, 'data': {'passPercent': 50, 'completedLessonIds': serverIds.toList(), 'lessons': []}});
      }
      return json({'success': true, 'data': {}});
    });
    final auth = BackendAuth(client: client, store: MemoryTokenStore(), baseUrl: 'http://api.test/api/v1');
    BackendAuth.instance = auth;
    await auth.ensureGuest();
    final c = ProviderContainer(overrides: [contentProvider.overrideWithValue(content), prefsProvider.overrideWithValue(p), noDemoDataProvider.overrideWithValue(true)]);
    addTearDown(c.dispose);
    c.read(serverSyncProvider.notifier).useApi(LearnerApi(auth: auth));
    return c;
  }

  test('the mock content has enough chapters for these scenarios', () {
    expect(chapters.length, greaterThanOrEqualTo(3));
  });

  group('the API', () {
    test('reads the lesson ids the account has passed', () async {
      final c = await signIn(serverIds: {'a', 'b'});
      expect(await c.read(serverSyncProvider.notifier).api.completedLessons(), {'a', 'b'});
    });

    test('null (not an empty set) when the server cannot be reached, so nothing is thrown away', () async {
      final c = await signIn(serverIds: null);
      expect(await c.read(serverSyncProvider.notifier).api.completedLessons(), isNull);
    });
  });

  group('after signing in', () {
    test('a new device or a reinstall: progress comes back from the account, and Continue Learning resumes at the next chapter', () async {
      final c = await signIn(serverIds: lessonsOf([0, 1]));
      expect(c.read(progressProvider).completedLessons.intersection(lessonsOf([0, 1])), isEmpty, reason: 'this device knows nothing yet');
      await c.read(serverSyncProvider.notifier).pull();
      final done = c.read(progressProvider).completedLessons;
      expect(done.containsAll(lessonsOf([0, 1])), isTrue);
      expect(continueChapter(content, done)?.id, chapters[2].id, reason: 'resumes after the chapters already finished, not from the start');
    });

    test('logging out and in again keeps it (the backend copy is read every time)', () async {
      final c1 = await signIn(serverIds: lessonsOf([0, 1]));
      await c1.read(serverSyncProvider.notifier).pull();
      final c2 = await signIn(serverIds: lessonsOf([0, 1])); // a later session, nothing kept on the device
      await c2.read(serverSyncProvider.notifier).pull();
      expect(c2.read(progressProvider).completedLessons.containsAll(lessonsOf([0, 1])), isTrue);
    });

    test('what this device already has is never removed (progress made before the backend kept it, or offline)', () async {
      final c = await signIn(serverIds: lessonsOf([1]));
      final extra = chapters[0].lessons.first.id;
      c.read(progressProvider.notifier).finishQuiz(correct: 3, total: 4, xp: 30, lessonId: extra, daily: false, minutes: 3, applyTotals: false);
      await c.read(serverSyncProvider.notifier).pull();
      final done = c.read(progressProvider).completedLessons;
      expect(done, contains(extra));
      expect(done.containsAll(lessonsOf([1])), isTrue);
    });

    test('an unreachable server leaves the local progress as it was', () async {
      final c = await signIn(serverIds: null);
      final mine = chapters[0].lessons.first.id;
      c.read(progressProvider.notifier).finishQuiz(correct: 3, total: 4, xp: 30, lessonId: mine, daily: false, minutes: 3, applyTotals: false);
      await c.read(serverSyncProvider.notifier).pull();
      expect(c.read(progressProvider).completedLessons, contains(mine));
    });

    test('pulling again does not duplicate or change anything', () async {
      final c = await signIn(serverIds: lessonsOf([0]));
      await c.read(serverSyncProvider.notifier).pull();
      final once = c.read(progressProvider).completedLessons;
      await c.read(serverSyncProvider.notifier).pull();
      expect(c.read(progressProvider).completedLessons, once);
    });

    test('a failed lesson is not on the account, so the next chapter stays locked; the retry that passes unlocks it', () async {
      // The backend lists only passed lessons: after a fail it is empty for that lesson.
      final failed = await signIn(serverIds: lessonsOf([0]).difference({chapters[0].lessons.last.id}));
      await failed.read(serverSyncProvider.notifier).pull();
      final doneAfterFail = failed.read(progressProvider).completedLessons;
      expect(doneAfterFail, isNot(contains(chapters[0].lessons.last.id)));
      expect(continueChapter(content, doneAfterFail)?.id, chapters[0].id, reason: 'still on the chapter being worked on');
      final passed = await signIn(serverIds: lessonsOf([0]));
      await passed.read(serverSyncProvider.notifier).pull();
      expect(continueChapter(content, passed.read(progressProvider).completedLessons)?.id, chapters[1].id);
    });

    test('the Daily Quiz is not part of this: its flag and its day are left alone', () async {
      final c = await signIn(serverIds: lessonsOf([0, 1]));
      c.read(progressProvider.notifier).finishQuiz(correct: 1, total: 1, xp: 10, daily: true, minutes: 1, applyTotals: false);
      expect(c.read(progressProvider).dailyQuizDone, isTrue);
      await c.read(serverSyncProvider.notifier).pull();
      expect(c.read(progressProvider).dailyQuizDone, isTrue, reason: 'learning progress does not reset or extend the daily quiz');
      c.read(progressProvider.notifier).resetDay(); // the daily reset
      expect(c.read(progressProvider).dailyQuizDone, isFalse);
      expect(c.read(progressProvider).completedLessons.containsAll(lessonsOf([0, 1])), isTrue, reason: 'and the daily reset never takes learning progress away');
    });
  });

  test('closing and reopening the app keeps the lessons passed (saved on the device per account, and on the backend)', () async {
    SharedPreferences.setMockInitialValues({});
    final shared = await SharedPreferences.getInstance();
    final first = await signIn(serverIds: <String>{}, shared: shared);
    final lesson = chapters[0].lessons.first.id;
    first.read(progressProvider.notifier).finishQuiz(correct: 3, total: 4, xp: 30, lessonId: lesson, daily: false, minutes: 3, applyTotals: false);
    first.dispose();
    // Reopen: a new session over the same stored data, the backend not reachable yet.
    final again = await signIn(serverIds: null, shared: shared, prefs: {});
    expect(again.read(progressProvider).completedLessons, contains(lesson));
  });
}
