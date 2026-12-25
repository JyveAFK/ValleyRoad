class_name VRScores
extends RefCounted
## Best scores per world seed and overall, saved in user://scores.cfg (browser storage on web).
## Keys include the rules (mode, max_sections, generator version) so only like runs compare.
## Runs started from a section code are stored as practice and never count as the seed best.

const PATH := "user://scores.cfg"


static func _rules(resSettings: GameSettings) -> String:
	return "m%d_n%d_v%d" % [resSettings.intMode, resSettings.intMaxSections, RouteMap.GENERATOR_VERSION]


## Records a run. Returns {"seed_best": Dictionary, "overall_best": Dictionary, "new_seed": bool, "new_overall": bool}.
static func submit(resSettings: GameSettings, intSeedValue: int, dicRun: Dictionary, bolPractice: bool) -> Dictionary:
	var objCfg := ConfigFile.new()
	objCfg.load(PATH)
	var strRules := _rules(resSettings)
	var strSeedSection := ("practice_%s" if bolPractice else "seed_%s") % strRules
	var strSeedKey := str(intSeedValue)
	var dicSeedBest: Dictionary = objCfg.get_value(strSeedSection, strSeedKey, {})
	var dicOverall: Dictionary = objCfg.get_value("overall", strRules, {})
	var dicEntry := dicRun.duplicate()
	dicEntry.date = Time.get_datetime_string_from_system()
	var bolNewSeed := dicSeedBest.is_empty() or int(dicRun.score) > int(dicSeedBest.get("score", -1))
	var bolNewOverall := not bolPractice and (dicOverall.is_empty() or int(dicRun.score) > int(dicOverall.get("score", -1)))
	if bolNewSeed:
		objCfg.set_value(strSeedSection, strSeedKey, dicEntry)
		dicSeedBest = dicEntry
	if bolNewOverall:
		dicEntry.seed = intSeedValue
		objCfg.set_value("overall", strRules, dicEntry)
		dicOverall = dicEntry
	objCfg.save(PATH)
	return {"seed_best": dicSeedBest, "overall_best": dicOverall, "new_seed": bolNewSeed, "new_overall": bolNewOverall}
