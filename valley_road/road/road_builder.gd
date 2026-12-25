class_name RoadBuilder
extends RefCounted
## Builds one road chunk (CHUNK metres of one section) as plain arrays. build() is pure and
## thread-safe; make_node() runs on the main thread and turns the arrays into nodes.
## Vertices are relative to the chunk's first sample, so big world coordinates never reach the GPU.

const CHUNK := 120.0
const DECK_THICK := 0.6
const PIER_SPACING := 24.0
const WALL_HEIGHT := 4.0
# Jersey barrier profile: (outward offset from the road edge, height).
const BARRIER := [Vector2(0.0, 0.0), Vector2(0.02, 0.25), Vector2(0.14, 0.82), Vector2(0.3, 0.82), Vector2(0.42, 0.25), Vector2(0.45, 0.0)]


## opts: inner_free_s (no barrier on the inner side before this s), inner_side (+1 right,
## -1 left, 0 none), terrain (NoiseTerrainSettings), ctx (modifier snapshot), snow (0..1).
static func build(objSection: SectionData, intChunk: int, dicOpts: Dictionary) -> Dictionary:
	var fltAlong0 := float(intChunk) * CHUNK
	var fltAlong1 := minf(fltAlong0 + CHUNK, objSection.fltLength)
	var intIndex0 := objSection.index_at(fltAlong0)
	var intIndex1 := objSection.index_at(fltAlong1)
	var vc3Origin := objSection.vc3PosArray[intIndex0]
	var objDeck := _Arrays.new()
	var objBarrier := _Arrays.new()
	var vc3FacesArray := PackedVector3Array() # deck top (layer 2: the car reads the road height directly)
	var vc3WallFacesArray := PackedVector3Array() # barrier walls (layer 1: the car collides with these)
	var dicVillage: Dictionary = objSection.dicVillage
	var fltGateS: float = dicVillage.get("gate_s", INF)
	var fltBridge0: float = dicVillage.get("bridge0", INF)
	var fltTerraceSide: float = dicVillage.get("terrace_dir", 0.0)
	var fltSnow: float = dicOpts.get("snow", 0.0)
	var intInnerSide: int = dicOpts.get("inner_side", 0)
	var fltInnerFree: float = dicOpts.get("inner_free_s", 0.0)
	var dicRowsArray: Array = []
	for intIndex in range(intIndex0, intIndex1 + 1):
		var fltAlong := objSection.s_of(intIndex)
		var vc3Right := objSection.vc3RightArray[intIndex]
		var vc3Up := Vector3.UP.rotated(objSection.vc3TangentArray[intIndex], objSection.fltRollArray[intIndex])
		var vc3Side := vc3Right.rotated(objSection.vc3TangentArray[intIndex], objSection.fltRollArray[intIndex])
		var vc3Centre := objSection.vc3PosArray[intIndex] - vc3Origin
		var fltHalfWidth := objSection.fltHalfWidthArray[intIndex]
		dicRowsArray.append({"s": fltAlong, "c": vc3Centre, "side": vc3Side, "up": vc3Up, "hw": fltHalfWidth, "i": intIndex, "lane": objSection.fltLaneWidthArray[intIndex]})
	for intResult in dicRowsArray.size():
		var dicRow: Dictionary = dicRowsArray[intResult]
		var colCol := Color(float(objSection.intPassingArray[dicRow.i]), objSection.fltThreeLaneArray[dicRow.i], fltSnow, 1.0 if dicRow.s > fltBridge0 else 0.0)
		var vc3LeftEdge: Vector3 = dicRow.c - dicRow.side * dicRow.hw
		var vc3RightEdge: Vector3 = dicRow.c + dicRow.side * dicRow.hw
		var vc3Down: Vector3 = -dicRow.up * DECK_THICK
		# Top (2), left side (2), right side (2), bottom (2) per row.
		objDeck.add(vc3LeftEdge, dicRow.up, Vector2(-dicRow.hw, dicRow.s), colCol, dicRow.hw, dicRow.lane)
		objDeck.add(vc3RightEdge, dicRow.up, Vector2(dicRow.hw, dicRow.s), colCol, dicRow.hw, dicRow.lane)
		objDeck.add(vc3LeftEdge, -dicRow.side, Vector2(0.0, dicRow.s), Color(0, 0, 0, 0), -1.0)
		objDeck.add(vc3LeftEdge + vc3Down, -dicRow.side, Vector2(DECK_THICK, dicRow.s), Color(0, 0, 0, 0), -1.0)
		objDeck.add(vc3RightEdge, dicRow.side, Vector2(0.0, dicRow.s), Color(0, 0, 0, 0), -1.0)
		objDeck.add(vc3RightEdge + vc3Down, dicRow.side, Vector2(DECK_THICK, dicRow.s), Color(0, 0, 0, 0), -1.0)
		objDeck.add(vc3LeftEdge + vc3Down, -dicRow.up, Vector2(-dicRow.hw, dicRow.s), Color(0, 0, 0, 0), -1.0)
		objDeck.add(vc3RightEdge + vc3Down, -dicRow.up, Vector2(dicRow.hw, dicRow.s), Color(0, 0, 0, 0), -1.0)
		if intResult > 0:
			var intA := (intResult - 1) * 8
			var intB := intResult * 8
			objDeck.quad(intA, intA + 1, intB + 1, intB) # top
			objDeck.quad(intA + 3, intA + 2, intB + 2, intB + 3) # left side
			objDeck.quad(intA + 4, intA + 5, intB + 5, intB + 4) # right side
			objDeck.quad(intA + 7, intA + 6, intB + 6, intB + 7) # bottom
			var dicPrevRow: Dictionary = dicRowsArray[intResult - 1]
			var vc3PointA: Vector3 = dicPrevRow.c - dicPrevRow.side * dicPrevRow.hw
			var vc3PointB: Vector3 = dicPrevRow.c + dicPrevRow.side * dicPrevRow.hw
			vc3FacesArray.append_array([vc3PointA, vc3PointB, vc3RightEdge, vc3PointA, vc3RightEdge, vc3LeftEdge])
	# Barriers and their (taller, invisible) collision walls.
	for intSgn in [-1, 1]:
		var dicPrev: Dictionary = {}
		var bolPrevOn := false
		for intResult in dicRowsArray.size():
			var dicRow: Dictionary = dicRowsArray[intResult]
			var fltAlong: float = dicRow.s
			var bolOn := true
			if fltAlong >= fltGateS - 2.0 and float(intSgn) == fltTerraceSide:
				bolOn = false # Village side: open to the terrace (walled at its edges instead).
			if fltAlong >= fltGateS - 2.0 and fltAlong > objSection.fltLength - 2.0:
				bolOn = false
			if intSgn == intInnerSide and fltAlong < fltInnerFree:
				bolOn = false
			if bolOn and bolPrevOn:
				_barrier_segment(objBarrier, dicPrev, dicRow, float(intSgn))
				var vc3Edge0: Vector3 = dicPrev.c + dicPrev.side * dicPrev.hw * float(intSgn) + dicPrev.side * 0.2 * float(intSgn)
				var vc3Edge1: Vector3 = dicRow.c + dicRow.side * dicRow.hw * float(intSgn) + dicRow.side * 0.2 * float(intSgn)
				var vc3Hgt := Vector3.UP * WALL_HEIGHT
				vc3WallFacesArray.append_array([vc3Edge0, vc3Edge1, vc3Edge1 + vc3Hgt, vc3Edge0, vc3Edge1 + vc3Hgt, vc3Edge0 + vc3Hgt])
			dicPrev = dicRow
			bolPrevOn = bolOn
	# Piers wherever the ground is well below the deck.
	var dicPiersArray: Array = []
	var resTerrain: NoiseTerrainSettings = dicOpts.get("terrain")
	var objCtx: Variant = dicOpts.get("ctx")
	if resTerrain != null:
		var fltAlong := ceilf(fltAlong0 / PIER_SPACING) * PIER_SPACING
		while fltAlong < fltAlong1:
			var dicFrame := objSection.frame(fltAlong)
			var vc3Point: Vector3 = dicFrame.pos
			var fltGround := resTerrain.height(vc3Point.x, vc3Point.z, 0.0, objCtx)
			var fltBottom := vc3Point.y - DECK_THICK
			if fltGround < fltBottom - 1.0:
				var fltFoot := minf(fltGround, objSection.fltWaterY) - 2.0
				var bolOnBridge := fltAlong > fltBridge0 and fltAlong < fltGateS
				dicPiersArray.append({"pos": vc3Point - vc3Origin + Vector3.UP * (-DECK_THICK), "height": fltBottom - fltFoot,
					"yaw": atan2(dicFrame.tangent.x, dicFrame.tangent.z), "wide": bolOnBridge, "hw": dicFrame.half_width})
			fltAlong += PIER_SPACING * (0.5 if fltAlong > fltBridge0 and fltAlong < fltGateS else 1.0)
	return {"origin": vc3Origin, "deck": objDeck.arrays(), "barrier": objBarrier.arrays(), "faces": vc3FacesArray, "wall_faces": vc3WallFacesArray,
		"piers": dicPiersArray, "code": objSection.strCode, "chunk": intChunk}


static func _barrier_segment(objArr: _Arrays, dicA: Dictionary, dicB: Dictionary, fltSgn: float) -> void:
	var intBase := objArr.count()
	for dicRow in [dicA, dicB]:
		var vc3Edge: Vector3 = dicRow.c + dicRow.side * dicRow.hw * fltSgn
		for vc2Pnt in BARRIER:
			var vc3Vel: Vector3 = vc3Edge + dicRow.side * vc2Pnt.x * fltSgn + Vector3.UP * vc2Pnt.y
			objArr.add(vc3Vel, (dicRow.side * fltSgn + Vector3.UP * 0.3).normalized(), Vector2(vc2Pnt.y, dicRow.s), Color(1, 1, 1, 1), -1.0)
	var intProfilePoints := BARRIER.size()
	for intIndexK in intProfilePoints - 1:
		if fltSgn > 0.0:
			objArr.quad(intBase + intIndexK, intBase + intIndexK + 1, intBase + intProfilePoints + intIndexK + 1, intBase + intProfilePoints + intIndexK)
		else:
			objArr.quad(intBase + intIndexK + 1, intBase + intIndexK, intBase + intProfilePoints + intIndexK, intBase + intProfilePoints + intIndexK + 1)


## Main thread: nodes for a built chunk.
static func make_node(dicResult: Dictionary, resRoadMat: Material, resConcreteMat: Material, resPierMesh: Mesh) -> Node3D:
	var nodRoot := Node3D.new()
	nodRoot.name = "Road_%s_%d" % [dicResult.code, dicResult.chunk]
	nodRoot.position = dicResult.origin
	var nodDeck := MeshInstance3D.new()
	nodDeck.mesh = _mesh(dicResult.deck, resRoadMat)
	nodRoot.add_child(nodDeck)
	if dicResult.barrier[Mesh.ARRAY_VERTEX].size() > 0:
		var nodBar := MeshInstance3D.new()
		nodBar.mesh = _mesh(dicResult.barrier, resConcreteMat)
		nodRoot.add_child(nodBar)
	if not dicResult.piers.is_empty():
		var resMultiMesh := MultiMesh.new()
		resMultiMesh.transform_format = MultiMesh.TRANSFORM_3D
		resMultiMesh.mesh = resPierMesh
		resMultiMesh.instance_count = dicResult.piers.size() * 1
		for intIndex in dicResult.piers.size():
			var dicParams: Dictionary = dicResult.piers[intIndex]
			var fltWidth := 3.0 if dicParams.wide else 1.8
			var trnBasis := Basis(Vector3.UP, dicParams.yaw).scaled(Vector3(fltWidth, dicParams.height, fltWidth * 0.7))
			resMultiMesh.set_instance_transform(intIndex, Transform3D(trnBasis, dicParams.pos))
		var nodMmi := MultiMeshInstance3D.new()
		nodMmi.multimesh = resMultiMesh
		nodRoot.add_child(nodMmi)
	for objPairArray in [[dicResult.faces, 2], [dicResult.wall_faces, 1]]:
		var vc3FrameArray: PackedVector3Array = objPairArray[0]
		if vc3FrameArray.is_empty():
			continue
		var nodBody := StaticBody3D.new()
		nodBody.collision_layer = objPairArray[1]
		nodBody.collision_mask = 0
		var resShape := ConcavePolygonShape3D.new()
		resShape.backface_collision = true
		resShape.set_faces(vc3FrameArray)
		var nodShape := CollisionShape3D.new()
		nodShape.shape = resShape
		nodBody.add_child(nodShape)
		nodBody.set_meta("road", true)
		nodRoot.add_child(nodBody)
	return nodRoot


static func _mesh(objArraysArray: Array, resMat: Material) -> ArrayMesh:
	var resMaterialArray := ArrayMesh.new()
	if objArraysArray[Mesh.ARRAY_VERTEX].size() > 0:
		resMaterialArray.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, objArraysArray)
		resMaterialArray.surface_set_material(0, resMat)
	return resMaterialArray


class _Arrays:
	var vc3VertexArray := PackedVector3Array()
	var vc3NormalArray := PackedVector3Array()
	var vc2UvArray := PackedVector2Array()
	var vc2Uv2Array := PackedVector2Array()
	var colColourArray := PackedColorArray()
	var intIndexArray := PackedInt32Array()

	func add(vc3Point: Vector3, vc3Nn: Vector3, vc2U: Vector2, colCol: Color, fltHalfWidth: float, fltLaneWidth := 3.5) -> void:
		vc3VertexArray.append(vc3Point)
		vc3NormalArray.append(vc3Nn)
		vc2UvArray.append(vc2U)
		vc2Uv2Array.append(Vector2(fltHalfWidth, fltLaneWidth))
		colColourArray.append(colCol)

	func quad(intA: int, intB: int, intCc: int, intD: int) -> void:
		intIndexArray.append_array([intA, intCc, intB, intA, intD, intCc])

	func count() -> int:
		return vc3VertexArray.size()

	func arrays() -> Array:
		var objArrArray := []
		objArrArray.resize(Mesh.ARRAY_MAX)
		objArrArray[Mesh.ARRAY_VERTEX] = vc3VertexArray
		objArrArray[Mesh.ARRAY_NORMAL] = vc3NormalArray
		objArrArray[Mesh.ARRAY_TEX_UV] = vc2UvArray
		objArrArray[Mesh.ARRAY_TEX_UV2] = vc2Uv2Array
		objArrArray[Mesh.ARRAY_COLOR] = colColourArray
		objArrArray[Mesh.ARRAY_INDEX] = intIndexArray
		return objArrArray
