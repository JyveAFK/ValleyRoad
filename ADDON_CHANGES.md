# Changes to the NoiseTerrain addon

Valley Road copies `addons/noise_terrain/` from the NoiseTerrain project and adds optional
hooks. With no modifier set and no `detail_focus`, the addon behaves exactly as before:
NoiseTerrain's `tools/stream_test.gd` was run against the changed addon and still reports
no double-drawn cells, no frames without ground, and identical heights across origin shifts.

| Change | File | Why |
| --- | --- | --- |
| New `NoiseTerrainModifier` class: `snapshot()`, `modify_height(x, z, h, step, ctx)`, `modify_moisture`, `tree_mask`, `custom0`, `uses_custom0` | `noise_terrain_modifier.gd` (new) | Lets the game carve valleys and set biomes without editing the addon. |
| `NoiseTerrainSettings.modifier` (not exported); `height(x, z, step = 0, ctx = null)`, `moisture(x, z, ctx = null)`, `modifier_snapshot()`, `_base_height()` | `noise_terrain_settings.gd` | The modifier is applied after the noise and override cells. `step` is the grid spacing being sampled, so the game can be safer on coarse cells. |
| `forest_normal_min` / `forest_normal_max` exports (defaults 0.74 / 0.88 = old behaviour) | `noise_terrain_settings.gd`, `forest_cover()` | Trees on steep valley sides. |
| `_build()`: one `snapshot()` per cell passed to every height/moisture call; tree mask applied to forest cover and tree placement; `CUSTOM0` (RGBA float) written when the modifier asks | `noise_terrain.gd` | Biome weights per vertex for the game's terrain shader; no trees on roads or in villages. |
| `invalidate_region(rect)`: marks built cells overlapping a world rect for rebuild; old cells stay on screen until replaced (`_replace_cell`) | `noise_terrain.gd` | Far cells are built before the route there exists; they are rebuilt when a section is added. |
| `detail_focus: Callable(x, z, size) -> int` minimum LOD for a cell | `_visit()` in `noise_terrain.gd` | Keeps cells along the visible road sharp far ahead (max_lod - 1). |
| `detail_limit: Callable(x, z, size) -> int` maximum LOD for a cell | `_visit()` in `noise_terrain.gd` | Keeps ground away from the valleys coarse (the walls hide it), so far fewer cells are built. |
| `custom1()` / `uses_custom1()` on the modifier, written to the `CUSTOM1` vertex attribute | `noise_terrain_modifier.gd`, `_build()` | Biome weights 4-7 (up to 8 biomes). |

All of these could be merged back into the NoiseTerrain project.
