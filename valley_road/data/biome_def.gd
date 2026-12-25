class_name BiomeDef
extends Resource
## How one biome looks and drives. The terrain shader gets the colours as uniform arrays.

enum Profile { SMOOTH, STRATA, DOMES, COLUMNS }

@export var strName: String = "Green valley"
@export var colRockColorA: Color = Color(0.45, 0.44, 0.42)
@export var colRockColorB: Color = Color(0.62, 0.61, 0.58)
@export var colGroundColor: Color = Color(0.25, 0.42, 0.14)
@export var colWaterColor: Color = Color(0.28, 0.62, 0.52)
@export var colFogTint: Color = Color(0.75, 0.82, 0.85)
## Wall steepness range in degrees; cliffiness 0..1 picks inside it.
@export var fltCliffAngleMin: float = 30.0
@export var fltCliffAngleMax: float = 75.0
## Steepest slope (as 1 - normal.y) that still holds grass/snow/sand.
@export var fltCoverSlope: float = 0.45
@export var intProfile: Profile = Profile.SMOOTH
## Metres between terraces for STRATA / COLUMNS.
@export var fltTerraceStep: float = 0.0
## Snow line above the river in metres (very high = none).
@export var fltSnowAboveWater: float = 5000.0
@export var fltTreeDensity: float = 1.0
@export_range(0.0, 1.0) var fltMoisture: float = 0.75
@export var fltGrip: float = 1.0
@export var fltBraking: float = 1.0
## Multiplies traffic bend speed.
@export var fltTrafficBend: float = 1.0
@export var fltChangeChance: float = -1.0 # -1 = GameSettings.fltBiomeChangeChance
## Biomes this one can change to (and from) at a village: indices into the full biome list
## (0 green, 1 snow, 2 desert, 3 granite, 4 basalt, 5+ your added biomes). Links work both ways,
## so a new biome only needs to list its neighbours here.
@export var intNeighboursArray: Array[int] = []
## Relative chance for each neighbour above (same order; missing = 1.0).
@export var fltNeighbourWeightsArray: Array[float] = []
## In GameSettings.resBiomesArray: -1 = add this as a new biome after the built-in ones;
## 0..4 = replace that built-in biome.
@export var intReplaces: int = -1
