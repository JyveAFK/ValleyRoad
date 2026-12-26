class_name CameraRig
extends Node3D
## 1st person, 3rd close, 3rd medium, 3rd far. Third-person cameras spring toward the car's
## heading and pull in (or lift) when terrain would come between camera and car. Terrain has
## no collision, so this samples the height function instead of using physics.

enum Mode { FIRST, CLOSE, MEDIUM, FAR }
const MODE_NAMES := ["1st person", "3rd close", "3rd medium", "3rd far"]
const OFFSETS := [Vector2(0.0, 0.0), Vector2(5.0, 1.8), Vector2(9.0, 3.0), Vector2(16.0, 6.0)]

@export var intMode: Mode = Mode.MEDIUM
@export var bolPreferLift := false
@export var fltBaseFov := 70.0

var nodCar: BallCar
var nodTerrain: NoiseTerrain
var nodCamera: Camera3D
var fltShake := 0.0
var fltDeckFloor := -INF # Updated by the game: road deck height under the car.
## Test/overview: if set (height, distance back), the camera looks down on the car from there.
var vc2Overview := Vector2.ZERO

var _fltArm := 1.0 # 0..1 share of the full arm length in use.
var _fltYaw := 0.0
var _fltShakeT := 0.0


func _ready() -> void:
	nodCamera = Camera3D.new()
	nodCamera.far = 9000.0
	nodCamera.near = 0.15
	nodCamera.fov = fltBaseFov
	add_child(nodCamera)
	nodCamera.current = true
	top_level = true


func cycle() -> void:
	intMode = ((int(intMode) + 1) % 4) as Mode
	_fltArm = 1.0
	if nodCar != null:
		nodCar.show_cockpit(intMode == Mode.FIRST)


func snap() -> void:
	if nodCar != null:
		_fltYaw = nodCar.fltYaw
		_fltArm = 1.0


func _process(fltDelta: float) -> void:
	if nodCar == null:
		return
	_fltShakeT += fltDelta
	fltShake = move_toward(fltShake, 0.0, fltDelta * 2.0)
	var vc3Target := nodCar.global_position
	var fltSpeedT := clampf(nodCar.speed() / nodCar.fltTopSpeed, 0.0, 1.0)
	nodCamera.fov = lerpf(nodCamera.fov, fltBaseFov + 8.0 * fltSpeedT + (7.0 if nodCar.bolBoosting else 0.0), minf(fltDelta * 2.0, 1.0))
	var vc3Jitter := Vector3(sin(_fltShakeT * 41.0), sin(_fltShakeT * 37.0 + 1.0), 0.0) * fltShake * 0.25
	if vc2Overview != Vector2.ZERO:
		var vc3BackDir := -nodCar.forward()
		var vc3Eye := vc3Target + vc3BackDir * vc2Overview.y + Vector3.UP * vc2Overview.x
		nodCamera.global_transform = Transform3D(Basis.looking_at(vc3Target + nodCar.forward() * vc2Overview.y * 0.8 - vc3Eye, Vector3.UP), vc3Eye)
		return
	if intMode == Mode.FIRST and not nodCar.is_down():
		var trnEye := nodCar.eye_transform()
		trnEye.origin += vc3Jitter
		global_position = trnEye.origin
		nodCamera.global_transform = trnEye
		_fltYaw = nodCar.fltYaw
		return
	# Follow the direction of travel when moving, the car's heading otherwise.
	var fltWantYaw := nodCar.fltYaw
	var vc3Vel := nodCar.linear_velocity
	if Vector2(vc3Vel.x, vc3Vel.z).length() > 4.0 and nodCar.forward_speed() > 0.0:
		fltWantYaw = atan2(vc3Vel.x, vc3Vel.z)
	_fltYaw = lerp_angle(_fltYaw, fltWantYaw, 1.0 - exp(-fltDelta * 5.0))
	var vc2Off: Vector2 = OFFSETS[maxi(intMode, Mode.CLOSE)] * nodCar.fltCameraScale
	var vc3Back := -Vector3(sin(_fltYaw), 0.0, cos(_fltYaw))
	var vc3Pivot := vc3Target + Vector3.UP * nodCar.fltCameraPivot
	var vc3Full := vc3Pivot + vc3Back * vc2Off.x + Vector3.UP * vc2Off.y
	# No ground heights until the terrain has started (it draws a loading frame first).
	var bolGround := nodTerrain != null and nodTerrain.start_stage >= 3
	# Terrain spring: shorten the arm where the ground rises within 1.5 m of the line (less when the
	# point it starts from is lower than that itself, as on the motorbike).
	var fltClear := minf(1.5, nodCar.fltRideHeight + nodCar.fltCameraPivot - 0.5)
	var fltAllowed := 1.0
	if bolGround:
		for intIndexK in range(1, 9):
			var fltBlend := float(intIndexK) / 8.0
			var vc3Query := vc3Pivot.lerp(vc3Full, fltBlend)
			var fltGround := nodTerrain.get_height(vc3Query.x, vc3Query.z)
			if fltGround > vc3Query.y - fltClear:
				fltAllowed = minf(fltAllowed, maxf(fltBlend - 0.12, 0.1))
				break
	if fltAllowed < _fltArm:
		_fltArm = lerpf(_fltArm, fltAllowed, 1.0 - exp(-fltDelta * 25.0))
	else:
		_fltArm = move_toward(_fltArm, fltAllowed, fltDelta / 0.6)
	var vc3Cam := vc3Pivot.lerp(vc3Full, _fltArm)
	if bolPreferLift and _fltArm < 0.95:
		vc3Cam.y += (1.0 - _fltArm) * vc2Off.x * 0.6
	if bolGround:
		vc3Cam.y = maxf(vc3Cam.y, nodTerrain.get_height(vc3Cam.x, vc3Cam.z) + 1.0)
	vc3Cam.y = maxf(vc3Cam.y, maxf(fltDeckFloor + 1.0, 0.6))
	global_position = vc3Cam # Before the camera: moving this node afterwards would carry the camera along.
	nodCamera.global_transform = Transform3D(Basis.looking_at(vc3Pivot + Vector3.UP * 0.3 - vc3Cam, Vector3.UP) * Basis(Vector3.FORWARD, nodCar.camera_lean()), vc3Cam + vc3Jitter)
