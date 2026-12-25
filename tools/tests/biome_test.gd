extends SceneTree
## Added and replaced biomes: list size, the route chain reaching an added biome, and the
## terrain functions with more than five biomes. Run:
##   godot --headless --path . -s tools/tests/biome_test.gd

func _init() -> void:
	var intFails := 0
	var resSettings := GameSettings.new()
	var resVolcanic := BiomeDef.new()
	resVolcanic.strName = "Volcanic"
	resVolcanic.intNeighboursArray = [4, 0] # basalt, green
	resVolcanic.fltNeighbourWeightsArray = [2.0, 1.0]
	resVolcanic.intProfile = BiomeDef.Profile.COLUMNS
	resVolcanic.fltTerraceStep = 25.0
	var resRedDesert := BiomeDef.new()
	resRedDesert.strName = "Red desert"
	resRedDesert.intReplaces = 2
	resRedDesert.intNeighboursArray = [0, 4]
	resSettings.resBiomesArray = [resVolcanic, resRedDesert]
	var resDefsArray := VRBiomes.build_list(resSettings)
	print("[test] biome list: %s" % ", ".join(resDefsArray.map(func(resB: BiomeDef) -> String: return resB.strName)))
	if resDefsArray.size() != 6 or resDefsArray[2].strName != "Red desert" or resDefsArray[5].strName != "Volcanic":
		print("  FAIL list")
		intFails += 1
	print("[test] green can change to: %s" % str(VRBiomes.neighbours(resDefsArray, 0)))
	print("[test] volcanic can change to: %s" % str(VRBiomes.neighbours(resDefsArray, 5)))
	# Walk random routes; count sections per biome.
	var intCountArray: Array[int] = []
	intCountArray.resize(resDefsArray.size())
	for intRun in 60:
		var objMap := RouteMap.new(300 + intRun, resSettings)
		var intBits := intRun * 7919
		for intK in 14:
			intCountArray[objMap.params(intK, intBits).biome] += 1
	print("[test] sections per biome over 60 runs x 14 sections: %s" % str(intCountArray))
	if intCountArray[5] == 0:
		print("  FAIL the added biome is never reached")
		intFails += 1
	# Terrain functions with six biomes (the reported crash).
	var resForced := GameSettings.new()
	resForced.resBiomesArray = [resVolcanic]
	var objOverride := SectionOverride.new()
	objOverride.intSectionIndex = 0
	objOverride.intBiome = 5
	resForced.resSectionOverridesArray = [objOverride]
	var objMap2 := RouteMap.new(5, resForced)
	var objSection := SectionGenerator.generate(objMap2, objMap2.params(0, 0), Vector3.ZERO, 0.0)
	var objListArray: Array[SectionData] = [objSection]
	var resDefs2 := objMap2.biomes()
	var objMod := ValleyModifier.new(resDefs2, resForced.fltRoadHeightMax)
	objMod.set_field(RouteField.new(objListArray, resDefs2, 5, 1))
	var resTerrainSettings := VRTerrain.make_settings(5)
	resTerrainSettings.modifier = objMod
	await resTerrainSettings.prepare()
	var vc3Point := objSection.vc3PosArray[600]
	var objCtx = objMod.snapshot()
	var fltHeight := resTerrainSettings.height(vc3Point.x + 200.0, vc3Point.z, 2.7, objCtx)
	var fltMoisture := resTerrainSettings.moisture(vc3Point.x + 200.0, vc3Point.z, objCtx)
	var fltWeightsArray := ValleyModifier.unpack_weights(objMod.custom3(vc3Point.x, vc3Point.z, objCtx))
	print("[test] six-biome terrain: height %.0f, moisture %.2f, weights read back from CUSTOM3 %s" % [fltHeight, fltMoisture, fltWeightsArray])
	if fltWeightsArray[5] < 0.99:
		print("  FAIL biome 5 weight lost in CUSTOM3")
		intFails += 1
	print("[test] biome_test %s (%d failures)" % ["PASSED" if intFails == 0 else "FAILED", intFails])
	quit(1 if intFails > 0 else 0)
