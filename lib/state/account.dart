import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/models/user.dart';
import '../data/remote/backend_auth.dart';

/// The id used for this device while nobody is signed in.
const signedOutId = 'signed-out';

/// Which account the on-device state belongs to: the signed-in account's user id, or [signedOutId].
///
/// Everything account-specific (profile, totals, progress, saved items, announced achievements, attempts) watches this,
/// so it is rebuilt from that account's own storage the moment the account changes (sign-in, registration, sign-out).
/// A guest account has its own id, so guest state can never mix with a registered account's. Upgrading a guest to a
/// real account keeps the same id and therefore keeps its progress.
final accountIdProvider = NotifierProvider<AccountIdNotifier, String>(AccountIdNotifier.new);

class AccountIdNotifier extends Notifier<String> {
  @override
  String build() {
    final auth = BackendAuth.instance;
    void sync() => state = auth.userId ?? signedOutId;
    auth.changes.addListener(sync);
    ref.onDispose(() => auth.changes.removeListener(sync));
    return auth.userId ?? signedOutId;
  }
}

/// A preferences key that belongs to one account.
String scopedKey(String base, String uid) => uid == signedOutId ? base : '$base@$uid';

/// Per-account copies of what the device keeps for a learner. The backend stays the source of truth wherever it holds
/// the value; this copy is what the learner sees at once on opening the app, and is the only copy of anything the
/// backend does not store yet (XP, coins and streak while the server has rewards switched off).
class AccountStore {
  const AccountStore._();

  static const _stats = 'account_stats_v1';

  static Map<String, dynamic>? loadStats(SharedPreferences p, String uid) {
    final raw = p.getString(scopedKey(_stats, uid));
    if (raw == null) return null;
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveStats(SharedPreferences p, String uid, UserProfile u, {String? lastActiveDay}) {
    final old = loadStats(p, uid);
    return p.setString(
      scopedKey(_stats, uid),
      jsonEncode({
        'lifetimeXp': u.lifetimeXp,
        'weeklyXp': u.weeklyXp,
        'coins': u.coins,
        'streak': u.streak,
        'bestStreak': u.bestStreak,
        'questionsAnswered': u.questionsAnswered,
        'accuracy': u.accuracy,
        'battlesWon': u.battlesWon,
        'battlesLost': u.battlesLost,
        'lastActiveDay': lastActiveDay ?? old?['lastActiveDay'],
      }),
    );
  }

  /// [u] with the saved totals of this account laid over it.
  static UserProfile applyStats(UserProfile u, Map<String, dynamic>? s) {
    if (s == null) return u;
    int? n(String k) => (s[k] as num?)?.toInt();
    return u.copyWith(
      lifetimeXp: n('lifetimeXp'),
      weeklyXp: n('weeklyXp'),
      coins: n('coins'),
      streak: n('streak'),
      bestStreak: n('bestStreak'),
      questionsAnswered: n('questionsAnswered'),
      accuracy: (s['accuracy'] as num?)?.toDouble(),
      battlesWon: n('battlesWon'),
      battlesLost: n('battlesLost'),
    );
  }

  static const _progress = 'account_progress_v1';

  static Map<String, dynamic>? loadProgress(SharedPreferences p, String uid) {
    final raw = p.getString(scopedKey(_progress, uid));
    if (raw == null) return null;
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveProgress(SharedPreferences p, String uid, Map<String, dynamic> json) => p.setString(scopedKey(_progress, uid), jsonEncode(json));

  /// Quiz sessions whose last answers were recorded but whose completion the backend has not confirmed yet.
  static const _pending = 'pending_quiz_sessions_v1';

  static List<String> pendingQuizzes(SharedPreferences p, String uid) => p.getStringList(scopedKey(_pending, uid)) ?? const [];

  static Future<void> setPendingQuizzes(SharedPreferences p, String uid, List<String> ids) =>
      ids.isEmpty ? p.remove(scopedKey(_pending, uid)) : p.setStringList(scopedKey(_pending, uid), ids);
}

/// Today as `yyyy-mm-dd` on this device.
String dayKey([DateTime? now]) {
  final d = now ?? DateTime.now();
  return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}
