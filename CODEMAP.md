# Code map

Where things are and what they connect to. For running, options and game rules see `README.md`; for status and history see `HANDOFF.md`; for the design see `plan.md`; for naming see `CODE_STYLE.md`.

## How it fits together

1. `main.tscn` has a WorldEnvironment, a Sun and the **Game** node (`vr_game.gd`), which creates everything else in code when a run starts.
2. `RouteMap` turns seed + fork choices into a parameter dictionary per section. `SectionGenerator` turns that into a `SectionData` (road, river, village, traffic plan), which is never changed afterwards.
3. `WorldStreamer` loads sections ahead (both exits of each fork), bundles them into a read-only `RouteField`, and builds the road chunks and villages.
4. `ValleyModifier` reads the `RouteField` on worker threads to carve valleys into the NoiseTerrain addon's mountains. **The road comes first; the terrain is shaped to fit it.**
5. The car, traffic and scoring work in road coordinates: `s` (metres along a section) and `lat` (metres right of centre).

World and scene positions differ, because NoiseTerrain moves the origin as you drive. Convert with `WorldStreamer.to_scene()` / `to_world()`. Road, villages and traffic sit under `WorldRoot`, in world coordinates.

## Scripts (`valley_road/`)

**game/**
- `vr_game.gd` (`VRGame`): the controller. Menu, loading, timer, checkpoints, damage and scoring responses, repair, respawn, results, F4 text, command-line switches, `--perf`, test bot.
- `hud.gd` (`VRHud`): on-screen display; `VRGame` sends it a dictionary each tick.
- `generation_progress.gd` (`GenerationProgress`): loading screen, F3 overlay, `[gen]` console lines.
- `vr_terrain.gd` (`VRTerrain`): sets up NoiseTerrain for this game (mountain shape, detail levels, threads, shader).
- `vr_damage.gd` (`VRDamage`): damage formulas. `scores.gd` (`VRScores`): best scores in `user://scores.cfg`.

**route/** (no nodes, safe on worker threads)
- `route_map.gd` (`RouteMap`): section parameters and `SEED-K-PATH` codes: tier, difficulty level, biome chain, time of day, twistiness, hills, lane width, overrides.
- `section_generator.gd` (`SectionGenerator`): builds the road line, valley, river, heights, banking, passing zones, reference time and village layout; calls `TrafficSchedule`.
- `section_data.gd` (`SectionData`): the result, with lookups `frame()`, `project()`, `road_query()`, `valley_query()`.
- `route_field.gd` (`RouteField`): all loaded sections as one object; replaced whole, never edited.
- `vr_hash.gd` (`VRHash`): seeded hashing used for every random choice that must repeat.

**world/**
- `world_streamer.gd` (`WorldStreamer`): loads and drops sections, tracks the player's `s`/`lat` and chosen exit, queues road chunks, places signs and roadside lamps, sets terrain detail limits.
- `atmosphere.gd` (`Atmosphere`): sun, moon, fog, sky, water tint; sends biome colours to the terrain shader.
- `lamp_manager.gd` (`LampManager`): moves a few spotlights to the nearest nodes in group `vr_lamps` at night.

**terrain/**
- `valley_modifier.gd` (`ValleyModifier`): extends the addon's `NoiseTerrainModifier`. Valley carving, ground kept below the road, tree mask, biome weights (packed for the shader). The costliest code when terrain is built.
- `valley_terrain.gdshader`: ground shader; biome weights in CUSTOM3, colours from the `biome_table` texture. Repeats the edge code of the addon's `terrain.gdshader`; keep the two in step.

**road/**
- `road_builder.gd` (`RoadBuilder`): 120 m chunks. `build()` runs on a thread, `make_node()` on the main thread. Deck on collision layer 2, barriers on layer 1.
- `village_builder.gd` (`VillageBuilder`): both gates, houses, repair bay, lamps, fork sign, and the barrier between exits.
- `road.gdshader`: asphalt and lane markings; lane width from UV2.y.

**car/**
- `ball_car.gd` (`BallCar`): driving physics and boost. Gets road height from `VRGame._ground_at`, not from collision; reports hits by signal and `VRGame` decides the result.
- `bike_car.gd` (`BikeCar`, extends `BallCar`): the motorbike as the game's vehicle. Runs the controller below and gives it road height, walls, falls and restarts.
- `motorbike/motorbike_controller.gd`, `motorbike_model.gd`: unchanged copies from [VehicleControllers](https://github.com/JyveAFK/VehicleControllers). Fix them there, then copy them over.
- `car_effects.gd` (`CarEffects`): rolling and steering wheels and tyre smoke for the car.
- `camera_rig.gd` (`CameraRig`): the four cameras; avoids terrain by sampling its height.

**traffic/**
- `traffic_schedule.gd` (`TrafficSchedule`): vehicle types and each section's seeded vehicle list.
- `traffic_manager.gd` (`TrafficManager`): drives them; signals overtakes, near misses, threading and horns to `VRGame`.

**data/**
- `game_settings.gd` / `.tres` (`GameSettings`): every option. `score_tuning.gd` / `.tres` (`ScoreTuning`): points.
- `vr_biomes.gd` (`VRBiomes`): built-in biomes, which biome leads to which, the EASY/NORMAL/HARD table and its difficulty scaling. `biome_def.gd` (`BiomeDef`): one biome.
- `section_override.gd` (`SectionOverride`): pins values for one section.

**kit/** `vr_kit.gd` (`VRKit`) gets models by node name from `valley_kit.tscn`, with built-in fallbacks. See `KIT_README.md`.

**audio/** `audio_director.gd` (`AudioDirector`) plays sounds; `vr_sounds.gd` (`VRSounds`) loads `sounds/*.wav` or makes placeholders.

## Addon and tools

- `addons/noise_terrain/`: the addon from [NoisyTerrain](https://github.com/JyveAFK/NoisyTerrain), whose own `CODEMAP.md` covers it, plus small optional hooks. `ADDON_CHANGES.md` lists them and how to take a newer version. Keep game code out of it. `noise_terrain.gd` streams cells, `noise_terrain_settings.gd` works out heights, `noise_terrain_modifier.gd` is the hook, `noise_terrain_sky.gd` does clouds, `impostor/` distant trees.
- `tools/tests/`: `route_test`, `terrain_test` (ground never above the road), `damage_test`, `biome_test`, `vehicle_test`.
- `tools/check_all.sh` (parse check), `warnings_check.gd`, `shots.sh` (screenshots). The `.sh` files expect Godot at `~/bin/godot`.
- `tools/build_main.gd`, `build_kit.gd`, `make_placeholder_sounds.gd`: regenerate `main.tscn` and the settings files, the kit scene, and the sounds. **They overwrite your edits to those files.**

## Where to start for common jobs

| Job | Start in |
| --- | --- |
| Change a default or add an option | `data/game_settings.gd` |
| Car handling, boost | `car/ball_car.gd` |
| Motorbike handling | exports of `car/motorbike/motorbike_controller.gd`, set in `car/bike_car.gd` |
| Choosing or adding a vehicle | `_make_vehicle()` in `game/vr_game.gd` |
| Road shape, hills, village layout | `route/section_generator.gd`, then run `route_test` and `terrain_test` |
| What each fork offers, difficulty | `route/route_map.gd`, `data/vr_biomes.gd` |
| Timer, checkpoints, repair, scoring | `game/vr_game.gd`; points in `data/score_tuning.gd` |
| Traffic behaviour / amount | `traffic/traffic_manager.gd` / `traffic_schedule.gd` |
| Valley walls and ground | `terrain/valley_modifier.gd`, then run `terrain_test` |
| Terrain load time or cell count | `game/vr_terrain.gd`, detail limits in `world/world_streamer.gd`, `terrain/valley_modifier.gd` |
| Slow frames | run with `--perf` (printed by `game/vr_game.gd`) |
| Biomes | `data/vr_biomes.gd`, `terrain/valley_terrain.gdshader`, then run `biome_test` |
| Day/night, lamps | `world/atmosphere.gd`, `world/lamp_manager.gd` |
| Swap in your own models | `kit/KIT_README.md` |
