extends SceneTree
## Checks the damage curve against the plan's tuning targets (within 15 %, or capped at 100).
## Run: godot --headless --path . -s tools/tests/damage_test.gd

func _init() -> void:
	var resSettings := GameSettings.new()
	var objRowsArray := [
		["rear nudge, any vehicle", VRDamage.REAR, 1.4, 2.5, 0.0],
		["rear, medium car", VRDamage.REAR, 1.4, 10.0, 8.0],
		["rear, full speed into slow bus", VRDamage.REAR, 4.0, 25.0, 45.0],
		["side swipe, medium car", VRDamage.SIDE, 1.4, 8.0, 6.0],
		["head-on, small car", VRDamage.HEAD_ON, 1.0, 70.0, 55.0],
		["head-on, medium car", VRDamage.HEAD_ON, 1.4, 65.0, 75.0],
		["head-on, bus at full speed", VRDamage.HEAD_ON, 4.0, 58.0, 100.0],
	]
	var intFails := 0
	for objResultArray in objRowsArray:
		var fltDist := VRDamage.amount(resSettings, objResultArray[1], objResultArray[2], objResultArray[3])
		var bolOk: bool = (absf(fltDist - objResultArray[4]) <= maxf(objResultArray[4] * 0.15, 0.5)) or (objResultArray[4] >= 100.0 and fltDist >= 100.0)
		if not bolOk:
			intFails += 1
		print("  %-32s closing %5.1f  damage %5.1f  target %5.1f  %s" % [objResultArray[0], objResultArray[3], fltDist, objResultArray[4], "ok" if bolOk else "FAIL"])
	resSettings.bolBarrierDamage = true
	print("  barrier square-on 25 m/s (checkbox on): %.1f (target about 30)" % VRDamage.barrier(resSettings, 25.0))
	print("[test] damage_test %s (%d failures)" % ["PASSED" if intFails == 0 else "FAILED", intFails])
	quit(1 if intFails > 0 else 0)
