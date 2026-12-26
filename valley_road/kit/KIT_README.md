# Valley Road kit

`valley_kit.tscn` holds every placeholder piece the game builds with. The game looks pieces up
**by node name** and duplicates them. To use your own meshes, replace the children of a piece
(keep the piece's node name and its pivot convention). Any piece missing from the scene falls
back to the built-in placeholder in `vr_kit.gd`.

Regenerate the placeholder scene with:

```
godot --headless --path . -s tools/build_kit.gd
```

(This overwrites `valley_kit.tscn`, so keep your edited copy somewhere else first.)

| Node | Pivot and axes | Size of the placeholder | Notes |
| --- | --- | --- | --- |
| `Car` | Ground centre, front faces **-Z** | 1.9 x 1.35 x 4.4 m | Child `Cockpit` (shown only in 1st person). Children `HeadlightL`, `HeadlightR` (Marker3D) place the night headlights. Every node with "wheel" in its name (not "steering") rolls, and the front ones steer. |
| `Vehicle_SmallFast` | Ground centre, front -Z | 1.8 x 1.4 x 4.0 m | Collision box comes from the vehicle type, not the mesh. |
| `Vehicle_Medium` | Ground centre, front -Z | 1.9 x 1.6 x 4.6 m | |
| `Vehicle_Bus` | Ground centre, front -Z | 2.5 x 3.2 x 12 m | |
| `Pier` | **Top centre**, hanging down -Y, 1 m tall | 1 x 1 x 1 m | First MeshInstance3D's mesh is used in a MultiMesh, scaled in Y to each pier's height and to 1.8 m (3 m on bridges) wide. |
| `CheckpointGate`, `FinishGate` | Road centre on the deck, spans 9 m road | posts at x = +/-5.6 | Text faces the approaching driver (-Z side). |
| `House_A`, `House_B`, `House_C`, `Kiosk` | Ground centre, front -Z | **unit cube** | Scaled per lot to 6-12 x 4-9 x 6-14 m (kiosk 3 m). Make yours 1 x 1 x 1 (roof may stick up). |
| `RepairShop` | Ground centre, door faces -Z | 10 x 5 x 8 m | Rotated to face the repair bay. |
| `Sign_Fork` | Ground centre, face -Z | board at 3.6 m | The exit texts are Label3D nodes added by the game. |
| `Sign_Bend`, `Sign_PassingLane` | Ground at the post | | Placed before tight bends and three-lane stretches. |
| `LampPost` | Ground at the pole | 6 m | Emissive head; in the group `vr_lamps`. |

Not in the kit yet: road deck and barriers (built procedurally; a `RoadProfile` piece is a
planned extension), and `CliffDecor_*` overhang meshes (planned).

## Motorbike

Not in the kit scene: set `resBikeScene` and `resRiderScene` in GameSettings (empty = placeholders). Both face -Z
with the origin on the ground half way between the wheels. In the bike, nodes named `FrontWheel`, `BackWheel` and
`Bars` move if they are there. See `valley_road/car/motorbike/motorbike_model.gd`.
