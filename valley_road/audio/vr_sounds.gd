class_name VRSounds
extends RefCounted
## Placeholder sounds, synthesised. tools/make_placeholder_sounds.gd writes them to
## valley_road/audio/sounds/*.wav; at runtime the files are used if present (drop real sounds in
## under the same names), otherwise they are synthesised in memory.

const DIR := "res://valley_road/audio/sounds/"
const RATE := 22050
const NAMES := ["engine_loop", "traffic_car_loop", "traffic_bus_loop", "tyre_skid", "horn_car", "horn_bus",
	"impact_light", "impact_heavy", "scrape", "checkpoint", "bonus", "repair_loop", "ui_click",
	"damage_warning", "wind_loop", "river_loop"]
const LOOPS := ["engine_loop", "traffic_car_loop", "traffic_bus_loop", "tyre_skid", "repair_loop", "scrape", "wind_loop", "river_loop"]


static func get_stream(strSoundName: String) -> AudioStream:
	var strPath := DIR + strSoundName + ".wav"
	if ResourceLoader.exists(strPath):
		var resSettings = load(strPath)
		if resSettings != null:
			if resSettings is AudioStreamWAV and LOOPS.has(strSoundName):
				resSettings.loop_mode = AudioStreamWAV.LOOP_FORWARD
				resSettings.loop_end = resSettings.data.size() / 2
			return resSettings
	return make(strSoundName)


static func make(strSoundName: String) -> AudioStreamWAV:
	var fltSamplesArray := PackedFloat32Array()
	var objRng := RandomNumberGenerator.new()
	objRng.seed = strSoundName.hash()
	match strSoundName:
		"engine_loop":
			fltSamplesArray = _tone(1.0, func(fltBlend): return 0.45 * _saw(fltBlend * 55.0) + 0.25 * _sq(fltBlend * 110.0) + 0.1 * sin(TAU * fltBlend * 27.5))
		"traffic_car_loop":
			fltSamplesArray = _tone(1.0, func(fltBlend): return 0.4 * _saw(fltBlend * 70.0) + 0.2 * _sq(fltBlend * 140.0))
		"traffic_bus_loop":
			fltSamplesArray = _tone(1.0, func(fltBlend): return 0.5 * _saw(fltBlend * 38.0) + 0.3 * _sq(fltBlend * 19.0))
		"tyre_skid", "scrape", "wind_loop", "river_loop":
			var fltCut: float = {"tyre_skid": 0.35, "scrape": 0.6, "wind_loop": 0.03, "river_loop": 0.08}[strSoundName]
			var fltY := 0.0
			fltSamplesArray.resize(RATE)
			for intIndex in RATE:
				fltY = lerpf(fltY, objRng.randf_range(-1.0, 1.0), fltCut)
				fltSamplesArray[intIndex] = fltY * (0.6 if strSoundName != "tyre_skid" else 0.5 + 0.3 * sin(TAU * float(intIndex) / RATE * 9.0))
		"horn_car":
			fltSamplesArray = _tone(0.5, func(fltBlend): return 0.35 * (_sq(fltBlend * 420.0) + _sq(fltBlend * 530.0)) * _env(fltBlend, 0.5))
		"horn_bus":
			fltSamplesArray = _tone(0.8, func(fltBlend): return 0.35 * (_sq(fltBlend * 220.0) + _sq(fltBlend * 277.0)) * _env(fltBlend, 0.8))
		"impact_light", "impact_heavy":
			var fltDur := 0.25 if strSoundName == "impact_light" else 0.7
			fltSamplesArray.resize(int(fltDur * RATE))
			for intIndex in fltSamplesArray.size():
				var fltBlend := float(intIndex) / RATE
				var fltThump := sin(TAU * fltBlend * (60.0 if strSoundName == "impact_heavy" else 120.0)) * exp(-fltBlend * 8.0)
				fltSamplesArray[intIndex] = (objRng.randf_range(-1.0, 1.0) * exp(-fltBlend * 14.0) * 0.8 + fltThump) * 0.8
		"checkpoint":
			fltSamplesArray = _tone(0.6, func(fltBlend): return 0.4 * sin(TAU * fltBlend * (660.0 if fltBlend < 0.2 else 880.0)) * _env(fltBlend, 0.6))
		"bonus":
			fltSamplesArray = _tone(0.3, func(fltBlend): return 0.35 * sin(TAU * fltBlend * (880.0 + fltBlend * 1200.0)) * _env(fltBlend, 0.3))
		"repair_loop":
			fltSamplesArray = _tone(0.5, func(fltBlend): return 0.25 * _sq(fltBlend * 8.0) * sin(TAU * fltBlend * 300.0))
		"ui_click":
			fltSamplesArray = _tone(0.06, func(fltBlend): return 0.4 * sin(TAU * fltBlend * 1500.0) * exp(-fltBlend * 60.0))
		"damage_warning":
			fltSamplesArray = _tone(0.4, func(fltBlend): return 0.3 * _sq(fltBlend * 440.0) * (1.0 if fmod(fltBlend, 0.2) < 0.1 else 0.0))
		_:
			fltSamplesArray = _tone(0.2, func(fltBlend): return sin(TAU * fltBlend * 440.0) * 0.3)
	return _wav(fltSamplesArray, LOOPS.has(strSoundName))


static func _tone(fltDur: float, objWave: Callable) -> PackedFloat32Array:
	var fltOutArray := PackedFloat32Array()
	fltOutArray.resize(int(fltDur * RATE))
	for intIndex in fltOutArray.size():
		fltOutArray[intIndex] = objWave.call(float(intIndex) / RATE)
	return fltOutArray


static func _saw(fltX: float) -> float:
	return 2.0 * (fltX - floorf(fltX + 0.5))


static func _sq(fltX: float) -> float:
	return 1.0 if fmod(fltX, 1.0) < 0.5 else -1.0


static func _env(fltBlend: float, fltDur: float) -> float:
	return smoothstep(0.0, 0.01, fltBlend) * smoothstep(fltDur, fltDur * 0.7, fltBlend)


static func _wav(fltSamplesArray: PackedFloat32Array, bolLoop: bool) -> AudioStreamWAV:
	var intDataArray := PackedByteArray()
	intDataArray.resize(fltSamplesArray.size() * 2)
	for intIndex in fltSamplesArray.size():
		intDataArray.encode_s16(intIndex * 2, int(clampf(fltSamplesArray[intIndex], -1.0, 1.0) * 32000.0))
	var resWeights := AudioStreamWAV.new()
	resWeights.format = AudioStreamWAV.FORMAT_16_BITS
	resWeights.mix_rate = RATE
	resWeights.stereo = false
	resWeights.data = intDataArray
	if bolLoop:
		resWeights.loop_mode = AudioStreamWAV.LOOP_FORWARD
		resWeights.loop_begin = 0
		resWeights.loop_end = fltSamplesArray.size()
	return resWeights
