#!/bin/bash
# Run the mobs_sight scenario suite.
# Usage: .harness/run_sight.sh
set -eu

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(dirname "$SCRIPT_DIR")
PREFIX=runs/sight_

run_one() {
  local scenario=$1
  local name=$2
  shift 2
  echo "===== sight $name ====="
  "$SCRIPT_DIR/run_test.sh" "$SCRIPT_DIR/scenarios/$scenario" "sight_$name" --sight "$@"
}

run_one sight_glass.txt sight_glass
run_one sight_stone.txt sight_stone
run_one sight_glass_reach.txt sight_glass_reach
run_one sight_pane_reach.txt sight_pane_reach
run_one sight_open.txt sight_open
run_one sight_around.txt sight_around --pathfinding
run_one sight_flee.txt sight_flee
run_one sight_sealed.txt sight_sealed --pathfinding
run_one sight_shoot.txt sight_shoot
run_one sight_sill.txt sight_sill
# Stamina wraps every entity with run_velocity, including this foreign mob.
run_one sight_foreign.txt sight_foreign --no-stamina
run_one sight_explode.txt sight_explode

python3 "$SCRIPT_DIR/analyze_sight.py" --suite "$ROOT/$PREFIX"
