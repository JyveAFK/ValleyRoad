class_name BallCar
extends RigidBody3D
## Arcade "rolling ball" car: a frictionless sphere whose velocity the script steers.
## Controls: steer_left / steer_right / accelerate / brake / boost. It can turn round and reverse.
## BikeCar (the motorbike) extends it, so the game treats both the same way.
## Collisions with traffic and barriers are reported, and the game decides the response.

signal vehicle_contact(info: Dictionary)
signal barrier_contact(closing: float, normal: Vector3)

@export var fltTopSpeed := 64.0
@export var fltAccel := 10.0
@export var fltBrake := 18.0
@export var fltReverseMax := 12.0
@export var fltTurnSlow := 2.0 # rad/s at low speed
@export var fltTurnFast := 0.95 # rad/s at top speed
@export var fltGripRate := 7.0

var fltYaw := 0.0 # 0 = +Z, positive turns toward +X (same as the route heading).
var fltGrip := 1.0 # Biome multiplier.
var fltBraking := 1.0
var bolControlsEnabled := true
var bolEngineCut := false # Out of time: no throttle (steering and brakes still work).
var bolGrounded := false
var vc3GroundNormal := Vector3.UP
var fltSteer := 0.0
var fltThrottle := 0.0
var fltBrakeInput := 0.0
var nodModel: Node3D
var nodHeadlightsArray: Array[SpotLight3D] = []
## Optional autopilot for tests: func(car) -> Vector2(steer -1..1, throttle -1..1).
var objAutopilot: Callable
## Road surface under a scene position: func(pos) -> [on_road: bool, deck_y: float, normal: Vector3].
## The car rides on this directly (smooth, no collision seams between road chunks).
var objGroundQuery: Callable
## Slope effect: share of gravity along the road that speeds you downhill / slows you uphill.
@export var fltSlopePull := 1.2

## Boost: held down, it raises the top speed and acceleration while the meter lasts. The meter
## refills slowly, and faster with add_boost() (the game rewards risky driving with it).
@export var fltBoostSpeed := 1.2 # Times the top speed. 1 or less = no boost.
@export var fltBoostAccel := 1.8 # Times the acceleration.
@export var fltBoostSeconds := 4.0 # A full meter lasts this long.
@export var fltBoostRefill := 25.0 # Seconds to fill it from empty.
var fltBoostMeter := 0.5 # 0..1
var bolBoosting := false

## Height of the ground beside the road: func(x, z) -> float, in the scene. Only the motorbike needs it.
var objTerrainHeight: Callable
var fltSteerInput := 0.0 # -1 left .. 1 right, before smoothing.
var fltRideHeight := 0.9 # The body's centre above the road.
var fltBodyRadius := 0.9
var fltHalfWidth := 0.95 # For near misses.
var fltCameraScale := 1.0 # Chase camera distance.
var fltCameraPivot := 1.2 # The chase camera looks at a point this far above the body.
var bolOwnWalls := false # Works out for itself what hitting a barrier does.
var vc3WallNormal := Vector3.ZERO # Away from the barrier touched this tick, or zero.
var nodEffects: CarEffects

var _vc3PrevVelocity := Vector3.ZERO
var _objPendingVelocity = null
var _dicContactCooldown := {}
var _fltBarrierCooldown := 0.0
var _vc3Tilt := Vector3.ZERO


func _ready() -> void:
	mass = 1.0
	gravity_scale = 2.2
	collision_mask = 1 # Barriers, village ground, traffic. Road decks are layer 2 (see ground_query).
	lock_rotation = true
	continuous_cd = true
	contact_monitor = true
	max_contacts_reported = 8
	can_sleep = false
	var resPrism := PhysicsMaterial.new()
	resPrism.friction = 0.0
	resPrism.bounce = 0.0
	physics_material_override = resPrism
	var nodShape := CollisionShape3D.new()
	var resSphere := SphereShape3D.new()
	resSphere.radius = fltBodyRadius
	nodShape.shape = resSphere
	add_child(nodShape)
	_make_model()


func _make_model() -> void:
	nodModel = VRKit.piece("Car")
	nodModel.name = "Model"
	add_child(nodModel)
	for strMarkerName in ["HeadlightL", "HeadlightR"]:
		var nodMarker := nodModel.get_node_or_null(strMarkerName)
		var nodLight := SpotLight3D.new()
		nodLight.spot_range = 90.0
		nodLight.spot_angle = 32.0
		nodLight.light_energy = 6.0
		nodLight.shadow_enabled = false
		nodLight.light_color = Color(1.0, 0.95, 0.85)
		nodLight.visible = false
		if nodMarker != null:
			nodLight.position = nodMarker.position
		nodLight.rotation = Vector3(-0.05, 0.0, 0.0)
		nodModel.add_child(nodLight)
		nodHeadlightsArray.append(nodLight)
	nodEffects = CarEffects.new()
	nodEffects.name = "Effects"
	nodModel.add_child(nodEffects)
	nodEffects.setup()


func has_boost() -> bool:
	return fltBoostSpeed > 1.0 and nodEffects != null


func add_boost(fltShare: float) -> void:
	fltBoostMeter = clampf(fltBoostMeter + fltShare, 0.0, 1.0)


## Off the vehicle after a crash (the motorbike only).
func is_down() -> bool:
	return false


## Playback pitch of the engine loop.
func engine_pitch() -> float:
	return lerpf(0.6, 2.2, clampf(absf(forward_speed()) / fltTopSpeed, 0.0, 1.0)) + fltThrottle * 0.08 + (0.15 if bolBoosting else 0.0)


## How far the chase camera tilts (radians, positive to the right).
func camera_lean() -> float:
	return 0.0


## The 1st person view.
func eye_transform() -> Transform3D:
	var vc3Forward := forward()
	return Transform3D(Basis.looking_at(vc3Forward * 20.0 + Vector3.DOWN * 0.6, Vector3.UP), global_position + Vector3.UP * 0.55 + vc3Forward * 0.2)


## Bumped a vehicle: carry on at this velocity.
func hit_vehicle(vc3Out: Vector3, _bolHard: bool) -> void:
	set_velocity_next(vc3Out)


## The floating origin moved the scene by -offset; this node has moved with it.
func on_origin_shifted(_vc3Offset: Vector3) -> void:
	pass


func set_headlights(bolOn: bool) -> void:
	for nodLabel in nodHeadlightsArray:
		nodLabel.visible = bolOn


func speed() -> float:
	return linear_velocity.length()


func forward() -> Vector3:
	return Vector3(sin(fltYaw), 0.0, cos(fltYaw))


func forward_speed() -> float:
	return linear_velocity.dot(forward())


## Replace the velocity on the next physics step (collision responses, respawns).
func set_velocity_next(vc3Vel: Vector3) -> void:
	_objPendingVelocity = vc3Vel


func respawn(vc3Point: Vector3, fltNewYaw: float) -> void:
	global_position = vc3Point + Vector3.UP * 1.2
	fltYaw = fltNewYaw
	_objPendingVelocity = Vector3.ZERO
	linear_velocity = Vector3.ZERO


func show_cockpit(bolOn: bool) -> void:
	var nodChild := nodModel.get_node_or_null("Cockpit")
	if nodChild != null:
		nodChild.visible = bolOn


func _physics_process(fltDelta: float) -> void:
	_fltBarrierCooldown = maxf(_fltBarrierCooldown - fltDelta, 0.0)
	for intIndexK in _dicContactCooldown.keys():
		_dicContactCooldown[intIndexK] -= fltDelta
		if _dicContactCooldown[intIndexK] <= 0.0:
			_dicContactCooldown.erase(intIndexK)
	var fltTool := 0.0
	var fltTheta := 0.0
	var fltBr := 0.0
	var bolWantBoost := false
	if bolControlsEnabled:
		if objAutopilot.is_valid():
			var vc2AutopilotInput: Vector2 = objAutopilot.call(self)
			fltTool = vc2AutopilotInput.x
			fltTheta = maxf(vc2AutopilotInput.y, 0.0)
			fltBr = maxf(-vc2AutopilotInput.y, 0.0)
		else:
			fltTool = Input.get_action_strength("steer_right") - Input.get_action_strength("steer_left")
			fltTheta = Input.get_action_strength("accelerate")
			fltBr = Input.get_action_strength("brake")
			bolWantBoost = Input.is_action_pressed("boost")
	fltSteerInput = fltTool
	fltSteer = move_toward(fltSteer, fltTool, fltDelta * 4.0)
	fltThrottle = 0.0 if bolEngineCut else fltTheta
	fltBrakeInput = fltBr
	# Once empty, the meter has to recover a little before it can be used again.
	bolBoosting = bolWantBoost and has_boost() and fltThrottle > 0.0 and fltBoostMeter > (0.0 if bolBoosting else 0.1)
	add_boost(-fltDelta / fltBoostSeconds if bolBoosting else fltDelta / fltBoostRefill)
	var fltForwardSpeed := forward_speed()
	var fltSpeedT := clampf(absf(fltForwardSpeed) / fltTopSpeed, 0.0, 1.0)
	var fltRate := lerpf(fltTurnSlow, fltTurnFast, fltSpeedT) * clampf(absf(fltForwardSpeed) / 5.0, 0.0, 1.0)
	# Positive steer = right. Turning right decreases yaw (yaw grows toward +X = left).
	fltYaw -= fltSteer * fltRate * fltDelta * (1.0 if fltForwardSpeed >= 0.0 else -1.0)


## Reports traffic and barrier contacts, and works out whether the body stands on something.
func _report_contacts(objState: PhysicsDirectBodyState3D) -> void:
	bolGrounded = false
	vc3WallNormal = Vector3.ZERO
	var vc3GroundNormalSum := Vector3.ZERO
	for intIndex in objState.get_contact_count():
		var vc3Normal := objState.get_contact_local_normal(intIndex)
		var objObj := objState.get_contact_collider_object(intIndex)
		if objObj != null and objObj.has_meta("vehicle"):
			var intKey: int = objObj.get_instance_id()
			if not _dicContactCooldown.has(intKey) and not is_down():
				_dicContactCooldown[intKey] = 0.6
				vehicle_contact.emit({"body": objObj, "normal": vc3Normal, "velocity": _vc3PrevVelocity,
					"point": objState.get_contact_local_position(intIndex)})
			continue
		if vc3Normal.y > 0.6:
			bolGrounded = true
			vc3GroundNormalSum += vc3Normal
		elif absf(vc3Normal.y) < 0.5:
			vc3WallNormal = vc3Normal
			if _fltBarrierCooldown > 0.0:
				continue
			var fltClosing := maxf(0.0, -_vc3PrevVelocity.dot(vc3Normal))
			if fltClosing > 0.5:
				_fltBarrierCooldown = 0.25
				barrier_contact.emit(fltClosing, vc3Normal)
	vc3GroundNormal = vc3GroundNormalSum.normalized() if bolGrounded else Vector3.UP


func _integrate_forces(objState: PhysicsDirectBodyState3D) -> void:
	var fltDelta := objState.step
	var vc3Vel := objState.linear_velocity
	if _objPendingVelocity != null:
		vc3Vel = _objPendingVelocity
		_objPendingVelocity = null
	_report_contacts(objState)
	# Ride on the road surface itself.
	if objGroundQuery.is_valid():
		var vc3Origin := objState.transform.origin
		var intTg := Time.get_ticks_usec()
		var objGroundArray: Array = objGroundQuery.call(vc3Origin)
		VRGame.prof_add("ground", intTg)
		if objGroundArray[0]:
			var fltDeckY: float = objGroundArray[1]
			var vc3Normal: Vector3 = objGroundArray[2]
			var fltGap := vc3Origin.y - fltRideHeight - fltDeckY
			var fltInto := vc3Vel.dot(vc3Normal)
			# On or just above the deck (and not flying up away from it): stick to it.
			if fltGap < 0.0 or (fltGap < 0.35 and fltInto < 2.0):
				vc3Origin.y = fltDeckY + fltRideHeight
				objState.transform = Transform3D(objState.transform.basis, vc3Origin)
				if fltInto < 0.0 or fltGap < 0.35:
					vc3Vel -= vc3Normal * fltInto
				bolGrounded = true
				vc3GroundNormal = vc3Normal
	if bolGrounded:
		var vc3Forward := forward()
		vc3Forward = (vc3Forward - vc3GroundNormal * vc3Forward.dot(vc3GroundNormal)).normalized()
		var vc3Side := vc3GroundNormal.cross(vc3Forward).normalized()
		var fltForwardSpeed := vc3Vel.dot(vc3Forward)
		var fltSideSpeed := vc3Vel.dot(vc3Side)
		var fltNormalSpeed := vc3Vel.dot(vc3GroundNormal)
		var fltTop := fltTopSpeed * (fltBoostSpeed if bolBoosting else 1.0)
		var fltPull := fltAccel * (fltBoostAccel if bolBoosting else 1.0)
		# Uphill slows you a little, downhill speeds you up a little.
		fltForwardSpeed -= 9.8 * fltSlopePull * vc3Forward.y * fltDelta
		if fltThrottle > 0.0:
			if fltForwardSpeed < -0.5:
				fltForwardSpeed += fltBrake * fltBraking * fltThrottle * fltDelta
			else:
				fltForwardSpeed += fltPull * fltThrottle * fltDelta * (1.0 - pow(clampf(fltForwardSpeed / fltTop, 0.0, 1.0), 3.0))
		if fltBrakeInput > 0.0:
			if fltForwardSpeed > 0.5:
				fltForwardSpeed -= fltBrake * fltBraking * fltBrakeInput * fltDelta
			else:
				fltForwardSpeed = maxf(fltForwardSpeed - fltAccel * 0.7 * fltBrakeInput * fltDelta, -fltReverseMax)
		if fltThrottle <= 0.0 and fltBrakeInput <= 0.0:
			fltForwardSpeed = move_toward(fltForwardSpeed, 0.0, 1.8 * fltDelta)
		# Over the top speed (the boost ran out, the hill ended): ease back to it.
		var fltLimit := fltTop * (1.1 if vc3Forward.y < -0.01 else 1.0)
		if fltForwardSpeed > fltLimit:
			fltForwardSpeed = maxf(fltLimit, fltForwardSpeed - 8.0 * fltDelta)
		fltForwardSpeed = maxf(fltForwardSpeed, -fltReverseMax)
		fltSideSpeed *= exp(-fltGripRate * fltGrip * fltDelta)
		vc3Vel = vc3Forward * fltForwardSpeed + vc3Side * fltSideSpeed + vc3GroundNormal * minf(fltNormalSpeed, 0.0)
	objState.linear_velocity = vc3Vel
	_vc3PrevVelocity = vc3Vel


func _process(fltDelta: float) -> void:
	if nodModel == null:
		return
	var vc3Up := vc3GroundNormal if bolGrounded else Vector3.UP
	var vc3Forward := forward()
	var vc3Lean := Vector3(clampf(-fltThrottle * 0.03 + fltBrakeInput * 0.04, -0.06, 0.06), 0.0, fltSteer * 0.05 * clampf(speed() / fltTopSpeed, 0.0, 1.0))
	_vc3Tilt = _vc3Tilt.lerp(vc3Lean, minf(fltDelta * 6.0, 1.0))
	var trnTargetBasis := Basis.looking_at(vc3Forward, vc3Up) # Model front is -Z; looking_at points -Z at fwd.
	trnTargetBasis = trnTargetBasis * Basis.from_euler(_vc3Tilt)
	nodModel.global_basis = nodModel.global_basis.slerp(trnTargetBasis.orthonormalized(), minf(fltDelta * 12.0, 1.0))
	nodModel.position = Vector3(0, -fltRideHeight, 0)
	nodEffects.update(fltDelta, forward_speed(), linear_velocity.dot(vc3Forward.cross(Vector3.UP)), fltSteer, fltBrakeInput, bolGrounded)
