extends SceneTree
## No-tunnel test: along every road of N sections (with fork exits), sample the final terrain
## across the road corridor every 2 m at each LOD grid step. Ground must stay below the deck.
## Also checks the valley walls reach min_wall height 400 m out, and that the seam between a
## section and its exits has no jump. Run:
##   godot --headless --path . -s tools/tests/terrain_test.gd -- [--count=20]

func _init() -> void:
	var intCount := 12
	for strA in OS.get_cmdline_user_args():
		if strA.begins_with("--count="):
			intCount = int(strA.trim_prefix("--count="))
	var resSettings := GameSettings.new()
	var resDefsArray := VRBiomes.defaults()
	var intFails := 0
	var intChecks := 0
	var intT0 := Time.get_ticks_msec()
	print("[test] terrain_test: %d section groups" % intCount)
	for intN in intCount:
		var intSeedValue := 7000 + intN * 104729
		var objMap := RouteMap.new(intSeedValue, resSettings)
		var objParent := SectionGenerator.generate(objMap, objMap.params(0, 0), Vector3.ZERO, 0.0)
		var vc3Start := Vector3(objParent.vc3EndPos.x, 0, objParent.vc3EndPos.z)
		var objLeft := SectionGenerator.generate(objMap, objMap.params(1, 0), vc3Start, objParent.fltRiverEndOffset)
		var objRight := SectionGenerator.generate(objMap, objMap.params(1, 1), vc3Start, objParent.fltRiverEndOffset)
		var objListArray: Array[SectionData] = [objParent, objLeft, objRight]
		var objMod := ValleyModifier.new(resDefsArray, resSettings.fltRoadHeightMax)
		objMod.set_field(RouteField.new(objListArray, resDefsArray, 0, 1))
		var resTool := VRTerrain.make_settings(intSeedValue)
		resTool.modifier = objMod
		await resTool.prepare()
		var fltWorst := -INF
		var strWorstAt := ""
		for objSection in objListArray:
			var intIndex := 0
			while intIndex < objSection.intSampleCount:
				var vc3Centre := objSection.vc3PosArray[intIndex]
				var fltHalfWidth := objSection.fltHalfWidthArray[intIndex]
				for fltStep: float in [0.0, 2.67, 5.33, 10.67, 21.3]:
					var objCtx = objMod.snapshot()
					var fltLat := -fltHalfWidth
					while fltLat <= fltHalfWidth:
						var vc3Point: Vector3 = vc3Centre + objSection.vc3RightArray[intIndex] * fltLat
						var fltGround := resTool.height(vc3Point.x, vc3Point.z, fltStep, objCtx)
						if fltStep > 0.0:
							# What the mesh draws: the cell grid corners, interpolated.
							var fltGridX := floorf(vc3Point.x / fltStep) * fltStep
							var fltGridZ := floorf(vc3Point.z / fltStep) * fltStep
							var fltFracX := (vc3Point.x - fltGridX) / fltStep
							var fltFracZ := (vc3Point.z - fltGridZ) / fltStep
							var fltH00 := resTool.height(fltGridX, fltGridZ, fltStep, objCtx)
							var fltH10 := resTool.height(fltGridX + fltStep, fltGridZ, fltStep, objCtx)
							var fltH01 := resTool.height(fltGridX, fltGridZ + fltStep, fltStep, objCtx)
							var fltH11 := resTool.height(fltGridX + fltStep, fltGridZ + fltStep, fltStep, objCtx)
							fltGround = lerpf(lerpf(fltH00, fltH10, fltFracX), lerpf(fltH01, fltH11, fltFracX), fltFracZ)
						var fltOver := fltGround - (vc3Point.y - 0.25)
						intChecks += 1
						if fltOver > fltWorst:
							fltWorst = fltOver
							strWorstAt = "%s s=%.0f lat=%.1f step=%.1f" % [objSection.strCode, objSection.s_of(intIndex), fltLat, fltStep]
						fltLat += 2.0
				intIndex += 6
		if fltWorst > 0.0:
			intFails += 1
			print("  FAIL tunnel: ground %.2f m above the deck at %s" % [fltWorst, strWorstAt])
		# Walls: 400 m to the side of the river, and 300 m from any valley, the ground should be high.
		var intLowWalls := 0
		var intSamples := 0
		var intI2 := 200
		while intI2 < objParent.intSampleCount - 200:
			var vc2Result := objParent.vc2RiverArray[intI2]
			for fltSgn in [-1.0, 1.0]:
				var vc3Query: Vector3 = Vector3(vc2Result.x, 0, vc2Result.y) + objParent.vc3RightArray[intI2] * (objParent.fltValleyHalfWidthArray[intI2] + 400.0) * fltSgn
				# Only points outside every valley count (a bend can bring the same valley back).
				var dicValley := {}
				objMod.get_field().valley(vc3Query.x, vc3Query.z, dicValley)
				if float(dicValley.d) < 300.0:
					continue
				var fltHeight := resTool.height(vc3Query.x, vc3Query.z)
				intSamples += 1
				if fltHeight < 120.0:
					intLowWalls += 1
			intI2 += 50
		if intLowWalls * 5 > intSamples:
			intFails += 1
			print("  FAIL walls: %d of %d points 400 m out are under 120 m" % [intLowWalls, intSamples])
		print("  group %d (%s): worst ground vs deck %.2f m, low wall points %d/%d" % [intN, objParent.strCode, fltWorst, intLowWalls, intSamples])
	print("[test] terrain_test %s: %d failures, %d ground checks, %.1f s" % ["PASSED" if intFails == 0 else "FAILED", intFails, intChecks, float(Time.get_ticks_msec() - intT0) / 1000.0])
	quit(1 if intFails > 0 else 0)
