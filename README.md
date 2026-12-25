# Valley Road

An arcade driving game for Godot 4.5 (GDScript). A winding road runs beside a river through
deep valleys. Every 5 km the road crosses a bridge into a village (the checkpoint), and two
roads leave it: one easier, one harder. Traffic comes both ways. Biome and time of day change
from section to section. A world seed plus your route choices reproduce every road exactly.

Built on the NoiseTerrain addon (copied into `addons/noise_terrain`, with optional hooks listed
in `ADDON_CHANGES.md`). The design is in `plan.md`; progress, status and next steps for whoever
continues the work are in `HANDOFF.md`.

## Running

Open the folder in Godot 4.5 and press Play (main scene `main.tscn`). Pick a mode and a seed in
the menu. Every other option is on the **Game** node's `resSettings` (a `GameSettings` resource,
`valley_road/data/game_settings.tres`) in the Inspector:

| Option | What it does |
| --- | --- |
| `intVehicle` | The vehicle the menu starts on: CAR or MOTORBIKE |
| `fltBoostSpeed`, `fltBoostAccel`, `fltBoostSeconds`, `fltBoostRefill`, `fltBoostPerBonus` | Car boost: x1.2 top speed, x1.8 acceleration, 4 s from a full meter, 25 s to refill, +15 % per clean pass, near miss or threading |
| `fltBikeTopSpeed`, `fltBikeDamageScale`, `fltBikeWallCrashSpeed`, `resBikeScene`, `resRiderScene` | Motorbike: 78 m/s, x1.5 damage from traffic, barrier hits over 9 m/s throw you off, your own models |
| `intMode` | TIMED (traffic, score, damage) or FREE_DRIVE (no timer, no traffic) |
| `bolDriveOnLeft` | Drive on the left instead of the right (traffic, your lane, overtaking, signs) |
| `max_sections` | 0 = endless; N = a finish line at the Nth village |
| `world_seed`, `start_code` | Seed (0 = random) and an optional `SEED-K-PATH` section code to start from |
| `debug_overlay` | F4 panel with every generation value (on for now) |
| `barrier_damage` | Checkbox: hard barrier hits cause damage (scrapes never do) |
| `repair_mode`, `repair_rate` | Village repair bays: time cost (default), instant full, or partial |
| `road_height_min/max` | Road height above the river for the whole game (default 4-420 m) |
| `fltTopSpeed`, `fltReferenceTopSpeed` | Car top speed (64 m/s); the stage timer assumes 42 m/s, so a faster car makes the clock easier |
| `fltMaxGrade` | Steepest road grade (0.12 = 12 %) |
| `fltTwistyHillChance` | How likely twisty sections are to climb and dip as well (0-1, default 0.6) |
| `intStartDifficulty`, `intMaxDifficulty`, `fltDifficultyEffect` | Difficulty level (see below): start 0, max 20 |
| `intLampLights(Light)`, `fltLampEnergy`, `fltLampRange` | Street lamp lights at night: 8 on desktop, 3 on LIGHT |
| `fltRoadWidthScale` | Road width: lanes are 3.5 m x this (default 1.25 = 4.4 m lanes); shoulders scale too |
| `fltTierWidthScaleArray` | Extra width per tier (EASY, NORMAL, HARD), default 1.0 each |
| `fltFirstSectionWidthScale` | Extra width for the first stage only (default 1.1). Widths ease over 250 m after each fork |
| `section_overrides` | Pin values (height range, biome, tier, twisty/straight, time of day) for a section index, optionally one route ("LRR") |
| `fltBiomeChangeChance`, `resBiomesArray` | How often the biome changes at a village; your own biomes, added after the five built-in ones (or replacing one with `intReplaces` 0-4), up to 8 in all. Give a new biome neighbours (`intNeighboursArray`, indices: 0 green, 1 snow, 2 desert, 3 granite, 4 basalt, 5+ yours) so routes can change into it. |
| `traffic_density_scale`, `max_active_vehicles(_light)` | Traffic amount and caps |
| `score_tuning` | Points for passes and every risk bonus |
| damage values | `nudge_speed`, `k_rear`, `k_side`, `k_head_on`, `k_barrier` |

`nodWorldEnvironment` and `nodSun` on the Game node point at the scene's WorldEnvironment and
DirectionalLight3D. When set, day/night fully controls them; clear them to keep your own values.

## Controls

| Action | Keys | Gamepad |
| --- | --- | --- |
| Steer | A / D, Left / Right | Left stick |
| Accelerate | W, Up | A, right trigger |
| Brake / reverse | S, Down, Space | B, left trigger |
| Boost (car) | Shift | X |
| Camera (1st, 3rd close, medium, far) | C | Y |
| Back on the road | R | Back |
| Pause | Esc, P | Start |
| Generation progress / debug values | F3 / F4 | |

## Gameplay rules

- **Timer** (one per stage): each stage gets its reference time x 1.25 / 1.15 / 1.10 (easy /
  normal / hard, a little less at high difficulty). The reference time comes from how fast the
  road can actually be driven, so twisty sections get more time.
- **Out of time**: the engine cuts out and you coast (steering and brakes still work). Roll
  through the checkpoint before you stop and the run carries on; stop first and it is over.
- **Village**: two checkpoints. The first, at the village end of the bridge, pays 10 points per
  second left, resets the timer and **pauses** it. The second, at the far end of the village just
  before the fork, starts it again: a few seconds to the fork plus the shorter exit's stage time.
  Taking the longer (usually harder) exit adds the difference. The road is 25 % wider through the
  village.
- **Difficulty level** (shown as L on the HUD and as "lvl" on the fork sign): each stage changes
  it by the route you took into it: HARD +3 or +4, NORMAL +1, EASY -1, from 0 up to 20. It raises
  traffic (up to x1.8), fast-car share, centre-lane use and twist, trims passing zones, and
  shortens the stage time by up to 8 %.
- **Street lamps**: short runs of lamps beside the road and along each village. At night the
  nearest few (ahead of you first) light the road.
- **Overtakes**: clean = full points, nudge = half, collision = none. Points are multiplied by
  the tier (x1 / x1.5 / x2) and the combo (+0.1 per pass within 6 s, up to x2). A collision resets
  the combo. **Score never goes down.**
- **Risk bonuses**: near miss with an oncoming car (bigger for buses and tighter gaps), threading
  (back in your lane less than 2 s before an oncoming car), x1.5 for either in a shared centre lane,
  +50 % for an overtake started on a solid line, and a train bonus for 3+ passes in one move.
- **Damage** 0-100 ends the run at 100. Nudges under 3 m/s are free. Rear hits scale with speed
  and vehicle size, and head-on hits much more: a full-speed head-on with a bus is game over.
- **Repair bay** in every village: stop on the yellow pad; 20 damage per second while the clock
  keeps running.
- **Snow** sections have less grip and weaker brakes (traffic slows for bends too).
- **Passing lanes**: some long straights have a shared centre lane. Oncoming cars stuck behind a
  bus may pull into it without checking for you.
- Scores are saved per seed and overall (`user://scores.cfg`), keyed by mode and section limit.
  Runs started from a section code are saved as practice.

## Vehicles

- **Car**: Shift (or X on a gamepad) boosts while the blue meter lasts. It refills slowly, and faster when you
  pass cleanly, thread a gap or have a near miss.
- **Motorbike**: faster, narrower and quicker to brake, but it turns by leaning, so slow down for bends. It can
  leave the ground over crests. A hard hit on a barrier or any real collision with traffic throws you off: about 3 s
  later you are back on in your own lane, with the clock still running. It has no boost.
- Best scores are kept separately for each. `--bike` starts on the motorbike from the command line.

## Tools and tests (headless)

```
godot --headless --path . -s tools/tests/route_test.gd -- --count=200   # determinism, bends, forks
godot --headless --path . -s tools/tests/terrain_test.gd -- --count=20  # no tunnels at any LOD, walls
godot --headless --path . -s tools/tests/vehicle_test.gd                # car wheels and boost, motorbike, camera
godot --headless --path . -s tools/tests/damage_test.gd                 # damage tuning targets
godot --headless --path . -s tools/build_main.gd        # rebuild main.tscn + game_settings.tres
godot --headless --path . -s tools/build_kit.gd         # rebuild the placeholder kit scene
godot --headless --path . -s tools/make_placeholder_sounds.gd
tools/check_all.sh                                       # parse-check every script
tools/shots.sh NAME [game args]                          # screenshots (software Vulkan)
```

Game test switches (after `--`): `--autostart --seed=N --code=SEED-K-PATH --free --bot
--quit-after=S --shots --start-s=M --hold --overview=H:D --biome=N --tod=H --character=C
--camera=0..3 --light --load-timeout=S --left` (drive on the left) `--perf` (every 2 s: fps,
process and physics ms, per-part script ms per physics tick, draw calls, primitives, terrain cells,
chunks, traffic, lamps lit).

## Web

Use the Compatibility renderer (Project Settings, or `--rendering-method gl_compatibility`).
On web the LIGHT profile is chosen automatically: shorter road and detail distances, fewer
traffic nodes (16), and terrain/road built on the main thread if the page is not cross-origin
isolated (threads need SharedArrayBuffer). See `HANDOFF.md` for what has and has not been
checked.

## Your own meshes

See `valley_road/kit/KIT_README.md`.
