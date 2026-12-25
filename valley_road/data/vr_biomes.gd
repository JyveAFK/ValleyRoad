class_name VRBiomes
extends RefCounted
## Built-in biome definitions, the biome graph and tier tables.

const GREEN := 0
const SNOW := 1
const DESERT := 2
const GRANITE := 3
const BASALT := 4
const COUNT := 5 # Built-in biomes.
const MAX_BIOMES := 8 # Terrain vertices carry 8 biome weights (CUSTOM0 + CUSTOM1).
const NAMES := ["Green valley", "Snow", "Desert", "Granite", "Basalt"]

## Neighbours a biome can change to, with weights. No green<->snow, no desert<->snow.
const GRAPH := {
	GREEN: {GRANITE: 0.5, DESERT: 0.3, BASALT: 0.2},
	GRANITE: {GREEN: 0.3, SNOW: 0.4, BASALT: 0.3},
	SNOW: {GRANITE: 0.6, BASALT: 0.4},
	DESERT: {GREEN: 0.5, BASALT: 0.5},
	BASALT: {GREEN: 0.3, GRANITE: 0.3, DESERT: 0.2, SNOW: 0.2},
}

const TIER_NAMES := ["EASY", "NORMAL", "HARD"]
## Per tier: twistiness factor, traffic density, fast-car share, passing zones, time factor,
## chance an oncoming car uses the shared centre lane.
const TIERS := [
	{"twist": 0.85, "traffic": 0.6, "fast": 0.2, "pass_zones": 4, "time": 1.25, "centre_lane": 0.15},
	{"twist": 1.0, "traffic": 1.0, "fast": 0.35, "pass_zones": 3, "time": 1.15, "centre_lane": 0.35},
	{"twist": 1.2, "traffic": 1.5, "fast": 0.5, "pass_zones": 2, "time": 1.10, "centre_lane": 0.6},
]


## The tier table scaled by the difficulty level (fltLevel 0..1 of the maximum).
static func tier_values(intTier: int, fltLevel: float) -> Dictionary:
	var dicOut: Dictionary = TIERS[clampi(intTier, 0, TIERS.size() - 1)].duplicate()
	var fltD := maxf(fltLevel, 0.0)
	dicOut.twist = float(dicOut.twist) * (1.0 + 0.3 * fltD)
	dicOut.traffic = float(dicOut.traffic) * (1.0 + 0.8 * fltD)
	dicOut.fast = minf(float(dicOut.fast) + 0.25 * fltD, 0.8)
	dicOut.centre_lane = minf(float(dicOut.centre_lane) + 0.25 * fltD, 0.9)
	dicOut.time = float(dicOut.time) * lerpf(1.0, 0.92, clampf(fltD, 0.0, 1.0))
	dicOut.pass_zones = maxi(int(dicOut.pass_zones) - int(round(fltD)), 1)
	return dicOut


## The biome list for a game: the five built-in biomes, with any GameSettings.resBiomesArray entry
## either replacing a built-in (intReplaces 0..4) or added after them (intReplaces -1). At most
## MAX_BIOMES; extra entries are ignored with a warning.
static func build_list(resSettings: GameSettings) -> Array[BiomeDef]:
	var resListArray := defaults()
	for resExtra in resSettings.resBiomesArray:
		if resExtra == null:
			continue
		if resExtra.intReplaces >= 0 and resExtra.intReplaces < resListArray.size():
			resListArray[resExtra.intReplaces] = resExtra
		elif resListArray.size() < MAX_BIOMES:
			resListArray.append(resExtra)
		else:
			push_warning("Valley Road: more than %d biomes; '%s' is ignored." % [MAX_BIOMES, resExtra.strName])
	return resListArray


static func name_of(resDefsArray: Array[BiomeDef], intIndex: int) -> String:
	if intIndex >= 0 and intIndex < resDefsArray.size() and resDefsArray[intIndex].strName != "":
		return resDefsArray[intIndex].strName
	return "Biome %d" % intIndex


## Where a biome can change to: {index: weight}. A link listed by either biome counts both ways.
static func neighbours(resDefsArray: Array[BiomeDef], intIndex: int) -> Dictionary:
	var dicOut := {}
	var resOwn := resDefsArray[intIndex]
	for intK in resOwn.intNeighboursArray.size():
		var intTo := resOwn.intNeighboursArray[intK]
		if intTo >= 0 and intTo < resDefsArray.size() and intTo != intIndex:
			dicOut[intTo] = resOwn.fltNeighbourWeightsArray[intK] if intK < resOwn.fltNeighbourWeightsArray.size() else 1.0
	for intOther in resDefsArray.size():
		if intOther == intIndex or dicOut.has(intOther):
			continue
		var resO := resDefsArray[intOther]
		var intAt := resO.intNeighboursArray.find(intIndex)
		if intAt >= 0:
			dicOut[intOther] = resO.fltNeighbourWeightsArray[intAt] if intAt < resO.fltNeighbourWeightsArray.size() else 1.0
	return dicOut


static func defaults() -> Array[BiomeDef]:
	var resOutArray: Array[BiomeDef] = []
	var resGreen := BiomeDef.new()
	resGreen.strName = NAMES[GREEN]
	resGreen.colRockColorA = Color(0.33, 0.33, 0.31)
	resGreen.colRockColorB = Color(0.50, 0.49, 0.46)
	resGreen.colGroundColor = Color(0.22, 0.40, 0.12)
	resGreen.colWaterColor = Color(0.30, 0.62, 0.52)
	resGreen.colFogTint = Color(0.78, 0.84, 0.86)
	resGreen.fltCliffAngleMin = 42.0
	resGreen.fltCliffAngleMax = 72.0
	resGreen.fltCoverSlope = 0.42
	resGreen.fltTreeDensity = 1.0
	resGreen.fltMoisture = 0.8
	resOutArray.append(resGreen)

	var resSnow := BiomeDef.new()
	resSnow.strName = NAMES[SNOW]
	resSnow.colRockColorA = Color(0.20, 0.20, 0.22)
	resSnow.colRockColorB = Color(0.34, 0.34, 0.37)
	resSnow.colGroundColor = Color(0.92, 0.94, 0.97)
	resSnow.colWaterColor = Color(0.45, 0.58, 0.66)
	resSnow.colFogTint = Color(0.86, 0.89, 0.93)
	resSnow.fltCliffAngleMin = 50.0
	resSnow.fltCliffAngleMax = 75.0
	resSnow.fltCoverSlope = 0.5
	resSnow.fltSnowAboveWater = 25.0
	resSnow.fltTreeDensity = 0.35
	resSnow.fltMoisture = 0.7
	resSnow.fltGrip = 0.7
	resSnow.fltBraking = 0.75
	resSnow.fltTrafficBend = 0.85
	resOutArray.append(resSnow)

	var resDesert := BiomeDef.new()
	resDesert.strName = NAMES[DESERT]
	resDesert.colRockColorA = Color(0.58, 0.30, 0.18)
	resDesert.colRockColorB = Color(0.78, 0.52, 0.32)
	resDesert.colGroundColor = Color(0.82, 0.64, 0.42)
	resDesert.colWaterColor = Color(0.40, 0.48, 0.30)
	resDesert.colFogTint = Color(0.90, 0.80, 0.68)
	resDesert.fltCliffAngleMin = 55.0
	resDesert.fltCliffAngleMax = 82.0
	resDesert.fltCoverSlope = 0.3
	resDesert.intProfile = BiomeDef.Profile.STRATA
	resDesert.fltTerraceStep = 22.0
	resDesert.fltTreeDensity = 0.04
	resDesert.fltMoisture = 0.18
	resOutArray.append(resDesert)

	var resGranite := BiomeDef.new()
	resGranite.strName = NAMES[GRANITE]
	resGranite.colRockColorA = Color(0.52, 0.51, 0.50)
	resGranite.colRockColorB = Color(0.70, 0.69, 0.67)
	resGranite.colGroundColor = Color(0.30, 0.38, 0.20)
	resGranite.colWaterColor = Color(0.22, 0.55, 0.58)
	resGranite.colFogTint = Color(0.80, 0.84, 0.88)
	resGranite.fltCliffAngleMin = 62.0
	resGranite.fltCliffAngleMax = 86.0
	resGranite.fltCoverSlope = 0.25
	resGranite.intProfile = BiomeDef.Profile.DOMES
	resGranite.fltTreeDensity = 0.45
	resGranite.fltMoisture = 0.65
	resOutArray.append(resGranite)

	var resB := BiomeDef.new()
	resB.strName = NAMES[BASALT]
	resB.colRockColorA = Color(0.07, 0.07, 0.08)
	resB.colRockColorB = Color(0.20, 0.20, 0.21)
	resB.colGroundColor = Color(0.20, 0.30, 0.13)
	resB.colWaterColor = Color(0.10, 0.36, 0.38)
	resB.colFogTint = Color(0.72, 0.76, 0.78)
	resB.fltCliffAngleMin = 58.0
	resB.fltCliffAngleMax = 85.0
	resB.fltCoverSlope = 0.3
	resB.intProfile = BiomeDef.Profile.COLUMNS
	resB.fltTerraceStep = 30.0
	resB.fltTreeDensity = 0.55
	resB.fltMoisture = 0.7
	resOutArray.append(resB)
	for intB in resOutArray.size():
		var dicLinks: Dictionary = GRAPH[intB]
		for intTo in dicLinks:
			resOutArray[intB].intNeighboursArray.append(intTo)
			resOutArray[intB].fltNeighbourWeightsArray.append(dicLinks[intTo])
	return resOutArray
