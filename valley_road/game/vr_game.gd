class_name VRGame
extends Node3D
## Valley Road game controller: start menu, loading, the run (timer, checkpoints, forks,
## traffic, collisions and damage, scoring, repair, respawn), results and high scores.
##
## Command line (after --): --autostart --seed=N --code=SEED-K-PATH --free --bot
##   --bike --quit-after=SECONDS --shots (screenshots to user://shots) --light --camera=0..3

@export var resSettings: GameSettings
## Your WorldEnvironment. If set, day/night fully controls it; if empty it is left alone.
@export var nodWorldEnvironment: WorldEnvironment
## Your sun. Same rule as world_environment.
@export var nodSun: DirectionalLight3D

static var dicPendingStart: Dictionary = {}

var objMap: RouteMap
var nodTerrain: NoiseTerrain
var objModifier: ValleyModifier
var nodStreamer: WorldStreamer
var nodCar: BallCar
var nodRig: CameraRig
var nodTraffic: TrafficManager
var nodAtmosphere: Atmosphere
var nodLamps: LampManager
var nodAudio: AudioDirector
var nodHud: VRHud
var nodProgress: GenerationProgress
var nodSky: NoiseTerrainSky
var resBiomeDefsArray: Array[BiomeDef] = []

var bolRunning := false
var bolTimed := true
var bolPractice := false
var intVehicle := GameSettings.Vehicle.CAR
var intWorldSeed := 0
var fltTimeLeft := 0.0
var fltElapsed := 0.0
var fltScore := 0.0
var fltCombo := 1.0
var fltDamage := 0.0
var fltDistance := 0.0
var intSectionsCleared := 0
var fltLastPassTime := -100.0
var dicStats := {"clean": 0, "nudge": 0, "hit": 0, "near_miss": 0, "threading": 0, "blind": 0, "train": 0,
	"pass_points": 0, "bonus_points": 0, "time_points": 0, "collisions": 0}
var strRouteCodesArray: PackedStringArray = []
var strEndReason := ""
var dicLastCollision := {}
var intBumpCount := 0
var _fltProvisionalStage := 0.0
var _bolTimerPaused := false # In a village: the clock waits until you pass the exit gate.
var _strVillageCode := ""
var _bolOutOfTime := false # Engine cut, coasting: reach a checkpoint before you stop.
var _fltStoppedT := 0.0
var _fltPerfT := 0.0 # Stage time given at the last checkpoint (the shorter exit). # Test metric: vertical jolts over 15 m/s^2 while on the road.
var _fltPrevVy := 0.0

var _dicArgs := {}
var _dicGateDone := {}
var _dicLastGood := {} # code, s
var _fltWrongWayT := 0.0
var _fltOffRoadT := 0.0
var _bolRepairing := false
var _vc3PrevPos := Vector3.ZERO
var _fltShotT := 0.0
var _nodMenu: CanvasLayer
var _nodResultsLayer: CanvasLayer
var _bolLight := false
var _strDebugPrintCode := ""


func _ready() -> void:
	if resSettings == null:
		resSettings = GameSettings.new()
	if resSettings.resScoreTuning == null:
		resSettings.resScoreTuning = ScoreTuning.new()
	resBiomeDefsArray = VRBiomes.build_list(resSettings)
	_setup_input()
	for strA in OS.get_cmdline_user_args():
		var strKeyValueArray := strA.trim_prefix("--").split("=")
		_dicArgs[strKeyValueArray[0]] = strKeyValueArray[1] if strKeyValueArray.size() > 1 else "1"
	_bolLight = _dicArgs.has("light") or OS.has_feature("web")
	if _dicArgs.has("left"):
		resSettings.bolDriveOnLeft = true
	if not dicPendingStart.is_empty():
		var dicParams := dicPendingStart
		dicPendingStart = {}
		_start(dicParams)
	elif _dicArgs.has("autostart"):
		_start({"seed": int(_dicArgs.get("seed", str(resSettings.intWorldSeed))), "code": _dicArgs.get("code", resSettings.strStartCode),
			"free": _dicArgs.has("free"), "camera": int(_dicArgs.get("camera", "2")),
			"vehicle": GameSettings.Vehicle.MOTORBIKE if _dicArgs.has("bike") else resSettings.intVehicle})
	else:
		_show_menu()


static func _setup_input() -> void:
	var dicKeys := {
		"steer_left": [KEY_A, KEY_LEFT], "steer_right": [KEY_D, KEY_RIGHT],
		"accelerate": [KEY_W, KEY_UP], "brake": [KEY_S, KEY_DOWN, KEY_SPACE],
		"boost": [KEY_SHIFT], "camera_next": [KEY_C], "reset_to_road": [KEY_R], "pause": [KEY_ESCAPE, KEY_P],
		"toggle_progress": [KEY_F3], "toggle_debug": [KEY_F4],
	}
	var dicPads := {"accelerate": JOY_BUTTON_A, "brake": JOY_BUTTON_B, "boost": JOY_BUTTON_X, "camera_next": JOY_BUTTON_Y,
		"reset_to_road": JOY_BUTTON_BACK, "pause": JOY_BUTTON_START}
	for strAction in dicKeys:
		if InputMap.has_action(strAction):
			continue
		InputMap.add_action(strAction, 0.2)
		for intKeycode in dicKeys[strAction]:
			var objEntry := InputEventKey.new()
			objEntry.physical_keycode = intKeycode
			InputMap.action_add_event(strAction, objEntry)
		if dicPads.has(strAction):
			var objIndexJ := InputEventJoypadButton.new()
			objIndexJ.button_index = dicPads[strAction]
			InputMap.action_add_event(strAction, objIndexJ)
	for objPairArray in [["steer_left", -1.0], ["steer_right", 1.0]]:
		var objMotionEvent := InputEventJoypadMotion.new()
		objMotionEvent.axis = JOY_AXIS_LEFT_X
		objMotionEvent.axis_value = objPairArray[1]
		InputMap.action_add_event(objPairArray[0], objMotionEvent)
	for objPairArray in [["accelerate", JOY_AXIS_TRIGGER_RIGHT], ["brake", JOY_AXIS_TRIGGER_LEFT]]:
		var objM2 := InputEventJoypadMotion.new()
		objM2.axis = objPairArray[1]
		objM2.axis_value = 1.0
		InputMap.action_add_event(objPairArray[0], objM2)


# ------------------------------------------------------------------ start / load

func _start(dicOpts: Dictionary) -> void:
	intWorldSeed = dicOpts.get("seed", resSettings.intWorldSeed)
	if intWorldSeed == 0:
		intWorldSeed = randi() % 99999 + 1
	var intSectionIndex := 0
	var intBits := 0
	var strCode: String = dicOpts.get("code", "")
	if strCode != "":
		var dicParsed := RouteMap.parse_code(strCode)
		if not dicParsed.is_empty():
			intWorldSeed = dicParsed.seed
			intSectionIndex = dicParsed.k
			intBits = dicParsed.bits
			bolPractice = intSectionIndex > 0
		else:
			push_warning("Valley Road: bad section code '%s', starting at section 0." % strCode)
	bolTimed = not dicOpts.get("free", resSettings.intMode == GameSettings.Mode.FREE_DRIVE)
	# Test switches: force the first section's biome / time of day / character.
	if _dicArgs.has("biome") or _dicArgs.has("tod") or _dicArgs.has("character"):
		var resOverride := SectionOverride.new()
		resOverride.intSectionIndex = intSectionIndex
		resOverride.intBiome = int(_dicArgs.get("biome", "-1"))
		resOverride.fltTimeOfDay = float(_dicArgs.get("tod", "-1"))
		resOverride.fltCharacter = float(_dicArgs.get("character", "-1"))
		resSettings.resSectionOverridesArray.append(resOverride)
	nodProgress = GenerationProgress.new()
	add_child(nodProgress)
	var intTLoad := Time.get_ticks_msec()
	nodProgress.stage("Route map for seed %d" % intWorldSeed, 0, 5)
	objMap = RouteMap.new(intWorldSeed, resSettings)
	objModifier = ValleyModifier.new(resBiomeDefsArray, resSettings.fltRoadHeightMax)
	nodTerrain = VRTerrain.make_terrain(intWorldSeed, objModifier, _bolLight)
	nodStreamer = WorldStreamer.new()
	nodStreamer.name = "World"
	add_child(nodStreamer)
	nodStreamer.setup(resSettings, objMap, nodTerrain, objModifier, nodProgress, _bolLight)
	nodProgress.stage("Generating sections", 1, 5)
	await get_tree().process_frame
	var objStartSec := nodStreamer.load_start(intSectionIndex, intBits)
	# Car at the start of the section, in the right-hand lane.
	intVehicle = int(dicOpts.get("vehicle", resSettings.intVehicle)) as GameSettings.Vehicle
	nodCar = _make_vehicle()
	add_child(nodCar)
	nodCar.freeze = true
	var fltStartS := clampf(float(_dicArgs.get("start-s", "30")), 5.0, objStartSec.fltLength - 50.0)
	var dicFrame := objStartSec.frame(fltStartS)
	nodCar.respawn(dicFrame.pos + dicFrame.right * _own_lane(dicFrame.lane_width), objStartSec.fltHeadingArray[objStartSec.index_at(fltStartS)])
	nodTerrain.target = nodCar
	nodProgress.stage("Terrain: preparing noise and materials", 2, 5)
	add_child(nodTerrain)
	nodStreamer.fltPlayerS = fltStartS
	nodRig = CameraRig.new()
	nodRig.nodCar = nodCar
	nodRig.nodTerrain = nodTerrain
	nodRig.intMode = clampi(int(dicOpts.get("camera", 2)), 0, 3) as CameraRig.Mode
	add_child(nodRig)
	nodRig.snap()
	if _dicArgs.has("overview"):
		var strOverviewArray: PackedStringArray = str(_dicArgs["overview"]).split(":")
		nodRig.vc2Overview = Vector2(float(strOverviewArray[0]), float(strOverviewArray[1]) if strOverviewArray.size() > 1 else 60.0)
	nodCar.show_cockpit(nodRig.intMode == CameraRig.Mode.FIRST)
	nodTerrain.origin_shifted.connect(_on_origin_shifted)
	nodTraffic = TrafficManager.new()
	nodTraffic.name = "Traffic"
	nodTraffic.nodStreamer = nodStreamer
	nodTraffic.resSettings = resSettings
	nodTraffic.nodCar = nodCar
	nodTraffic.resBiomeDefsArray = resBiomeDefsArray
	nodTraffic.bolEnabled = bolTimed
	nodTraffic.intLaneSide = -1 if resSettings.bolDriveOnLeft else 1
	nodTraffic.intMaxActive = resSettings.intMaxActiveVehiclesLight if _bolLight else resSettings.intMaxActiveVehicles
	add_child(nodTraffic)
	nodAtmosphere = Atmosphere.new()
	nodAtmosphere.nodWorldEnvironment = nodWorldEnvironment
	nodAtmosphere.nodSun = nodSun
	nodAtmosphere.resBiomeDefsArray = resBiomeDefsArray
	add_child(nodAtmosphere)
	nodLamps = LampManager.new()
	nodLamps.name = "Lamps"
	nodLamps.nodCar = nodCar
	nodLamps.nodAtmosphere = nodAtmosphere
	nodLamps.intMaxLights = resSettings.intLampLightsLight if _bolLight else resSettings.intLampLights
	nodLamps.fltLightEnergy = resSettings.fltLampEnergy
	nodLamps.fltLightRange = resSettings.fltLampRange
	add_child(nodLamps)
	nodSky = NoiseTerrainSky.new()
	nodSky.terrain = nodTerrain
	nodSky.sun = nodSun
	nodSky.world_environment = nodWorldEnvironment
	nodSky.cloud_height = 2600.0
	nodSky.cloud_coverage = 0.3
	add_child(nodSky)
	nodAudio = AudioDirector.new()
	nodAudio.nodCar = nodCar
	add_child(nodAudio)
	nodHud = VRHud.new()
	nodHud.bolDebugVisible = resSettings.bolDebugOverlay
	add_child(nodHud)
	nodHud.visible = false
	nodCar.vehicle_contact.connect(_on_vehicle_contact)
	nodCar.barrier_contact.connect(_on_barrier_contact)
	nodTraffic.overtake.connect(_on_overtake)
	nodTraffic.near_miss.connect(_on_near_miss)
	nodTraffic.threading.connect(_on_threading)
	nodTraffic.horn.connect(func(dicVehicle: Dictionary) -> void:
		if dicVehicle.node != null:
			nodAudio.play_at("horn_bus" if dicVehicle.type == TrafficSchedule.BUS else "horn_car", dicVehicle.node.global_position, self, -2.0))
	nodStreamer.entered_section.connect(_on_entered_section)
	nodStreamer.committed.connect(_on_committed)
	if _dicArgs.has("bot"):
		nodCar.objAutopilot = _bot_drive
	nodCar.objTerrainHeight = nodTerrain.get_height
	# Wait for the materials, then for the ground and road near the car.
	while nodTerrain.terrain_material == null or not nodTerrain._started:
		await get_tree().process_frame
	nodAtmosphere.resTerrainMaterial = nodTerrain.terrain_material
	nodAtmosphere.resRoadMaterial = nodStreamer.road_material()
	nodAtmosphere.resWaterMaterial = nodTerrain.water_material
	nodAtmosphere.push_biome_uniforms()
	var intT0 := Time.get_ticks_msec()
	while true:
		nodStreamer.update_player(nodCar.global_position, 0.016)
		var vc2Chunks := nodStreamer.chunks_ready_near(300.0)
		var vc2Near := _terrain_near(450.0)
		nodProgress.stage("Ground near the car: %d/%d cells - road chunks %d/%d (%d cells still queued further out)" % [
			vc2Near.x, vc2Near.y, vc2Chunks.x, vc2Chunks.y, nodTerrain.get_pending_count()], 3, 5)
		if vc2Chunks.x >= vc2Chunks.y and vc2Near.y > 0 and vc2Near.x >= vc2Near.y:
			break
		if Time.get_ticks_msec() - intT0 > int(_dicArgs.get("load-timeout", "90")) * 1000:
			nodProgress.log_line("[gen] loading timeout: starting anyway")
			break
		await get_tree().process_frame
	nodProgress.log_line("[gen] first load took %.1f s (terrain cells built %d, still queued %d, %d build threads)" % [
		float(Time.get_ticks_msec() - intTLoad) / 1000.0, nodTerrain.get_cell_count(), nodTerrain.get_pending_count(), nodTerrain.max_jobs])
	var intByLevelArray: Array[int] = [0, 0, 0, 0, 0, 0, 0, 0]
	for vc3Key in nodTerrain._desired:
		intByLevelArray[vc3Key.x] += 1
	nodProgress.log_line("[gen] terrain cells wanted by detail level 0..5: %s, base cells %d" % [str(intByLevelArray.slice(0, 6)), nodTerrain._base.size()])
	nodProgress.stage("Ready", 5, 5)
	nodProgress.finish_loading()
	nodHud.visible = true
	nodCar.freeze = _dicArgs.has("hold")
	_vc3PrevPos = nodCar.global_position
	fltTimeLeft = stage_time(objStartSec) + 5.0
	strRouteCodesArray.append(objStartSec.strCode)
	nodTraffic.register(objStartSec)
	_dicLastGood = {"code": objStartSec.strCode, "s": fltStartS}
	bolRunning = true
	nodHud.banner("GO!", Color(0.4, 1.0, 0.5), 1.5)
	print("[game] run started: %s, seed %d, %s, %s, start %s" % [vehicle_name(), intWorldSeed, "timed" if bolTimed else "free drive", "practice" if bolPractice else "ranked", objStartSec.strCode])


# ------------------------------------------------------------------ per frame

func _unhandled_input(objEvent: InputEvent) -> void:
	if objEvent.is_action_pressed("camera_next") and nodRig != null:
		nodRig.cycle()
	elif objEvent.is_action_pressed("toggle_progress") and nodProgress != null:
		nodProgress.toggle_overlay()
	elif objEvent.is_action_pressed("toggle_debug") and nodHud != null:
		nodHud.set_debug_visible(not nodHud.bolDebugVisible)
	elif objEvent.is_action_pressed("reset_to_road") and bolRunning:
		_respawn("reset")
	elif objEvent.is_action_pressed("pause") and bolRunning:
		get_tree().paused = not get_tree().paused


## Time spent per part (microseconds, summed between --perf lines).
static var dicProfUsec := {}


static func prof_add(strPart: String, intStartUsec: int) -> void:
	dicProfUsec[strPart] = int(dicProfUsec.get(strPart, 0)) + Time.get_ticks_usec() - intStartUsec


func _physics_process(fltDelta: float) -> void:
	if not bolRunning:
		return
	var intT0 := Time.get_ticks_usec()
	_physics_step(fltDelta)
	prof_add("game", intT0)


func _physics_step(fltDelta: float) -> void:
	fltElapsed += fltDelta
	var intTs := Time.get_ticks_usec()
	nodStreamer.update_player(nodCar.global_position, fltDelta)
	prof_add("streamer", intTs)
	var objSection := nodStreamer.objCurrent
	var fltAlong := nodStreamer.fltPlayerS
	var fltLat := nodStreamer.fltPlayerLat
	var dicFrame := objSection.frame(fltAlong)
	fltDistance += nodCar.global_position.distance_to(_vc3PrevPos) if nodCar.global_position.distance_to(_vc3PrevPos) < 10.0 else 0.0
	_vc3PrevPos = nodCar.global_position
	nodRig.fltDeckFloor = dicFrame.pos.y - nodStreamer.origin().y
	var fltVelY := nodCar.linear_velocity.y
	if nodCar.bolGrounded and absf(fltVelY - _fltPrevVy) / fltDelta > 15.0 and fltElapsed > 1.0:
		intBumpCount += 1
		if intBumpCount <= 10:
			print("[game] jolt %.1f m/s^2 at %s s=%.0f lat %.1f speed %.0f km/h" % [absf(fltVelY - _fltPrevVy) / fltDelta, objSection.strCode, fltAlong, fltLat, nodCar.speed() * 3.6])
	_fltPrevVy = fltVelY
	var resBdef: BiomeDef = resBiomeDefsArray[objSection.intBiome]
	nodCar.fltGrip = resBdef.fltGrip
	nodCar.fltBraking = resBdef.fltBraking
	# Timer. Out of time: the engine cuts out and you coast; reach the checkpoint before you
	# stop and the run goes on.
	if bolTimed and not _bolTimerPaused and not _bolOutOfTime:
		fltTimeLeft -= fltDelta
		if fltTimeLeft <= 0.0:
			fltTimeLeft = 0.0
			_bolOutOfTime = true
			_fltStoppedT = 0.0
			nodCar.bolEngineCut = true
			nodHud.banner("OUT OF TIME - coast to the checkpoint!", Color(1.0, 0.4, 0.3), 3.0)
			print("[game] out of time at %s s=%.0f, %.0f km/h: engine cut, coasting" % [objSection.strCode, fltAlong, nodCar.speed() * 3.6])
	if _bolOutOfTime:
		_fltStoppedT = _fltStoppedT + fltDelta if nodCar.speed() < 1.0 else 0.0
		if _fltStoppedT > 1.5:
			_end_run("Out of time")
			return
	# Village exit gate: the clock starts again (or you have already left the village).
	if _bolTimerPaused and (objSection.strCode != _strVillageCode or fltAlong >= float(objSection.dicVillage.get("exit_gate_s", INF))):
		_village_exit()
	# Checkpoint gate (and finish line).
	var fltGateS: float = objSection.dicVillage.get("gate_s", INF)
	if objSection == nodStreamer.objCommittedSec and fltAlong >= fltGateS and not _dicGateDone.has(objSection.strCode):
		_dicGateDone[objSection.strCode] = true
		_checkpoint(objSection)
		if not bolRunning:
			return
	# Respawn rules: in the water, far off the road, or stuck.
	var bolOnTerrace := _on_terrace(objSection, fltAlong, fltLat)
	var bolOff: bool = absf(fltLat) > dicFrame.half_width + 15.0 and not bolOnTerrace and not _near_any_road(15.0)
	_fltOffRoadT = _fltOffRoadT + fltDelta if bolOff else 0.0
	if nodCar.global_position.y < -1.5 or _fltOffRoadT > 1.0:
		_respawn("off road")
	elif absf(fltLat) < dicFrame.half_width + 1.0:
		_dicLastGood = {"code": objSection.strCode, "s": fltAlong}
	# Wrong way.
	var bolWrong: bool = nodCar.forward().dot(dicFrame.tangent) < -0.3 and nodCar.speed() > 3.0
	_fltWrongWayT = _fltWrongWayT + fltDelta if bolWrong else 0.0
	# Repair bay.
	_update_repair(objSection, fltAlong, fltLat, fltDelta)
	# Time of day: moves steadily through the whole stage, from the parent's hour at the start
	# to this section's hour at the far end (the atmosphere smooths what is left).
	var objParent := nodStreamer.parent(objSection)
	var fltTod: float = objSection.dicParams.time_of_day
	if objParent != null and resSettings.fltContinuousClock <= 0.0:
		var fltA: float = objParent.dicParams.time_of_day
		var fltDiff := fposmod(fltTod - fltA + 12.0, 24.0) - 12.0
		fltTod = fposmod(fltA + fltDiff * clampf(fltAlong / objSection.fltLength, 0.0, 1.0), 24.0)
	if resSettings.fltContinuousClock > 0.0:
		fltTod = fposmod(float(objSection.dicParams.time_of_day) + fltElapsed / 60.0 * resSettings.fltContinuousClock, 24.0)
	nodAtmosphere.fltHour = fltTod
	var fltSectionWeightsArray := PackedFloat32Array()
	fltSectionWeightsArray.resize(resBiomeDefsArray.size())
	RouteField.section_weights(objSection, objSection.index_at(fltAlong), fltSectionWeightsArray, 1.0)
	nodAtmosphere.fltBiomeWeightsArray = fltSectionWeightsArray
	nodAtmosphere.fltFogExtra = 0.00025 * smoothstep(900.0, 1200.0, objSection.fltSightFwdArray[objSection.index_at(fltAlong)])
	nodCar.set_headlights(nodAtmosphere.fltNight > 0.3)
	_update_hud(objSection, fltAlong, fltLat)
	if _dicArgs.has("shots"):
		_fltShotT -= fltDelta
		if _fltShotT <= 0.0:
			_fltShotT = 4.0
			_screenshot()
	if _dicArgs.has("perf"):
		_fltPerfT -= fltDelta
		if _fltPerfT <= 0.0:
			_fltPerfT = 2.0
			var vc3W := nodStreamer.to_world(nodCar.global_position)
			print("[perf] t %.0f  fps %.0f  process %.1f ms  physics %.1f ms  s %.0f %s  world (%.0f, %.0f)  terrain cells %d pending %d  chunks %d  traffic nodes %d  physics bodies %d  objects %d" % [
				fltElapsed, Performance.get_monitor(Performance.TIME_FPS), Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
				Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, fltAlong, objSection.strCode, vc3W.x, vc3W.z,
				nodTerrain.get_cell_count(), nodTerrain.get_pending_count(), nodStreamer.chunk_count(), nodTraffic.node_count(),
				Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS), Performance.get_monitor(Performance.OBJECT_COUNT)])
			var strParts := ""
			for strPart in dicProfUsec:
				strParts += "  %s %.2f" % [strPart, float(dicProfUsec[strPart]) / 1000.0 / (2.0 * Engine.physics_ticks_per_second)]
			print("[perf] ms per physics tick:%s | draw calls %d  primitives %.0fk  objects drawn %d  video mem %.0f MB  lamps lit %d" % [strParts,
				Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000.0,
				Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME), Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, nodLamps.lit_count()])
			dicProfUsec.clear()
	if _dicArgs.has("quit-after") and fltElapsed > float(_dicArgs["quit-after"]):
		_end_run("test finished")


## True if the car is within fltMargin of the edge of any loaded road (exits, parent...).
func _near_any_road(fltMargin: float) -> bool:
	var vc3World := nodStreamer.to_world(nodCar.global_position)
	var dicRoad := {}
	nodStreamer.objField.road(vc3World.x, vc3World.z, dicRoad)
	return dicRoad.near and float(dicRoad.d) < float(dicRoad.half) + fltMargin


func _on_origin_shifted(vc3Offset: Vector3) -> void:
	nodRig.global_position -= vc3Offset
	nodCar.on_origin_shifted(vc3Offset)
	var vc3Origin := nodStreamer.origin()
	var vc3CarWorld := nodStreamer.to_world(nodCar.global_position)
	print("[game] floating origin shift by (%.0f, %.0f): world origin now (%.0f, %.0f); car at world (%.0f, %.0f, %.0f), scene (%.0f, %.0f, %.0f); section %s s=%.0f; %d road chunks and %d vehicles moved with it" % [
		vc3Offset.x, vc3Offset.z, vc3Origin.x, vc3Origin.z, vc3CarWorld.x, vc3CarWorld.y, vc3CarWorld.z,
		nodCar.global_position.x, nodCar.global_position.y, nodCar.global_position.z,
		nodStreamer.objCurrent.strCode, nodStreamer.fltPlayerS, nodStreamer.chunk_count(), nodTraffic.node_count()])


## Lateral offset of your own lane's centre from the road centre (right = positive).
func _own_lane(fltLaneWidth := 3.5) -> float:
	return (-0.5 if resSettings.bolDriveOnLeft else 0.5) * fltLaneWidth


## Road surface under a scene position, for the car: [on_road, deck_y (scene), normal].
func _ground_at(vc3ScenePos: Vector3) -> Array:
	if nodStreamer == null or nodStreamer.objField == null:
		return [false, 0.0, Vector3.UP]
	var vc3Origin := nodStreamer.origin()
	var vc3World := vc3ScenePos + vc3Origin
	var dicQuery := {}
	nodStreamer.objField.road(vc3World.x, vc3World.z, dicQuery)
	if not dicQuery.near or dicQuery.d > float(dicQuery.half) + 0.6:
		return [false, 0.0, Vector3.UP]
	var objSection: SectionData = dicQuery.sec
	var fltAlong: float = dicQuery.s
	var dicFrame := objSection.frame(fltAlong)
	# The nearest point on the road's straight pieces jumps a little along the road at each join when you
	# are off the centre line in a bend, which on a slope is a 1 cm step. Square on to the smooth
	# direction there is no jump.
	for intPass in 2:
		var fltOff: float = (vc3World - dicFrame.pos).dot(Vector3(dicFrame.tangent.x, 0.0, dicFrame.tangent.z).normalized())
		fltAlong = clampf(fltAlong + fltOff, 0.0, objSection.fltLength)
		dicFrame = objSection.frame(fltAlong)
	var vc3A: Vector3 = objSection.frame(maxf(fltAlong - 3.0, 0.0)).pos
	var vc3B: Vector3 = objSection.frame(minf(fltAlong + 3.0, objSection.fltLength)).pos
	var vc3Tangent: Vector3 = (vc3B - vc3A).normalized()
	var vc3Side: Vector3 = dicFrame.right.rotated(dicFrame.tangent, dicFrame.roll)
	var fltLat: float = (vc3World - dicFrame.pos).dot(dicFrame.right)
	var fltY: float = dicFrame.pos.y + vc3Side.y * fltLat - vc3Origin.y
	var vc3Normal := vc3Side.cross(vc3Tangent).normalized()
	if vc3Normal.y < 0.0:
		vc3Normal = -vc3Normal
	return [true, fltY, vc3Normal]


## Terrain cells wanted within radius of the car: Vector2i(built, wanted).
func _terrain_near(fltRadius: float) -> Vector2i:
	if nodTerrain._last_select.x == INF:
		return Vector2i(0, 0)
	var vc3Point := nodTerrain.to_world(nodCar.global_position)
	var intWanted := 0
	var intBuilt := 0
	for vc3Key in nodTerrain._desired:
		var fltSize := nodTerrain.settings.cell_size / float(1 << vc3Key.x)
		var objResult := Rect2(float(vc3Key.y) * fltSize, float(vc3Key.z) * fltSize, fltSize, fltSize)
		var fltDeltaX := maxf(maxf(objResult.position.x - vc3Point.x, vc3Point.x - objResult.end.x), 0.0)
		var fltDeltaZ := maxf(maxf(objResult.position.y - vc3Point.z, vc3Point.z - objResult.end.y), 0.0)
		if fltDeltaX * fltDeltaX + fltDeltaZ * fltDeltaZ < fltRadius * fltRadius:
			intWanted += 1
			if nodTerrain._nodes.has(vc3Key) and not nodTerrain._dirty.has(vc3Key):
				intBuilt += 1
	return Vector2i(intBuilt, intWanted)


func _on_terrace(objSection: SectionData, fltAlong: float, fltLat: float) -> bool:
	if objSection.dicVillage.is_empty():
		return false
	return fltAlong > objSection.dicVillage.gate_s - 5.0 and fltLat * float(objSection.dicVillage.terrace_dir) > 0.0 and absf(fltLat) < 95.0


func _respawn(strReason: String) -> void:
	var strCode: String = _dicLastGood.get("code", nodStreamer.objCurrent.strCode)
	var objSection: SectionData = nodStreamer.dicSections.get(strCode, nodStreamer.objCurrent)
	var fltAlong: float = clampf(_dicLastGood.get("s", nodStreamer.fltPlayerS) - 20.0, 5.0, objSection.fltLength - 5.0)
	var dicFrame := objSection.frame(fltAlong)
	nodCar.respawn(nodStreamer.to_scene(dicFrame.pos + dicFrame.right * _own_lane(dicFrame.lane_width)), objSection.fltHeadingArray[objSection.index_at(fltAlong)])
	nodRig.snap()
	_fltOffRoadT = 0.0
	nodHud.banner("RESPAWN", Color(1.0, 0.8, 0.3), 1.2)
	print("[game] respawn (%s) at %s s=%.0f" % [strReason, objSection.strCode, fltAlong])


func _on_entered_section(objSection: SectionData) -> void:
	print("[game] entered %s" % objSection.strCode)


## Time allowed for a whole stage (section): its reference time x the tier's time factor.
static func stage_time(objSection: SectionData) -> float:
	return objSection.fltReferenceTime * float(objSection.dicTierValues.time)


func _on_committed(objSection: SectionData) -> void:
	strRouteCodesArray.append(objSection.strCode)
	nodTraffic.register(objSection)
	if bolTimed:
		# The checkpoint reset the clock for the shorter of the two exits; the longer (usually
		# harder, twistier) exit gets the difference on top.
		var fltExtra := maxf(stage_time(objSection) - _fltProvisionalStage, 0.0)
		if fltExtra > 0.5:
			fltTimeLeft += fltExtra
			nodHud.popup("+%d s for this route" % int(fltExtra), Color(0.5, 1.0, 0.6))
	nodHud.banner("%s  -  %s" % [VRBiomes.TIER_NAMES[objSection.intTier], VRBiomes.name_of(resBiomeDefsArray, objSection.intBiome)], Color(0.8, 0.95, 1.0), 2.5)


func _checkpoint(objSection: SectionData) -> void:
	intSectionsCleared += 1
	nodAudio.play("checkpoint")
	if _bolOutOfTime:
		_bolOutOfTime = false
		nodCar.bolEngineCut = false
		nodHud.popup("MADE IT!", Color(0.5, 1.0, 0.6))
		print("[game] coasted through the checkpoint at %.0f km/h" % (nodCar.speed() * 3.6))
	if bolTimed:
		var intPoints := int(fltTimeLeft) * resSettings.resScoreTuning.intTimeLeftPoints
		fltScore += intPoints
		dicStats.time_points += intPoints
		nodHud.popup("TIME BONUS +%d" % intPoints, Color(0.6, 0.9, 1.0))
	var bolIsFinish := resSettings.intMaxSections > 0 and objSection.intSectionIndex >= resSettings.intMaxSections - 1
	print("[game] checkpoint %d at %s, time left %.1f, score %d" % [intSectionsCleared, objSection.strCode, fltTimeLeft, int(fltScore)])
	if bolIsFinish:
		_end_run("Finished")
		return
	if bolTimed:
		# New stage: the clock resets (left-over time was paid as points above) and waits while
		# you are in the village. From the exit gate it covers the few metres to the fork plus the
		# shorter of the two exits' stage times.
		var fltToFork := 5.0
		_fltProvisionalStage = INF
		for objExit in nodStreamer.children(objSection):
			_fltProvisionalStage = minf(_fltProvisionalStage, stage_time(objExit))
		if _fltProvisionalStage == INF:
			_fltProvisionalStage = objSection.fltReferenceTime * 1.15 # Exits not generated yet (rare).
		fltTimeLeft = fltToFork + _fltProvisionalStage
		_bolTimerPaused = true
		_strVillageCode = objSection.strCode
		print("[game] timer reset to %.0f s (%.0f s to the fork + %.0f s stage), paused in the village" % [fltTimeLeft, fltToFork, _fltProvisionalStage])
	nodHud.banner("CHECKPOINT %d" % intSectionsCleared, Color(0.4, 0.8, 1.0), 2.0)


func _village_exit() -> void:
	_bolTimerPaused = false
	nodAudio.play("checkpoint")
	nodHud.banner("GO!  %d s" % int(fltTimeLeft), Color(0.4, 0.8, 1.0), 1.5)
	print("[game] left the village %s: clock running, %.0f s" % [_strVillageCode, fltTimeLeft])


# ------------------------------------------------------------------ collisions and scoring

func _on_vehicle_contact(dicInfo: Dictionary) -> void:
	if not bolRunning:
		return
	var dicVehicle := nodTraffic.vehicle_from_body(dicInfo.body)
	if dicVehicle.is_empty():
		return
	var objSection: SectionData = nodStreamer.dicSections.get(dicVehicle.sec)
	if objSection == null:
		return
	var dicVt: Dictionary = TrafficSchedule.TYPES[dicVehicle.type]
	var dicFrame := objSection.frame(dicVehicle.s)
	var vc3Vfwd: Vector3 = dicFrame.tangent * float(dicVehicle.dir)
	var vc3Vvel: Vector3 = vc3Vfwd * float(dicVehicle.v)
	var vc3PlayerVel: Vector3 = dicInfo.velocity
	var vc3Normal: Vector3 = dicInfo.normal
	var vc3NormalFlat := Vector3(vc3Normal.x, 0.0, vc3Normal.z).normalized() if Vector2(vc3Normal.x, vc3Normal.z).length() > 0.01 else -vc3Vfwd
	var vc3Rel := vc3PlayerVel - vc3Vvel
	var fltClosing := absf(vc3Rel.dot(vc3NormalFlat))
	var intKind := VRDamage.REAR
	if absf(vc3NormalFlat.dot(vc3Vfwd)) < 0.4:
		intKind = VRDamage.SIDE
	elif vc3PlayerVel.dot(vc3Vfwd) < 0.0 and dicVehicle.dir != (1 if nodCar.forward().dot(objSection.frame(nodStreamer.fltPlayerS).tangent) >= 0.0 else -1):
		intKind = VRDamage.HEAD_ON
	var fltMass: float = dicVt.mass
	var intLevel := 1 if fltClosing < resSettings.fltNudgeSpeed else 2
	var fltDmg := VRDamage.amount(resSettings, intKind, fltMass, fltClosing) if bolTimed else 0.0
	if intVehicle == GameSettings.Vehicle.MOTORBIKE:
		fltDmg = minf(fltDmg * resSettings.fltBikeDamageScale, 100.0)
	dicVehicle.contact = maxi(int(dicVehicle.contact), intLevel)
	var fltSideSign := signf((nodCar.global_position - dicVehicle.node.global_position).dot(dicFrame.right)) if dicVehicle.node != null else 1.0
	if fltSideSign == 0.0:
		fltSideSign = 1.0
	var vc3Out := vc3PlayerVel
	if intLevel == 1:
		vc3Out = vc3PlayerVel * 0.95
	else:
		match intKind:
			VRDamage.REAR:
				var fltAlong := vc3PlayerVel.dot(vc3Vfwd)
				var fltMassRatio := fltMass / (fltMass + 1.0)
				var fltNewAlong := lerpf(fltAlong, float(dicVehicle.v), fltMassRatio)
				vc3Out = vc3PlayerVel - vc3Vfwd * fltAlong + vc3Vfwd * fltNewAlong
				vc3Out += dicFrame.right * fltSideSign * minf(fltClosing * 0.3 * sqrt(fltMass), 12.0)
			VRDamage.HEAD_ON:
				vc3Out = -vc3PlayerVel * 0.2 + dicFrame.right * fltSideSign * minf(fltClosing * 0.12 * sqrt(fltMass), 10.0)
			_:
				vc3Out = vc3PlayerVel - vc3NormalFlat * vc3PlayerVel.dot(vc3NormalFlat) + vc3NormalFlat * fltClosing * 0.5
		dicVehicle.brake_timer = 1.5
		dicVehicle.wobble = 1.0
		dicVehicle.v = float(dicVehicle.v) * 0.5
		fltCombo = 1.0
		dicStats.collisions += 1
		nodRig.fltShake = clampf(fltDmg / 25.0 + 0.3, 0.0, 2.0)
	nodCar.hit_vehicle(vc3Out, intLevel == 2)
	fltDamage = minf(fltDamage + fltDmg, 100.0)
	dicLastCollision = {"kind": VRDamage.KIND_NAMES[intKind], "closing": fltClosing, "damage": fltDmg, "vehicle": dicVt.name, "level": "nudge" if intLevel == 1 else "collision"}
	nodAudio.play("impact_light" if intLevel == 1 or fltDmg < 15.0 else "impact_heavy", lerpf(-12.0, 0.0, clampf(fltDmg / 40.0, 0.0, 1.0)))
	print("[game] %s with %s: closing %.1f m/s, %s, damage +%.1f -> %.1f" % [dicLastCollision.level, dicVt.name, fltClosing, dicLastCollision.kind, fltDmg, fltDamage])
	if intLevel == 2:
		nodHud.popup("%s  -%d%%" % [VRDamage.KIND_NAMES[intKind].to_upper(), int(fltDmg)], Color(1.0, 0.35, 0.3))
	if fltDamage >= 100.0:
		_end_run("Wrecked")


func _on_barrier_contact(fltClosing: float, vc3Normal: Vector3) -> void:
	if not bolRunning:
		return
	var vc3Vel := nodCar.linear_velocity
	var fltInto := vc3Vel.dot(vc3Normal)
	if fltInto < 0.0:
		vc3Vel -= vc3Normal * fltInto
	if not nodCar.bolOwnWalls:
		nodCar.set_velocity_next(vc3Vel * 0.95)
	var fltDmg := VRDamage.barrier(resSettings, fltClosing) if bolTimed else 0.0
	nodAudio.scrape(clampf(fltClosing / 8.0, 0.3, 1.0))
	if fltClosing > 10.0:
		nodAudio.play("impact_light", -10.0)
	if fltDmg > 0.0:
		fltDamage = minf(fltDamage + fltDmg, 100.0)
		nodHud.popup("BARRIER -%d%%" % int(fltDmg), Color(1.0, 0.5, 0.3))
		dicLastCollision = {"kind": "barrier", "closing": fltClosing, "damage": fltDmg, "vehicle": "-", "level": "barrier"}
		if fltDamage >= 100.0:
			_end_run("Wrecked")


## Thrown off the motorbike: the clock keeps running until you are back on it.
func _on_fell(strReason: String) -> void:
	fltCombo = 1.0
	nodAudio.play("impact_heavy", -6.0)
	nodRig.fltShake = 1.0
	if bolRunning:
		nodHud.banner("OFF THE BIKE", Color(1.0, 0.5, 0.3), 2.0)
	print("[game] rider down (%s) at %s s=%.0f lat %.1f, %.0f km/h" % [strReason, nodStreamer.objCurrent.strCode, nodStreamer.fltPlayerS, nodStreamer.fltPlayerLat, nodCar.speed() * 3.6])


## Where to get back on the motorbike: in your own lane near where you last were on the road, clear of traffic.
func _bike_restart(_vc3Crashed: Vector3) -> Transform3D:
	var objSection: SectionData = nodStreamer.dicSections.get(_dicLastGood.get("code", ""), nodStreamer.objCurrent)
	var fltWanted: float = _dicLastGood.get("s", nodStreamer.fltPlayerS)
	var fltAlong := fltWanted
	for intTry in 8:
		fltAlong = clampf(fltWanted - float(intTry) * 15.0, 5.0, objSection.fltLength - 5.0)
		if nodTraffic.is_clear(objSection, fltAlong, _own_lane(objSection.frame(fltAlong).lane_width), 14.0):
			break
	var dicFrame := objSection.frame(fltAlong)
	var vc3Point := nodStreamer.to_scene(dicFrame.pos + dicFrame.right * _own_lane(dicFrame.lane_width))
	return Transform3D(Basis(Vector3.UP, objSection.fltHeadingArray[objSection.index_at(fltAlong)] + PI), vc3Point)


func vehicle_name() -> String:
	return "motorbike" if intVehicle == GameSettings.Vehicle.MOTORBIKE else "car"


func _make_vehicle() -> BallCar:
	var nodNew: BallCar
	if intVehicle == GameSettings.Vehicle.MOTORBIKE:
		var nodRider := BikeCar.new()
		nodRider.fltTopSpeed = resSettings.fltBikeTopSpeed
		nodRider.fltWallCrashSpeed = resSettings.fltBikeWallCrashSpeed
		nodRider.resBikeScene = resSettings.resBikeScene
		nodRider.resRiderScene = resSettings.resRiderScene
		nodRider.objRestartQuery = _bike_restart
		nodRider.fell.connect(_on_fell)
		nodNew = nodRider
	else:
		nodNew = BallCar.new()
		nodNew.fltTopSpeed = resSettings.fltTopSpeed
		nodNew.fltBoostSpeed = resSettings.fltBoostSpeed
		nodNew.fltBoostAccel = resSettings.fltBoostAccel
		nodNew.fltBoostSeconds = maxf(resSettings.fltBoostSeconds, 0.1)
		nodNew.fltBoostRefill = maxf(resSettings.fltBoostRefill, 0.1)
	nodNew.name = "Car"
	nodNew.objGroundQuery = _ground_at
	return nodNew


func _tier_mult() -> float:
	return resSettings.resScoreTuning.fltTierMultiplierArray[nodStreamer.objCurrent.intTier]


func _add_points(fltBase: float, strLabel: String, colColour: Color, strKind: String) -> void:
	var intPoints := int(round(fltBase * _tier_mult() * fltCombo))
	fltScore += intPoints
	if strKind == "pass":
		dicStats.pass_points += intPoints
	else:
		dicStats.bonus_points += intPoints
	nodHud.popup("%s +%d" % [strLabel, intPoints], colColour)
	if intPoints > 0:
		nodAudio.play("bonus", -8.0, 1.0 + minf(fltCombo - 1.0, 1.0) * 0.3)


func _on_overtake(dicInfo: Dictionary) -> void:
	if not bolTimed or not bolRunning:
		return
	var dicVehicle: Dictionary = dicInfo.vehicle
	var resTuning := resSettings.resScoreTuning
	var fltBase := float([resTuning.intPassSmall, resTuning.intPassMedium, resTuning.intPassBus][dicVehicle.type])
	if fltElapsed - fltLastPassTime < resTuning.fltComboWindow:
		fltCombo = minf(fltCombo + resTuning.fltComboStep, resTuning.fltComboMax)
	fltLastPassTime = fltElapsed
	var intLevel: int = dicInfo.contact
	var fltFactor := 1.0 if intLevel == 0 else (0.5 if intLevel == 1 else 0.0)
	var strLabel: String = ["CLEAN", "NUDGE", "HIT"][intLevel]
	dicStats[["clean", "nudge", "hit"][intLevel]] += 1
	if dicInfo.blind and intLevel == 0:
		fltFactor *= 1.0 + resTuning.fltBlindFactor
		strLabel = "BLIND " + strLabel
		dicStats.blind += 1
	if intLevel == 0:
		nodCar.add_boost(resSettings.fltBoostPerBonus)
	_add_points(fltBase * fltFactor, strLabel, Color(1.0, 0.9, 0.3) if intLevel == 0 else Color(0.9, 0.7, 0.4), "pass")
	if dicInfo.streak >= 3 and intLevel == 0:
		dicStats.train += 1
		_add_points(float(resTuning.intTrainPoints), "TRAIN x%d" % dicInfo.streak, Color(0.6, 1.0, 0.9), "bonus")


func _on_near_miss(dicInfo: Dictionary) -> void:
	if not bolTimed or not bolRunning:
		return
	var resTuning := resSettings.resScoreTuning
	var dicVehicle: Dictionary = dicInfo.vehicle
	var fltSize: float = TrafficSchedule.TYPES[dicVehicle.type].size
	var fltGapFactor := lerpf(3.0, 1.0, clampf((float(dicInfo.gap) - 0.3) / 1.2, 0.0, 1.0))
	var fltPoints := float(resTuning.intNearMissPoints) * fltSize * fltGapFactor
	var strLabel := "NEAR MISS"
	if dicInfo.centre:
		fltPoints *= resTuning.fltCentreLaneFactor
		strLabel = "CENTRE-LANE " + strLabel
	dicStats.near_miss += 1
	nodCar.add_boost(resSettings.fltBoostPerBonus)
	_add_points(fltPoints, strLabel, Color(1.0, 0.6, 1.0), "bonus")


func _on_threading(dicInfo: Dictionary) -> void:
	if not bolTimed or not bolRunning:
		return
	var resTuning := resSettings.resScoreTuning
	var fltBlend: float = dicInfo.time
	var fltPoints := float(resTuning.intThreadingPoints) * (resTuning.fltThreadingWindow - fltBlend) / resTuning.fltThreadingWindow
	var strLabel := "THREADING %.1fs" % fltBlend
	if dicInfo.centre:
		fltPoints *= resTuning.fltCentreLaneFactor
		strLabel = "CENTRE-LANE " + strLabel
	dicStats.threading += 1
	nodCar.add_boost(resSettings.fltBoostPerBonus)
	_add_points(fltPoints, strLabel, Color(0.5, 1.0, 1.0), "bonus")


# ------------------------------------------------------------------ repair

func _update_repair(objSection: SectionData, fltAlong: float, fltLat: float, fltDelta: float) -> void:
	var strText := ""
	_bolRepairing = false
	if not objSection.dicVillage.is_empty() and bolTimed:
		var dicVehicle := objSection.dicVillage
		var bolInBay: bool = absf(fltAlong - float(dicVehicle.bay_s)) < dicVehicle.bay_size.y * 0.5 and absf(fltLat - float(dicVehicle.bay_lat)) < dicVehicle.bay_size.x * 0.5
		if bolInBay:
			if fltDamage <= 0.0:
				strText = "REPAIR BAY - no damage"
			elif nodCar.speed() > 2.0:
				strText = "REPAIR BAY - stop to repair (%d%%)" % int(fltDamage)
			else:
				match resSettings.intRepairMode:
					GameSettings.RepairMode.TIME_COST:
						fltDamage = maxf(fltDamage - resSettings.fltRepairRate * fltDelta, 0.0)
						_bolRepairing = true
					GameSettings.RepairMode.FREE_FULL:
						fltDamage = 0.0
					GameSettings.RepairMode.PARTIAL:
						if not dicVehicle.has("repaired"):
							fltDamage = maxf(fltDamage - resSettings.fltRepairAmount, 0.0)
				strText = "REPAIRING %d%% -> 0%%  (the clock is running)" % int(fltDamage)
		elif fltAlong > float(dicVehicle.gate_s) and fltAlong < float(dicVehicle.bay_s) and fltDamage > 0.0:
			strText = "Repair bay ahead on the %s" % ("left" if float(dicVehicle.bay_lat) < 0.0 else "right")
	nodAudio.set_repairing(_bolRepairing)
	nodHud.set_meta("repair_text", strText)


# ------------------------------------------------------------------ HUD and debug

func _update_hud(objSection: SectionData, fltAlong: float, fltLat: float) -> void:
	var strFork := ""
	if fltAlong > objSection.fltLength - 900.0 and not objSection.dicVillage.is_empty():
		var dicKidsArray := []
		if not (resSettings.intMaxSections > 0 and objSection.intSectionIndex >= resSettings.intMaxSections - 1):
			for intChoice in 2:
				dicKidsArray.append(objMap.params(objSection.intSectionIndex + 1, objSection.intPathBits | (intChoice << objSection.intSectionIndex)))
			var intEasy: int = mini(dicKidsArray[0].tier, dicKidsArray[1].tier)
			var strPartsArray := []
			for intChoice in 2:
				var dicParams: Dictionary = dicKidsArray[intChoice]
				var strWord: String = "EASIER" if dicParams.tier == intEasy and dicKidsArray[0].tier != dicKidsArray[1].tier else ("HARDER" if dicKidsArray[0].tier != dicKidsArray[1].tier else VRBiomes.TIER_NAMES[dicParams.tier])
				strPartsArray.append("%s %s x%.1f  lvl %+d  %s, %s" % ["<<" if intChoice == 0 else ">>", strWord, resSettings.resScoreTuning.fltTierMultiplierArray[dicParams.tier],
					int(dicParams.level_delta), VRBiomes.name_of(resBiomeDefsArray, dicParams.biome), "twisty" if dicParams.character < 0.35 else ("straight" if dicParams.character > 0.65 else "mixed")])
			strFork = "FORK AHEAD\n%s     |     %s" % [strPartsArray[0], strPartsArray[1]]
		else:
			strFork = "FINISH AHEAD"
	if _fltWrongWayT > 2.0:
		strFork = "WRONG WAY"
	nodHud.set_values({
		"speed": absf(nodCar.forward_speed()), "timed": bolTimed, "time_left": fltTimeLeft, "timer_state": "paused" if _bolTimerPaused else ("out" if _bolOutOfTime else ""), "distance": fltDistance,
		"score": int(fltScore), "combo": fltCombo, "code": objSection.strCode, "tier": "%s  L%d" % [VRBiomes.TIER_NAMES[objSection.intTier], objSection.intLevel],
		"biome": VRBiomes.name_of(resBiomeDefsArray, objSection.intBiome), "progress": clampf(fltAlong / objSection.fltLength, 0.0, 1.0),
		"camera": CameraRig.MODE_NAMES[nodRig.intMode], "damage": fltDamage, "fork": strFork,
		"repair": nodHud.get_meta("repair_text", ""), "boost": nodCar.fltBoostMeter if nodCar.has_boost() else -1.0, "boosting": nodCar.bolBoosting,
	})
	if nodHud.bolDebugVisible:
		nodHud.set_debug(_debug_text(objSection, fltAlong, fltLat))
	if _strDebugPrintCode != objSection.strCode:
		_strDebugPrintCode = objSection.strCode
		print(_section_block(objSection))


func _section_block(objSection: SectionData) -> String:
	var dicParams := objSection.dicParams
	var dicInfo: Dictionary = objSection.dicTierValues
	var intTypesArray := [0, 0, 0]
	for dicVehicle in objSection.dicTrafficArray:
		intTypesArray[dicVehicle.type] += 1
	return "[section] %s path %s seed %d | tier %s level %d biome %s (from %s) | character %.2f twist x%.2f | width x%.2f cliffiness %.2f asym %.2f | raised %.2f hilly %.2f height %.0f-%.0f m | tod %.1f h | traffic %d (small %d, medium %d, bus %d) density %.2f centre-lane %.2f | pass zones %d, straights %d, 3-lane %d | ref %.0f s, bonus %.0f s | attempts %d" % [
		objSection.strCode, dicParams.path, objSection.intSectionSeed, VRBiomes.TIER_NAMES[objSection.intTier], objSection.intLevel, VRBiomes.name_of(resBiomeDefsArray, objSection.intBiome), VRBiomes.name_of(resBiomeDefsArray, objSection.intParentBiome),
		dicParams.character, dicInfo.twist, dicParams.width_scale, dicParams.cliffiness, dicParams.asymmetry, dicParams.raised_amount, dicParams.get("hilliness", 0.0), dicParams.road_height_min, dicParams.road_height_max,
		dicParams.time_of_day, objSection.dicTrafficArray.size(), intTypesArray[0], intTypesArray[1], intTypesArray[2], dicInfo.traffic * resSettings.fltTrafficDensityScale, dicInfo.centre_lane,
		objSection.objPassZonesArray.size(), objSection.objStraightsArray.size(), objSection.objLaneZonesArray.size(), objSection.fltReferenceTime, objSection.fltReferenceTime * dicInfo.time, objSection.intAttempts]


func _params_lines(dicParams: Dictionary, objSection: SectionData) -> Array:
	var dicInfo: Dictionary = dicParams.tier_values
	var strOutArray := [
		"code %s  path %s" % [dicParams.code, dicParams.path], "tier %s  x%.1f  difficulty %d/%d (%+d)" % [VRBiomes.TIER_NAMES[dicParams.tier], resSettings.resScoreTuning.fltTierMultiplierArray[dicParams.tier], dicParams.level, resSettings.intMaxDifficulty, dicParams.level_delta],
		"biome %s (from %s)" % [VRBiomes.name_of(resBiomeDefsArray, dicParams.biome), VRBiomes.name_of(resBiomeDefsArray, dicParams.parent_biome)],
		"character %.2f (%s)" % [dicParams.character, "twisty" if dicParams.character < 0.35 else ("straight" if dicParams.character > 0.65 else "mixed")],
		"twist x%.2f  width x%.2f" % [dicInfo.twist, dicParams.width_scale], "cliffiness %.2f  asym %.2f" % [dicParams.cliffiness, dicParams.asymmetry],
		"raised %.2f  height %.0f-%.0f" % [dicParams.raised_amount, dicParams.road_height_min, dicParams.road_height_max],
		"time of day %.1f h" % dicParams.time_of_day, "traffic x%.2f  fast %.2f  centre %.2f" % [dicInfo.traffic, dicInfo.fast, dicInfo.centre_lane],
		"pass zones (tier) %d" % dicInfo.pass_zones,
	]
	if objSection != null:
		strOutArray.append("ref %.0f s  bonus %.0f s  vehicles %d" % [objSection.fltReferenceTime, objSection.fltReferenceTime * dicInfo.time, objSection.dicTrafficArray.size()])
		strOutArray.append("zones %d  straights %d  3-lane %d" % [objSection.objPassZonesArray.size(), objSection.objStraightsArray.size(), objSection.objLaneZonesArray.size()])
	return strOutArray


func _debug_text(objSection: SectionData, fltAlong: float, fltLat: float) -> String:
	var intIndex := objSection.index_at(fltAlong)
	var strLinesArray := ["DEBUG (F4)  seed %d" % intWorldSeed, "-- current"]
	strLinesArray.append_array(_params_lines(objSection.dicParams, objSection))
	var dicKidsArray := []
	if not (resSettings.intMaxSections > 0 and objSection.intSectionIndex >= resSettings.intMaxSections - 1):
		for intChoice in 2:
			dicKidsArray.append(objMap.params(objSection.intSectionIndex + 1, objSection.intPathBits | (intChoice << objSection.intSectionIndex)))
		var strAArray := _params_lines(dicKidsArray[0], nodStreamer.dicSections.get(dicKidsArray[0].code))
		var strBArray := _params_lines(dicKidsArray[1], nodStreamer.dicSections.get(dicKidsArray[1].code))
		strLinesArray.append("-- exits: LEFT  |  RIGHT   (* = differs)")
		for intIndexJ in mini(strAArray.size(), strBArray.size()):
			strLinesArray.append("%s %s  |  %s" % ["*" if strAArray[intIndexJ] != strBArray[intIndexJ] and intIndexJ > 0 else " ", strAArray[intIndexJ], strBArray[intIndexJ]])
	strLinesArray.append("-- live")
	strLinesArray.append("s %.0f / %.0f  lat %.1f  ref speed %.0f km/h" % [fltAlong, objSection.fltLength, fltLat, objSection.fltRefSpeedArray[intIndex] * 3.6])
	strLinesArray.append("sight fwd %.0f m  overtaking %s  lanes %s" % [objSection.fltSightFwdArray[intIndex], "yes" if objSection.intPassingArray[intIndex] == 1 else "no", "3" if objSection.fltThreeLaneArray[intIndex] > 0.5 else "2"])
	strLinesArray.append("grip %.2f  damage %.1f  combo x%.1f" % [nodCar.fltGrip, fltDamage, fltCombo])
	strLinesArray.append("traffic active %d  nodes %d" % [nodTraffic.active_count(), nodTraffic.node_count()])
	strLinesArray.append("barrier damage %s (GameSettings)" % ("ON" if resSettings.bolBarrierDamage else "off"))
	if not dicLastCollision.is_empty():
		strLinesArray.append("last hit: %s %s %.1f m/s  -%.1f" % [dicLastCollision.level, dicLastCollision.kind, dicLastCollision.closing, dicLastCollision.damage])
	strLinesArray.append("terrain cells %d pending %d  road chunks %d" % [nodTerrain.get_cell_count(), nodTerrain.get_pending_count(), nodStreamer.chunk_count()])
	nodProgress.dicStats = {"terrain cells": nodTerrain.get_cell_count(), "terrain pending": nodTerrain.get_pending_count(),
		"road chunks": nodStreamer.chunk_count(), "jobs pending": nodStreamer.pending_jobs(), "sections": nodStreamer.dicSections.size(),
		"traffic active": nodTraffic.active_count()}
	return "\n".join(strLinesArray)


# ------------------------------------------------------------------ end of run

func _end_run(strReason: String) -> void:
	if not bolRunning:
		return
	bolRunning = false
	strEndReason = strReason
	nodCar.bolControlsEnabled = false
	var dicRun := {"score": int(fltScore), "distance": int(fltDistance), "sections": intSectionsCleared, "reason": strReason,
		"route": ",".join(strRouteCodesArray), "time": int(fltElapsed)}
	var dicBest := {}
	if bolTimed:
		dicBest = VRScores.submit(resSettings, intWorldSeed, dicRun, bolPractice, vehicle_name())
	print("[game] vertical jolts over 15 m/s^2 on the road: %d" % intBumpCount)
	print("[game] run ended: %s | score %d | %.1f km | sections %d | passes clean %d nudge %d hit %d | near misses %d threading %d blind %d trains %d | collisions %d | route %s" % [
		strReason, int(fltScore), fltDistance / 1000.0, intSectionsCleared, dicStats.clean, dicStats.nudge, dicStats.hit, dicStats.near_miss,
		dicStats.threading, dicStats.blind, dicStats.train, dicStats.collisions, dicRun.route])
	if _dicArgs.has("quit-after"):
		get_tree().quit()
		return
	_show_results(dicRun, dicBest)


func _show_results(dicRun: Dictionary, dicBest: Dictionary) -> void:
	_nodResultsLayer = CanvasLayer.new()
	_nodResultsLayer.layer = 40
	add_child(_nodResultsLayer)
	var nodPanel := PanelContainer.new()
	nodPanel.set_anchors_preset(Control.PRESET_CENTER)
	nodPanel.position = Vector2(-300, -260)
	nodPanel.custom_minimum_size = Vector2(600, 520)
	_nodResultsLayer.add_child(nodPanel)
	var nodBox := VBoxContainer.new()
	nodBox.add_theme_constant_override("separation", 6)
	nodPanel.add_child(nodBox)
	var strLinesArray := [
		dicRun.reason.to_upper(), "", "Score  %d" % dicRun.score, "Distance  %.1f km   Sections  %d" % [dicRun.distance / 1000.0, dicRun.sections],
		"Passes: clean %d  nudge %d  hit %d   (%d pts)" % [dicStats.clean, dicStats.nudge, dicStats.hit, dicStats.pass_points],
		"Near misses %d  Threading %d  Blind %d  Trains %d  (%d pts)" % [dicStats.near_miss, dicStats.threading, dicStats.blind, dicStats.train, dicStats.bonus_points],
		"Time bonus %d pts   Collisions %d" % [dicStats.time_points, dicStats.collisions], "",
	]
	if not dicBest.is_empty():
		strLinesArray.append("Best for seed %d by %s: %d%s" % [intWorldSeed, vehicle_name(), dicBest.seed_best.get("score", 0), "   NEW BEST!" if dicBest.new_seed else ""])
		strLinesArray.append("Best overall by %s: %d%s" % [vehicle_name(), dicBest.overall_best.get("score", 0), "   NEW BEST!" if dicBest.new_overall else ""])
		if bolPractice:
			strLinesArray.append("(practice run from a section code: not counted for the seed best)")
	strLinesArray.append("")
	strLinesArray.append("Route: " + dicRun.route)
	for strText in strLinesArray:
		var nodLabel := Label.new()
		nodLabel.text = strText
		nodLabel.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		nodLabel.add_theme_font_size_override("font_size", 26 if strText == strLinesArray[0] else 16)
		nodBox.add_child(nodLabel)
	var nodAgain := Button.new()
	nodAgain.text = "Drive again (same seed)"
	nodAgain.pressed.connect(func() -> void:
		dicPendingStart = {"seed": intWorldSeed, "free": not bolTimed, "camera": int(nodRig.intMode), "vehicle": intVehicle}
		get_tree().reload_current_scene())
	nodBox.add_child(nodAgain)
	var nodMenu := Button.new()
	nodMenu.text = "Menu"
	nodMenu.pressed.connect(func() -> void: get_tree().reload_current_scene())
	nodBox.add_child(nodMenu)


func _show_menu() -> void:
	_nodMenu = CanvasLayer.new()
	add_child(_nodMenu)
	var nodPanel := PanelContainer.new()
	nodPanel.set_anchors_preset(Control.PRESET_CENTER)
	nodPanel.position = Vector2(-260, -230)
	nodPanel.custom_minimum_size = Vector2(520, 460)
	_nodMenu.add_child(nodPanel)
	var nodBox := VBoxContainer.new()
	nodBox.add_theme_constant_override("separation", 10)
	nodPanel.add_child(nodBox)
	var nodTitle := Label.new()
	nodTitle.text = "VALLEY ROAD"
	nodTitle.add_theme_font_size_override("font_size", 40)
	nodTitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nodBox.add_child(nodTitle)
	var nodMode := OptionButton.new()
	nodMode.add_item("Timed (traffic, score)")
	nodMode.add_item("Free drive (no timer, no traffic)")
	nodMode.selected = int(resSettings.intMode)
	nodBox.add_child(nodMode)
	var nodVehicle := OptionButton.new()
	nodVehicle.add_item("Car (boost)")
	nodVehicle.add_item("Motorbike (faster, but you can fall off)")
	nodVehicle.selected = int(resSettings.intVehicle)
	nodBox.add_child(nodVehicle)
	var nodSeedEdit := LineEdit.new()
	nodSeedEdit.placeholder_text = "World seed (empty = random)"
	nodSeedEdit.text = str(resSettings.intWorldSeed) if resSettings.intWorldSeed != 0 else ""
	nodBox.add_child(nodSeedEdit)
	var nodCodeEdit := LineEdit.new()
	nodCodeEdit.placeholder_text = "Start from section code, e.g. 48213-3-5 (optional)"
	nodCodeEdit.text = resSettings.strStartCode
	nodBox.add_child(nodCodeEdit)
	var nodCam := OptionButton.new()
	for intCount in CameraRig.MODE_NAMES:
		nodCam.add_item(intCount)
	nodCam.selected = 2
	nodBox.add_child(nodCam)
	var nodInfo := Label.new()
	nodInfo.text = "W/S or Up/Down: accelerate / brake (reverse)\nA/D or Left/Right: steer   Shift: boost (car)   C: camera   R: back to road\nF3: generation progress   F4: debug values\nOther options: GameSettings on the Game node (Inspector)."
	nodInfo.add_theme_font_size_override("font_size", 13)
	nodBox.add_child(nodInfo)
	var nodStart := Button.new()
	nodStart.text = "START"
	nodStart.custom_minimum_size = Vector2(0, 44)
	nodBox.add_child(nodStart)
	nodStart.pressed.connect(func() -> void:
		var intSd := int(nodSeedEdit.text) if nodSeedEdit.text.is_valid_int() else 0
		_nodMenu.queue_free()
		_start({"seed": intSd, "code": nodCodeEdit.text.strip_edges(), "free": nodMode.selected == 1, "camera": nodCam.selected, "vehicle": nodVehicle.selected}))


func _screenshot() -> void:
	var resImage := get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute("user://shots")
	var strPath := "user://shots/shot_%03d.png" % int(fltElapsed)
	resImage.save_png(strPath)
	print("[game] screenshot %s" % ProjectSettings.globalize_path(strPath))


# ------------------------------------------------------------------ test autopilot

func _bot_drive(nodChild: BallCar) -> Vector2:
	var objSection := nodStreamer.objCurrent
	var fltAlong := nodStreamer.fltPlayerS
	var fltSpeed := nodChild.speed()
	var fltLook := 14.0 + fltSpeed * 0.9
	var objTargetSec := objSection
	var fltTargetAlong := fltAlong + fltLook
	# The exit this autopilot wants (--bot=0 left, --bot=1 right), whatever the game thinks yet.
	var objCommitted := nodStreamer.objCommittedSec
	var objKidsArray := nodStreamer.children(objCommitted)
	var objChoice: SectionData = objKidsArray[int(_dicArgs.get("bot", "1")) % objKidsArray.size()] if not objKidsArray.is_empty() else null
	if objSection != objCommitted and objChoice != null:
		objTargetSec = objChoice
		fltTargetAlong = objChoice.project(nodStreamer.to_world(nodChild.global_position), 20.0).x + fltLook
	elif fltTargetAlong > objSection.fltLength:
		if objChoice != null and objSection == objCommitted:
			objTargetSec = objChoice
			fltTargetAlong -= objSection.fltLength
		else:
			fltTargetAlong = objSection.fltLength - 1.0
	var dicFrame := objTargetSec.frame(fltTargetAlong)
	var vc3Target: Vector3 = nodStreamer.to_scene(dicFrame.pos + dicFrame.right * _own_lane(dicFrame.lane_width))
	var vc3To := vc3Target - nodChild.global_position
	var fltWant := atan2(vc3To.x, vc3To.z)
	var fltError := wrapf(fltWant - nodChild.fltYaw, -PI, PI)
	var fltSteer := clampf(-fltError * 2.2, -1.0, 1.0)
	var fltRef: float = objTargetSec.fltRefSpeedArray[objTargetSec.index_at(fltTargetAlong)] * 0.92
	# Hold back behind traffic in our lane.
	for dicVehicle in nodTraffic.dicVehiclesArray:
		if dicVehicle.spawned and not dicVehicle.done and dicVehicle.dir > 0 and dicVehicle.sec == objSection.strCode:
			var fltDist: float = float(dicVehicle.s) - fltAlong
			if fltDist > 0.0 and fltDist < 45.0 and absf(float(dicVehicle.lat) - nodStreamer.fltPlayerLat) < 2.5:
				fltRef = minf(fltRef, float(dicVehicle.v) - 1.0)
	var fltThr := 1.0 if fltSpeed < fltRef else (-1.0 if fltSpeed > fltRef + 3.0 else 0.0)
	return Vector2(fltSteer, fltThr)
