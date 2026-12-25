extends SceneTree
## Writes valley_road/kit/valley_kit.tscn with every placeholder piece, so you can see the names
## and replace them with your own meshes (keep the node names). Pieces missing from the kit
## fall back to built-in placeholders. Run: godot --headless --path . -s tools/build_kit.gd

const PIECES := ["Car", "Vehicle_SmallFast", "Vehicle_Medium", "Vehicle_Bus", "Pier", "CheckpointGate", "FinishGate",
	"House_A", "House_B", "House_C", "Kiosk", "RepairShop", "Sign_Fork", "Sign_Bend", "Sign_PassingLane", "LampPost"]

func _init() -> void:
	var nodSceneRoot := Node3D.new()
	nodSceneRoot.name = "ValleyKit"
	var fltX := 0.0
	for intIndex in PIECES.size():
		print("[build_kit] piece %d/%d: %s" % [intIndex + 1, PIECES.size(), PIECES[intIndex]])
		var nodPiece := VRKit.placeholder(PIECES[intIndex])
		nodSceneRoot.add_child(nodPiece)
		nodPiece.position = Vector3(fltX, 0, 0)
		fltX += 16.0
		_own(nodPiece, nodSceneRoot)
	var resPacked := PackedScene.new()
	resPacked.pack(nodSceneRoot)
	print("[build_kit] saved (error code %d)" % ResourceSaver.save(resPacked, VRKit.KIT_PATH))
	quit()

func _own(nodNode: Node, nodOwnerNode: Node) -> void:
	nodNode.owner = nodOwnerNode
	for nodChild in nodNode.get_children():
		_own(nodChild, nodOwnerNode)
