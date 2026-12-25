class_name SectionData
extends RefCounted
## One generated section: sampled road, river and valley arrays in world coordinates, plus the
## village and traffic plan. Immutable after SectionGenerator finishes, so any thread may read it.

const DS := 4.0 # Metres between samples.
const GRID := 32.0 # Metres between distance-grid nodes.
const R_CAP := 1200.0 # Valley distance is clamped here (far terrain is plain mountains).
const RIVER_STRIDE := 4 # River/valley samples used for distances: every 16 m.
const RIVER_FINE := 2 # Step for the exact search near the river edge: every 8 m.
const ROAD_STAMP := 96.0

var dicParams: Dictionary
var intSectionIndex: int
var intPathBits: int
var strCode: String
var intSectionSeed: int
var intTier: int
var intLevel: int # Difficulty level (0..GameSettings.intMaxDifficulty).
var dicTierValues: Dictionary # VRBiomes.TIERS row scaled by the difficulty level.
var intBiome: int
var intParentBiome: int
var fltLength: float
var intSampleCount: int

var vc3PosArray := PackedVector3Array() # Road centre (y = deck height).
var fltHeadingArray := PackedFloat32Array() # Radians, 0 = +Z, positive turns toward +X.
var vc3TangentArray := PackedVector3Array()
var vc3RightArray := PackedVector3Array() # Right-hand side of the road when driving forward.
var fltRollArray := PackedFloat32Array()
var fltValleyHalfWidthArray := PackedFloat32Array() # Valley half-width around the river centre.
var vc2RiverArray := PackedVector2Array() # River centre x/z.
var fltRiverOffsetArray := PackedFloat32Array() # Signed river offset along `right`.
var fltClearanceArray := PackedFloat32Array() # Deck height above water.
var fltCliffLeftArray := PackedFloat32Array() # Degrees, wall on the river's left.
var fltCliffRightArray := PackedFloat32Array()
var fltThreeLaneArray := PackedFloat32Array() # 0 = two lanes, 1 = three lanes (tapers between).
var fltHalfWidthArray := PackedFloat32Array()
var fltLaneWidthArray := PackedFloat32Array() # Width of one lane (eases from the parent's at the start).
var fltRefSpeedArray := PackedFloat32Array()
var fltSightFwdArray := PackedFloat32Array()
var fltSightBackArray := PackedFloat32Array()
var intPassingArray := PackedByteArray()
var fltCurvatureArray := PackedFloat32Array()

var fltReferenceTime := 0.0
var fltWaterY := 0.0
var vc3StartPos := Vector3.ZERO
var vc3EndPos := Vector3.ZERO
var fltRiverEndOffset := 0.0
var intExitSide := 0
var objPassZonesArray: Array = [] # [s0, s1]
var objStraightsArray: Array = [] # [s0, s1]
var objLaneZonesArray: Array = [] # [s0, s1] three-lane stretches
var dicVillage := {}
var dicTrafficArray: Array = []
var intAttempts := 1
var fltGenMs := 0.0

# Distance grid (built by build_grid()).
var vc2GridOrigin := Vector2.ZERO
var intGridW := 0
var intGridH := 0
var intGridRiverArray := PackedInt32Array() # nearest river sample index (full-res index), -1 none
var intGridRoadArray := PackedInt32Array() # nearest road sample index near the road, -1 far
var fltGridDistArray := PackedFloat32Array() # exact valley distance at each node
var objBounds := Rect2()
var objTightBounds := Rect2()


func s_of(intIndex: int) -> float:
	return float(intIndex) * DS


func index_at(fltAlong: float) -> int:
	return clampi(int(round(fltAlong / DS)), 0, intSampleCount - 1)


## Interpolated road frame at arc length s: {pos, tangent, right, roll, half_width, lanes3}.
func frame(fltAlong: float) -> Dictionary:
	var fltFraction := clampf(fltAlong / DS, 0.0, float(intSampleCount - 1))
	var intIndex := mini(int(fltFraction), intSampleCount - 2)
	var fltBlend := fltFraction - float(intIndex)
	return {
		"pos": vc3PosArray[intIndex].lerp(vc3PosArray[intIndex + 1], fltBlend),
		"tangent": vc3TangentArray[intIndex].lerp(vc3TangentArray[intIndex + 1], fltBlend).normalized(),
		"right": vc3RightArray[intIndex].lerp(vc3RightArray[intIndex + 1], fltBlend).normalized(),
		"roll": lerpf(fltRollArray[intIndex], fltRollArray[intIndex + 1], fltBlend),
		"half_width": lerpf(fltHalfWidthArray[intIndex], fltHalfWidthArray[intIndex + 1], fltBlend),
		"lane_width": lerpf(fltLaneWidthArray[intIndex], fltLaneWidthArray[intIndex + 1], fltBlend),
		"lanes3": lerpf(fltThreeLaneArray[intIndex], fltThreeLaneArray[intIndex + 1], fltBlend),
		"ref_speed": lerpf(fltRefSpeedArray[intIndex], fltRefSpeedArray[intIndex + 1], fltBlend),
	}


## Road gradient at arc length s, driving forward (rise over run: 0.07 = 7 % uphill).
func grade_at(fltAlong: float) -> float:
	var fltA: float = frame(maxf(fltAlong - 3.0, 0.0)).pos.y
	var fltB: float = frame(minf(fltAlong + 3.0, fltLength)).pos.y
	return (fltB - fltA) / 6.0


## Builds the coarse grid of nearest-sample indices used by RouteField queries.
func build_grid() -> void:
	var vc2Low := Vector2(INF, INF)
	var vc2High := Vector2(-INF, -INF)
	for intIndex in intSampleCount:
		var vc2Result := vc2RiverArray[intIndex]
		var fltMargin := fltValleyHalfWidthArray[intIndex]
		vc2Low = Vector2(minf(vc2Low.x, minf(vc2Result.x - fltMargin, vc3PosArray[intIndex].x)), minf(vc2Low.y, minf(vc2Result.y - fltMargin, vc3PosArray[intIndex].z)))
		vc2High = Vector2(maxf(vc2High.x, maxf(vc2Result.x + fltMargin, vc3PosArray[intIndex].x)), maxf(vc2High.y, maxf(vc2Result.y + fltMargin, vc3PosArray[intIndex].z)))
	objTightBounds = Rect2(vc2Low, vc2High - vc2Low)
	var fltMargin2 := R_CAP + 50.0
	vc2Low -= Vector2(fltMargin2, fltMargin2)
	vc2High += Vector2(fltMargin2, fltMargin2)
	vc2GridOrigin = vc2Low
	intGridW = int(ceil((vc2High.x - vc2Low.x) / GRID)) + 1
	intGridH = int(ceil((vc2High.y - vc2Low.y) / GRID)) + 1
	objBounds = Rect2(vc2Low, Vector2(float(intGridW - 1), float(intGridH - 1)) * GRID)
	var intCount := intGridW * intGridH
	intGridRiverArray.resize(intCount)
	intGridRiverArray.fill(-1)
	intGridRoadArray.resize(intCount)
	intGridRoadArray.fill(-1)
	var fltBestArray := PackedFloat32Array()
	fltBestArray.resize(intCount)
	fltBestArray.fill(INF)
	var fltRoadBestArray := PackedFloat32Array()
	fltRoadBestArray.resize(intCount)
	fltRoadBestArray.fill(INF)
	# Stamp exact distances near every sample.
	var intIndex := 0
	while intIndex < intSampleCount:
		var vc2Result := vc2RiverArray[intIndex]
		var fltReach := fltValleyHalfWidthArray[intIndex] + GRID * 2.0
		_stamp(vc2Result, fltReach, intIndex, fltBestArray, intGridRiverArray, true)
		var vc2Point := Vector2(vc3PosArray[intIndex].x, vc3PosArray[intIndex].z)
		_stamp(vc2Point, ROAD_STAMP, intIndex, fltRoadBestArray, intGridRoadArray, false)
		intIndex += RIVER_STRIDE
	# Propagate nearest river sample (two raster passes, exact distance to the candidate).
	for intPassI in 2:
		var intY0 := 0 if intPassI == 0 else intGridH - 1
		var intY1 := intGridH if intPassI == 0 else -1
		var intDeltaY := 1 if intPassI == 0 else -1
		var objNbsArray: Array = [[-intDeltaY, 0], [0, -intDeltaY], [-intDeltaY, -intDeltaY], [intDeltaY, -intDeltaY]]
		var intY := intY0
		while intY != intY1:
			var intX0 := 0 if intPassI == 0 else intGridW - 1
			var intX1 := intGridW if intPassI == 0 else -1
			var intX := intX0
			while intX != intX1:
				var intIdx := intY * intGridW + intX
				var vc2Node := vc2GridOrigin + Vector2(float(intX), float(intY)) * GRID
				for objNeighbourArray in objNbsArray:
					var intNeighbourX: int = intX + objNeighbourArray[0]
					var intNeighbourY: int = intY + objNeighbourArray[1]
					if intNeighbourX < 0 or intNeighbourY < 0 or intNeighbourX >= intGridW or intNeighbourY >= intGridH:
						continue
					var intCand := intGridRiverArray[intNeighbourY * intGridW + intNeighbourX]
					if intCand < 0 or intCand == intGridRiverArray[intIdx]:
						continue
					var fltDist := vc2Node.distance_to(vc2RiverArray[intCand]) - fltValleyHalfWidthArray[intCand]
					if fltDist < fltBestArray[intIdx]:
						fltBestArray[intIdx] = fltDist
						intGridRiverArray[intIdx] = intCand
				intX += intDeltaY
			intY += intDeltaY
	fltGridDistArray = fltBestArray


func _stamp(vc2Centre: Vector2, fltReach: float, intSample: int, fltBestArray: PackedFloat32Array, intOutArray: PackedInt32Array, bolRiverMode: bool) -> void:
	var intX0 := maxi(int(floor((vc2Centre.x - fltReach - vc2GridOrigin.x) / GRID)), 0)
	var intX1 := mini(int(ceil((vc2Centre.x + fltReach - vc2GridOrigin.x) / GRID)), intGridW - 1)
	var intY0 := maxi(int(floor((vc2Centre.y - fltReach - vc2GridOrigin.y) / GRID)), 0)
	var intY1 := mini(int(ceil((vc2Centre.y + fltReach - vc2GridOrigin.y) / GRID)), intGridH - 1)
	for intY in range(intY0, intY1 + 1):
		for intX in range(intX0, intX1 + 1):
			var vc2Node := vc2GridOrigin + Vector2(float(intX), float(intY)) * GRID
			var fltDist := vc2Node.distance_to(vc2Centre)
			if bolRiverMode:
				fltDist -= fltValleyHalfWidthArray[intSample]
			elif fltDist > fltReach:
				continue
			var intIndex := intY * intGridW + intX
			if fltDist < fltBestArray[intIndex]:
				fltBestArray[intIndex] = fltDist
				intOutArray[intIndex] = intSample


## Signed valley distance at a world point (negative inside the river corridor) in x, and the index of
## the nearest river sample in y. Returns (R_CAP, -1) outside the grid.
func valley_query(fltX: float, fltZ: float, bolGridOnly := false) -> Vector2:
	if not objBounds.has_point(Vector2(fltX, fltZ)):
		return Vector2(R_CAP, -1.0)
	var fltGridX := (fltX - vc2GridOrigin.x) / GRID
	var fltGridZ := (fltZ - vc2GridOrigin.y) / GRID
	var intCellX := clampi(int(fltGridX), 0, intGridW - 2)
	var intCellZ := clampi(int(fltGridZ), 0, intGridH - 2)
	var fltFracX := clampf(fltGridX - float(intCellX), 0.0, 1.0)
	var fltFracZ := clampf(fltGridZ - float(intCellZ), 0.0, 1.0)
	var intNode0 := intCellZ * intGridW + intCellX
	var fltDist := lerpf(lerpf(fltGridDistArray[intNode0], fltGridDistArray[intNode0 + 1], fltFracX), lerpf(fltGridDistArray[intNode0 + intGridW], fltGridDistArray[intNode0 + intGridW + 1], fltFracX), fltFracZ)
	var intNearNode := intNode0 + (1 if fltFracX > 0.5 else 0) + (intGridW if fltFracZ > 0.5 else 0)
	var intNearI := intGridRiverArray[intNearNode]
	if intNearI < 0:
		return Vector2(R_CAP, -1.0)
	if bolGridOnly or fltDist < -45.0 or fltDist > 140.0:
		# Far from the river edge: the grid is accurate enough (water bottom or mountainside).
		return Vector2(minf(fltDist, R_CAP), float(intNearI))
	# Near the edge: exact distance to the nearby samples.
	var vc2Point := Vector2(fltX, fltZ)
	var fltBest := INF
	var intBestI := -1
	var intSeen := -999999
	for intCorner in 4:
		var intCand := intGridRiverArray[intNode0 + (intCorner & 1) + (intGridW if intCorner >= 2 else 0)]
		if intCand < 0 or intCand == intSeen:
			continue
		intSeen = intCand
		var intIndexJ := maxi(intCand - RIVER_STRIDE * 2, 0)
		var intIndexJ1 := mini(intCand + RIVER_STRIDE * 2, intSampleCount - 1)
		while intIndexJ <= intIndexJ1:
			var fltDistSq := vc2Point.distance_to(vc2RiverArray[intIndexJ]) - fltValleyHalfWidthArray[intIndexJ]
			if fltDistSq < fltBest:
				fltBest = fltDistSq
				intBestI = intIndexJ
			intIndexJ += RIVER_FINE
	return Vector2(minf(fltBest, R_CAP), float(intBestI)) if intBestI >= 0 else Vector2(R_CAP, -1.0)


## True if road_query() can find the road from somewhere in this area.
func has_road_near(rctArea: Rect2) -> bool:
	var rctGrown := rctArea.grow(GRID * 2.0)
	if not objTightBounds.grow(ROAD_STAMP).intersects(rctGrown):
		return false
	var intX0 := clampi(floori((rctGrown.position.x - vc2GridOrigin.x) / GRID), 0, intGridW - 1)
	var intX1 := clampi(ceili((rctGrown.end.x - vc2GridOrigin.x) / GRID), 0, intGridW - 1)
	var intY0 := clampi(floori((rctGrown.position.y - vc2GridOrigin.y) / GRID), 0, intGridH - 1)
	var intY1 := clampi(ceili((rctGrown.end.y - vc2GridOrigin.y) / GRID), 0, intGridH - 1)
	for intY in range(intY0, intY1 + 1):
		for intX in range(intX0, intX1 + 1):
			if intGridRoadArray[intY * intGridW + intX] >= 0:
				return true
	return false


## Distance to the road centreline and deck height there, if the point is near the road.
## out.near = false when farther than about ROAD_STAMP.
func road_query(fltX: float, fltZ: float, dicOut: Dictionary) -> void:
	dicOut.near = false
	if not objTightBounds.grow(ROAD_STAMP).has_point(Vector2(fltX, fltZ)):
		return
	var fltGridX := (fltX - vc2GridOrigin.x) / GRID
	var fltGridZ := (fltZ - vc2GridOrigin.y) / GRID
	var intCellX := clampi(int(round(fltGridX)), 0, intGridW - 1)
	var intCellZ := clampi(int(round(fltGridZ)), 0, intGridH - 1)
	var intCand := intGridRoadArray[intCellZ * intGridW + intCellX]
	if intCand < 0:
		for intCorner in 4:
			var intJx := clampi(int(fltGridX) + (intCorner & 1), 0, intGridW - 1)
			var intJz := clampi(int(fltGridZ) + (intCorner >> 1), 0, intGridH - 1)
			intCand = intGridRoadArray[intJz * intGridW + intJx]
			if intCand >= 0:
				break
	if intCand < 0:
		return
	# Nearest sample (cheap 2D distances), then the two segments beside it.
	var vc2P2 := Vector2(fltX, fltZ)
	var intNearJ := intCand
	var fltNearD := INF
	var intIndexJ := maxi(intCand - 10, 0)
	var intJEnd := mini(intCand + 10, intSampleCount - 1)
	while intIndexJ <= intJEnd:
		var fltDistSq := vc2P2.distance_squared_to(Vector2(vc3PosArray[intIndexJ].x, vc3PosArray[intIndexJ].z))
		if fltDistSq < fltNearD:
			fltNearD = fltDistSq
			intNearJ = intIndexJ
		intIndexJ += 2
	var intLow := maxi(intNearJ - 2, 0)
	var intHigh := mini(intNearJ + 2, intSampleCount - 1)
	var fltBest := INF
	var fltBestY := 0.0
	var intBestI := 0
	var fltBestT := 0.0
	for intSeg in range(intLow, intHigh):
		var fltAx := vc3PosArray[intSeg].x
		var fltAz := vc3PosArray[intSeg].z
		var fltBx := vc3PosArray[intSeg + 1].x - fltAx
		var fltBz := vc3PosArray[intSeg + 1].z - fltAz
		var fltBlend := clampf(((fltX - fltAx) * fltBx + (fltZ - fltAz) * fltBz) / maxf(fltBx * fltBx + fltBz * fltBz, 0.0001), 0.0, 1.0)
		var fltEx := fltX - (fltAx + fltBx * fltBlend)
		var fltEz := fltZ - (fltAz + fltBz * fltBlend)
		var fltDist := sqrt(fltEx * fltEx + fltEz * fltEz)
		if fltDist < fltBest:
			fltBest = fltDist
			fltBestY = lerpf(vc3PosArray[intSeg].y, vc3PosArray[intSeg + 1].y, fltBlend)
			intBestI = intSeg
			fltBestT = fltBlend
	dicOut.near = true
	dicOut.d = fltBest
	dicOut.y = fltBestY
	dicOut.i = intBestI
	dicOut.s = (float(intBestI) + fltBestT) * DS
	dicOut.half = lerpf(fltHalfWidthArray[intBestI], fltHalfWidthArray[mini(intBestI + 1, intSampleCount - 1)], fltBestT)


## Arc length and signed lateral offset (positive = right of centre) of a point, searching
## near hint_s (pass a negative hint for a full search).
func project(vc3Point: Vector3, fltHintS: float) -> Vector2:
	var intIndex0 := 0
	var intIndex1 := intSampleCount - 2
	if fltHintS >= 0.0:
		var intHigh := index_at(fltHintS)
		intIndex0 = maxi(intHigh - 60, 0)
		intIndex1 = mini(intHigh + 60, intSampleCount - 2)
	var fltBest := INF
	var fltBestS := 0.0
	var fltBestLat := 0.0
	var intStep := 1 if fltHintS >= 0.0 else 4
	var intIndex := intIndex0
	while intIndex <= intIndex1:
		var vc3A := Vector3(vc3PosArray[intIndex].x, 0.0, vc3PosArray[intIndex].z)
		var vc3B := Vector3(vc3PosArray[intIndex + 1].x, 0.0, vc3PosArray[intIndex + 1].z)
		var vc3Ab := vc3B - vc3A
		var vc3Query := Vector3(vc3Point.x, 0.0, vc3Point.z)
		var fltBlend := clampf((vc3Query - vc3A).dot(vc3Ab) / maxf(vc3Ab.length_squared(), 0.0001), 0.0, 1.0)
		var vc3Centre := vc3A + vc3Ab * fltBlend
		var fltDist := vc3Query.distance_to(vc3Centre)
		if fltDist < fltBest:
			fltBest = fltDist
			fltBestS = (float(intIndex) + fltBlend) * DS
			fltBestLat = (vc3Query - vc3Centre).dot(vc3RightArray[intIndex])
		intIndex += intStep
	if intStep > 1:
		return project(vc3Point, fltBestS)
	return Vector2(fltBestS, fltBestLat)
