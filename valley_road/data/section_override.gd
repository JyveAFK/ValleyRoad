class_name SectionOverride
extends Resource
## Pins values for one section index (any route, or one route when path is set).
## Fields left at their "unset" value (-1 / empty) keep the generated value.

## Section index (0 = first section).
@export var intSectionIndex: int = 0
## Route choices as a string of L/R ("LRR"), or empty for every route to section k.
@export var strPath: String = ""
@export var fltRoadHeightMin: float = -1.0
@export var fltRoadHeightMax: float = -1.0
## 0..1 how often the road climbs (-1 = generated).
@export var fltRaisedAmount: float = -1.0
## 0 = twisty, 1 = straight (-1 = generated).
@export var fltCharacter: float = -1.0
## Biome index 0 green, 1 snow, 2 desert, 3 granite, 4 basalt (-1 = generated).
@export var intBiome: int = -1
## 0 easy, 1 normal, 2 hard (-1 = generated).
@export var intTier: int = -1
## Hours 0..24 (-1 = generated).
@export var fltTimeOfDay: float = -1.0
