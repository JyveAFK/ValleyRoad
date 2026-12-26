class_name BikeCar
extends BallCar
## The motorbike, as a vehicle the game can use anywhere it uses the car. VehicleControllers'
## MotorbikeController does the riding (lean, grip, brakes, jumps, crashes). This gives it Valley
## Road's road height, and turns its movement into the speed of the car's physics body, so
## barriers, traffic contacts, scoring, respawns and the floating origin work as they do for the car.

## Off the bike (hit something too hard) and back on it. The game shows the messages.
signal fell(reason: String)
signal got_up

const BODY_RADIUS := 0.5
const NO_LAYER := 1 << 30 # The controller only asks about walls (wall_normal()) when it has a wall layer.

## Hitting a barrier faster than this, straight on, throws you off (m/s).
var fltWallCrashSpeed := 9.0
## Your own models (empty = the placeholders). See motorbike_model.gd for the names it looks for.
var resBikeScene: PackedScene
var resRiderScene: PackedScene
## func(pos: Vector3) -> Transform3D: where to get back on, in the scene, standing on the road.
var objRestartQuery: Callable

var nodBike: RoadBike

var _vc3Push := Vector3.ZERO # Shoved sideways by a nudge; dies away.
var _bolMoved := false # The controller has put itself somewhere else (back on after a crash).
var _bolFirstPerson := false
var _bolLamp := false


## The controller, moved by the physics tick instead of by itself.
class RoadBike:
	extends MotorbikeController

	func _process(fltDelta: float) -> void:
		_pose(fltDelta)

	## One physics tick, from where the body is now.
	func ride(fltDelta: float) -> void:
		_read_controls(fltDelta)
		step(fltDelta)

	func slide_as(vc3Velocity: Vector3) -> void:
		_vc3Slide = vc3Velocity
		_vc3RiderSpeed = vc3Velocity * 0.9 + Vector3.UP * 2.5


func _ready() -> void:
	fltRideHeight = BODY_RADIUS + 0.1 # Clear of the ground: the controller follows it, the body only meets walls.
	fltBodyRadius = BODY_RADIUS
	fltHalfWidth = 0.4
	fltCameraScale = 0.85
	fltCameraPivot = 0.35
	bolOwnWalls = true
	super()
	gravity_scale = 0.0
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0


func _make_model() -> void:
	nodBike = RoadBike.new()
	nodBike.name = "Bike"
	nodBike.bolPlayerControlled = false # Steered through the overrides, with the game's own keys.
	nodBike.bolUseOverride = true
	nodBike.intWallMask = NO_LAYER
	nodBike.fltTopSpeed = fltTopSpeed
	nodBike.fltBrushSpeed = fltWallCrashSpeed
	nodBike.fltGrassDrag = 0.0 # cbGrip is snow and ice here, not grass.
	nodBike.cbGroundHeight = _ground_height
	nodBike.cbGrip = func(_x: float, _z: float) -> float: return fltGrip
	nodBike.cbWall = func(_from: Vector3, _to: Vector3) -> Vector3: return vc3WallNormal
	nodBike.cbRespawn = _restart
	var nodLook := MotorbikeModel.new()
	nodLook.name = "Model"
	nodLook.scnBike = resBikeScene
	nodLook.scnRider = resRiderScene
	nodBike.add_child(nodLook)
	add_child(nodBike)
	nodBike.position = Vector3.DOWN * fltRideHeight
	nodModel = nodLook
	nodBike.crashed.connect(func(strWhy: String) -> void: fell.emit(strWhy))
	nodBike.recovered.connect(func() -> void:
		_bolMoved = true
		got_up.emit())


## Ground under a scene position: the road deck, or the terrain beside it.
func _ground_height(fltX: float, fltZ: float) -> float:
	if objGroundQuery.is_valid():
		var objHitArray: Array = objGroundQuery.call(Vector3(fltX, 0.0, fltZ))
		if objHitArray[0]:
			return objHitArray[1]
	return float(objTerrainHeight.call(fltX, fltZ)) if objTerrainHeight.is_valid() else 0.0


func _restart(vc3Crashed: Vector3) -> Transform3D:
	nodBike.fltRestartSpeed = 0.0 if bolEngineCut else 12.0
	if objRestartQuery.is_valid():
		return objRestartQuery.call(vc3Crashed)
	return Transform3D(Basis(Vector3.UP, nodBike.fltHeading), vc3Crashed)


func set_headlights(bolOn: bool) -> void:
	if bolOn != _bolLamp:
		_bolLamp = bolOn
		nodBike.nodModel.bolHeadlight = bolOn


func show_cockpit(bolOn: bool) -> void:
	_bolFirstPerson = bolOn


func is_down() -> bool:
	return nodBike.bolCrashed


func engine_pitch() -> float:
	return lerpf(0.75, 2.6, nodBike.fltRevs)


func camera_lean() -> float:
	return nodBike.fltShownLean * nodBike.fltChaseLean


## From the rider's eyes: moves with the head, but tilts and pitches less than the bike does.
func eye_transform() -> Transform3D:
	var fltLean := nodBike.fltShownLean
	var trnLook := Basis(Vector3.UP, nodBike.fltHeading) * Basis(Vector3.RIGHT, nodBike.fltSlope * 0.9 + nodBike.fltWheelie * 0.35 - 0.05)
	trnLook = trnLook * Basis(Vector3.UP, -fltLean * 0.12) * Basis(Vector3.FORWARD, fltLean * nodBike.fltRiderLean)
	return Transform3D(trnLook, nodBike.nodModel.eyes())


func respawn(vc3Point: Vector3, fltNewYaw: float) -> void:
	super(vc3Point, fltNewYaw)
	global_position = vc3Point + Vector3.UP * fltRideHeight
	_vc3Push = Vector3.ZERO
	nodBike.position = Vector3.DOWN * fltRideHeight
	nodBike.place(Transform3D(Basis(Vector3.UP, fltNewYaw + PI), vc3Point))


func on_origin_shifted(vc3Offset: Vector3) -> void:
	var trnBefore := nodBike.transform
	nodBike.shift(vc3Offset) # For the rider in mid-tumble; the bike itself moved with the body.
	nodBike.transform = trnBefore


## A nudge pushes the bike aside; anything harder knocks you off.
func hit_vehicle(vc3Out: Vector3, bolHard: bool) -> void:
	if nodBike.bolCrashed:
		return
	if bolHard:
		nodBike.crash("hit traffic")
		nodBike.slide_as(Vector3(vc3Out.x, 0.0, vc3Out.z).limit_length(25.0))
		return
	nodBike.fltSpeed *= 0.95
	var vc3Side := forward().cross(Vector3.UP)
	_vc3Push = vc3Side * clampf((vc3Out - linear_velocity).dot(vc3Side) * 4.0, -3.0, 3.0)


func _integrate_forces(objState: PhysicsDirectBodyState3D) -> void:
	var fltDelta := objState.step
	_report_contacts(objState)
	var vc3From := objState.transform.origin
	var vc3Feet := vc3From + Vector3.DOWN * fltRideHeight
	nodBike.global_position = vc3Feet # Where the body really got to: a wall may have held it back.
	nodBike.fltSteerOverride = fltSteerInput
	nodBike.fltThrottleOverride = fltThrottle
	nodBike.fltBrakeOverride = fltBrakeInput
	nodBike.fltBraking = 16.0 * fltBraking
	_bolMoved = false
	var intT0 := Time.get_ticks_usec()
	nodBike.ride(fltDelta)
	VRGame.prof_add("bike", intT0)
	var vc3To := nodBike.global_position
	var vc3Vel := (vc3To - vc3Feet) / fltDelta
	if _bolMoved: # Back on the road after a crash: go there, not through everything on the way.
		objState.transform = Transform3D(objState.transform.basis, vc3To + Vector3.UP * fltRideHeight)
		vc3Vel = nodBike.forward() * nodBike.fltSpeed
	else:
		_vc3Push = _vc3Push.move_toward(Vector3.ZERO, 6.0 * fltDelta)
		vc3Vel += _vc3Push
	nodBike.position = Vector3.DOWN * fltRideHeight # The body carries it there.
	if not nodBike.bolCrashed:
		fltYaw = wrapf(nodBike.fltHeading + PI, -PI, PI)
	bolGrounded = nodBike.bolGrounded
	vc3GroundNormal = Vector3.UP
	objState.linear_velocity = vc3Vel
	_vc3PrevVelocity = vc3Vel


func _process(_fltDelta: float) -> void:
	nodBike.nodModel.set_seen_from_seat(_bolFirstPerson and not nodBike.bolCrashed)
