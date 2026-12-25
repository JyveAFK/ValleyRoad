class_name MotorbikeController
extends Node3D
## An arcade road-racing motorbike: throttle, brakes, a visible lean that does the turning, jumps
## over crests, wheelies, brushes with walls and crashes, seen from behind or from the rider's eyes.
## It is worked out from the ground's height, not with a physics body, so it is steady at 200 mph and
## works on ground without collision. It holds no lap times or other game rules; it reports what
## happens through signals.
##
## Drop it in:
##   1. Make a MotorbikeController node on the ground, facing -Z. Copy motorbike_model.gd too: it
##      makes the bike and rider you see (placeholders, or your own models in its slots).
##   2. Ground with collision: set intGroundMask. Ground without (heightmaps, streamed worlds): set
##      cbGroundHeight to a func(x, z) -> float, in the same space as this node's global_position.
##   3. Optional: cbGrip, a func(x, z) -> float, 1 on tarmac and about 0.45 on grass. cbWall, a
##      func(from: Vector3, to: Vector3) -> Vector3, for walls that are not in the physics world: the
##      way out of the one in between, or zero. Other walls need
##      collision on intWallMask. cbBank, a func(from: Vector3, to: Vector3) -> Vector3, for banks the
##      wheels ride up instead: x and z point back down it, as long as the share of it climbed
##      (0 to 1); y is how high the wheels then are (m). Zero away from one. cbRespawn, a func(vc3Crashed) -> Transform3D, says where to get
##      back on after a crash (left empty: on the spot). cbCorner, a func() -> float, 0 on a long
##      straight to 1 as a corner nears, moves the chase camera in ahead of time (left empty: it
##      follows the lean).
##   4. Leave bolPlayerControlled on for the player: it reads the keys below (added to the InputMap
##      if missing) and makes its own camera. AI rides it through bolUseOverride and the overrides.
##   5. It moves every drawn frame, not on the physics tick: if the project uses physics
##      interpolation, turn it off for this node. A world with a floating origin calls shift().
##
## Keys (the default actions; on a gamepad: triggers, left stick, Y and the back button):
##   W / S       throttle / brakes (held at a standstill: walk it backwards)
##   A / D       lean left / right
##   C           chase view / rider's view
##
## How it rides: leaning is what turns it, and it turns less the faster it goes, so a corner taken
## too fast runs wide. Slowly, the handlebars do most of that: the lean you see grows with speed.
## A tap of a key leans it a little, holding it leans it all the way. Tyres share their grip
## between turning and braking, so brake before leaning. Slower than fltStandSpeed it turns
## very tightly, and keeps rolling while it is steered hard, even on the brakes: straighten up to stop.
## Slowing down into such a turn the rider stands on the pegs; pulling away, the rider stays seated. A grass bank slows it and steers it back, unless hit hard.
## It leaves the ground wherever the road drops away faster than gravity pulls it down.

signal took_off
signal landed(fltFallSpeed: float)
signal wall_brushed(fltHitSpeed: float)
signal crashed(strWhy: String)
signal recovered
signal view_changed(bolRiderView: bool)

const DIC_DEFAULT_KEYS: Dictionary = {
	"bike_throttle": [KEY_W, KEY_UP],
	"bike_brake": [KEY_S, KEY_DOWN],
	"bike_left": [KEY_A, KEY_LEFT],
	"bike_right": [KEY_D, KEY_RIGHT],
	"bike_view": [KEY_C],
}
## Gamepad axes: action -> [axis, direction].
const DIC_DEFAULT_STICKS: Dictionary = {
	"bike_throttle": [JOY_AXIS_TRIGGER_RIGHT, 1.0],
	"bike_brake": [JOY_AXIS_TRIGGER_LEFT, 1.0],
	"bike_left": [JOY_AXIS_LEFT_X, -1.0],
	"bike_right": [JOY_AXIS_LEFT_X, 1.0],
}
const DIC_DEFAULT_PAD_BUTTONS: Dictionary = {
	"bike_view": JOY_BUTTON_Y,
}
const FLT_DEADZONE: float = 0.12
const FLT_GRAVITY: float = 9.8
## The longest step worked out in one go (s); longer frames are cut up.
const FLT_STEP: float = 1.0 / 120.0
## Closer to the ground than this still counts as on it (m): the suspension's reach.
const FLT_TOUCHING: float = 0.07
## The ray for ground with collision starts this far above the wheels (m): the highest step up.
const FLT_STEP_UP: float = 0.6
## Speeds at the top of each gear, as a share of the top speed (for the read-out and the sound).
const ARR_GEARS: Array[float] = [0.36, 0.5, 0.63, 0.76, 0.88, 1.02]

@export_group("Engine and brakes")
@export var fltTopSpeed: float = 91.5           # m/s on the flat (91.5 is about 205 mph)
@export var fltLaunch: float = 9.5              # m/s², the most it can pull before the front lifts too far
@export var fltPower: float = 620.0             # watts per kg, bike and rider together
@export var fltBraking: float = 16.0            # m/s², never more than the tyres hold (fltTyreGrip)
@export var fltCoasting: float = 1.2            # m/s², engine braking with the throttle shut

@export_group("Handling")
@export var fltMaxLeanDeg: float = 56.0
@export var fltLeanRateDeg: float = 125.0       # deg/s, how fast it tips in at low speed
@export var fltFastLeanRateDeg: float = 75.0    # and at top speed
@export var fltSteerResponse: float = 3.5       # how quickly a key press builds up
@export var fltSteerRelease: float = 8.0        # and dies away when let go or reversed
## The share of the lean that shows at fltSlowSpeed and below; it grows to all of it at
## fltFullLeanSpeed. It only changes the look: the bike turns just as well.
@export_range(0.0, 1.0) var fltSlowLean: float = 0.2
@export var fltSlowSpeed: float = 7.0           # m/s (7 is about 16 mph)
@export var fltFullLeanSpeed: float = 42.0      # m/s (42 is about 94 mph)
@export var fltTightestTurn: float = 5.0        # radius at low speed (m)
@export var fltStandSpeed: float = 2.24         # slower than this it turns tighter, stood on the pegs (2.24 is 5 mph)
@export var fltStandingTurn: float = 2.0        # radius then (m)
@export var fltCrawl: float = 1.8               # it does not slow below this in a hard turn (m/s; 1.8 is 4 mph)
## Sideways pull the tyres can hold on tarmac (m/s²).
@export var fltTyreGrip: float = 16.0
@export var fltWheelbase: float = 1.42

@export_group("Off the road")
@export var fltGrassDrag: float = 4.5           # m/s² lost where cbGrip gives 0.5 or less
@export var fltSlideTime: float = 0.25          # leaning past the grip this long is a crash (s)

@export_group("Walls and crashes")
@export_flags_3d_physics var intWallMask: int = 4
@export var fltBrushSpeed: float = 6.0          # hitting a wall faster than this, straight on, is a crash (m/s)
@export var fltBrushLoss: float = 0.35          # share of the hit speed lost along the wall
## A bank (cbBank) hit faster than this, straight on, is a crash (m/s); slower, it is ridden.
@export var fltBankCrash: float = 16.0
@export var fltBankDrag: float = 6.0            # m/s² lost high up a bank
@export var fltBankPush: float = 6.0            # m/s² it steers the bike back with there
@export var fltHardLanding: float = 13.0        # m/s
@export var fltCrashTime: float = 3.0           # until back on the bike (s)
@export var fltRestartSpeed: float = 12.0       # rolling again at this speed, where cbRespawn says (m/s)

@export_group("Ground")
@export_flags_3d_physics var intGroundMask: int = 1

@export_group("Player")
@export var bolPlayerControlled: bool = true
@export var bolInputEnabled: bool = true
@export var bolMakeCamera: bool = true

@export_group("Cameras")
@export var bolRiderView: bool = false
@export var fltChaseNear: float = 3.4           # behind the bike in and before corners (m)
@export var fltChaseFar: float = 7.0            # on a long straight
@export var fltChaseHeight: float = 2.2       # above the road; a little more on straights, less in corners
@export var fltChaseLookAhead: float = 6.0      # it looks at a spot this far in front of the bike (m)
@export var fltChaseLookHeight: float = 0.9     # and this high above the road
@export var fltFov: float = 68.0
@export var fltFastFov: float = 88.0            # at top speed
@export_range(0.0, 1.0) var fltChaseLean: float = 0.25  # share of the lean each view tilts with
@export_range(0.0, 1.0) var fltRiderLean: float = 0.55

# --- your ground -----------------------------------------------------------
var cbGroundHeight: Callable
var cbGrip: Callable
var cbRespawn: Callable
var cbWall: Callable
var cbBank: Callable
var cbCorner: Callable

# --- state -----------------------------------------------------------------
var nodModel: MotorbikeModel
var nodCamera: Camera3D
var fltThrottle: float = 0.0                    # 0 .. 1
var fltBrake: float = 0.0                       # 0 .. 1
var fltSteer: float = 0.0                       # -1 left .. 1 right
var fltSpeed: float = 0.0                       # m/s forwards (negative: walking it back)
var fltHeading: float = 0.0                     # radians about Y
var fltLean: float = 0.0                        # radians, positive to the right: what turns it
var fltShownLean: float = 0.0                   # and what you see of it (fltSlowLean)
var fltRise: float = 0.0                        # m/s upwards
var fltAir: float = 0.0                         # metres off the ground
var fltAirTime: float = 0.0                     # of this jump, or of the last one (s)
var fltGrip: float = 1.0                        # what cbGrip gave last
var fltBank: float = 0.0                        # how far up a bank, 0 .. 1 (cbBank)
var fltWheelie: float = 0.0                     # radians the front is up
var fltSlope: float = 0.0                       # radians the road climbs
var fltRevs: float = 0.0                        # 0 .. 1, for a rev counter or the engine's sound
var intGear: int = 1
var bolGrounded: bool = true
var bolStanding: bool = false                   # stood on the pegs, in a slow turn
var bolCrashed: bool = false
var fltCrashClock: float = 0.0
# overrides (AI and tests)
var bolUseOverride: bool = false
var fltThrottleOverride: float = 0.0
var fltBrakeOverride: float = 0.0
var fltSteerOverride: float = 0.0

var _vc3Bank: Vector3 = Vector3.ZERO            # what cbBank gave last
var _bolRolledIn: bool = false                  # has been faster than fltStandSpeed since it last stopped
var _fltContact: float = 0.0
var _fltSliding: float = 0.0
var _fltDip: float = 0.0
var _fltPull: float = 0.0                       # m/s² along the road, smoothed, for the pose
var _fltCloseness: float = 0.0
var _fltCamHeading: float = 0.0
var _fltCamLean: float = 0.0
var _fltCamY: float = 0.0
var _vc3Slide: Vector3 = Vector3.ZERO           # the crash: the bike's velocity
var _vc3Rider: Vector3 = Vector3.ZERO           # where the rider is, and how fast
var _vc3RiderSpeed: Vector3 = Vector3.ZERO


func _ready() -> void:
	fltHeading = _heading_of(global_transform)
	for nodChild: Node in get_children():
		if nodChild is MotorbikeModel:
			nodModel = nodChild
	if nodModel == null:
		nodModel = MotorbikeModel.new()
		nodModel.name = "Model"
		add_child(nodModel)
	if bolPlayerControlled:
		ensure_actions()
		if bolMakeCamera:
			nodCamera = Camera3D.new()
			nodCamera.name = "BikeCamera"
			nodCamera.top_level = true
			nodCamera.near = 0.1
			nodCamera.far = 80000.0
			add_child(nodCamera)
			nodCamera.make_current()
	place(global_transform)


static func ensure_actions() -> void:
	for strAction: String in DIC_DEFAULT_KEYS:
		if InputMap.has_action(strAction):
			continue
		InputMap.add_action(strAction, FLT_DEADZONE)
		for intKey: Key in DIC_DEFAULT_KEYS[strAction]:
			var evKey: InputEventKey = InputEventKey.new()
			evKey.physical_keycode = intKey
			InputMap.action_add_event(strAction, evKey)
		if DIC_DEFAULT_STICKS.has(strAction):
			var evStick: InputEventJoypadMotion = InputEventJoypadMotion.new()
			evStick.axis = DIC_DEFAULT_STICKS[strAction][0]
			evStick.axis_value = DIC_DEFAULT_STICKS[strAction][1]
			InputMap.action_add_event(strAction, evStick)
		if DIC_DEFAULT_PAD_BUTTONS.has(strAction):
			var evButton: InputEventJoypadButton = InputEventJoypadButton.new()
			evButton.button_index = DIC_DEFAULT_PAD_BUTTONS[strAction]
			InputMap.action_add_event(strAction, evButton)


## Puts the bike on the ground there, upright, at this speed. Only the heading of trnTo is used.
func place(trnTo: Transform3D, fltAtSpeed: float = 0.0) -> void:
	fltHeading = _heading_of(trnTo)
	fltSpeed = fltAtSpeed
	fltLean = 0.0
	fltSteer = 0.0
	fltRise = 0.0
	fltAir = 0.0
	fltWheelie = 0.0
	bolGrounded = true
	bolCrashed = false
	bolStanding = false
	_bolRolledIn = false
	fltBank = 0.0
	_vc3Bank = Vector3.ZERO
	_fltSliding = 0.0
	_fltDip = 0.0
	_fltPull = 0.0
	global_position = trnTo.origin
	_fltContact = _contact(global_position)
	if is_finite(_fltContact):
		global_position.y = _fltContact
	_fltCamHeading = fltHeading
	_fltCamLean = 0.0
	_fltCamY = global_position.y
	_pose(0.0)
	_place_camera(0.0)


## For a world with a floating origin: everything has just moved by -vc3Offset.
func shift(vc3Offset: Vector3) -> void:
	global_position -= vc3Offset
	_vc3Rider -= vc3Offset
	_fltContact -= vc3Offset.y
	_fltCamY -= vc3Offset.y
	if nodCamera != null:
		nodCamera.global_position -= vc3Offset


func forward() -> Vector3:
	return Vector3(-sin(fltHeading), 0.0, -cos(fltHeading))


## The corner it is turning now, or would at this lean: 1 / radius, positive to the right.
func bend() -> float:
	return _turn_rate() / maxf(absf(fltSpeed), 0.1)


func _unhandled_input(evInput: InputEvent) -> void:
	if bolPlayerControlled and bolInputEnabled and evInput.is_action_pressed("bike_view"):
		bolRiderView = not bolRiderView
		view_changed.emit(bolRiderView)


func _process(fltDelta: float) -> void:
	_read_controls(fltDelta)
	step(minf(fltDelta, 0.1))
	_pose(fltDelta)
	_place_camera(minf(fltDelta, 0.1))


## Moves on by this many seconds. Called every frame; tests can call it themselves.
func step(fltDelta: float) -> void:
	var intSteps: int = ceili(fltDelta / FLT_STEP)
	for intStep: int in intSteps:
		if bolCrashed:
			_tumble(fltDelta / float(intSteps))
		else:
			_ride(fltDelta / float(intSteps))


func _read_controls(fltDelta: float) -> void:
	var fltWanted: float = 0.0
	if bolUseOverride:
		fltThrottle = clampf(fltThrottleOverride, 0.0, 1.0)
		fltBrake = clampf(fltBrakeOverride, 0.0, 1.0)
		fltWanted = clampf(fltSteerOverride, -1.0, 1.0)
	elif bolPlayerControlled and bolInputEnabled:
		fltThrottle = Input.get_action_strength("bike_throttle")
		fltBrake = Input.get_action_strength("bike_brake")
		fltWanted = Input.get_axis("bike_left", "bike_right")
	else:
		fltThrottle = 0.0
		fltBrake = 0.0
	var bolMore: bool = fltWanted * fltSteer >= 0.0 and absf(fltWanted) > absf(fltSteer)
	fltSteer = lerpf(fltSteer, fltWanted, _ease(fltSteerResponse if bolMore else fltSteerRelease, fltDelta))


# ---------------------------------------------------------------- riding

func _ride(fltDelta: float) -> void:
	if cbGrip.is_valid():
		fltGrip = float(cbGrip.call(global_position.x, global_position.z))
	_lean(fltDelta)
	if bolGrounded:
		_drive(fltDelta)
	_stand()
	fltHeading = wrapf(fltHeading - _turn_rate() * fltDelta, -PI, PI)
	if bolCrashed or _move(fltDelta):
		return
	_follow_ground(fltDelta)


## Tips towards the lean being asked for. The rider never asks for more than the ground will hold,
## but coming onto grass already leaned over is another matter.
func _lean(fltDelta: float) -> void:
	var fltFast: float = clampf(absf(fltSpeed) / fltTopSpeed, 0.0, 1.0)
	var fltMost: float = minf(deg_to_rad(fltMaxLeanDeg), atan(fltSpeed * fltSpeed / (_tightest() * FLT_GRAVITY)))
	fltMost = minf(fltMost, atan(fltTyreGrip * fltGrip * 0.95 / FLT_GRAVITY))
	var fltRate: float = deg_to_rad(lerpf(fltLeanRateDeg, fltFastLeanRateDeg, fltFast)) * (1.0 if bolGrounded else 0.35)
	var fltWanted: float = fltSteer * fltMost
	if fltBank > 0.0 and fltWanted * _vc3Bank.dot(forward().cross(Vector3.UP)) < 0.0: # No room to lean into the bank.
		fltWanted *= lerpf(1.0, 0.3, fltBank)
	# (A bank holds the tyres up, where flat grass would let them go.)
	var bolSliding: bool = bolGrounded and fltBank <= 0.0 and fltSpeed > 8.0 and FLT_GRAVITY * tan(absf(fltLean)) > fltTyreGrip * fltGrip * 1.12
	if bolSliding: # A sliding bike is slow to pick up.
		fltRate *= 0.35
	# Eased as it gets there, so it settles instead of stopping dead.
	fltLean = move_toward(fltLean, fltWanted, minf(fltRate, absf(fltWanted - fltLean) * 9.0) * fltDelta)
	if not bolGrounded:
		return
	_fltSliding = _fltSliding + fltDelta if bolSliding else maxf(_fltSliding - fltDelta * 2.0, 0.0)
	if _fltSliding > fltSlideTime:
		crash("lost grip")


## Up on the pegs when slowing down into a turn; not when pulling away from a stop.
func _stand() -> void:
	if fltSpeed > fltStandSpeed:
		_bolRolledIn = true
	elif fltSpeed < 0.4:
		_bolRolledIn = false
	if bolStanding:
		bolStanding = bolGrounded and _bolRolledIn and fltSpeed < fltStandSpeed * 1.15 and absf(fltSteer) > 0.15
	else:
		bolStanding = bolGrounded and _bolRolledIn and fltSpeed < fltStandSpeed and absf(fltSteer) > 0.3 and fltThrottle < 0.1


## The tightest turn at this speed (radius, m): much tighter at walking pace.
func _tightest() -> float:
	return lerpf(fltStandingTurn, fltTightestTurn, smoothstep(fltStandSpeed, fltStandSpeed * 2.0, absf(fltSpeed)))


func _turn_rate() -> float:
	if not bolGrounded or absf(fltSpeed) < 0.2:
		return 0.0
	return FLT_GRAVITY * tan(fltLean) / fltSpeed


func _drive(fltDelta: float) -> void:
	var fltBefore: float = fltSpeed
	var fltGoing: float = absf(fltSpeed)
	# Air drag is whatever balances the engine at top speed.
	var fltPush: float = -fltPower / pow(fltTopSpeed, 3.0) * fltSpeed * fltGoing
	fltPush += fltThrottle * minf(fltLaunch * lerpf(0.4, 1.0, fltGrip), fltPower / maxf(fltGoing, 1.0))
	fltPush -= FLT_GRAVITY * sin(fltSlope)
	var fltHold: float = fltCoasting * (1.0 - fltThrottle) + fltGrassDrag * clampf((1.0 - fltGrip) * 2.0, 0.0, 1.0) * clampf(fltGoing / 10.0, 0.0, 1.0)
	# What turning leaves over for the brakes.
	var fltTurning: float = clampf(FLT_GRAVITY * tan(absf(fltLean)) / maxf(fltTyreGrip * fltGrip, 0.1), 0.0, 0.97)
	if fltBrake > 0.0 and fltThrottle < 0.05 and fltSpeed < 0.6:
		fltSpeed = move_toward(fltSpeed, -1.8 * fltBrake, 3.0 * fltDelta) # Feet down, walking it back.
		_fltPull = 0.0
		return
	fltHold += fltBrake * minf(fltBraking, fltTyreGrip * fltGrip) * sqrt(1.0 - fltTurning * fltTurning)
	fltSpeed += fltPush * fltDelta
	fltSpeed = move_toward(fltSpeed, 0.0, fltHold * fltDelta)
	if fltBefore > 0.0 and absf(fltSteer) > 0.4: # Kept rolling round a slow turn.
		fltSpeed = maxf(fltSpeed, minf(fltBefore, fltCrawl))
	_fltPull = lerpf(_fltPull, (fltSpeed - fltBefore) / fltDelta, _ease(8.0, fltDelta))


## Forwards, unless there is a wall. True if that was a crash.
func _move(fltDelta: float) -> bool:
	var vc3From: Vector3 = global_position
	_vc3Bank = cbBank.call(vc3From, vc3From + forward() * fltSpeed * fltDelta) if cbBank.is_valid() else Vector3.ZERO
	fltBank = minf(Vector2(_vc3Bank.x, _vc3Bank.z).length(), 1.0)
	if fltBank > 0.0 and _ride_bank(fltDelta):
		return true
	var vc3Go: Vector3 = forward() * fltSpeed * fltDelta + Vector3(_vc3Bank.x, 0.0, _vc3Bank.z) * 0.4 * fltDelta
	if intWallMask != 0 and is_inside_tree() and fltSpeed > 0.5:
		var vc3Middle: Vector3 = Vector3.UP * 0.55
		var prmRay: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(vc3From + vc3Middle, vc3From + vc3Middle + vc3Go + forward() * 0.95, intWallMask)
		var dicHit: Dictionary = get_world_3d().direct_space_state.intersect_ray(prmRay)
		if dicHit.is_empty(): # Brushing along one: feel to both sides too.
			for fltSide: float in [-0.5, 0.5]:
				var vc3Side: Vector3 = vc3From + vc3Middle + vc3Go
				prmRay.from = vc3Side
				prmRay.to = vc3Side + forward().cross(Vector3.UP) * fltSide
				dicHit = get_world_3d().direct_space_state.intersect_ray(prmRay)
				if not dicHit.is_empty():
					break
		if dicHit.is_empty() and cbWall.is_valid():
			var vc3Wall: Vector3 = cbWall.call(vc3From, vc3From + vc3Go)
			if vc3Wall != Vector3.ZERO:
				dicHit = {"normal": vc3Wall}
		if not dicHit.is_empty():
			var vc3Out: Vector3 = dicHit.normal
			vc3Out.y = 0.0
			vc3Out = vc3Out.normalized()
			var fltHit: float = -forward().dot(vc3Out) * fltSpeed
			if fltHit > fltBrushSpeed:
				crash("hit a wall")
				return true
			if fltHit > 0.0: # Along the wall instead, and a little slower.
				var vc3Along: Vector3 = (forward() - vc3Out * forward().dot(vc3Out)).normalized()
				if vc3Along != Vector3.ZERO:
					fltHeading = atan2(-(vc3Along.x + vc3Out.x * 0.03), -(vc3Along.z + vc3Out.z * 0.03))
				fltSpeed = maxf(fltSpeed - fltHit * fltBrushLoss - 6.0 * fltDelta, 0.0)
				fltLean *= 0.9
				vc3Go = forward() * fltSpeed * fltDelta
				wall_brushed.emit(fltHit)
			vc3Go += vc3Out * 0.4 * fltDelta
	global_position = vc3From + vc3Go
	return false


## Up the side of a bank: the higher the wheels, the less they can go on climbing, and the more it
## drags at them and steers them back down. True if it was hit too hard for that.
func _ride_bank(fltDelta: float) -> bool:
	var vc3Out: Vector3 = Vector3(_vc3Bank.x, 0.0, _vc3Bank.z).normalized()
	var fltInto: float = -forward().dot(vc3Out) * fltSpeed
	if fltInto > fltBankCrash:
		crash("hit a bank")
		return true
	var fltMost: float = fltBankCrash * (1.0 - fltBank)
	if absf(fltSpeed) < 3.0: # Walking pace: it only stops it climbing.
		if fltInto > fltMost:
			fltSpeed *= fltMost / fltInto
		return false
	var fltAlong: float = sqrt(maxf(fltSpeed * fltSpeed - fltInto * fltInto, 0.0))
	var fltNow: float = minf(fltInto, fltMost)
	if fltNow > -2.0: # Not so much that it is thrown across the road.
		fltNow -= fltBankPush * fltBank * fltDelta
	if fltAlong > 1.0:
		var vc3Along: Vector3 = (forward() - vc3Out * forward().dot(vc3Out)).normalized()
		var vc3Way: Vector3 = vc3Along * fltAlong - vc3Out * fltNow
		fltHeading = atan2(-vc3Way.x, -vc3Way.z)
	fltSpeed = sqrt(fltAlong * fltAlong + fltNow * fltNow) - maxf(fltInto - fltMost, 0.0) * fltBrushLoss
	fltSpeed = maxf(fltSpeed - fltBankDrag * fltBank * clampf(fltSpeed / 10.0, 0.0, 1.0) * fltDelta, 0.0)
	return false


## The wheels are pushed up by the road, and only gravity brings them down again.
func _follow_ground(fltDelta: float) -> void:
	var fltGround: float = _contact(global_position)
	var fltGroundRise: float = clampf((fltGround - _fltContact) / fltDelta, -absf(fltSpeed), absf(fltSpeed) * 0.35) # (A kerb is a hop, not a launch.)
	_fltContact = fltGround
	fltRise -= FLT_GRAVITY * fltDelta
	global_position.y += fltRise * fltDelta
	fltAir = global_position.y - fltGround
	if fltAir <= 0.0:
		var fltFall: float = fltGroundRise - fltRise
		global_position.y = fltGround
		fltAir = 0.0
		# (Smoothed, or every small bump would throw it.)
		fltRise = lerpf(fltRise, fltGroundRise, _ease(40.0, fltDelta)) if bolGrounded else fltGroundRise
		if not bolGrounded:
			bolGrounded = true
			_fltDip = clampf(fltFall * 0.02, 0.0, 0.16)
			if fltFall > fltHardLanding:
				crash("landed too hard")
				return
			fltSpeed = maxf(fltSpeed - fltFall * 0.25, 0.0)
			landed.emit(fltFall)
	elif bolGrounded and fltAir > FLT_TOUCHING:
		bolGrounded = false
		fltAirTime = 0.0
		took_off.emit()
	if not bolGrounded:
		fltAirTime += fltDelta


## The height the wheels stand at, and (in fltSlope) how steeply the road climbs between them.
func _contact(vc3At: Vector3) -> float:
	var vc3Half: Vector3 = forward() * fltWheelbase * 0.5
	var fltFront: float = ground_at(vc3At + vc3Half)
	var fltBack: float = ground_at(vc3At - vc3Half)
	if absf(fltFront - fltBack) < fltWheelbase:
		if bolGrounded:
			fltSlope = lerpf(fltSlope, atan2(fltFront - fltBack, fltWheelbase), 0.12)
		return (fltFront + fltBack) * 0.5
	return maxf(fltFront, fltBack) # Off an edge: the wheel still on something holds it up.


func ground_at(vc3At: Vector3) -> float:
	if cbGroundHeight.is_valid():
		return float(cbGroundHeight.call(vc3At.x, vc3At.z))
	if not is_inside_tree():
		return 0.0
	var prmRay: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(vc3At + Vector3.UP * FLT_STEP_UP, vc3At + Vector3.DOWN * 400.0, intGroundMask)
	var dicHit: Dictionary = get_world_3d().direct_space_state.intersect_ray(prmRay)
	return (dicHit.position as Vector3).y if not dicHit.is_empty() else vc3At.y - 400.0


# ---------------------------------------------------------------- crashing

## Off it comes. Also for the game to call, for things this script can't see (another rider, say).
func crash(strWhy: String) -> void:
	if bolCrashed:
		return
	bolCrashed = true
	fltCrashClock = 0.0
	_vc3Slide = forward() * fltSpeed * 0.8 + Vector3.UP * maxf(fltRise, 0.0)
	if strWhy == "hit a wall":
		_vc3Slide = -forward() * fltSpeed * 0.12
	_vc3Rider = global_position + Vector3.UP * 1.0
	_vc3RiderSpeed = _vc3Slide * 0.9 + Vector3.UP * clampf(fltSpeed * 0.08, 1.5, 4.5) + forward().cross(Vector3.UP) * signf(fltLean + 0.001) * 1.5
	fltThrottle = 0.0
	fltBrake = 0.0
	crashed.emit(strWhy)


func _tumble(fltDelta: float) -> void:
	fltCrashClock += fltDelta
	# The bike slides on its side.
	_vc3Slide.y -= FLT_GRAVITY * fltDelta
	global_position += _vc3Slide * fltDelta
	var fltGround: float = _contact(global_position)
	if global_position.y <= fltGround:
		global_position.y = fltGround
		_vc3Slide.y = 0.0
		_vc3Slide = _vc3Slide.move_toward(Vector3.ZERO, 14.0 * fltDelta)
	fltSpeed = Vector2(_vc3Slide.x, _vc3Slide.z).length()
	# The rider rolls and bounces along behind.
	_vc3RiderSpeed.y -= FLT_GRAVITY * fltDelta
	_vc3Rider += _vc3RiderSpeed * fltDelta
	var fltUnder: float = ground_at(_vc3Rider) + 0.25
	if _vc3Rider.y < fltUnder:
		_vc3Rider.y = fltUnder
		_vc3RiderSpeed.y = absf(_vc3RiderSpeed.y) * 0.3
		var vc3Flat: Vector3 = Vector3(_vc3RiderSpeed.x, 0.0, _vc3RiderSpeed.z).move_toward(Vector3.ZERO, 16.0 * fltDelta)
		_vc3RiderSpeed = Vector3(vc3Flat.x, _vc3RiderSpeed.y, vc3Flat.z)
	if fltCrashClock >= fltCrashTime:
		if cbRespawn.is_valid():
			place(cbRespawn.call(global_position), fltRestartSpeed)
		else: # From a standstill: it may be facing the wall it hit.
			place(Transform3D(Basis(Vector3.UP, fltHeading), global_position))
		recovered.emit()


# ---------------------------------------------------------------- what you see

func _pose(fltDelta: float) -> void:
	global_basis = Basis(Vector3.UP, fltHeading)
	# (Only what you see goes up a bank, so that a bank can't throw it into the air.)
	nodModel.position.y = lerpf(nodModel.position.y, _vc3Bank.y if not bolCrashed else 0.0, _ease(14.0, fltDelta))
	fltShownLean = fltLean * lerpf(fltSlowLean, 1.0, smoothstep(fltSlowSpeed, fltFullLeanSpeed, absf(fltSpeed)))
	var fltShare: float = clampf(absf(fltSpeed) / fltTopSpeed, 0.0, 1.0)
	intGear = 1
	while intGear < ARR_GEARS.size() and fltShare > ARR_GEARS[intGear - 1]:
		intGear += 1
	fltRevs = clampf(fltShare / ARR_GEARS[intGear - 1], 0.12, 1.0)
	if bolCrashed:
		nodModel.pose_crash(fltCrashClock, _vc3Slide.length(), _vc3Rider, _vc3RiderSpeed, fltShownLean)
		return
	# The front lifts under hard acceleration, more so over a crest, and dives under the brakes.
	var fltLift: float = 0.0
	if bolGrounded:
		fltLift = deg_to_rad(16.0) * smoothstep(6.0, 9.5, _fltPull) * (1.0 - absf(fltLean) / deg_to_rad(fltMaxLeanDeg))
	else:
		fltLift = clampf(deg_to_rad(4.0) + fltThrottle * deg_to_rad(7.0) - fltAirTime * 0.05, -0.1, 0.25)
	fltWheelie = lerpf(fltWheelie, fltLift, _ease(3.5, fltDelta))
	_fltDip = lerpf(_fltDip, 0.0, _ease(7.0, fltDelta))
	nodModel.pose({
		"lean": fltShownLean, "slope": fltSlope, "wheelie": fltWheelie, "dip": _fltDip,
		"dive": clampf(-_fltPull / fltBraking, 0.0, 1.0), "steer": fltSteer,
		"tuck": smoothstep(0.35, 0.75, fltShare) * (1.0 - absf(fltLean) / deg_to_rad(fltMaxLeanDeg)) * (1.0 - fltBrake),
		"speed": fltSpeed, "air": not bolGrounded,
		"standing": bolStanding,
	}, fltDelta)


func _place_camera(fltDelta: float) -> void:
	if nodCamera == null:
		return
	var fltEase: float = _ease(8.0, fltDelta) if fltDelta > 0.0 else 1.0
	var fltShare: float = clampf(absf(fltSpeed) / fltTopSpeed, 0.0, 1.0)
	var fltFovNow: float = lerpf(fltFov, fltFastFov, fltShare * fltShare)
	nodCamera.fov = lerpf(nodCamera.fov, fltFovNow, _ease(3.0, fltDelta) if fltDelta > 0.0 else 1.0)
	_fltCamLean = lerpf(_fltCamLean, fltShownLean, fltEase)
	nodModel.set_seen_from_seat(bolRiderView and not bolCrashed)
	if bolRiderView and not bolCrashed:
		# Moves with the rider's head, but tilts and pitches less than the bike does.
		var bscLook: Basis = Basis(Vector3.UP, fltHeading) * Basis(Vector3.RIGHT, fltSlope * 0.9 + fltWheelie * 0.35 - 0.05)
		bscLook = bscLook * Basis(Vector3.UP, -_fltCamLean * 0.12) * Basis(Vector3.FORWARD, _fltCamLean * fltRiderLean)
		nodCamera.global_transform = Transform3D(bscLook, nodModel.eyes())
		return
	# In close for a corner, before it arrives if the game says so; back out along a straight.
	var fltClose: float = absf(fltLean) / deg_to_rad(fltMaxLeanDeg)
	if cbCorner.is_valid():
		fltClose = maxf(fltClose, float(cbCorner.call()))
	var fltRate: float = 2.2 if fltClose > _fltCloseness else 0.8
	_fltCloseness = lerpf(_fltCloseness, clampf(fltClose, 0.0, 1.0), _ease(fltRate, fltDelta) if fltDelta > 0.0 else 1.0)
	_fltCamHeading = lerp_angle(_fltCamHeading, fltHeading, _ease(6.5, fltDelta) if fltDelta > 0.0 else 1.0)
	# (The height lags a little: a crest lifts the bike up the screen, and a jump shows.)
	_fltCamY = lerpf(_fltCamY, global_position.y, _ease(9.0 if bolGrounded else 5.0, fltDelta) if fltDelta > 0.0 else 1.0)
	_fltCamY = clampf(_fltCamY, global_position.y - 2.5, global_position.y + 1.5)
	var fltBack: float = lerpf(fltChaseFar, fltChaseNear, _fltCloseness) + (2.5 if bolCrashed else 0.0)
	var fltUp: float = lerpf(fltChaseHeight * 1.25, fltChaseHeight * 0.92, _fltCloseness)
	var vc3Behind: Vector3 = Vector3(sin(_fltCamHeading), 0.0, cos(_fltCamHeading))
	var vc3At: Vector3 = Vector3(global_position.x, _fltCamY, global_position.z) + vc3Behind * fltBack
	vc3At.y += fltUp - sin(fltSlope) * fltBack
	vc3At.y = maxf(vc3At.y, ground_at(vc3At) + 0.6)
	var vc3Look: Vector3 = global_position - vc3Behind * fltChaseLookAhead + Vector3.UP * (fltChaseLookHeight + sin(fltSlope) * fltChaseLookAhead)
	nodCamera.global_transform = Transform3D(Basis.looking_at(vc3Look - vc3At) * Basis(Vector3.FORWARD, _fltCamLean * fltChaseLean), vc3At)


# ---------------------------------------------------------------- helpers

static func _ease(fltRate: float, fltDelta: float) -> float:
	return 1.0 - exp(-fltRate * fltDelta)


static func _heading_of(trnAt: Transform3D) -> float:
	var vc3Way: Vector3 = -trnAt.basis.z
	return atan2(-vc3Way.x, -vc3Way.z)
