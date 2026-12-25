class_name VRKit
extends RefCounted
## Looks up kit pieces by name in res://valley_road/kit/valley_kit.tscn (your meshes go there),
## falling back to built-in placeholders. See KIT_README.md for names, pivots and sizes.

const KIT_PATH := "res://valley_road/kit/valley_kit.tscn"

static var _nodKit: Node = null
static var _bolLoaded := false
static var _dicMats := {}


static func piece(strPieceName: String) -> Node3D:
	if not _bolLoaded:
		_bolLoaded = true
		if ResourceLoader.exists(KIT_PATH):
			var resScene: PackedScene = load(KIT_PATH)
			if resScene != null:
				_nodKit = resScene.instantiate()
	if _nodKit != null:
		var nodNode := _nodKit.get_node_or_null(strPieceName)
		if nodNode != null and nodNode is Node3D:
			var nodCopy: Node3D = nodNode.duplicate()
			nodCopy.transform = Transform3D.IDENTITY
			return nodCopy
	return placeholder(strPieceName)


static func mat(colColour: Color, fltEmission := 0.0, bolUnshaded := false) -> StandardMaterial3D:
	var strKey := "%s|%.2f|%s" % [colColour.to_html(), fltEmission, bolUnshaded]
	if _dicMats.has(strKey):
		return _dicMats[strKey]
	var resMaterial := StandardMaterial3D.new()
	resMaterial.albedo_color = colColour
	resMaterial.roughness = 0.7
	if fltEmission > 0.0:
		resMaterial.emission_enabled = true
		resMaterial.emission = colColour
		resMaterial.emission_energy_multiplier = fltEmission
	if bolUnshaded:
		resMaterial.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_dicMats[strKey] = resMaterial
	return resMaterial


static func box(vc3Size: Vector3, vc3Pos: Vector3, colColour: Color, fltEmission := 0.0) -> MeshInstance3D:
	var nodMeshInst := MeshInstance3D.new()
	var resB := BoxMesh.new()
	resB.size = vc3Size
	nodMeshInst.mesh = resB
	nodMeshInst.position = vc3Pos
	nodMeshInst.material_override = mat(colColour, fltEmission)
	return nodMeshInst


static func label(strText: String, vc3Pos: Vector3, intPx: int, colColour := Color.WHITE) -> Label3D:
	var nodLabel := Label3D.new()
	nodLabel.text = strText
	nodLabel.position = vc3Pos
	nodLabel.pixel_size = 0.01
	nodLabel.font_size = intPx
	nodLabel.outline_size = 8
	nodLabel.modulate = colColour
	nodLabel.double_sided = false
	return nodLabel


## Vehicle bodies face -Z with the origin on the ground at the centre.
static func vehicle(vc3Size: Vector3, colColour: Color) -> Node3D:
	var nodRoot := Node3D.new()
	var fltBodyH := vc3Size.y * 0.55
	nodRoot.add_child(box(Vector3(vc3Size.x, fltBodyH, vc3Size.z), Vector3(0, 0.3 + fltBodyH * 0.5, 0), colColour))
	var fltCabinLen := vc3Size.z * (0.5 if vc3Size.z < 8.0 else 0.92)
	nodRoot.add_child(box(Vector3(vc3Size.x * 0.88, vc3Size.y - fltBodyH - 0.3, fltCabinLen), Vector3(0, 0.3 + fltBodyH + (vc3Size.y - fltBodyH - 0.3) * 0.5, vc3Size.z * 0.05), colColour.darkened(0.25)))
	for fltSx in [-1.0, 1.0]:
		nodRoot.add_child(box(Vector3(0.3, 0.18, 0.08), Vector3(fltSx * vc3Size.x * 0.33, 0.55, -vc3Size.z * 0.5 - 0.02), Color(1.0, 0.97, 0.85), 3.0))
		nodRoot.add_child(box(Vector3(0.3, 0.16, 0.08), Vector3(fltSx * vc3Size.x * 0.33, 0.6, vc3Size.z * 0.5 + 0.02), Color(0.9, 0.05, 0.03), 2.0))
		for fltSz in [-1.0, 1.0]:
			var nodWheel := MeshInstance3D.new()
			var resCyl := CylinderMesh.new()
			resCyl.top_radius = 0.34
			resCyl.bottom_radius = 0.34
			resCyl.height = 0.25
			nodWheel.mesh = resCyl
			nodWheel.rotation = Vector3(0, 0, PI * 0.5)
			nodWheel.position = Vector3(fltSx * vc3Size.x * 0.5, 0.34, fltSz * vc3Size.z * 0.33)
			nodWheel.material_override = mat(Color(0.05, 0.05, 0.05))
			nodWheel.name = "Wheel%s%s" % ["Front" if fltSz < 0.0 else "Back", "Left" if fltSx < 0.0 else "Right"]
			nodWheel.add_child(box(Vector3(0.46, 0.27, 0.1), Vector3.ZERO, Color(0.6, 0.6, 0.62))) # Shows that it turns.
			nodRoot.add_child(nodWheel)
	return nodRoot


static func placeholder(strPieceName: String) -> Node3D:
	var nodRoot: Node3D
	match strPieceName:
		"Car":
			nodRoot = vehicle(Vector3(1.9, 1.35, 4.4), Color(0.75, 0.1, 0.08))
			var nodCockpit := Node3D.new()
			nodCockpit.name = "Cockpit"
			nodCockpit.add_child(box(Vector3(1.7, 0.25, 0.6), Vector3(0, 1.0, -0.65), Color(0.08, 0.08, 0.09)))
			nodCockpit.add_child(box(Vector3(0.08, 0.7, 0.08), Vector3(-0.78, 1.3, -0.85), Color(0.1, 0.1, 0.1)))
			nodCockpit.add_child(box(Vector3(0.08, 0.7, 0.08), Vector3(0.78, 1.3, -0.85), Color(0.1, 0.1, 0.1)))
			nodCockpit.visible = false
			nodRoot.add_child(nodCockpit)
			for objSideArray in [["HeadlightL", -0.62], ["HeadlightR", 0.62]]:
				var nodMarker := Marker3D.new()
				nodMarker.name = objSideArray[0]
				nodMarker.position = Vector3(objSideArray[1], 0.6, -2.25)
				nodRoot.add_child(nodMarker)
		"Vehicle_SmallFast":
			nodRoot = vehicle(Vector3(1.8, 1.4, 4.0), Color(0.95, 0.78, 0.1))
		"Vehicle_Medium":
			nodRoot = vehicle(Vector3(1.9, 1.6, 4.6), Color(0.15, 0.35, 0.8))
		"Vehicle_Bus":
			nodRoot = vehicle(Vector3(2.5, 3.2, 12.0), Color(0.92, 0.92, 0.88))
		"Pier":
			nodRoot = Node3D.new()
			var nodMeshInst := MeshInstance3D.new()
			nodMeshInst.mesh = pier_mesh()
			nodRoot.add_child(nodMeshInst)
		"CheckpointGate", "FinishGate":
			nodRoot = Node3D.new()
			var colItem := Color(0.1, 0.55, 0.95) if strPieceName == "CheckpointGate" else Color(0.95, 0.95, 0.95)
			for fltSx in [-1.0, 1.0]:
				nodRoot.add_child(box(Vector3(0.5, 6.0, 0.5), Vector3(fltSx * 5.6, 3.0, 0), colItem))
			nodRoot.add_child(box(Vector3(11.7, 1.2, 0.5), Vector3(0, 6.2, 0), colItem.darkened(0.3)))
			var strTxt := "CHECKPOINT" if strPieceName == "CheckpointGate" else "FINISH"
			var nodLabel := label(strTxt, Vector3(0, 6.2, -0.3), 160)
			nodLabel.rotation = Vector3(0, PI, 0)
			nodRoot.add_child(nodLabel)
		"House_A", "House_B", "House_C":
			nodRoot = Node3D.new()
			var dicCols := {"House_A": Color(0.85, 0.82, 0.74), "House_B": Color(0.78, 0.62, 0.5), "House_C": Color(0.7, 0.74, 0.78)}
			nodRoot.add_child(box(Vector3(1, 1, 1), Vector3(0, 0.5, 0), dicCols[strPieceName]))
			var nodRoof := MeshInstance3D.new()
			var resPrism := PrismMesh.new()
			resPrism.size = Vector3(1.1, 0.45, 1.1)
			nodRoof.mesh = resPrism
			nodRoof.position = Vector3(0, 1.22, 0)
			nodRoof.material_override = mat(Color(0.45, 0.18, 0.12))
			nodRoot.add_child(nodRoof)
		"Kiosk":
			nodRoot = Node3D.new()
			nodRoot.add_child(box(Vector3(1, 1, 1), Vector3(0, 0.5, 0), Color(0.9, 0.85, 0.5)))
		"RepairShop":
			nodRoot = Node3D.new()
			nodRoot.add_child(box(Vector3(10.0, 5.0, 8.0), Vector3(0, 2.5, 0), Color(0.6, 0.62, 0.66)))
			nodRoot.add_child(box(Vector3(6.0, 4.0, 0.2), Vector3(0, 2.0, -4.05), Color(0.2, 0.2, 0.22)))
			var nodLabel := label("REPAIR", Vector3(0, 5.8, -4.1), 140, Color(1.0, 0.85, 0.2))
			nodLabel.rotation = Vector3(0, PI, 0)
			nodRoot.add_child(nodLabel)
		"Sign_Fork":
			nodRoot = Node3D.new()
			for fltSx in [-1.0, 1.0]:
				nodRoot.add_child(box(Vector3(0.2, 4.0, 0.2), Vector3(fltSx * 3.0, 2.0, 0), Color(0.5, 0.5, 0.5)))
			nodRoot.add_child(box(Vector3(7.0, 2.4, 0.15), Vector3(0, 3.6, 0), Color(0.05, 0.3, 0.12)))
		"Sign_Bend":
			nodRoot = Node3D.new()
			nodRoot.add_child(box(Vector3(0.1, 2.0, 0.1), Vector3(0, 1.0, 0), Color(0.6, 0.6, 0.6)))
			nodRoot.add_child(box(Vector3(0.9, 0.9, 0.05), Vector3(0, 2.2, 0), Color(1.0, 0.8, 0.1)))
		"Sign_PassingLane":
			nodRoot = Node3D.new()
			nodRoot.add_child(box(Vector3(0.12, 2.2, 0.12), Vector3(0, 1.1, 0), Color(0.6, 0.6, 0.6)))
			nodRoot.add_child(box(Vector3(2.4, 1.2, 0.05), Vector3(0, 2.6, 0), Color(0.1, 0.3, 0.8)))
		"LampPost":
			nodRoot = Node3D.new()
			nodRoot.add_child(box(Vector3(0.15, 6.0, 0.15), Vector3(0, 3.0, 0), Color(0.3, 0.3, 0.32)))
			nodRoot.add_child(box(Vector3(0.5, 0.2, 0.5), Vector3(0, 6.0, 0), Color(1.0, 0.9, 0.7), 4.0))
		_:
			nodRoot = Node3D.new()
			nodRoot.add_child(box(Vector3(1, 1, 1), Vector3(0, 0.5, 0), Color(1, 0, 1)))
	nodRoot.name = strPieceName
	return nodRoot


## Unit pier: 1 m tall, origin at the top, hanging down (scaled in Y per pier).
static func pier_mesh() -> Mesh:
	var resB := BoxMesh.new()
	resB.size = Vector3(1, 1, 1)
	var objTool := SurfaceTool.new()
	objTool.append_from(resB, 0, Transform3D(Basis(), Vector3(0, -0.5, 0)))
	var resMaterialArray := objTool.commit()
	resMaterialArray.surface_set_material(0, mat(Color(0.6, 0.59, 0.56)))
	return resMaterialArray


## The Mesh to use for piers (kit "Pier" node's first MeshInstance3D, else the placeholder).
static func pier() -> Mesh:
	var nodPiece := piece("Pier")
	for nodChild in nodPiece.get_children():
		if nodChild is MeshInstance3D:
			return nodChild.mesh
	return pier_mesh()
