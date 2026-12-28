#!/bin/bash
# Reusable live Luanti test harness.
# Usage: .harness/run_test.sh <scenario-file> [run-name] [--reload] [--pathfinding] [--no-stamina]
#   --reload        after the scenario, stop the server, start it again on the same
#                   world, and log the reloaded mobs for a few seconds.
#   --pathfinding   also enable the mobs_pathfinding companion mod
#   --no-stamina    do not enable the mobs_stamina companion mod
# Everything for a run goes in runs/<run-name>/ (world, logs, mob_log.csv).
set -u

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(dirname "$SCRIPT_DIR")
SCENARIO=${1:?scenario file}
RUN=${2:-run}
shift 2 || true

RELOAD=
USE_PATHFINDING=
USE_STAMINA=1
for arg in "$@"; do
  case "$arg" in
    --reload) RELOAD=--reload ;;
    --pathfinding) USE_PATHFINDING=1 ;;
    --no-stamina) USE_STAMINA= ;;
  esac
done

RUNDIR=$ROOT/runs/$RUN
PORT=30150
DISPLAY_NUM=:91
PLAYER=tester

# Portable binary names: Luanti 5.x may install luanti/luantiserver or the
# older minetest/minetestserver names. The client binary can also act as a
# dedicated server when given --server.
find_bin() {
  local name
  for name in "$@"; do
    if command -v "$name" >/dev/null 2>&1; then
      command -v "$name"
      return 0
    fi
  done
  return 1
}

CLIENT_BIN=$(find_bin luanti minetest) || {
  echo "need a Luanti client binary (luanti or minetest)" >&2
  exit 1
}

SERVER_BIN=
SERVER_ARGS=()
if SERVER_BIN=$(find_bin luantiserver minetestserver); then
  SERVER_ARGS=()
else
  SERVER_BIN=$CLIENT_BIN
  SERVER_ARGS=(--server)
fi

if ! command -v Xvfb >/dev/null 2>&1; then
  echo "need Xvfb" >&2
  exit 1
fi

rm -rf "$RUNDIR"
mkdir -p "$RUNDIR/home/.minetest/games" "$RUNDIR/world/worldmods" "$RUNDIR/world/harness"
export HOME_SAVE=$HOME
export HOME=$RUNDIR/home

# Fresh copies of the stock game and mods, plus companion mods and the test mod.
cp -r "$ROOT/upstream/minetest_game" "$HOME/.minetest/games/minetest_game"
for m in mobs mobs_monster; do cp -r "$ROOT/upstream/$m" "$RUNDIR/world/worldmods/$m"; done
if [ -n "$USE_STAMINA" ]; then
  cp -r "$ROOT/mobs_stamina" "$RUNDIR/world/worldmods/mobs_stamina"
fi
if [ -n "$USE_PATHFINDING" ]; then
  cp -r "$ROOT/mobs_pathfinding" "$RUNDIR/world/worldmods/mobs_pathfinding"
fi
cp -r "$ROOT/.harness/stamina_test" "$RUNDIR/world/worldmods/stamina_test"
[ -f "$ROOT/.harness/extra_settings.conf" ] && cp "$ROOT/.harness/extra_settings.conf" "$RUNDIR/extra.conf"

cp "$SCENARIO" "$RUNDIR/world/harness/scenario.txt"

cat > "$RUNDIR/world/world.mt" <<EOF
gameid = minetest
backend = sqlite3
player_backend = sqlite3
auth_backend = sqlite3
mod_storage_backend = sqlite3
EOF

cat > "$RUNDIR/server.conf" <<EOF
port = $PORT
bind_address = 127.0.0.1
mg_name = flat
mg_flags = nodecorations,nodungeons,nocaves,nobiomes
enable_damage = true
creative_mode = true
mobs_spawn = false
remove_far_mobs = false
time_speed = 0
world_start_time = 18000
active_block_range = 8
server_announce = false
max_users = 4
default_privs = interact, shout, fly, fast, noclip
EOF
[ -f "$RUNDIR/extra.conf" ] && cat "$RUNDIR/extra.conf" >> "$RUNDIR/server.conf"

cleanup() {
  [ -n "${CLIENT_PID:-}" ] && kill $CLIENT_PID 2>/dev/null
  [ -n "${SERVER_PID:-}" ] && kill $SERVER_PID 2>/dev/null
  [ -n "${XVFB_PID:-}" ] && kill $XVFB_PID 2>/dev/null
  sleep 1
  pkill -f "Xvfb $DISPLAY_NUM " 2>/dev/null
  return 0
}
trap cleanup EXIT

start_server() {
  "$SERVER_BIN" "${SERVER_ARGS[@]}" --world "$RUNDIR/world" --gameid minetest --config "$RUNDIR/server.conf" \
    --port $PORT --logfile "$1" > "$1.stdout" 2>&1 &
  SERVER_PID=$!
}

start_server "$RUNDIR/server.log"
sleep 4

Xvfb $DISPLAY_NUM -screen 0 800x600x24 > "$RUNDIR/xvfb.log" 2>&1 &
XVFB_PID=$!
sleep 1

DISPLAY=$DISPLAY_NUM LIBGL_ALWAYS_SOFTWARE=1 "$CLIENT_BIN" --go --address 127.0.0.1 --port $PORT \
  --name $PLAYER --password "" --logfile "$RUNDIR/client.log" > "$RUNDIR/client.stdout" 2>&1 &
CLIENT_PID=$!

# Wait for the scenario to finish (limit 10 minutes).
for i in $(seq 1 600); do
  [ -f "$RUNDIR/world/harness/done.txt" ] && break
  kill -0 $SERVER_PID 2>/dev/null || { echo "server exited early"; break; }
  sleep 1
done

cp "$RUNDIR/world/harness/mob_log.csv" "$RUNDIR/mob_log.csv" 2>/dev/null

if [ "$RELOAD" = "--reload" ]; then
  kill $CLIENT_PID 2>/dev/null; CLIENT_PID=
  kill -INT $SERVER_PID 2>/dev/null
  wait $SERVER_PID 2>/dev/null
  SERVER_PID=
  sleep 2
  # Log reloaded mobs: same scenario file is not reused; just record mobs for 8 seconds.
  printf 'player_name tester\nwait_player 5\nroute 8 0 1.5 0\n' > "$RUNDIR/world/harness/scenario.txt"
  rm -f "$RUNDIR/world/harness/done.txt"
  start_server "$RUNDIR/server_reload.log"
  sleep 4
  DISPLAY=$DISPLAY_NUM LIBGL_ALWAYS_SOFTWARE=1 "$CLIENT_BIN" --go --address 127.0.0.1 --port $PORT \
    --name $PLAYER --password "" --logfile "$RUNDIR/client_reload.log" > "$RUNDIR/client_reload.stdout" 2>&1 &
  CLIENT_PID=$!
  for i in $(seq 1 40); do
    [ -f "$RUNDIR/world/harness/done.txt" ] && break
    sleep 1
  done
  sleep 1
  kill -INT $SERVER_PID 2>/dev/null
  wait $SERVER_PID 2>/dev/null
  SERVER_PID=
  cp "$RUNDIR/world/harness/mob_log.csv" "$RUNDIR/mob_log_reload.csv" 2>/dev/null
fi

echo "== lua errors / warnings =="
grep -iE "error|warning.*mod|stack traceback" "$RUNDIR"/server*.log "$RUNDIR"/server*.log.stdout 2>/dev/null | head -20
echo "== run dir: $RUNDIR =="
ls "$RUNDIR"
