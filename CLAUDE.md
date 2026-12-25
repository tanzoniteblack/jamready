# Development
- Use `flutter packages get` to install dependencies.
- Use `flutter run` to run the app.
- Write the code in a maintainable style, utilizing common DRY and KISS standards.
- Functional programming is encouraged.

# Releases
- Cut a release with `scripts/release.sh`. A pre-release bumps `pubspec.yaml` and tags, either from a feature branch (pushed right away) or from `main` (through a release PR).
- Merge PRs containing a release tag with a merge commit, so the tagged commit ends up in `main`.
- When a pre-release is good, use the script's "promote" option. It tags the same commit as the final release, so the tested store builds ship as they are. Don't rebuild them.
- Build the store artifacts with the Makefile (`make release`, or `make build-ios` / `make build-android`), never with a bare `flutter build`. It refuses to build unless the working tree matches a release tag.
- Store builds show the version and build number on the About screen (`2.1.0 (13)`), as a beta build can become the final release. APKs on GitHub show their tag (`2.1.0-beta1`).

# Tests

There are two test directories, `test` and `integration_test`. `integration_test` does not get picked up automatically by `flutter test` and needs run specifically. If there's a physical android device available, run the integration tests on that, otherwise use the simulator.

How to run them during development:
- Unit/widget tests: `flutter test`.
- Find a device with `flutter devices` (don't truncate the output). Use an emulator that's already running; launch one with `flutter emulators --launch <id>` only if none is. If `adb` isn't on the PATH, look for it at `$ANDROID_HOME/platform-tools/adb`, `$ANDROID_SDK_ROOT/platform-tools/adb`, `~/Library/Android/sdk/platform-tools/adb` (the default Android Studio/IntelliJ SDK location on macOS), or `/opt/homebrew/bin/adb`.
- Before running an app integration suite on an emulator, make sure it is in portrait. If it was left in landscape, the portrait-only screens don't fit and the tests fail. `user_rotation` is ignored while auto-rotate is on, so turn auto-rotate off and lock portrait:
  ```bash
  adb -s <id> shell settings put system accelerometer_rotation 0
  adb -s <id> shell settings put system user_rotation 0
  ```
- For scoreboard suites, use ONE version: the newest tag from `docker images crg-scoreboard` (e.g. `v2027.1`). Never run a scoreboard suite with a bare `flutter test`, because that starts no CRG server. The runner scripts start it in Docker.
- Run all scoreboard versions (`make test-scoreboards`, `scripts/test-scoreboards.sh`) only when asked or when preparing a release, not during development.

Pick suites by the area the change touches. During development, skip the other area's suites:
- **Jam timer** (game clock, jam controls, scoreboard remote control; `lib/screens/jam_timer_screen.dart`, game engines/state):
  - Offline app suite: `flutter test integration_test/offline_game_integration_test.dart -d <device-id>`
  - CRG app suite: `./scripts/test-all-scoreboards.sh --versions <version> --no-html`
- **Penalty box / JamBox** (`lib/screens/box_timer/`, `penalty_box_*`, penalty engines/state): there's no app-level integration suite. CRG coverage is the headless `remote_engine_test/remote_penalty_engine_scoreboard_test.dart`, run with `./scripts/test-remote-engine-scoreboards.sh --versions <version> --no-html`. That runner also runs the jam-timer engine tests in `remote_engine_test/`, but it is headless and fast.
- If a change touches shared code (models, services, or widgets used by both areas), run both areas' suites.

When making functionality changes or UI changes that effect the actual use of the app, not just appearance, make sure to run the tests and validate that we didn't break anything or make a test case invalid. Add new tests when appropriate.