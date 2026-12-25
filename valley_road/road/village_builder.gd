class_name VillageBuilder
extends RefCounted
## Main thread: gate, buildings, repair bay, fork sign, terrace collision and walls for one
## section's village. Positions are relative to the returned node (placed at the village origin).


## exits: [{"side": +1 left / -1 right, "tier", "biome", "character", "mult"}] (empty = finish).
static func build(objSection: SectionData, dicExitsArray: Array, bolIsFinish: bool) -> Node3D:
	var dicVillage: Dictionary = objSection.dicVillage
	var nodRoot := Node3D.new()
	nodRoot.name = "Village_%s" % objSection.strCode
	var vc3Origin := objSection.vc3EndPos
	nodRoot.position = vc3Origin
	var fltGateS: float = dicVillage.gate_s
	var fltL := objSection.fltLength
	var fltTdir: float = dicVillage.terrace_dir
	var fltTy: float = dicVillage.terrace_y - vc3Origin.y

	# Village straight runs along +Z, `right` is -X. lat along right -> x = -lat.
	var strGateName := "FinishGate" if bolIsFinish else "CheckpointGate"
	var nodGate := VRKit.piece(strGateName)
	nodGate.scale.x = float(dicVillage.road_half) / 4.5 # The kit gate spans a 9 m road.
	nodGate.position = _local(objSection, fltGateS, 0.0)
	nodRoot.add_child(nodGate)
	# Second checkpoint at the far end of the village: the clock starts again here.
	if not bolIsFinish:
		var nodExitGate := VRKit.piece("CheckpointGate")
		nodExitGate.name = "VillageExitGate"
		nodExitGate.scale.x = float(dicVillage.road_half) / 4.5
		nodExitGate.position = _local(objSection, float(dicVillage.exit_gate_s), 0.0)
		nodRoot.add_child(nodExitGate)

	for dicB in dicVillage.buildings:
		var strKind: String = "Kiosk" if not dicB.terrace else ["House_A", "House_B", "House_C"][dicB.kind]
		var nodHouse := VRKit.piece(strKind)
		nodHouse.scale = dicB.size
		var vc3Point: Vector3 = _local(objSection, dicB.s, dicB.lat)
		vc3Point.y = fltTy
		nodHouse.position = vc3Point
		nodHouse.rotation.y = 0.0 if dicB.lat * fltTdir > 0.0 else PI
		nodRoot.add_child(nodHouse)

	# Repair bay: a marked pad on the terrace beside the road, with the garage behind it.
	var vc3BayC := _local(objSection, dicVillage.bay_s, dicVillage.bay_lat)
	vc3BayC.y = fltTy + 0.02
	var nodPad := VRKit.box(Vector3(dicVillage.bay_size.x, 0.06, dicVillage.bay_size.y), vc3BayC, Color(0.85, 0.75, 0.15))
	nodPad.name = "RepairPad"
	nodRoot.add_child(nodPad)
	var nodShop := VRKit.piece("RepairShop")
	nodShop.position = _local(objSection, dicVillage.bay_s, dicVillage.bay_lat + fltTdir * 13.0)
	nodShop.position.y = fltTy
	nodShop.rotation.y = PI * 0.5 * fltTdir
	nodRoot.add_child(nodShop)
	var nodArea := Area3D.new()
	nodArea.name = "RepairBay"
	nodArea.position = vc3BayC + Vector3(0, 1.5, 0)
	var nodAshape := CollisionShape3D.new()
	var resAbox := BoxShape3D.new()
	resAbox.size = Vector3(dicVillage.bay_size.x, 3.0, dicVillage.bay_size.y)
	nodAshape.shape = resAbox
	nodArea.add_child(nodAshape)
	nodArea.set_meta("section", objSection.strCode)
	nodRoot.add_child(nodArea)

	# Lamp posts along the terrace side.
	var fltAlong := fltGateS + 20.0
	while fltAlong < fltL - 10.0:
		var nodLamp := VRKit.piece("LampPost")
		nodLamp.position = _local(objSection, fltAlong, fltTdir * (float(dicVillage.road_half) + 1.7))
		nodLamp.position.y = fltTy
		nodLamp.add_to_group("vr_lamps")
		nodLamp.set_meta("aim", Vector3(signf(fltTdir * (float(dicVillage.road_half) + 1.7)), 0.0, 0.0))
		nodRoot.add_child(nodLamp)
		fltAlong += 45.0

	# Terrace ground (collision) and walls round its open edges.
	var vc3Near := _local(objSection, fltGateS, 0.0)
	var vc3Far := _local(objSection, fltL, 0.0)
	var fltEdgeX := -fltTdir * (float(dicVillage.road_half) + 0.2)
	var fltOutX := -fltTdir * 90.0
	var nodBody := StaticBody3D.new()
	nodBody.name = "Terrace"
	var fltX0 := minf(fltEdgeX, fltOutX)
	var fltX1 := maxf(fltEdgeX, fltOutX)
	_box_shape(nodBody, Vector3((fltX0 + fltX1) * 0.5, fltTy - 1.0, (vc3Near.z + vc3Far.z) * 0.5), Vector3(fltX1 - fltX0, 2.0, vc3Far.z - vc3Near.z))
	_box_shape(nodBody, Vector3(fltOutX, fltTy + 2.0, (vc3Near.z + vc3Far.z) * 0.5), Vector3(1.0, 6.0, vc3Far.z - vc3Near.z)) # long side
	_box_shape(nodBody, Vector3((fltX0 + fltX1) * 0.5, fltTy + 2.0, vc3Near.z), Vector3(fltX1 - fltX0, 6.0, 1.0)) # bridge end
	if not bolIsFinish:
		_box_shape(nodBody, Vector3((fltX0 + fltX1) * 0.5, fltTy + 2.0, vc3Far.z), Vector3(fltX1 - fltX0, 6.0, 1.0)) # fork line
	else:
		_box_shape(nodBody, Vector3(0.0, fltTy + 2.0, vc3Far.z), Vector3(200.0, 6.0, 1.0)) # road ends
	nodRoot.add_child(nodBody)

	if not dicExitsArray.is_empty():
		var nodSignNode := VRKit.piece("Sign_Fork")
		nodSignNode.position = _local(objSection, fltL - 70.0, fltTdir * 7.5)
		nodSignNode.position.y = fltTy
		nodSignNode.rotation.y = PI
		nodRoot.add_child(nodSignNode)
		var strLinesArray := []
		var dicOrderedArray := dicExitsArray.duplicate()
		dicOrderedArray.sort_custom(func(dicA, dicB): return dicA.side > dicB.side) # left (+1) first
		var intEasier: int = mini(dicOrderedArray[0].tier, dicOrderedArray[1].tier) if dicOrderedArray.size() > 1 else -1
		for dicEntry in dicOrderedArray:
			var strWord := "EASIER" if dicEntry.tier == intEasier and dicOrderedArray[0].tier != dicOrderedArray[1].tier else "HARDER"
			if dicOrderedArray.size() > 1 and dicOrderedArray[0].tier == dicOrderedArray[1].tier:
				strWord = VRBiomes.TIER_NAMES[dicEntry.tier]
			var strArrowL := "<< " if dicEntry.side > 0 else ""
			var strArrowR := " >>" if dicEntry.side < 0 else ""
			strLinesArray.append("%s%s  x%.1f%s\n%s  %s  %s" % [strArrowL, strWord, dicEntry.mult, strArrowR,
				VRBiomes.TIER_NAMES[dicEntry.tier], dicEntry.biome_name, "twisty" if dicEntry.character < 0.35 else ("straight" if dicEntry.character > 0.65 else "mixed")])
		for intIndex in strLinesArray.size():
			var nodLabel := VRKit.label(strLinesArray[intIndex], Vector3(1.7 if intIndex == 0 else -1.7, 3.6, -0.12), 44)
			nodLabel.rotation = Vector3(0, PI, 0)
			nodLabel.position = nodSignNode.position + Vector3(1.7 if intIndex == 0 else -1.7, 3.6, 0.12)
			nodRoot.add_child(nodLabel)
	return nodRoot


## Position along the village straight relative to the node origin (the section end point).
static func _local(objSection: SectionData, fltAlong: float, fltLat: float) -> Vector3:
	var vc3Point: Vector3 = objSection.frame(fltAlong).pos - objSection.vc3EndPos
	return vc3Point + Vector3(-fltLat, 0.0, 0.0)


static func _box_shape(nodBody: StaticBody3D, vc3Centre: Vector3, vc3Size: Vector3) -> void:
	var nodShape := CollisionShape3D.new()
	var resB := BoxShape3D.new()
	resB.size = vc3Size
	nodShape.shape = resB
	nodShape.position = vc3Centre
	nodBody.add_child(nodShape)


## A barrier block across the gap between the two exits' inner barriers.
static func gore(vc3A: Vector3, vc3B: Vector3) -> Node3D:
	var nodRoot := Node3D.new()
	nodRoot.name = "Gore"
	var vc3Mid := (vc3A + vc3B) * 0.5
	nodRoot.position = vc3Mid
	var fltLength := maxf(vc3A.distance_to(vc3B), 0.5)
	var fltYaw := atan2(vc3B.x - vc3A.x, vc3B.z - vc3A.z)
	var nodVis := VRKit.box(Vector3(0.45, 0.85, fltLength), Vector3(0, 0.42, 0), Color(0.62, 0.6, 0.57))
	nodVis.rotation.y = fltYaw
	nodRoot.add_child(nodVis)
	var nodBody := StaticBody3D.new()
	var nodShape := CollisionShape3D.new()
	var resBoxShape := BoxShape3D.new()
	resBoxShape.size = Vector3(0.6, 4.0, fltLength)
	nodShape.shape = resBoxShape
	nodShape.position = Vector3(0, 2.0, 0)
	nodBody.rotation.y = fltYaw
	nodBody.add_child(nodShape)
	nodRoot.add_child(nodBody)
	return nodRoot
