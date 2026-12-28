#!/bin/bash
# Run the pathfinding scenario suite.
# Usage: .harness/run_suite.sh <baseline|pathfinding>
set -eu

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(dirname "$SCRIPT_DIR")
MODE=${1:?mode: baseline or pathfinding}

EXTRA=()
PREFIX=runs/${MODE}_
if [ "$MODE" = "pathfinding" ]; then
  EXTRA=(--pathfinding)
elif [ "$MODE" != "baseline" ]; then
  echo "mode must be baseline or pathfinding" >&2
  exit 1
fi

run_one() {
  local scenario=$1
  local name=$2
  echo "===== $MODE $name ====="
  "$SCRIPT_DIR/run_test.sh" "$SCRIPT_DIR/scenarios/$scenario" "${MODE}_$name" "${EXTRA[@]}"
}

run_one stairs_full.txt stairs_full
run_one stairs_full_neg.txt stairs_full_neg
run_one stairs_full_side.txt stairs_full_side
run_one stairs_node.txt stairs_node
run_one stairs_node_neg.txt stairs_node_neg
run_one far_stairs.txt far_stairs
run_one wall.txt wall
run_one opening.txt opening
run_one decor.txt decor
run_one narrow_gap.txt narrow_gap
run_one flat.txt flat
run_one pillar.txt pillar
run_one chase_both.txt chase_both

python3 "$SCRIPT_DIR/analyze_path.py" --suite "$ROOT/$PREFIX"
