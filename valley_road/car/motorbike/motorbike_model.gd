class_name MotorbikeModel
extends Node3D
## The bike and rider you see for a MotorbikeController: wheels that turn, bars that steer, and a
## rider who tucks in on the straights, sits up to brake, hangs off into corners, stands over jumps
## and right up on the pegs in slow turns, and tumbles in a crash. Placeholder shapes built in code, or your own models.
##
## Drop it in: nothing to do. The controller makes one, or uses one you put under it to set these:
##   scnBike    your bike: facing -Z, origin on the ground half way between the wheels. Nodes with
##              these names move if they are there: FrontWheel, BackWheel (their own X is the axle),
##              Bars (turns about its own Y; put FrontWheel under it).
##   scnRider   your rider, sitting on the bike with the same origin. It moves and leans as a whole.
##              Left empty, the placeholder rider bends at the hips, knees and elbows.

const FLT_AXLE: float = 0.71                    # each wheel's distance from the middle (m)
const FLT_WHEEL: float = 0.31                   # wheel radius
const VC3_GRIP: Vector3 = Vector3(0.31, 0.88, -0.43)
const VC3_PEG: Vector3 = Vector3(0.21, 0.42, 0.27)

@export var scnBike: PackedScene
@export var scnRider: PackedScene
@export var colBike: Color = Color(0.75, 0.08, 0.07)
@export var colStripe: Color = Color(0.93, 0.93, 0.9)
@export var colSuit: Color = Color(0.11, 0.12, 0.15)
@export var colHelmet: Color = Color(0.95, 0.75, 0.1)

@export_group("Headlight")
## For riding in the dark. The tail light glows with it.
@export var bolHeadlight: bool = false:
	set(bolOn):
		bolHeadlight = bolOn
		_switch_lamps()
@export var vc3Lamp: Vector3 = Vector3(0.0, 0.8, -0.76)  # where it is on the bike
@export var fltLampReach: float = 220.0         # how far the main beam goes (m)
@export var fltLampStrength: float = 70.0

var nodBike: Node3D
var nodRider: Node3D

var _nodFrontWheel: Node3D
var _nodBackWheel: Node3D
var _nodBars: Node3D
var _bscBars: Basis = Basis.IDENTITY
var _nodLamps: Node3D
var _fltTurned: float = 0.0
var _fltHang: float = 0.0                       # -1 left .. 1 right
var _fltTuck: float = 0.0
var _fltStand: float = 0.0
var _fltUpright: float = 0.0                    # 1: stood right up on the pegs
var _fltBarTurn: float = 0.0
## The placeholder rider's parts: name -> MeshInstance3D.
var _dicParts: Dictionary = {}
var _vc3Eyes: Vector3 = Vector3(0.0, 1.35, -0.1)


func _ready() -> void:
	nodBike = scnBike.instantiate() as Node3D if scnBike != null else _make_bike()
	add_child(nodBike)
	nodRider = scnRider.instantiate() as Node3D if scnRider != null else _make_rider()
	add_child(nodRider)
	_nodFrontWheel = nodBike.find_child("FrontWheel", true, false) as Node3D
	_nodBackWheel = nodBike.find_child("BackWheel", true, false) as Node3D
	_nodBars = nodBike.find_child("Bars", true, false) as Node3D
	if _nodBars != null:
		_bscBars = _nodBars.basis
	_switch_lamps()


## Called every frame by the controller. dicNow: lean, slope, wheelie (radians), dip (m), dive, tuck
## (0 to 1), steer (-1 to 1), speed (m/s), air (true while jumping), standing (true to stand up).
func pose(dicNow: Dictionary, fltDelta: float) -> void:
	var fltEase: float = 1.0 - exp(-7.0 * fltDelta)
	_fltHang = lerpf(_fltHang, clampf(float(dicNow.lean) / 0.8, -1.0, 1.0), fltEase)
	_fltTuck = lerpf(_fltTuck, float(dicNow.tuck), fltEase)
	_fltStand = lerpf(_fltStand, 1.0 if bool(dicNow.air) else 0.0, fltEase)
	_fltUpright = lerpf(_fltUpright, 1.0 if bool(dicNow.standing) else 0.0, 1.0 - exp(-4.0 * fltDelta))
	# Lean about the line the tyres touch, and lift the front about the back wheel.
	var bscLean: Basis = Basis(Vector3.RIGHT, float(dicNow.slope)) * Basis(Vector3.FORWARD, float(dicNow.lean))
	var fltTip: float = float(dicNow.wheelie)
	var vc3Back: Vector3 = Vector3(0.0, 0.0, FLT_AXLE)
	var trnTip: Transform3D = Transform3D(Basis.IDENTITY, vc3Back) * Transform3D(Basis(Vector3.RIGHT, fltTip), Vector3.ZERO) * Transform3D(Basis.IDENTITY, -vc3Back)
	nodBike.transform = Transform3D(bscLean, Vector3.ZERO) * trnTip
	nodRider.transform = nodBike.transform * Transform3D(Basis(Vector3.RIGHT, -float(dicNow.dive) * 0.03), Vector3.DOWN * float(dicNow.dip) * 0.7)
	_turn_wheels(float(dicNow.speed), fltDelta)
	if _nodBars != null: # A bike's bars barely move at speed.
		_fltBarTurn = lerpf(_fltBarTurn, -float(dicNow.steer) * lerpf(0.5, 0.03, clampf(absf(float(dicNow.speed)) / 18.0, 0.0, 1.0)), fltEase)
		_nodBars.basis = _bscBars * Basis(Vector3.UP, _fltBarTurn)
	if scnRider != null:
		nodRider.transform = nodRider.transform * Transform3D(Basis(Vector3.FORWARD, _fltHang * 0.2), Vector3(_fltHang * 0.16, _fltStand * 0.1 + _fltUpright * 0.25, 0.0))
	else:
		_bend_rider(float(dicNow.dive))


## The crash: the bike on its side, the rider rolling along on their own.
func pose_crash(fltClock: float, fltSliding: float, vc3Rider: Vector3, vc3RiderSpeed: Vector3, fltLean: float) -> void:
	var fltSide: float = 1.0 if fltLean >= 0.0 else -1.0
	var fltDown: float = smoothstep(0.0, 0.35, fltClock)
	nodBike.transform = Transform3D(Basis(Vector3.UP, -fltSide * 2.2 * smoothstep(0.0, 1.6, fltClock)) * Basis(Vector3.FORWARD, fltSide * lerpf(absf(fltLean), 1.45, fltDown)), Vector3.UP * 0.12 * fltDown)
	_turn_wheels(fltSliding, 0.01)
	var fltRoll: float = minf(fltClock, 1.7) * clampf(vc3RiderSpeed.length() * 0.35 + 3.0, 3.0, 9.0)
	var bscRoll: Basis = Basis(Vector3.RIGHT, -fltRoll) * Basis(Vector3.FORWARD, fltSide * 1.2)
	# Rolls about the middle of the body, not the feet.
	nodRider.global_transform = Transform3D(global_basis * bscRoll, vc3Rider) * Transform3D(Basis.IDENTITY, Vector3(0.0, -0.85, -0.1))
	if scnRider == null:
		_fltTuck = 0.6
		_bend_rider(0.0)


## Where the rider's view is seen from now, in the world.
func eyes() -> Vector3:
	return nodRider.global_transform * _vc3Eyes


## From the rider's view the head and body would fill the screen.
func set_seen_from_seat(bolSeat: bool) -> void:
	for strPart: String in ["Head", "Neck", "Visor", "Body", "Hump", "Hips", "ArmLeft", "ArmRight"]:
		if _dicParts.has(strPart):
			(_dicParts[strPart] as MeshInstance3D).visible = not bolSeat
	if scnRider != null:
		nodRider.visible = not bolSeat


func _turn_wheels(fltSpeed: float, fltDelta: float) -> void:
	_fltTurned = wrapf(_fltTurned - fltSpeed / FLT_WHEEL * fltDelta, -PI, PI)
	for nodWheel: Node3D in [_nodFrontWheel, _nodBackWheel]:
		if nodWheel != null:
			nodWheel.rotation.x = _fltTurned


# ---------------------------------------------------------------- the placeholder rider

func _bend_rider(fltDive: float) -> void:
	var fltSide: float = _fltHang
	var vc3Hips: Vector3 = Vector3(fltSide * 0.2, 0.9 - absf(fltSide) * 0.05 + _fltStand * 0.16, 0.34 - _fltStand * 0.06)
	var vc3Chest: Vector3 = Vector3(fltSide * 0.27, 1.3, -0.02).lerp(Vector3(fltSide * 0.2, 1.1, -0.16), _fltTuck)
	vc3Chest += Vector3(0.0, 0.05 * fltDive - absf(fltSide) * 0.12 + _fltStand * 0.08, 0.03 * fltDive)
	vc3Hips += Vector3(0.0, 0.3, 0.02) * _fltUpright
	vc3Chest += Vector3(0.0, 0.32, -0.04) * _fltUpright
	var vc3Head: Vector3 = vc3Chest + Vector3(fltSide * 0.06, 0.21, -0.13).lerp(Vector3(0.0, 0.13, -0.21), _fltTuck)
	# (A little lower and further back than the real eyes, so the bars and screen show.)
	_vc3Eyes = Vector3(fltSide * 0.26, 1.33 - absf(fltSide) * 0.1, 0.04).lerp(Vector3(fltSide * 0.2, 1.2, 0.0), _fltTuck)
	_vc3Eyes.y += 0.3 * _fltUpright
	(_dicParts["Hips"] as Node3D).position = vc3Hips
	_stretch("Body", vc3Hips + Vector3(0.0, 0.05, 0.0), vc3Chest)
	(_dicParts["Hump"] as Node3D).position = vc3Chest.lerp(vc3Hips, 0.12) + Vector3(0.0, 0.1, 0.06)
	_stretch("Neck", vc3Chest, vc3Head)
	(_dicParts["Head"] as Node3D).position = vc3Head
	(_dicParts["Visor"] as Node3D).position = vc3Head + Vector3(0.0, 0.01, -0.075)
	for intSide: int in 2:
		var fltOut: float = -1.0 if intSide == 0 else 1.0
		var strSide: String = "Left" if intSide == 0 else "Right"
		var vc3Mirror: Vector3 = Vector3(fltOut, 1.0, 1.0)
		var vc3Shoulder: Vector3 = vc3Chest + Vector3(fltOut * 0.18, 0.02, 0.0)
		var vc3Hand: Vector3 = VC3_GRIP * vc3Mirror
		var vc3Elbow: Vector3 = (vc3Shoulder + vc3Hand) * 0.5 + Vector3(fltOut * 0.12, -0.08, 0.05)
		_stretch("Arm" + strSide, vc3Shoulder, vc3Elbow)
		_stretch("Forearm" + strSide, vc3Elbow, vc3Hand)
		# The knee on the inside of the corner comes out towards the road.
		var fltKneeOut: float = maxf(fltSide * fltOut, 0.0)
		var vc3Foot: Vector3 = VC3_PEG * vc3Mirror
		var vc3Knee: Vector3 = Vector3(fltOut * (0.24 + fltKneeOut * 0.3), 0.72 - fltKneeOut * 0.12 + _fltStand * 0.05, -0.08 + fltKneeOut * 0.1)
		vc3Knee += Vector3(0.0, 0.1, 0.16) * _fltUpright
		_stretch("Thigh" + strSide, vc3Hips + Vector3(fltOut * 0.1, -0.02, 0.0), vc3Knee)
		_stretch("Shin" + strSide, vc3Knee, vc3Foot)
		_stretch("Boot" + strSide, vc3Foot + Vector3(0.0, 0.0, 0.06), vc3Foot + Vector3(0.0, -0.03, -0.18))


## Lays a part (made 1 m long, standing up) between two points.
func _stretch(strPart: String, vc3A: Vector3, vc3B: Vector3) -> void:
	var vc3Along: Vector3 = vc3B - vc3A
	var fltLong: float = maxf(vc3Along.length(), 0.01)
	var vc3Up: Vector3 = vc3Along / fltLong
	var vc3Side: Vector3 = vc3Up.cross(Vector3.BACK if absf(vc3Up.z) < 0.9 else Vector3.RIGHT).normalized()
	(_dicParts[strPart] as Node3D).transform = Transform3D(Basis(vc3Side, vc3Up * fltLong, vc3Side.cross(vc3Up)), (vc3A + vc3B) * 0.5)


func _make_rider() -> Node3D:
	var nodRoot: Node3D = Node3D.new()
	nodRoot.name = "Rider"
	var matSuit: StandardMaterial3D = _paint(colSuit, 0.55)
	var matTrim: StandardMaterial3D = _paint(colBike, 0.5)
	var matHelmet: StandardMaterial3D = _paint(colHelmet, 0.25)
	_dicParts["Hips"] = _add(nodRoot, "Hips", _ball(0.16), Vector3.ZERO, matSuit)
	_dicParts["Body"] = _add(nodRoot, "Body", _limb(0.17, 0.2), Vector3.ZERO, matTrim)
	_dicParts["Hump"] = _add(nodRoot, "Hump", _ball(0.1), Vector3.ZERO, matSuit)
	_dicParts["Neck"] = _add(nodRoot, "Neck", _limb(0.075, 0.07), Vector3.ZERO, matSuit)
	_dicParts["Head"] = _add(nodRoot, "Head", _ball(0.145), Vector3.ZERO, matHelmet)
	_dicParts["Visor"] = _add(nodRoot, "Visor", _ball(0.1), Vector3.ZERO, _paint(Color(0.05, 0.06, 0.08), 0.1))
	for strSide: String in ["Left", "Right"]:
		_dicParts["Arm" + strSide] = _add(nodRoot, "Arm" + strSide, _limb(0.065, 0.055), Vector3.ZERO, matTrim)
		_dicParts["Forearm" + strSide] = _add(nodRoot, "Forearm" + strSide, _limb(0.055, 0.045), Vector3.ZERO, matSuit)
		_dicParts["Thigh" + strSide] = _add(nodRoot, "Thigh" + strSide, _limb(0.095, 0.07), Vector3.ZERO, matSuit)
		_dicParts["Shin" + strSide] = _add(nodRoot, "Shin" + strSide, _limb(0.07, 0.055), Vector3.ZERO, matTrim)
		_dicParts["Boot" + strSide] = _add(nodRoot, "Boot" + strSide, _limb(0.05, 0.05), Vector3.ZERO, matSuit)
	return nodRoot


# ---------------------------------------------------------------- the headlight

## Makes the lamps the first time they are wanted: by day they cost nothing.
func _switch_lamps() -> void:
	if nodBike == null:
		return
	if _nodLamps == null:
		if not bolHeadlight:
			return
		_make_lamps()
	_nodLamps.visible = bolHeadlight


## A long narrow beam for the road far ahead, and a wide one for the ground and hedges close by. No
## shadows: drawing the woods again for the lamp would cost far more than it shows.
func _make_lamps() -> void:
	_nodLamps = Node3D.new()
	_nodLamps.name = "Lamps"
	nodBike.add_child(_nodLamps)
	_add_beam("MainBeam", 13.0, fltLampReach, fltLampStrength, 2.2)
	_add_beam("LowBeam", 38.0, fltLampReach * 0.3, fltLampStrength * 0.1, 9.0)
	var matLamp: StandardMaterial3D = _paint(Color(1.0, 0.97, 0.88), 0.2)
	matLamp.emission_enabled = true
	matLamp.emission = Color(1.0, 0.95, 0.82)
	matLamp.emission_energy_multiplier = 4.0
	_add(_nodLamps, "Lens", _box(Vector3(0.2, 0.07, 0.02)), vc3Lamp, matLamp)
	if scnBike == null:
		var matTail: StandardMaterial3D = _paint(Color(1.0, 0.05, 0.04), 0.3)
		matTail.emission_enabled = true
		matTail.emission = Color(1.0, 0.04, 0.03)
		matTail.emission_energy_multiplier = 3.0
		_add(_nodLamps, "TailGlow", _box(Vector3(0.11, 0.045, 0.02)), Vector3(0.0, 0.93, 0.875), matTail)


func _add_beam(strName: String, fltWide: float, fltReach: float, fltStrength: float, fltDownDeg: float) -> void:
	var nodBeam: SpotLight3D = SpotLight3D.new()
	nodBeam.name = strName
	nodBeam.position = vc3Lamp + Vector3(0.0, 0.0, -0.3) # Past the front wheel, so the bike does not light itself.
	nodBeam.rotation_degrees.x = -fltDownDeg
	nodBeam.light_color = Color(1.0, 0.95, 0.84)
	nodBeam.light_energy = fltStrength
	nodBeam.spot_range = fltReach
	nodBeam.spot_angle = fltWide
	nodBeam.spot_attenuation = 0.6
	nodBeam.spot_angle_attenuation = 0.8
	nodBeam.shadow_enabled = false
	_nodLamps.add_child(nodBeam)


# ---------------------------------------------------------------- the placeholder bike

func _make_bike() -> Node3D:
	var nodRoot: Node3D = Node3D.new()
	nodRoot.name = "Bike"
	var matPaint: StandardMaterial3D = _paint(colBike, 0.3)
	var matStripe: StandardMaterial3D = _paint(colStripe, 0.35)
	var matDark: StandardMaterial3D = _paint(Color(0.1, 0.1, 0.11), 0.6)
	var matMetal: StandardMaterial3D = _paint(Color(0.55, 0.56, 0.58), 0.35)
	matMetal.metallic = 0.7
	# Fairing, tank, seat and tail.
	_add(nodRoot, "Belly", _wedge(Vector3(0.3, 0.3, 0.82), 0.6), Vector3(0.0, 0.38, -0.05), matPaint)
	_add(nodRoot, "Sides", _box(Vector3(0.38, 0.36, 0.62)), Vector3(0.0, 0.62, -0.2), matPaint)
	_add(nodRoot, "StripeLow", _box(Vector3(0.386, 0.07, 0.6)), Vector3(0.0, 0.55, -0.2), matStripe)
	var nodNose: MeshInstance3D = _add(nodRoot, "Nose", _wedge(Vector3(0.34, 0.42, 0.36), 0.15), Vector3(0.0, 0.8, -0.57), matPaint)
	nodNose.rotation.x = -PI * 0.5
	_add(nodRoot, "Number", _box(Vector3(0.2, 0.15, 0.02)), Vector3(0.0, 0.84, -0.7), matStripe).rotation.x = 0.35
	var matGlass: StandardMaterial3D = _paint(Color(0.35, 0.42, 0.5, 0.4), 0.05)
	matGlass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_add(nodRoot, "Screen", _box(Vector3(0.25, 0.2, 0.012)), Vector3(0.0, 1.0, -0.55), matGlass).rotation.x = -0.75
	_add(nodRoot, "Tank", _ball(0.2), Vector3(0.0, 0.85, -0.12), matPaint).scale = Vector3(0.85, 0.75, 1.35)
	_add(nodRoot, "Dash", _box(Vector3(0.16, 0.08, 0.03)), Vector3(0.0, 0.95, -0.47), matDark).rotation.x = -0.5
	_add(nodRoot, "Seat", _box(Vector3(0.24, 0.07, 0.4)), Vector3(0.0, 0.8, 0.33), matDark).rotation.x = 0.08
	var nodTail: MeshInstance3D = _add(nodRoot, "Tail", _wedge(Vector3(0.22, 0.42, 0.15), 0.35), Vector3(0.0, 0.89, 0.66), matPaint)
	nodTail.rotation.x = PI * 0.5 - 0.15
	_add(nodRoot, "TailLight", _box(Vector3(0.1, 0.04, 0.02)), Vector3(0.0, 0.93, 0.87), _paint(Color(0.8, 0.03, 0.03), 0.3))
	_add(nodRoot, "Engine", _box(Vector3(0.32, 0.32, 0.36)), Vector3(0.0, 0.48, 0.05), matDark)
	_add(nodRoot, "Swingarm", _box(Vector3(0.24, 0.07, 0.56)), Vector3(0.0, 0.36, 0.45), matMetal)
	var nodPipe: MeshInstance3D = _add(nodRoot, "Exhaust", _tube(0.055, 0.42), Vector3(0.2, 0.52, 0.62), matMetal)
	nodPipe.rotation.x = PI * 0.5 - 0.3
	for fltOut: float in [-1.0, 1.0]:
		var nodPeg: MeshInstance3D = _add(nodRoot, "Peg", _tube(0.014, 0.1), VC3_PEG * Vector3(fltOut, 1.0, 1.0) + Vector3(0.0, -0.06, 0.0), matMetal)
		nodPeg.rotation.z = PI * 0.5
	var nodBack: Node3D = _wheel("BackWheel", 0.19)
	nodBack.position = Vector3(0.0, FLT_WHEEL, FLT_AXLE)
	nodRoot.add_child(nodBack)
	# The forks lean back, and everything that steers hangs from the top of them.
	var nodBars: Node3D = Node3D.new()
	nodBars.name = "Bars"
	nodBars.position = Vector3(0.0, 0.88, -0.43)
	nodRoot.add_child(nodBars)
	for fltOut: float in [-1.0, 1.0]:
		var nodFork: MeshInstance3D = _add(nodBars, "Fork", _tube(0.025, 0.66), Vector3(fltOut * 0.09, -0.28, -0.14), matMetal)
		nodFork.rotation.x = 0.45
		_add(nodBars, "Grip", _tube(0.017, 0.2), Vector3(fltOut * 0.26, 0.0, 0.0), matDark).rotation.z = PI * 0.5
		_add(nodBars, "Lever", _box(Vector3(0.15, 0.01, 0.015)), Vector3(fltOut * 0.25, 0.0, -0.06), matMetal)
	_add(nodBars, "Mudguard", _box(Vector3(0.14, 0.03, 0.3)), Vector3(0.0, -0.57 + FLT_WHEEL + 0.04, -0.27), matPaint)
	var nodFront: Node3D = _wheel("FrontWheel", 0.12)
	nodFront.position = Vector3(0.0, FLT_WHEEL - 0.88, -FLT_AXLE + 0.43)
	nodBars.add_child(nodFront)
	return nodRoot


func _wheel(strName: String, fltWide: float) -> Node3D:
	var nodWheel: Node3D = Node3D.new()
	nodWheel.name = strName
	var mshTyre: TorusMesh = TorusMesh.new()
	mshTyre.outer_radius = FLT_WHEEL
	mshTyre.inner_radius = FLT_WHEEL - 0.1
	mshTyre.rings = 28
	mshTyre.ring_segments = 10
	var nodTyre: MeshInstance3D = _add(nodWheel, "Tyre", mshTyre, Vector3.ZERO, _paint(Color(0.05, 0.05, 0.055), 0.85))
	nodTyre.rotation.z = PI * 0.5
	nodTyre.scale.y = fltWide / 0.1
	var matRim: StandardMaterial3D = _paint(Color(0.75, 0.62, 0.2), 0.3)
	for intSpoke: int in 3:
		_add(nodWheel, "Spoke", _box(Vector3(0.03, (FLT_WHEEL - 0.07) * 2.0, 0.045)), Vector3.ZERO, matRim).rotation.x = PI * float(intSpoke) / 3.0
	for fltOut: float in [-0.05, 0.05]:
		_add(nodWheel, "Disc", _tube(0.13, 0.006), Vector3(fltOut, 0.0, 0.0), _paint(Color(0.6, 0.6, 0.62), 0.3)).rotation.z = PI * 0.5
	return nodWheel


static func _add(nodParent: Node3D, strName: String, mshShape: Mesh, vc3At: Vector3, matLook: Material) -> MeshInstance3D:
	var nodPart: MeshInstance3D = MeshInstance3D.new()
	nodPart.name = strName
	nodPart.mesh = mshShape
	nodPart.position = vc3At
	nodPart.material_override = matLook
	nodParent.add_child(nodPart)
	return nodPart


static func _paint(colLook: Color, fltRough: float) -> StandardMaterial3D:
	var matLook: StandardMaterial3D = StandardMaterial3D.new()
	matLook.albedo_color = colLook
	matLook.roughness = fltRough
	return matLook


static func _box(vc3Size: Vector3) -> BoxMesh:
	var mshBox: BoxMesh = BoxMesh.new()
	mshBox.size = vc3Size
	return mshBox


## A block that narrows to fltTop of its width and depth at the top.
static func _wedge(vc3Size: Vector3, fltTop: float) -> ArrayMesh:
	var stShape: SurfaceTool = SurfaceTool.new()
	stShape.begin(Mesh.PRIMITIVE_TRIANGLES)
	stShape.set_smooth_group(-1)
	var arrCorners: Array[Vector3] = []
	for fltY: float in [-0.5, 0.5]:
		var fltShare: float = 1.0 if fltY < 0.0 else fltTop
		for vc2At: Vector2 in [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)]:
			arrCorners.append(Vector3(vc2At.x * fltShare, fltY, vc2At.y * fltShare) * vc3Size)
	for arrFace: Array in [[3, 2, 1, 0], [4, 5, 6, 7], [0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7]]:
		for intCorner: int in [0, 1, 2, 0, 2, 3]:
			stShape.add_vertex(arrCorners[int(arrFace[intCorner])])
	stShape.generate_normals()
	return stShape.commit()


static func _ball(fltRadius: float) -> SphereMesh:
	var mshBall: SphereMesh = SphereMesh.new()
	mshBall.radius = fltRadius
	mshBall.height = fltRadius * 2.0
	mshBall.radial_segments = 20
	mshBall.rings = 10
	return mshBall


static func _tube(fltRadius: float, fltLong: float) -> CylinderMesh:
	var mshTube: CylinderMesh = CylinderMesh.new()
	mshTube.top_radius = fltRadius
	mshTube.bottom_radius = fltRadius
	mshTube.height = fltLong
	mshTube.radial_segments = 16
	mshTube.rings = 1
	return mshTube


## An arm or leg 1 m long, for _stretch().
static func _limb(fltBottom: float, fltTop: float) -> CylinderMesh:
	var mshLimb: CylinderMesh = _tube(fltBottom, 1.0)
	mshLimb.top_radius = fltTop
	return mshLimb
