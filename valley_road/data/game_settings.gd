class_name GameSettings
extends Resource
## Every game option and tuning value. Edit it in the Inspector (assigned on the Game node in
## main.tscn). Player-facing option screens can read and write the same fields later.

enum Mode { TIMED, FREE_DRIVE }
enum RepairMode { TIME_COST, FREE_FULL, PARTIAL }
enum Vehicle { CAR, MOTORBIKE }

@export_group("Run")
## Drive on the left (UK, Japan...) instead of the right. Traffic, your starting lane, overtaking
## and warning signs all follow it.
@export var bolDriveOnLeft: bool = false
@export var intMode: Mode = Mode.TIMED
## 0 = endless. N = a finish line at the Nth village.
@export var intMaxSections: int = 0
## 0 = pick a random seed each run.
@export var intWorldSeed: int = 48213
## Optional section code (SEED-K-PATH) to start from. Empty = start at section 0.
@export var strStartCode: String = ""
@export var bolDebugOverlay: bool = true

@export_group("Vehicle")
## The vehicle the menu starts on.
@export var intVehicle: Vehicle = Vehicle.CAR
## Car boost: top speed and acceleration are multiplied by these while the boost key is held.
## A top speed factor of 1 turns boost off.
@export var fltBoostSpeed: float = 1.2
@export var fltBoostAccel: float = 1.8
## Seconds a full boost meter lasts, and seconds to refill it from empty.
@export var fltBoostSeconds: float = 4.0
@export var fltBoostRefill: float = 25.0
## Share of the meter given back by each clean pass, near miss or threading.
@export var fltBoostPerBonus: float = 0.15
@export var fltBikeTopSpeed: float = 78.0
## Damage from traffic is multiplied by this on the motorbike.
@export var fltBikeDamageScale: float = 1.5
## Hitting a barrier faster than this, straight on, throws the rider off (m/s).
@export var fltBikeWallCrashSpeed: float = 9.0
## Your own bike and rider models (empty = placeholders). See valley_road/kit/KIT_README.md.
@export var resBikeScene: PackedScene
@export var resRiderScene: PackedScene

@export_group("Damage")
@export var bolBarrierDamage: bool = false
@export var fltBarrierSafeSpeed: float = 6.0
@export var fltKBarrier: float = 0.08
@export var fltNudgeSpeed: float = 3.0
@export var fltKRear: float = 0.88
@export var fltKSide: float = 0.94
@export var fltKHeadOn: float = 0.67
@export var intRepairMode: RepairMode = RepairMode.TIME_COST
## Damage points per second while stopped in a repair bay (TIME_COST).
@export var fltRepairRate: float = 20.0
## Instant repair amount for PARTIAL.
@export var fltRepairAmount: float = 50.0

@export_group("Difficulty")
## Difficulty level of the first stage. Each stage changes it by the route taken into it:
## HARD +3 or +4, NORMAL +1, EASY -1 (never below 0 or above intMaxDifficulty).
@export var intStartDifficulty: int = 0
@export var intMaxDifficulty: int = 20
## How much the top difficulty level changes things (traffic, twist, fast cars, time).
@export var fltDifficultyEffect: float = 1.0

@export_group("Route")
@export var fltSectionLength: float = 5000.0
@export var fltTopSpeed: float = 64.0
## Top speed the stage timer assumes (m/s). Kept apart from fltTopSpeed so a faster car makes
## the clock easier rather than tighter.
@export var fltReferenceTopSpeed: float = 42.0
## Road height above the river for the whole game (sections may narrow it).
@export var fltRoadHeightMin: float = 4.0
@export var fltRoadHeightMax: float = 420.0
@export var fltMaxGrade: float = 0.12
## Twisty sections are more likely to climb and dip as well (0 = no link, 1 = strong).
@export var fltTwistyHillChance: float = 0.6
@export var fltMaxPierHeight: float = 30.0
@export var fltPassingLaneChance: float = 0.6
## Road width: lane width = 3.5 m x this x the tier's scale (x the first-section scale on stage 1).
## Shoulders scale with it too. 1.25 = 4.4 m lanes.
@export var fltRoadWidthScale: float = 1.25
## Extra width scale per tier: EASY, NORMAL, HARD.
@export var fltTierWidthScaleArray: Array[float] = [1.0, 1.0, 1.0]
## Extra width scale for the first stage only.
@export var fltFirstSectionWidthScale: float = 1.1
@export var resSectionOverridesArray: Array[SectionOverride] = []

@export_group("Biomes")
## Chance per village that the next section changes biome (each exit rolls separately).
@export_range(0.0, 1.0) var fltBiomeChangeChance: float = 0.3
## Your biomes. Each one is added after the five built-in biomes (green, snow, desert, granite,
## basalt), or replaces one of them if its intReplaces is 0..4. Up to 8 biomes in total. List a new
## biome's neighbours (intNeighboursArray) so the route can change into it at a village.
@export var resBiomesArray: Array[BiomeDef] = []

@export_group("Traffic")
@export var fltTrafficDensityScale: float = 1.0
@export var intMaxActiveVehicles: int = 40
@export var intMaxActiveVehiclesLight: int = 16

@export_group("Street lamps")
## Lamps lit at night (real lights, nearest the car). LIGHT profile uses the second value.
@export var intLampLights: int = 8
@export var intLampLightsLight: int = 3
@export var fltLampEnergy: float = 4.0
@export var fltLampRange: float = 28.0

@export_group("Time of day")
## Hours each neighbouring section may differ by.
@export var fltMaxTodStep: float = 4.0
## Optional: advance the clock continuously instead of per section (hours per real minute, 0 = off).
@export var fltContinuousClock: float = 0.0

@export_group("Score")
@export var resScoreTuning: ScoreTuning
