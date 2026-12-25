class_name VRDamage
extends RefCounted
## Collision damage. damage = k_kind * mass^a * (closing - nudge_speed)^1.05, capped at 100.
## Head-on hits weigh mass more (a = 0.75) than rear and side hits (a = 0.5), so a full-speed
## head-on with a bus is game over while the same speed into its back is not.

const REAR := 0
const HEAD_ON := 1
const SIDE := 2
const KIND_NAMES := ["rear", "head-on", "side swipe"]


static func amount(resSettings: GameSettings, intKind: int, fltMass: float, fltClosing: float) -> float:
	var fltExcess := fltClosing - resSettings.fltNudgeSpeed
	if fltExcess <= 0.0:
		return 0.0
	var fltK := resSettings.fltKRear
	var fltA := 0.5
	if intKind == HEAD_ON:
		fltK = resSettings.fltKHeadOn
		fltA = 0.75
	elif intKind == SIDE:
		fltK = resSettings.fltKSide
	return minf(fltK * pow(fltMass, fltA) * pow(fltExcess, 1.05), 100.0)


static func barrier(resSettings: GameSettings, fltClosing: float) -> float:
	if not resSettings.bolBarrierDamage:
		return 0.0
	var fltExcess := fltClosing - resSettings.fltBarrierSafeSpeed
	return minf(resSettings.fltKBarrier * fltExcess * fltExcess, 100.0) if fltExcess > 0.0 else 0.0
