#!/usr/bin/env bash
# Downloads one file from Maven Central and checks its SHA-256.
#   tools/ci/maven.sh <path under maven2> <sha256> <where to put it>
# Maven Central turns busy CI runners away (HTTP 429), so Google's copy of it is asked
# first. The checksum decides whether the file is the right one, whoever served it.
set -euo pipefail
path="$1" sum="$2" out="$3"
for round in 1 2 3; do
  for base in https://maven-central.storage-download.googleapis.com/maven2 https://repo1.maven.org/maven2; do
    if curl -fsSL --retry 3 --retry-all-errors -o "$out" "$base/$path"; then
      echo "$sum  $out" | sha256sum -c -
      exit 0
    fi
  done
  sleep $((round * 20))
done
echo "could not download $path" >&2
exit 1
