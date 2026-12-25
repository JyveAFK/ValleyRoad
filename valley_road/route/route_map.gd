class_name RouteMap
extends RefCounted
## The seeded "noise / gradient map" for the route network. Section k on a path reads the map at
## (lateral, k), where lateral is the sum of the fork choices so far (left -1, right +1), so
## sibling exits read different spots. params() walks the path from section 0, because biome,
## steepness and time of day carry over from the parent section.
##
## Path bits: bit i = the exit taken at the village of section i (0 = left, 1 = right).

const GENERATOR_VERSION := 1

var intWorldSeed: int
var resSettings: GameSettings
var _dicNoise := {}
var _dicCache := {}
var _resBiomesArray: Array[BiomeDef]


func _init(intSeedValue: int, resGameSettings: GameSettings) -> void:
	intWorldSeed = intSeedValue
	resSettings = resGameSettings
	_resBiomesArray = VRBiomes.build_list(resGameSettings)
	var strChannelsArray := ["character", "width", "raised", "side", "tod", "difficulty", "asym"]
	for intIndex in strChannelsArray.size():
		var resNoise := FastNoiseLite.new()
		resNoise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		resNoise.seed = VRHash.combine([intWorldSeed, 101 + intIndex])
		resNoise.frequency = 0.23
		resNoise.fractal_octaves = 2
		_dicNoise[strChannelsArray[intIndex]] = resNoise


func biomes() -> Array[BiomeDef]:
	return _resBiomesArray


## 0..1 value of a map channel at (lateral, k).
func sample(strChannel: String, intLateral: int, intSectionIndex: int) -> float:
	var resNoise: FastNoiseLite = _dicNoise[strChannel]
	return clampf(resNoise.get_noise_2d(float(intLateral) * 1.7 + 0.31, float(intSectionIndex) * 1.7 + 0.53) * 0.85 + 0.5, 0.0, 1.0)


static func lateral_of(intSectionIndex: int, intBits: int) -> int:
	var intLat := 0
	for intIndex in intSectionIndex:
		intLat += 1 if (intBits >> intIndex) & 1 else -1
	return intLat


static func path_string(intSectionIndex: int, intBits: int) -> String:
	var strOut := ""
	for intIndex in intSectionIndex:
		strOut += "R" if (intBits >> intIndex) & 1 else "L"
	return strOut


static func code_of(intSeedValue: int, intSectionIndex: int, intBits: int) -> String:
	return "%d-%d-%s" % [intSeedValue, intSectionIndex, _b32(intBits)]


## Parses SEED-K-PATH. Returns {} if malformed.
static func parse_code(strCode: String) -> Dictionary:
	var strPartsArray := strCode.strip_edges().split("-")
	if strPartsArray.size() != 3 or not strPartsArray[0].is_valid_int() or not strPartsArray[1].is_valid_int():
		return {}
	var intBits := 0
	for strChunks in strPartsArray[2].to_upper():
		var strValue := "0123456789ABCDEFGHIJKLMNOPQRSTUV".find(strChunks)
		if strValue < 0:
			return {}
		intBits = intBits * 32 + strValue
	return {"seed": int(strPartsArray[0]), "k": int(strPartsArray[1]), "bits": intBits}


static func _b32(intValue: int) -> String:
	var strDigits := "0123456789ABCDEFGHIJKLMNOPQRSTUV"
	if intValue == 0:
		return "0"
	var strOut := ""
	while intValue > 0:
		strOut = strDigits[intValue & 31] + strOut
		intValue >>= 5
	return strOut


## Everything that decides section k on this path. Deterministic; cached.
func params(intSectionIndex: int, intBits: int) -> Dictionary:
	var strKey := "%d:%d" % [intSectionIndex, intBits & ((1 << intSectionIndex) - 1)]
	if _dicCache.has(strKey):
		return _dicCache[strKey]
	intBits = intBits & ((1 << intSectionIndex) - 1)
	var dicParams := {}
	var intLat := lateral_of(intSectionIndex, intBits)
	dicParams.k = intSectionIndex
	dicParams.bits = intBits
	dicParams.lateral = intLat
	dicParams.code = code_of(intWorldSeed, intSectionIndex, intBits)
	dicParams.path = path_string(intSectionIndex, intBits)
	dicParams.seed = VRHash.combine([intWorldSeed, intSectionIndex, intBits, GENERATOR_VERSION])
	var objRng := RandomNumberGenerator.new()
	objRng.seed = VRHash.combine([dicParams.seed, 77])
	if intSectionIndex == 0:
		dicParams.parent_biome = VRBiomes.GREEN
		dicParams.biome = VRBiomes.GREEN
		dicParams.cliffiness = 0.3
		dicParams.tier = 0 if sample("difficulty", 0, 0) < 0.5 else 1
		dicParams.time_of_day = 8.5 + sample("tod", 0, 0) * 6.0
		dicParams.exit_side = 0
	else:
		var dicParent := params(intSectionIndex - 1, intBits)
		var intChoice := (intBits >> (intSectionIndex - 1)) & 1
		dicParams.exit_side = 1 if intChoice == 0 else -1 # +1 = left exit (heading turns toward +X).
		# Tiers: the two exits of a fork, sorted so one is always harder.
		var fltDLeft := sample("difficulty", lateral_of(intSectionIndex - 1, intBits) - 1, intSectionIndex)
		var fltDRight := sample("difficulty", lateral_of(intSectionIndex - 1, intBits) + 1, intSectionIndex)
		var intEasy := 0 if minf(fltDLeft, fltDRight) < 0.55 else 1
		var intHard := clampi(maxi(intEasy + 1, 2 if maxf(fltDLeft, fltDRight) > 0.62 else intEasy + 1), 0, 2)
		var bolLeftIsHard: bool = fltDLeft > fltDRight if not is_equal_approx(fltDLeft, fltDRight) else (dicParent.seed & 1) == 0
		var bolMineHard: bool = bolLeftIsHard == (intChoice == 0)
		dicParams.tier = intHard if bolMineHard else intEasy
		dicParams.sibling_tier = intEasy if bolMineHard else intHard
		# Biome chain: stay, or move to a neighbour in the graph.
		dicParams.parent_biome = dicParent.biome
		var intB: int = dicParent.biome
		var fltChance := resSettings.fltBiomeChangeChance
		if _resBiomesArray[intB].fltChangeChance >= 0.0:
			fltChance = _resBiomesArray[intB].fltChangeChance
		if objRng.randf() < fltChance:
			var dicOptions: Dictionary = VRBiomes.neighbours(_resBiomesArray, intB)
			var fltTotal := 0.0
			for intOption in dicOptions:
				fltTotal += dicOptions[intOption]
			var fltPick := objRng.randf() * fltTotal
			for intOption in dicOptions:
				fltPick -= dicOptions[intOption]
				if fltPick <= 0.0:
					intB = intOption
					break
			dicParams.cliffiness = clampf(dicParent.cliffiness * 0.5 + objRng.randf() * 0.1, 0.0, 1.0)
		else:
			dicParams.cliffiness = clampf(dicParent.cliffiness + objRng.randf() * 0.15, 0.0, 1.0)
		dicParams.biome = intB
		var fltTodStep := (sample("tod", intLat, intSectionIndex) - 0.5) * 2.0 * resSettings.fltMaxTodStep
		dicParams.time_of_day = fposmod(dicParent.time_of_day + fltTodStep, 24.0)
	dicParams.character = clampf(sample("character", intLat, intSectionIndex) * 1.25 - 0.1 - 0.15 * float(dicParams.tier), 0.0, 1.0)
	dicParams.width_scale = lerpf(0.8, 1.25, sample("width", intLat, intSectionIndex))
	dicParams.raised_amount = clampf(sample("raised", intLat, intSectionIndex) * 1.3 - 0.35, 0.0, 1.0)
	# Twisty roads are more likely to climb and dip too (a chance, not always).
	var fltTwisty: float = 1.0 - float(dicParams.character)
	dicParams.hilliness = 0.0
	if VRHash.unit([dicParams.seed, 31]) < fltTwisty * resSettings.fltTwistyHillChance:
		dicParams.hilliness = fltTwisty * lerpf(0.6, 1.0, VRHash.unit([dicParams.seed, 32]))
		dicParams.raised_amount = maxf(dicParams.raised_amount, lerpf(0.45, 0.85, dicParams.hilliness))
	dicParams.river_side_bias = sample("side", intLat, intSectionIndex) * 2.0 - 1.0
	dicParams.asymmetry = sample("asym", intLat, intSectionIndex) * 2.0 - 1.0
	var fltTierWidth: float = resSettings.fltTierWidthScaleArray[dicParams.tier] if dicParams.tier < resSettings.fltTierWidthScaleArray.size() else 1.0
	dicParams.lane_width = 3.5 * resSettings.fltRoadWidthScale * fltTierWidth * (resSettings.fltFirstSectionWidthScale if intSectionIndex == 0 else 1.0)
	# Exits start as wide as the village road they leave (it is widened there).
	dicParams.parent_lane_width = dicParams.lane_width if intSectionIndex == 0 else float(params(intSectionIndex - 1, intBits).lane_width) * SectionGenerator.VILLAGE_WIDEN
	dicParams.road_height_min = resSettings.fltRoadHeightMin
	dicParams.road_height_max = resSettings.fltRoadHeightMax
	_apply_overrides(dicParams)
	dicParams.biome = clampi(dicParams.biome, 0, _resBiomesArray.size() - 1)
	dicParams.tier = clampi(dicParams.tier, 0, 2)
	# Difficulty level: builds up along the path (HARD +3/+4, NORMAL +1, EASY -1).
	var intMaxLevel := maxi(resSettings.intMaxDifficulty, 1)
	if intSectionIndex == 0:
		dicParams.level = clampi(resSettings.intStartDifficulty, 0, intMaxLevel)
	else:
		var intDelta := -1
		if dicParams.tier == 1:
			intDelta = 1
		elif dicParams.tier == 2:
			intDelta = 3 + (VRHash.combine([dicParams.seed, 33]) & 1)
		dicParams.level = clampi(int(params(intSectionIndex - 1, intBits).level) + intDelta, 0, intMaxLevel)
	dicParams.level_delta = 0 if intSectionIndex == 0 else int(dicParams.level) - int(params(intSectionIndex - 1, intBits).level)
	dicParams.tier_values = VRBiomes.tier_values(dicParams.tier, float(dicParams.level) / float(intMaxLevel) * resSettings.fltDifficultyEffect)
	_dicCache[strKey] = dicParams
	return dicParams


func _apply_overrides(dicParams: Dictionary) -> void:
	for resOverride in resSettings.resSectionOverridesArray:
		if resOverride == null or resOverride.intSectionIndex != dicParams.k:
			continue
		if resOverride.strPath != "" and resOverride.strPath.to_upper() != dicParams.path:
			continue
		if resOverride.fltRoadHeightMin >= 0.0:
			dicParams.road_height_min = maxf(resOverride.fltRoadHeightMin, resSettings.fltRoadHeightMin)
		if resOverride.fltRoadHeightMax >= 0.0:
			dicParams.road_height_max = minf(resOverride.fltRoadHeightMax, resSettings.fltRoadHeightMax)
		if resOverride.fltRaisedAmount >= 0.0:
			dicParams.raised_amount = resOverride.fltRaisedAmount
		if resOverride.fltCharacter >= 0.0:
			dicParams.character = resOverride.fltCharacter
		if resOverride.intBiome >= 0:
			dicParams.biome = resOverride.intBiome
		if resOverride.intTier >= 0:
			dicParams.tier = resOverride.intTier
		if resOverride.fltTimeOfDay >= 0.0:
			dicParams.time_of_day = resOverride.fltTimeOfDay
	dicParams.road_height_max = maxf(dicParams.road_height_max, dicParams.road_height_min)
