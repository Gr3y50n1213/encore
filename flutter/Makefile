# Checks for the Windows and Linux app (`make check-flutter` from the root). Needs the
# Flutter version in .github/workflows/flutter.yml and, for build, Rust.
#
#   make check    dependencies as locked, analysis and widget tests
#   make build    the release app for this system (CMake builds the core too)

FLUTTER ?= flutter

ifeq ($(OS),Windows_NT)
  PLATFORM := windows
else
  PLATFORM := linux
endif

.PHONY: check build

check:
	$(FLUTTER) pub get --enforce-lockfile
	$(FLUTTER) analyze
	$(FLUTTER) test

build:
	$(FLUTTER) build $(PLATFORM) --release
