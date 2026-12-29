#!/usr/bin/env python3
"""Pass/fail analysis for the pathfinding harness scenarios.

Usage:
  .harness/analyze_path.py <run-dir-or-csv> <test-name>
  .harness/analyze_path.py --suite <runs-prefix>

test-name is one of:
  stairs_full, stairs_full_neg, stairs_full_side, stairs_node, stairs_node_neg,
  far_stairs, wall, opening, decor, narrow_gap, flat, pillar, chase_both,
  door_closed, door_disabled, door_locked, door_too_small, opening_offcenter,
  door_rotated_closed, door_rotated_open, door_and_stairs,
  follow_wall, follow_stairs, follow_door_closed, follow_door_open,
  attack_mob_wall
"""
import csv
import os
import sys
from collections import defaultdict


TREE = "mobs_monster:tree_monster"
FOLLOW_ANIMAL = "stamina_test:follow_animal"
STAND_ANIMAL = "stamina_test:stand_animal"


def load_rows(path):
    csv_path = path
    if os.path.isdir(path):
        csv_path = os.path.join(path, "mob_log.csv")
    with open(csv_path, newline="") as f:
        return list(csv.DictReader(f))


def tree_rows(rows):
    return [r for r in rows if r.get("entity") == TREE]


def entity_rows(rows, name):
    return [r for r in rows if r.get("entity") == name]


def dist_xz_pair(a, b):
    dx = float(a["x"]) - float(b["x"])
    dz = float(a["z"]) - float(b["z"])
    return (dx * dx + dz * dz) ** 0.5


def nearest_row(rows, time, max_dt=0.25):
    best = None
    best_dt = None
    for r in rows:
        dt = abs(float(r["time"]) - time)
        if best_dt is None or dt < best_dt:
            best = r
            best_dt = dt
    if best is None or best_dt > max_dt:
        return None
    return best


def mark_time(rows, text):
    for r in rows:
        event = r.get("event") or ""
        if event.startswith("mark: ") and text in event:
            return float(r["time"])
    return None


def after(rows, t0):
    if t0 is None:
        return rows
    return [r for r in rows if float(r["time"]) >= t0]


def lua_errors(run_dir):
    hits = []
    if not run_dir or not os.path.isdir(run_dir):
        return hits
    for name in os.listdir(run_dir):
        if "server" in name and name.endswith((".log", ".stdout")):
            path = os.path.join(run_dir, name)
            try:
                text = open(path, errors="replace").read()
            except OSError:
                continue
            for line in text.splitlines():
                low = line.lower()
                if "lua error" in low or "stack traceback" in low:
                    hits.append(line.strip())
    return hits


def first_reach(rows, pred):
    for r in rows:
        if pred(r):
            return float(r["time"]), r
    return None, None


def dist_xz(r):
    dx = float(r["x"]) - float(r["px"])
    dz = float(r["z"]) - float(r["pz"])
    return (dx * dx + dz * dz) ** 0.5


def on_platform(r, min_y):
    return float(r["y"]) >= min_y and dist_xz(r) <= 3.2


def door_tail(row):
    name = row.get("door_node") or ""
    if len(name) >= 2:
        return name[-2:]
    return ""


def reached_player(r, max_dist=2.6, max_dy=1.6):
    dy = abs(float(r["y"]) - float(r["py"]) + 1.0)
    # Tree monster object y is about 1 block above its feet; player y is at the feet.
    return dist_xz(r) <= max_dist and abs(float(r["py"]) - (float(r["y"]) - 1.0)) <= max_dy


def yaw_changes(rows):
    changes = 0
    prev = None
    for r in rows:
        key = (round(float(r["x"]), 1), round(float(r["z"]), 1))
        if prev and key != prev:
            changes += 1
        prev = key
    return changes


def wobble_score(rows):
    """Count large heading reversals while the monster is moving on flat ground."""
    reversals = 0
    prev_dx = prev_dz = None
    for i in range(1, len(rows)):
        dx = float(rows[i]["x"]) - float(rows[i - 1]["x"])
        dz = float(rows[i]["z"]) - float(rows[i - 1]["z"])
        if abs(dx) + abs(dz) < 0.04:
            continue
        if prev_dx is not None:
            dot = dx * prev_dx + dz * prev_dz
            if dot < -0.01:
                reversals += 1
        prev_dx, prev_dz = dx, dz
    return reversals


def spin_score(rows):
    """How much the monster moves without getting closer, plus heading thrash."""
    if len(rows) < 5:
        return 0.0, 0
    travel = 0.0
    reversals = 0
    prev_dx = prev_dz = None
    for i in range(1, len(rows)):
        dx = float(rows[i]["x"]) - float(rows[i - 1]["x"])
        dz = float(rows[i]["z"]) - float(rows[i - 1]["z"])
        travel += (dx * dx + dz * dz) ** 0.5
        if abs(dx) + abs(dz) < 0.03:
            continue
        if prev_dx is not None and dx * prev_dx + dz * prev_dz < -0.008:
            reversals += 1
        prev_dx, prev_dz = dx, dz
    return travel, reversals


def log_gaps(rows):
    times = [float(r["time"]) for r in rows if r.get("entity") == TREE]
    if len(times) < 3:
        return 0.0
    gaps = [times[i] - times[i - 1] for i in range(1, len(times))]
    return max(gaps)


def analyze(path, test):
    run_dir = path if os.path.isdir(path) else os.path.dirname(path)
    rows = load_rows(path)
    errors = lua_errors(run_dir)
    result = {
        "test": test,
        "pass": False,
        "time": None,
        "detail": "",
        "errors": errors,
    }

    if errors:
        result["detail"] = "lua errors: " + errors[0]
        return result

    if test in ("follow_wall", "follow_stairs", "follow_door_closed", "follow_door_open"):
        return analyze_follow(rows, test, result)
    if test == "attack_mob_wall":
        return analyze_attack_mob(rows, result)

    mob = tree_rows(rows)
    if not mob:
        result["detail"] = "no tree monster rows"
        return result

    start = mark_time(rows, "start") or mark_time(rows, "climb") or mark_time(rows, "detour")
    if start is None:
        start = float(mob[0]["time"])
    window = after(mob, start)

    if test in ("stairs_full", "stairs_full_neg", "stairs_full_side",
                "stairs_node", "stairs_node_neg", "far_stairs"):
        t, row = first_reach(window, lambda r: on_platform(r, 6.2))
        if t is not None:
            result["pass"] = True
            result["time"] = t - start
            result["detail"] = "reached platform y=%.2f dist=%.2f" % (float(row["y"]), dist_xz(row))
        else:
            last = window[-1]
            result["detail"] = "ended y=%.2f dist=%.2f max_y=%.2f" % (
                float(last["y"]), dist_xz(last), max(float(r["y"]) for r in window))
        return result

    if test in ("wall", "opening", "decor", "narrow_gap", "opening_offcenter"):
        t, row = first_reach(window, lambda r: reached_player(r, 2.8, 1.8))
        if t is not None:
            result["pass"] = True
            result["time"] = t - start
            result["detail"] = "reached player dist=%.2f" % dist_xz(row)
        else:
            last = window[-1]
            result["detail"] = "ended dist=%.2f x=%.2f z=%.2f" % (dist_xz(last), float(last["x"]), float(last["z"]))
        return result

    if test == "door_closed":
        opened = any((r.get("door_open") or "") == "1" for r in window)
        crossed = any(float(r["x"]) >= 4.6 for r in window)
        t, row = first_reach(window, lambda r: reached_player(r, 2.8, 1.8))
        if t is not None and opened and crossed:
            result["pass"] = True
            result["time"] = t - start
            result["detail"] = "opened door and reached player dist=%.2f" % dist_xz(row)
        else:
            last = window[-1]
            result["detail"] = "reach=%s opened=%s crossed=%s ended x=%.2f dist=%.2f" % (
                "yes" if t else "no", "yes" if opened else "no", "yes" if crossed else "no",
                float(last["x"]), dist_xz(last))
        return result

    if test == "door_rotated_closed":
        toggled = any(door_tail(r) in ("_a", "_b") for r in window)
        crossed = any(float(r["x"]) >= 4.6 for r in window)
        t, row = first_reach(window, lambda r: reached_player(r, 2.8, 1.8))
        if t is not None and toggled and crossed:
            result["pass"] = True
            result["time"] = t - start
            result["detail"] = "toggled rotated door and reached player dist=%.2f" % dist_xz(row)
        else:
            last = window[-1]
            result["detail"] = "reach=%s toggled=%s crossed=%s ended x=%.2f door=%s" % (
                "yes" if t else "no", "yes" if toggled else "no", "yes" if crossed else "no",
                float(last["x"]), last.get("door_node") or "")
        return result

    if test == "door_rotated_open":
        slammed = any(door_tail(r) in ("_c", "_d") for r in window)
        stayed_a = all((r.get("door_node") or "") == "doors:door_wood_a" for r in window)
        crossed = any(float(r["x"]) >= 4.6 for r in window)
        t, row = first_reach(window, lambda r: reached_player(r, 2.8, 1.8))
        if t is not None and crossed and stayed_a and not slammed:
            result["pass"] = True
            result["time"] = t - start
            result["detail"] = "walked through open rotated door dist=%.2f" % dist_xz(row)
        else:
            last = window[-1]
            result["detail"] = "reach=%s crossed=%s stayed_a=%s slammed=%s ended x=%.2f door=%s" % (
                "yes" if t else "no", "yes" if crossed else "no",
                "yes" if stayed_a else "no", "yes" if slammed else "no",
                float(last["x"]), last.get("door_node") or "")
        return result

    if test == "door_and_stairs":
        toggled = any(door_tail(r) in ("_a", "_b") for r in window)
        t, row = first_reach(window, lambda r: on_platform(r, 6.2) and reached_player(r, 3.2, 1.8))
        if t is not None and toggled:
            result["pass"] = True
            result["time"] = t - start
            result["detail"] = "opened door, climbed stairs, reached player y=%.2f dist=%.2f" % (
                float(row["y"]), dist_xz(row))
        else:
            last = window[-1]
            result["detail"] = "reach=%s toggled=%s ended y=%.2f dist=%.2f max_y=%.2f door=%s" % (
                "yes" if t else "no", "yes" if toggled else "no",
                float(last["y"]), dist_xz(last), max(float(r["y"]) for r in window),
                last.get("door_node") or "")
        return result

    if test in ("door_disabled", "door_locked", "door_too_small"):
        opened = any((r.get("door_open") or "") == "1" for r in window)
        crossed = any(float(r["x"]) >= 4.6 for r in window)
        last = window[-1]
        ok = (not opened) and (not crossed)
        result["pass"] = ok
        result["time"] = float(last["time"]) - start
        result["detail"] = "opened=%s crossed=%s ended x=%.2f door=%s" % (
            "yes" if opened else "no", "yes" if crossed else "no",
            float(last["x"]), last.get("door_node") or "")
        return result

    if test == "flat":
        t, row = first_reach(window, lambda r: dist_xz(r) <= 2.4)
        reversals = wobble_score(window)
        if t is not None and reversals <= 6:
            result["pass"] = True
            result["time"] = t - start
            result["detail"] = "reached player, heading reversals=%d" % reversals
        else:
            last = window[-1]
            result["detail"] = "dist=%.2f reversals=%d" % (dist_xz(last), reversals)
        return result

    if test == "pillar":
        travel, reversals = spin_score(window)
        gap = log_gaps(window)
        last = window[-1]
        climbed = max(float(r["y"]) for r in window) > 4.0
        # Standing or small pacing at the base is fine. Endless spinning is not.
        # A short server stall can skip a few 0.2 s log ticks. Travel and
        # heading checks still catch a monster that spins or walks in place.
        ok = (not climbed) and reversals <= 18 and travel <= 28 and gap < 2.5
        result["pass"] = ok
        result["time"] = float(last["time"]) - start
        result["detail"] = "travel=%.1f reversals=%d max_gap=%.2f max_y=%.2f" % (
            travel, reversals, gap, max(float(r["y"]) for r in window))
        return result

    if test == "chase_both":
        speeds = defaultdict(list)
        for r in mob:
            if r.get("mob_state") == "attack" and float(r["velocity"]) > 0.1:
                speeds[r.get("stamina_state") or ""].append(float(r["velocity"]))
        sprint = speeds.get("sprint", [])
        normal = speeds.get("normal", [])
        t, row = first_reach(mob, lambda r: dist_xz(r) <= 3.0 and float(r["time"]) > 5)
        stamina_ok = bool(sprint) and (not normal or (sum(sprint) / len(sprint)) > (sum(normal) / len(normal)) + 0.3)
        if t is not None and stamina_ok:
            result["pass"] = True
            result["time"] = t - float(mob[0]["time"])
            result["detail"] = "chase ok, sprint avg=%.2f" % (sum(sprint) / len(sprint))
        else:
            result["detail"] = "reach=%s sprint_samples=%d normal_samples=%d" % (
                "yes" if t else "no", len(sprint), len(normal))
        return result

    result["detail"] = "unknown test"
    return result


def analyze_follow(rows, test, result):
    mob = entity_rows(rows, FOLLOW_ANIMAL)
    if not mob:
        result["detail"] = "no follow animal rows"
        return result

    start = mark_time(rows, "start")
    if start is None:
        start = float(mob[0]["time"])
    window = after(mob, start)
    last = window[-1]

    if test == "follow_wall":
        crossed = any(float(r["x"]) >= 4.6 for r in window)
        t, row = first_reach(window, lambda r: dist_xz(r) <= 3.2)
        end_dist = dist_xz(last)
        settled = [r for r in window if float(r["time"]) >= start + 1.0]
        climbed_player = bool(settled) and max(float(r["y"]) for r in settled) > 1.4
        if t is not None and crossed and 1.2 <= end_dist <= 3.5 and not climbed_player:
            result["pass"] = True
            result["time"] = t - start
            result["detail"] = "followed around wall and stopped dist=%.2f" % end_dist
        else:
            result["detail"] = "reach=%s crossed=%s climbed=%s ended dist=%.2f x=%.2f y=%.2f" % (
                "yes" if t else "no", "yes" if crossed else "no",
                "yes" if climbed_player else "no", end_dist, float(last["x"]), float(last["y"]))
        return result

    if test == "follow_stairs":
        t, row = first_reach(window, lambda r: float(r["y"]) >= 5.3 and dist_xz(r) <= 3.4)
        end_dist = dist_xz(last)
        on_top = float(last["y"]) >= 5.3
        if t is not None and on_top and 1.0 <= end_dist <= 3.6:
            result["pass"] = True
            result["time"] = t - start
            result["detail"] = "followed up stairs y=%.2f dist=%.2f" % (float(last["y"]), end_dist)
        else:
            result["detail"] = "reach=%s ended y=%.2f dist=%.2f max_y=%.2f" % (
                "yes" if t else "no", float(last["y"]), end_dist,
                max(float(r["y"]) for r in window))
        return result

    if test == "follow_door_closed":
        opened = any((r.get("door_open") or "") == "1" for r in window)
        toggled = any(door_tail(r) in ("_b", "_c", "_d") for r in window)
        crossed = any(float(r["x"]) >= 4.6 for r in window)
        approached = max(float(r["x"]) for r in window) >= 2.4
        ok = approached and (not opened) and (not toggled) and (not crossed)
        result["pass"] = ok
        result["time"] = float(last["time"]) - start
        result["detail"] = "approached=%s opened=%s toggled=%s crossed=%s ended x=%.2f door=%s" % (
            "yes" if approached else "no", "yes" if opened else "no",
            "yes" if toggled else "no", "yes" if crossed else "no",
            float(last["x"]), last.get("door_node") or "")
        return result

    if test == "follow_door_open":
        closed = any((r.get("door_open") or "") == "0" for r in window)
        crossed = any(float(r["x"]) >= 4.6 for r in window)
        t, row = first_reach(window, lambda r: dist_xz(r) <= 3.2)
        end_dist = dist_xz(last)
        if t is not None and crossed and not closed and 1.2 <= end_dist <= 3.5:
            result["pass"] = True
            result["time"] = t - start
            result["detail"] = "walked through open door and stopped dist=%.2f" % end_dist
        else:
            result["detail"] = "reach=%s crossed=%s closed=%s ended x=%.2f dist=%.2f door=%s" % (
                "yes" if t else "no", "yes" if crossed else "no",
                "yes" if closed else "no", float(last["x"]), end_dist,
                last.get("door_node") or "")
        return result

    result["detail"] = "unknown follow test"
    return result


def analyze_attack_mob(rows, result):
    mob = tree_rows(rows)
    prey = entity_rows(rows, STAND_ANIMAL)
    if not mob:
        result["detail"] = "no tree monster rows"
        return result
    if not prey:
        result["detail"] = "no stand animal rows"
        return result

    start = mark_time(rows, "start")
    if start is None:
        start = float(mob[0]["time"])
    window = after(mob, start)
    prey_window = after(prey, start)

    def reached_prey(r):
        other = nearest_row(prey_window, float(r["time"]))
        if not other:
            return False
        # Tree monster object y is about 1 block above its feet; the stand
        # animal y is at its feet, same as the player check in reached_player.
        dy = abs(float(other["y"]) - (float(r["y"]) - 1.0))
        return dist_xz_pair(r, other) <= 2.8 and dy <= 1.8

    crossed = any(float(r["x"]) >= 4.6 for r in window)
    t, row = first_reach(window, reached_prey)
    if t is not None and crossed:
        other = nearest_row(prey_window, t)
        result["pass"] = True
        result["time"] = t - start
        result["detail"] = "reached prey dist=%.2f" % (dist_xz_pair(row, other) if other else -1)
    else:
        last = window[-1]
        other = nearest_row(prey_window, float(last["time"]))
        dist = dist_xz_pair(last, other) if other else -1
        result["detail"] = "reach=%s crossed=%s ended x=%.2f dist=%.2f state=%s" % (
            "yes" if t else "no", "yes" if crossed else "no",
            float(last["x"]), dist, last.get("mob_state") or "")
    return result


def print_result(result):
    status = "PASS" if result["pass"] else "FAIL"
    timing = "" if result["time"] is None else "  t=%.1fs" % result["time"]
    print("%-22s %s%s  %s" % (result["test"], status, timing, result["detail"]))
    if result["errors"]:
        for line in result["errors"][:5]:
            print("  error:", line)


def main():
    if len(sys.argv) >= 3 and sys.argv[1] == "--suite":
        prefix = sys.argv[2]
        tests = [
            "stairs_full", "stairs_full_neg", "stairs_full_side",
            "stairs_node", "stairs_node_neg", "far_stairs",
            "wall", "opening", "decor", "narrow_gap", "flat", "pillar", "chase_both",
            "door_closed", "door_disabled", "door_locked", "door_too_small",
            "opening_offcenter", "door_rotated_closed", "door_rotated_open",
            "door_and_stairs", "follow_wall", "follow_stairs",
            "follow_door_closed", "follow_door_open", "attack_mob_wall",
        ]
        failed = 0
        for test in tests:
            run_dir = prefix + test
            if not os.path.isdir(run_dir):
                print("%-22s FAIL  missing %s" % (test, run_dir))
                failed += 1
                continue
            result = analyze(run_dir, test)
            print_result(result)
            if not result["pass"]:
                failed += 1
        sys.exit(1 if failed else 0)

    if len(sys.argv) < 3:
        print(__doc__)
        sys.exit(2)
    result = analyze(sys.argv[1], sys.argv[2])
    print_result(result)
    sys.exit(0 if result["pass"] else 1)


if __name__ == "__main__":
    main()
