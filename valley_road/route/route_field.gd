class_name RouteField
extends RefCounted
## Immutable view of every loaded section, for terrain and gameplay queries. Rebuilt (cheaply)
## and swapped whole whenever a section is added or dropped, so worker threads never see a
## half-updated set.

var objSectionsArray: Array[SectionData] = []
var resBiomeDefsArray: Array[BiomeDef] = []
var intDefaultBiome := 0
var intStamp := 0


func _init(objListArray: Array[SectionData], resDefsArray: Array[BiomeDef], intFallbackBiome: int, intVersion: int) -> void:
	objSectionsArray = objListArray.duplicate()
	resBiomeDefsArray = resDefsArray
	intDefaultBiome = intFallbackBiome
	intStamp = intVersion


## Biome weights (one float per biome) at a sample of a section: parent biome blending to its own.
static func section_weights(objSection: SectionData, intIndex: int, fltOutArray: PackedFloat32Array, fltScale: float) -> void:
	var fltBlend := 1.0 if objSection.intSectionIndex == 0 else smoothstep(0.0, 800.0, float(intIndex) * SectionData.DS)
	fltOutArray[objSection.intParentBiome] += (1.0 - fltBlend) * fltScale
	fltOutArray[objSection.intBiome] += fltBlend * fltScale


## Everything the terrain needs at one point. Fills `q`:
##   d (valley distance, R_CAP far away), sec, i (nearest river sample), angle (wall degrees),
##   weights (PackedFloat32Array, one per biome), lateral_river.
## grid_only: skip the exact search near the river edge (for coarse, distant cells).
func valley(fltX: float, fltZ: float, dicQuery: Dictionary, bolGridOnly := false) -> void:
	var fltBest := SectionData.R_CAP
	var objBestSec: SectionData = null
	var intBestI := -1
	var dicTemp := {}
	var intHits := 0
	var objHitSecsArray: Array = []
	var intHitIArray := PackedInt32Array()
	var fltHitDArray := PackedFloat32Array()
	var vc2Pt := Vector2(fltX, fltZ)
	for objSection in objSectionsArray:
		if not objSection.objBounds.has_point(vc2Pt):
			continue
		objSection.valley_query(fltX, fltZ, dicTemp, bolGridOnly)
		if dicTemp.i >= 0:
			intHits += 1
			objHitSecsArray.append(objSection)
			intHitIArray.append(dicTemp.i)
			fltHitDArray.append(dicTemp.d)
			if dicTemp.d < fltBest or objBestSec == null:
				fltBest = minf(dicTemp.d, fltBest)
				objBestSec = objSection
				intBestI = dicTemp.i
	var fltWeightsArray := PackedFloat32Array()
	fltWeightsArray.resize(resBiomeDefsArray.size())
	if intHits == 0:
		fltWeightsArray[intDefaultBiome] = 1.0
	elif intHits == 1:
		section_weights(objBestSec, intBestI, fltWeightsArray, 1.0)
	else:
		var fltTotal := 0.0
		for intHit in intHits:
			var fltWgt := exp(-(fltHitDArray[intHit] - fltBest) / 150.0)
			section_weights(objHitSecsArray[intHit], intHitIArray[intHit], fltWeightsArray, fltWgt)
			fltTotal += fltWgt
		for intB in fltWeightsArray.size():
			fltWeightsArray[intB] /= fltTotal
	dicQuery.d = fltBest
	dicQuery.sec = objBestSec
	dicQuery.i = intBestI
	dicQuery.weights = fltWeightsArray
	if objBestSec != null:
		var vc2Result := objBestSec.vc2RiverArray[intBestI]
		var vc3Right := objBestSec.vc3RightArray[intBestI]
		var fltLat := (fltX - vc2Result.x) * vc3Right.x + (fltZ - vc2Result.y) * vc3Right.z
		dicQuery.angle = lerpf(objBestSec.fltCliffLeftArray[intBestI], objBestSec.fltCliffRightArray[intBestI], smoothstep(-30.0, 30.0, fltLat))
	else:
		var resB: BiomeDef = resBiomeDefsArray[intDefaultBiome]
		dicQuery.angle = (resB.fltCliffAngleMin + resB.fltCliffAngleMax) * 0.5


## Nearest road (any loaded section) near a point: {near, d, y, half, sec, s}.
func road(fltX: float, fltZ: float, dicQuery: Dictionary) -> void:
	dicQuery.near = false
	var dicTemp := {}
	var fltBest := INF
	for objSection in objSectionsArray:
		objSection.road_query(fltX, fltZ, dicTemp)
		if dicTemp.near and dicTemp.d < fltBest:
			fltBest = dicTemp.d
			dicQuery.near = true
			dicQuery.d = dicTemp.d
			dicQuery.y = dicTemp.y
			dicQuery.half = dicTemp.half
			dicQuery.sec = objSection
			dicQuery.s = dicTemp.s


## Calls fn(sec, d, y, half) for every road near the point (fork stubs overlap at villages).
func each_road(fltX: float, fltZ: float, objOutArray: Array) -> void:
	objOutArray.clear()
	var dicTemp := {}
	for objSection in objSectionsArray:
		objSection.road_query(fltX, fltZ, dicTemp)
		if dicTemp.near:
			objOutArray.append([dicTemp.d, dicTemp.y, dicTemp.half])


## Village terrace weight (0..1, 15 m fade) and height at a point.
func terrace(fltX: float, fltZ: float) -> Vector2:
	var fltBest := 0.0
	var fltY := 0.0
	for objSection in objSectionsArray:
		if objSection.dicVillage.is_empty():
			continue
		var objRect: Rect2 = objSection.dicVillage.terrace_rect
		if not objRect.grow(16.0).has_point(Vector2(fltX, fltZ)):
			continue
		var fltDeltaX := maxf(objRect.position.x - fltX, fltX - objRect.end.x)
		var fltDeltaZ := maxf(objRect.position.y - fltZ, fltZ - objRect.end.y)
		var fltOutside := maxf(fltDeltaX, fltDeltaZ)
		var fltBlend := 1.0 - smoothstep(-1.0, 15.0, fltOutside)
		if fltBlend > fltBest:
			fltBest = fltBlend
			fltY = objSection.dicVillage.terrace_y
	return Vector2(fltBest, fltY)
