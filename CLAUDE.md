# Development
- Use `flutter packages get` to install dependencies.
- Use `flutter run` to run the app.
- Write the code in a maintainable style, utilizing common DRY and KISS standards.
- Functional programming is encouraged.

# Releases
- Cut a release with `scripts/release.sh`: it bumps `pubspec.yaml`, tags, and opens the release PR.
- Build the release artifacts with the Makefile (`make release`, or `make build-ios` / `make build-android`), never with a bare `flutter build`. The Makefile passes the matching git tag via `--dart-define=RELEASE_TAG`, so the About screen shows e.g. `2.0.0-beta3`.
- Build after the release PR is merged and with a clean working tree; otherwise `scripts/release-tag.sh` finds no matching tag and the app shows only the pubspec version.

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