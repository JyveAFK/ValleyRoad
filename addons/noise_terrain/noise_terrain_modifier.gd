class_name NoiseTerrainModifier
extends RefCounted
## Optional hook that lets a game reshape the terrain without editing the addon.
## Assign an instance to NoiseTerrainSettings.modifier. Every method is called from worker
## threads, so it must only read data that does not change while a cell is built.
##
## snapshot() is called once per cell build (and once per point query) and its result is
## passed back to the other methods as ctx, so a game can swap its data between builds
## without a cell ever seeing half of the old data and half of the new.


## Returns the data the other methods should read for one cell build. Must be thread-safe.
func snapshot() -> Variant:
	return null


## Final ground height at a world position. h is the noise height; step is the spacing of the
## grid being sampled (0 for single point queries), so coarse cells can be treated more safely.
func modify_height(_x: float, _z: float, h: float, _step: float, _ctx: Variant) -> float:
	return h


## Moisture 0 (dry) to 1 (wet). Drives desert colour, dunes and forest.
func modify_moisture(_x: float, _z: float, m: float, _ctx: Variant) -> float:
	return m


## 0 to 1, multiplied into forest cover (0 = no trees here).
func tree_mask(_x: float, _z: float, _ctx: Variant) -> float:
	return 1.0


## Per-vertex values written to the CUSTOM0 vertex attribute (RGBA float) of terrain cells.
## Only used when uses_custom0() is true.
func custom0(_x: float, _z: float, _ctx: Variant) -> Color:
	return Color(0, 0, 0, 0)


func uses_custom0() -> bool:
	return false


## Same for the CUSTOM1 vertex attribute (needs uses_custom0() too).
func custom1(_x: float, _z: float, _ctx: Variant) -> Color:
	return Color(0, 0, 0, 0)


func uses_custom1() -> bool:
	return false
