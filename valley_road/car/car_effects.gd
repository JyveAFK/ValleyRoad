class_name CarEffects
extends Node3D
## Wheels that roll and steer, and tyre smoke, for the car's model. After VehicleControllers'
## CarController: every node with "wheel" in its name (but not "steering") rolls, and the front
## ones steer. Add it to the car's model node, then call update() every frame.

const STEER_DEG := 28.0
const SKID_SPEED := 5.0 # Sliding sideways this fast smokes (m/s).
const BRAKE_SMOKE_SPEED := 14.0 # So does braking hard above this.

var bolSkidding := false

var _objWheelsArray: Array[Wheel] = []
var _nodSmokeArray: Array[GPUParticles3D] = []
var _fltSteer := 0.0


class Wheel:
	var nodWheel: Node3D
	var trnRest: Basis
	var vc3Axle: Vector3 # In the wheel's parent's frame, as is vc3Up.
	var vc3Up: Vector3
	var vc3Place: Vector3 # In the model's frame.
	var fltRadius := 0.34
	var fltTurn := 0.0
	var bolFront := false


## Finds the wheels under this node's parent and makes the smoke behind the rear ones.
func setup() -> void:
	var nodLook := get_parent_node_3d()
	var trnInto := nodLook.global_transform.affine_inverse()
	var fltNose := -INF
	var fltTail := INF
	for nodFound: Node3D in nodLook.find_children("*", "Node3D", true, false):
		var strName := String(nodFound.name).to_lower()
		if not strName.contains("wheel") or strName.contains("steering") or _is_in_wheel(nodFound):
			continue
		var objWheel := Wheel.new()
		objWheel.nodWheel = nodFound
		objWheel.trnRest = nodFound.basis
		var trnToParent := nodFound.get_parent_node_3d().global_basis.inverse() * nodLook.global_basis
		objWheel.vc3Axle = trnToParent.x.normalized()
		objWheel.vc3Up = trnToParent.y.normalized()
		objWheel.vc3Place = trnInto * nodFound.global_position
		var fltHigh := _height_of(nodFound, trnInto)
		if fltHigh > 0.02:
			objWheel.fltRadius = fltHigh * 0.5
		fltNose = maxf(fltNose, -objWheel.vc3Place.z)
		fltTail = minf(fltTail, -objWheel.vc3Place.z)
		_objWheelsArray.append(objWheel)
	for objWheel in _objWheelsArray:
		objWheel.bolFront = -objWheel.vc3Place.z > (fltNose + fltTail) * 0.5
	_make_smoke()


func _is_in_wheel(nodAt: Node) -> bool:
	for objWheel in _objWheelsArray:
		if objWheel.nodWheel.is_ancestor_of(nodAt):
			return true
	return false


static func _height_of(nodWheel: Node3D, trnInto: Transform3D) -> float:
	var nodPartsArray: Array[Node] = [nodWheel]
	nodPartsArray.append_array(nodWheel.find_children("*", "MeshInstance3D", true, false))
	var fltLow := INF
	var fltHigh := -INF
	for nodPart in nodPartsArray:
		if nodPart is MeshInstance3D:
			var nodMesh := nodPart as MeshInstance3D
			var objBox := (trnInto * nodMesh.global_transform) * nodMesh.get_aabb()
			fltLow = minf(fltLow, objBox.position.y)
			fltHigh = maxf(fltHigh, objBox.end.y)
	return maxf(fltHigh - fltLow, 0.0)


func _make_smoke() -> void:
	var vc3PlacesArray: Array[Vector3] = []
	for objWheel in _objWheelsArray:
		if not objWheel.bolFront:
			vc3PlacesArray.append(Vector3(objWheel.vc3Place.x, 0.3, objWheel.vc3Place.z))
	if vc3PlacesArray.is_empty():
		vc3PlacesArray = [Vector3(-0.8, 0.3, 1.5), Vector3(0.8, 0.3, 1.5)]
	var resProcess := ParticleProcessMaterial.new()
	resProcess.gravity = Vector3(0.0, 0.6, 0.0)
	resProcess.angle_min = -90.0
	resProcess.angle_max = 90.0
	resProcess.scale_min = 1.2
	resProcess.scale_max = 2.4
	resProcess.scale_curve = _curve([Vector2(0.0, 0.3), Vector2(1.0, 1.0)])
	resProcess.alpha_curve = _curve([Vector2(0.0, 0.5), Vector2(0.4, 0.35), Vector2(1.0, 0.0)])
	resProcess.color = Color(0.8, 0.8, 0.8)
	var resFade := Gradient.new()
	resFade.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	var resPuff := GradientTexture2D.new()
	resPuff.gradient = resFade
	resPuff.fill = GradientTexture2D.FILL_RADIAL
	resPuff.fill_from = Vector2(0.5, 0.5)
	resPuff.fill_to = Vector2(0.5, 0.0)
	var resLook := StandardMaterial3D.new()
	resLook.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	resLook.vertex_color_use_as_albedo = true
	resLook.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	resLook.billboard_keep_scale = true
	resLook.albedo_texture = resPuff
	var resQuad := QuadMesh.new()
	resQuad.material = resLook
	for vc3Place in vc3PlacesArray:
		var nodSmoke := GPUParticles3D.new()
		nodSmoke.amount = 24
		nodSmoke.lifetime = 0.7
		nodSmoke.emitting = false
		nodSmoke.process_material = resProcess
		nodSmoke.draw_pass_1 = resQuad
		nodSmoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		nodSmoke.position = vc3Place
		add_child(nodSmoke)
		_nodSmokeArray.append(nodSmoke)


static func _curve(vc2PointsArray: Array[Vector2]) -> CurveTexture:
	var resCurve := Curve.new()
	for vc2Point in vc2PointsArray:
		resCurve.add_point(vc2Point)
	var resOut := CurveTexture.new()
	resOut.curve = resCurve
	return resOut


## fltSpeed along the car and fltSideSpeed across it, m/s. fltSteer: -1 left .. 1 right.
func update(fltDelta: float, fltSpeed: float, fltSideSpeed: float, fltSteer: float, fltBrake: float, bolGrounded: bool) -> void:
	_fltSteer = lerpf(_fltSteer, -fltSteer * deg_to_rad(STEER_DEG), 1.0 - exp(-10.0 * fltDelta))
	for objWheel in _objWheelsArray:
		objWheel.fltTurn = wrapf(objWheel.fltTurn - fltSpeed / objWheel.fltRadius * fltDelta, -PI, PI)
		var trnWheel := Basis(objWheel.vc3Axle, objWheel.fltTurn) * objWheel.trnRest
		if objWheel.bolFront:
			trnWheel = Basis(objWheel.vc3Up, _fltSteer) * trnWheel
		objWheel.nodWheel.basis = trnWheel
	bolSkidding = bolGrounded and (absf(fltSideSpeed) > SKID_SPEED or (fltBrake > 0.7 and fltSpeed > BRAKE_SMOKE_SPEED))
	for nodSmoke in _nodSmokeArray:
		if nodSmoke.emitting != bolSkidding:
			nodSmoke.emitting = bolSkidding


func wheel_count() -> int:
	return _objWheelsArray.size()
