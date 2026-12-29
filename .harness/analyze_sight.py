#!/usr/bin/env python3
"""Pass/fail analysis for the mobs_sight harness scenarios.

Usage:
  .harness/analyze_sight.py <run-dir-or-csv> <test-name>
  .harness/analyze_sight.py --suite <runs-prefix>
"""
import csv
import os
import sys


TREE = "mobs_monster:tree_monster"
FLEE = "stamina_test:flee_animal"
SHOOTER = "mobs_monster:dungeon_master"
EXPLODE = "stamina_test:explode_monster"
FOREIGN = "stamina_test:foreign_mob"


def load_rows(path):
    csv_path = path
    if os.path.isdir(path):
        csv_path = os.path.join(path, "mob_log.csv")
    with open(csv_path, newline="") as f:
        return list(csv.DictReader(f))


def entity_rows(rows, name):
    return [r for r in rows if r.get("entity") == name]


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


def dist_xz(r):
    dx = float(r["x"]) - float(r["px"])
    dz = float(r["z"]) - float(r["pz"])
    return (dx * dx + dz * dz) ** 0.5


def min_hp(rows):
    vals = [int(float(r["php"])) for r in rows if r.get("php") not in (None, "")]
    return min(vals) if vals else None


def noticed(rows):
    return any((r.get("mob_state") == "attack") or (r.get("attack") or "") != "" for r in rows)


def travel(rows):
    total = 0.0
    for i in range(1, len(rows)):
        dx = float(rows[i]["x"]) - float(rows[i - 1]["x"])
        dz = float(rows[i]["z"]) - float(rows[i - 1]["z"])
        total += (dx * dx + dz * dz) ** 0.5
    return total


def analyze(path, test):
    run_dir = path if os.path.isdir(path) else os.path.dirname(path)
    rows = load_rows(path)
    errors = lua_errors(run_dir)
    result = {"test": test, "pass": False, "time": None, "detail": "", "errors": errors}
    if errors:
        result["detail"] = "lua errors: " + errors[0]
        return result

    start = mark_time(rows, "start")
    if test == "sight_foreign":
        mob = after(entity_rows(rows, FOREIGN), start)
        if not mob:
            result["detail"] = "no foreign mob rows"
            return result
        result["pass"] = True
        result["time"] = float(mob[-1]["time"]) - (start or float(mob[0]["time"]))
        result["detail"] = "foreign mob still present, rows=%d" % len(mob)
        return result
    if test == "sight_flee":
        mob = after(entity_rows(rows, FLEE), start)
        if not mob:
            result["detail"] = "no flee animal rows"
            return result
        fled = any(r.get("mob_state") == "runaway" for r in mob)
        result["pass"] = fled
        result["time"] = float(mob[-1]["time"]) - (start or float(mob[0]["time"]))
        result["detail"] = "runaway=%s ended state=%s" % (
            "yes" if fled else "no", mob[-1].get("mob_state") or "")
        return result

    if test == "sight_explode":
        wanted = EXPLODE
    elif test == "sight_shoot":
        wanted = SHOOTER
    else:
        wanted = TREE
    mob = after(entity_rows(rows, wanted), start)
    if not mob:
        result["detail"] = "no %s rows" % wanted
        return result

    saw = noticed(mob)
    hp = min_hp(mob)
    last = mob[-1]
    elapsed = float(last["time"]) - (start or float(mob[0]["time"]))

    if test == "sight_glass":
        result["pass"] = saw
        result["time"] = elapsed
        result["detail"] = "noticed=%s state=%s attack=%s" % (
            "yes" if saw else "no", last.get("mob_state") or "", last.get("attack") or "")
        return result

    if test == "sight_stone":
        result["pass"] = not saw
        result["time"] = elapsed
        result["detail"] = "noticed=%s state=%s attack=%s" % (
            "yes" if saw else "no", last.get("mob_state") or "", last.get("attack") or "")
        return result

    if test in ("sight_glass_reach", "sight_pane_reach", "sight_shoot",
                "sight_sill", "sight_explode"):
        undamaged = hp is not None and hp >= 20
        still_there = True
        if test == "sight_explode":
            still_there = float(last["time"]) >= (start or 0) + 8
        result["pass"] = saw and undamaged and still_there
        result["time"] = elapsed
        result["detail"] = "noticed=%s min_hp=%s dist=%.2f present=%s" % (
            "yes" if saw else "no", hp, dist_xz(last),
            "yes" if still_there else "no")
        return result

    if test == "sight_open":
        damaged = hp is not None and hp < 20
        reached = any(dist_xz(r) <= 2.6 for r in mob)
        result["pass"] = saw and reached and damaged
        result["time"] = elapsed
        result["detail"] = "noticed=%s reached=%s min_hp=%s" % (
            "yes" if saw else "no", "yes" if reached else "no", hp)
        return result

    if test == "sight_around":
        crossed = any(float(r["x"]) >= 4.6 for r in mob)
        reached = any(dist_xz(r) <= 2.8 for r in mob)
        damaged = hp is not None and hp < 20
        result["pass"] = saw and crossed and reached and damaged
        result["time"] = elapsed
        result["detail"] = "noticed=%s crossed=%s reached=%s min_hp=%s ended x=%.2f dist=%.2f" % (
            "yes" if saw else "no", "yes" if crossed else "no",
            "yes" if reached else "no", hp, float(last["x"]), dist_xz(last))
        return result

    if test == "sight_sealed":
        moved = travel(mob)
        undamaged = hp is not None and hp >= 20
        gave_up = last.get("mob_state") != "attack"
        # Sealed target: notice through glass, never hit, and do not grind forever.
        result["pass"] = saw and undamaged and moved <= 36 and gave_up
        result["time"] = elapsed
        result["detail"] = "noticed=%s min_hp=%s travel=%.1f gave_up=%s state=%s" % (
            "yes" if saw else "no", hp, moved, "yes" if gave_up else "no",
            last.get("mob_state") or "")
        return result

    result["detail"] = "unknown test"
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
            "sight_glass", "sight_stone", "sight_glass_reach", "sight_pane_reach",
            "sight_open", "sight_around", "sight_flee", "sight_sealed", "sight_shoot",
            "sight_sill", "sight_foreign", "sight_explode",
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
    print_result(analyze(sys.argv[1], sys.argv[2]))


if __name__ == "__main__":
    main()
