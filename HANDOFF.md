# Valley Road: handoff notes (13 Nov 2026, first build)

For whoever continues this project (person or AI). Read `plan.md` (the design, with all of the
owner's answers), then `README.md` (how to run and the rules). This file covers how the code is
put together, what has been checked, what is missing and what to do next.

## Owner preferences that apply everywhere

- Godot 4.5, GDScript only. Long-running processes and tools must show progress: stage, current
  task, counts or percentage, and console log lines (`GenerationProgress`, F3).
- The WorldEnvironment and sun are scene nodes the owner sets up. `Atmosphere` fully controls them
  only when the Game node's `world_environment` / `sun` are set.
- Options live in `GameSettings` (editor only for now; player option screens later).
- Desktop (Forward+) and web (Compatibility) from one project. If a feature is hard on web,
  ask the owner whether to drop it or mark it desktop-only.
- The owner will replace placeholder meshes through the kit scene (`KIT_README.md`).
- Variable naming: camelCase with type prefixes (str, int, flt, bol, vc3, vc2, dic, col, trn, nod,
  res, obj; arrays end in Array). Functions, signals, constants, dictionary keys and the NoiseTerrain
  addon keep their names. See `CODE_STYLE.md`. Keep the project warning-free
  (`tools/warnings_check.gd`).

## How it works (files)

| Area | Files | Notes |
| --- | --- | --- |
| Settings | `data/game_settings.gd`, `section_override.gd`, `score_tuning.gd`, `biome_def.gd`, `vr_biomes.gd` | Biome graph and tier tables are in `vr_biomes.gd`. |
| Route | `route/route_map.gd` | Seeded 2D noise map read at (lateral, k); `params(k, bits)` walks the path for biome chain, steepness drift, time of day. Codes `SEED-K-PATH`. |
| | `route/section_generator.gd` | Heading = exit turn + bounded noise (tanh-clamped to ±80°), held flat in passing zones/long straights, then a forward+backward turn-rate limiter for the minimum radius. Valley width, river offset (hugs a wall, crosses under, passes under the village bridge), cliff angles per side, road height with grade limit, shelf road above 15-30 m, three-lane zones, speed profile and reference time, sightlines, village layout, traffic plan, distance grid. |
| | `route/section_data.gd` | Arrays plus a 32 m grid of nearest river/road samples and exact node distances. `valley_query` is bilinear away from the river edge, exact near it. `road_query`, `project`, `frame`. |
| | `route/route_field.gd` | Immutable union of the loaded sections, swapped whole. |
| Terrain | `terrain/valley_modifier.gd`, `valley_terrain.gdshader`, `game/vr_terrain.gd` | Carve (river bed, cliff profile with ledges, gullies, roughness, biome terraces), village terraces, the road clamp (step-aware), moisture/trees/biome weights. Per-cell `Ctx` caches queries. |
| Road | `road/road_builder.gd`, `road.gdshader`, `village_builder.gd` | Chunks of 120 m built on worker threads: deck with banking, markings (solid/dashed from sightlines, three-lane lines, snow tracks), jersey barriers, collision walls 4 m high, piers where the ground is low. Villages: gate, buildings, repair pad + garage, lamps, fork sign, terrace collision and walls, gore barrier between exits. |
| World | `world/world_streamer.gd` | Loads the start path, generates both exits (worker thread), commit at 150 m into an exit, drops the parent and the exit not taken, plans road chunks by route distance, invalidates terrain for new sections, feeds `detail_focus`. All content under `WorldRoot`, which moves with the floating origin. |
| Car | `car/ball_car.gd`, `camera_rig.gd` | Frictionless sphere with script-owned yaw; grip, braking, reverse. Reports vehicle and barrier contacts. Cameras: 1st, 3rd close/medium/far, terrain spring by height sampling. |
| Traffic | `traffic/traffic_schedule.gd`, `traffic_manager.gd` | Seeded plan per section; IDM following; vehicles move between sections; centre-lane use by oncoming cars; pass / near-miss / threading detection. Nodes pooled, only near the player. |
| Game | `game/vr_game.gd` | Menu, loading, timer, checkpoints, commit time bonus, collision response and damage (`vr_damage.gd`), scoring, repair, respawn, wrong way, HUD (`hud.gd`), F4 debug (`_debug_text`), results and scores (`scores.gd`), test autopilot (`_bot_drive`). |
| Look/sound | `world/atmosphere.gd`, `audio/*` | Time-of-day keys; biome fog/water tint; headlights at night. Placeholder sounds synthesised (`VRSounds`) and written by a tool. |

## What has been checked (Godot 4.5.1, this sandbox: 2 CPU cores, software rendering)

- `route_test` (40 seeds, paths to depth 3): deterministic, chained = standalone, bend radius,
  heading bound, +Z progress, length 5 km ±1 %, clearance range, left exit on the left. Reference
  time median 135 s (119-165 s).
- `terrain_test` (6 seeds x parent + both exits): ground below the deck at every LOD step
  including grid interpolation (worst -0.04 m vs a 0.25 m margin); walls high 400 m out.
- `damage_test`: every tuning target within 15 %.
- NoiseTerrain's own `stream_test` still passes with the changed addon.
- Headless and rendered runs with the autopilot (`--bot`): loading, driving, a checkpoint,
  committing to an exit, a clean pass, a near miss, a head-on collision with damage, results.
- Screenshots (Forward+, lavapipe): road on piers over the river, raised curving viaduct, solid
  and dashed centre lines, fork preview, HUD, F4 panel, village from above.

## Not checked yet

- Real GPU frame rates, and the owner's machine. **Cell build cost is the main risk**: about
  100 ms per finest cell here in GDScript (NoiseTerrain alone: about 10 ms), so the first load
  takes long on 2 cores. On a many-core CPU (cores - 2 build threads) it should be far quicker.
- Compatibility renderer and a browser build (CUSTOM0 vertex attributes in Compatibility).
- Long runs across many sections with traffic, at real speed with a human driver.
- Visual check of every biome, night, snow road markings, the three-lane stretches.

## Known issues / rough edges

- Loading waits for every queued terrain cell (or the timeout); could start once cells near the
  car are in.
- Debug panel (F4) is large and overlaps the fork text on small screens.
- Fork: the two exit decks overlap for the first metres past the fork (slight z-fighting).
- Traffic despawns when it reaches a section that is not on your route; vehicles never overtake
  except on three-lane stretches.
- No overhanging rock (needs kit `CliffDecor_*` meshes); no per-biome tree meshes yet.
- Far terrain keeps the biome colours it was built with when the "default" biome changes.
- The camera spring samples the exact height; coarse distant cells can differ slightly.

## Fixed after the first build

- The barrier scrape sound was a looping file played on one-shot players, so it never stopped and
  piled up with every hit. Scraping is now one looping player whose level fades out after contact,
  and one-shot playback always uses a non-looping copy of the sound.
- All GDScript warnings (shadowed names, integer division, unused parameters).

## Second round of fixes (14 Nov)

- **Road bumps**: the road height had sharp corners where the grade limit kicked in, banking
  jumped with each curvature step, and the ball car caught on the seams between 120 m road
  collision meshes. Height and banking are now smoothed (moving averages over about 60 m / 50 m),
  and the car rides on the road surface directly (`BallCar.objGroundQuery` ->
  `VRGame._ground_at`): road decks are on collision layer 2, which the car ignores; barriers,
  village ground and traffic stay on layer 1. Test metric: vertical jolts over 15 m/s^2 while on
  the road (printed at the end of a run; 0-1 per 5 km in autopilot runs, the 1 being a barrier
  brush).
- **Hills**: `BallCar.fltSlopePull` (1.2) adds gravity along the road: slower uphill, faster
  downhill (top speed may go 10 % over downhill).
- **First load**: cells with a grid step over 30 m (detail levels 0-1, far under the fog) use a
  cheap path (grid distance only, no road/village checks, no small roughness); loading waits only
  for ground within 700 m and road chunks within 300 m; build threads = cores - 1. In this
  2-core sandbox: about 30 s (before: over 90 s, timed out).
- **Variable names** converted (see `CODE_STYLE.md`).

## Third round of fixes (14 Nov)

- **Adding a biome crashed** (the Inspector list replaced all built-ins). Now `VRBiomes.build_list`
  appends added biomes (or replaces by `intReplaces`), up to 8; biome links are per biome
  (`intNeighboursArray`, both ways); weights go in CUSTOM0 + CUSTOM1; the shader's wall style comes
  from each biome's `intProfile`. `tools/tests/biome_test.gd`.
- **Drive side**: `GameSettings.bolDriveOnLeft` (traffic lanes, your lane, overtake/oncoming
  detection, sign side).
- **Exit not taken vanished at the fork**: its road chunks were freed as soon as you entered the
  other exit. It now stays built out to the normal build distance (counted back through the fork),
  and its section is kept until you are that far down your own exit.
- **Timer resets per stage** at each checkpoint (see README).
- **Less terrain work**: `detail_limit` hook caps detail by distance from the valleys (full within
  400 m, 1 km cells to 1.2 km, 4 km cells beyond); `lod_distance` 1.3; trees only in cells up to
  512 m; forced corridor detail 1.2 km ahead. Same start point in this sandbox: 258 -> 165 cells,
  first load 26.0 s -> 16.8 s (one build thread). The log prints cells wanted per detail level.
- Several misleading generated variable names fixed (e.g. `fltGround` that held gully noise).

## Fourth round of fixes (14 Nov)

- **F4 did not hide the debug panel** (it only stopped updating, leaving stale text). Fixed with
  `VRHud.set_debug_visible()`.
- **Right exit kept respawning**: at the fork the streamer picked whichever exit was nearest at
  that instant (both start at the same point), and never switched, so driving down the other exit
  counted as off-road. Until you commit (150 m in), it now switches to the exit you are actually on,
  and off-road only counts when you are far from every loaded road. The autopilot (`--bot=0/1`) now
  aims for its own exit, so it reproduces this; both exits pass.
- **Gap at the split**: inner barriers and the gore block now start where the two decks stop
  overlapping (was 1.5 m apart, leaving a triangle of water).
- **Road width settings** (see README). `SectionData.fltLaneWidthArray`; the road shader reads the
  lane width from UV2.y; traffic lanes, your lane, village layout and gate follow it.

## Fifth round (14 Nov)

- Traffic now follows the road surface: pitch from the deck heights 2 m behind/ahead, roll and a
  banked lateral offset (`TrafficManager._place`).
- Traffic speeds change on hills: target speed x (1 - grade x hill), hill = 1.0 / 1.6 / 2.6 for small
  car / medium / bus (`TrafficSchedule.TYPES`), clamped 0.6..1.08. On 7 %: -7 % / -11 % / -18 % uphill.
- Origin shifts print a `[game] floating origin shift ...` line (offset, new origin, car world/scene
  position, section, counts) alongside NoiseTerrain's own line.

## Sixth round (14 Nov)

- **FPS drop report** (stage 3, after an origin shift, recovered at the checkpoint): not reproduced
  here. Found and fixed one growth: finished vehicles were never removed and every vehicle scanned
  the whole list twice per tick (`TrafficManager`: pruned every second; per-section lists sorted by
  s, `_index_neighbours()`, scan only 300 m ahead). `--perf` now breaks script time down per part
  (game, streamer, ground, traffic: about 0.6 ms per tick in total) and adds render counters. Draw
  calls and primitives were the same before and after a shift in a software-rendered run. If it
  happens again, the `--perf` lines around it are the thing to look at.
- **Out of time**: engine cut (`BallCar.bolEngineCut`), coast; stopped for 1.5 s = run over; any
  checkpoint gate clears it.
- **Village timer**: entry gate (`gate_s`) pays, resets and pauses; exit gate (`exit_gate_s` =
  fork - 40 m, a second `CheckpointGate`) restarts it. Leaving the village section any other way
  also restarts it. HUD shows "VILLAGE m:ss" / "OUT OF TIME - COAST!".
- **Difficulty level**: `RouteMap.params` `level`, `level_delta`, `tier_values`
  (`VRBiomes.tier_values(tier, level / max)`), copied to `SectionData.intLevel` / `dicTierValues`;
  every user of `VRBiomes.TIERS[...]` now reads `dicTierValues`.
- **Sun**: hour moves linearly over the whole stage (parent's hour at s = 0 to this section's at the
  end); the atmosphere follows it with a 2 s smoothing, and the moon position blends in with
  night instead of jumping.
- **Street lamps**: `LampManager` (pool of SpotLight3Ds moved onto the nearest `vr_lamps` nodes;
  meta `aim` points at the road). Roadside lamps come from `WorldStreamer._sign_list` (runs of 3-6
  every 450-1300 m, seeded).
- **Village width**: lanes x1.25 from 150 m before the bridge (`SectionGenerator.VILLAGE_WIDEN`);
  exits start from that width and ease back.
- **Defaults**: top speed 64, height max 420, grade 0.12. Twisty sections get `hilliness`
  (chance (1 - character) x `fltTwistyHillChance`): raised amount at least 0.45-0.85 and height
  changes up to 2.5x as often. Timer reference speed kept at 42 m/s (`fltReferenceTopSpeed`).
- The test bot never overtakes, so behind buses it runs out of time; that's the bot, not a timing
  check.

## NoisyTerrain update (25 Dec)

- **Terrain addon replaced** by the current one from NoisyTerrain, with Valley Road's hooks put back
  (`ADDON_CHANGES.md`). New here: edges stitched to coarser neighbours, cells built ahead of the camera first,
  cells kept for when you turn back, fewer builders when frames come late (`target_fps`), distant trees as
  impostors kept on disk, shade on the ground under trees, and the Compatibility tree colour fix.
- **Biome weights** moved from CUSTOM0/CUSTOM1 to CUSTOM3, packed two to a number
  (`ValleyModifier.pack_weights()`), because the addon now uses the others.
- **Valley lookups are cheaper**: `RouteField.valley()` returns a `ValleyPoint` instead of filling a dictionary, and
  each cell leaves out roads and villages that are nowhere near it (`Ctx.limit_to()`). Heights are the same as
  before to 0.1 mm (41 cells at every detail level compared).
- **Cell build time**, one thread in this sandbox, before / after: levels 0-2 67-107 / 41-58 ms,
  level 3 146 / 100, level 4 121 / 94, level 5 130 / 108. Timings vary by 10-20 % between runs.
- **Builders**: `max_jobs` is processor count - 2, at most 8. Cells are now built at high priority, so the road
  and section jobs are too; at low priority they could wait behind the cells.
- Checked on Godot 4.8, headless and with software rendering. Not checked: a real graphics card.

## Motorbike and car extras (25 Dec)

- **Motorbike**: `BikeCar` extends `BallCar`, so the game uses either the same way (`VRGame._make_vehicle()`).
  VehicleControllers' `MotorbikeController` and `MotorbikeModel` (commit `e8a35d3`) are in
  `valley_road/car/motorbike/` unchanged; copy newer ones over them. Each physics tick `BikeCar` lets the
  controller ride from where the body is, then turns that movement into the body's speed, so barriers and traffic
  contacts still come from the physics body.
- **Falls**: `VRGame` decides damage as for the car (x `fltBikeDamageScale`); `BikeCar.hit_vehicle()` turns a real
  collision into a fall; barriers are judged by the controller. `_bike_restart()` picks a clear spot in your lane.
- **Car**: `CarEffects` rolls and steers every node named "...wheel..." and makes tyre smoke, after
  `CarController`. Boost is in `BallCar`.
- **Fixed on the way**: the chase camera ran ahead of the car by one frame's travel (unnoticeable at 60 fps, metres
  and jittery at 10 fps, so probably the "jumpy car" in the FPS drop report); road height stepped by up to 1 cm at
  segment joins off the centre line on sloping bends; lamp lights favoured lamps to the north instead of those ahead.
- The test bot drives the bike into the outside barrier in some bends; that is the bot's car steering.
- Not checked: how the bike and boost feel to play, and their balance against the timer and traffic.

## Far trees (29 Dec)

Three impostor fixes from NoisyTerrain, without the rest of what is new there. Trees are baked once more at the next start.

- **No dark rims on small, far trees.** `Image.generate_mipmaps()` averages sRGB values, which darkens every spot where leaves meet gaps.
  The baker's `_add_mipmaps()` draws the smaller copies with `impostor/impostor_mips.gdshader`, which averages light.
- **Right light on far trees in Compatibility (web).** Their normals were read as sRGB. `imp_light()` turns each reading into light
  (`shaders/colour.gdshaderinc`).
- **Far trees lit from the right side.** In `fragment()` a MultiMesh's `MODEL_MATRIX` leaves out each tree's own turn, so the tree's axes
  now come from `vertex()`.

Checked on Godot 4.8 with software rendering, Forward+ and Compatibility, against the real tree model. Not checked: a real graphics card,
a web export.

## Next steps (suggested order)


1. Run on the owner's machine; tune cell cost if needed (move `valley_modifier` hot path to C# or
   a GDExtension, or cache heights per cell corner; lower `tree_grid`).
2. Play-tune: car feel, damage numbers, bonus values, traffic density, fog/time-of-day colours.
3. Web build test (Compatibility, LIGHT profile, threads on/off) and fill in plan section 15.
4. Per-biome trees, cliff decor meshes, owner's kit meshes.
5. Player option screens reading/writing `GameSettings`.
