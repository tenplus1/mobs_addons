#!/bin/bash
# Live Luanti server test: add-ons ignore a look-alike foreign mob and still
# wrap genuine Mobs Redo mobs.
set -u

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(cd "$SCRIPT_DIR/../.." && pwd)
RUNDIR=${1:-$ROOT/runs/foreign_mob}
PORT=30162
DISPLAY_NUM=:94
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
mkdir -p "$RUNDIR/home/.minetest/games" "$RUNDIR/world/worldmods" "$RUNDIR/world/foreign_test"
export HOME_SAVE=${HOME:-}
export HOME=$RUNDIR/home

cp -r "$ROOT/upstream/minetest_game" "$HOME/.minetest/games/minetest_game"
for m in mobs mobs_monster; do
  cp -r "$ROOT/upstream/$m" "$RUNDIR/world/worldmods/$m"
done
cp -r "$ROOT/mobs_compat" "$RUNDIR/world/worldmods/mobs_compat"
cp -r "$ROOT/mobs_stamina" "$RUNDIR/world/worldmods/mobs_stamina"
cp -r "$ROOT/mobs_health" "$RUNDIR/world/worldmods/mobs_health"
cp -r "$ROOT/mobs_pathfinding" "$RUNDIR/world/worldmods/mobs_pathfinding"
cp -r "$ROOT/.tests/foreign_mob/foreign_test" "$RUNDIR/world/worldmods/foreign_test"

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
default_privs = interact, shout, fly, fast, noclip, server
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

Xvfb $DISPLAY_NUM -screen 0 800x600x24 > "$RUNDIR/xvfb.log" 2>&1 &
XVFB_PID=$!
sleep 1

"$SERVER_BIN" $SERVER_MODE --world "$RUNDIR/world" --gameid minetest --config "$RUNDIR/server.conf" \
  --port $PORT --logfile "$RUNDIR/server.log" > "$RUNDIR/server.log.stdout" 2>&1 &
SERVER_PID=$!
sleep 4

DISPLAY=$DISPLAY_NUM LIBGL_ALWAYS_SOFTWARE=1 "$CLIENT_BIN" --go --address 127.0.0.1 --port $PORT \
  --name $PLAYER --password "" --logfile "$RUNDIR/client.log" > "$RUNDIR/client.log.stdout" 2>&1 &
CLIENT_PID=$!

ok=0
for i in $(seq 1 90); do
  if [ -f "$RUNDIR/world/foreign_test/done.txt" ]; then
    ok=1
    break
  fi
  kill -0 $SERVER_PID 2>/dev/null || { echo "server exited early"; break; }
  sleep 1
done

echo "== results =="
cat "$RUNDIR/world/foreign_test/results.txt" 2>/dev/null || echo "(no results)"

echo "== lua errors / warnings =="
ERRS=$(grep -E "ERROR|LuaError|ModError|stack traceback" "$RUNDIR"/server.log "$RUNDIR"/server.log.stdout 2>/dev/null || true)
if [ -n "$ERRS" ]; then
  echo "$ERRS"
fi

if [ "$ok" != 1 ]; then
  echo "TEST FAILED: timed out or server exited"
  tail -40 "$RUNDIR/server.log" "$RUNDIR/server.log.stdout" 2>/dev/null
  exit 1
fi

if grep -q "^FAIL " "$RUNDIR/world/foreign_test/results.txt"; then
  echo "TEST FAILED"
  exit 1
fi

if ! grep -q "foreign mob test complete" "$RUNDIR/world/foreign_test/results.txt"; then
  echo "TEST FAILED: test did not complete"
  exit 1
fi

if [ -n "$ERRS" ]; then
  echo "TEST FAILED: Lua errors in server log"
  exit 1
fi

echo "TEST PASSED"
exit 0
