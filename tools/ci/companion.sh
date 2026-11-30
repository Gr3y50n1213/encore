# Source from a bash CI step, from any folder, after `cargo build` in server/: starts
# the Jellyfin replay server (with the `GET /Users/Me` reply the companion's sign-in
# check asks for) and this commit's companion server on it, and exports
# ENCORE_REPLAY_URL and ENCORE_COMPANION_URL. Both stop when the step's shell exits.

start_companion() {
  local here repo work py bin data
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  repo="$(cd "$here/../.." && pwd)"
  work="$(mktemp -d)"
  py=python3
  python3 -c '' >/dev/null 2>&1 || py=python
  "$py" -I -B "$here/companion_fixture.py" "$repo/tools/fixtures/jellyfin/recorded.json" "$work/fixture.json" || return 1
  . "$here/replay.sh"
  start_replay "$work/fixture.json" || return 1
  bin="$repo/server/target/debug/encore-server"
  test -x "$bin" || bin="$bin.exe"
  data="$work/data"
  mkdir -p "$data"
  if command -v cygpath >/dev/null; then data="$(cygpath -m "$data")"; fi
  ENCORE_MEDIA_URLS="$ENCORE_REPLAY_URL" ENCORE_SERVER_BIND=127.0.0.1:8097 ENCORE_DATA_DIR="$data" \
    ENCORE_DISCOVERY=off ENCORE_ONLINE_LYRICS=off "$bin" > "$work/server.log" 2>&1 &
  COMPANION_PID=$!
  COMPANION_LOG="$work/server.log"
  trap 'kill "$COMPANION_PID" "$REPLAY_PID" 2>/dev/null || true; echo "--- companion log"; tail -n 20 "$COMPANION_LOG"' EXIT
  for _ in $(seq 300); do
    curl -s -o /dev/null http://127.0.0.1:8097/ && break
    sleep 0.1
  done
  kill -0 "$COMPANION_PID" 2>/dev/null || { echo "the companion server did not start"; cat "$COMPANION_LOG"; return 1; }
  export ENCORE_COMPANION_URL=http://127.0.0.1:8097
  echo "Companion server at $ENCORE_COMPANION_URL"
}
