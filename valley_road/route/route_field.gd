class_name RouteField
extends RefCounted
## Immutable view of every loaded section, for terrain and gameplay queries. Rebuilt (cheaply)
## and swapped whole whenever a section is added or dropped, so worker threads never see a
## half-updated set.

var objSectionsArray: Array[SectionData] = []
var resBiomeDefsArray: Array[BiomeDef] = []
var intDefaultBiome := 0
var intStamp := 0
var _fltOneBiomeArray := PackedFloat32Array() # The weights everywhere, when every loaded section has the same biome.


## What the terrain needs to know at one point.
class ValleyPoint:
	var fltDist: float # Valley distance (R_CAP far away).
	var objSection: SectionData # The nearest section, or null.
	var fltAngle: float # Wall steepness in degrees.
	var fltWeightsArray: PackedFloat32Array # One per biome.
	var objRoadsArray: Array # Each road nearby: [distance, deck height, half width]. Filled in by ValleyModifier.


func _init(objListArray: Array[SectionData], resDefsArray: Array[BiomeDef], intFallbackBiome: int, intVersion: int) -> void:
	objSectionsArray = objListArray.duplicate()
	resBiomeDefsArray = resDefsArray
	intDefaultBiome = intFallbackBiome
	intStamp = intVersion
	var dicBiomes := {intDefaultBiome: true}
	for objSection in objSectionsArray:
		dicBiomes[objSection.intBiome] = true
		dicBiomes[objSection.intParentBiome] = true
	if dicBiomes.size() == 1:
		_fltOneBiomeArray.resize(resBiomeDefsArray.size())
		_fltOneBiomeArray[intDefaultBiome] = 1.0


## Biome weights (one float per biome) at a sample of a section: parent biome blending to its own.
static func section_weights(objSection: SectionData, intIndex: int, fltOutArray: PackedFloat32Array, fltScale: float) -> void:
	var fltBlend := 1.0 if objSection.intSectionIndex == 0 else smoothstep(0.0, 800.0, float(intIndex) * SectionData.DS)
	fltOutArray[objSection.intParentBiome] += (1.0 - fltBlend) * fltScale
	fltOutArray[objSection.intBiome] += fltBlend * fltScale


## Everything the terrain needs at one point (not the roads).
## grid_only: skip the exact search near the river edge (for coarse, distant cells).
func valley(fltX: float, fltZ: float, bolGridOnly := false) -> ValleyPoint:
	var objPoint := ValleyPoint.new()
	var fltBest := SectionData.R_CAP
	var objBestSec: SectionData = null
	var intBestI := -1
	var bolBlend := _fltOneBiomeArray.is_empty()
	var objHitSecsArray: Array[SectionData] = []
	var vc2HitsArray := PackedVector2Array()
	for objSection in objSectionsArray:
		var vc2Hit := objSection.valley_query(fltX, fltZ, bolGridOnly)
		if vc2Hit.y < 0.0:
			continue
		if bolBlend:
			objHitSecsArray.append(objSection)
			vc2HitsArray.append(vc2Hit)
		if vc2Hit.x < fltBest or objBestSec == null:
			fltBest = minf(vc2Hit.x, fltBest)
			objBestSec = objSection
			intBestI = int(vc2Hit.y)
	objPoint.fltDist = fltBest
	objPoint.objSection = objBestSec
	if objBestSec != null:
		var vc2River := objBestSec.vc2RiverArray[intBestI]
		var vc3Right := objBestSec.vc3RightArray[intBestI]
		var fltLat := (fltX - vc2River.x) * vc3Right.x + (fltZ - vc2River.y) * vc3Right.z
		objPoint.fltAngle = lerpf(objBestSec.fltCliffLeftArray[intBestI], objBestSec.fltCliffRightArray[intBestI], smoothstep(-30.0, 30.0, fltLat))
	else:
		var resB: BiomeDef = resBiomeDefsArray[intDefaultBiome]
		objPoint.fltAngle = (resB.fltCliffAngleMin + resB.fltCliffAngleMax) * 0.5
	if not bolBlend:
		objPoint.fltWeightsArray = _fltOneBiomeArray
		return objPoint
	var fltWeightsArray := PackedFloat32Array()
	fltWeightsArray.resize(resBiomeDefsArray.size())
	if objHitSecsArray.is_empty():
		fltWeightsArray[intDefaultBiome] = 1.0
	elif objHitSecsArray.size() == 1:
		section_weights(objBestSec, intBestI, fltWeightsArray, 1.0)
	else:
		var fltTotal := 0.0
		for intHit in objHitSecsArray.size():
			var fltWgt := exp(-(vc2HitsArray[intHit].x - fltBest) / 150.0)
			section_weights(objHitSecsArray[intHit], int(vc2HitsArray[intHit].y), fltWeightsArray, fltWgt)
			fltTotal += fltWgt
		for intB in fltWeightsArray.size():
			fltWeightsArray[intB] /= fltTotal
	objPoint.fltWeightsArray = fltWeightsArray
	return objPoint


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


## [distance, deck height, half width] of the road of each given section that is near the point (fork
## stubs overlap at villages).
static func each_road(fltX: float, fltZ: float, objFromArray: Array[SectionData], objOutArray: Array) -> void:
	var dicTemp := {}
	for objSection in objFromArray:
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
