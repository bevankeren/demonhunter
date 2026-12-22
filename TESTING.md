# Testing

Last run: 2026-12-22. v1.0 is the public release of the build tested here as v3.0; v2.x and v3.0 are internal numbers from before it. The slayer fights and the self-test are from v3.0, the other live results from v2.7. Forest (PlaceId `14220581641`, PlaceVersion `1066`) first, then Plains (`14220581884`, `1007`) with a level 11 character at 170 to 270 ms ping.

## How to run

```powershell
powershell -ExecutionPolicy Bypass -File .\build.ps1
```

```powershell
selene src
```

```powershell
python -I parry-lab/tools/test_calibration.py
```

```powershell
python -I parry-lab/tools/test_engine.py
```

```powershell
python -I parry-lab/tools/run_headless.py
```

In game: execute `main.lua`, wait until the window is up, then execute `tests/live_selftest.lua`. It takes about 30 s and prints `[DH_SELFTEST] N pass, N fail, N skip`; the lines are in `_G.DH_SELFTEST.lines`. It puts every setting back. It moves the character a few studs and skips that part if a hostile is within 60 studs.

Do not run it right after spawning: while the character has `Forcefield` the server ignores Block, and the parry section skips itself.

The other live tests, each run after `main.lua`:

| Script | What it does | Result in |
|---|---|---|
| `tests/live_parry_fight.lua` | walks to the nearest hostile NPC and defends in its reach, never attacks. `_G.DH_FIGHT_MODE = "kite"` keeps moving, `_G.DH_FIGHT_GROUP = true` picks a group of three | `_G.DH_FIGHT` |
| `tests/live_parry_lunge.lua` | unknown against learned lunge on a local dummy | `_G.DH_LUNGE` |
| `tests/live_pvp_bench.lua` | finds slayers, one fight per breathing style, moves like a player and only defends after the opening hits. Backs off when a player comes near. `_G.DH_BENCH_OPTS` | `_G.DH_BENCH` |
| `tests/live_hit_collect.lua` | watches NPC fights and collects hit times | `_G.DH_COLLECT` |
| `tests/live_mission.lua` | logs one auto mission, with the NPCs near every hit | see the file |
| `tests/live_farm.lua` | runs Auto Farm. `_G.DH_FARM_OPTS = { seconds, kills, cfg }` | `_G.DH_FARM` |
| `tests/live_parry_motion.lua` | local dummy that runs in late, circles, leaves or stays out of range | `_G.DH_MOTION` |
| `tests/live_parry_sweep.lua` | plays every catalog attack on local dummies, 100 ids per run, `_G.DH_SWEEP_FROM` picks the part. Auto Parry does not protect you while it runs | `_G.DH_SWEEP` |
| `tests/live_rubberband.lua` | moves along an open lane at chosen speeds and logs every pull-back. `_G.DH_RB_OPTS = { angle, length, custom }` | `_G.DH_RB` |

**The fight and the farm can kill the character.** Both refuse to run on a permadeath character (`PDMode`) unless `_G.DH_FIGHT_ALLOW_PERMADEATH = true` is set first.

## Latest results

| Check | Result |
|---|---|
| `build.ps1` | exit 0, `Block check: OK`, 10309 lines, 13 modules |
| `selene src`, `selene tests` | 0 errors, 0 parse errors; `src` also 0 warnings |
| `test_calibration.py` | all 29 checks ok |
| `test_engine.py` | all 13 scenes ok; v2.9 fails the two high-ping combos, v2.8 two of the older ones (below) |
| `run_headless.py quick` | 18 named scenarios ok |
| `run_headless.py` (full) | 139,980 cells, 20 of 20 mutants caught, every gate 0 except `missedAnswerable` 64 (below) |
| `tests/live_selftest.lua` | v3.0 at 306 to 312 ms ping: 61 pass, 1 fail, 0 skip. The fail: 1 of the 10 Plains roam waypoints had no walkable route, so the farm glides there |
| `tests/live_parry_motion.lua` | 48 pass, 0 fail (before the last three fixes, which do not touch what it checks) |
| `tests/live_parry_sweep.lua` | all 909 attack ids answered with the right defence in time, 0 failed to load (same build as the motion test) |
| Animation id coverage | all 1906 ids in the live game are listed or linked, 0 unknown, in Forest and Plains |

The motion test and sweep were last run before v2.8.

The first version of the sweep (16 dummies, all ids at once) was running when the client crashed. The current one ran all ten parts without trouble.

### Rubberbanding

Measured in Plains at 170 ms ping. A pull is any jump away from where the last frame left us.

| Speed | Distance one way | Pulls |
|---|---|---|
| 37 and 40 st/s | 1000 studs, both directions | none from the server (one leg had three 1.2 stud bumps) |
| 42 | 368 studs, both directions | none |
| 45 | 368 | 1, 25 studs, after 5 s |
| 48, without and with the game's sprint | 368 | 1, 22 to 30 studs, after 4 to 5 s |
| 70 (the old speed) | 280 | 4, about 40 studs each, from 2 s on, then every second |

- Reporting a matching velocity made it worse: 5 to 6 pulls of up to 95 studs at 70.
- Sprinting does not raise the limit.
- Test one way only. On a 180 stud lane with turns, 48 st/s looked clean for 20 s.
- The limit is a measurement, not a known server rule. Other places, higher ping or speed buffs may differ.

All movers now share a 40 st/s ceiling. After that: 0 corrections in every farm and fight, and on a 1246 stud walk (38 s).

### Moving fights

Three attacks (demon punch, katana M1, unparryable demon heavy) on a local dummy, twice per case. This checks detection, timing and choice on our side; the server is not involved.

| Case | Answer | Sent before the hit |
|---|---|---|
| standing | parry, dodge for the heavy | 177 to 242 ms |
| runs in, inside 150 ms before the hit | same | 176 to 264 ms |
| runs in, inside 80 ms before the hit | same | 175 to 282 ms |
| circles at 40 st/s | same | 119 to 177 ms |
| leaves before the hit | nothing sent | |
| never in range | nothing sent | |
| attacker appears 110 ms before the hit | same | 90 to 102 ms for the parries, which at 170 ms ping only just reaches the server |
| we glide in at 50 st/s | same | about 280 ms for the punch |

### Auto Farm

| Run | Kills | Dealt / taken | Notes |
|---|---|---|---|
| before the weapon fix | 0 in 90 s | 0 / not noted | every swing ignored, weapon sheathed |
| walk destination fixed | 2 in 77 s | 548 / 24.9 | 11 parries |
| no swings into a threat | 3 in 80 s | not noted / 0 | still fell through the map after an underground kill |
| fall fixed | 3 in 85 s | 793 / 31.8 | 10 parries, no falls, 3 hits |
| early feint and R6 ids | 2 in 100 s | 953 / 0 | 9 parries, 5 dodges, 0 corrections |

| Plains, 240 ms ping | 2 in 50 s | 379 / 114 | died shortly after, see below |
| full ping compensation | 2 in 170 s | 729 / 29 | 41 parries, 28 dodges; stood next to one target for 90 s without attacking |
| **current build**, 260 ms ping | 4 in 100 s | 957 / 50 | 10 parries, 8 dodges, 0 corrections, attached within seconds |

The targets in Plains were level 83 to 153, the character level 11.

**The Plains death:** a level 184 player joined the fight and did most of the damage (24.2 per hit), and a demon's punch finished it. Our own part was parries leaving too late at that ping and walking into a swing that had already started. Both are fixed.

Backoff, with Auto Parry off and standing behind the demon: went under at 45% HP, took no hit for 69 s, came back at 70%, and went under again.

Insta-Kill does nothing to hostile NPCs. A second approach, raising the simulation radius to 1000, gave this client 657 of 785 samples of nearby NPCs but 0 of 1386 of hostile ones within 200 studs. Close range and a health change without ownership were not tried. The feature stays in, off by default.

First attempt: it does nothing to these demons. It needs a target this client simulates, and the server kept all of them (0 of 178 samples on one target, 0 of 6 demons nearby).

### Real fights

Savage demons; fights 1 to 8 in Forest at 72 to 100 ms ping, fight 9 in Plains at 226 ms. The script only defended.

| Fight | Build | Swings | Parry / dodge / block | HP lost | What it showed |
|---|---|---|---|---|---|
| 1 | before fixes | 1 | 0 / 1 / 0 | 12.0 | heavy swing dodged too late |
| 2 | before fixes | 2 | 1 / 1 / 0 | 12.0 | same heavy, same late dodge |
| 3 | heavy timing and dodge lead fixed | 28 | 25 / 3 / 0 | 11.7 | one punch parried too late (8.2), two roar ticks |
| 4 | walker fixed | 47 | 39 / 4 / 1 | 18.2 | three roar ticks; one punch (12.9) while walking away |
| 5 | same, back turned at every swing | 49 | 44 / 4 / 0 | 3.6 | two roar ticks; facing does not matter for a parry |
| 6 | windup and release timing | 49 | 41 / 4 / 3 | 30.8 | ten roar ticks; one punch (12.9) while walking away |
| 7 | self-test build, `kite` mode | 45 | 40 / 3 / 5 | 14.3 | 8 hits, all roar ticks: the server ends any guard after about 0.9 s |
| 8 | dash out of the roar, then block | 46 | 39 / 11 / 4 | 7.2 | 4 roars, one tick each |
| 9 | full ping compensation | 45 | 37 / 8 / 2 | 9.1 | every punch and heavy answered; 5 roar ticks |

Fights 3 to 6 are 173 swings. While standing in reach, one punch landed late and no heavy swing landed. The rest of the damage was roar ticks (1.7 to 1.8 each) and two punches taken while walking away. One more attempt is left out: another NPC killed the target first.

**The character died once.** After fight 6 the test turned Auto Parry off while the demon was still following, and it kept hitting. This is a permadeath character and the game showed 2 lives afterwards; the count before was not recorded. The test now leaves Auto Parry on and refuses permadeath characters.

The full parry-lab run predates the last live-engine and navigation edits; those are in `src/`, which the lab does not load.

### v3.0 against slayers, Plains, 310 to 460 ms ping

`tests/live_pvp_bench.lua`: a few hits until the slayer fights back, then no attacks at all, only Auto Parry while moving like a player (strafe, step in and out, stop, run through, jump). Fights end after about 30 s or at 25% HP (40% in the v2.9 ones). Every slayer used a katana.

| Build | Breathing | Swings | Damage taken | Seconds | Presses / dashes / parry sparks |
|---|---|---|---|---|---|
| v2.9 | Water | 20 | 93 | 30 | 9 / 0 / 2 |
| v2.9 | Snake | 15 | 67 | 20 | 7 / 0 / 1 |
| v2.9 | Wind | 8 | 83 | 10 | 5 / 7 / 1 |
| v3.0, before the last changes | Wind | 24 | 11 (1 hit) | 39 | 15 / 8 / 8 |
| v3.0, before the last changes | Water | 32 | 60 (7 hits) | 41 | 14 / 9 / 7 |
| v3.0, before the last changes | Snake | 29 | 33 (4 hits) | 34 | 14 / 6 / 8 |
| v3.0, before the last changes | Flame | 22 | 71 (7 hits) | 32 | 11 / 7 / 4 |
| v3.0 as shipped | Snake, demons joined in | 14 | 17 (3 hits) | 33 | 5 / 4 / 0 |
| v3.0 as shipped | Flame, another slayer and demons joined in | 11 | 44 (4 hits) | 33 | 5 / 5 / 3 |

One fight per row, so the numbers show a direction and not a rate. The v2.9 fights also had us poking back now and then, which costs parries. Three more v3.0 fights are left out: two on early builds that traded blows the whole time (Snake with three slayers around, 61 lost in 12 s; Water, 75 lost in 15 s), and one Water fight stopped by hand after 12 s with 23 lost. A last Water attempt gave no result: the slayer did not fight and a player walked up.

Only Water, Snake, Wind and Flame slayers that can be fought were in this server. The Mist one is a display. **Beast, Thunder, Stone, Insect, Sound, Love and the others were not met.**

What still gets through at this ping is mostly physics. A press shows on the server one round trip after we see the swing, and a katana M1 lands 0.24 s into it, so the first M1 of a string cannot be parried on sight above about 250 ms. The same goes for Rising Vertical Slash (0.24), Deflecting Slash (0.28) and Left Ascending Slash (0.28).

### v2.7 parry work, Plains, 120 to 190 ms ping

| Fight | Swings | Hits | HP lost | Presses / parry sparks |
|---|---|---|---|---|
| moving, mixed attackers, before the fixes | 16 | 4 | 34 | 14 / not visible |
| standing, sparks decoded | 46 | 6 | 38.2 | 40 / 32 |
| standing | 46 | 3 | 19.1 | 41 / 40 |
| standing | 48 | 2 (roar ticks) | 4.2 | 41 / 41 |
| moving in a circle | 44 | 1 | 14.9 | 39 / 38 |
| standing | 49 | 0 | 0 | 39 / 38 |
| moving, up to 3 attackers | 10 of the target | 10 | 72.6 | 49 / 32 |
| group of 3 | 11 of the target | 6 | 66.4 | 10 / 6 |
| group of 3, guard fix and hit learning on, old catalog times | 6 of the target | 3 | 24.3 | 8 / 2 |

One attacker is close to solved. **Groups are not**: they retreated at 55% HP or ended early. The first hit was usually a breathing form with a wrong catalog time, and the stun after a heavy swing (over 2 s) let the rest through. v2.8 corrects those times but has not been tested against a group.

In the standing fight with 6 hits the parries left about 380 ms before the hit, against a lead of about 260. It did not come back in the later fights and the cause was not found.

**The character died once more** during a cooldown measurement: Auto Parry was off while the NPC was still following. It was not a permadeath character.

### Hit times from other fights

After the slayer fights: 61 more times changed, from 597 samples in all; 24 of them measured, the rest taken from the same form of another weapon. Examples: Dashing Strike 0.350 to 0.554, Left Blade Sweep 0.250 to 0.405, Right Blade Sweep 0.250 to 0.366, Fancy Draw 0.350 to 0.422, Deflecting Slash 0.210 to 0.276. The table below is the first round.

188 samples in about 20 minutes, 43 catalog times changed: 14 measured with three or more samples, 29 taken from the same form of another weapon.

| Attack | Catalog | Seen | Samples |
|---|---|---|---|
| Katana Swing 1 / 2 / 3 | 0.308 / 0.292 / 0.308 | 0.248 / 0.233 / 0.247 | 15 / 7 / 3 |
| Dual Katanas Swing 1 / 2 / 3 | 0.292 / 0.292 / 0.275 | 0.235 / 0.255 / 0.242 | 21 / 20 / 8 |
| Dashing Draw | 0.300 | 0.529 | 5 |
| Dashing Vertical Strike | 0.267 | 0.517 | 3 |
| 360° Slash | 0.558 | 0.332 | 10 |
| Shifting Thrust | 0.350 | 0.300 | 10 |

### Lunges

Local dummy that stands still and dashes in late. Time between our press and the hit, at 122 to 153 ms ping:

| Dash starts before the hit | Lunge unknown | Lunge learned |
|---|---|---|
| 200 ms | 176 to 198 ms | 207 to 223 ms |
| 150 ms | 119 to 145 ms | 214 to 242 ms |
| 100 ms | 93 to 95 ms | 196 to 215 ms |

If the attacker then does not lunge, the parry is wasted (3 of 3).

### Auto missions

12 finished, 10 won: Extermination 2 of 2, Flowers 1 of 1, Escort 3 of 4, Crow Dispatch 4 of 5. The lost crow got stuck on a building; it now flies around obstacles and won the next three. The lost escort had an attacker that was not recognised, probably fixed (`TargetAll`, `CombatTags`). A villager only starts walking after the first ambush, 130 to 284 s in.

### What the live self-test covers

| Section | What is asserted |
|---|---|
| boot | one window after re-exec, API exported, logo loaded in header (36 px) and pill (20 px) |
| catalog data | every attack has their hit time inside the animation |
| parry decisions | 9 `chooseAction` situations, lead range, hitbox front/behind, log export |
| navigation logic | a route toward all 10 roam waypoints; level arrival; 55 studs above or below is not an arrival; speed cap |
| farm and mission logic | live targets exclude our own race; selection, priority order, attach distance for 4 modes, underground height, roam points, night clock, cancel-queue popup never clicked, objective order |
| UI wiring | 21 toggles drive their setting; 21 sliders, dropdowns and keybinds exist |
| ESP | tracks NPCs, hides when off |
| parry SiL | 3 single swings parried 162 to 199 ms before the hit; a paired second swing is covered by the held guard and no dash is spent |
| movement | walker and glide out and back, fly hover (0.00 drift), High Speed under the 40 st/s cap, 0 server corrections, ends on the ground |

Movement legs are as long as the clear flat ground allows (30 studs in the last run). Longer routes come from the fights: 197 studs in 12.6 s and 170 studs in 10.3 s, 0 corrections. Other legs were checked by hand earlier the same day: walker 25 studs, glide 30 studs, underground glide 30 studs at 38 studs depth, all with 0 corrections and 0 LaunchGuard stops.

## Bugs that testing found

| Bug | How it showed | Fix |
|---|---|---|
| Logo never loaded | pill showed a plain pink dot | executor functions are not in `_G`; load the real 256 px fox |
| Dash wasted on the second swing | SiL pair: second swing dodged while the first guard was still up | a raised guard answers the next hit and is held until it lands |
| Glide reported arrival from another level | route probe: "arrived" with the target 55 studs away | arrival needs height within 9 studs; otherwise status `no route` |
| Server snap-back counted against our own write | underground run showed 1 correction | every CFrame writer calls `Nav.noteCommand` |
| Lab judge ignored turns | turned body was not used for hit tests | contacts are computed after the run against the turned body |
| Heavy swing hit us through a dodge | fights 1 and 2: damage at track position 0.40 and 0.38, catalog said 0.474 | catalog 0.385, dodge lead 0.12 to 0.17 s |
| Parry sent about 100 ms late | swings wind up at 0.6x and release at 1.0x; the engine assumed 0.6x to the end | `release` curve in the catalog; parries now leave 164 to 213 ms before the hit |
| Roar outlasts the guard | ticks from track position 0.65 to 1.73, catalog had one hit at 1.041 | hits listed along the roar so the guard is held; later replaced, see the next row |
| Roar still hit through a held guard | fight 7: ticks at track position 1.47 to 1.73 | the server drops a guard after about 0.9 s; now dash out on the first tick and block the rest |
| Auto M1 did no damage | 0 damage in 90 s | `Humanoid:EquipTool` leaves the weapon sheathed; draws it with `ToggleEquip` as the game does |
| Hits ignored while attached below | punches landed from 10 studs straight up | height tolerance 7.5 to 11 studs |
| Farm stuck on `NoPath` | target under a tree | walks to the floor under the target, not to the highest surface; slimmer agent as fallback |
| Fell through the map | after an underground kill | finds the surface above before releasing noclip |
| Defence late after our own swing | farm: two hits after a feint | feints when the enemy swing starts, and Auto M1 waits while a threat is coming |
| R6 attackers were invisible to the parry | R6 bodies play the id in the `ID` attribute | 414 attack ids linked at startup, 8 with their own timing |
| Four Swamp attacks missing | id audit | added, timing estimated |
| Rubberbanding | `live_rubberband.lua`: pulled back at 45 st/s and up | 40 st/s ceiling for every mover, down from 70 |
| Glide faster than its setting | 38 st/s with steering was pulled back, without it was not | the Humanoid walked on top of the step; `Nav.stepBudget` subtracts what already moved us |
| One slow frame became one big jump | steps were speed x frame time | frames count for 50 ms at most |
| Late parries at high ping | round trips of 218 to 401 ms, lead covered 85% of the ping | covers all of it |
| Walked into a swing already under way | dodge sent 213 ms before the hit at 240 ms ping | the farm waits while a threat is coming |
| Stuck above the attach point | sank 1 of 10 studs in 1.5 s: the Humanoid holds itself above the floor | `sinkY` passes the floor in one step |
| Four hit times before the blade moves | compared with the `StartTrail` marker | moved to 0.07 s after the marker, estimated |
| Punch ignored while walking away | it landed at 20.6 studs on screen, reach is 14.5 | reach is also judged from where the server sees us |
| Walker froze after a knockback or dash | stood 21 to 26 studs from the target for up to 12 s | an arrived walker starts again when the target is out of reach |
| Walker had no route to far points | 5 of 10 roam waypoints | plans in stretches: 10 of 10 |
| Parry sparks never recognised | 0 in every fight | effect packets carry references now; `Adapter.resolveObjects` |
| Locked too long after a parry | the engine waited up to 1.02 s, the server 0 | reads `Blocking` instead of a timer |
| Second attacker never answered | marked as answered while the guard was up for the first | stays open and gets its own press |
| 360° Slash ignored behind the attacker | catalog had a forward lane | circle |
| Heavy swing from a second attacker hit us during a parry (v2.9) | `test_engine.py`: heavy 0.20 s after a swing | an unparryable is dodged even while the parry marker is up |
| Next parry held back about 80 ms (v2.9) | `test_engine.py`: swing 0.18 s after a swing | the marker outlasts a landed parry; the server's lock decides |
| Dashing attacks answered about 100 ms before the hit (v3.0) | Dashing Draw, hit time 0.53 s, pressed 26 and 107 ms before | the dash was extrapolated past us; the closest point of its path counts too |
| No guard while stunned (v3.0) | the hit after a hit was never answered | the server does raise a guard during hit stun: 5 presses that arrived 0.04 to 0.31 s into one |
| M1 strings went through at high ping (v3.0) | `test_engine.py`: high ping, M1 combo | the press that is already too late is skipped, and a guard is sent for the next hit of the string, 0.74 s later (44 pairs, most 0.62 to 0.88) |
| Guard for a follow-up that never came (v3.0) | 6 of 6 in the event logs caught nothing, among them ones sent right after a parry | only while the last hit has us stunned |
| RTT in the report read 756 and 956 ms (v3.0) | a second `Parry` marker counted as the answer to an old press | only the first marker after a press counts |
| Insta-Kill could never fire | `GetNetworkOwner()` errors on the client | uses `isnetworkowner` (not run in game) |
| Learned timing survived a catalog fix | the old correction would be added to the new number | saved samples carry the catalog time they were measured against |
| Boss timer text | format string was wrong | `%dh%02dm` |

The script behind the pink-dot and dash bugs passed build and lint both times. Neither is caught without running it.

## Not tested

| What | Why | How to test it |
|---|---|---|
| Slayers of other breathings, or with other weapons | none were in this server | `tests/live_pvp_bench.lua` in another server |
| v3.0 at a normal ping | 310 to 460 ms during the whole session; the string guard is off below 200 ms | same benchmark on a faster connection |
| The predicted guard on its own | too few fights to tell its share from the other fixes | count `follow-up` presses followed by a spark in `exportForensicReport` |
| Speed limit outside Plains, or with a speed buff | measured in one place | `tests/live_rubberband.lua` there |
| Fights against real players | one player joined in by chance, not a proper test; starting one would involve other people | a duel with someone who agreed to it |
| Hits logged as `UNKNOWN_ANIM` | seen twice, no enemy animation was playing; may have been an unlinked R6 id | farm again and look for that cause |
| Other demons, bosses and skills | only NPC 1 / NPC 2 punches, their heavies and one roar were measured; other entries are still estimates | same fight, compare the `track` value in each HIT line with the catalog |
| Insta-Kill on a target this client simulates | none of the demons were | watch `isnetworkowner` on the target |
| Auto Boss / Raid | normal bosses need level 20 or more. The Raid Rings in Forest have no level requirement | run one raid ring |
| Other places (Hub, Temari, other worlds) | only Forest was connected | run the self-test there |

`missedAnswerable` 64 in the lab: 48 hits dodged instead of parried at 200 ms point blank, 12 projectiles blocked, and 4 where the second hit of a synthetic 80 ms three-hit chain lands at 30 fps.
