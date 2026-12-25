class_name TrafficManager
extends Node3D
## Runs the seeded traffic of the sections the player has entered. Vehicles follow lanes with
## the Intelligent Driver Model, oncoming cars may use shared centre lanes, and the manager
## reports passes, near misses and "threading" for scoring. Plan section 8.

signal overtake(info: Dictionary)
signal near_miss(info: Dictionary)
signal threading(info: Dictionary)
signal horn(vehicle: Dictionary)

const IDM_T := 1.2
const IDM_S0 := 4.0
const IDM_B := 3.0
const WINDOW_BEHIND := 300.0
const LANE_SPEED := 2.6

var nodStreamer: WorldStreamer
var resSettings: GameSettings
var nodCar: BallCar
var resBiomeDefsArray: Array[BiomeDef] = []
var bolEnabled := true
var intMaxActive := 40
var fltTime := 0.0

var dicVehiclesArray: Array = [] # Dictionaries (see register()).
var _dicEntered := {} # section code -> entry time
var _dicPool := {0: [], 1: [], 2: []}
var _dicPendingThread := {} # {time, speed}
var _intOncomingStreak := 0
var _intPlayerLanePrev := 1
## +1 = traffic drives on the right, -1 = on the left (GameSettings.bolDriveOnLeft).
var intLaneSide := 1
var _fltPruneT := 0.0
var _dicBySection := {} # section code -> active vehicles sorted by s (rebuilt every tick)
const NEIGHBOUR_RANGE := 300.0 # Vehicles further apart than this along the road ignore each other.


func register(objSection: SectionData) -> void:
	if not bolEnabled or _dicEntered.has(objSection.strCode):
		return
	_dicEntered[objSection.strCode] = fltTime
	for dicPlan in objSection.dicTrafficArray:
		var dicVehicle: Dictionary = dicPlan.duplicate()
		dicVehicle.sec = objSection.strCode
		dicVehicle.spawned = false
		dicVehicle.done = false
		dicVehicle.node = null
		dicVehicle.lane = 1 if dicVehicle.dir > 0 else -1
		dicVehicle.lat = 0.0
		dicVehicle.s = dicVehicle.s0
		dicVehicle.v = dicVehicle.cruise
		dicVehicle.contact = 0
		dicVehicle.passed = false
		dicVehicle.player_ahead = false
		dicVehicle.overtaking = false
		dicVehicle.blind = false
		dicVehicle.used_centre = false
		dicVehicle.prev_rel = INF
		dicVehicle.wobble = 0.0
		dicVehicle.brake_timer = 0.0
		dicVehicle.horned = false
		dicVehicle.length = TrafficSchedule.TYPES[dicVehicle.type].length
		dicVehicle.width = TrafficSchedule.TYPES[dicVehicle.type].width
		dicVehiclesArray.append(dicVehicle)
	print("[traffic] %s: %d vehicles registered" % [objSection.strCode, objSection.dicTrafficArray.size()])


func active_count() -> int:
	var intCount := 0
	for dicVehicle in dicVehiclesArray:
		if dicVehicle.spawned and not dicVehicle.done:
			intCount += 1
	return intCount


func node_count() -> int:
	var intCount := 0
	for dicVehicle in dicVehiclesArray:
		if dicVehicle.node != null:
			intCount += 1
	return intCount


## Route distance from the player to (sec, s): positive ahead, INF if not on the player's route.
func route_dist(strCode: String, fltAlong: float) -> float:
	var objCur := nodStreamer.objCurrent
	var fltPs := nodStreamer.fltPlayerS
	if strCode == objCur.strCode:
		return fltAlong - fltPs
	var objParent := nodStreamer.parent(objCur)
	if objParent != null and objParent.strCode == strCode:
		return -(fltPs + objParent.fltLength - fltAlong)
	for objChild in nodStreamer.children(objCur):
		if objChild.strCode == strCode:
			return objCur.fltLength - fltPs + fltAlong
	return INF


func lane_lat(objSection: SectionData, fltAlong: float, intLane: int) -> float:
	var fltBlend := objSection.fltThreeLaneArray[objSection.index_at(fltAlong)]
	if intLane == 0:
		return 0.0
	var fltLane := objSection.fltLaneWidthArray[objSection.index_at(fltAlong)]
	return float(intLane * intLaneSide) * fltLane * (0.5 + 0.5 * fltBlend)


## True if no vehicle is within this many metres along the road, in this lane.
func is_clear(objSection: SectionData, fltAlong: float, fltLat: float, fltWithin: float) -> bool:
	for dicVehicle in dicVehiclesArray:
		if dicVehicle.spawned and not dicVehicle.done and dicVehicle.sec == objSection.strCode and absf(float(dicVehicle.lat) - fltLat) < 2.4 \
				and absf(float(dicVehicle.s) - fltAlong) < fltWithin + float(dicVehicle.length) * 0.5:
			return false
	return true


func vehicle_from_body(objBody: Object) -> Dictionary:
	var intId: int = objBody.get_meta("vehicle")
	for dicVehicle in dicVehiclesArray:
		if dicVehicle.id == intId and dicVehicle.node == objBody:
			return dicVehicle
	return {}


func _physics_process(fltDelta: float) -> void:
	if not bolEnabled or nodStreamer == null or nodStreamer.objCurrent == null:
		return
	var intT0 := Time.get_ticks_usec()
	_physics_step(fltDelta)
	VRGame.prof_add("traffic", intT0)


func _physics_step(fltDelta: float) -> void:
	fltTime += fltDelta
	var fltPlayerSpeed := nodCar.forward_speed()
	var fltPlat := nodStreamer.fltPlayerLat
	# Lateral position measured toward your own side of the road (positive = your lane).
	var fltOwnSideLat := fltPlat * float(intLaneSide)
	var intPlayerLane := 1 if fltOwnSideLat > 0.6 else (-1 if fltOwnSideLat < -0.6 else 0)
	var bolInOncoming := fltOwnSideLat < -0.4
	if not bolInOncoming:
		_intOncomingStreak = 0
	# Finished vehicles leave the list (it would otherwise grow with every stage).
	if fltTime - _fltPruneT > 1.0:
		_fltPruneT = fltTime
		dicVehiclesArray = dicVehiclesArray.filter(func(dicV: Dictionary) -> bool: return not dicV.done)
	var intActive := active_count()
	var fltAheadLimit := WorldStreamer.GEN_AHEAD
	_index_neighbours()
	# Spawn released vehicles.
	for dicVehicle in dicVehiclesArray:
		if dicVehicle.spawned or dicVehicle.done:
			continue
		if not nodStreamer.dicSections.has(dicVehicle.sec):
			continue
		var fltTRel: float = fltTime - _dicEntered[dicVehicle.sec]
		if fltTRel < dicVehicle.release or intActive >= intMaxActive:
			continue
		var objSection: SectionData = nodStreamer.dicSections[dicVehicle.sec]
		var fltPre := maxf(-float(dicVehicle.release), 0.0) * float(dicVehicle.cruise)
		dicVehicle.s = clampf(dicVehicle.s0 + fltPre * float(dicVehicle.dir), 30.0, objSection.fltLength - 30.0)
		dicVehicle.lat = lane_lat(objSection, dicVehicle.s, dicVehicle.lane)
		var fltRouteDist := route_dist(dicVehicle.sec, dicVehicle.s)
		if absf(fltRouteDist) < 120.0:
			continue # Never pop in right next to the player.
		dicVehicle.spawned = true
		intActive += 1
	# Move.
	for dicVehicle in dicVehiclesArray:
		if not dicVehicle.spawned or dicVehicle.done:
			continue
		if not nodStreamer.dicSections.has(dicVehicle.sec):
			_despawn(dicVehicle)
			continue
		var objSection: SectionData = nodStreamer.dicSections[dicVehicle.sec]
		_drive(dicVehicle, objSection, fltDelta, fltPlayerSpeed, fltPlat)
		# Section changes.
		if dicVehicle.s > objSection.fltLength:
			var objNext := _next_section(objSection, dicVehicle)
			if objNext == null:
				_despawn(dicVehicle)
				continue
			dicVehicle.s -= objSection.fltLength
			dicVehicle.sec = objNext.strCode
		elif dicVehicle.s < 0.0:
			var objPrev := nodStreamer.parent(objSection)
			if objPrev == null:
				_despawn(dicVehicle)
				continue
			dicVehicle.s += objPrev.fltLength
			dicVehicle.sec = objPrev.strCode
		var fltRouteDist := route_dist(dicVehicle.sec, dicVehicle.s)
		if fltRouteDist < -1500.0:
			_despawn(dicVehicle)
			continue
		if fltRouteDist == INF:
			_detach(dicVehicle) # Not on the player's route right now (e.g. the other exit).
			continue
		var bolWantNode := fltRouteDist > -WINDOW_BEHIND and fltRouteDist < fltAheadLimit
		if bolWantNode and dicVehicle.node == null:
			_attach(dicVehicle)
		elif not bolWantNode and dicVehicle.node != null:
			_detach(dicVehicle)
		if dicVehicle.node != null:
			_place(dicVehicle, nodStreamer.dicSections[dicVehicle.sec])
		_scoring(dicVehicle, fltRouteDist, fltPlayerSpeed, fltPlat, bolInOncoming)
	# Threading: back in your lane just before an oncoming car arrives.
	if not _dicPendingThread.is_empty():
		if fltTime - _dicPendingThread.time > 4.0:
			_dicPendingThread = {}
		elif intPlayerLane == 1:
			var fltBest := INF
			var dicWho: Dictionary = {}
			for dicVehicle in dicVehiclesArray:
				if dicVehicle.dir < 0 and dicVehicle.spawned and not dicVehicle.done:
					var fltRd2 := route_dist(dicVehicle.sec, dicVehicle.s)
					if fltRd2 > 0.0 and fltRd2 < 250.0 and dicVehicle.lane <= 0:
						var fltTt: float = fltRd2 / maxf(float(dicVehicle.v) + fltPlayerSpeed, 1.0)
						if fltTt < fltBest:
							fltBest = fltTt
							dicWho = dicVehicle
			if fltBest < resSettings.resScoreTuning.fltThreadingWindow and v_contact_free(dicWho):
				threading.emit({"time": fltBest, "vehicle": dicWho, "centre": dicWho.lane == 0})
			_dicPendingThread = {}
	_intPlayerLanePrev = intPlayerLane


## Active vehicles per section, sorted by s, each remembering its index ("idx").
func _index_neighbours() -> void:
	_dicBySection.clear()
	for dicVehicle in dicVehiclesArray:
		if not dicVehicle.spawned or dicVehicle.done:
			continue
		if not _dicBySection.has(dicVehicle.sec):
			_dicBySection[dicVehicle.sec] = []
		_dicBySection[dicVehicle.sec].append(dicVehicle)
	for strCode in _dicBySection:
		var objListArray: Array = _dicBySection[strCode]
		objListArray.sort_custom(func(dicA: Dictionary, dicB: Dictionary) -> bool: return float(dicA.s) < float(dicB.s))
		for intK in objListArray.size():
			objListArray[intK].idx = intK


func v_contact_free(dicVehicle: Dictionary) -> bool:
	return not dicVehicle.is_empty() and dicVehicle.contact == 0


func _next_section(objSection: SectionData, dicVehicle: Dictionary) -> SectionData:
	var objKidsArray := nodStreamer.children(objSection)
	if objKidsArray.is_empty():
		return null
	for objKid in objKidsArray:
		if objKid == nodStreamer.objCommittedSec or objKid == nodStreamer.objCurrent:
			return objKid
	return objKidsArray[int(dicVehicle.id) % objKidsArray.size()]


func _drive(dicVehicle: Dictionary, objSection: SectionData, fltDelta: float, fltPlayerSpeed: float, fltPlat: float) -> void:
	var dicInfo: Dictionary = TrafficSchedule.TYPES[dicVehicle.type]
	var intIndex := objSection.index_at(dicVehicle.s)
	var fltBend := float(dicInfo.bend) * resBiomeDefsArray[objSection.intBiome].fltTrafficBend
	var fltV0: float = minf(dicVehicle.cruise, objSection.fltRefSpeedArray[intIndex] * fltBend)
	var bolVillage: bool = dicVehicle.s > objSection.fltLength - 620.0 or (objSection.intSectionIndex > 0 and dicVehicle.s < 150.0)
	if bolVillage:
		fltV0 = minf(fltV0, 14.0)
	if dicVehicle.lane == 0:
		fltV0 += 3.0
	# Hills: slower going up, a little faster coming down; heavy vehicles feel it most
	# ("hill" in TrafficSchedule.TYPES: 7 % uphill = -7 % small car, -11 % medium, -18 % bus).
	var fltGrade: float = objSection.grade_at(dicVehicle.s) * float(dicVehicle.dir)
	fltV0 *= clampf(1.0 - fltGrade * float(dicInfo.hill), 0.6, 1.08)
	# Vehicles ahead in the same lane: the leader (same direction) or one coming head on (for
	# example an oncoming car overtaking in the shared centre lane). Only near neighbours along
	# the road are checked (sorted list, see _index_neighbours()).
	var fltGap := INF
	var fltDv := 0.0
	var objNearArray: Array = _dicBySection.get(dicVehicle.sec, [])
	var intAt: int = dicVehicle.get("idx", -1)
	if intAt >= 0 and intAt < objNearArray.size():
		var intStep: int = int(dicVehicle.dir)
		var intJ := intAt + intStep
		while intJ >= 0 and intJ < objNearArray.size():
			var dicOther: Dictionary = objNearArray[intJ]
			var fltAhead: float = (float(dicOther.s) - float(dicVehicle.s)) * float(dicVehicle.dir)
			if fltAhead > NEIGHBOUR_RANGE:
				break
			intJ += intStep
			if absf(float(dicOther.lat) - float(dicVehicle.lat)) > 2.4 or fltAhead <= 0.0:
				continue
			var fltOtherGap: float = fltAhead - (float(dicOther.length) + float(dicVehicle.length)) * 0.5
			if dicOther.dir == dicVehicle.dir:
				if fltOtherGap < fltGap:
					fltGap = fltOtherGap
					fltDv = float(dicVehicle.v) - float(dicOther.v)
			elif fltAhead < 200.0 and fltOtherGap < fltGap:
				fltGap = fltOtherGap
				fltDv = float(dicVehicle.v) + float(dicOther.v)
	# The player as an obstacle when in this vehicle's lane ahead of it.
	if nodStreamer.objCurrent.strCode == dicVehicle.sec and absf(fltPlat - float(dicVehicle.lat)) < 2.4:
		var fltDp: float = (nodStreamer.fltPlayerS - float(dicVehicle.s)) * float(dicVehicle.dir)
		if fltDp > 0.0 and fltDp < 250.0:
			var fltGp: float = fltDp - float(dicVehicle.length) * 0.5 - 2.4
			var fltClosing: float = float(dicVehicle.v) - fltPlayerSpeed * float(dicVehicle.dir)
			if fltGp < fltGap:
				fltGap = fltGp
				fltDv = fltClosing
			if dicVehicle.dir < 0 and not dicVehicle.horned and fltDp < 160.0 and fltClosing > 25.0:
				dicVehicle.horned = true
				horn.emit(dicVehicle)
	var fltAMax: float = dicInfo.accel
	var fltSStar: float = IDM_S0 + float(dicVehicle.v) * IDM_T + float(dicVehicle.v) * fltDv / (2.0 * sqrt(fltAMax * IDM_B))
	var fltAccel: float = fltAMax * (1.0 - pow(float(dicVehicle.v) / maxf(fltV0, 1.0), 4.0))
	if fltGap < INF:
		fltAccel -= fltAMax * pow(maxf(fltSStar, 0.0) / maxf(fltGap, 0.5), 2.0)
	if dicVehicle.brake_timer > 0.0:
		dicVehicle.brake_timer -= fltDelta
		fltAccel = minf(fltAccel, -6.0)
	fltAccel = clampf(fltAccel, -9.0, fltAMax)
	dicVehicle.v = maxf(float(dicVehicle.v) + fltAccel * fltDelta, 0.0)
	dicVehicle.s = float(dicVehicle.s) + float(dicVehicle.dir) * float(dicVehicle.v) * fltDelta
	# Shared centre lane (oncoming cars that are allowed to use it).
	var fltLanes := objSection.fltThreeLaneArray[objSection.index_at(dicVehicle.s)]
	if dicVehicle.dir < 0 and dicVehicle.centre_lane:
		if dicVehicle.lane == -1 and fltLanes > 0.95 and fltGap < 70.0 and fltDv > 3.0:
			dicVehicle.lane = 0
			dicVehicle.used_centre = true
		elif dicVehicle.lane == 0:
			var bolPlayerClose: bool = nodStreamer.objCurrent.strCode == dicVehicle.sec and absf(fltPlat) < 0.55 * objSection.fltLaneWidthArray[objSection.index_at(dicVehicle.s)] and (float(dicVehicle.s) - nodStreamer.fltPlayerS) > 0.0 and (float(dicVehicle.s) - nodStreamer.fltPlayerS) < 120.0
			if bolPlayerClose:
				dicVehicle.brake_timer = 0.6
			if fltGap > 60.0 or fltLanes < 0.6 or bolPlayerClose:
				dicVehicle.lane = -1
	var fltTarget := lane_lat(objSection, dicVehicle.s, dicVehicle.lane)
	dicVehicle.lat = move_toward(float(dicVehicle.lat), fltTarget, LANE_SPEED * fltDelta)
	dicVehicle.wobble = move_toward(float(dicVehicle.wobble), 0.0, fltDelta * 0.8)


func _attach(dicVehicle: Dictionary) -> void:
	var nodPoolArray: Array = _dicPool[dicVehicle.type]
	var nodBody: AnimatableBody3D
	if not nodPoolArray.is_empty():
		nodBody = nodPoolArray.pop_back()
		nodBody.visible = true
		nodBody.process_mode = Node.PROCESS_MODE_INHERIT
	else:
		nodBody = AnimatableBody3D.new()
		nodBody.sync_to_physics = false
		var dicInfo: Dictionary = TrafficSchedule.TYPES[dicVehicle.type]
		var nodShape := CollisionShape3D.new()
		var resB := BoxShape3D.new()
		resB.size = Vector3(dicInfo.width, dicInfo.height, dicInfo.length)
		nodShape.shape = resB
		nodShape.position = Vector3(0, dicInfo.height * 0.5 + 0.15, 0)
		nodBody.add_child(nodShape)
		var strNamesArray := ["Vehicle_SmallFast", "Vehicle_Medium", "Vehicle_Bus"]
		var nodModel := VRKit.piece(strNamesArray[dicVehicle.type])
		nodBody.add_child(nodModel)
		nodStreamer.nodWorldRoot.add_child(nodBody)
	nodBody.set_meta("vehicle", dicVehicle.id)
	dicVehicle.node = nodBody


func _detach(dicVehicle: Dictionary) -> void:
	if dicVehicle.node == null:
		return
	var nodBody: AnimatableBody3D = dicVehicle.node
	nodBody.visible = false
	nodBody.global_position = Vector3(0, -500, 0)
	nodBody.process_mode = Node.PROCESS_MODE_DISABLED
	_dicPool[dicVehicle.type].append(nodBody)
	dicVehicle.node = null


func _despawn(dicVehicle: Dictionary) -> void:
	_detach(dicVehicle)
	dicVehicle.done = true


func _place(dicVehicle: Dictionary, objSection: SectionData) -> void:
	var dicFrame := objSection.frame(dicVehicle.s)
	# Follow the road surface: slope (from the deck heights just behind and ahead) and banking.
	var vc3Behind: Vector3 = objSection.frame(maxf(float(dicVehicle.s) - 2.0, 0.0)).pos
	var vc3Ahead: Vector3 = objSection.frame(minf(float(dicVehicle.s) + 2.0, objSection.fltLength)).pos
	var vc3Tangent3d: Vector3 = (vc3Ahead - vc3Behind).normalized()
	var vc3Side: Vector3 = (dicFrame.right as Vector3).rotated(dicFrame.tangent, dicFrame.roll)
	var vc3Up: Vector3 = vc3Side.cross(vc3Tangent3d).normalized()
	if vc3Up.y < 0.0:
		vc3Up = -vc3Up
	var vc3Forward: Vector3 = vc3Tangent3d * float(dicVehicle.dir)
	var vc3Point: Vector3 = dicFrame.pos + vc3Side * float(dicVehicle.lat)
	var trnVehBasis := Basis.looking_at(vc3Forward, vc3Up)
	if dicVehicle.wobble > 0.0:
		trnVehBasis = trnVehBasis * Basis(Vector3.UP, sin(fltTime * 20.0) * float(dicVehicle.wobble) * 0.25)
	dicVehicle.node.transform = Transform3D(trnVehBasis, vc3Point) # world_root has no rotation: local = world.


func _scoring(dicVehicle: Dictionary, fltRouteDist: float, fltPlayerSpeed: float, fltPlat: float, bolInOncoming: bool) -> void:
	if fltRouteDist == INF:
		return
	var fltHalfLen: float = float(dicVehicle.length) * 0.5
	if dicVehicle.dir > 0:
		# Overtakes of vehicles going your way.
		if fltRouteDist > 5.0:
			if dicVehicle.player_ahead:
				dicVehicle.contact = 0 # Fell behind it again: a fresh attempt.
			dicVehicle.player_ahead = false
		if not dicVehicle.player_ahead and fltRouteDist < fltHalfLen + 15.0 and fltRouteDist > -fltHalfLen and bolInOncoming and not dicVehicle.overtaking:
			dicVehicle.overtaking = true
			var objSection: SectionData = nodStreamer.dicSections[dicVehicle.sec]
			dicVehicle.blind = objSection.intPassingArray[objSection.index_at(dicVehicle.s)] == 0 and objSection.fltThreeLaneArray[objSection.index_at(dicVehicle.s)] < 0.05
		if not dicVehicle.player_ahead and fltRouteDist < -(fltHalfLen + 5.0) and fltPlayerSpeed > 2.0:
			dicVehicle.player_ahead = true
			if not dicVehicle.passed and dicVehicle.prev_rel != INF:
				dicVehicle.passed = true
				if bolInOncoming:
					_intOncomingStreak += 1
				overtake.emit({"vehicle": dicVehicle, "contact": dicVehicle.contact, "blind": dicVehicle.overtaking and dicVehicle.blind,
					"streak": _intOncomingStreak})
				_dicPendingThread = {"time": fltTime}
			dicVehicle.overtaking = false
	else:
		# Near misses with oncoming vehicles as they go by.
		if dicVehicle.prev_rel != INF and dicVehicle.prev_rel > 0.0 and fltRouteDist <= 0.0:
			var fltGap := absf(fltPlat - float(dicVehicle.lat)) - (float(dicVehicle.width) * 0.5 + nodCar.fltHalfWidth)
			var fltClosing := float(dicVehicle.v) + fltPlayerSpeed
			var resTuning := resSettings.resScoreTuning
			if dicVehicle.contact == 0 and fltGap < resTuning.fltNearMissGap and fltClosing > resTuning.fltNearMissMinClosing:
				near_miss.emit({"vehicle": dicVehicle, "gap": maxf(fltGap, 0.0), "closing": fltClosing, "centre": absf(float(dicVehicle.lat)) < 0.45 * nodStreamer.dicSections[dicVehicle.sec].fltLaneWidthArray[0]})
	dicVehicle.prev_rel = fltRouteDist
