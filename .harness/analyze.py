#!/usr/bin/env python3
"""Summarize a harness mob_log.csv: speed by stamina state, stamina drain/recovery,
state changes, and non-monster mobs.

Usage: .harness/analyze.py runs/<name>/mob_log.csv [entity-name]
"""
import csv
import sys
from collections import defaultdict

path = sys.argv[1]
wanted = sys.argv[2] if len(sys.argv) > 2 else "mobs_monster:tree_monster"

rows = list(csv.DictReader(open(path)))
marks = [(r["time"], r["event"]) for r in rows if r["event"]]
mob = [r for r in rows if r["entity"] == wanted]
others = [r for r in rows if r["entity"] and r["type"] != "monster"]

print("events:")
for t, e in marks:
    print("  %6s  %s" % (t, e))

# Speed while moving and chasing, grouped by stamina state. Uses the mob's
# horizontal velocity, which is what Mobs Redo set for that step.
speeds = defaultdict(list)
for r in mob:
    if r["mob_state"] == "attack" and float(r["velocity"]) > 0.1:
        speeds[r["stamina_state"]].append(float(r["velocity"]))

print("\n%s: horizontal velocity while chasing and moving" % wanted)
for state in ("normal", "sprint", "winded"):
    v = speeds.get(state, [])
    if v:
        print("  %-7s samples=%3d  min=%.2f  max=%.2f  avg=%.2f" % (state, len(v), min(v), max(v), sum(v) / len(v)))
    else:
        print("  %-7s no samples" % state)

print("\nstamina state changes:")
prev = None
changes = 0
for r in mob:
    s = r["stamina_state"]
    if prev is not None and s != prev:
        changes += 1
        print("  %6s  %-6s -> %-6s  stamina=%s  velocity=%s  mob_state=%s" % (r["time"], prev, s, r["stamina"], r["velocity"], r["mob_state"]))
    prev = s
print("  total changes:", changes)

st = [float(r["stamina"]) for r in mob if r["stamina"]]
if st:
    print("\nstamina min=%.1f max=%.1f" % (min(st), max(st)))

print("\nrun_velocity values seen on %s: %s" % (wanted, sorted({r["run_velocity"] for r in mob})))

print("\nnon-monster mobs:")
by_name = defaultdict(list)
for r in others:
    by_name[r["entity"]].append(r)
for name, rs in by_name.items():
    vels = sorted({r["velocity"] for r in rs})
    states = sorted({r["stamina_state"] for r in rs})
    print("  %s type=%s rows=%d velocity values=%s stamina_state values=%s run_velocity=%s" % (
        name, rs[0]["type"], len(rs), vels, states, sorted({r["run_velocity"] for r in rs})))
