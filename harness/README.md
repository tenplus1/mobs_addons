# Live Luanti mob test harness

Runs a dedicated Luanti server on a flat world plus a real Luanti client under its own Xvfb display (:91). The `stamina_test` mod builds flat ground, spawns mobs, moves the connected player along a scripted route, and logs every mob every 0.2 s.

## Setup

The harness needs the stock Minetest Game, Mobs Redo, and Mobs Redo monsters, which are not committed. Fetch them from ContentDB into `upstream/` (already-present folders are skipped):

    harness/setup.sh

It needs `curl`, `unzip`, and `python3`. Running the tests also needs `luantiserver`, `luanti`, and `Xvfb`.

## Run

Commands below are run from the repository root.

    harness/run_test.sh <scenario-file> [run-name] [--reload]

Example:

    harness/run_test.sh harness/scenarios/chase.txt chase1 --reload
    python3 harness/analyze.py runs/chase1/mob_log.csv

`--reload` stops the server after the scenario, starts it again on the same world, reconnects the client, and writes `mob_log_reload.csv`.

Results go to `runs/<run-name>/`: `mob_log.csv`, `server.log`, `client.log`, and the world.

Extra server settings can be put in `harness/extra_settings.conf`.

## Scenario file

One item per line:

    player_name tester
    spawn <entity> <x> <y> <z>      mob placed at the start (spawn above the ground, e.g. y 1.6)
    wait_player <seconds>          wait until the player joins
    route <seconds> <x> <y> <z>    player glides to this point over <seconds>
    mark <text>                    event line in the log
    save                           reserved, no effect

For later upward-pathfinding work, add terrain in the test mod and write a new scenario with routes that climb.

## Log columns

time, id, entity, type, x, y, z, moved_speed (distance moved since previous log / time), velocity (horizontal speed), mob_state, stamina_state, stamina, run_velocity, base_run, attack (target), px, pz, event

## Notes

- Damage is enabled because Mobs Redo only targets players when damage is enabled. The test sets spawned monsters' damage to 0 and keeps the test player's health topped up.
- Spawned test monsters have attack_animals and light_damage turned off so they chase the player.
- Server shuts down with SIGINT at the end; server and client are stopped by the script.
