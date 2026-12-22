# Learner app: backend integration

Status: **in progress** (phases 1 to 7 done; Chrome web first, Android later). This file is completed at the end of the integration; sections marked TODO are not written yet.

## Rewards: local totals are NOT server-confirmed (read this first)

The server has rewards switched off (`REWARDS_ENABLED` is unset, so `GET /me` returns `rewardsEnabled: false`).
While that is the case:

- XP, coins, streak and weekly XP shown in the app are the app's **local** totals. They are changed by the
  app on this device (quizzes, mock exams, chests, and so on) exactly as before the integration.
- The server does **not** record or confirm those totals. They can differ from, or be lost relative to, what the
  server holds, and they are not shared across devices.
- Quiz and exam *attempts* are still sent to the server (answers are scored there), but no rewards are paid for them.
- `UserNotifier.syncFromServer` ignores the server's totals unless `rewardsEnabled == true`, and quiz/exam
  completion only skips its local award (`applyTotals: false`) once the server says it pays rewards.
- League standings and server achievements are only used once the server pays rewards; until then the app keeps
  its own sample league table and built-in achievement list. Practice battles pay nothing.
- Exam rank and percentile are an illustrative estimate made on the device. The backend defines no ranking rule.

No reward rule was added or changed by this integration, and nothing works around the server setting. When the
server turns rewards on, the app switches to the server's numbers by itself.

## Phases

| Phase | Result |
|---|---|
| 1 Backup + baseline | Backup at `D:\DWS\nyaya-kural_backup_pre_backend_2026-12-11`. Analyze clean, 71 tests passed. |
| 2 Dependencies | `http ^1.6.0`, `flutter_secure_storage ^11.2.0` added. |
| 3 New files | 13 files added (see below). |
| 4 Existing files | 25 files updated from the source integration. Backup at `D:\DWS\nyaya-kural_backup_phase4_2026-12-11`. |
| 5 Tests | 6 test files added. Analyze clean, 140 tests passed. |
| 6 Profile safety | Demo profile is never uploaded; new accounts start empty; registration pulls the profile. `profile_safety_test` (13) added. Analyze clean, 153 tests passed. |
| 7 Chrome web | API URL and run command documented; battle-search race fixed (see below). |

## Files added (lib/)

`data/remote/`: `api_config`, `arena_api`, `backend_auth`, `cms_remote`, `exam_server`, `learner_api`,
`learner_sync`, `quiz_server`, `token_store`; `data/cms_data.dart`; `data/repositories/cms_content_source.dart`;
`state/server_sync.dart`; `state/arena_server_state.dart`.

## Files changed (lib/)

`main.dart`, `app/router.dart`, `features/auth/auth_screens.dart`, `features/home/home_screen.dart`,
`features/home/home_widgets.dart`, `features/discover/discover_screens.dart`, `features/quiz/quiz_plans.dart`,
`features/quiz/quiz_screen.dart`, `features/practice/practice_screens.dart`, `features/review/review_screens.dart`,
`features/arena/arena_screens.dart`, `features/profile/profile_screens.dart`,
`data/repositories/content_source.dart`, `data/models/learning.dart`, `data/models/arena.dart`,
`data/models/discover.dart`, `data/mock/mock_learning.dart`, `data/mock/mock_discover.dart`,
`state/app_state.dart`, `state/progress_state.dart`, `state/quiz_state.dart`, `state/exam_state.dart`,
`state/battle_state.dart`, `state/league_state.dart`, `state/achievement_state.dart`.

Also: `pubspec.yaml` (two dependencies).

## Tests added (test/)

`backend_auth_test` (27), `server_sync_test` (11), `quiz_server_test` (6), `exam_server_test` (5),
`arena_server_test` (11), `auth_screens_test` (9). All use an in-memory fake HTTP client; none touches a network.
`cms_login_test` and `excel_io_test` were deliberately not copied.

Widget tests cannot reach a real server either: Flutter's test binding answers every real HTTP request with 400.

## Profile data (phase 6)

- The demo profile (`mockUser`: Delhi, school, bio, phone ...) is only what a guest sees on this device. It is never uploaded.
- `UserNotifier` remembers which profile fields the learner really changed (`typedProfile()`); `LearnerSync` uploads only
  those, and sends nothing (and creates no guest account) when none are pending. The app's local totals are no longer sent.
- Signing in or registering calls `startAccount` (empty profile, no demo values) and then `adoptServerProfile` with `GET /me`.
  The server copy replaces local values, empty ones included, and is skipped while edits are waiting to upload.
- If the server cannot be reached after signing in, the profile stays empty rather than showing demo data.
- Profile screen: the "handle · city" line and the Joined value hide or show a dash when empty (no other UI change).
- `goalId` is no longer sent with the profile; the exam goal already syncs through `/me/settings`.

## Line endings

Existing project files are CRLF (68 of 76 at the start); eight files created earlier in this work were LF and stay LF.
New files copied from the source are CRLF. (A check in phase 1 wrongly reported LF; phases 3 to 5 briefly normalized to LF
and this was reverted in phase 6.)

## Running on Chrome (web first)

```
flutter run -d chrome --web-port=5174
```

The app talks to the backend at `API_BASE_URL`, a build-time `--dart-define` (`lib/data/remote/api_config.dart`).
Debug builds default to `http://localhost:5000/api/v1`, so the command above needs no extra flag when the backend runs
on port 5000 of the same machine. **Release builds default to production** (`https://nyayaapi.deepwebstudio.dev/api/v1`)
and refuse to start with any address that is not a public `https://` one. To point somewhere else:

```
flutter run -d chrome --web-port=5174 --dart-define=API_BASE_URL=https://api.example.com/api/v1
```

Production builds (`--no-tree-shake-icons` is needed on this machine, see `docs/APP_README.md`):

```
flutter build web --release --no-tree-shake-icons --dart-define=API_BASE_URL=https://nyayaapi.deepwebstudio.dev/api/v1
flutter build apk --release --no-tree-shake-icons --dart-define=API_BASE_URL=https://nyayaapi.deepwebstudio.dev/api/v1
```

The Android release manifest declares `INTERNET` (it was only in the debug/profile manifests before). Release APKs are
still signed with the debug key; add a real signing config before publishing.

Notes for web:

- The page (`http://localhost:5174`) and the API (`http://localhost:5000`) are different origins, so the backend must
  allow 5174 in `CORS_ORIGINS`. The backend's built-in default is `http://localhost:3000,http://localhost:5173`.
  If the backend's `.env` has no `CORS_ORIGINS` line, add this one (it keeps the two defaults):

  `CORS_ORIGINS=http://localhost:3000,http://localhost:5173,http://localhost:5174`

  If the line already exists, append `,http://localhost:5174` to its current value. Restart the backend afterwards.
  The app does not change the backend's `.env`.
- The sign-in refresh token is kept by `flutter_secure_storage` (on web it encrypts with WebCrypto before using
  browser storage); `http://localhost` counts as a secure context. The short-lived access token stays in memory only.
- Web needs no platform permission changes. Android (INTERNET permission and the `10.0.2.2` emulator URL) is not done yet.

## Battle search race (found while checking a flaky test)

`arena_server_test` "leaving a search cancels the open battle" failed once in a full run. Cause: if the learner left
matchmaking while `POST /battles` was still in flight, `clear()` found no battle id yet, so nothing was cancelled, and
the battle created a moment later stayed open on the server. Fix (`BattleController.findOnline`): when the create
request comes back after the learner has left, the new battle is cancelled right away. A regression test with a slow
fake server was added (`createDelay` in `arena_server_test.dart`); it fails without the fix and passes with it.
Not handled: leaving while a *join* request is in flight (the joined battle is not cancelled).

A second, test-only cause remained: `clear()` sends the cancel without waiting for it, and a poll request that was already
in flight can finish first, so the test asserted before the cancel had been logged. The test now waits for the cancel
request. After both changes the full suite passed in 3 consecutive runs (154 tests); before, it failed about one run in three.

## TODO

Live verification against the running backend (needs approval before any test account is created), and anything left undone.

## Production mode (no demo data) - 17 Dec 2026

`AppEnv.noDemoData` (`lib/core/app_env.dart`) is **always true in a release build**. In debug it is off unless you run
`flutter run --dart-define=NO_DEMO_DATA=true`. It is a compile-time constant, so a release build does not contain the
sample content at all (checked in the web bundle: no sample league names, no sample question text).

Content comes only from the deployed backend (`BackendContentSource`, `lib/data/repositories/backend_content_source.dart`),
all public GETs that already exist:

| Content | Endpoint |
|---|---|
| Goals, subjects | `/goals`, `/subjects` |
| Chapters and lessons | `/chapters`, `/chapters/:id` |
| Maxims, case stories | `/maxims`, `/case-stories` |
| Rights packs (with items) | `/rights-packs`, `/rights-packs/:id` |
| Achievements catalogue | `/achievements` |
| Questions (no answers), flashcards, tips, old/new law, bare acts, judgments, feed, mock exams, daily quizzes | `/cms/content` (the published document) |

Loading is all-or-nothing. A good load is kept on the device as the backend's copy and used when offline. With no
copy and no network the app shows "Could not load" with Try again (never sample content). The fetch waits 15 s.
An empty catalogue (no chapters/subjects) is reported as "not published yet". The published document's `user`, `league`
and `opponents` sections are sample data and are ignored. The document was snapshotted before this work
(`published_cms_content_v26_snapshot.json` in the phase backup); it was not modified.

What production hides: sample learner profile (a blank "Learner" until the account's own profile loads), league tables
and league cards (until the server ranks learners), practice battles against sample opponents, seeded exam attempts,
notifications, case cards, CLAT/AIBE practice sets (no backend source), share buttons (no real public links yet).

Assessment: no answer key is in the app or the public API. Quizzes are scored by the backend (`/quiz-sessions`). Mock
exams are marked by the backend only (`/exam-attempts/:id/submit`); the device makes no score. If the backend cannot be
reached the exam shows "Could not get your result" with Try again and keeps the answers. The answer key and
explanations appear only in the backend's result after submitting and are shown in the review screen.

Rewards: while the server has rewards off, XP and coins are this device's own totals. The quiz result says so in
production ("XP is saved on this device only. The server does not confirm rewards yet.").
