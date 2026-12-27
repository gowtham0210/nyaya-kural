import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/models/user.dart';
import '../data/remote/backend_auth.dart';
import '../core/account_email.dart';
import '../core/app_env.dart';
import '../data/repositories/content_source.dart';
import 'account.dart';
import 'achievement_state.dart';
import 'coin_reward_state.dart';
import 'server_sync.dart';

/// Overridden in main.dart once content and preferences are loaded.
/// True in production (every release build): no sample data anywhere. Tests override it to exercise that mode.
final noDemoDataProvider = Provider<bool>((ref) => AppEnv.noDemoData);

final contentProvider = Provider<AppContent>((ref) => throw UnimplementedError('contentProvider must be overridden'));
final prefsProvider = Provider<SharedPreferences>((ref) => throw UnimplementedError('prefsProvider must be overridden'));

/// Which Home variant to show. `auto` picks one from the user's progress.
enum HomeDemo { auto, day1, streakRisk, goalDone, normal }

class AppSettings {
  const AppSettings({
    this.themeMode = 0,
    this.lang = 'en',
    this.sound = true,
    this.haptics = true,
    this.streakReminder = true,
    this.leagueUpdates = true,
    this.judgmentOfDay = true,
    this.friendChallenges = false,
    this.examAlerts = true,
    this.reminderHour = 20,
    this.reminderMinute = 0,
    this.dailyGoalMin = 10,
    this.examDays = 52,
    this.explanation = 'exam',
    this.goalId = 'clat',
    this.goalChosen = false,
    this.homeDemo = HomeDemo.auto,
    this.onboarded = false,
    this.signedIn = false,
    this.hindiRights = false,
  });

  /// 0 system, 1 light, 2 dark.
  final int themeMode;
  final String lang;
  final bool sound;
  final bool haptics;
  final bool streakReminder;
  final bool leagueUpdates;
  final bool judgmentOfDay;
  final bool friendChallenges;
  final bool examAlerts;
  final int reminderHour;
  final int reminderMinute;
  final int dailyGoalMin;
  final int examDays;
  final String explanation;
  final String goalId;

  /// True only once the learner has picked an exam (onboarding or Settings), or the server holds a goal other than its
  /// default. [goalId] alone cannot say: it is 'clat' both for "chose CLAT" and for "chose nothing yet".
  final bool goalChosen;
  final HomeDemo homeDemo;
  final bool onboarded;
  final bool signedIn;
  final bool hindiRights;

  AppSettings copyWith({
    int? themeMode,
    String? lang,
    bool? sound,
    bool? haptics,
    bool? streakReminder,
    bool? leagueUpdates,
    bool? judgmentOfDay,
    bool? friendChallenges,
    bool? examAlerts,
    int? reminderHour,
    int? reminderMinute,
    int? dailyGoalMin,
    int? examDays,
    String? explanation,
    String? goalId,
    bool? goalChosen,
    HomeDemo? homeDemo,
    bool? onboarded,
    bool? signedIn,
    bool? hindiRights,
  }) =>
      AppSettings(
        themeMode: themeMode ?? this.themeMode,
        lang: lang ?? this.lang,
        sound: sound ?? this.sound,
        haptics: haptics ?? this.haptics,
        streakReminder: streakReminder ?? this.streakReminder,
        leagueUpdates: leagueUpdates ?? this.leagueUpdates,
        judgmentOfDay: judgmentOfDay ?? this.judgmentOfDay,
        friendChallenges: friendChallenges ?? this.friendChallenges,
        examAlerts: examAlerts ?? this.examAlerts,
        reminderHour: reminderHour ?? this.reminderHour,
        reminderMinute: reminderMinute ?? this.reminderMinute,
        dailyGoalMin: dailyGoalMin ?? this.dailyGoalMin,
        examDays: examDays ?? this.examDays,
        explanation: explanation ?? this.explanation,
        goalId: goalId ?? this.goalId,
        goalChosen: goalChosen ?? this.goalChosen,
        homeDemo: homeDemo ?? this.homeDemo,
        onboarded: onboarded ?? this.onboarded,
        signedIn: signedIn ?? this.signedIn,
        hindiRights: hindiRights ?? this.hindiRights,
      );

  Map<String, Object?> toJson() => {
        'themeMode': themeMode,
        'lang': lang,
        'sound': sound,
        'haptics': haptics,
        'streakReminder': streakReminder,
        'leagueUpdates': leagueUpdates,
        'judgmentOfDay': judgmentOfDay,
        'friendChallenges': friendChallenges,
        'examAlerts': examAlerts,
        'reminderHour': reminderHour,
        'reminderMinute': reminderMinute,
        'dailyGoalMin': dailyGoalMin,
        'examDays': examDays,
        'explanation': explanation,
        'goalId': goalId,
        'goalChosen': goalChosen,
        'homeDemo': homeDemo.index,
        'onboarded': onboarded,
        'signedIn': signedIn,
        'hindiRights': hindiRights,
      };

  static AppSettings fromJson(Map<String, dynamic> j) {
    const d = AppSettings();
    return AppSettings(
      themeMode: j['themeMode'] as int? ?? d.themeMode,
      lang: j['lang'] as String? ?? d.lang,
      sound: j['sound'] as bool? ?? d.sound,
      haptics: j['haptics'] as bool? ?? d.haptics,
      streakReminder: j['streakReminder'] as bool? ?? d.streakReminder,
      leagueUpdates: j['leagueUpdates'] as bool? ?? d.leagueUpdates,
      judgmentOfDay: j['judgmentOfDay'] as bool? ?? d.judgmentOfDay,
      friendChallenges: j['friendChallenges'] as bool? ?? d.friendChallenges,
      examAlerts: j['examAlerts'] as bool? ?? d.examAlerts,
      reminderHour: j['reminderHour'] as int? ?? d.reminderHour,
      reminderMinute: j['reminderMinute'] as int? ?? d.reminderMinute,
      dailyGoalMin: j['dailyGoalMin'] as int? ?? d.dailyGoalMin,
      examDays: j['examDays'] as int? ?? d.examDays,
      explanation: j['explanation'] as String? ?? d.explanation,
      goalId: j['goalId'] as String? ?? d.goalId,
      goalChosen: j['goalChosen'] as bool? ?? d.goalChosen,
      homeDemo: HomeDemo.values[(j['homeDemo'] as int? ?? 0).clamp(0, HomeDemo.values.length - 1)],
      onboarded: j['onboarded'] as bool? ?? d.onboarded,
      signedIn: j['signedIn'] as bool? ?? d.signedIn,
      hindiRights: j['hindiRights'] as bool? ?? d.hindiRights,
    );
  }
}

class SettingsNotifier extends Notifier<AppSettings> {
  static const _key = 'settings_v1';

  @override
  AppSettings build() {
    final raw = ref.read(prefsProvider).getString(_key);
    if (raw == null) return const AppSettings();
    try {
      return AppSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const AppSettings();
    }
  }

  /// Settings the backend stores. The rest (home demo, onboarding, sign-in flag) stay on the device.
  static const synced = ['themeMode', 'lang', 'sound', 'haptics', 'streakReminder', 'leagueUpdates', 'judgmentOfDay', 'friendChallenges', 'examAlerts', 'hindiRights', 'reminderHour', 'reminderMinute', 'dailyGoalMin', 'examDays', 'explanation', 'goalId'];

  void update(AppSettings Function(AppSettings s) f) {
    final before = state.toJson();
    state = f(state);
    ref.read(prefsProvider).setString(_key, jsonEncode(state.toJson()));
    final after = state.toJson();
    final changed = {for (final k in synced) if (before[k] != after[k]) k: after[k]};
    if (changed.isNotEmpty) unawaited(ref.read(serverSyncProvider.notifier).pushSettings(changed));
  }

  /// The learner picks an exam. Saved on the device at once and sent to the backend; if there is no account yet (onboarding
  /// comes before sign-up) or the request fails, the pick is kept as pending and sent after the next sign-in.
  void chooseGoal(String id) {
    state = state.copyWith(goalId: id, goalChosen: true);
    ref.read(prefsProvider).setString(_key, jsonEncode(state.toJson()));
    unawaited(ref.read(serverSyncProvider.notifier).pushGoal(id));
  }

  /// The backend creates every account with goal "clat" (its default), so that value alone does not mean the learner chose it.
  static const serverDefaultGoal = 'clat';

  /// Adopts the backend's copy (after sign-in, on another device). [pendingGoal] is an exam picked on this device that the
  /// backend has not received yet. It wins over the backend's default goal, but never over a goal the learner deliberately
  /// set on another device. Returns true when [pendingGoal] was applied and still has to be sent.
  bool applyServer(Map<String, dynamic> j, {String? pendingGoal, Map<String, Object?> pendingSettings = const {}}) {
    final wasChosen = state.goalChosen;
    final merged = {...state.toJson(), for (final k in synced) if (j[k] != null) k: j[k], ...pendingSettings};
    var next = AppSettings.fromJson(merged.cast<String, dynamic>());
    final serverGoal = j['goalId'] as String?;
    var send = false;
    if (pendingGoal != null && (serverGoal == null || serverGoal == serverDefaultGoal || serverGoal == pendingGoal)) {
      next = next.copyWith(goalId: pendingGoal, goalChosen: true);
      send = serverGoal != pendingGoal;
    } else if (serverGoal != null && serverGoal != serverDefaultGoal) {
      next = next.copyWith(goalChosen: true); // set on another device
    } else {
      next = next.copyWith(goalChosen: wasChosen && state.goalId == next.goalId);
    }
    state = next;
    ref.read(prefsProvider).setString(_key, jsonEncode(state.toJson()));
    return send;
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);

/// The signed-in learner's profile (editable in Edit profile).
class UserNotifier extends Notifier<UserProfile> {
  static const _base = 'profile_v1';
  String get _key => scopedKey(_base, ref.read(accountIdProvider));

  /// Profile fields the learner typed on this device and the server has not confirmed yet. Only these are ever
  /// uploaded: the demo profile (city, college, bio, phone ...) is never sent to a real account.
  String get _kTyped => scopedKey('profile_typed_fields_v1', ref.read(accountIdProvider));
  static const _uploadable = ['name', 'handle', 'city', 'college', 'bio', 'phone'];

  /// Shown for a signed-in learner whose account has no name yet.
  static const defaultName = 'Learner';

  /// A signed-in learner's profile before the server's copy is loaded: nothing from the demo profile.
  static UserProfile blank(UserProfile base, {String name = '', String email = ''}) =>
      base.copyWith(name: name.trim().isEmpty ? defaultName : name.trim(), handle: '', city: '', bio: '', college: '', email: displayEmail(email), phone: '', avatarUrl: '', joined: '');

  @override
  UserProfile build() {
    // Rebuilt for every account: nothing of the previous account's profile or totals survives a sign-out or switch.
    final uid = ref.watch(accountIdProvider);
    final prefs = ref.read(prefsProvider);
    final content = ref.read(contentProvider).user;
    final stats = uid == signedOutId ? null : AccountStore.loadStats(prefs, uid);
    final auth = BackendAuth.instance;
    final base = uid == signedOutId ? content : AccountStore.applyStats(blank(content, email: auth.email ?? ''), stats);
    if (uid != signedOutId) {
      // Keep this account's totals on the device so they are on screen at once after a restart.
      listenSelf((_, next) => AccountStore.saveStats(prefs, uid, next, lastActiveDay: dayKey()));
    }
    final raw = prefs.getString(_key);
    final real = auth.signedIn && !auth.isAnonymous;
    if (raw == null) return real || uid != signedOutId ? base : content;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      return base.copyWith(
        name: j['name'] as String?,
        handle: j['handle'] as String?,
        city: j['city'] as String?,
        bio: j['bio'] as String?,
        college: j['college'] as String?,
        email: displayEmail(j['email'] as String?), // an older save may hold the generated mobile-account address
        phone: j['phone'] as String?,
        avatarUrl: j['avatarUrl'] as String?,
        joined: j['joined'] as String?,
      );
    } catch (_) {
      return base;
    }
  }

  void _persist() {
    ref.read(prefsProvider).setString(
          _key,
          jsonEncode({
            'name': state.name,
            'handle': state.handle,
            'city': state.city,
            'bio': state.bio,
            'college': state.college,
            'email': state.email,
            'phone': state.phone,
            'avatarUrl': state.avatarUrl,
            'joined': state.joined,
          }),
        );
  }

  Set<String> _typed() => {...?ref.read(prefsProvider).getStringList(_kTyped)};
  void _setTyped(Set<String> v) {
    final p = ref.read(prefsProvider);
    if (v.isEmpty) {
      p.remove(_kTyped);
    } else {
      p.setStringList(_kTyped, v.toList());
    }
  }

  Map<String, String> _values() => {'name': state.name, 'handle': state.handle, 'city': state.city, 'college': state.college, 'bio': state.bio, 'phone': state.phone};

  /// The profile fields the learner typed here and that still have to be uploaded. Empty means nothing to send.
  Map<String, String> typedProfile() {
    final t = _typed();
    final v = _values();
    return {for (final k in _uploadable) if (t.contains(k)) k: v[k]!};
  }

  /// After an upload: forget the fields that were sent, unless they were changed again meanwhile.
  void markUploaded(Map<String, String> sent) {
    final v = _values();
    _setTyped(_typed().where((k) => !(sent.containsKey(k) && sent[k] == v[k])).toSet());
  }

  /// Another account is now signed in here: start from an empty profile (not the demo one) and drop whatever
  /// was waiting to upload. The server's copy is then loaded with [adoptServerProfile].
  void startAccount({String name = '', String email = ''}) {
    state = blank(state, name: name, email: email);
    _persist();
    _setTyped({});
  }

  /// The server's profile replaces what is shown, empty values included. Skipped while the learner has edits that
  /// have not been uploaded yet (those win and are sent first). Returns true when it was applied.
  bool adoptServerProfile(Map<String, dynamic> j) {
    if (_typed().isNotEmpty) return false;
    String s(String k) => j[k] is String ? (j[k] as String).trim() : '';
    final email = s('email');
    state = state.copyWith(
      name: s('name').isEmpty ? defaultName : s('name'),
      handle: s('handle'),
      city: s('city'),
      college: s('college'),
      bio: s('bio'),
      // The server's profile email wins; the sign-in address is only a fallback, and a generated mobile-account address is never shown.
      email: displayEmail(email.isEmpty ? BackendAuth.instance.email : email),
      phone: s('phone'),
      avatarUrl: s('avatarUrl'), // the saved picture lives on the server, so it is back after logout, login and a restart
      joined: s('joined'),
    );
    _persist();
    return true;
  }

  /// The profile picture changed on the server (uploaded or removed): show the new address everywhere.
  void setAvatarUrl(String url) {
    state = state.copyWith(avatarUrl: url);
    _persist();
  }

  /// A change made by the learner. Only fields whose value really changed count as typed (the edit screen passes
  /// every field, including ones that still hold demo values).
  void edit({String? name, String? handle, String? city, String? bio, String? college, String? email, String? phone}) {
    final before = _values();
    state = state.copyWith(name: name, handle: handle, city: city, bio: bio, college: college, email: email, phone: phone);
    _persist();
    final now = _values();
    final changed = {for (final k in _uploadable) if (before[k] != now[k]) k};
    if (changed.isNotEmpty) _setTyped({..._typed(), ...changed});
  }

  void rename(String name) => edit(name: name);
  void setPro(bool v) => state = state.copyWith(isPro: v);
  void addFollowing(int n) => state = state.copyWith(following: state.following + n);
  /// Totals as the backend holds them. When the backend pays rewards they replace the local figures (no adding);
  /// otherwise the local totals are left alone.
  void syncFromServer(Map<String, dynamic> j, {bool announceCoins = false}) {
    int? n(String k) => (j[k] as num?)?.toInt();
    final paid = j['rewardsEnabled'] == true;
    final before = state;
    final coins = paid ? n('coins') : null;
    // What the backend counts from the learner's answers (accuracy, answered, battles) is adopted whether or not it
    // pays rewards. XP, coins and streak replace the local figures only when it does.
    state = state.copyWith(
      lifetimeXp: paid ? n('lifetimeXp') : null,
      coins: coins,
      streak: paid ? n('streak') : null,
      bestStreak: paid ? n('bestStreak') : null,
      questionsAnswered: n('questionsAnswered'),
      accuracy: _fraction(j['accuracy']),
      battlesWon: n('battlesWon'),
      battlesLost: n('battlesLost'),
      leagueIndex: paid ? n('leagueIndex') : null,
    );
    if (announceCoins && coins != null && coins > before.coins) {
      ref.read(coinRewardProvider.notifier).publish(amount: coins - before.coins, balanceAfter: coins);
    }
  }

  /// The backend sends accuracy as a fraction (0.7); a value above 1 is taken as a percentage.
  static double? _fraction(Object? v) {
    if (v is! num) return null;
    final d = v.toDouble();
    return (d > 1 ? d / 100 : d).clamp(0.0, 1.0);
  }

  /// This week's points as the backend ranks them (league standings).
  void setWeeklyXp(int v) => state = state.copyWith(weeklyXp: v);

  void applyProgress({int? xp, int? weeklyXp, int? streak, int? coins}) {
    final before = state;
    state = state.copyWith(
      lifetimeXp: xp == null ? null : state.lifetimeXp + xp,
      weeklyXp: weeklyXp == null ? null : state.weeklyXp + weeklyXp,
      streak: streak,
      bestStreak: streak != null && streak > state.bestStreak ? streak : null,
      coins: coins == null ? null : state.coins + coins,
    );
    // Announce the credit only after the new balance is stored.
    if (coins != null && coins > 0) {
      ref.read(coinRewardProvider.notifier).publish(amount: coins, balanceAfter: state.coins);
    }
    // Achievements tied to real progress: unlock when a threshold is crossed.
    final ach = ref.read(achievementUnlockProvider.notifier);
    if (before.streak < 7 && state.streak >= 7) ach.unlock('a1'); // Week warrior
    if (before.coins < 1000 && state.coins >= 1000) ach.unlock('a8'); // Coin collector
  }
}

final userProvider = NotifierProvider<UserNotifier, UserProfile>(UserNotifier.new);
