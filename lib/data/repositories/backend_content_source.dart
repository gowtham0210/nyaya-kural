import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../cms_data.dart';
import '../models/discover.dart';
import '../models/learning.dart';
import '../models/user.dart';
import '../remote/api_config.dart';
import 'content_source.dart';

/// The backend could not provide the content and there is no earlier copy of it on this device.
class ContentUnavailable implements Exception {
  const ContentUnavailable(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Production content: everything the learner sees comes from the deployed backend, nothing from the app bundle.
///
/// Endpoints used (all public GETs that already exist, no new contract):
/// * `/cms/content`  questions (without answers), flashcards, tips, old/new law, bare acts, judgments, feed, mock exams,
///   daily quizzes
/// * `/goals`, `/subjects`, `/chapters` (+ `/chapters/:id` for the lessons), `/maxims`, `/case-stories`,
///   `/rights-packs` (+ `/rights-packs/:id` for the items), `/achievements`
///
/// Loading is all-or-nothing: if any of them fails the whole load fails, so the app never shows a half-filled catalogue.
/// A successful load is kept on the device (it is real backend content, not sample data). When the network is down the
/// last kept copy is used; with no copy at all [load] throws [ContentUnavailable] and the app shows an error screen.
/// The published document's `user`, `league` and `opponents` sections are sample data and are ignored.
class BackendContentSource implements ContentSource {
  BackendContentSource(this.prefs, {http.Client? client, String? baseUrl, this.timeout = const Duration(seconds: 15)})
      : _http = client ?? http.Client(),
        _base = baseUrl ?? ApiConfig.baseUrl;

  final SharedPreferences prefs;
  final Duration timeout;
  final http.Client _http;
  final String _base;

  static const cacheKey = 'backend_content_cache_v1';

  @override
  Future<AppContent> load() async {
    Map<String, dynamic>? bundle;
    Object? failure;
    try {
      bundle = await fetchBundle();
      await prefs.setString(cacheKey, jsonEncode(bundle));
    } catch (e) {
      failure = e;
    }
    if (bundle == null) {
      final saved = prefs.getString(cacheKey);
      if (saved != null) {
        try {
          bundle = jsonDecode(saved) as Map<String, dynamic>;
        } catch (_) {}
      }
    }
    if (bundle == null) {
      throw ContentUnavailable(failure is ContentUnavailable ? failure.message : 'Could not load content. Check your connection and try again.');
    }
    try {
      final content = fromBundle(bundle);
      if (content.subjects.isEmpty || content.chapters.isEmpty) {
        throw const ContentUnavailable('The learning content has not been published yet. Please check back soon.');
      }
      return content;
    } on ContentUnavailable {
      rethrow;
    } catch (_) {
      // A malformed document is a server problem. Drop the kept copy too, it may be what is malformed.
      await prefs.remove(cacheKey);
      throw const ContentUnavailable('The content from the server could not be read. Please try again later.');
    }
  }

  Future<dynamic> _get(String path) async {
    final http.Response r;
    try {
      r = await _http.get(Uri.parse('$_base$path'), headers: const {'Accept': 'application/json'}).timeout(timeout);
    } catch (_) {
      throw const ContentUnavailable('Cannot reach the server. Check your connection and try again.');
    }
    if (r.statusCode != 200) {
      throw ContentUnavailable(r.statusCode >= 500 ? 'The server had a problem. Please try again shortly.' : 'The server could not provide the content (error ${r.statusCode}).');
    }
    try {
      final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      return j['data'];
    } catch (_) {
      throw const ContentUnavailable('The server sent something the app could not read.');
    }
  }

  /// Downloads everything in one go (requests run in parallel).
  Future<Map<String, dynamic>> fetchBundle() async {
    final results = await Future.wait<dynamic>([
      _get('/cms/content'),
      _get('/goals'),
      _get('/subjects'),
      _get('/chapters'),
      _get('/maxims'),
      _get('/case-stories'),
      _get('/rights-packs'),
      _get('/achievements'),
    ]);
    final chapterList = (results[3] as List).cast<Map<String, dynamic>>();
    final rightsList = (results[6] as List).cast<Map<String, dynamic>>();
    final details = await Future.wait<dynamic>([
      for (final c in chapterList) _get('/chapters/${Uri.encodeComponent(c['id'] as String)}'),
      for (final r in rightsList) _get('/rights-packs/${Uri.encodeComponent(r['id'] as String)}'),
    ]);
    final doc = (results[0] as Map?)?['data'];
    return {
      'cms': doc is Map ? doc.cast<String, dynamic>() : null, // null: nothing published yet
      'goals': results[1],
      'subjects': results[2],
      'chapters': details.take(chapterList.length).toList(),
      'maxims': results[4],
      'stories': results[5],
      'rights': details.skip(chapterList.length).toList(),
      'achievements': results[7],
    };
  }

  static List<Map<String, dynamic>> _list(Object? v) => [for (final x in (v as List? ?? const [])) (x as Map).cast<String, dynamic>()];
  static List<String> _strs(Object? v) => [for (final x in (v as List? ?? const [])) '$x'];

  /// Builds the app's content from a downloaded bundle. Anything the backend does not provide stays empty.
  static AppContent fromBundle(Map<String, dynamic> b) {
    final goals = [for (final g in _list(b['goals'])) ExamGoal(g['id'] as String, g['code'] as String? ?? '', g['title'] as String? ?? '', g['subtitle'] as String? ?? '')];
    final subjects = [
      for (final s in _list(b['subjects']))
        Subject(
          id: s['id'] as String,
          code: s['code'] as String? ?? '',
          title: s['title'] as String? ?? '',
          subtitle: s['subtitle'] as String? ?? '',
          units: [for (final u in _list(s['units'])) StudyUnit(u['id'] as String, u['title'] as String? ?? '', u['chapter'] as String? ?? '')],
          totalQuestions: (s['totalQuestions'] as num?)?.toInt() ?? 0,
          mastery: 0,
          accuracy: 0,
          examRelevance: _strs(s['examRelevance']),
        )
    ];
    final chapters = [
      for (final c in _list(b['chapters']))
        if (_list(c['lessons']).isNotEmpty) // a chapter with no lessons has nothing to learn
        Chapter(
          id: c['id'] as String,
          subjectId: c['subjectId'] as String? ?? '',
          title: c['title'] as String? ?? '',
          part: c['part'] as String? ?? '',
          lessons: [
            for (final l in _list(c['lessons']))
              Lesson(
                id: l['id'] as String,
                chapterId: l['chapterId'] as String? ?? c['id'] as String,
                number: (l['number'] as num?)?.toInt() ?? 0,
                title: l['title'] as String? ?? '',
                minutes: (l['minutes'] as num?)?.toInt() ?? 0,
                questionIds: _strs(l['questionIds']),
                xp: (l['xp'] as num?)?.toInt() ?? 20,
              )
          ],
        )
    ];
    final maxims = [for (final m in _list(b['maxims'])) Maxim(m['latin'] as String? ?? '', m['quote'] as String? ?? '', m['meaning'] as String? ?? '')];
    final stories = [
      for (final s in _list(b['stories']))
        CaseStory(
          id: s['id'] as String,
          year: (s['year'] as num?)?.toInt() ?? 0,
          cards: (s['cards'] as num?)?.toInt() ?? 0,
          title: s['title'] as String? ?? '',
          author: s['author'] as String? ?? '',
          colorIndex: (s['colorIndex'] as num?)?.toInt() ?? 0,
          judgmentId: s['judgmentId'] as String? ?? '',
        )
    ];
    LocalText lt(Object? v) => v is Map ? LocalText('${v['en'] ?? ''}', v['hi'] as String?) : LocalText('${v ?? ''}');
    final rights = [
      for (final r in _list(b['rights']))
        RightsPack(
          id: r['id'] as String,
          title: lt(r['title']),
          subtitle: r['subtitle'] as String? ?? '',
          icon: r['icon'] as String? ?? 'shield_person',
          items: [for (final i in _list(r['items'])) RightsItem(q: lt(i['q']), a: lt(i['a']), refs: _strs(i['refs']))],
        )
    ];
    final achievements = [
      for (final a in _list(b['achievements']))
        Achievement(
          id: a['id'] as String,
          title: a['title'] as String? ?? '',
          hint: a['hint'] as String? ?? '',
          icon: a['icon'] as String? ?? 'emoji_events',
          progress: 0, // the learner's own progress is added on the device
          target: (a['target'] as num?)?.toInt() ?? 1,
          asset: a['asset'] as String?,
        )
    ];

    final doc = b['cms'] as Map?;
    final d = doc == null ? null : CmsData.fromJson(doc.cast<String, dynamic>(), subjects);

    return AppContent(
      goals: goals,
      subjects: subjects,
      chapters: chapters,
      questions: d?.questions ?? const [],
      passages: const [],
      flashcards: d?.flashcards ?? const [],
      oldNew: d?.oldNew ?? const [],
      tips: d?.tips ?? const [],
      acts: d?.acts ?? const [],
      judgments: d?.judgments ?? const [],
      feed: d?.feed ?? const [],
      rightsPacks: rights,
      stories: stories,
      maxims: maxims,
      achievements: achievements,
      caseCards: const [],
      league: const [],
      opponents: const [],
      notifications: const [],
      exams: d?.exams ?? const [],
      seedAttempts: const [],
      clatSets: const [],
      aibeSets: const [],
      user: emptyLearner(goals.isEmpty ? '' : goals.first.id),
      dailyQuizzes: d?.dailyQuizzes ?? const [],
      featuredJudgmentId: d?.featuredJudgmentId ?? '',
    );
  }

  /// A learner with nothing filled in: what the app starts from before anyone signs in.
  static UserProfile emptyLearner(String goalId) => UserProfile(name: 'Learner', handle: '', city: '', goalId: goalId, joined: '', leagueIndex: 0);
}
