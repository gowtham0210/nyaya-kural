# Owl celebration animation

Drop the custom owl animation here as `owl_celebration.json` (a Lottie file, exported from Google Flow or After Effects)
and rebuild. Nothing else needs to change: the app plays it by itself wherever the owl celebrates (Arena rank-up banner and
the leaderboard climb).

To use a different file name or folder, build with
`--dart-define=OWL_CELEBRATION_LOTTIE=assets/animations/<name>.json` (the file must be listed under `flutter: assets:`).

Until the file exists the app shows its normal celebrating owl picture with a small bounce.
