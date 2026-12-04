# The Android track's checks (root Makefile: `make check-android`).
#   make check        lint, unit tests, debug and release builds of the app (the Rust
#                     core built for every ABI in gradle.properties) and of the Wear OS
#                     app (wear/), then a 16 KB page alignment check of the APKs
#   make device-test  the instrumented tests on an attached device or emulator
# Locally, one ABI is enough: make check ABIS=arm64-v8a
# CI (.github/workflows/android.yml) runs `check` for all four ABIs, then
# `device-test` on an emulator.
.PHONY: check device-test

GRADLE ?= ./gradlew
ABIS ?=
GRADLE_ARGS = --stacktrace $(if $(ABIS),-Pencore.abis=$(ABIS),)
BUILD_TOOLS ?= $(ANDROID_HOME)/build-tools/36.0.0
# The phone app (debug and release), Encore TV (release, for the projector) and the Wear OS
# app (debug and release; it has no native libraries, so the alignment check finds none).
APKS = app/build/outputs/apk/phone/debug/app-phone-debug.apk app/build/outputs/apk/phone/release/app-phone-release.apk app/build/outputs/apk/tv/release/app-tv-release.apk app/build/outputs/apk/foss/release/app-foss-release.apk \
  wear/build/outputs/apk/debug/wear-debug.apk wear/build/outputs/apk/release/wear-release.apk

check:
	$(GRADLE) $(GRADLE_ARGS) -Pencore.signReleaseWithDebugKey=true \
	  lintPhoneDebug testPhoneDebugUnitTest assemblePhoneDebug assemblePhoneRelease assemblePhoneDebugAndroidTest \
	  assembleTvRelease assembleFossRelease \
	  :wear:lintDebug :wear:testDebugUnitTest :wear:assembleDebug :wear:assembleRelease
	@# Every library that ships is in THIRD_PARTY_LICENSES.md at its version, under a
	@# reviewed licence (plan section 24).
	python3 -I -B ci/check_licences.py --self-test
	mkdir -p build/licences
	$(GRADLE) $(GRADLE_ARGS) -q :app:dependencies --configuration phoneReleaseRuntimeClasspath > build/licences/phone.txt
	$(GRADLE) $(GRADLE_ARGS) -q :app:dependencies --configuration tvReleaseRuntimeClasspath > build/licences/tv.txt
	$(GRADLE) $(GRADLE_ARGS) -q :wear:dependencies --configuration releaseRuntimeClasspath > build/licences/wear.txt
	@# The F-Droid build must carry no Google library and nothing from outside the usual
	@# library sources (docs/adr/android-0021).
	$(GRADLE) $(GRADLE_ARGS) -q :app:dependencies --configuration fossReleaseRuntimeClasspath > build/licences/foss.txt
	grep -q "androidx.media3" build/licences/foss.txt
	@if grep -E "com\.google\.android\.gms|com\.google\.firebase|com\.google\.android\.datatransport|org\.rustls|media3-cast" build/licences/foss.txt; then \
	  echo "the F-Droid build must not use the libraries above" >&2; exit 1; fi
	python3 -I -B ci/check_licences.py THIRD_PARTY_LICENSES.md "$${GRADLE_USER_HOME:-$$HOME/.gradle}" build/licences/phone.txt build/licences/tv.txt --watch build/licences/wear.txt
	@# zipalign -P 16: every uncompressed .so in the APK starts on a 16 KB page
	@# (developer.android.com/guide/practices/page-sizes, "Check alignment").
	@for apk in $(APKS); do \
	  "$(BUILD_TOOLS)/zipalign" -c -P 16 -v 4 "$$apk" | grep -E '\.so' ; \
	  "$(BUILD_TOOLS)/zipalign" -c -P 16 4 "$$apk" || { echo "$$apk is not 16 KB aligned" >&2; exit 1; }; \
	done
	@echo "check-android: passed"

device-test:
	$(GRADLE) $(GRADLE_ARGS) connectedPhoneDebugAndroidTest
