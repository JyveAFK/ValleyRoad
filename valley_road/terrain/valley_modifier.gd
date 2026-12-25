class_name ValleyModifier
extends NoiseTerrainModifier
## Carves the river valleys into NoiseTerrain's mountains and keeps the ground under every road.
## Plan section 5. Never uses a hard `if` on a height value: every change is faded.

var fltWaterY := 0.0
var fltMinWall := 300.0
var fltRiverDepth := 8.0
var fltBedRun := 25.0
var resBiomeDefsArray: Array[BiomeDef] = []
## Cells with a grid step above this (lod 0-1: 85 m and 43 m) use the cheap path.
const COARSE_STEP := 30.0

var _objField: RouteField
var _objMutex := Mutex.new()
var _resLedge := FastNoiseLite.new()
var _resGully := FastNoiseLite.new()
var _resRough := FastNoiseLite.new()
var _resStrata := FastNoiseLite.new()


func _init(resDefsArray: Array[BiomeDef], fltRoadHeightMax: float) -> void:
	resBiomeDefsArray = resDefsArray
	fltMinWall = maxf(300.0, fltRoadHeightMax + 80.0)
	_resLedge.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_resLedge.frequency = 1.0 / 90.0
	_resLedge.fractal_octaves = 3
	_resLedge.seed = 4242
	_resGully.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_resGully.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_resGully.frequency = 1.0 / 160.0
	_resGully.fractal_octaves = 2
	_resGully.seed = 99
	_resRough.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_resRough.frequency = 1.0 / 28.0
	_resRough.fractal_octaves = 2
	_resRough.seed = 5
	_resStrata.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_resStrata.frequency = 1.0 / 400.0
	_resStrata.seed = 777


func set_field(objFieldNow: RouteField) -> void:
	_objMutex.lock()
	_objField = objFieldNow
	_objMutex.unlock()


func get_field() -> RouteField:
	_objMutex.lock()
	var objFieldNow := _objField
	_objMutex.unlock()
	return objFieldNow


## Each cell build gets its own context: the field plus caches, so the several lookups the
## terrain makes at one point (height, moisture, tree mask, biome weights) share one query.
class Ctx:
	extends RefCounted
	var objField: RouteField
	var dicExact := {}
	var dicFar := {} # The same for lookups on a coarse grid.
	var dicCoarse := {}
	## Grid spacing of the cell being built (set on the first height call). Coarse cells
	## (far away, under the fog) skip the exact river-edge search and the road/village checks.
	var fltStep := 0.0
	## The sections whose road or village can matter to this cell (all of them for a point query).
	var objRoadSecsArray: Array[SectionData] = []
	var bolVillages := true

	func _init(objFieldNow: RouteField) -> void:
		objField = objFieldNow
		objRoadSecsArray = objFieldNow.objSectionsArray

	## Leaves out the roads and villages that are nowhere near this area.
	func limit_to(rctArea: Rect2) -> void:
		objRoadSecsArray = []
		bolVillages = false
		for objSection in objField.objSectionsArray:
			if objSection.has_road_near(rctArea):
				objRoadSecsArray.append(objSection)
			if not objSection.dicVillage.is_empty() and (objSection.dicVillage.terrace_rect as Rect2).grow(16.0).intersects(rctArea):
				bolVillages = true

	func q(fltX: float, fltZ: float, bolFar := fltStep > COARSE_STEP) -> RouteField.ValleyPoint:
		var vc2Key := Vector2(fltX, fltZ)
		var dicKnown := dicFar if bolFar else dicExact
		var objHit: RouteField.ValleyPoint = dicKnown.get(vc2Key)
		if objHit != null:
			return objHit
		var objPoint := objField.valley(fltX, fltZ, bolFar)
		if not bolFar and not objRoadSecsArray.is_empty():
			RouteField.each_road(fltX, fltZ, objRoadSecsArray, objPoint.objRoadsArray)
		if dicKnown.size() > 20000:
			dicKnown.clear()
		dicKnown[vc2Key] = objPoint
		return objPoint

	## Biome weights on a 16 m grid (they change slowly): cheap for tree squares.
	func weights(fltX: float, fltZ: float) -> PackedFloat32Array:
		if fltStep > 16.0: # The points are wider apart than that, and looked up already.
			return q(fltX, fltZ).fltWeightsArray
		var vc2Key := Vector2i(floori(fltX / 16.0), floori(fltZ / 16.0))
		var fltHitArray = dicCoarse.get(vc2Key)
		if fltHitArray != null:
			return fltHitArray
		var fltWeightsArray := objField.valley((float(vc2Key.x) + 0.5) * 16.0, (float(vc2Key.y) + 0.5) * 16.0).fltWeightsArray
		dicCoarse[vc2Key] = fltWeightsArray
		return fltWeightsArray


func snapshot() -> Variant:
	var objFieldNow := get_field()
	return Ctx.new(objFieldNow) if objFieldNow != null else null


func snapshot_for(rctArea: Rect2) -> Variant:
	var objCtx: Ctx = snapshot()
	if objCtx != null:
		objCtx.limit_to(rctArea)
	return objCtx


func uses_custom3() -> bool:
	return true


## The road clearance and the cheap path for distant cells depend on the grid spacing.
func uses_step() -> bool:
	return true


## Each builder gets its own noises: threads sharing them slow each other down.
func thread_copy() -> NoiseTerrainModifier:
	var objCopy := ValleyModifier.new(resBiomeDefsArray, 0.0)
	objCopy.fltWaterY = fltWaterY
	objCopy.fltMinWall = fltMinWall
	objCopy.fltRiverDepth = fltRiverDepth
	objCopy.fltBedRun = fltBedRun
	objCopy._objField = get_field()
	return objCopy


func modify_height(fltX: float, fltZ: float, fltHeight: float, fltStep: float, objCtx: Variant) -> float:
	if objCtx == null:
		return fltHeight
	var objCx: Ctx = objCtx
	if objCx.fltStep == 0.0:
		objCx.fltStep = fltStep
	var objFieldNow := objCx.objField
	# A cell also looks up the ground of coarser neighbours, at their spacing, to meet their edges.
	var bolFar := (fltStep if fltStep > 0.0 else objCx.fltStep) > COARSE_STEP
	var objPoint := objCx.q(fltX, fltZ, bolFar)
	var fltDist: float = objPoint.fltDist
	var fltWall := maxf(fltHeight - fltWaterY, fltMinWall)
	var fltOut: float
	if fltDist <= 0.0:
		fltOut = fltWaterY - fltRiverDepth * smoothstep(0.0, fltBedRun, -fltDist)
	else:
		var fltTn := tan(deg_to_rad(clampf(objPoint.fltAngle, 5.0, 87.0)))
		var fltCliff := fltDist * fltTn * (0.82 + 0.36 * (_resLedge.get_noise_2d(fltX, fltZ) * 0.5 + 0.5))
		# Gullies running down the walls and small-scale roughness, faded in from the water.
		var fltGully := _resGully.get_noise_2d(fltX, fltZ) * 0.5 + 0.5
		fltCliff -= fltGully * fltGully * 30.0 * smoothstep(15.0, 90.0, fltDist)
		if not bolFar:
			fltCliff += _resRough.get_noise_2d(fltX, fltZ) * 5.0 * smoothstep(2.0, 25.0, fltDist)
		fltCliff = maxf(fltCliff, fltDist * 0.3)
		fltCliff = _profile(fltCliff, objPoint.fltWeightsArray, fltX, fltZ)
		fltOut = fltWaterY + _smin(fltCliff, fltWall, 40.0)
	if bolFar:
		return fltOut
	# Village terraces: flat, raised ground for the buildings and the road.
	var vc2TerraceWy := objFieldNow.terrace(fltX, fltZ) if objCx.bolVillages else Vector2.ZERO # x = weight, y = terrace height
	if vc2TerraceWy.x > 0.0:
		fltOut = lerpf(fltOut, vc2TerraceWy.y, vc2TerraceWy.x)
	# Roads: the ground always stays below the deck, at every level of detail (no tunnels).
	for objResultArray: Array in objPoint.objRoadsArray:
		var fltDist2: float = objResultArray[0]
		var fltDeck: float = objResultArray[1]
		var fltHalf: float = objResultArray[2]
		var fltReach := fltHalf + 1.5 + 1.5 * fltStep + 1.0
		var fltGap := maxf(0.3, 0.15 * fltStep)
		var fltBlend := 1.0 - smoothstep(fltReach, fltReach + 6.0 + 2.0 * fltStep, fltDist2)
		if fltBlend > 0.0:
			var fltTarget := fltDeck - fltGap
			if fltOut > fltTarget:
				fltOut = lerpf(fltOut, fltTarget, fltBlend)
	return fltOut


## Biome wall shapes: smooth terraces for desert strata and basalt flows.
func _profile(fltCliff: float, fltWeightsArray: PackedFloat32Array, fltX: float, fltZ: float) -> float:
	var fltOut := 0.0
	for intB in fltWeightsArray.size():
		var fltWgt := fltWeightsArray[intB]
		if fltWgt <= 0.001:
			continue
		var resDef: BiomeDef = resBiomeDefsArray[intB]
		var fltValue := fltCliff
		if resDef.fltTerraceStep > 0.0 and fltCliff > 4.0:
			var fltStp := resDef.fltTerraceStep * (0.85 + 0.3 * (_resStrata.get_noise_2d(fltX, fltZ) * 0.5 + 0.5))
			var fltSteps := fltCliff / fltStp
			var fltBase := floorf(fltSteps)
			var fltFrac := fltSteps - fltBase
			var fltSharp := 0.7 if resDef.intProfile == BiomeDef.Profile.COLUMNS else 0.55
			fltValue = lerpf(fltCliff, (fltBase + smoothstep(fltSharp, 1.0, fltFrac)) * fltStp, 0.75)
		fltOut += fltValue * fltWgt
	return fltOut


static func _smin(fltA: float, fltB: float, fltK: float) -> float:
	var fltHh := clampf(0.5 + 0.5 * (fltB - fltA) / fltK, 0.0, 1.0)
	return lerpf(fltB, fltA, fltHh) - fltK * fltHh * (1.0 - fltHh)


func modify_moisture(fltX: float, fltZ: float, fltMoisture: float, objCtx: Variant) -> float:
	if objCtx == null:
		return fltMoisture
	var fltBiomeWeightsArray: PackedFloat32Array = (objCtx as Ctx).weights(fltX, fltZ)
	var fltOut := 0.0
	for intB in fltBiomeWeightsArray.size():
		fltOut += fltBiomeWeightsArray[intB] * resBiomeDefsArray[intB].fltMoisture
	return clampf(fltOut + (fltMoisture - 0.5) * 0.25, 0.0, 1.0)


func tree_mask(fltX: float, fltZ: float, objCtx: Variant) -> float:
	if objCtx == null:
		return 1.0
	var objField := (objCtx as Ctx).objField
	var fltBiomeWeightsArray: PackedFloat32Array = (objCtx as Ctx).weights(fltX, fltZ)
	var fltDensity := 0.0
	for intB in fltBiomeWeightsArray.size():
		fltDensity += fltBiomeWeightsArray[intB] * resBiomeDefsArray[intB].fltTreeDensity
	if fltDensity <= 0.01:
		return 0.0
	for objResultArray in (objCtx as Ctx).q(fltX, fltZ).objRoadsArray:
		fltDensity *= smoothstep(float(objResultArray[2]) + 6.0, float(objResultArray[2]) + 14.0, float(objResultArray[0]))
	if (objCtx as Ctx).bolVillages:
		fltDensity *= 1.0 - objField.terrace(fltX, fltZ).x
	return fltDensity


## The eight biome weights for the terrain shader, two in each number (12 bits each, which a
## float holds exactly). Unpacked in valley_terrain.gdshader.
func custom3(fltX: float, fltZ: float, objCtx: Variant) -> Color:
	if objCtx == null:
		return pack_weights(PackedFloat32Array([1.0]))
	return pack_weights((objCtx as Ctx).q(fltX, fltZ).fltWeightsArray)


static func pack_weights(fltBiomeWeightsArray: PackedFloat32Array) -> Color:
	var colOut := Color(0.0, 0.0, 0.0, 0.0)
	for intB in mini(fltBiomeWeightsArray.size(), VRBiomes.MAX_BIOMES):
		var fltValue := roundf(clampf(fltBiomeWeightsArray[intB], 0.0, 1.0) * 4095.0)
		colOut[intB >> 1] += fltValue * 4096.0 if intB & 1 else fltValue
	return colOut


static func unpack_weights(colPacked: Color) -> PackedFloat32Array:
	var fltOutArray := PackedFloat32Array()
	for intPair in 4:
		fltOutArray.append(fmod(colPacked[intPair], 4096.0) / 4095.0)
		fltOutArray.append(floorf(colPacked[intPair] / 4096.0) / 4095.0)
	return fltOutArray
