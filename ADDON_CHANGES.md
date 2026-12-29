# Changes to the NoiseTerrain addon

`addons/noise_terrain/` is a copy of the addon from [NoisyTerrain](https://github.com/JyveAFK/NoisyTerrain)
(commit `744785b`, 25 Dec 2026) with the optional hooks below. With no modifier and no `detail_focus` /
`detail_limit` set, it does what NoisyTerrain does.

| Change | File | Why |
| --- | --- | --- |
| `NoiseTerrainModifier` class (new): `snapshot()`, `snapshot_for(area)`, `thread_copy()`, `modify_height(x, z, h, step, ctx)`, `uses_step()`, `modify_moisture()`, `tree_mask()`, `custom3()`, `uses_custom3()` | `noise_terrain_modifier.gd` | Lets the game carve valleys and set biomes without editing the addon. |
| `modifier` (not exported), `modifier_snapshot()`, `hold_snapshot(area)`; `height(x, z, step = 0, ctx = null)`, `moisture(x, z, ctx = null)`; `thread_copy()` copies the modifier too | `noise_terrain_settings.gd` | The modifier runs after the noise and override cells. Each cell build holds one snapshot. |
| `forest_normal_min` / `forest_normal_max` (defaults = the addon's values) | `noise_terrain_settings.gd`, `forest_cover()` | Trees on steep valley sides. |
| Tree mask in forest cover and tree placement; `CUSTOM3` (RGBA float) when the modifier asks | `_build()` in `noise_terrain.gd` | No trees on roads or in villages; biome weights for the game's shader. The addon uses `CUSTOM0` to `CUSTOM2` itself. |
| Edges look up a coarser neighbour's ground at that neighbour's spacing when `uses_step()` is true | `_step_height()`, `_edge_height()`, `_coarse_height()` | Valley heights depend on the spacing (road clearance), so edges would not meet otherwise. |
| `invalidate_region(rect)`: cells there are built again, the old ones showing until then (`_replace_cell()`); kept (cached) cells there are dropped | `noise_terrain.gd` | Far cells are built before the road there exists. |
| `detail_focus` / `detail_limit`: `Callable(x, z, size) -> int`, the least and the most detail for a cell | `_visit()` | Sharp ground along the road ahead, coarse ground behind the valley walls. |
| Impostor fixes from newer NoisyTerrain (its PRs 41 and 51): `_add_mipmaps()`, `imp_light()`, tree axes from `vertex()` | `impostor/`, `shaders/tree_impostor.gdshader`, `shaders/colour.gdshaderinc` (new) | Far trees: no dark rims, right light in Compatibility, lit from the right side. When merging a newer NoisyTerrain, take its version of these. |

**Limits:** use `swap_style` INSTANT (the default). Valley Road's terrain shader does not follow EASE or FADE.

## Taking a newer NoisyTerrain

Do a three-way merge of `addons/noise_terrain/`: the commit named above is the common ancestor. Then:

- `valley_road/terrain/valley_terrain.gdshader` repeats the edge code from the addon's `terrain.gdshader` (`edge_drop`); keep it in step.
- Run `terrain_test`, `biome_test`, and NoisyTerrain's `stream_test` and `seam_test` against the changed addon.
- Update the commit named above.
