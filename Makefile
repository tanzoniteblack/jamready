# The release tag the working tree matches (e.g. v2.0.0-beta3), shown on the
# About screen. Empty when the code differs from the nearest tag, in which case
# the app shows the pubspec version.
RELEASE_TAG := $(shell ./scripts/release-tag.sh)
DART_DEFINES := --dart-define=RELEASE_TAG=$(RELEASE_TAG)

.PHONY: unit integration test serve-web screenshots build-scoreboards test-scoreboards build-ios build-android release

# Run unit and widget tests only (fast, no device required)
unit:
	flutter test

# Run integration tests (requires a connected device or running simulator)
integration:
	flutter test integration_test/offline_game_integration_test.dart

# Run all tests
test: unit integration

# Serve the static support website locally at http://localhost:8080
serve-web:
	python3 -m http.server 8080 --directory support-page

# Capture App Store / support page screenshots on iOS simulators
# (to build/screenshots/<device>/)
screenshots:
	./scripts/screenshots.sh

# Build Docker images for each scoreboard version (run once, before test-scoreboards)
build-scoreboards:
	./scripts/build-scoreboard-images.sh

# Run both scoreboard compatibility suites against each Docker image
test-scoreboards: build-scoreboards
	./scripts/test-scoreboards.sh

# Build iOS release archive only (tests must pass first)
build-ios: test
	flutter build ipa $(DART_DEFINES)

# Build Android App Bundle only (tests must pass first)
build-android: test
	flutter build appbundle --release $(DART_DEFINES)

# Run all tests against all scoreboard versions, then build both release artifacts
release: test test-scoreboards
	flutter build ipa $(DART_DEFINES)
	flutter build appbundle --release $(DART_DEFINES)
