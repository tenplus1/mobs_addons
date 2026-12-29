#!/bin/bash
# Live VoxeLibre tests for the companion mods.
# Locates VoxeLibre 0.92.4 under upstream/mineclone2, or downloads that release.
set -u

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(cd "$SCRIPT_DIR/../.." && pwd)
RUNDIR=${1:-$ROOT/runs/voxelibre}
PORT=30170
DISPLAY_NUM=:93
PLAYER=tester
GAME_URL=https://cdn.content.luanti.org/uploads/3e11bd7181.zip

export PATH="/usr/games:/usr/local/games:$PATH"

if command -v luantiserver >/dev/null 2>&1; then
  SERVER_BIN=luantiserver
  SERVER_MODE=
elif command -v minetestserver >/dev/null 2>&1; then
  SERVER_BIN=minetestserver
  SERVER_MODE=
elif command -v luanti >/dev/null 2>&1; then
  SERVER_BIN=luanti
  SERVER_MODE=--server
elif command -v minetest >/dev/null 2>&1; then
  SERVER_BIN=minetest
  SERVER_MODE=--server
else
  echo "Luanti server binary not found" >&2
  exit 1
fi

if command -v luanti >/dev/null 2>&1; then
  CLIENT_BIN=luanti
elif command -v minetest >/dev/null 2>&1; then
  CLIENT_BIN=minetest
else
  echo "Luanti client binary not found" >&2
  exit 1
fi

GAME_SRC=
if [ -d "$ROOT/upstream/mineclone2" ]; then
  GAME_SRC=$ROOT/upstream/mineclone2
elif [ -d "$ROOT/upstream/VoxeLibre" ]; then
  GAME_SRC=$ROOT/upstream/VoxeLibre
else
  mkdir -p "$ROOT/upstream" "$ROOT/downloads"
  echo "downloading VoxeLibre 0.92.4"
  curl -fsSL -o "$ROOT/downloads/voxellibre.zip" "$GAME_URL"
  tmp=$(mktemp -d)
  unzip -q "$ROOT/downloads/voxellibre.zip" -d "$tmp"
  if [ -d "$tmp/mineclone2" ]; then
    mv "$tmp/mineclone2" "$ROOT/upstream/mineclone2"
  else
    echo "unexpected VoxeLibre archive layout" >&2
    rm -rf "$tmp"
    exit 1
  fi
  rm -rf "$tmp"
  GAME_SRC=$ROOT/upstream/mineclone2
fi

rm -rf "$RUNDIR"
mkdir -p "$RUNDIR/home/.minetest/games" "$RUNDIR"
export HOME_SAVE=${HOME:-}
export HOME=$RUNDIR/home
cp -a "$GAME_SRC" "$HOME/.minetest/games/mineclone2"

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

FAILED=0

run_case() {
  local scenario=$1
  local addons=$2
  local extra=$3
  local case_dir=$RUNDIR/$scenario
  rm -rf "$case_dir"
  mkdir -p "$case_dir/world/worldmods" "$case_dir/world/vl_test"
  cp -r "$ROOT/mobs_compat" "$case_dir/world/worldmods/mobs_compat"
  if [ "$addons" = "path" ] || [ "$addons" = "addons" ] || [ "$addons" = "coexist" ]; then
    cp -r "$ROOT/mobs_pathfinding" "$case_dir/world/worldmods/mobs_pathfinding"
  fi
  if [ "$addons" = "addons" ] || [ "$addons" = "coexist" ]; then
    cp -r "$ROOT/mobs_stamina" "$case_dir/world/worldmods/mobs_stamina"
    cp -r "$ROOT/mobs_health" "$case_dir/world/worldmods/mobs_health"
  fi
  if [ "$addons" = "stamina" ]; then
    cp -r "$ROOT/mobs_stamina" "$case_dir/world/worldmods/mobs_stamina"
  fi
  if [ "$addons" = "health" ]; then
    cp -r "$ROOT/mobs_health" "$case_dir/world/worldmods/mobs_health"
  fi
  if [ "$addons" = "coexist" ]; then
    if [ ! -d "$ROOT/upstream/mobs" ] || [ ! -d "$ROOT/upstream/mobs_monster" ]; then
      echo "Mobs Redo missing; run .harness/setup.sh" >&2
      FAILED=1
      return
    fi
    cp -r "$ROOT/upstream/mobs" "$case_dir/world/worldmods/mobs"
    cp -r "$ROOT/upstream/mobs_monster" "$case_dir/world/worldmods/mobs_monster"
  fi
  cp -r "$ROOT/.tests/voxelibre/vl_test" "$case_dir/world/worldmods/vl_test"
  printf '%s\n' "$scenario" > "$case_dir/world/vl_test/scenario.txt"

  cat > "$case_dir/world/world.mt" <<EOF
gameid = mineclone2
backend = sqlite3
player_backend = sqlite3
auth_backend = sqlite3
mod_storage_backend = sqlite3
EOF

  cat > "$case_dir/server.conf" <<EOF
port = $PORT
bind_address = 127.0.0.1
mg_name = flat
enable_damage = true
creative_mode = false
time_speed = 0
world_start_time = 0
server_announce = false
max_users = 4
default_privs = interact, shout, fly, fast, noclip, server
mobs_spawn = false
EOF
  if [ -n "$extra" ]; then
    printf '%s\n' "$extra" >> "$case_dir/server.conf"
  fi

  "$SERVER_BIN" $SERVER_MODE --world "$case_dir/world" --gameid mineclone2 --config "$case_dir/server.conf" \
    --port $PORT --logfile "$case_dir/server.log" > "$case_dir/server.stdout" 2>&1 &
  SERVER_PID=$!
  local i
  for i in $(seq 1 40); do
    grep -q "listening on" "$case_dir/server.log" 2>/dev/null && break
    kill -0 $SERVER_PID 2>/dev/null || break
    sleep 0.5
  done

  DISPLAY=$DISPLAY_NUM LIBGL_ALWAYS_SOFTWARE=1 "$CLIENT_BIN" --go --address 127.0.0.1 --port $PORT \
    --name $PLAYER --password "" --logfile "$case_dir/client.log" > "$case_dir/client.stdout" 2>&1 &
  CLIENT_PID=$!

  local ok=0
  for i in $(seq 1 80); do
    if [ -f "$case_dir/world/vl_test/done.txt" ]; then
      ok=1
      break
    fi
    kill -0 $SERVER_PID 2>/dev/null || break
    sleep 1
  done

  kill $CLIENT_PID 2>/dev/null
  CLIENT_PID=
  kill -INT $SERVER_PID 2>/dev/null
  wait $SERVER_PID 2>/dev/null
  SERVER_PID=
  sleep 1

  echo "== $scenario =="
  cat "$case_dir/world/vl_test/results.txt" 2>/dev/null || echo "(no results)"
  if grep -E "ERROR|LuaError|ModError|stack traceback" "$case_dir/server.log" "$case_dir/server.stdout" >/dev/null 2>&1; then
    echo "Lua errors in $scenario"
    grep -E "ERROR|LuaError|ModError|stack traceback" "$case_dir/server.log" | head -8
    FAILED=1
  fi
  if [ "$addons" = "stock" ]; then
    echo "STOCK $scenario recorded"
  elif [ "$ok" != 1 ] || grep -q "^FAIL " "$case_dir/world/vl_test/results.txt" 2>/dev/null; then
    echo "CASE FAILED $scenario"
    FAILED=1
  fi
}

run_case stock_wall stock ""
run_case stock_stairs stock ""
run_case stock_far_stairs stock ""
run_case wall path ""
run_case stairs path ""
run_case far_stairs path ""
run_case door_wood path ""
run_case door_dir0 path ""
run_case door_dir1 path ""
run_case door_dir2 path ""
run_case door_dir3 path ""
run_case door_iron path ""
run_case door_disabled path "mobs_pathfinding_open_doors = false"
run_case follow path ""
run_case stamina stamina ""
run_case health health ""
# Reload the health world and check the custom mob again.
if [ -d "$RUNDIR/health/world" ]; then
  case_dir=$RUNDIR/health_reload
  rm -rf "$case_dir"
  mkdir -p "$case_dir"
  cp -a "$RUNDIR/health/world" "$case_dir/world"
  cp "$RUNDIR/health/server.conf" "$case_dir/server.conf"
  printf 'health_reload\n' > "$case_dir/world/vl_test/scenario.txt"
  rm -f "$case_dir/world/vl_test/done.txt" "$case_dir/world/vl_test/results.txt"
  "$SERVER_BIN" $SERVER_MODE --world "$case_dir/world" --gameid mineclone2 --config "$case_dir/server.conf" \
    --port $PORT --logfile "$case_dir/server.log" > "$case_dir/server.stdout" 2>&1 &
  SERVER_PID=$!
  for i in $(seq 1 40); do
    grep -q "listening on" "$case_dir/server.log" 2>/dev/null && break
    sleep 0.5
  done
  DISPLAY=$DISPLAY_NUM LIBGL_ALWAYS_SOFTWARE=1 "$CLIENT_BIN" --go --address 127.0.0.1 --port $PORT \
    --name $PLAYER --password "" --logfile "$case_dir/client.log" > "$case_dir/client.stdout" 2>&1 &
  CLIENT_PID=$!
  ok=0
  for i in $(seq 1 40); do
    [ -f "$case_dir/world/vl_test/done.txt" ] && ok=1 && break
    kill -0 $SERVER_PID 2>/dev/null || break
    sleep 1
  done
  kill $CLIENT_PID 2>/dev/null
  CLIENT_PID=
  kill -INT $SERVER_PID 2>/dev/null
  wait $SERVER_PID 2>/dev/null
  SERVER_PID=
  echo "== health_reload =="
  cat "$case_dir/world/vl_test/results.txt" 2>/dev/null || echo "(no results)"
  if [ "$ok" != 1 ] || grep -q "^FAIL " "$case_dir/world/vl_test/results.txt" 2>/dev/null; then
    echo "CASE FAILED health_reload"
    FAILED=1
  fi
fi
run_case together addons ""
run_case smoke addons ""
run_case coexist coexist ""

if [ "$FAILED" != 0 ]; then
  echo "TEST FAILED"
  exit 1
fi
echo "TEST PASSED"
exit 0
