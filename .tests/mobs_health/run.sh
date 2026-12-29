#!/bin/bash
# Live Luanti server test for mobs_health.
# Starts a dedicated server on a flat world, connects a client, checks species
# overrides, restart persistence, reset, custom spawn health, and damage.
set -u

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(cd "$SCRIPT_DIR/../.." && pwd)
RUNDIR=${1:-$ROOT/runs/mobs_health}
PORT=30161
DISPLAY_NUM=:92
PLAYER=tester

export PATH="/usr/games:/usr/local/games:$PATH"

SERVER_MODE=
if command -v luantiserver >/dev/null 2>&1; then
  SERVER_BIN=luantiserver
elif command -v minetestserver >/dev/null 2>&1; then
  SERVER_BIN=minetestserver
elif command -v luanti >/dev/null 2>&1; then
  SERVER_BIN=luanti
  SERVER_MODE=--server
elif command -v minetest >/dev/null 2>&1; then
  SERVER_BIN=minetest
  SERVER_MODE=--server
else
  echo "Luanti server binary not found (luantiserver, minetestserver, or luanti)" >&2
  exit 1
fi

if command -v luanti >/dev/null 2>&1; then
  CLIENT_BIN=luanti
elif command -v minetest >/dev/null 2>&1; then
  CLIENT_BIN=minetest
else
  echo "Luanti client binary not found (luanti or minetest)" >&2
  exit 1
fi

if [ ! -d "$ROOT/upstream/minetest_game" ] || [ ! -d "$ROOT/upstream/mobs" ] || [ ! -d "$ROOT/upstream/mobs_monster" ]; then
  echo "upstream packages missing; run .harness/setup.sh first" >&2
  exit 1
fi

rm -rf "$RUNDIR"
mkdir -p "$RUNDIR/home/.minetest/games" "$RUNDIR/world/worldmods" "$RUNDIR/world/health_test"
export HOME_SAVE=${HOME:-}
export HOME=$RUNDIR/home

game_src=$ROOT/upstream/minetest_game
cp -r "$game_src" "$HOME/.minetest/games/minetest_game"
for m in mobs mobs_monster; do
  cp -r "$ROOT/upstream/$m" "$RUNDIR/world/worldmods/$m"
done
cp -r "$ROOT/mobs_compat" "$RUNDIR/world/worldmods/mobs_compat"
cp -r "$ROOT/mobs_stamina" "$RUNDIR/world/worldmods/mobs_stamina"
cp -r "$ROOT/mobs_health" "$RUNDIR/world/worldmods/mobs_health"
cp -r "$ROOT/.tests/mobs_health/health_test" "$RUNDIR/world/worldmods/health_test"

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
  "$SERVER_BIN" $SERVER_MODE --world "$RUNDIR/world" --gameid minetest --config "$RUNDIR/server.conf" \
    --port $PORT --logfile "$1" > "$1.stdout" 2>&1 &
  SERVER_PID=$!
}

wait_done() {
  local limit=$1
  local i
  for i in $(seq 1 "$limit"); do
    [ -f "$RUNDIR/world/health_test/done.txt" ] && return 0
    kill -0 $SERVER_PID 2>/dev/null || { echo "server exited early"; return 1; }
    sleep 1
  done
  echo "timed out waiting for health_test/done.txt"
  return 1
}

start_client() {
  local logfile=$1
  DISPLAY=$DISPLAY_NUM LIBGL_ALWAYS_SOFTWARE=1 "$CLIENT_BIN" --go --address 127.0.0.1 --port $PORT \
    --name $PLAYER --password "" --logfile "$logfile" > "$logfile.stdout" 2>&1 &
  CLIENT_PID=$!
}

stop_client() {
  [ -n "${CLIENT_PID:-}" ] && kill $CLIENT_PID 2>/dev/null
  CLIENT_PID=
  sleep 1
}

stop_server() {
  [ -n "${SERVER_PID:-}" ] && kill -INT $SERVER_PID 2>/dev/null
  wait $SERVER_PID 2>/dev/null
  SERVER_PID=
  sleep 2
}

Xvfb $DISPLAY_NUM -screen 0 800x600x24 > "$RUNDIR/xvfb.log" 2>&1 &
XVFB_PID=$!
sleep 1

echo "== phase 1: override, spawn, custom health, damage =="
start_server "$RUNDIR/server.log"
sleep 4
start_client "$RUNDIR/client.log"
if ! wait_done 90; then
  echo "phase 1 failed"
  tail -50 "$RUNDIR/server.log" "$RUNDIR/server.log.stdout" 2>/dev/null
  exit 1
fi
stop_client
stop_server

echo "== phase 2: restart, persistence, reset =="
rm -f "$RUNDIR/world/health_test/done.txt"
start_server "$RUNDIR/server_reload.log"
sleep 4
start_client "$RUNDIR/client_reload.log"
if ! wait_done 90; then
  echo "phase 2 failed"
  tail -50 "$RUNDIR/server_reload.log" "$RUNDIR/server_reload.log.stdout" 2>/dev/null
  exit 1
fi
stop_client
stop_server

echo "== results =="
cat "$RUNDIR/world/health_test/results.txt"

echo "== lua errors / warnings =="
ERRS=$(grep -E "ERROR|LuaError|ModError|stack traceback" "$RUNDIR"/server*.log "$RUNDIR"/server*.log.stdout 2>/dev/null || true)
if [ -n "$ERRS" ]; then
  echo "$ERRS"
fi

if grep -q "^FAIL " "$RUNDIR/world/health_test/results.txt"; then
  echo "TEST FAILED"
  exit 1
fi

if ! grep -q "phase 2 complete" "$RUNDIR/world/health_test/results.txt"; then
  echo "TEST FAILED: phase 2 did not complete"
  exit 1
fi

if [ -n "$ERRS" ]; then
  echo "TEST FAILED: Lua errors in server log"
  exit 1
fi

echo "TEST PASSED"
exit 0
