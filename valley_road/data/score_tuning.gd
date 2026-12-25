class_name ScoreTuning
extends Resource
## Points for passes and risk bonuses. Every value is multiplied by the tier multiplier and combo.

@export var intPassSmall: int = 150
@export var intPassMedium: int = 100
@export var intPassBus: int = 60
@export var fltTierMultiplierArray: PackedFloat32Array = PackedFloat32Array([1.0, 1.5, 2.0])
@export var fltComboWindow: float = 6.0
@export var fltComboStep: float = 0.1
@export var fltComboMax: float = 2.0

@export_group("Near miss")
@export var intNearMissPoints: int = 200
@export var fltNearMissGap: float = 1.5
@export var fltNearMissMinClosing: float = 40.0

@export_group("Threading")
@export var intThreadingPoints: int = 600
@export var fltThreadingWindow: float = 2.0

@export_group("Other bonuses")
@export var fltCentreLaneFactor: float = 1.5
@export var fltBlindFactor: float = 0.5
@export var intTrainPoints: int = 100
## Points per second of time left, paid at each checkpoint.
@export var intTimeLeftPoints: int = 10
