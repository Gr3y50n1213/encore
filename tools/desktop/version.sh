#!/usr/bin/env bash
# The desktop app's version: flutter/pubspec.yaml's, without the build number. The app's
# own file version comes from the same line, and release.yml checks it against the tag.
set -euo pipefail
version="$(tr -d '\r' < "$(dirname "$0")/../../flutter/pubspec.yaml" | sed -n 's/^version: *\([0-9][0-9.]*\)+[0-9][0-9]* *$/\1/p')"
test -n "$version" || { echo "no version in flutter/pubspec.yaml" >&2; exit 1; }
echo "$version"
