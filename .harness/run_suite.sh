#!/bin/bash
# Run the pathfinding scenario suite.
# Usage: .harness/run_suite.sh <baseline|pathfinding> [quick|scenario...]
set -u

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(dirname "$SCRIPT_DIR")
MODE=${1:?mode: baseline or pathfinding}
shift || true

EXTRA=()
PREFIX=runs/${MODE}_
if [ "$MODE" = "pathfinding" ]; then
  EXTRA=(--pathfinding)
elif [ "$MODE" != "baseline" ]; then
  echo "mode must be baseline or pathfinding" >&2
  exit 1
fi

ALL_TESTS="stairs_full stairs_full_neg stairs_full_side stairs_node stairs_node_neg far_stairs wall opening decor narrow_gap flat pillar chase_both door_closed door_disabled door_locked door_too_small opening_offcenter door_rotated_closed door_rotated_open door_and_stairs follow_wall follow_stairs follow_door_closed follow_door_open attack_mob_wall"
QUICK_TESTS="flat wall stairs_full door_closed follow_wall"

TESTS=$ALL_TESTS
if [ $# -eq 1 ] && [ "$1" = "quick" ]; then
  TESTS=$QUICK_TESTS
elif [ $# -gt 0 ]; then
  TESTS=$*
fi

failed=0
for name in $TESTS; do
  scenario="$SCRIPT_DIR/scenarios/$name.txt"
  if [ ! -f "$scenario" ]; then
    echo "unknown scenario: $name" >&2
    exit 1
  fi
  run_dir="$ROOT/${PREFIX}$name"
  HARNESS_QUIET=1 "$SCRIPT_DIR/run_test.sh" "$scenario" "${MODE}_$name" "${EXTRA[@]}"
  result=$(python3 "$SCRIPT_DIR/analyze_path.py" "$run_dir" "$name" 2>&1) || true
  status=FAIL
  case "$result" in
    *" PASS"*) status=PASS ;;
  esac
  timing=""
  case "$result" in
    *"t="*)
      rest=${result#*t=}
      timing=" t=${rest%% *}"
      ;;
  esac
  echo "$name $status$timing"
  if [ "$status" != "PASS" ]; then
    failed=1
    echo "$result"
    echo "run dir: $run_dir"
  fi
done

exit $failed
