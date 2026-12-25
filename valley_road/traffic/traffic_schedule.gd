class_name TrafficSchedule
extends RefCounted
## Seeded list of every vehicle a section will have. Pure: same section, same plan.
## dir +1 = same direction as the player (right lane), -1 = oncoming.
## release = seconds after the player enters the section (negative = already on the road).

const SMALL := 0
const MEDIUM := 1
const BUS := 2
const TYPES := [
	{"name": "small fast car", "cruise": Vector2(30.0, 36.0), "length": 4.0, "width": 1.8, "height": 1.4, "accel": 3.5, "bend": 1.2, "mass": 1.0, "size": 1.0, "hill": 1.0},
	{"name": "medium car", "cruise": Vector2(22.0, 28.0), "length": 4.6, "width": 1.9, "height": 1.6, "accel": 2.5, "bend": 1.0, "mass": 1.4, "size": 1.3, "hill": 1.6},
	{"name": "slow bus", "cruise": Vector2(14.0, 18.0), "length": 12.0, "width": 2.5, "height": 3.2, "accel": 1.2, "bend": 0.8, "mass": 4.0, "size": 2.0, "hill": 2.6},
]


static func build(objSection: SectionData, resSettings: GameSettings) -> Array:
	var dicOutArray: Array = []
	var dicTier: Dictionary = objSection.dicTierValues
	var objRng := RandomNumberGenerator.new()
	objRng.seed = VRHash.combine([objSection.intSectionSeed, 9])
	var fltDensity: float = dicTier.traffic * resSettings.fltTrafficDensityScale
	var fltL := objSection.fltLength
	var intNSame := int(round(9.0 * fltDensity))
	var intNOncoming := int(round(14.0 * fltDensity))
	for intIndex in intNSame:
		dicOutArray.append(_vehicle(objRng, dicTier, 1, objRng.randf_range(350.0, fltL - 700.0), objRng.randf_range(-5.0, 30.0)))
	for intIndex in intNOncoming:
		dicOutArray.append(_vehicle(objRng, dicTier, -1, fltL - 40.0, objRng.randf_range(-110.0, 150.0)))
	# Deliberate meetings on three-lane stretches: a fast car stuck behind a bus, coming at you.
	for objZoneArray in objSection.objLaneZonesArray:
		if objRng.randf() < 0.35 + 0.25 * float(objSection.intTier):
			var dicBus := _vehicle(objRng, dicTier, -1, fltL - 40.0, objRng.randf_range(10.0, 90.0))
			dicBus.type = BUS
			dicBus.cruise = objRng.randf_range(14.0, 16.0)
			var dicFast := dicBus.duplicate()
			dicFast.type = SMALL
			dicFast.cruise = 34.0
			dicFast.release = dicBus.release + 1.2
			dicFast.centre_lane = true
			dicOutArray.append(dicBus)
			dicOutArray.append(dicFast)
	for intIndex in dicOutArray.size():
		dicOutArray[intIndex].id = intIndex
	return dicOutArray


static func _vehicle(objRng: RandomNumberGenerator, dicTier: Dictionary, intDir: int, fltAlong0: float, fltRelease: float) -> Dictionary:
	var fltResult := objRng.randf()
	var objType := SMALL if fltResult < dicTier.fast else (MEDIUM if fltResult < dicTier.fast + (1.0 - dicTier.fast) * 0.6 else BUS)
	var dicInfo: Dictionary = TYPES[objType]
	return {
		"type": objType, "dir": intDir, "s0": fltAlong0, "release": fltRelease,
		"cruise": objRng.randf_range(dicInfo.cruise.x, dicInfo.cruise.y),
		"centre_lane": objRng.randf() < dicTier.centre_lane,
	}
