# Mobs Pathfinding

Companion mod for Mobs Redo (mod name `mobs`). Stock Mobs Redo is not modified.

Monsters (mob type `monster`) that are chasing a player can walk around walls, through openings, and up stairs or ledges. When `mobs_pathfinding_open_doors` is on, they can also open a closed unlocked door if their collision box fits through the doorway. The monster uses its own walking, stepping, and jumping. It does not teleport, and it does not place or break blocks. Animals, NPCs, and flying or swimming mobs are left alone.

## Behaviour

Stock Mobs Redo only starts its own path search after a mob has been stuck for a few seconds, and only when the target is out of sight. Tree monsters and most other monsters also leave `pathfinding` unset, so they never search. A monster that can see a player on a platform therefore walks straight at the player and pushes into the wall.

This mod watches chasing monsters and, when a straight walk cannot reach the player, runs a bounded A* search over standable cells:

- A cell is standable when it has a collision surface and the monster's actual collision box fits there. A 2-block-tall opening is treated as open.
- Non-colliding nodes are ignored. Grass, shrubs, and similar decorations are not obstacles. Thin colliding layers such as snow are walked on as a floor.
- Neighbours are the four cardinal directions. A neighbour may be up to `mobs_pathfinding_max_step` higher or `mobs_pathfinding_max_drop` lower.
- A step is allowed only when the collision box can sweep along that travel direction without hitting a wall. A gap that is too narrow for the box is not used.
- Stair nodes and slabs are read from their collision boxes, so a stair is a half-step rather than a full block.
- Line of sight is ignored. Seeing the player through air or glass does not skip the search.
- Passage through a neighbour goes through a single hook. Door blockage is judged from the door's real collision box and the monster's travel direction, not from the doors API open/closed state or `_a`/`_b`/`_c`/`_d` names. A rotated door can be physically open while the API calls it closed, and the reverse is also true.
- When door opening is enabled, a physically closed unlocked door is treated as passable only if the monster's collision box fits through the doorway with that door ignored. Surrounding walls, lintels, jambs, and locked doors still block the search. Locked, owned, protected, and steel doors stay solid unless their current collision box already leaves the doorway physically open. A small extra step cost prefers a route that is already physically open.
- While following a path, the monster toggles an unlockable door only when that door's real collision overlaps the walk. It does not toggle a doorway that is already physically open, including a rotated `_a` door.

The search is not run every step. A monster keeps its current path until the player moves, the monster gets stuck, or the repath interval elapses. Failed searches wait for a cooldown. A per-step cap limits how many searches the server starts at once.

While a path is active the monster faces the current waypoint, including the first step of a staircase, and keeps the speed Mobs Redo already applied for that step. If `mobs_stamina` is enabled, sprint and winded speeds still apply.

If no path exists, for example a player on a tall pillar, the monster stops searching for a short time and does not keep thrashing against the obstacle.

## Settings

| Setting | Default | Meaning |
| --- | --- | --- |
| `mobs_pathfinding_enable` | true | Turn the companion pathfinding on or off |
| `mobs_pathfinding_open_doors` | true | Let chasing monsters open closed unlocked doors they can fit through |
| `mobs_pathfinding_search_range` | 22 | How far a search may travel from the monster |
| `mobs_pathfinding_max_nodes` | 1800 | Maximum cells one search may visit |
| `mobs_pathfinding_repath_interval` | 0.8 | Seconds between searches while following a path |
| `mobs_pathfinding_fail_cooldown` | 2.0 | Seconds to wait after a failed search |
| `mobs_pathfinding_stuck_time` | 0.9 | Seconds of little movement before treating the monster as stuck |
| `mobs_pathfinding_max_step` | 1.1 | Highest climb in one move, in nodes |
| `mobs_pathfinding_max_drop` | 2.0 | Deepest drop in one move, in nodes |
| `mobs_pathfinding_searches_per_step` | 3 | Maximum searches started in one server step |

## Install

Copy the `mobs_pathfinding` folder into your world's `worldmods` folder (or your mods folder) and enable it. It depends only on `mobs`. It can run together with `mobs_stamina`.
