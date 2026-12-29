# Mobs Sight

Companion mod for Mobs Redo (mod name `mobs`). Stock Mobs Redo is not modified.

Mobs Redo treats every walkable node as a sight blocker. Glass, panes, bars, and fences therefore hide a player who is standing in plain view. This mod lets mobs notice a target through those blocks and keep tracking it. Hitting, shooting, and exploding still need a physically clear line, so a mob cannot punch or blast through a window.

## Behaviour

Stock `line_of_sight` is shared by detection, chase patience, runaway, exploding, and melee. Overriding it for every caller would let a mob punch through glass. This mod replaces visual sight only:

- Detection, chase patience, and animals fleeing use visual sight. See-through blocks do not hide the target.
- Melee punches still use the original physical check on the stock melee ray, from the mob's collision-box eye to the target's collision-box eye. A walkable node, including glass or a pane, blocks the hit. A low chase ray through a sill opening does not decide the punch.
- An exploding mob will not light its fuse through glass. If a fuse is already lit and the physical line is lost, the fuse resets when the mob allows that.
- A shooter will not keep firing into a window it cannot shoot through. Shots wait until the physical line is clear. Homing still uses the engine line of sight, so a projectile that hits glass stops homing.
- Opaque walls and open sight stay the same as stock Mobs Redo.

If the target is visible but a see-through barrier still blocks a hit, the mob keeps watching. With `mobs_pathfinding`, a short glass wall is walked around. If the target is sealed in glass, or the mob is pressed against a pane with no route, it does not grind forever: after the mob's attack patience it stops, and it will not immediately lock onto the same target again while that barrier remains. When a physical line opens, or the target leaves view, the mob can attack again.

## See-through blocks

A walkable node counts as see-through when any of these is true:

- Its drawtype is `glasslike`, `glasslike_framed`, or `glasslike_framed_optional`.
- It is in the `pane` group, which covers glass panes and bars such as steel bars.
- It is in the `fence` group, including fence rails and fence gates.
- It is a door whose node name, ignoring the mod prefix, has `glass` or `bar` as a whole underscore-separated token, such as `doors:door_glass_a` or `xpanes:door_steel_bar_a`. Names such as `barn` or `barrel` do not match.

Stairs, slabs, trapdoors, chests, and ordinary doors stay opaque, even when they are made of glass or let light through. Ice, leaves, and other light-passing solids are not treated as see-through. `mobs_sight_extra_nodes` and `mobs_sight_opaque_nodes` add or remove individual node names.

Non-walkable nodes such as grass already do not block stock sight, and this mod leaves that alone.

## Settings

| Setting | Default | Meaning |
| --- | --- | --- |
| `mobs_sight_enable` | true | Turn seeing through glass and similar blocks on or off |
| `mobs_sight_extra_nodes` | (empty) | Extra see-through node names, separated by commas |
| `mobs_sight_opaque_nodes` | (empty) | Node names that stay opaque, separated by commas |

## Install

Copy the `mobs_sight` folder into your world's `worldmods` folder (or your mods folder) and enable it. It depends only on `mobs`. It can run together with `mobs_pathfinding` and `mobs_stamina`.
