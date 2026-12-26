extends SceneTree
## Car wheels and boost, and the motorbike on a flat road: pulls away, brakes, turns, brushes a
## barrier, is thrown off by a hard hit and by traffic, gets back on, and survives an origin shift.
## Run: godot --headless --path . -s tools/tests/vehicle_test.gd

var _intFailures := 0
var _nodWorld: Node3D
var _strFellArray: Array[String] = []


func _check(bolOk: bool, strWhat: String) -> void:
	print("[test] %s  %s" % ["ok  " if bolOk else "FAIL", strWhat])
	if not bolOk:
		_intFailures += 1


func _wait(intTicks: int) -> void:
	for intTick in intTicks:
		await physics_frame


func _wall(vc3Pos: Vector3, vc3Size: Vector3) -> void:
	var nodBody := StaticBody3D.new()
	var nodShape := CollisionShape3D.new()
	var resBox := BoxShape3D.new()
	resBox.size = vc3Size
	nodShape.shape = resBox
	nodBody.add_child(nodShape)
	_nodWorld.add_child(nodBody)
	nodBody.global_position = vc3Pos


func _init() -> void:
	_nodWorld = Node3D.new()
	root.add_child(_nodWorld)
	await process_frame
	var objRoad := func(vc3Pos: Vector3) -> Array: return [true, 0.0, Vector3.UP] if vc3Pos.x < 500.0 else [false, 0.0, Vector3.UP]
	var vc2Input := [Vector2.ZERO] # In an array so that the lambda sees changes.
	var objPilot := func(_nodCar: BallCar) -> Vector2: return vc2Input[0]
	# --- car
	var nodCar := BallCar.new()
	nodCar.objGroundQuery = objRoad
	nodCar.objAutopilot = objPilot
	_nodWorld.add_child(nodCar)
	nodCar.respawn(Vector3(-200.0, 0.0, 0.0), 0.0)
	_check(nodCar.nodEffects.wheel_count() == 4, "car: 4 wheels found (%d)" % nodCar.nodEffects.wheel_count())
	var nodWheel := nodCar.nodModel.find_child("WheelFrontLeft", true, false) as Node3D
	var trnRest := nodWheel.basis
	vc2Input[0] = Vector2(0.0, 1.0)
	await _wait(120)
	_check(nodCar.forward_speed() > 12.0, "car: pulls away (%.1f m/s after 2 s)" % nodCar.forward_speed())
	_check(not nodWheel.basis.is_equal_approx(trnRest), "car: wheels turn")
	nodCar.linear_velocity = Vector3(0.0, 0.0, 75.0) # As when the boost has just run out.
	await _wait(6)
	_check(nodCar.forward_speed() > 70.0, "car: over top speed it eases back, no sudden stop (%.1f m/s)" % nodCar.forward_speed())
	# Boost, with the real keys.
	VRGame._setup_input()
	nodCar.objAutopilot = Callable()
	nodCar.linear_velocity = Vector3(0.0, 0.0, 30.0)
	nodCar.fltBoostMeter = 1.0
	Input.action_press("accelerate")
	await _wait(60)
	var fltPlain := nodCar.forward_speed()
	nodCar.linear_velocity = Vector3(0.0, 0.0, 30.0)
	Input.action_press("boost")
	await _wait(60)
	_check(nodCar.forward_speed() > fltPlain + 4.0, "car: boost pulls harder (%.1f against %.1f m/s after 1 s)" % [nodCar.forward_speed(), fltPlain])
	await _wait(200)
	_check(nodCar.fltBoostMeter < 0.12, "car: the boost meter runs out (%.2f)" % nodCar.fltBoostMeter)
	Input.action_release("boost")
	Input.action_release("accelerate")
	nodCar.queue_free()
	# --- motorbike
	var nodBike := BikeCar.new()
	nodBike.fltTopSpeed = 78.0
	nodBike.objGroundQuery = objRoad
	nodBike.objAutopilot = objPilot
	nodBike.fell.connect(func(strWhy: String) -> void: _strFellArray.append(strWhy))
	_nodWorld.add_child(nodBike)
	vc2Input[0] = Vector2.ZERO
	nodBike.respawn(Vector3.ZERO, 0.0) # Facing +Z.
	await _wait(10)
	_check(nodBike.global_position.distance_to(Vector3(0.0, nodBike.fltRideHeight, 0.0)) < 0.05, "bike: stands still where it was put (%s)" % nodBike.global_position)
	vc2Input[0] = Vector2(0.0, 1.0)
	await _wait(240)
	var fltFast := nodBike.forward_speed()
	_check(fltFast > 28.0, "bike: pulls away (%.1f m/s after 4 s)" % fltFast)
	_check(absf(nodBike.global_position.x) < 0.1 and nodBike.global_position.z > 50.0, "bike: goes straight along +Z (%s)" % nodBike.global_position)
	_check(absf(nodBike.global_position.y - nodBike.fltRideHeight) < 0.02 and nodBike.bolGrounded, "bike: stays on the road")
	vc2Input[0] = Vector2(1.0, 0.0)
	await _wait(60)
	_check(nodBike.fltYaw < -0.2 and nodBike.global_position.x < -1.0, "bike: steering right turns right (yaw %.2f, x %.1f)" % [nodBike.fltYaw, nodBike.global_position.x])
	vc2Input[0] = Vector2(0.0, -1.0)
	await _wait(300)
	_check(absf(nodBike.forward_speed()) < 2.5, "bike: brakes to a stop (%.1f m/s)" % nodBike.forward_speed())
	# Along a barrier on the left, meeting it at a small angle.
	_wall(Vector3(5.0, 0.5, 200.0), Vector3(0.5, 1.0, 400.0))
	vc2Input[0] = Vector2.ZERO
	nodBike.respawn(Vector3(3.0, 0.0, 20.0), 0.0)
	nodBike.nodBike.place(Transform3D(Basis(Vector3.UP, 0.12 + PI), Vector3(3.0, 0.0, 20.0)), 30.0)
	await _wait(60)
	_check(_strFellArray.is_empty() and nodBike.global_position.x < 4.9 and nodBike.speed() > 15.0, "bike: brushes along a barrier (x %.2f, %.1f m/s, fell %s)" % [nodBike.global_position.x, nodBike.speed(), _strFellArray])
	# Straight into one.
	_wall(Vector3(-50.0, 0.5, 60.0), Vector3(40.0, 1.0, 0.5))
	nodBike.objRestartQuery = func(_vc3At: Vector3) -> Transform3D: return Transform3D(Basis(Vector3.UP, PI), Vector3(-100.0, 0.0, 0.0))
	nodBike.respawn(Vector3(-50.0, 0.0, 20.0), 0.0)
	nodBike.nodBike.place(Transform3D(Basis(Vector3.UP, PI), Vector3(-50.0, 0.0, 20.0)), 30.0)
	await _wait(100)
	_check(_strFellArray == ["hit a wall"] and nodBike.is_down() and nodBike.global_position.z < 60.0, "bike: a hard hit throws the rider off (%s, z %.1f)" % [_strFellArray, nodBike.global_position.z])
	await _wait(200)
	_check(not nodBike.is_down() and absf(nodBike.global_position.x + 100.0) < 0.5 and nodBike.forward_speed() > 5.0, "bike: back on where the game says (%s, %.1f m/s)" % [nodBike.global_position, nodBike.forward_speed()])
	# Traffic.
	nodBike.hit_vehicle(Vector3(2.0, 0.0, 10.0), false)
	await _wait(5)
	_check(not nodBike.is_down(), "bike: a nudge does not throw the rider off")
	nodBike.hit_vehicle(Vector3(5.0, 0.0, -10.0), true)
	await _wait(5)
	_check(nodBike.is_down() and _strFellArray.back() == "hit traffic", "bike: a hard hit from traffic does")
	# The floating origin moves everything.
	var fltHeight := nodBike.global_position.y
	nodBike.global_position -= Vector3(0.0, 0.0, 8192.0)
	nodBike.on_origin_shifted(Vector3(0.0, 0.0, 8192.0))
	await _wait(5)
	_check(absf(nodBike.global_position.z + 8192.0) < 120.0 and absf(nodBike.global_position.y - fltHeight) < 0.5 and nodBike.speed() < 40.0, "bike: an origin shift moves it once (%s, %.1f m/s)" % [nodBike.global_position, nodBike.speed()])
	# The chase camera keeps its distance however far the vehicle moves in a frame.
	vc2Input[0] = Vector2(0.0, 1.0)
	nodBike.respawn(Vector3(-200.0, 0.0, 0.0), 0.0)
	var nodRig := CameraRig.new()
	nodRig.nodCar = nodBike
	_nodWorld.add_child(nodRig)
	nodRig.snap()
	nodRig._process(0.1)
	var fltApart := nodRig.nodCamera.global_position.distance_to(nodBike.global_position)
	nodBike.global_position += Vector3(0.0, 0.0, 6.0)
	nodRig._process(0.1)
	_check(absf(nodRig.nodCamera.global_position.distance_to(nodBike.global_position) - fltApart) < 0.3, "camera: keeps its distance at a low frame rate (%.1f, then %.1f m)" % [fltApart, nodRig.nodCamera.global_position.distance_to(nodBike.global_position)])
	print("[test] vehicle_test %s (%d failures)" % ["PASSED" if _intFailures == 0 else "FAILED", _intFailures])
	quit(1 if _intFailures > 0 else 0)
