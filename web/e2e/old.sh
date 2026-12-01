#!/usr/bin/env bash
# Runs the TV build's test (old.mjs) against an old browser in a container named "old".
# A container now and then can't get its packages, and these old drivers now and then never
# answer while starting the browser. Only that, a browser that never came up (old.mjs ends
# with 75), is tried again, in a fresh container: nothing of the player has run by then,
# and anything else fails at once. A third such try fails the run, with the container's log.
#
#   bash e2e/old.sh <name> <docker run's arguments: options, image, command>
set -euo pipefail
name="$1"
shift
for attempt in 1 2 3; do
  docker rm -f old > /dev/null 2>&1 || true
  docker run -d --name old "$@" > /dev/null
  status=0
  node "$(dirname "$0")/old.mjs" "$name" || status=$?
  if [ "$status" != 75 ]; then
    exit "$status"
  fi
  echo "::warning::$name: the old browser never came up (try $attempt of 3)"
  docker logs old 2>&1 | tail -n 40
done
exit 75
