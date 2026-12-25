extends SceneTree
## Headless route checks: determinism, chaining, bend radius, heading bounds, sibling
## separation, passing zones, reference time. Run:
##   godot --headless --path . -s tools/tests/route_test.gd -- [--count=200]

func _init() -> void:
	var intCount := 120
	for strA in OS.get_cmdline_user_args():
		if strA.begins_with("--count="):
			intCount = int(strA.trim_prefix("--count="))
	var resSettings := GameSettings.new()
	var intFails := 0
	var intT0 := Time.get_ticks_msec()
	var fltTimesArray := []
	var fltGenMsArray := []
	print("[test] route_test: %d sections" % intCount)
	for intN in intCount:
		var intSeedValue := 1000 + intN * 7919
		var objMap := RouteMap.new(intSeedValue, resSettings)
		# Walk a random path of depth 0..3 and check every section on it.
		var objRng := RandomNumberGenerator.new()
		objRng.seed = intSeedValue
		var intDepth := intN % 4
		var intBits := objRng.randi() & 7
		var vc3Start := Vector3.ZERO
		var fltOff := 0.0
		var objSection: SectionData = null
		for intIndexK in intDepth + 1:
			var dicParams := objMap.params(intIndexK, intBits)
			objSection = SectionGenerator.generate(objMap, dicParams, vc3Start, fltOff)
			fltGenMsArray.append(objSection.fltGenMs)
			vc3Start = objSection.vc3EndPos
			vc3Start.y = 0.0
			fltOff = objSection.fltRiverEndOffset
		var dicPLast := objMap.params(intDepth, intBits)
		# Determinism: a fresh map and generator give the same data.
		var objMap2 := RouteMap.new(intSeedValue, resSettings)
		var objAgain := SectionGenerator.generate(objMap2, objMap2.params(intDepth, intBits), objSection.vc3StartPos * Vector3(1, 0, 1), fltOff if intDepth == 0 else _parent_off(objMap2, intDepth, intBits))
		if objAgain.vc3PosArray != objSection.vc3PosArray or objAgain.fltRiverOffsetArray != objSection.fltRiverOffsetArray or objAgain.dicTrafficArray.size() != objSection.dicTrafficArray.size():
			print("  FAIL determinism %s" % dicPLast.code)
			intFails += 1
		# Constraints.
		var fltWorstR := INF
		var fltMaxTh := 0.0
		var bolZOk := true
		for intIndex in range(1, objSection.intSampleCount - 1):
			var fltKap := absf(objSection.fltCurvatureArray[intIndex])
			if fltKap > 0.0:
				fltWorstR = minf(fltWorstR, 1.0 / fltKap)
			fltMaxTh = maxf(fltMaxTh, absf(objSection.fltHeadingArray[intIndex]))
			if objSection.vc3PosArray[intIndex + 1].z <= objSection.vc3PosArray[intIndex].z:
				bolZOk = false
		var fltMinR := lerpf(45.0, 150.0, float(dicPLast.character)) * 0.97
		if fltWorstR < fltMinR:
			print("  FAIL radius %.1f < %.1f in %s" % [fltWorstR, fltMinR, dicPLast.code])
			intFails += 1
		if fltMaxTh > deg_to_rad(80.5) or not bolZOk:
			print("  FAIL heading %.1f deg / z increasing %s in %s" % [rad_to_deg(fltMaxTh), bolZOk, dicPLast.code])
			intFails += 1
		if absf(objSection.fltHeadingArray[objSection.intSampleCount - 1]) > 0.0001 or absf(objSection.fltHeadingArray[0]) > 0.0001:
			print("  FAIL end headings %s" % dicPLast.code)
			intFails += 1
		var fltPathLen := 0.0
		for intIndex in range(1, objSection.intSampleCount):
			fltPathLen += Vector2(objSection.vc3PosArray[intIndex].x - objSection.vc3PosArray[intIndex - 1].x, objSection.vc3PosArray[intIndex].z - objSection.vc3PosArray[intIndex - 1].z).length()
		if absf(fltPathLen - resSettings.fltSectionLength) > resSettings.fltSectionLength * 0.01:
			print("  FAIL length %.0f" % fltPathLen)
			intFails += 1
		for intIndex in objSection.intSampleCount:
			if objSection.fltClearanceArray[intIndex] < resSettings.fltRoadHeightMin - 0.01 or objSection.fltClearanceArray[intIndex] > resSettings.fltRoadHeightMax + 0.01:
				print("  FAIL clearance %.1f" % objSection.fltClearanceArray[intIndex])
				intFails += 1
				break
		fltTimesArray.append(objSection.fltReferenceTime)
		if intN < 6 or intN % 20 == 0:
			print("  %s tier %s biome %s char %.2f ref %.0f s, pass zones %d, straights %d, 3-lane %d, vehicles %d, attempts %d, %.0f ms" % [
				dicPLast.code, VRBiomes.TIER_NAMES[objSection.intTier], VRBiomes.NAMES[objSection.intBiome], dicPLast.character, objSection.fltReferenceTime,
				objSection.objPassZonesArray.size(), objSection.objStraightsArray.size(), objSection.objLaneZonesArray.size(), objSection.dicTrafficArray.size(), objSection.intAttempts, objSection.fltGenMs])
	# Sibling exits separate.
	var objMap3 := RouteMap.new(5, resSettings)
	var objParent := SectionGenerator.generate(objMap3, objMap3.params(0, 0), Vector3.ZERO, 0.0)
	var objLeft := SectionGenerator.generate(objMap3, objMap3.params(1, 0), objParent.vc3EndPos * Vector3(1, 0, 1), objParent.fltRiverEndOffset)
	var objRight := SectionGenerator.generate(objMap3, objMap3.params(1, 1), objParent.vc3EndPos * Vector3(1, 0, 1), objParent.fltRiverEndOffset)
	for fltAlong in [400.0, 800.0, 1500.0]:
		var vc3A: Vector3 = objLeft.frame(fltAlong).pos
		var vc3B: Vector3 = objRight.frame(fltAlong).pos
		print("  sibling separation at %.0f m: %.0f m (left x %.0f, right x %.0f) tiers %s/%s" % [fltAlong, Vector2(vc3A.x - vc3B.x, vc3A.z - vc3B.z).length(), vc3A.x, vc3B.x, VRBiomes.TIER_NAMES[objLeft.intTier], VRBiomes.TIER_NAMES[objRight.intTier]])
	if objLeft.frame(800.0).pos.x <= objRight.frame(800.0).pos.x:
		print("  FAIL left exit is not on the left")
		intFails += 1
	fltTimesArray.sort()
	fltGenMsArray.sort()
	print("[test] reference time min %.0f / median %.0f / max %.0f s" % [fltTimesArray[0], fltTimesArray[floori(fltTimesArray.size() / 2.0)], fltTimesArray[-1]])
	print("[test] generation ms median %.0f max %.0f" % [fltGenMsArray[floori(fltGenMsArray.size() / 2.0)], fltGenMsArray[-1]])
	print("[test] route_test %s: %d failures, %.1f s" % ["PASSED" if intFails == 0 else "FAILED", intFails, float(Time.get_ticks_msec() - intT0) / 1000.0])
	quit(1 if intFails > 0 else 0)


func _parent_off(objMap: RouteMap, intDepth: int, intBits: int) -> float:
	var vc3Start := Vector3.ZERO
	var fltOff := 0.0
	for intIndexK in intDepth:
		var objSection := SectionGenerator.generate(objMap, objMap.params(intIndexK, intBits), vc3Start, fltOff)
		vc3Start = objSection.vc3EndPos * Vector3(1, 0, 1)
		fltOff = objSection.fltRiverEndOffset
	return fltOff
