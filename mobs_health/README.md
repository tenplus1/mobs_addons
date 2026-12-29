# Mobs Health

Companion mod for Mobs Redo (mod name `mobs`) and VoxeLibre (`mcl_mobs`). Stock mob APIs are not modified. Depends on `mobs_compat`. It works alongside [`mobs_stamina`](../mobs_stamina/).

An admin can set the health of one monster species for the current world, and can spawn a single monster with a chosen amount of health. Overrides are stored in this world's mod storage and survive a restart.

## Behaviour

- `/mobs_health` sets, lists, or resets a species override for this world only.
- Newly spawned monsters of that species get the configured health as both their current health and their maximum.
- Monsters that are already alive keep the health and maximum they already have. Changing or resetting an override does not rewrite them.
- `/mobs_health_spawn` places one monster near the caller with the given health as both current health and maximum. That individual keeps the custom maximum after the world is saved and reloaded, even if the species override later changes or is reset.
- Mobs Redo caps `self.health` at `self.prop.hp_max` and shows that maximum on the nametag and infotext. This mod sets the entity `hp_max` property, refreshes `self.prop`, and writes `hp_max` into the mob's saved static data so the custom maximum is still there after activation.
- Both commands require the `server` privilege.

## Commands

```
/mobs_health
/mobs_health list
/mobs_health mobs_monster:tree_monster 80
/mobs_health mobs_monster:tree_monster reset
/mobs_health_spawn mobs_monster:tree_monster 200
```

`/mobs_health` with no arguments prints usage and the current overrides. Health must be a whole number of at least 1. The species name must be a registered Mobs Redo or VoxeLibre mob, for example `mobs_monster:tree_monster` or `mobs_mc:zombie`.

## Install

Copy `mobs_compat` and the `mobs_health` folder into your world's `worldmods` folder (or your mods folder) and enable them. Mobs Redo and VoxeLibre `mcl_mobs` are optional. Both commands still require the `server` privilege.
