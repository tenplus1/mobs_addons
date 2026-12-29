# Live Luanti mob test harness

Runs a dedicated Luanti server on a flat world plus a real Luanti client under its own Xvfb display (:91). The `stamina_test` mod builds flat ground or a coded test map, spawns mobs, moves the connected player along a scripted route, and logs every mob every 0.2 s.

## Setup

The harness needs the stock Minetest Game, Mobs Redo, and Mobs Redo monsters, which are not committed. Fetch them from ContentDB into `upstream/` (already-present folders are skipped):

    .harness/setup.sh

It needs `curl`, `unzip`, and `python3`. Running the tests also needs a Luanti 5.x server and client plus `Xvfb`. The scripts accept `luantiserver` or `minetestserver`, and `luanti` or `minetest`. If only the client binary is installed, the server is started with `luanti --server`.

## Run

Commands below are run from the repository root.

    .harness/run_test.sh <scenario-file> [run-name] [--reload] [--pathfinding] [--sight] [--no-stamina]

Example:

    .harness/run_test.sh .harness/scenarios/chase.txt chase1 --reload
    python3 .harness/analyze.py runs/chase1/mob_log.csv

`--reload` stops the server after the scenario, starts it again on the same world, reconnects the client, and writes `mob_log_reload.csv`. `--pathfinding` copies `mobs_pathfinding` into the test world. `--sight` copies `mobs_sight` into the test world. `--no-stamina` leaves `mobs_stamina` out.

Pathfinding scenarios live in `.harness/scenarios/` (`stairs_full`, `stairs_node`, `far_stairs`, `wall`, `opening`, `decor`, `narrow_gap`, `flat`, `pillar`, `chase_both`, `door_closed`, `door_disabled`, `door_locked`, `door_too_small`, `opening_offcenter`, `door_rotated_closed`, `door_rotated_open`, `door_and_stairs`, `follow_wall`, `follow_stairs`, `follow_door_closed`, `follow_door_open`, `attack_mob_wall`). Sight scenarios are `sight_glass`, `sight_stone`, `sight_glass_reach`, `sight_pane_reach`, `sight_open`, `sight_around`, `sight_flee`, `sight_sealed`, `sight_shoot`, `sight_sill`, `sight_foreign`, and `sight_explode`. Goal-reach scenarios end shortly after the mob reaches the target. Blocked-door, pillar, `chase_both`, and follower-stop scenarios keep their full hold. Run the suite and print one line per test with:

    .harness/run_suite.sh pathfinding
    .harness/run_suite.sh pathfinding quick
    .harness/run_suite.sh pathfinding wall opening
    python3 .harness/analyze_path.py runs/pathfinding_stairs_full stairs_full

Stock baseline comparisons stay available when needed:

    .harness/run_suite.sh baseline

Sight suite:

    .harness/run_sight.sh
    python3 .harness/analyze_sight.py runs/sight_sight_glass sight_glass

Results go to `runs/<run-name>/`: `mob_log.csv`, `server.log`, `client.log`, and the world.

Extra server settings can be put in `.harness/extra_settings.conf`.

## Scenario file

One item per line:

    player_name tester
    map <name>                     coded test map (flat, stairs_full, stairs_node, ...)
    setting <name> <value>         extra server setting for this scenario
    spawn <entity> <x> <y> <z>      mob placed at the start (spawn above the ground, e.g. y 1.6)
    player_pos <x> <y> <z>         place the player after join
    wait_player <seconds>          wait until the player joins
    route <seconds> <x> <y> <z>    player glides to this point over <seconds>
    hold <seconds>                 keep the player in place
    mark <text>                    event line in the log
    save                           reserved, no effect
    wield <item>                   player holds this item
    follow player                  spawned animals follow the player
    attack_entity <entity>         spawned monsters attack this entity
    detect                         do not force monsters to attack; they must notice the player
    keep_damage                    leave monster damage on, do not make the player immortal, and log player health
    stop_on_goal <kind>            end shortly after the goal is reached

## Log columns

time, id, entity, type, x, y, z, moved_speed (distance moved since previous log / time), velocity (horizontal speed), mob_state, stamina_state, stamina, run_velocity, base_run, attack (target), px, py, pz, pathing, door_node, door_open, php (player health), event

## Notes

- Damage is enabled because Mobs Redo only targets players when damage is enabled. The test sets spawned monsters' damage to 0, marks the test player immortal, and places the player after join so a late map build cannot cause fall damage.
- `.harness/analyze_path.py` prints pass/fail for each pathfinding scenario from the live logs.
- `.harness/run_suite.sh` prints one line per test. Details and the run directory are shown only on failure. The suite exits nonzero if any selected test fails.
- Spawned test monsters have attack_animals and light_damage turned off so they chase the player, unless the scenario uses `attack_entity`.
- Server shuts down with SIGINT at the end; the script waits for the server process to exit and for port 30150 to be free before the next scenario starts.
