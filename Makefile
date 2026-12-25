.PHONY: check-release-tag unit integration test serve-web screenshots build-scoreboards test-scoreboards build-ios build-android release

# Store builds are only made from a tagged release, so that a tested beta build
# can be promoted to the final release as is. The tag isn't put in the app, or
# the final release would call itself a beta.
check-release-tag:
	@tag=$$(./scripts/release-tag.sh); \
	if [ -z "$$tag" ]; then \
		echo "error: the working tree doesn't match a release tag - run scripts/release.sh first" >&2; \
		exit 1; \
	fi; \
	echo "Building $$tag"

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
build-ios: check-release-tag test
	flutter build ipa

# Build Android App Bundle only (tests must pass first)
build-android: check-release-tag test
	flutter build appbundle --release

# Run all tests against all scoreboard versions, then build both release artifacts
release: check-release-tag test test-scoreboards
	flutter build ipa
	flutter build appbundle --release
