# Google sign-in: kept for a future release

Google sign-in was taken out of the current Flutter release. Nothing here is compiled or analysed (the Dart files are saved as
`.txt` on purpose). The backend half is untouched and stays in the backend repository (`POST /auth/google`, `src/auth/google.js`,
migration `013_auth_identities.sql`, env `GOOGLE_CLIENT_IDS`); with `GOOGLE_CLIENT_IDS` empty it answers 503 and does nothing.

## What is here

| File | What it is |
|---|---|
| `google_auth.dart.txt` | The old `lib/data/remote/google_auth.dart` (token source, `GOOGLE_WEB_CLIENT_ID`, `GOOGLE_SIGNIN_ENABLED`). |
| `google_signin_test.dart.txt` | The old `test/google_signin_test.dart`. |
| `restore_google_signin.patch` | Puts back everything else: the `GoogleButton` on the sign-in and sign-up screens, `signInWithGoogle` and the Google error messages in `backend_auth.dart`, the `GoogleG` mark in `effects.dart`, the onboarding button, the account-gate test, and `google_sign_in: ^7.2.0` in `pubspec.yaml`. |

## To bring it back

1. `mv future/google_signin/google_auth.dart.txt lib/data/remote/google_auth.dart`
2. `mv future/google_signin/google_signin_test.dart.txt test/google_signin_test.dart`
3. `git apply --ignore-whitespace future/google_signin/restore_google_signin.patch` (the repo's files are CRLF)
4. `flutter pub get`, then `dart analyze lib test`
5. Backend: apply migration 013, set `GOOGLE_CLIENT_IDS` (public Web client id; never the client secret).
6. Build with `--dart-define=GOOGLE_SIGNIN_ENABLED=true --dart-define=GOOGLE_WEB_CLIENT_ID=<web client id>.apps.googleusercontent.com`.
   The Android app also needs its SHA-1 registered on the Google Cloud OAuth client.

If the screens have changed a lot by then and the patch does not apply cleanly, use it as a guide: it shows every place that was touched.
