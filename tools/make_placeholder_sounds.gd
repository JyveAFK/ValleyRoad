extends SceneTree
## Writes the placeholder sounds to valley_road/audio/sounds/*.wav.
## Run: godot --headless --path . -s tools/make_placeholder_sounds.gd

func _init() -> void:
	DirAccess.make_dir_recursive_absolute("res://valley_road/audio/sounds")
	var intCount := VRSounds.NAMES.size()
	for intIndex in intCount:
		var strNameS: String = VRSounds.NAMES[intIndex]
		var resWeights := VRSounds.make(strNameS)
		var intError := resWeights.save_to_wav(VRSounds.DIR + strNameS + ".wav")
		print("[sounds] %d/%d (%d%%) %s.wav  %.2f s  %s" % [intIndex + 1, intCount, roundi(100.0 * (intIndex + 1) / intCount), strNameS, resWeights.data.size() / 2.0 / VRSounds.RATE, "ok" if intError == OK else "error %d" % intError])
	quit()
