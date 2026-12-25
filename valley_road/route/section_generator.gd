class_name SectionGenerator
extends RefCounted
## (params, start point, parent end values) -> SectionData. Pure: same inputs, same output,
## on any thread. See plan.md section 4.

const EXIT_LEN := 300.0
const STUB_END := 1500.0
const VILLAGE_LEN := 600.0
const VILLAGE_WIDEN := 1.25 # Lanes are this much wider through the village (bridge to fork).
const BRIDGE_LEN := 150.0
const VILLAGE_W := 300.0
const VILLAGE_RIVER := 140.0
const W_MIN := 35.0
const W_MAX := 110.0
const MIN_RADIUS_TWISTY := 45.0
const MIN_RADIUS_STRAIGHT := 150.0
const A_LAT := 9.0
const ACCEL := 6.0
const BRAKE := 12.0
const PASS_SIGHT := 320.0
const TERRACE_SIDE := 90.0


static func generate(objMap: RouteMap, dicParams: Dictionary, vc3Start: Vector3, fltParentOffset: float) -> SectionData:
	var intT0 := Time.get_ticks_usec()
	var resSettings := objMap.resSettings
	var resBiomesArray := objMap.biomes()
	var objSection := SectionData.new()
	objSection.dicParams = dicParams
	objSection.intSectionIndex = dicParams.k
	objSection.intPathBits = dicParams.bits
	objSection.strCode = dicParams.code
	objSection.intSectionSeed = dicParams.seed
	objSection.intTier = dicParams.tier
	objSection.intLevel = dicParams.level
	objSection.dicTierValues = dicParams.tier_values
	objSection.intBiome = dicParams.biome
	objSection.intParentBiome = dicParams.parent_biome
	objSection.intExitSide = dicParams.exit_side
	objSection.fltLength = resSettings.fltSectionLength
	objSection.intSampleCount = int(round(objSection.fltLength / SectionData.DS)) + 1
	objSection.fltWaterY = 0.0
	objSection.vc3StartPos = vc3Start
	var intCount := objSection.intSampleCount
	var fltStep := SectionData.DS
	var fltL := objSection.fltLength
	var fltVillageStart := fltL - VILLAGE_LEN
	var dicTierT: Dictionary = dicParams.tier_values
	var fltCharacter: float = dicParams.character

	var intAttempt := 0
	var fltThetaArray := PackedFloat32Array()
	var vc2XzArray := PackedVector2Array()
	while true:
		var objRng := RandomNumberGenerator.new()
		objRng.seed = VRHash.combine([dicParams.seed, 1, intAttempt])
		var resNoise := FastNoiseLite.new()
		resNoise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		resNoise.seed = VRHash.combine([dicParams.seed, 2, intAttempt])
		resNoise.fractal_octaves = 2
		var fltFreq: float = lerpf(1.0 / 150.0, 1.0 / 800.0, fltCharacter) * dicTierT.twist * pow(0.8, intAttempt)
		resNoise.frequency = fltFreq
		var fltThetaMax := deg_to_rad(lerpf(75.0, 35.0, fltCharacter))
		var fltMinRadius := lerpf(MIN_RADIUS_TWISTY, MIN_RADIUS_STRAIGHT, fltCharacter)
		# Straight stretches: passing zones (from the tier) and long straights (from the character).
		var objZonesArray: Array = []
		var intNLong := int(round(fltCharacter * 3.0))
		for intZ in intNLong:
			_place_zone(objZonesArray, objRng, objRng.randf_range(800.0, 1800.0), fltVillageStart, true)
		for intZ in int(dicTierT.pass_zones):
			_place_zone(objZonesArray, objRng, objRng.randf_range(350.0, 600.0), fltVillageStart, false)
		var fltMaskArray := PackedFloat32Array()
		fltMaskArray.resize(intCount)
		for intIndex in intCount:
			var fltAlong := float(intIndex) * fltStep
			var fltZoneMask := 0.0
			for objZzArray in objZonesArray:
				fltZoneMask = maxf(fltZoneMask, smoothstep(objZzArray[0], objZzArray[0] + 100.0, fltAlong) * (1.0 - smoothstep(objZzArray[1] - 100.0, objZzArray[1], fltAlong)))
			fltMaskArray[intIndex] = fltZoneMask
		fltThetaArray.resize(intCount)
		var fltSide := float(dicParams.exit_side)
		var fltHeld := 0.0
		var fltPrevMask := 0.0
		for intIndex in intCount:
			var fltAlong := float(intIndex) * fltStep
			var fltExitTerm := fltSide * deg_to_rad(30.0) * smoothstep(0.0, 100.0, fltAlong) * (1.0 - smoothstep(STUB_END, STUB_END + 1000.0, fltAlong))
			var fltA := fltThetaMax * smoothstep(EXIT_LEN, EXIT_LEN + 300.0, fltAlong) * (1.0 - smoothstep(fltVillageStart - 400.0, fltVillageStart - 50.0, fltAlong))
			if dicParams.exit_side != 0:
				fltA = lerpf(minf(fltA, deg_to_rad(14.0)), fltA, smoothstep(STUB_END, STUB_END + 500.0, fltAlong))
			var fltNoiseValue := resNoise.get_noise_1d(fltAlong)
			fltNoiseValue = signf(fltNoiseValue) * pow(absf(fltNoiseValue) * 2.0, 0.75)
			if fltMaskArray[intIndex] > 0.0 and fltPrevMask == 0.0:
				fltHeld = fltNoiseValue
			fltPrevMask = fltMaskArray[intIndex]
			fltNoiseValue = lerpf(fltNoiseValue, fltHeld, fltMaskArray[intIndex])
			var fltTheta := fltExitTerm + fltA * fltNoiseValue
			fltThetaArray[intIndex] = deg_to_rad(80.0) * tanh(fltTheta / deg_to_rad(80.0))
		# Turn-rate limit (forward, then backward from the straight village end) so no bend is
		# tighter than min_radius, then a light smooth that keeps that limit.
		var fltRate := fltStep / fltMinRadius
		var intPinnedFrom := int((fltVillageStart + 40.0) / fltStep)
		for intIndex in range(intPinnedFrom, intCount):
			fltThetaArray[intIndex] = 0.0
		var fltForwardArray := fltThetaArray.duplicate()
		fltForwardArray[0] = 0.0
		for intIndex in range(1, intCount):
			fltForwardArray[intIndex] = fltForwardArray[intIndex - 1] + clampf(fltThetaArray[intIndex] - fltForwardArray[intIndex - 1], -fltRate, fltRate)
		fltThetaArray[intCount - 1] = 0.0
		for intIndex in range(intCount - 2, -1, -1):
			fltThetaArray[intIndex] = fltThetaArray[intIndex + 1] + clampf(fltForwardArray[intIndex] - fltThetaArray[intIndex + 1], -fltRate, fltRate)
		for intPassI in 3:
			var fltCopyArray := fltThetaArray.duplicate()
			for intIndex in range(1, intCount - 1):
				fltThetaArray[intIndex] = (fltCopyArray[intIndex - 1] + fltCopyArray[intIndex] * 2.0 + fltCopyArray[intIndex + 1]) * 0.25
		vc2XzArray.resize(intCount)
		vc2XzArray[0] = Vector2(vc3Start.x, vc3Start.z)
		for intIndex in range(1, intCount):
			var fltTheta := (fltThetaArray[intIndex - 1] + fltThetaArray[intIndex]) * 0.5
			vc2XzArray[intIndex] = vc2XzArray[intIndex - 1] + Vector2(sin(fltTheta), cos(fltTheta)) * fltStep
		objSection.objPassZonesArray = []
		objSection.objStraightsArray = []
		for objZzArray in objZonesArray:
			if objZzArray[2]:
				objSection.objStraightsArray.append([objZzArray[0], objZzArray[1]])
			else:
				objSection.objPassZonesArray.append([objZzArray[0], objZzArray[1]])
		if _separated(vc2XzArray) or intAttempt >= 7:
			break
		intAttempt += 1
	objSection.intAttempts = intAttempt + 1

	var objRng2 := RandomNumberGenerator.new()
	objRng2.seed = VRHash.combine([dicParams.seed, 3])
	var resBiome: BiomeDef = resBiomesArray[objSection.intBiome]
	var resParentB: BiomeDef = resBiomesArray[objSection.intParentBiome]

	# Valley width.
	var resWn := _noise1(VRHash.combine([dicParams.seed, 4]), 1.0 / 700.0)
	objSection.fltValleyHalfWidthArray.resize(intCount)
	for intIndex in intCount:
		var fltAlong := float(intIndex) * fltStep
		var fltBase: float = lerpf(W_MIN, W_MAX, resWn.get_noise_1d(fltAlong) * 0.5 + 0.5) * dicParams.width_scale + 15.0 * fltCharacter
		if dicParams.exit_side != 0:
			fltBase = lerpf(VILLAGE_W, fltBase, smoothstep(0.0, 400.0, fltAlong))
		fltBase = lerpf(fltBase, VILLAGE_W, smoothstep(fltL - 900.0, fltVillageStart, fltAlong))
		objSection.fltValleyHalfWidthArray[intIndex] = fltBase

	# River offset: hugs one wall or the other, crosses under the road at times, and passes
	# under the village bridge so the village sits on the far bank.
	var resOn := _noise1(VRHash.combine([dicParams.seed, 5]), 1.0 / 900.0)
	var fltREnd := 1.0 if objRng2.randf() < 0.5 else -1.0
	var fltBridge0 := fltVillageStart
	var fltBridge1 := fltVillageStart + BRIDGE_LEN
	objSection.fltRiverOffsetArray.resize(intCount)
	var fltTouch: float = float(dicParams.lane_width) * VILLAGE_WIDEN + 1.0 * resSettings.fltRoadWidthScale + 8.5
	for intIndex in intCount:
		var fltAlong := float(intIndex) * fltStep
		var fltLim := maxf(objSection.fltValleyHalfWidthArray[intIndex] - fltTouch, 0.0)
		var fltValue := clampf(resOn.get_noise_1d(fltAlong) * 1.4 + dicParams.river_side_bias * 0.35, -1.0, 1.0)
		fltValue = signf(fltValue) * pow(absf(fltValue), 0.5)
		var fltOffset := fltValue * fltLim
		if dicParams.exit_side != 0:
			fltOffset = lerpf(fltParentOffset, fltOffset, smoothstep(0.0, 300.0, fltAlong))
		fltOffset = lerpf(fltOffset, -fltREnd * VILLAGE_RIVER, smoothstep(fltVillageStart - 300.0, fltVillageStart, fltAlong))
		if fltAlong > fltBridge0:
			fltOffset = lerpf(-fltREnd * VILLAGE_RIVER, fltREnd * VILLAGE_RIVER, smoothstep(fltBridge0, fltBridge1, fltAlong))
		objSection.fltRiverOffsetArray[intIndex] = fltOffset
	objSection.fltRiverEndOffset = fltREnd * VILLAGE_RIVER

	# Cliff angles per side, from the biome and how steep this run has become.
	var resAsymNoise := _noise1(VRHash.combine([dicParams.seed, 6]), 1.0 / 2500.0)
	objSection.fltCliffLeftArray.resize(intCount)
	objSection.fltCliffRightArray.resize(intCount)
	for intIndex in intCount:
		var fltAlong := float(intIndex) * fltStep
		var fltBlend := smoothstep(0.0, 800.0, fltAlong) if objSection.intSectionIndex > 0 else 1.0
		var fltLow := lerpf(resParentB.fltCliffAngleMin, resBiome.fltCliffAngleMin, fltBlend)
		var fltHigh := lerpf(resParentB.fltCliffAngleMax, resBiome.fltCliffAngleMax, fltBlend)
		var fltBase := lerpf(fltLow, fltHigh, dicParams.cliffiness)
		var fltAsym: float = clampf(dicParams.asymmetry * 0.7 + resAsymNoise.get_noise_1d(fltAlong) * 0.6, -1.0, 1.0)
		var fltSpread := (fltHigh - fltLow) * 0.6
		objSection.fltCliffLeftArray[intIndex] = clampf(fltBase + fltAsym * fltSpread, fltLow, fltHigh)
		objSection.fltCliffRightArray[intIndex] = clampf(fltBase - fltAsym * fltSpread, fltLow, fltHigh)

	# Road height: low by default, climbing in raised stretches, level through the village.
	# Hilly (often twisty) sections change height more often.
	var resHn := _noise1(VRHash.combine([dicParams.seed, 7]), lerpf(1.0 / 1400.0, 1.0 / 550.0, float(dicParams.get("hilliness", 0.0))))
	var fltHLo: float = maxf(dicParams.road_height_min, 4.0)
	var fltHHi: float = maxf(dicParams.road_height_max, fltHLo)
	var fltVillageClear := maxf(fltHLo, 5.0)
	var fltRaisedTarget := lerpf(fltHLo, fltHHi, 0.35 + 0.65 * objRng2.randf())
	objSection.fltClearanceArray.resize(intCount)
	for intIndex in intCount:
		var fltAlong := float(intIndex) * fltStep
		var fltResult := smoothstep(1.0 - dicParams.raised_amount, 1.0 - dicParams.raised_amount + 0.25, resHn.get_noise_1d(fltAlong) * 0.5 + 0.5)
		var fltRaisedClearance := lerpf(fltHLo, fltRaisedTarget, fltResult if dicParams.raised_amount > 0.02 else 0.0)
		var fltLevel := smoothstep(EXIT_LEN, EXIT_LEN + 200.0, fltAlong) * (1.0 - smoothstep(fltVillageStart - 500.0, fltVillageStart - 150.0, fltAlong))
		objSection.fltClearanceArray[intIndex] = lerpf(fltVillageClear, fltRaisedClearance, fltLevel)
	var fltGrade := resSettings.fltMaxGrade * fltStep
	for intPassI in 2:
		if intPassI == 0:
			for intIndex in range(1, intCount):
				objSection.fltClearanceArray[intIndex] = minf(objSection.fltClearanceArray[intIndex], objSection.fltClearanceArray[intIndex - 1] + fltGrade)
		else:
			for intIndex in range(intCount - 2, -1, -1):
				objSection.fltClearanceArray[intIndex] = minf(objSection.fltClearanceArray[intIndex], objSection.fltClearanceArray[intIndex + 1] + fltGrade)
	# Round off the corners the grade limit leaves (each would be a bump): repeated moving
	# averages over about 60 m. Averaging can't steepen a slope, and the flat ends stay flat.
	_smooth(objSection.fltClearanceArray, 8, 6)

	# High road: move onto the valley wall (a shelf road) instead of standing on tall piers.
	for intIndex in intCount:
		var fltHgt := objSection.fltClearanceArray[intIndex]
		var fltShelf := smoothstep(resSettings.fltMaxPierHeight * 0.5, resSettings.fltMaxPierHeight, fltHgt)
		if fltShelf <= 0.0:
			continue
		var fltOffset := objSection.fltRiverOffsetArray[intIndex]
		var fltSgn := 1.0 if fltOffset >= 0.0 else -1.0
		var fltAngle := objSection.fltCliffLeftArray[intIndex] if fltSgn > 0.0 else objSection.fltCliffRightArray[intIndex]
		var fltWant := objSection.fltValleyHalfWidthArray[intIndex] + (fltHgt - 6.0) / tan(deg_to_rad(fltAngle)) / 0.9
		objSection.fltRiverOffsetArray[intIndex] = fltSgn * lerpf(absf(fltOffset), maxf(absf(fltOffset), fltWant), fltShelf)

	# Lane layout: three lanes on some long straights.
	objSection.fltThreeLaneArray.resize(intCount)
	for objZzArray in objSection.objStraightsArray:
		var fltLength: float = objZzArray[1] - objZzArray[0]
		if fltLength < 900.0 or objRng2.randf() > resSettings.fltPassingLaneChance:
			continue
		var fltAlong0: float = objZzArray[0] + 60.0
		var fltAlong1: float = objZzArray[1] - 210.0
		objSection.objLaneZonesArray.append([fltAlong0, fltAlong1])
		for intIndex in intCount:
			var fltAlong := float(intIndex) * fltStep
			objSection.fltThreeLaneArray[intIndex] = maxf(objSection.fltThreeLaneArray[intIndex], smoothstep(fltAlong0, fltAlong0 + 120.0, fltAlong) * (1.0 - smoothstep(fltAlong1 - 120.0, fltAlong1, fltAlong)))

	# Frames, deck heights, river points.
	objSection.vc3PosArray.resize(intCount)
	objSection.fltHeadingArray = fltThetaArray
	objSection.vc3TangentArray.resize(intCount)
	objSection.vc3RightArray.resize(intCount)
	objSection.fltRollArray.resize(intCount)
	objSection.fltCurvatureArray.resize(intCount)
	objSection.vc2RiverArray.resize(intCount)
	objSection.fltHalfWidthArray.resize(intCount)
	objSection.fltLaneWidthArray.resize(intCount)
	for intIndex in intCount:
		var fltTheta := fltThetaArray[intIndex]
		var vc3Tangent := Vector3(sin(fltTheta), 0.0, cos(fltTheta))
		var vc3Right := Vector3(-cos(fltTheta), 0.0, sin(fltTheta))
		objSection.vc3TangentArray[intIndex] = vc3Tangent
		objSection.vc3RightArray[intIndex] = vc3Right
		objSection.vc3PosArray[intIndex] = Vector3(vc2XzArray[intIndex].x, objSection.fltWaterY + objSection.fltClearanceArray[intIndex], vc2XzArray[intIndex].y)
		var vc2R2 := Vector2(vc2XzArray[intIndex].x + vc3Right.x * objSection.fltRiverOffsetArray[intIndex], vc2XzArray[intIndex].y + vc3Right.z * objSection.fltRiverOffsetArray[intIndex])
		objSection.vc2RiverArray[intIndex] = vc2R2
		var fltAt := float(intIndex) * SectionData.DS
		var fltLane: float = dicParams.lane_width if objSection.intSectionIndex == 0 else lerpf(dicParams.parent_lane_width, dicParams.lane_width, smoothstep(0.0, 250.0, fltAt))
		fltLane *= lerpf(1.0, VILLAGE_WIDEN, smoothstep(fltVillageStart - 150.0, fltVillageStart - 20.0, fltAt))
		objSection.fltLaneWidthArray[intIndex] = fltLane
		# Two lanes plus shoulders; a third (shared) lane opens on passing-lane stretches.
		objSection.fltHalfWidthArray[intIndex] = fltLane + 1.0 * resSettings.fltRoadWidthScale + 0.5 * fltLane * objSection.fltThreeLaneArray[intIndex]
	for intIndex in intCount:
		var fltA := fltThetaArray[maxi(intIndex - 1, 0)]
		var fltB := fltThetaArray[mini(intIndex + 1, intCount - 1)]
		var fltKappa := (fltB - fltA) / (fltStep * float(mini(intIndex + 1, intCount - 1) - maxi(intIndex - 1, 0)))
		objSection.fltCurvatureArray[intIndex] = fltKappa
		objSection.fltRollArray[intIndex] = clampf(-fltKappa * 400.0, -1.0, 1.0) * deg_to_rad(5.0)
	# Banking eases in and out over about 50 m instead of following each curvature step.
	_smooth(objSection.fltRollArray, 6, 4)
	objSection.vc3EndPos = objSection.vc3PosArray[intCount - 1]

	_speed_profile(objSection, minf(resSettings.fltReferenceTopSpeed, resSettings.fltTopSpeed))
	_sightlines(objSection)
	_village(objSection, fltREnd, objRng2)
	objSection.dicTrafficArray = TrafficSchedule.build(objSection, resSettings)
	objSection.build_grid()
	objSection.fltGenMs = float(Time.get_ticks_usec() - intT0) / 1000.0
	return objSection


## In-place moving average (window 2r+1 samples), repeated; the ends keep their values.
static func _smooth(fltAArray: PackedFloat32Array, intResult: int, intPasses: int) -> void:
	var intCount := fltAArray.size()
	for intPassI in intPasses:
		var fltSrcArray := fltAArray.duplicate()
		for intIndex in range(1, intCount - 1):
			var fltSum := 0.0
			for intIndexJ in range(intIndex - intResult, intIndex + intResult + 1):
				fltSum += fltSrcArray[clampi(intIndexJ, 0, intCount - 1)]
			fltAArray[intIndex] = fltSum / float(2 * intResult + 1)


static func _noise1(intSeedValue: int, fltFreq: float) -> FastNoiseLite:
	var resNz := FastNoiseLite.new()
	resNz.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	resNz.seed = intSeedValue
	resNz.frequency = fltFreq
	resNz.fractal_octaves = 2
	return resNz


static func _place_zone(objZonesArray: Array, objRng: RandomNumberGenerator, fltLength: float, fltVillageStart: float, bolIsLong: bool) -> void:
	for intTries in 40:
		var fltA := objRng.randf_range(STUB_END * 0.5 + 200.0, fltVillageStart - 500.0 - fltLength)
		if fltA < 0.0:
			return
		var bolOk := true
		for objZArray in objZonesArray:
			if fltA < objZArray[1] + 250.0 and fltA + fltLength > objZArray[0] - 250.0:
				bolOk = false
				break
		if bolOk:
			objZonesArray.append([fltA, fltA + fltLength, bolIsLong])
			return


## Road points far apart along the route must stay apart in space (no merging bends).
static func _separated(vc2XzArray: PackedVector2Array) -> bool:
	var dicBins := {}
	var intStride := 4
	for intIndex in range(0, vc2XzArray.size(), intStride):
		var vc2Key := Vector2i(int(floor(vc2XzArray[intIndex].x / 100.0)), int(floor(vc2XzArray[intIndex].y / 100.0)))
		if not dicBins.has(vc2Key):
			dicBins[vc2Key] = []
		dicBins[vc2Key].append(intIndex)
	for intIndex in range(0, vc2XzArray.size(), intStride):
		var vc2Key := Vector2i(int(floor(vc2XzArray[intIndex].x / 100.0)), int(floor(vc2XzArray[intIndex].y / 100.0)))
		for intDeltaZ in range(-1, 2):
			for intDeltaX in range(-1, 2):
				var intOtherArray = dicBins.get(vc2Key + Vector2i(intDeltaX, intDeltaZ))
				if intOtherArray == null:
					continue
				for intIndexJ in intOtherArray:
					if absi(intIndexJ - intIndex) * 4 > 400 and vc2XzArray[intIndex].distance_to(vc2XzArray[intIndexJ]) < 100.0:
						return false
	return true


static func _speed_profile(objSection: SectionData, fltTop: float) -> void:
	var intCount := objSection.intSampleCount
	objSection.fltRefSpeedArray.resize(intCount)
	for intIndex in intCount:
		var fltK := absf(objSection.fltCurvatureArray[intIndex])
		objSection.fltRefSpeedArray[intIndex] = minf(fltTop, sqrt(A_LAT / maxf(fltK, 0.00001)))
	for intIndex in range(1, intCount):
		objSection.fltRefSpeedArray[intIndex] = minf(objSection.fltRefSpeedArray[intIndex], sqrt(objSection.fltRefSpeedArray[intIndex - 1] * objSection.fltRefSpeedArray[intIndex - 1] + 2.0 * ACCEL * SectionData.DS))
	for intIndex in range(intCount - 2, -1, -1):
		objSection.fltRefSpeedArray[intIndex] = minf(objSection.fltRefSpeedArray[intIndex], sqrt(objSection.fltRefSpeedArray[intIndex + 1] * objSection.fltRefSpeedArray[intIndex + 1] + 2.0 * BRAKE * SectionData.DS))
	var fltBlend := 0.0
	for intIndex in range(1, intCount):
		fltBlend += SectionData.DS / maxf((objSection.fltRefSpeedArray[intIndex] + objSection.fltRefSpeedArray[intIndex - 1]) * 0.5, 1.0)
	objSection.fltReferenceTime = fltBlend


## How far ahead/behind you can see down the road before the valley wall blocks the view.
static func _sightlines(objSection: SectionData) -> void:
	var intCount := objSection.intSampleCount
	objSection.fltSightFwdArray.resize(intCount)
	objSection.fltSightBackArray.resize(intCount)
	objSection.intPassingArray.resize(intCount)
	var fltCap := 1200.0
	for intDir in [1, -1]:
		var intIndex := 0
		while intIndex < intCount:
			var fltDev := 0.0
			var fltLength := 0.0
			var intIndexJ := intIndex
			while true:
				intIndexJ += intDir * 2
				if intIndexJ < 0 or intIndexJ >= intCount:
					fltLength = fltCap
					break
				fltLength = absf(float(intIndexJ - intIndex)) * SectionData.DS
				fltDev = maxf(fltDev, absf(objSection.fltHeadingArray[intIndexJ] - objSection.fltHeadingArray[intIndex]))
				var fltLateral := fltLength * sin(minf(fltDev, 1.5)) * 0.5
				if fltLateral > objSection.fltValleyHalfWidthArray[intIndexJ] * 0.6 + 6.0 or fltLength >= fltCap:
					break
			for intQuery in range(intIndex, mini(intIndex + 2, intCount)):
				if intDir == 1:
					objSection.fltSightFwdArray[intQuery] = fltLength
				else:
					objSection.fltSightBackArray[intQuery] = fltLength
			intIndex += 2
	var fltVillageStart := objSection.fltLength - VILLAGE_LEN
	for intIndex in intCount:
		var fltAlong := float(intIndex) * SectionData.DS
		var bolOk := objSection.fltSightFwdArray[intIndex] >= PASS_SIGHT and fltAlong < fltVillageStart - 100.0 and fltAlong > 150.0 and objSection.fltThreeLaneArray[intIndex] < 0.01
		objSection.intPassingArray[intIndex] = 1 if bolOk else 0


## Bridge, checkpoint gate, terrace with buildings, repair bay, fork. All in the final straight.
static func _village(objSection: SectionData, fltREnd: float, objRng: RandomNumberGenerator) -> void:
	var fltL := objSection.fltLength
	var fltVs := fltL - VILLAGE_LEN
	var fltGateS := fltVs + BRIDGE_LEN
	var vc3End := objSection.vc3EndPos
	# Village straight runs along +Z; right = -X. The river ends up on side r_end (along right).
	var vc3Right := Vector3(-1.0, 0.0, 0.0)
	var fltTerraceDir := -fltREnd # The terrace (village) is on the other side of the road.
	var fltTerraceY := objSection.fltWaterY + objSection.fltClearanceArray[objSection.intSampleCount - 1] - 0.3
	var fltZ0 := vc3End.z - (fltL - fltGateS)
	var fltZ1 := vc3End.z + 45.0
	var fltLatA := fltTerraceDir * TERRACE_SIDE
	var fltHalf := objSection.fltHalfWidthArray[objSection.intSampleCount - 1] # Road half width here.
	var fltLatB := -fltTerraceDir * (fltHalf + 9.5)
	var fltXA := vc3End.x + vc3Right.x * fltLatA
	var fltXB := vc3End.x + vc3Right.x * fltLatB
	var objRect := Rect2(Vector2(minf(fltXA, fltXB), fltZ0), Vector2(absf(fltXA - fltXB), fltZ1 - fltZ0))
	var dicBuildingsArray: Array = []
	var fltBayS := fltGateS + 120.0 + objRng.randf() * 150.0
	var fltBaySide := fltTerraceDir if objRng.randf() < 0.75 else fltTerraceDir # Bay on the terrace side.
	var intLotCount := 4 + objRng.randi() % 7
	for intB in intLotCount:
		var fltAlong := fltGateS + 40.0 + objRng.randf() * (fltL - fltGateS - 80.0)
		if absf(fltAlong - fltBayS) < 30.0:
			continue
		var bolOnTerrace := objRng.randf() < 0.8
		var fltLat := (fltTerraceDir if bolOnTerrace else -fltTerraceDir) * (fltHalf + 6.5 + objRng.randf() * (24.0 if bolOnTerrace else 0.5))
		if not bolOnTerrace:
			fltLat = -fltTerraceDir * (fltHalf + 6.0)
		var vc3Size := Vector3(6.0 + objRng.randf() * 6.0, 4.0 + objRng.randf() * 5.0, 6.0 + objRng.randf() * 8.0)
		if not bolOnTerrace:
			vc3Size = Vector3(3.0, 3.0, 3.0 + objRng.randf() * 3.0)
		dicBuildingsArray.append({"s": fltAlong, "lat": fltLat, "size": vc3Size, "kind": objRng.randi() % 3, "terrace": bolOnTerrace})
	objSection.dicVillage = {
		"bridge0": fltVs, "bridge1": fltGateS, "gate_s": fltGateS, "terrace_rect": objRect, "terrace_y": fltTerraceY,
		"terrace_dir": fltTerraceDir, "buildings": dicBuildingsArray, "bay_s": fltBayS, "bay_side": fltBaySide,
		"bay_lat": fltBaySide * (fltHalf + 7.0), "road_half": fltHalf, "bay_size": Vector2(12.0, 30.0), "fork_s": fltL,
		"exit_gate_s": fltL - 40.0,
		"river_side": fltREnd,
	}
