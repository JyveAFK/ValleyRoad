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


## The same for one cell: every lookup that uses it lies in area (world x/z metres), so anything out of
## reach of it can be left out.
func snapshot_for(_area: Rect2) -> Variant:
	return snapshot()


## A copy for one builder to use alone (see NoiseTerrainSettings.thread_copy()): threads calling
## into one shared object, or shared noises, slow each other down. Returning self is safe, only slower.
func thread_copy() -> NoiseTerrainModifier:
	return self


## Final ground height at a world position. h is the noise height; step is the spacing of the
## grid being sampled (0 for single point queries), so coarse cells can be treated more safely.
func modify_height(_x: float, _z: float, h: float, _step: float, _ctx: Variant) -> float:
	return h


## Whether modify_height() gives other heights for other steps. Cells then look up the ground of a coarser
## neighbour at that neighbour's step, so that their edges still meet it.
func uses_step() -> bool:
	return false


## Moisture 0 (dry) to 1 (wet). Drives desert colour, dunes and forest.
func modify_moisture(_x: float, _z: float, m: float, _ctx: Variant) -> float:
	return m


## 0 to 1, multiplied into forest cover (0 = no trees here).
func tree_mask(_x: float, _z: float, _ctx: Variant) -> float:
	return 1.0


## Four values per vertex for your own terrain shader, stored in CUSTOM3 (RGBA float). The addon uses
## CUSTOM0 to CUSTOM2 itself. Only used when uses_custom3() is true.
func custom3(_x: float, _z: float, _ctx: Variant) -> Color:
	return Color(0.0, 0.0, 0.0, 0.0)


func uses_custom3() -> bool:
	return false
