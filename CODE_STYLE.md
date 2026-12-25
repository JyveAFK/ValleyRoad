# Code style

## Variable names

Variable names are clear and **camelCase with a type prefix**:

| Type | Prefix | Example |
| --- | --- | --- |
| String | `str` | `strSectionCode` |
| int | `int` | `intSampleCount` |
| long (64-bit; C# only, GDScript ints are already 64-bit) | `lng` | `lngTicks` |
| float | `flt` | `fltTopSpeed` |
| bool | `bol` | `bolIsCommitted` |
| Vector3 | `vc3` | `vc3CarPosition` |
| Vector2 | `vc2` | `vc2RiverPoint` |
| Dictionary | `dic` | `dicParams` |
| Color | `col` | `colFogTint` |
| Transform3D, Basis | `trn` | `trnVehBasis` |
| Node (any node type, including the game's nodes) | `nod` | `nodCar`, `nodStreamer` |
| Resource (meshes, materials, noise, settings resources) | `res` | `resSettings`, `resRoadMaterial` |
| Other objects and the game's own classes (SectionData, RouteMap, Callable, Rect2, untyped values) | `obj` | `objSection`, `objGroundQuery` |
| Array of a type | element prefix + name + `Array` | `strUsefulArray`, `intNumberArray`, `objSectionsArray` |

Private members keep Godot's leading underscore: `_fltArm`.
In GDScript every whole number is 64-bit, so use `int` (`lng` is for C#).

Not renamed (owner's decision): **functions, signals, constants and enum values**,
**dictionary keys** (they are data, not variables), and the **NoiseTerrain addon**
(`addons/noise_terrain`, kept in step with the NoiseTerrain project).

Exported Inspector fields follow the rule too (`resSettings`, `nodWorldEnvironment`, `nodSun`
on the Game node). Renaming an exported field drops any value saved under the old name in a
scene or `.tres`, so re-run `tools/build_main.gd` or re-assign it in the Inspector.

## Status

Converted on 14 Nov 2026 with a one-off tool (type inference per scope, collision checks, then
parse checks, warnings check, all tests and a game run). Behaviour was checked unchanged: the
terrain test gives identical numbers before and after.

sk the owner before choosing): prefixes for Dictionary, Color, Basis /
Transform3D, nodes, resources and the game's own classes (SectionData etc.), and whether
functions, constants, signals and exported Inspector fields follow the same rule.

## Status

The first build (13 Nov 2026) was written before this rule and uses Godot's usual
snake_case. New and changed code should follow the table above; converting the existing
scripts is a separate pass (see HANDOFF.md).

## Warnings

Keep the project free of GDScript warnings. Check with:

```
godot --headless --path . --debug -s tools/warnings_check.gd
```
