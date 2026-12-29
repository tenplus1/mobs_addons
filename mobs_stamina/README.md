# Mobs Stamina

Companion mod for Mobs Redo (mod name `mobs`) and VoxeLibre (`mcl_mobs`). Stock mob APIs are not modified. Depends on `mobs_compat`.

Monsters (mob type `monster`) get a stamina pool of 100. While a monster is chasing a player it can sprint to close the gap. Sprinting drains stamina. When stamina reaches 0 the monster is winded and chases more slowly until it has recovered, then it can sprint again. Stamina regenerates whenever the monster is not sprinting. Animals and NPCs are not changed.

## Behaviour

- A chase starts a sprint when the player is at a moderate distance (farther than the monster's reach + 1.5 and inside its view range), or when the player is getting away (farther than a moment ago and farther than reach + 1).
- A sprint lasts until stamina runs out, the monster gets within its reach of the player, or the chase ends. After a sprint ends without running out, the monster waits at least `mobs_stamina_min_state_time` seconds before sprinting again, which avoids rapid switching.
- At 0 stamina the monster becomes winded and chases at the winded multiplier until stamina is back to `mobs_stamina_recover_threshold`.
- Each monster gets its own small random variation of the multipliers and rates.
- The speed change is applied by temporarily scaling the monster's `run_velocity` for one Mobs Redo step and restoring the base value immediately afterwards. The base speed is stored as `stamina_base_run`, and saving or reloading puts the base speed back, so the stored run speed is never left changed.

## Settings

| Setting | Default | Meaning |
| --- | --- | --- |
| `mobs_stamina_sprint_multiplier` | 1.6 | Speed while sprinting, relative to normal run speed |
| `mobs_stamina_winded_multiplier` | 0.6 | Speed while winded, relative to normal run speed |
| `mobs_stamina_drain_rate` | 12 | Stamina lost per second while sprinting |
| `mobs_stamina_regen_rate` | 7 | Stamina regained per second while not sprinting |
| `mobs_stamina_recover_threshold` | 50 | Stamina a winded monster needs before it can sprint again |
| `mobs_stamina_sprint_threshold` | 25 | Stamina needed to start a sprint |
| `mobs_stamina_min_state_time` | 1.5 | Minimum seconds at normal speed before a new sprint |
| `mobs_stamina_variation` | 0.1 | Per-monster random variation (0.1 = plus or minus 10%) |

## Install

Copy `mobs_compat` and the `mobs_stamina` folder into your world's `worldmods` folder (or your mods folder) and enable them. Mobs Redo and VoxeLibre `mcl_mobs` are optional.
