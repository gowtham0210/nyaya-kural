import 'backend_auth.dart';

/// The signed-in learner's own data on the backend: profile and totals, saved/read items and settings.
/// Every method returns null/false instead of throwing when the backend cannot be used.
class LearnerApi {
  LearnerApi({BackendAuth? auth}) : _authOverride = auth;
  final BackendAuth? _authOverride;
  BackendAuth get _auth => _authOverride ?? BackendAuth.instance;

  static const _types = {'q': 'question', 'law': 'law', 'feed': 'feed', 'judg': 'judgment', 'tip': 'tip'};

  /// `q:bns-1` to `question/bns-1`. Null for a key the backend has no type for.
  static ({String type, String id})? split(String key) {
    final i = key.indexOf(':');
    if (i <= 0 || i == key.length - 1) return null;
    final t = _types[key.substring(0, i)];
    return t == null ? null : (type: t, id: key.substring(i + 1));
  }

  Future<Map<String, dynamic>?> me() async {
    final r = await _auth.call('GET', '/me');
    return r.status == 200 && r.data is Map ? (r.data as Map).cast<String, dynamic>() : null;
  }

  Future<({Set<String> saved, Set<String> read})?> library() async {
    final r = await _auth.call('GET', '/me/library');
    if (r.status != 200 || r.data is! Map) return null;
    final d = r.data as Map;
    return (saved: {for (final k in (d['saved'] as List? ?? const [])) '$k'}, read: {for (final k in (d['read'] as List? ?? const [])) '$k'});
  }

  Future<bool> setSaved(String key, bool saved) async {
    final s = split(key);
    if (s == null) return false;
    final r = await _auth.call(saved ? 'PUT' : 'DELETE', '/me/saved/${s.type}/${Uri.encodeComponent(s.id)}');
    return r.status == 200;
  }

  Future<bool> setRead(String key, bool read) async {
    final s = split(key);
    if (s == null) return false;
    final r = await _auth.call(read ? 'PUT' : 'DELETE', '/me/read/${s.type}/${Uri.encodeComponent(s.id)}');
    return r.status == 200;
  }

  Future<bool> readBulk(Iterable<String> keys) async {
    final items = [for (final k in keys) if (split(k) != null) {'type': split(k)!.type, 'id': split(k)!.id}];
    if (items.isEmpty) return true;
    for (var i = 0; i < items.length; i += 100) {
      final r = await _auth.call('POST', '/me/read/bulk', body: {'items': items.skip(i).take(100).toList()});
      if (r.status != 200) return false;
    }
    return true;
  }

  Future<Map<String, dynamic>?> settings() async {
    final r = await _auth.call('GET', '/me/settings');
    return r.status == 200 && r.data is Map ? (r.data as Map).cast<String, dynamic>() : null;
  }

  /// The lessons this account has passed, from the backend's record of their lesson quizzes (`GET /me/learning-progress`).
  /// Null when the server cannot be reached, so the caller keeps what the device already has.
  Future<Set<String>?> completedLessons() async {
    final r = await _auth.call('GET', '/me/learning-progress');
    if (r.status != 200 || r.data is! Map) return null;
    final ids = (r.data as Map)['completedLessonIds'];
    return ids is List ? {for (final x in ids) if (x is String && x.isNotEmpty) x} : null;
  }

  /// Opens a chapter's reward chest. The backend decides everything: whether the chapter is finished, the amount, and that it
  /// is paid once. `state` is `paid`, `already`, `off` (rewards not active on the server), `locked`, `unknown` or `offline`.
  Future<({String state, int coins, int? coinsTotal})> claimChapterChest(String chapterId) async {
    final r = await _auth.call('POST', '/me/chapter-chests/${Uri.encodeComponent(chapterId)}/claim');
    if (r.status == 409 && r.code == 'CHEST_LOCKED') return (state: 'locked', coins: 0, coinsTotal: null);
    if (r.status == 404) return (state: 'unknown', coins: 0, coinsTotal: null);
    if (r.status != 200 || r.data is! Map) return (state: 'offline', coins: 0, coinsTotal: null);
    final d = r.data as Map;
    if (d['enabled'] != true) return (state: 'off', coins: 0, coinsTotal: null);
    if (d['alreadyClaimed'] == true) return (state: 'already', coins: 0, coinsTotal: (d['coinsTotal'] as num?)?.toInt());
    return (state: d['claimed'] == true ? 'paid' : 'off', coins: (d['coins'] as num?)?.toInt() ?? 0, coinsTotal: (d['coinsTotal'] as num?)?.toInt());
  }

  /// Uploads the learner's profile picture. Returns the new picture address (as the server saved it) or the message to show.
  Future<({String? url, String? error})> uploadAvatar(List<int> bytes, {String filename = 'avatar.jpg'}) async {
    final r = await _auth.uploadFile('PUT', '/me/avatar', bytes, filename: filename);
    if (r.status == 200 && r.data is Map && (r.data as Map)['avatarUrl'] is String) return (url: (r.data as Map)['avatarUrl'] as String, error: null);
    return (
      url: null,
      error: switch (r.code) {
        'PAYLOAD_TOO_LARGE' => 'That picture is too large. Choose one under 2 MB.',
        'UNSUPPORTED_IMAGE' => 'Use a JPEG, PNG or WebP picture.',
        'NO_SESSION' => 'Sign in to change your profile picture.',
        _ => r.message.isNotEmpty ? r.message : "Couldn't upload the picture. Try again.",
      },
    );
  }

  /// Removes the learner's profile picture on the server. False when that did not work.
  Future<bool> removeAvatar() async => (await _auth.call('DELETE', '/me/avatar')).status == 200;

  /// The daily chest as the server sees it: its clock, the next reset and whether this learner can open it. Null when the
  /// server cannot be reached (the card then falls back to this device's own day).
  Future<DailyChestInfo?> dailyChest() async {
    final r = await _auth.call('GET', '/me/daily-chest');
    return r.status == 200 && r.data is Map ? DailyChestInfo.fromJson((r.data as Map).cast<String, dynamic>()) : null;
  }

  /// Opens the daily chest. The server decides everything (the day, the quiz, the amount, once per day).
  /// `state` is `paid`, `already`, `off` (rewards not active), `locked` or `offline`.
  Future<({String state, int coins, int? coinsTotal, DailyChestInfo? info})> claimDailyChest() async {
    final r = await _auth.call('POST', '/me/daily-chest/claim');
    if (r.status == 409 && r.code == 'CHEST_LOCKED') return (state: 'locked', coins: 0, coinsTotal: null, info: null);
    if (r.status != 200 || r.data is! Map) return (state: 'offline', coins: 0, coinsTotal: null, info: null);
    final d = (r.data as Map).cast<String, dynamic>();
    final info = DailyChestInfo.fromJson(d, state: 'claimed');
    final total = (d['coinsTotal'] as num?)?.toInt();
    if (d['enabled'] != true) return (state: 'off', coins: 0, coinsTotal: null, info: info);
    if (d['alreadyClaimed'] == true) return (state: 'already', coins: 0, coinsTotal: total, info: info);
    return (state: d['claimed'] == true ? 'paid' : 'off', coins: (d['coins'] as num?)?.toInt() ?? 0, coinsTotal: total, info: info);
  }

  Future<bool> patchSettings(Map<String, Object?> body) async => (await _auth.call('PATCH', '/me/settings', body: body)).status == 200;
}

/// One reading of the daily chest from the server. `serverTime` and `resetAt` come from the server clock.
class DailyChestInfo {
  const DailyChestInfo({required this.state, required this.enabled, required this.coins, required this.serverTime, required this.resetAt});

  /// `locked` (today's daily quiz is not finished), `available` or `claimed`.
  final String state;

  /// False while the server is not paying rewards.
  final bool enabled;
  final int coins;
  final DateTime serverTime;
  final DateTime resetAt;

  /// Null when the server's answer has no usable times.
  static DailyChestInfo? fromJson(Map<String, dynamic> j, {String? state}) {
    final st = DateTime.tryParse('${j['serverTime']}');
    final rs = DateTime.tryParse('${j['resetAt']}');
    if (st == null || rs == null) return null;
    return DailyChestInfo(state: state ?? '${j['state']}', enabled: j['enabled'] == true, coins: (j['coins'] as num?)?.toInt() ?? 0, serverTime: st.toUtc(), resetAt: rs.toUtc());
  }
}
