# Demon Hunter (Fluffy)

Client script for the Demon Slayer RPG on GameId `4127666953`. `src/*.lua` is bundled by `build.ps1` into `main.lua`; never edit `main.lua` by hand.

```powershell
powershell -ExecutionPolicy Bypass -File .\build.ps1
```

## Modules

| File | Role |
|---|---|
| `01_config.lua` | Boot, re-exec unload, `ClientCtx`, `Cfg`, verified physics constants |
| `02_game_adapter.lua` | Remotes, defense-state oracle, block toggle, dash and feint |
| `03_catalogs.lua` | 495 attack timings, links to their R6 versions, 29 VFX packets |
| `04_hitbox_trajectory.lua` | Hitbox and projectile geometry |
| `04b_nav.lua` | PathfindingService walker, sprint travel, stuck recovery, speed governor |
| `04c_parry_calibration.lua` | Learns per-animation hit-time error and lunge travel from damage and parry sparks |
| `04d_hit_learning.lua` | Learns where attacks really land from every fight in view |
| `05_parry_engine.lua` | Animation and VFX threat tracking, action choice, lead timing |
| `05b_esp.lua`, `05c_movement_farm.lua`, `05d_auto_mission.lua`, `05e_mission_escort.lua` | ESP, fly and farm, missions, villager escort |
| `06_ui_lifecycle.lua` | BeverlyLIB UI, HUD, unload |

`parry-lab/` is the offline timing lab (not bundled). `python -I parry-lab/tools/test_calibration.py` checks the calibration logic, `python -I parry-lab/tools/test_engine.py` runs the shipped parry engine against several attackers.

## Verified facts

Source: dump `scripts-Forest-20261222T102216Z` and live read-only probes on 2026-12-22.

| Item | Value | Source |
|---|---|---|
| Forest PlaceId / PlaceVersion | `14220581641` / `1066` | live |
| Dump script identity | 0 changed hashes against the RELEASE dump (`11641576792`) for shared paths | manifest diff |
| Base walk speed, dash | 16 st/s, dash 55 st/s for 0.35 s | `MovementController/init.luau` |
| Fastest sprint | 16 + 9, + 20 with `BoostSpeed` or + 22 with `Heavenly` (one of them, not the sum), before multipliers | `UpdateSpeeds` |
| Speed the server tolerates | 40 st/s over 1000 studs; 45 is pulled back | measured, Plains PV1007, [TESTING.md](TESTING.md) |
| LaunchGuard | resets CFrame when horizontal or upward `AssemblyLinearVelocity` > 600, angular > 150, or NaN; skipped 1 s after `UsingSkill`, `PauseCharacter`, `Hit`, `Stun`, `Ragdoll`, `Grabbed`, `KnockbackImmunity` | live character script |
| Server anti-cheat | exists (`anti-cheat` Cmdr command reviews server observations; `ServerBoundingBoxShower`, `ServerLagShower`); thresholds are server-side and **unknown** | dump |
| `Block` remote | `EVENTS.Block:FireServer()` toggles block | `PlayerControls/init.luau` |
| Dash remote | `playerEvents.dash:FireServer(dir, length)`; the lightning-dash variant sends four arguments | `Dash.luau` |
| Combat state markers | `Parry`, `PingParry`, `Blocking`, `Stun` are direct character children; `States` also holds about 30 BoolValues with randomized names (never write them) | `Hitbox.luau:170`, `UpdateSpeeds.luau:34`, live |
| ESP / farm attributes | `trueLVL`, `LVL`, `Race`, `Breath`, `StyleBDA`, `NPCName`, `HumanoidTitle`, `NoTarget`, `StaticDisplayNPC`, `IsNPC` | live `Workspace.Live` |
| Boss cooldown keys | `BossCD` + `String`, `Temari Arrow`, `Snake Wind`, `Water Students`, ... in profile data | `PublicDataIndexes.luau:16-17`, live |
| Crow / Demon Eye flight | crow cruises at 40 st/s level (faster only while diving, max 120); eye animates against 45 | `CrowMissionClient.luau:811-835`, `DemonEyeReconClient.luau:822` |

## Remotes this script fires

`Block`, `Feint`, `playerEvents.dash`, `ServerInput`, `Dialogue`, `SpawnStreaming`, `CrowMissionEvent`, `DemonEyeReconEvent`, `PayloadCartEvent`, `UnstuckNPCEvent`, `Familiars.FamiliarToggle`, `DemonEsp`; Auto M1 adds `Combat.ToggleEquip`, `Combat.ToggleActivated` and `TriggerMouse1`. Each has a legitimate caller in the game's own client scripts, and every argument shape matches that caller.

37 of the 248 remotes under `ReplicatedStorage.EVENTS` have no reference in any client script (for example `DebugBuySlot`, `ModNotify`, `Simulate`, `TagCombat`). Treat them as possible honeypots. This script never touches them.

## Parry rules measured on the server

- `Blocking` on the character is the lock. A missed press keeps it for about 0.9 s, however early Block is released. A parry that lands removes it 10 ms after the spark, and the next press is accepted at once (3 of 3, 254 to 473 ms after the first).
- The guard therefore covers one landed parry. With several attackers each hit needs its own press.
- A sheathed weapon still parries. The server ignores Block at the spawn point.
- `Effects` packets no longer carry objects but `{ __EffectObjectReference = name }`, the name of an `ObjectValue` in `ReplicatedStorage.Runtime.EffectObjectReferences`. `Adapter.resolveObjects` looks them up. Before that, no parry spark was ever recognised.

## Hit times

`hitAt` in the catalog is an animation position. Most breathing and demon art times were estimates. `04d_hit_learning.lua` records the attacker's animation position whenever anybody nearby is damaged or parries, if exactly one attacker is in reach. Three samples that agree replace the catalog time on that client, and an attack that lands several times gets several times. NPC swings with a `release` curve and attacks with listed hits are left alone.

To ship new samples: run `tests/live_hit_collect.lua` in game, add the positions to `parry-lab/data/hit_samples_<PlaceVersion>.txt`, then

```powershell
python -I parry-lab/tools/apply_hit_samples.py --write
```

How far a lunge carries the attacker is learned the same way (`Cal.lungeStuds`).

## Movement

Every CFrame mover takes its step from `Nav.stepBudget` and calls `Nav.noteCommand` after writing. A position that lands far from the last command, with no game state explaining it, counts as a server snap-back: the cap drops by 20% and movement pauses (0.35 s, or 2.5 s after three in 8 s). The budget is 40 st/s at most (`Physics.legalSpeed`), minus whatever walking, a dash or knockback already moved us, and a slow frame is not caught up. Glide and fly keep velocity at zero, so LaunchGuard never fires.

Farm travel walks the path with the character's own movement input, so the game plays its Run animation and the server sees `Running`. It is then nudged up to `farmTravelSpeed` (40 st/s, the same ceiling). Only corrections are visible to a client, so a silent server log cannot be ruled out.

Checked live in Forest PV1066: path walker 25 studs (arrived, 0 corrections), overground glide 30 studs (0 corrections), underground glide 30 studs at 38 studs depth plus float hold (0 corrections), 0 LaunchGuard stops in all three.

## UI

BeverlyLIB pinned at `326e5a3`. The brand logo is the 256 px Fluffy fox (`eldforge/assets/fluffy-logo-ui.png`, 49 117 bytes, sha256 `a15c144f…`), fetched from a pinned eldforge commit, checked by size and PNG header, cached as `FluffyBrandLogo-a15c144f.png` and registered with `getcustomasset`. Executor functions are read as plain globals: `rawget(_G, ...)` does not see them, which is why the old loader never registered anything and the pill showed the library's placeholder dot.

## Parry lab

`python -I parry-lab/tools/run_headless.py quick` passes every case. `python -I parry-lab/tools/test_calibration.py` checks the online calibration. Core changes in this pass: ordinary hits are blocked before dodged so the dash stays free for an unblockable that is not visible yet, a parried hit keeps the facing until it has landed, and turns aim from where the judge will see us (the same extrapolation as `posesAt`), not from where we stand. Harness fixes: computed frame clock, core catalog override, the turn-away case no longer fails a press that had to leave before the turn could be seen, and contacts are found after the run against the turned body (they used to ignore every turn).

On the corrected judge the `cone`, `matrix` and `fixtures` sections leave 64 answerable cells not parried: 48 dodged at 200 ms point blank and 12 projectiles blocked (both still defended), and 4 where the second hit of the synthetic 80 ms three-hit chain lands at 30 fps. The pre-session core scores 227 on the same judge.

The lab core is not in the bundle. Its catalog has no animation ids and the profile's parry window and hit authority are server-side unknowns, so live parry still runs `05_parry_engine.lua` with online calibration (`04c_parry_calibration.lua`). The live engine already re-plans every frame, extrapolates velocity, schedules every hit of a multi-hit move and drops cancelled tracks; its fallback order now matches the lab (parry, then block, then dash, with the dash first only at low posture), and a guard that is already up answers the next hit instead of a dash, held by `keepGuard` until that hit lands on every channel (animation, projectile, wind ball, VFX packet).

Live SiL check in Forest PV1066 (client-only clone flagged `__DH_SIL_DUMMY`, `NPC CrawlerDemon Swing 1`, hit at 0.458 s, 78 ms ping): four single swings parried 177 to 195 ms before the hit frame against a computed lead of 182 ms; the second swing of a pair 0.35 s apart sent nothing and the held guard was up at its hit. Before the guard fix the same pair spent the dash. SiL only checks detection, timing and choice on our side.

Real savage demons in Forest PV1066: the server accepts the parries. Over the last 173 swings one punch landed late while standing in reach, plus roar ticks and two punches taken while walking away. The fights corrected several timings; the numbers are in [TESTING.md](TESTING.md).

R6 bodies play the animation in an `Animation`'s `ID` attribute instead of `AnimationId`. `Catalogs.linkR6` maps those ids to the same attack at startup. Of 416 such attack ids, 407 have the same length; the rest are Axe and Flail attacks, 8 of which carry their own timing.

## Testing

[TESTING.md](TESTING.md) has the commands, the latest results, the bugs testing found and what is still untested. Start in game with `tests/live_selftest.lua`.

## Unverified

- The server's actual speed and teleport rules; only one tolerated speed was measured.
- Learned parry offsets need real fights to accumulate (3 matched outcomes per animation, or 2 that agree within 50 ms).
- Attack timings other than the common demon punches, their heavies, the Hand Demon roar and those in `parry-lab/data`. The four Swamp attacks, the eight R6 Axe and Flail timings and four hit times moved after their trail marker are estimates.
- Mission names set by the server (`missionMarker`, `CrowDelivery`, `EscortStalkActive`, `StartingQueue`) are not in the client dump; they need an active mission to re-check.
- v2.8 and v2.9 as a whole: they were built after the last game session, so the measured hit times and the guard fix for several attackers have not been fought with yet.
- Raids in game, and whether clicking the flowers of a flower mission counts.
- Insta-Kill has no effect: a client only controls NPCs it simulates, and none of the hostile ones were.
- Parry against real players.
- Permadeath characters (`PDMode`): the script has no guard for them. Farm, missions and raids can cost a life.
