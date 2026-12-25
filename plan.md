# Valley Road: implementation plan (v2)

A Godot 4 (GDScript) arcade driving game. A winding two-lane road runs beside a river through deep valleys. Every ~2 minutes at full speed (5 km) the road crosses a bridge into a village at a river confluence. That is the checkpoint. Two roads leave the village, one easier and one harder, and the player picks one. Traffic comes both ways, so overtaking means waiting for a stretch you can see down. Biome and time of day change from section to section. Everything is reproducible from a seed plus the route choices.

Build target: Godot 4.5.x, GDScript. It must run in **Forward+ (desktop) and Compatibility (web)** from the same project, using the same AUTO / FULL / LIGHT profile approach as NoiseTerrain. Features that are hard on the web are listed in section 15. Ask the owner before cutting anything not listed there.

All design questions are answered (section 16). Every number in this plan is a starting value for playtesting. Put it in a resource or setting, not a constant.

---

## 0. Before you start

1. Read `NoiseTerrain/README.md` and `NoiseTerrain/HANDOFF.md` from the owner's `nz.zip`. This game reuses its terrain addon. Facts from it that this plan relies on:
   - `NoiseTerrainSettings.height(x, z)` gives the world height. It is pure and thread-safe after `prepare()`. `_noise_height` holds the biome/detail/ridge/lake/dune layers.
   - `NoiseTerrain._build(key)` runs on WorkerThreadPool threads. It samples heights on an `(n+3)²` grid, and the vertex colour holds `r = moisture`, `g = forest`. Trees use `forest_cover(...)` and `settings.height`.
   - Cells: `Vector3i(lod, x, z)`, `cell_size` 4096 m, `max_lod` 5, `cell_resolution` 48. `_select` / `_visit` choose cells by distance. An old cell stays visible until its replacements are built.
   - Floating origin: emits `origin_shifted(offset)`. Use `get_height(scene_x, scene_z)` and `to_world()`. There is also a `progress(done, total)` signal.
   - Profiles: `profile` AUTO/FULL/LIGHT, `use_threads` with `main_thread_budget_ms` fallback. The water shader has a `CURRENT_RENDERER` branch.
   - Lessons from that project that apply here: **any hard `if` on a height makes a cliff, so always fade**. Edit `tools/build_*.gd` scripts rather than `.tscn` files where the project does that. Use `--fixed-fps 60` for timing tests. The WorldEnvironment is a scene node the owner sets up.
   - There is no collision. That's fine, because the player never touches terrain (barriers hold).
2. Create a new project `ValleyRoad/` and copy `addons/noise_terrain/` into it. Keep every change to the addon **optional and backward compatible**, so the addon's own demo and `tools/stream_test.gd` still pass unchanged. List the addon changes in `ValleyRoad/ADDON_CHANGES.md`.
3. **Progress reporting is required** for every long-running process or tool (section 12).

---

## 1. Look (from the reference photos)

| Reference | Build rule |
|---|---|
| Opaque milky-green river filling the valley floor | One water plane at `water_y`. The valley floor is below it. Water colour depends on the biome. |
| Road a few metres above the water on piers, hugging a wall or out in mid-river | Lateral road offset from the river centre is a noise channel (section 4) |
| Road high on the wall in places | Road height above water is a channel bounded by game- and section-level min/max values (section 4.6) |
| Touches the cliff, never tunnels | Terrain is clamped under the road corridor at every LOD (section 5.3). A heightmap gives open sky above that. |
| Sheer rock walls, haze fading the distance | Steep valley profile, plus fog tuned to hide the generation horizon |
| Yellow centre line, white edges, concrete barriers, warning signs | Default road material and kit placeholders. **The centre line is dashed where overtaking is visible and solid where it isn't** (section 6). |

Overhanging rock (photo 1) can't come from a heightmap. Leave a `CliffDecor` hook in the kit for meshes later. Not in v1.

---

## 2. Core decisions

1. **The route comes first and the terrain second.** Road and river centrelines are generated, then carved into the NoiseTerrain heightfield as a function of distance. "No tunnels" and "river alongside" therefore hold by construction.
2. **A section is a pure function of `(world_seed, path)`**, where `path` is the list of fork choices made so far. No global RNG, no frame timing, and no dependence on thread order.
3. **World placement is deterministic.** Section `k`'s transform is the chain of `end_transform`s of the sections before it on that path. Starting from a section code generates the route data of all earlier sections on the path (milliseconds each) to place it. Mountains therefore use NoiseTerrain's normal **world-space** noise, and a given section looks identical however you reach it.
4. **Section shape:** the start heading is the fork exit angle (0 for the first section), the end heading is world +Z, and heading stays within ±75° of +Z throughout. Paths always make net progress in +Z and cannot loop back into loaded sections.
5. **Placeholder meshes come from a kit scene with named nodes** (section 9), so the owner can swap in real meshes without code changes.

---

## 3. Project layout

```
ValleyRoad/
  addons/noise_terrain/             # copied, plus hooks (section 5.1)
  valley_road/
    data/
      game_settings.gd              # Resource: global tunables + min/max road height etc.
      section_settings.gd           # Resource: per-section tunables (all overridable)
      difficulty_tier.gd            # Resource: EASY/NORMAL/HARD multipliers
      biome_def.gd                  # Resource: palette, cliff profile, water, trees, fog
      time_of_day_preset.gd         # Resource: sun, sky, fog, ambient values
      section_overrides.gd          # Resource: index/path -> SectionSettings overrides
      biomes/*.tres  time_of_day/*.tres  tiers/*.tres
    route/
      route_map.gd                  # world seed + 2D noise/gradient map -> section params & seed
      section_generator.gd          # (seed, params, start frame) -> SectionData. Pure.
      section_data.gd
      route_field.gd                # binned samples: valley/road distance, biome weights
      speed_profile.gd              # curvature-limited reference speed, reference time, sightlines
    terrain/
      valley_modifier.gd            # implements NoiseTerrainModifier (section 5)
    road/
      road_builder.gd               # deck, markings, collision, piers, barriers, signs
      village_builder.gd            # bridge, gate, buildings, fork signage
    traffic/
      traffic_schedule.gd           # seeded vehicle list per section (pure)
      traffic_manager.gd            # active window, IDM following, pooling
      traffic_vehicle.gd            # AnimatableBody3D following a lane
      vehicle_type.gd + types/*.tres  # small fast car, medium car, slow bus
    car/
      ball_car.gd
      camera_rig.gd                 # 1st, 3rd close, 3rd medium, 3rd far + terrain spring
    world/
      world_streamer.gd             # sections, branches, road chunks, invalidation, origin shifts
      atmosphere.gd                 # time of day + biome fog/water blending
    game/
      game_state.gd                 # modes, timer, checkpoints, score, codes, restart
      hud.tscn/.gd   start_menu.tscn/.gd   results.tscn/.gd
      generation_progress.gd
      repair_shop.gd                # village repair bay (section 10a)
      scores.gd                     # best per seed + overall (section 13a)
    audio/
      audio_director.gd             # engine, tyres, horns, impacts, UI blips
      sounds/                       # generated placeholder .wav files (section 13b)
    debug/
      param_overlay.gd              # F4: exact section/exit parameters (section 13c)
    kit/
      valley_kit.tscn + KIT_README.md
    debug/
      route_viewer_2d.tscn          # top-down: route tree, forks, biomes, passing zones
    tools/
      build_main.gd                 # builds main.tscn (owner keeps WorldEnvironment/Sun nodes)
      make_placeholder_sounds.gd    # writes sounds/*.wav, with progress output
      tests/*.gd                    # headless tests (section 14)
  main.tscn                         # WorldEnvironment + DirectionalLight3D are owner-edited nodes
```

---

## 4. Route generation

### 4.1 Paths, seeds and the route map

- `world_seed: int`. `path`: bits, one per fork taken (0 = left exit, 1 = right exit). Section `k` on a path has `k` bits.
- `RouteMap` is the "noise/gradient map". It is a set of `FastNoiseLite` channels seeded from `world_seed` and sampled on a 2D grid at `(lateral, k)`. Here `lateral = Σ(path bit ? +1 : -1)`, a random walk across the map, so sibling branches read different cells and the map is a literal 2D map of the route network. Each channel goes through a `Curve`/`Gradient` to give:
  - `character`: **twisty ↔ straight** (section 4.3a). Together with the tier this sets `twistiness`;
  - `valley_width`, `cliffiness`, `raised_amount` (how often and how high the road climbs), `river_side_bias`;
  - `biome`: chosen by the biome chain (section 5.6), **one biome per section**;
  - `time_of_day` (constrained so neighbouring sections differ by at most `max_tod_step`, default 4 h);
  - `difficulty_bias`.
- `section_seed = hash32(world_seed, k, path_bits, GENERATOR_VERSION)`, using a fixed integer hash (e.g. murmur3 finaliser) written in GDScript. Do not use `hash()` on Variants: its output isn't guaranteed stable across Godot versions.
- **Difficulty at forks:** both exits get a difficulty from the map, then the pair is sorted so one is always at least one tier harder (EASY/NORMAL/HARD). The tier multiplies twistiness, traffic density and fast-car share, cuts down passing zones, shortens sightlines, and raises the score multiplier.
- **Section code** (HUD, results, start menu): `SEED-K-PATH`, with `PATH` as base-32 of the choice bits, e.g. `48213-7-B4`. Starting from a code reproduces that exact section, placed at its true world position. A mismatched `GENERATOR_VERSION` is rejected with a message instead of quietly giving a different road.
- `SectionOverrides` resource: the owner can pin settings per `k` (any path) or per `k + path`, e.g. "section 3 always climbs to 180 m". Overrides apply after the map values and before generation.

### 4.2 Section length and timing

- `section_length` = **5000 m** (game setting). `top_speed` = 42 m/s (≈150 km/h), so a perfect drive takes ~2 min.
- The time limit is not a fixed 120 s. `speed_profile.gd` computes a **reference time** from the route: `v(s) = min(top_speed, sqrt(a_lat · R(s)))`, then forward and backward passes with `accel`/`brake` limits. The time bonus at each gate = `reference_time × tier.time_factor` (EASY 1.25, NORMAL 1.15, HARD 1.10). Twistier routes give fair time automatically.

### 4.3 Centreline (`ds` = 4 m, about 1250 samples)

1. **Heading** `θ(s) = blend(θ_start → noise → 0)`. Noise part: `θ_max · A(s) · n_h(s)`, `θ_max` = 75°, `n_h` two-octave 1D noise, frequency scaled by `twistiness × tier`. `A(s)` eases in after `exit_len` (300 m) and out before `village_len`. `θ_start` = ±30° for fork exits.
2. **Integrate** `x += sin θ·ds`, `z += cos θ·ds` in the section's local frame, then transform by the start frame.
3. **Passing zones:** pick `n_pass` stretches (by tier: EASY 4, NORMAL 3, HARD 1–2), 350–600 m long, where `n_h` is forced flat. These guarantee real overtaking chances.
4. **Validate**, retrying with `seed + attempt` up to 8 times, then lowering the frequency:
   - turn radius ≥ `min_radius` (60 m);
   - no near-straight run longer than `max_sightline` (550 m) except passing zones and long straights (4.3a). Bends hide the generation horizon. Long straights get road chunks built further ahead instead (section 6);
   - samples more than 300 m apart along the route are at least `2·w_max + ridge_min` apart in space, so bends never merge;
   - **fork stubs:** for the first 1500 m the two sibling exits stay on their own side (left exit x < parent x, right exit x > parent x) and at least `2·w_max + ridge_min` apart.

### 4.3a Twisty and straight sections

The map's `character` channel runs from 0 (twisty) to 1 (straight). Tiers shift it toward twisty.

| | Twisty (0) | Mixed (0.5) | Straight (1) |
|---|---|---|---|
| heading noise frequency | high, two tight octaves | medium | low, long sweeps |
| `θ_max` | 75° | 60° | 35° |
| `min_radius` | 45 m | 60 m | 150 m |
| long straights (800–1800 m) | none | 0–1 | 1–3 |
| reference time (5 km) | ~150–170 s | ~130 s | ~120–125 s |

Twisty sections need careful driving and give more time, because the time bonus comes from the reference time (4.2).

**Passing-lane straights:** a long straight of at least `passing_lane_min_len` (900 m) **may** widen to three lanes with a shared centre overtaking lane, which traffic in both directions can use (8.5). Chance per long straight `passing_lane_chance` (0.6), seeded. Layout: a 120 m taper out, the three-lane stretch, a 120 m taper back. The taper back must end at least 150 m before the next bend. Stored in SectionData as `lane_layout` ranges.

### 4.4 River and valley

- Valley half-width `w(s)` is noise in [`w_min` 35, `w_max` 110] m × `valley_width`. Straight sections add 15 m so the extra lane fits.
- **The two walls are separate.** `cliff_angle_left(s)` and `cliff_angle_right(s)` each come from the biome's range, plus a seeded `asymmetry` value. This gives "steep granite cliff on one side, grassy slope on the other". The side can swap slowly along the section.
- River offset `o(s)` is the signed lateral distance road→river, slow noise biased to the limits with `river_side_bias`. Near ±(w − touch) the road hugs one wall, near 0 it runs mid-river on piers, and a sign change means the road crosses the river.
- **Village / confluence** (last `village_len` = 600 m): the valley widens into a basin, `w` → `village_w` (300 m). The river runs under the **bridge**, which carries the road from the incoming side onto a raised village terrace. Upstream of the village, the river splits into the two exit valleys, so the confluence explains the fork. Each exit section starts with its own `o(s)` sign, so the river can end up on the other side of the road.

### 4.5 Fork geometry

```
            exit L (section k+1, path+0)     exit R (section k+1, path+1)
                     \                         /
                      \______ village ________/   <- fork at village far edge
                              |  checkpoint gate (village end of bridge)
                           [bridge over river]
                              |
                          section k
```

- Fork point = section end, at `s = L`. Both exits start at the same point and heading +Z, turn to ±30° within the first 100 m, then follow their own generation.
- **Both exit sections are generated** (route data is cheap) as soon as section `k` starts, so both valleys are carved and visible from the village.
- The choice is final when the player passes `commit_distance` (150 m) down one exit. The other branch's route data is kept until the player is beyond fog distance from it, then dropped and its region invalidated (section 7).
- If the player turns around after committing (the car can reverse), allow driving back. The dropped branch is regenerated deterministically if needed, because it's a pure function.

### 4.6 Road height

- `GameSettings.road_height_min/max` (above water, defaults 4 / 220 m). Every section may override these (`SectionSettings`, or via `SectionOverrides`). Effective range = section ∩ game.
- `clearance(s)`: base = `road_height_min`. Raised stretches come from a slow noise thresholded by `raised_amount`, ramped up to a target in [min, max] at `max_grade` (default 7 %). The village approach and the first `exit_len` return to bridge height, so every join is level.
- **High road = shelf road, not stilts.** Pier height is capped by `max_pier_height` (30 m). Above that, the road moves sideways onto the valley wall where the ground is naturally at road height: `|o| = w + (clearance − bench_depth) / tan(cliff_angle)`, eased over distance. The terrain clamp then cuts a bench (wall above on one side, drop on the other) with open sky above. Never a tunnel.
- Wall height is checked against the road: `min_wall ≥ road_height_max + 80 m`.
- Banking: roll ∝ curvature, max 5°.

### 4.7 SectionData (immutable)

Packed arrays per sample: `pos` (Vector3, world), `tangent`, `normal`, `roll`, `w`, `river_pos`, `clearance`, `cliff_angle_left`, `cliff_angle_right`, `sightline_fwd`, `sightline_back`, `ref_speed`, `passing_allowed`, `lane_count` (2/3, with taper fraction), `biome_weights`. Also: `k`, `path`, `seed`, `tier`, `params`, `length`, `end_transform`, `village` (terrace polygon, building lots, bridge span, gate transform, fork sign transforms), `traffic` (schedule, section 8.2), `reference_time`, `attempts_used`.

`sightline_fwd/back`: the distance along the road you can see before the line of sight hits the valley wall. Use a 2D chord test against the valley SDF at road height (walls are higher than the road everywhere). It drives road markings, traffic, and the passing-zone check.

### 4.8 RouteField

An immutable object rebuilt and swapped atomically whenever a section is added or dropped, so worker threads never see a half-updated field. Samples from all loaded sections (including both fork stubs) go in a uniform XZ grid (128 m bins).

- `valley_sdf(p)` = `min_i(|p − river_i| − w_i)`, also returning the winning sample (for biome and section lookups).
- `road_query(p)` = distance to the road polyline, deck height at the closest point, and the half-width.
- `nearest_s(p, hint)` gives player and traffic progress along a section (windowed search).
- `biome_weights(p)` = weights of the nearest route sample, blended by distance between valleys.

---

## 5. Terrain (NoiseTerrain hooks)

### 5.1 Addon changes (all optional, null = old behaviour)

| Change | Where | Why |
|---|---|---|
| `NoiseTerrainModifier` (RefCounted) with virtual `modify_height(x, z, h, step) -> float`, `modify_moisture(x, z, m) -> float`, `tree_mask(x, z) -> float`, `custom_attributes(x, z) -> Color` (×2) | new file | game logic stays outside the addon |
| `settings.modifier` field, called at the end of `height()` with the sampling `step` (0 for point queries) | `noise_terrain_settings.gd` | valley carve |
| `_build()` passes `step`, applies `tree_mask` to forest cover, writes `CUSTOM0`/`CUSTOM1` (RGBA float) from `custom_attributes` | `noise_terrain.gd` | biome weights per vertex, no trees on road or in villages |
| `invalidate_region(aabb_xz: Rect2)` rebuilds overlapping cells, keeping old ones visible until replaced | `noise_terrain.gd` | sections are added after far cells already exist |
| `detail_focus: Callable(cell_rect) -> int` gives a minimum LOD for a cell | `_select`/`_visit` | cells along the visible road corridor stay fine (section 5.4) |
| `terrain.gdshader`: if `use_biomes`, read `CUSTOM0/1` weights and blend biome palettes from a uniform array; triplanar on steep faces | shader | biomes, sheer walls |
| Water shader: `water_color_a/b` and `turbidity` uniforms | shader | per-biome river colour |

Verify `CUSTOM0/1` work in Compatibility. If they don't, encode the 4 strongest weights in `COLOR.b/a` plus a second UV channel and note it in `ADDON_CHANGES.md`.

### 5.2 Height function (in `valley_modifier.gd`)

```
m  = h_in                                  # NoiseTerrain world height, amplitude raised:
                                           #   max_height/detail_height tuned so peaks are 600–1500 m above water
(d, sample) = valley_sdf(p)                # d < 0 inside river corridor
wall = max(m - water_y, min_wall)
if d <= 0:  h = water_y - river_depth * smoothstep(0, bed_run, -d)
else:       h = water_y + smooth_min(cliff(d, sample), wall, k=40)
cliff(d)  = profile_b(d) * tan(cliff_angle_side) # biome profile (5.5); side = which side of the river p is on,
                                                 # angle blended across the river centre, never a hard switch
h = village_terrace(h, p)                  # raised flat lots, faded edges
h = road_clamp(h, p, step)                 # 5.3
```

All transitions use `smoothstep`/`smooth_min`, never a hard `if` on height (NoiseTerrain lesson). Disable NoiseTerrain lakes for this game (zero `lake_curve`) and override moisture per biome through `modify_moisture` (desert dry, others wet), so the addon's dunes only appear in desert.

### 5.3 No-tunnel clamp and bench

Inside `r_clamp = half_width + shoulder + 1.5·step + 1 m`:

```
h = min(h, deck_y(p) - gap),   gap = max(0.3, 0.15·step)
```

Ease back to the natural height over `bench_blend = 6 m + 2·step` beyond that. Widening by `step` stops coarse-LOD triangles from interpolating up over the deck. The **headless test** in section 14 checks this at every LOD step.

### 5.4 Detail along the corridor

`detail_focus` forces cells within `focus_distance` (default 2000 m, LIGHT 1200 m) of the road ahead (and 400 m behind) to at least `max_lod − 1`. Walls are sheer and the corridor is the only thing in view, so this costs less than it sounds. Reduce `view_cells` for this game: fog hides everything past about 3 km.

### 5.5 Biomes (`BiomeDef` resources)

| Biome | Walls | Ground / trees | River | Notes |
|---|---|---|---|---|
| **Green valley** (the photos) | grass-covered slopes 30–50°, grey limestone outcrops and some cliff bands up to 75° | lush grass, dense broadleaf | milky jade | the starting biome, lower valleys |
| **Snow** | dark rock streaked with snow, 55–75° | snow above water+60 m, sparse dark conifers | icy grey-blue, partly frozen edges | **lower grip** (`grip` 0.7, braking ×0.75). Road shader shows snowy edges and wheel tracks. Traffic `bend_factor` ×0.85, so they're slower too |
| **Desert** | red/ochre sandstone, horizontal strata, stepped mesas | sand, scrub, almost no trees | brown-green | dunes on the terrace |
| **Granite** | pale grey, smooth domes, sheer exfoliation slabs, 75–88° | sparse pines on ledges | clear green-blue | |
| **Tholeiitic basalt** | near-black, columnar jointing (vertical hex columns) in stacked flow layers | dark soil, moss, grass | dark teal | terraced walls |

Each `BiomeDef` has: palette (rock A/B, ground, vegetation, snow), `cliff_angle` range, `profile_b(d)` type (smooth / strata steps / domes / column steps), ledge noise, `snow_line_offset`, tree density/tint (one tree mesh for now; per-biome tree meshes later), water colours, fog colour tint, `grip`, `moisture`.

Shader detail for the wall types: strata = horizontal bands from world Y plus a little noise. Basalt columns = a 2D hex/voronoi pattern in the horizontal plane on steep faces, giving vertical seams, plus flow-layer bands. Granite = large low-frequency slabs and streaks. All on steep faces with triplanar mapping. Height profiles: strata/columns are *smooth* stepped terraces (`h + a·(smoothstep-quantised) d`), never hard steps.

Transitions: each exit section blends from its parent's biome to its own over its first 800 m. The village keeps the parent biome. `RouteField.biome_weights` gives these per position, and the terrain gets them through `custom_attributes`.

### 5.6 Biome chain (gradual change)

One biome per section. At each village, each exit makes a seeded roll (from `section_seed`):

- **stay** with probability `1 − change_chance`, where `change_chance` (default 0.3) can be overridden per biome;
- **otherwise move** to a neighbour in a biome graph with weights (owner-editable resource `biome_graph.tres`):

```
green valley ──0.5── granite ──0.4── snow
     │  \                │  \         │
    0.3  0.2            0.3  0.3     0.3
     │     \             │     \      │
  desert ── basalt ──────┘    basalt  granite
```

  Default edges: green↔granite, green↔desert, green↔basalt, granite↔snow, granite↔basalt, basalt↔desert, snow↔basalt. No green↔snow and no desert↔snow jumps.
- `steepness_drift`: within a biome, each section on average gets steeper than the one before (`cliffiness += U(0, 0.15)`), up to the biome's max. It resets partly on a biome change. A run therefore tends to go from low grassy valleys to sheer walls.
- Runs start in green valley, unless a section override says otherwise.

Sibling exits roll separately, so the two exits at a fork can lead to different biomes. The fork sign shows a small biome icon for each.

---

## 6. Road

Built per **chunk** (120 m of route) on a worker thread (main-thread time-sliced with no threads), then added on the main thread.

- **Deck:** ribbon swept along the samples with banking. `road_width` 9 m (2 × 3.5 m lanes + 1 m shoulders), 12.5 m on three-lane stretches with tapers, UVs in metres, 0.6 m thick with side faces.
- **Markings** (vertex colour/UV channel into the road shader): white edges. Centre line **dashed yellow where `passing_allowed`** (`sightline_fwd ≥ pass_sight` (320 m) and `ref_speed` high), **solid otherwise**. Players learn to read it, and it's honest to the generated sightlines. On three-lane stretches the centre lane is bounded by dashed yellow lines on both sides, with a "Passing lane – both directions" sign before each taper.
- **Collision:** `ConcavePolygonShape3D` from the deck top. Barrier walls 1.2 m visible, extended invisibly to 4 m. Adjacent chunks share boundary vertices to avoid ball edge catches.
- **Piers:** every 24 m where ground < deck − 1 m, MultiMesh scaled in Y to `min(ground, water) − 2`. Not needed on bench stretches.
- **Barriers:** kit segment on both sides. On bench stretches, the wall side may use a low kerb (setting).
- **Signs:** bend warnings before R < 90 m. "No overtaking" signs at the start of long solid lines (optional). Village name sign before the bridge.
- **Kit swap:** a `RoadProfile` kit node (cross-section or bendable segment) replaces the built-in ribbon if present.
- Streaming: create chunks `max(gen_ahead, sightline_fwd + 300 m)` ahead along the route (`gen_ahead` 1600 m, LIGHT 1100 m), so the far end of a long straight is always built. This includes both fork exits. Free chunks `keep_behind` (400 m) behind. Fog density can thicken slightly on very long straights (atmosphere setting) to hide the far end.

---

## 7. World streaming

`world_streamer.gd` owns sections, chunks and invalidation.

- Route data always exists for: the current section, its successor(s) (both fork exits once the player is in section `k`), and the previous section until it is `keep_behind` + fog distance behind.
- **Never let terrain near the view be built before its route data exists.** Route data runs 1–2 sections (5–10 km) ahead, beyond fog. When a section is added, call `terrain.invalidate_region(section_bounds expanded by w_max + 400 m)`. Do the same when one is dropped. Far coarse cells rebuild unseen.
- Order matters: build RouteField → swap → invalidate → then road chunks. Log each step.
- Floating origin: on NoiseTerrain's `origin_shifted(offset)`, move road chunks, village nodes, traffic, car and camera by the same offset in the same frame. RouteField and SectionData stay in world coordinates; convert with `to_world()`.
- Start-from-code: generate route data for sections 0..k−1 on the given path (log progress), place section `k`, spawn at its start gate (every section start has a decorative bridge end, so starts look the same).

---

## 8. Traffic

### 8.1 Vehicle types (`VehicleType` resources, owner-tunable)

| Type | Cruise speed | Length | Accel | Bend factor | Score |
|---|---|---|---|---|---|
| Small fast car | 30–36 m/s | 4 m | high | 1.2 | 150 |
| Medium car | 22–28 m/s | 4.6 m | medium | 1.0 | 100 |
| Slow bus | 14–18 m/s | 12 m | low | 0.8 | 60 |

The score is higher for faster cars because they are harder to pass. Multiplied by the tier multiplier.

### 8.2 Seeded schedule (pure)

`traffic_schedule.gd(section_seed, tier, data) -> Array` generates every vehicle the section will have: `type`, `direction` (with the player / oncoming), `s0`, `speed_factor`, `release_time` (seconds after the player crosses the section start). It's created with the section, so **the same seed and path give the same traffic plan**. Same-direction vehicles start ahead of the player at spread-out `s0`. Oncoming vehicles are released beyond the fog (ahead along the route) and timed to meet the player along the section, with some meeting deliberately placed in or just after passing zones to make the choice interesting. Density and fast-car share come from the tier. Village stretches are capped at 14 m/s.

After a fork, oncoming traffic for the chosen exit is only released once the player commits (section 4.5). Until then, oncoming traffic only uses the current section.

### 8.3 Simulation

- Vehicles follow lane polylines (lane centre offsets from `pos`, `normal`, `roll`) by `s`, as `AnimatableBody3D` with box collision so the ball can't pass through them. The response to a hit is **scripted** (section 8.6), not left to physics, so it feels the same every time and on both renderers.
- **Active window:** `[player_s − 300, player_s + gen_ahead]`. Inside it, vehicles are nodes from a pool and use the **Intelligent Driver Model** for following (one lead vehicle per lane), with speed capped by `ref_speed × bend_factor`. Outside it, a vehicle is just data advancing at its free-flow profile `min(cruise, ref_speed·bend)` with no following. This is cheap and deterministic.
- Traffic overtakes only on three-lane stretches (8.5). An oncoming driver who sees the player in their lane brakes (IDM with the player as an obstacle), flashes headlights and honks (audio hook). It does not swerve off the road.
- Fixed-tick deterministic updates in `_physics_process`. Collisions with the player make outcomes differ from run to run, which is expected.
- Caps: FULL 40 active vehicles, LIGHT 16. Pool and reuse nodes.

### 8.4 Overtake scoring (score only ever goes up)

A same-direction vehicle counts as passed when the player's `s` goes from behind to ahead of it by its length + 5 m. Each vehicle remembers the worst contact it had with the player since the player was last behind it:

| Contact during the pass | Score |
|---|---|
| none | full (type score × tier multiplier × combo) |
| nudge (8.6) | half |
| collision (8.6) | zero |

Each vehicle scores once per run. **Score is never taken away.** Damage (8.6) is what ends runs. Combo: passes within 6 s of each other stack ×1.1 up to ×2. **A collision resets the combo to ×1** (no points lost). A nudge doesn't.

### 8.4a Risk bonuses (risk vs reward)

These make dangerous overtakes worth trying, because the damage numbers for getting them wrong are harsh. Every bonus needs **no contact** with the vehicle in question, is scaled by tier multiplier and combo, and shows as a HUD popup.

| Bonus | Condition | Points |
|---|---|---|
| **Near miss** | oncoming vehicle passes with a side gap < 1.5 m and closing speed > 40 m/s | `200 × type_size × gap_factor`, where `gap_factor` = 1 at 1.5 m to 3 at 0.3 m. `type_size`: small 1, medium 1.3, bus 2 |
| **Threading** | an overtake completes and an oncoming vehicle reaches the lane you just left within `t < 2.0 s` | `300 × (2.0 − t) / 2.0 × 2`, i.e. up to 600 for a last-moment cut-in |
| **Centre-lane chicken** | near miss or threading with an oncoming vehicle **in the shared passing lane** | ×1.5 on top of the bonus |
| **Blind overtake** | an overtake started on a solid centre line (no sightline) and finished cleanly | +50 % on that pass |
| **Train** | 3+ vehicles passed in one move without returning to your lane | +100 per extra vehicle |

All values live in a `ScoreTuning` resource. Bonuses are disabled in free drive. Show them on the results screen as their own lines so players see where the points came from.

### 8.5 Passing lane behaviour

On three-lane stretches the centre lane belongs to both directions.

- **Same-direction traffic** stays in its lane, so the player can pass it freely.
- **Oncoming traffic**: a faster oncoming vehicle stuck behind a slower one may pull into the centre lane to overtake. It decides when it reaches the taper, using a seeded roll per vehicle (`centre_lane_use_chance`, by tier: EASY 0.15, NORMAL 0.35, HARD 0.6). It checks only *its own* gap ahead, **not** whether the player is coming down the centre lane. That's the risk.
- While overtaking, the oncoming car moves back into its lane as soon as it clears the slower vehicle, or brakes and tucks back in if the player is closer than 120 m in the centre lane (late, so it's still dangerous at speed). It flashes its headlights.
- The traffic schedule can deliberately place an oncoming pair (fast car behind a bus) to meet the player on some three-lane stretches (more on HARD).

### 8.6 Collisions and damage

`damage` runs from 0 to 100. **100 ends the run** (crash camera, results screen). A HUD bar shows damage. Above 60 % the car smokes (a kit `DamageSmoke` particle hook; CPUParticles on web), and the kit can later provide damage-state meshes.

On contact (player ball touches a vehicle body), compute:

- `n` = contact normal, `v_rel` = player velocity − vehicle velocity, `closing = max(0, −v_rel · n)`;
- `kind`: **rear** (same direction, hitting its back or side), **head-on** (oncoming), or **side swipe** (contact mostly sideways: `|n · vehicle_forward| < 0.4`);
- `mass` factor: small 1.0, medium 1.4, bus 4.0.

Response (scripted):

| | Nudge (`closing < nudge_speed`, 3 m/s) | Collision |
|---|---|---|
| Damage | 0 | `k_kind × mass × (closing − nudge_speed)²`, capped at 100 |
| Player speed | small loss (−5 %) | rear: speed moves toward the vehicle's speed by mass ratio (into a bus you effectively stop). Head-on: drops to about 20 % or below and is reflected |
| Sideways push | none | impulse toward the side of the contact point from the vehicle's centreline, scaled by mass and closing speed. Into a bus at speed: a hard shove to the left or right |
| Vehicle | none | brakes hard, small yaw wobble (cosmetic), resumes after 1.5 s |
| Score | pass worth half | pass worth zero |
| Camera | none | shake scaled by damage |

Tuning targets for `k_kind` (put them in a test, section 14):

| Hit | Closing speed | Target damage |
|---|---|---|
| Rear nudge on any vehicle | < 3 m/s | 0 |
| Rear, medium car | 10 m/s | about 8 |
| Rear, full speed into a slow bus | about 25 m/s | about 45, player stopped and shoved sideways |
| Side swipe, medium car | 8 m/s | about 6 |
| Head-on, small car, both cruising | about 70 m/s | about 55 |
| Head-on, medium car | about 65 m/s | about 75 |
| Head-on, bus at full speed | about 58 m/s | 100 (game over) |

`head_on` uses a much larger `k` than `rear`, so even a small oncoming car does serious damage. Settings: `nudge_speed`, `k_rear`, `k_head_on`, `k_side`, per-type `mass`. In free-drive mode there's no traffic, so no damage.

**Barrier damage** is a checkbox, `GameSettings.barrier_damage` (default **off**, to be decided in playtesting). Hitting a barrier always costs speed: the velocity component into the barrier is removed, plus a 5 % scrape loss. With the checkbox on, it also does damage `k_barrier × (closing − barrier_safe_speed)²`, where closing is the speed component into the barrier and `barrier_safe_speed` = 6 m/s, so scrapes and glancing touches stay free. Tuning target: a square-on hit at 25 m/s ≈ 30 damage. Also in the F4 overlay as a live toggle.

---

## 9. Kit scene (placeholders now, owner meshes later)

`valley_kit.tscn` with named children. Code looks nodes up by name and falls back to primitives if one is missing. `KIT_README.md` documents pivots and sizes.

| Node | Convention |
|---|---|
| `Car` + `Car/Cockpit` | faces −Z, origin at ground centre, ~4.4 m. `Cockpit` (simple dash + A-pillars) only shown in 1st person |
| `Car/HeadlightL`, `HeadlightR` | Marker3D for lights |
| `Vehicle_SmallFast`, `Vehicle_Medium`, `Vehicle_Bus` | same axis convention, with headlight/taillight emissive surfaces |
| `RoadProfile` (optional) | cross-section |
| `Pier`, `Barrier` (4 m), `Kerb` | Pier: 1 m unit, origin at top |
| `BridgeSpan` (24 m), `BridgeEnd`, `CheckpointGate` (spans 9 m) | origin on the road centre |
| `House_A..`, `Shop_A..`, `LampPost`, `Sign_Bend`, `Sign_NoOvertake`, `Sign_Fork` | origin at base, front −Z |
| `Tree_<biome>` (optional) | for later per-biome trees |
| `CliffDecor_*` (later) | overhang meshes |

---

## 10. Village, checkpoint, fork

Last 600 m of every section, positions seeded:

1. The valley opens into the basin. The road comes down to bridge height.
2. **Bridge** across the river (raised span, denser piers, kit `BridgeSpan`).
3. **Checkpoint gate** at the village end of the bridge: adds the time bonus, banks score, shows split time. The next section's route data is already loaded.
4. **Village:** a raised terrace (faded edges) with **a few small buildings beside the road** (4–10 lots, both sides, some set back), lamp posts, a short lay-by. Speed limit area for traffic.
5. **Repair shop** (one per village), section 10a.
6. **Fork** at the far edge: a junction widening and a `Sign_Fork` with an arrow per exit and **plain text: "EASIER" / "HARDER"** (or "EASY / NORMAL / HARD" if both are listed), plus icons for traffic density, twisty/straight, biome, and the score multiplier (×1.0 / ×1.5 / ×2.0). Sign text is a `Label3D`, so it works with placeholder meshes. The HUD shows the same comparison when the fork is within 300 m.
7. Free-drive mode keeps the same villages and forks, without timer or traffic. The repair shop stays but there's nothing to repair.
8. **Last section** (when `max_sections` is set, section 13): the village has a **finish line** instead of a fork. The run ends there and the results screen shows.

### 10a. Repair shop

- A lay-by pull-off beside the road in each village with a `RepairShop` kit node (placeholder: garage box, sign, a marked bay). Its side and position along the village are seeded.
- **Use:** drive into the bay and stay under 2 m/s. Repair runs at `repair_rate` (20 damage/s) until 0 damage or you leave. **The timer keeps running**, so repairing costs time. That's the trade-off. A HUD prompt shows "REPAIRING 45 % → 0 %" with a progress bar.
- `repair_mode` setting: `TIME_COST` (default, as above), `FREE_FULL` (instant full repair), `PARTIAL` (instant, up to `repair_amount`).
- Repairing does not reset or pay score. Leaving the bay with damage still left is allowed.
- Traffic leaves the bay alone. Oncoming traffic slows for the village anyway, so pulling out is not a trap.

---

## 11. Player car, cameras, atmosphere

### 11.1 Car (`ball_car.gd`)

- `RigidBody3D` sphere (r 0.9 m), continuous CD, high angular damping. A script-owned yaw sets the heading. Accelerate pushes along the heading on the ground plane. Brake slows, then reverses at low speed. Lateral velocity damping = grip (per-biome `grip` multiplier, default 1.0). It can turn around and drive the wrong way.
- Inputs: `steer_left`, `steer_right`, `accelerate`, `brake`, `camera_next`, `reset_to_road`, `pause`. Keyboard + gamepad.
- The visual car follows the ball, aligned to the ground normal (short ray), with cosmetic roll/pitch.
- Respawn on the road at the last valid `s` if below water, more than 15 m off the road, or stuck for more than 4 s.
- Wrong-way HUD warning after 2 s against the route tangent.

### 11.2 Cameras (`camera_rig.gd`)

Modes cycled by `camera_next`: **1st person** (cockpit, slight head bob/lean), **3rd close** (5 m back, 1.8 m up), **3rd medium** (9 m, 3 m), **3rd far** (16 m, 6 m). All 3rd-person modes:

- Yaw/position spring toward the car's heading (critically damped), FOV +8° at top speed.
- **Terrain spring (no physics needed):** sample `terrain.get_height()` at 8 points along the segment car→desired camera. Where terrain is within `clearance` (1.5 m) of the line, shorten the arm to that point (fast in) and ease back out slowly (0.6 s). Optionally raise the camera instead of shortening when the inside wall is the blocker (setting `prefer_lift`). Also never let the camera go below `deck_y + 1` or under the water.
- Remembers the chosen mode between runs.

### 11.3 Time of day and atmosphere (`atmosphere.gd`)

- `TimeOfDayPreset` resources (dawn, day, golden, dusk, night) authored by the owner: sun direction/colour/energy, ambient, fog colour/density, sky shader values, exposure.
- Each section has `time_of_day`. It blends to the next section's value across the village approach. Optional setting `continuous_clock` advances time instead.
- `atmosphere.gd` has exported NodePaths `world_environment` and `sun`. **If a path is set, the script fully controls that node** (environment fog, ambient, sky material values, exposure; sun direction, colour, energy). **If it is empty, the script leaves the scene's current values alone.** It never creates either node.
- Biome tint for fog and water, blended by the player's `biome_weights`.
- **Night:** player headlights = 2 SpotLight3D (shadows off on LIGHT). Traffic lights = emissive surfaces + additive glow cards, not real lights. Village lamps = emissive + up to 4 OmniLights near the player (0 on LIGHT). The road shader gets a faint retroreflective boost on markings at night.

---

## 12. Progress reporting (required)

All generation and loading goes through `generation_progress.gd`:

- Console line per step: `[gen] 48213-8-B4  route 3/6 validate  attempt 1  1250/1250 samples  2.8 ms`, `[gen] routefield rebuild 7,412 samples 4.1 ms`, `[gen] invalidate 6 cells`, `[gen] road chunks 6/14 (43%)`, `[gen] traffic schedule 38 vehicles`, `[gen] terrain cells pending 12` (from NoiseTerrain `progress`).
- On-screen overlay (F3): current stage, task, counts and percentage for route, RouteField, road chunks, village, traffic, terrain cells.
- Initial load / start-from-code: full progress screen with named stages (including "placing section k: generating sections 0..k−1"). The car is released only when terrain and road within 300 m are ready.
- Every editor tool or headless test script prints progress the same way.

---

## 13. Game modes, HUD, menus

- **Timed** (default): starts with `reference_time × 1.25`, each gate adds the tier's bonus. The run ends when time reaches 0 **or damage reaches 100**. Score = overtakes (8.4) + time-left bonus at each gate. Score never goes down.
- **Free drive:** no time limit, no traffic, no damage, no score (odometer and sections only).
- HUD: speed, time (with a +bonus flash at gates), score/combo with a popup per pass ("CLEAN +150", "NUDGE +75", "HIT +0"), damage bar, section progress bar, section code, current tier, fork preview (tier, biome icon, twisty/straight icon), wrong-way warning, camera mode icon, F3 progress overlay.
- Start menu: mode, world seed (random or typed), "start from code", camera. **For now, every other game option is set in the editor** on the `GameSettings` resource (exported in the Inspector, assigned on the `Game` node in `main.tscn`). Player-facing option screens come later. Read every option from `GameSettings` so a menu can be added without code changes.
- `GameSettings` options include: `mode` (TIMED / FREE_DRIVE), `max_sections` (**0 = endless**, N = finish after N sections), `barrier_damage`, `repair_mode`, `road_height_min/max`, `traffic_density_scale`, `profile`, `debug_overlay`, starting seed/code.
- Results: distance, sections, finished or crashed or out of time, overtakes by type (clean/nudge/hit), each bonus type, score, new-best flags, the route taken as a code list.

### 13a. High scores

- `scores.gd` saves to `user://scores.cfg` (ConfigFile; on web, `user://` is browser storage).
- Kept: **best per world seed** and **best overall**, each with score, distance, sections, date, route code.
- Scores are only comparable under the same rules, so the key also includes `mode`, `max_sections` and `GENERATOR_VERSION`. A run started from a section code (not section 0) is stored separately as "practice" and doesn't count for the per-seed best.
- Results screen shows both bests and marks "NEW BEST".

### 13b. Placeholder audio

`tools/make_placeholder_sounds.gd` (headless, with progress lines) generates short `.wav` files into `valley_road/audio/sounds/`. They're committed, so the web build needs no runtime synthesis.

| Sound | Generated as | Used for |
|---|---|---|
| `engine_loop` | sawtooth + square harmonics, 1 s seamless loop | player engine. `pitch_scale` 0.6–2.2 by speed, volume by throttle |
| `traffic_engine_loop` (car, bus) | lower, rougher versions | 3D on nearby traffic, Doppler on |
| `tyre_skid` | filtered noise loop | hard steering / sliding, louder on snow |
| `horn_car`, `horn_bus` | two-tone square | oncoming traffic warning |
| `impact_light`, `impact_heavy` | noise burst + low thump | nudges / collisions, volume by damage |
| `scrape` | noise loop | barrier contact |
| `checkpoint`, `bonus`, `repair_loop`, `ui_click`, `damage_warning` | sine chimes / beeps | UI and events |
| `wind_loop`, `river_loop` | filtered noise | ambient, river louder near the water |

`audio_director.gd` plays them through named buses (Master/Engine/Traffic/SFX/Ambient/UI), so the owner can drop real files in under the same names later.

### 13c. Debug parameter overlay (F4)

On by default for now (`GameSettings.debug_overlay`). Shows the exact values:

- **Current section:** code, seed, `k`, path, tier, biome, character (twisty↔straight), twistiness, `θ_max`, `min_radius`, valley width, cliffiness and left/right angles, raised amount, road height min/max/current, time of day, traffic density and type mix, `centre_lane_use_chance`, number of passing zones, long straights and passing lanes, reference time, time bonus, generation attempts.
- **Both exits** (once generated): the same values side by side, highlighting which values differ, so the EASIER/HARDER label can be checked.
- **Live:** `s`, `ref_speed` here, `sightline_fwd`, `passing_allowed`, lane count, current grip, damage, combo, active/virtual traffic counts, last collision (kind, closing speed, damage).
- Also printed to the console once per section start in a compact block.

Hiding it later is just the checkbox.

---

## 14. Milestones and acceptance tests

Each milestone ends runnable. Tests are headless scripts in `tools/tests/` with progress output.

**M0. Setup.** New project, copy addon, add the hooks as no-ops. *Test:* NoiseTerrain's `stream_test.gd` still passes (threads, `--nothreads`, `--light`).

**M1. Route + 2D viewer.** RouteMap, generator, SectionData, speed profile, sightlines, fork stubs, `route_viewer_2d` (route tree to depth 3, biomes, passing zones, solid/dashed). *Tests:*
- same `(seed, path)` → identical SectionData hash. Different paths differ;
- 1,000 sections: radius, sightline, heading bounds, bend separation, sibling-stub separation, end heading +Z, length 5000 m ± 1 %;
- standalone section `k` = the same section reached by chaining (transform and data hash);
- every section has its tier's number of passing zones;
- reference time is within 105–140 s for NORMAL.

**M2. Valley terrain.** Modifier, RouteField, invalidation, detail focus, lakes off. *Tests:* for 200 sections, sample along the corridor every 2 m at **every LOD step** (`step` = 2.7, 5.3, 10.7, 21 m): terrain ≤ deck − gap (the no-tunnel test). Walls ≥ `min_wall`. No height jumps across section joins or fork stubs. `invalidate_region` leaves no holes (extend `stream_test.gd`).

**M3. Road.** Deck, markings, collision, piers, barriers, benches for high road. *Tests:* no gaps between chunks. Piers only where ground is below deck and none taller than `max_pier_height`. No chunk-add frame above 4 ms (FULL).

**M4. Car + cameras.** *Tests:* scripted bot at the reference speed profile finishes a section within 3 % of `reference_time`. It cannot leave the road at full speed. U-turn works. The camera never ends up below terrain in a scripted run of 20 sections in every 3rd-person mode.

**M5. Streaming, villages, forks.** Endless drive across ≥ 10 sections choosing random exits. *Tests:* memory flat after section 4. No un-built road chunk inside fog distance in view. Origin shifts cause no jump. Start-from-code reproduces section `k` exactly (hash compare). The unchosen branch drops and its region invalidates.

**M6. Traffic, passing lanes, damage.** Schedules, IDM, pooling, centre-lane overtakes, collision response, damage, scoring. *Tests:* same schedule for the same seed. No traffic-traffic overlaps in 30 min of simulated driving (bot player), including centre-lane use. Scripted clean, nudge and collision passes score full, half and zero. Score is never lower than on the previous frame. Each row of the damage-target table in 8.6 lands within ±15 % of its target. A full-speed head-on with a bus ends the run. Caps respected per profile.

**M7. Biomes + atmosphere.** Five biome resources, biome chain (test: over 500 seeded runs of 20 sections, no forbidden jumps, and average cliffiness rises within a biome), asymmetric walls, shader blends, water/fog tints, time-of-day presets, night lights. Screenshots per biome × (day, night) via a `screenshot.gd`-style tool, in Forward+ and Compatibility.

**M8. Game loop + UI + web.** Modes, HUD, start menu, results, repair shop (test: a scripted stop repairs at `repair_rate` while the timer keeps running), `max_sections` (test: 0 runs past 12 sections, 3 finishes at the third village), high-score save/load and keys, placeholder sounds, F4 overlay, risk bonuses (scripted near miss and threading score as tuned). Web export with LIGHT profile, run in a real browser, log FPS/stutter, fill in section 15's results table.

**M9. Kit pass.** Owner meshes swapped via kit names with no code changes.

---

## 15. Web build notes (Compatibility renderer)

| Feature | Web status | Plan |
|---|---|---|
| Threaded terrain/road building | Needs cross-origin isolation (SharedArrayBuffer) on the host. Without it, no threads. | Use NoiseTerrain's `use_threads` fallback + time-slicing. Expect occasional hitches at section adds. Spread work over frames (budget 4 ms). **Flag to owner after M8 test.** |
| Real-time lights at night | Compatibility has per-object light limits and costs more | Player headlights only. Traffic/lamps emissive. **Village OmniLights are not included on web.** |
| Volumetric fog / god rays | Not available in Compatibility | Not used on either renderer. Plain depth fog everywhere, so both look the same. |
| Shadows | Directional shadows work but cost more | LIGHT: one cascade, shorter distance. Headlight shadows off. |
| Traffic count | CPU-bound | LIGHT cap 16 active vehicles |
| Draw distance / detail focus | GPU/CPU | LIGHT: `focus_distance` 1200 m, `gen_ahead` 1100 m, denser fog |
| Weather particles (falling snow, desert dust) | GPUParticles less reliable on web | Optional extra. CPUParticles with low counts on web, or off. |
| `CUSTOM0/1` vertex attributes | expected to work | Verify in M2. Fallback encoding in 5.1. |
| Lighting brightness difference | already known from NoiseTerrain | accepted, per the owner |

Anything else that turns out hard on web: stop and ask the owner whether to remove it or mark it desktop-only.

---

## 16. Owner answers so far, and remaining questions

Answered: timer with free-drive toggle (no timer, no traffic). Oncoming and same-direction traffic, with small fast cars, medium cars and slow buses. Barriers hold. The bridge crosses into the village, with a few small buildings by the road, and the river can switch sides. Forks with two exits per village, harder exits giving more traffic, twist and score. Cameras: 1st person and 3rd close/medium/far with terrain springing. Day/night. Biomes snow, desert, granite, tholeiitic basalt. The road climbs, with game-level and per-section min/max. 5 km sections. Desktop and web, with the profile option.

Second round, answered: a damage counter ends the run, with damage scaled by vehicle size, closing speed and direction (8.6). Atmosphere fully controls the WorldEnvironment/sun when their paths are set and leaves them alone when not. Green grassy valley is a fifth biome and the starting one. One biome per section, with a chance to change at each village, drifting toward steeper walls. Clean pass full score, nudge half, collision zero, and score never goes down. Twisty and straight sections, with optional shared centre passing lanes on long straights. **No weather for now.** Focus on gameplay.

Third round, answered: one repair shop per village. Barrier damage is a checkbox. Collisions reset the combo. Snow has lower grip. Near-miss and other risk bonuses should make the risk worth it. The fork sign says which exit is easier, and a debug overlay shows exact parameters for now. High scores per seed and overall. Placeholder sounds. `max_sections` set in the editor (0 = endless). Options are editor-only for now, with player screens later.

No open questions block the build. Things to judge in playtesting (all tunable in resources): damage targets, bonus values, repair rate, snow grip, and whether barrier damage is on.
