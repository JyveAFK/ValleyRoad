class_name AudioDirector
extends Node
## Plays the (placeholder) sounds through named buses: Engine, Traffic, SFX, Ambient, UI.

var nodCar: BallCar
var _nodEngine: AudioStreamPlayer
var _nodSkid: AudioStreamPlayer
var _nodRepair: AudioStreamPlayer
var _nodWind: AudioStreamPlayer
var _nodRiver: AudioStreamPlayer
var _nodScrape: AudioStreamPlayer
var _fltScrapeLevel := 0.0 # 0..1, set by barrier contact, fades out by itself.
var _dicStreams := {}
var _dicOneshots := {}


func _ready() -> void:
	for strBus in ["Engine", "Traffic", "SFX", "Ambient", "UI"]:
		if AudioServer.get_bus_index(strBus) < 0:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, strBus)
			AudioServer.set_bus_send(AudioServer.bus_count - 1, "Master")
	_nodEngine = _loop("engine_loop", "Engine", -8.0)
	_nodSkid = _loop("tyre_skid", "SFX", -80.0)
	_nodRepair = _loop("repair_loop", "SFX", -80.0)
	_nodWind = _loop("wind_loop", "Ambient", -30.0)
	_nodRiver = _loop("river_loop", "Ambient", -24.0)
	_nodScrape = _loop("scrape", "SFX", -80.0)


func _stream(strSoundName: String) -> AudioStream:
	if not _dicStreams.has(strSoundName):
		_dicStreams[strSoundName] = VRSounds.get_stream(strSoundName)
	return _dicStreams[strSoundName]


func _loop(strSoundName: String, strBus: String, fltDb: float) -> AudioStreamPlayer:
	var nodPlayer := AudioStreamPlayer.new()
	nodPlayer.stream = _stream(strSoundName)
	nodPlayer.bus = strBus
	nodPlayer.volume_db = fltDb
	add_child(nodPlayer)
	nodPlayer.play()
	return nodPlayer


## A copy of the stream that never loops, for one-shot players (a looping stream on a one-shot
## player would play forever and pile up with every hit).
func _oneshot(strSoundName: String) -> AudioStream:
	if not _dicOneshots.has(strSoundName):
		var resTool := _stream(strSoundName)
		if resTool is AudioStreamWAV and resTool.loop_mode != AudioStreamWAV.LOOP_DISABLED:
			resTool = resTool.duplicate()
			resTool.loop_mode = AudioStreamWAV.LOOP_DISABLED
		_dicOneshots[strSoundName] = resTool
	return _dicOneshots[strSoundName]


## Barrier contact: raises the scrape loop's level (0..1); it fades out within about 0.3 s.
func scrape(fltLevel: float) -> void:
	_fltScrapeLevel = maxf(_fltScrapeLevel, clampf(fltLevel, 0.0, 1.0))


func play(strSoundName: String, fltDb := 0.0, fltPitch := 1.0) -> void:
	var nodPlayer := AudioStreamPlayer.new()
	nodPlayer.stream = _oneshot(strSoundName)
	nodPlayer.bus = "UI" if strSoundName in ["ui_click", "checkpoint", "bonus"] else "SFX"
	nodPlayer.volume_db = fltDb
	nodPlayer.pitch_scale = fltPitch
	add_child(nodPlayer)
	nodPlayer.play()
	nodPlayer.finished.connect(nodPlayer.queue_free)


func play_at(strSoundName: String, vc3Where: Vector3, nodParent: Node, fltDb := 0.0) -> void:
	var nodPlayer := AudioStreamPlayer3D.new()
	nodPlayer.stream = _oneshot(strSoundName)
	nodPlayer.bus = "Traffic"
	nodPlayer.volume_db = fltDb
	nodPlayer.unit_size = 20.0
	nodParent.add_child(nodPlayer)
	nodPlayer.global_position = vc3Where
	nodPlayer.play()
	nodPlayer.finished.connect(nodPlayer.queue_free)


func set_repairing(bolOn: bool) -> void:
	_nodRepair.volume_db = -10.0 if bolOn else -80.0


func _process(fltDelta: float) -> void:
	if nodCar == null:
		return
	var fltSpeed := absf(nodCar.forward_speed())
	var fltBlend := clampf(fltSpeed / nodCar.fltTopSpeed, 0.0, 1.0)
	_nodEngine.pitch_scale = lerpf(0.6, 2.2, fltBlend) + nodCar.fltThrottle * 0.08
	_nodEngine.volume_db = lerpf(-14.0, -6.0, maxf(nodCar.fltThrottle, fltBlend * 0.6))
	var fltSlip := absf(nodCar.linear_velocity.dot(nodCar.forward().cross(Vector3.UP)))
	_nodSkid.volume_db = lerpf(-80.0, -8.0, clampf((fltSlip - 3.0) / 8.0, 0.0, 1.0)) if nodCar.bolGrounded else -80.0
	_nodWind.volume_db = lerpf(-34.0, -14.0, fltBlend)
	_fltScrapeLevel = move_toward(_fltScrapeLevel, 0.0, fltDelta * 3.5)
	_nodScrape.volume_db = linear_to_db(maxf(_fltScrapeLevel, 0.0001)) - 6.0
