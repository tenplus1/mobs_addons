# Mobs Pathfinding

Companion mod for Mobs Redo (mod name `mobs`). Stock Mobs Redo is not modified.

Ground mobs that are attacking a target or following a player or another mob can walk around walls, through openings, and up stairs or ledges. Flying and swimming mobs are left alone, and a mob ordered to stand does not move. When `mobs_pathfinding_open_doors` is on, monsters and NPCs can also open a closed unlocked door if their collision box fits through the doorway. Animals never open or toggle a door; they walk through a doorway only when it is already physically open. The mob uses its own walking, stepping, and jumping. It does not teleport, and it does not place or break blocks.

## Behaviour

Stock Mobs Redo only starts its own path search after a mob has been stuck for a few seconds, and only when the target is out of sight. Tree monsters and most other mobs also leave `pathfinding` unset, so they never search. A mob that can see a target on a platform therefore walks straight at the target and pushes into the wall.

This mod watches ground mobs that are attacking or following and, when a straight walk cannot reach the target, runs a bounded A* search over standable cells:

- Attack mode runs when `state` is `attack` and the target is a living player or another entity with a position.
- Follow mode runs when `following` is set, the mob is not attacking or running away, and the mob is not ordered to stand. `following` may be a player, a mob ObjectRef, or a mob table with `.object`. A follower uses walk speed and stops inside `reach` instead of pushing into the target.
- Wandering mobs with neither an attack target nor a follow target are left alone. When attacking or following ends, any leftover path is cleared.
- A cell is standable when it has a collision surface and the mob's actual collision box fits there. A 2-block-tall opening is treated as open. A gap that is flush with the mob on both sides is not used, so a 1-wide mob walks around a 1-wide hole instead of pushing into it. A cell that scrapes a wall on one side stays usable, but the search prefers a route with more clearance and avoids cutting a diagonal wall corner.
- Non-colliding nodes are ignored. Grass, shrubs, and similar decorations are not obstacles. Thin colliding layers such as snow are walked on as a floor.
- Neighbours are the four cardinal directions. A neighbour may be up to `mobs_pathfinding_max_step` higher or `mobs_pathfinding_max_drop` lower.
- A step is allowed only when the collision box can sweep along that travel direction without hitting a wall. A gap that is too narrow for the box is not used.
- Stair nodes and slabs are read from their collision boxes, so a stair is a half-step rather than a full block.
- Line of sight is ignored. Seeing the target through air or glass does not skip the search.
- Passage through a neighbour goes through a single hook. Door blockage is judged from the door's real collision box and the mob's travel direction, not from the doors API open/closed state or `_a`/`_b`/`_c`/`_d` names. A rotated door can be physically open while the API calls it closed, and the reverse is also true.
- When door opening is enabled, a physically closed unlocked door is treated as passable for monsters and NPCs only if the mob's collision box fits through the doorway with that door ignored. Surrounding walls, lintels, jambs, and locked doors still block the search. Locked, owned, `doors_protected`, and steel doors stay solid. Area protection from mods such as areas does not count as a lock unless `mobs_pathfinding_doors_ignore_protection` is off. These doors stay solid unless their current collision box already leaves the doorway physically open. A small extra step cost prefers a route that is already physically open. Animals treat a closed door as solid even when the setting is on.
- While following a path, a monster or NPC toggles an unlockable door only when that door's real collision overlaps the walk. It does not toggle a doorway that is already physically open, including a rotated `_a` door. Animals never toggle a door.

The search is not run every step. A mob keeps its current path until the target moves, the mob gets stuck, or the repath interval elapses. Failed searches wait for a cooldown. A per-step cap limits how many searches the server starts at once.

While a path is active the mob faces the current waypoint, including the first step of a staircase. An attacking mob keeps the speed Mobs Redo already applied for that step. A following mob keeps walk speed. If `mobs_stamina` is enabled, sprint and winded speeds still apply while attacking. If a mob's `do_custom` returns false, Mobs Redo skips the rest of that step and pathfinding leaves the mob alone.

If no path exists, for example a target on a tall pillar, the mob stops searching for a short time and does not keep thrashing against the obstacle.

## Settings

| Setting | Default | Meaning |
| --- | --- | --- |
| `mobs_pathfinding_enable` | true | Turn the companion pathfinding on or off |
| `mobs_pathfinding_open_doors` | true | Let attacking or following monsters and NPCs open closed unlocked doors they can fit through. Animals never open doors |
| `mobs_pathfinding_doors_ignore_protection` | true | Let monsters and NPCs open unlocked doors inside protected areas. Locked, owned, and steel doors stay shut either way. Set false to make mobs respect area protection |
| `mobs_pathfinding_search_range` | 22 | How far a search may travel from the mob |
| `mobs_pathfinding_max_nodes` | 1800 | Maximum cells one search may visit |
| `mobs_pathfinding_repath_interval` | 0.8 | Seconds between searches while following a path |
| `mobs_pathfinding_fail_cooldown` | 2.0 | Seconds to wait after a failed search |
| `mobs_pathfinding_stuck_time` | 0.9 | Seconds of little movement before treating the mob as stuck |
| `mobs_pathfinding_max_step` | 1.1 | Highest climb in one move, in nodes |
| `mobs_pathfinding_max_drop` | 2.0 | Deepest drop in one move, in nodes |
| `mobs_pathfinding_searches_per_step` | 3 | Maximum searches started in one server step |

## Install

Copy the `mobs_pathfinding` folder into your world's `worldmods` folder (or your mods folder) and enable it. It depends only on `mobs`. It can run together with `mobs_stamina`.
