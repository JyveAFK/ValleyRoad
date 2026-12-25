class_name LampManager
extends Node3D
## Street lamps at night: a small pool of SpotLight3Ds is moved onto the lamps nearest the car
## (favouring those ahead), so only a few real lights exist however many lamps are loaded.
## Lamps are any node in the group "vr_lamps"; meta "aim" (local Vector3) points toward the road.

const UPDATE_EVERY := 0.25
const HEAD_HEIGHT := 5.8
const MAX_RANGE := 260.0

var nodCar: Node3D
var nodAtmosphere: Atmosphere
var intMaxLights := 8
var fltLightRange := 28.0
var fltLightEnergy := 4.0
var colLight := Color(1.0, 0.86, 0.62)

var _nodLightsArray: Array[SpotLight3D] = []
var _nodTargetsArray: Array[Node3D] = []
var _fltUpdateT := 0.0
var _fltOn := 0.0


func _ready() -> void:
	for intIndex in intMaxLights:
		var nodLight := SpotLight3D.new()
		nodLight.name = "LampLight%d" % intIndex
		nodLight.spot_range = fltLightRange
		nodLight.spot_angle = 58.0
		nodLight.spot_attenuation = 0.8
		nodLight.light_color = colLight
		nodLight.shadow_enabled = false
		nodLight.visible = false
		add_child(nodLight)
		_nodLightsArray.append(nodLight)
		_nodTargetsArray.append(null)


func _process(fltDelta: float) -> void:
	if nodCar == null or nodAtmosphere == null:
		return
	# Lamps fade in at dusk and out at dawn.
	var fltWant := smoothstep(0.25, 0.55, nodAtmosphere.fltNight)
	_fltOn = move_toward(_fltOn, fltWant, fltDelta * 0.5)
	_fltUpdateT -= fltDelta
	if _fltUpdateT <= 0.0:
		_fltUpdateT = UPDATE_EVERY
		_choose()
	for intIndex in _nodLightsArray.size():
		var nodLight := _nodLightsArray[intIndex]
		var nodLamp := _nodTargetsArray[intIndex]
		if nodLamp == null or not is_instance_valid(nodLamp) or not nodLamp.is_inside_tree() or _fltOn <= 0.01:
			nodLight.visible = false
			continue
		# Follow the lamp every frame (it moves with the floating origin).
		var vc3Aim: Vector3 = nodLamp.get_meta("aim", Vector3.ZERO)
		var vc3Head := nodLamp.global_transform * Vector3(0.0, HEAD_HEIGHT, 0.0) + nodLamp.global_transform.basis * vc3Aim * 0.6
		var vc3Down := (nodLamp.global_transform.basis * vc3Aim) * 0.55 + Vector3.DOWN
		nodLight.global_transform = Transform3D(Basis.looking_at(vc3Down.normalized(), Vector3.FORWARD if absf(vc3Down.normalized().y) < 0.99 else Vector3.RIGHT), vc3Head)
		nodLight.light_energy = fltLightEnergy * _fltOn
		nodLight.visible = true


## Picks the lamps that get a light: nearest to a point a little ahead of the car.
func _choose() -> void:
	if _fltOn <= 0.0:
		for intIndex in _nodTargetsArray.size():
			_nodTargetsArray[intIndex] = null
		return
	var vc3Car := nodCar.global_position
	var vc3Ahead := vc3Car + (-nodCar.global_transform.basis.z) * 50.0
	var objScoredArray: Array = []
	for nodLamp in get_tree().get_nodes_in_group("vr_lamps"):
		var nodLamp3d := nodLamp as Node3D
		if nodLamp3d == null or not nodLamp3d.is_visible_in_tree():
			continue
		var fltDist := nodLamp3d.global_position.distance_to(vc3Ahead)
		if fltDist < MAX_RANGE:
			objScoredArray.append([fltDist, nodLamp3d])
	objScoredArray.sort_custom(func(objA: Array, objB: Array) -> bool: return float(objA[0]) < float(objB[0]))
	# Keep lamps that already have a light where possible (no flicker as the order changes).
	var nodWantedArray: Array[Node3D] = []
	for intIndex in mini(objScoredArray.size(), _nodLightsArray.size()):
		nodWantedArray.append(objScoredArray[intIndex][1])
	var bolFreeArray: Array[bool] = []
	for intIndex in _nodTargetsArray.size():
		var nodHave := _nodTargetsArray[intIndex]
		var bolKeep := nodHave != null and is_instance_valid(nodHave) and nodWantedArray.has(nodHave)
		if bolKeep:
			nodWantedArray.erase(nodHave)
		else:
			_nodTargetsArray[intIndex] = null
		bolFreeArray.append(not bolKeep)
	for intIndex in _nodTargetsArray.size():
		if bolFreeArray[intIndex] and not nodWantedArray.is_empty():
			_nodTargetsArray[intIndex] = nodWantedArray.pop_front()


## Lamps that currently have a light (for tests and the debug panel).
func lit_count() -> int:
	var intCount := 0
	for nodLight in _nodLightsArray:
		if nodLight.visible:
			intCount += 1
	return intCount
