class_name WorldStreamer
extends Node3D
## Owns the loaded sections, the RouteField the terrain reads, road chunks and villages.
## Plan section 7. All scene content lives under world_root, which moves with NoiseTerrain's
## floating origin, so everything is placed in true world coordinates.

signal entered_section(sec: SectionData)
signal committed(sec: SectionData)
signal section_ready(sec: SectionData)

const GEN_AHEAD := 1600.0
const GEN_AHEAD_LIGHT := 1100.0
const KEEP_BEHIND := 400.0
const COMMIT_S := 150.0
const FOCUS_AHEAD := 1200.0
## Terrain detail caps by distance from the valleys (river and road of every loaded section):
## full detail within NEAR_VALLEY, medium (detail level 2, 21 m grid) within MID_VALLEY,
## coarsest (level 0, 85 m grid) beyond. Valley walls hide the rest from the road.
const NEAR_VALLEY := 400.0
const MID_VALLEY := 1200.0
const MID_LEVEL := 2
const FAR_LEVEL := 0
const BIN_FINE := 256.0
const BIN_COARSE := 1024.0

var resSettings: GameSettings
var objMap: RouteMap
var nodTerrain: NoiseTerrain
var objModifier: ValleyModifier
var nodProgress: GenerationProgress
var bolLightProfile := false
var bolUseThreads := true
var nodWorldRoot: Node3D

var dicSections := {} # code -> SectionData
var dicParentOf := {} # code -> parent code
var dicChildrenOf := {} # code -> Array of child codes (left, right)
var dicInnerFree := {} # child code -> s where its inner barrier starts
var objCurrent: SectionData
var objCommittedSec: SectionData
var fltPlayerS := 0.0
var fltPlayerLat := 0.0
var objField: RouteField

var _dicChunks := {} # "code:i" -> Node3D
var _dicVillages := {} # code -> Node3D
var _dicGores := {} # parent code -> Node3D
var _dicJobs := {} # key -> task id (-1 when built on the main thread)
var _objResultsArray: Array = []
var _objMutex := Mutex.new()
var _objQueueArray: Array = []
var _intFieldVersion := 0
var _vc2FocusArray := PackedVector2Array()
var _fltPlanTimer := 0.0
var _resRoadMat: ShaderMaterial
var _resConcreteMat: StandardMaterial3D
var _resPierMesh: Mesh
var _bolClosing := false
var _dicSectionsGenerating := {}
var _dicSigns := {}
var _dicCorridorFine := {} # Vector2i bins (256 m) holding river/road points
var _dicCorridorCoarse := {} # Vector2i bins (1024 m) # code -> Array of [s, kind]


func setup(resGs: GameSettings, objRouteMap: RouteMap, nodT: NoiseTerrain, objMod: ValleyModifier, nodProg: GenerationProgress, bolLight: bool) -> void:
	resSettings = resGs
	objMap = objRouteMap
	nodTerrain = nodT
	objModifier = objMod
	nodProgress = nodProg
	bolLightProfile = bolLight
	bolUseThreads = not (OS.has_feature("nothreads") or (OS.has_feature("web") and not OS.has_feature("threads")))
	nodWorldRoot = Node3D.new()
	nodWorldRoot.name = "WorldRoot"
	add_child(nodWorldRoot)
	_resRoadMat = ShaderMaterial.new()
	_resRoadMat.shader = load("res://valley_road/road/road.gdshader")
	_resConcreteMat = VRKit.mat(Color(0.62, 0.61, 0.58))
	_resConcreteMat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_resPierMesh = VRKit.pier()
	nodTerrain.detail_focus = _detail_focus
	nodTerrain.detail_limit = _detail_limit
	nodTerrain.origin_shifted.connect(_on_origin_shifted)


func road_material() -> ShaderMaterial:
	return _resRoadMat


func _exit_tree() -> void:
	_bolClosing = true
	for strKey in _dicJobs:
		if _dicJobs[strKey] >= 0:
			WorkerThreadPool.wait_for_task_completion(_dicJobs[strKey])
	_dicJobs.clear()


func origin() -> Vector3:
	var vc2Offset := nodTerrain.get_origin()
	return Vector3(vc2Offset.x, 0.0, vc2Offset.y)


func to_scene(vc3World: Vector3) -> Vector3:
	return vc3World - origin()


func to_world(vc3Scene: Vector3) -> Vector3:
	return vc3Scene + origin()


func _on_origin_shifted(vc3Offset: Vector3) -> void:
	nodWorldRoot.position -= vc3Offset


# ------------------------------------------------------------------ sections

## Generates section k on a path synchronously (startup), placing it after its ancestors.
func load_start(intSectionIndex: int, intBits: int) -> SectionData:
	var vc3Start := Vector3.ZERO
	var fltOff := 0.0
	var objPrev: SectionData = null
	for intIndex in intSectionIndex + 1:
		var dicParams := objMap.params(intIndex, intBits)
		nodProgress.stage("Placing section %d of %d (%s)" % [intIndex + 1, intSectionIndex + 1, dicParams.code], intIndex, intSectionIndex + 1)
		var objSection := SectionGenerator.generate(objMap, dicParams, vc3Start, fltOff)
		nodProgress.log_line("[gen] %s  route %d samples, %d attempt(s), %.0f ms" % [objSection.strCode, objSection.intSampleCount, objSection.intAttempts, objSection.fltGenMs])
		if intIndex >= intSectionIndex - 1:
			_add_section(objSection, objPrev.strCode if objPrev != null and intIndex == intSectionIndex else "")
		vc3Start = Vector3(objSection.vc3EndPos.x, 0.0, objSection.vc3EndPos.z)
		fltOff = objSection.fltRiverEndOffset
		objPrev = objSection
	objCurrent = dicSections[objMap.params(intSectionIndex, intBits).code]
	objCommittedSec = objCurrent
	_ensure_children(objCurrent, true)
	_rebuild_field()
	return objCurrent


func _ensure_children(objSection: SectionData, bolSync := false) -> void:
	if resSettings.intMaxSections > 0 and objSection.intSectionIndex >= resSettings.intMaxSections - 1:
		return
	if dicChildrenOf.has(objSection.strCode) and dicChildrenOf[objSection.strCode].size() == 2:
		return
	dicChildrenOf[objSection.strCode] = []
	for intChoice in 2:
		var intBits := objSection.intPathBits | (intChoice << objSection.intSectionIndex)
		var dicParams := objMap.params(objSection.intSectionIndex + 1, intBits)
		dicChildrenOf[objSection.strCode].append(dicParams.code)
		if dicSections.has(dicParams.code) or _dicSectionsGenerating.has(dicParams.code):
			continue
		var vc3Start := Vector3(objSection.vc3EndPos.x, 0.0, objSection.vc3EndPos.z)
		if bolSync or not bolUseThreads:
			var objChild := SectionGenerator.generate(objMap, dicParams, vc3Start, objSection.fltRiverEndOffset)
			nodProgress.log_line("[gen] %s  route %d samples, %d attempt(s), %.0f ms (main thread)" % [objChild.strCode, objChild.intSampleCount, objChild.intAttempts, objChild.fltGenMs])
			_add_section(objChild, objSection.strCode)
		else:
			_dicSectionsGenerating[dicParams.code] = true
			var strJob: String = "sec:" + dicParams.code
			_dicJobs[strJob] = WorkerThreadPool.add_task(_gen_job.bind(strJob, dicParams, vc3Start, objSection.fltRiverEndOffset, objSection.strCode), false, "ValleyRoad section")
			nodProgress.log_line("[gen] %s  queued on a worker thread" % dicParams.code)


func _gen_job(strJob: String, dicParams: Dictionary, vc3Start: Vector3, fltOff: float, strParentCode: String) -> void:
	if _bolClosing:
		return
	var objSection := SectionGenerator.generate(objMap, dicParams, vc3Start, fltOff)
	_objMutex.lock()
	_objResultsArray.append({"kind": "section", "job": strJob, "sec": objSection, "parent": strParentCode})
	_objMutex.unlock()


func _add_section(objSection: SectionData, strParentCode: String) -> void:
	dicSections[objSection.strCode] = objSection
	_dicSectionsGenerating.erase(objSection.strCode)
	if strParentCode != "":
		dicParentOf[objSection.strCode] = strParentCode
	# Village with the fork sign (exit info comes from the route map, no generation needed).
	var objExitsArray: Array = []
	var bolIsFinish := resSettings.intMaxSections > 0 and objSection.intSectionIndex >= resSettings.intMaxSections - 1
	if not bolIsFinish:
		for intChoice in 2:
			var dicChildParams := objMap.params(objSection.intSectionIndex + 1, objSection.intPathBits | (intChoice << objSection.intSectionIndex))
			objExitsArray.append({"side": 1 if intChoice == 0 else -1, "tier": dicChildParams.tier, "biome": dicChildParams.biome, "biome_name": VRBiomes.name_of(objMap.biomes(), dicChildParams.biome), "character": dicChildParams.character,
				"mult": resSettings.resScoreTuning.fltTierMultiplierArray[dicChildParams.tier] if resSettings.resScoreTuning != null else 1.0})
	var nodVillage := VillageBuilder.build(objSection, objExitsArray, bolIsFinish)
	nodWorldRoot.add_child(nodVillage)
	_dicVillages[objSection.strCode] = nodVillage
	# Both exits ready: where their inner barriers can start, and the gore between them.
	if strParentCode != "" and dicChildrenOf.has(strParentCode):
		var objKidsArray: Array = dicChildrenOf[strParentCode]
		if objKidsArray.size() == 2 and dicSections.has(objKidsArray[0]) and dicSections.has(objKidsArray[1]):
			_join_exits(dicSections[objKidsArray[0]], dicSections[objKidsArray[1]], strParentCode)
	nodProgress.log_line("[gen] %s added: tier %s, level %d, %s, %s, ref time %.0f s, %d vehicles planned" % [
		objSection.strCode, VRBiomes.TIER_NAMES[objSection.intTier], objSection.intLevel, VRBiomes.name_of(objMap.biomes(), objSection.intBiome),
		"twisty" if objSection.dicParams.character < 0.35 else ("straight" if objSection.dicParams.character > 0.65 else "mixed"),
		objSection.fltReferenceTime, objSection.dicTrafficArray.size()])
	section_ready.emit(objSection)


func _join_exits(objA: SectionData, objB: SectionData, strParentCode: String) -> void:
	var fltFreeS := 400.0
	for intIndex in range(0, mini(objA.intSampleCount, 120)):
		var vc2D := Vector2(objA.vc3PosArray[intIndex].x - objB.vc3PosArray[intIndex].x, objA.vc3PosArray[intIndex].z - objB.vc3PosArray[intIndex].z).length()
		if vc2D > objA.fltHalfWidthArray[intIndex] + objB.fltHalfWidthArray[intIndex] - 0.3: # decks just stop overlapping (no gap before the gore)
			fltFreeS = objA.s_of(intIndex)
			break
	dicInnerFree[objA.strCode] = fltFreeS
	dicInnerFree[objB.strCode] = fltFreeS
	# Gore barrier between the two inner barrier starts.
	var dicFrameA := objA.frame(fltFreeS)
	var dicFrameB := objB.frame(fltFreeS)
	var vc3PointA: Vector3 = dicFrameA.pos + dicFrameA.right * dicFrameA.half_width * float(inner_side(objA))
	var vc3PointB: Vector3 = dicFrameB.pos + dicFrameB.right * dicFrameB.half_width * float(inner_side(objB))
	var nodGround := VillageBuilder.gore(vc3PointA, vc3PointB)
	nodWorldRoot.add_child(nodGround)
	_dicGores[strParentCode] = nodGround


## The side (+1 right, -1 left) of an exit road that faces its sibling.
func inner_side(objSection: SectionData) -> int:
	if objSection.intExitSide == 0:
		return 0
	return 1 if objSection.intExitSide > 0 else -1 # Left exit turns toward +X; its sibling is on its right.


func _drop_section(strCode: String) -> void:
	if not dicSections.has(strCode):
		return
	dicSections.erase(strCode)
	for strKey in _dicChunks.keys():
		if strKey.begins_with(strCode + ":"):
			_dicChunks[strKey].queue_free()
			_dicChunks.erase(strKey)
	if _dicVillages.has(strCode):
		_dicVillages[strCode].queue_free()
		_dicVillages.erase(strCode)
	if _dicGores.has(strCode):
		_dicGores[strCode].queue_free()
		_dicGores.erase(strCode)
	nodProgress.log_line("[gen] %s dropped" % strCode)


func _rebuild_field() -> void:
	_intFieldVersion += 1
	var objListArray: Array[SectionData] = []
	for strCode in dicSections:
		objListArray.append(dicSections[strCode])
	var intFallback := objCurrent.intBiome if objCurrent != null else 0
	objField = RouteField.new(objListArray, objMap.biomes(), intFallback, _intFieldVersion)
	objModifier.set_field(objField)
	# Corridor bins for the terrain detail cap.
	_dicCorridorFine.clear()
	_dicCorridorCoarse.clear()
	for objSection in objListArray:
		var intIndex := 0
		while intIndex < objSection.intSampleCount:
			for vc2Point in [objSection.vc2RiverArray[intIndex], Vector2(objSection.vc3PosArray[intIndex].x, objSection.vc3PosArray[intIndex].z)]:
				_dicCorridorFine[Vector2i(floori(vc2Point.x / BIN_FINE), floori(vc2Point.y / BIN_FINE))] = true
				_dicCorridorCoarse[Vector2i(floori(vc2Point.x / BIN_COARSE), floori(vc2Point.y / BIN_COARSE))] = true
			intIndex += 8
	nodProgress.log_line("[gen] route field v%d: %d sections, corridor %d bins" % [_intFieldVersion, objListArray.size(), _dicCorridorFine.size()])


# ------------------------------------------------------------------ per frame

func update_player(vc3CarScenePos: Vector3, fltDelta: float) -> void:
	_collect()
	if objCurrent == null:
		return
	var vc3Point := to_world(vc3CarScenePos)
	var vc2Proj := objCurrent.project(vc3Point, fltPlayerS)
	fltPlayerS = vc2Proj.x
	fltPlayerLat = vc2Proj.y
	# Into an exit at the fork, or back into the parent when reversing.
	if fltPlayerS >= objCurrent.fltLength - 3.0 and dicChildrenOf.has(objCurrent.strCode):
		var objBest: SectionData = null
		var fltBestLat := INF
		var fltBestS := 0.0
		for strCode in dicChildrenOf[objCurrent.strCode]:
			if not dicSections.has(strCode):
				continue
			var objExitSection: SectionData = dicSections[strCode]
			var vc2ChildParams := objExitSection.project(vc3Point, 20.0)
			if vc2ChildParams.x > 2.0 and absf(vc2ChildParams.y) < fltBestLat:
				objBest = objExitSection
				fltBestLat = absf(vc2ChildParams.y)
				fltBestS = vc2ChildParams.x
		if objBest != null and fltBestLat < objBest.fltHalfWidthArray[0] + 6.0:
			objCurrent = objBest
			fltPlayerS = fltBestS
			fltPlayerLat = objBest.project(vc3Point, fltBestS).y
			entered_section.emit(objCurrent)
	elif objCurrent != objCommittedSec and dicParentOf.get(objCurrent.strCode, "") == objCommittedSec.strCode and fltPlayerS > 2.0:
		# In an exit but not committed yet: if you are actually on the other exit's road, switch.
		for strCode in dicChildrenOf.get(objCommittedSec.strCode, []):
			if strCode == objCurrent.strCode or not dicSections.has(strCode):
				continue
			var objOther: SectionData = dicSections[strCode]
			var vc2OtherProj := objOther.project(vc3Point, fltPlayerS)
			if absf(vc2OtherProj.y) + 0.5 < absf(fltPlayerLat):
				objCurrent = objOther
				fltPlayerS = vc2OtherProj.x
				fltPlayerLat = vc2OtherProj.y
				entered_section.emit(objCurrent)
				break
	if fltPlayerS <= 2.0 and dicParentOf.has(objCurrent.strCode) and dicSections.has(dicParentOf[objCurrent.strCode]):
		var objParent: SectionData = dicSections[dicParentOf[objCurrent.strCode]]
		var vc2ParentProj := objParent.project(vc3Point, objParent.fltLength - 10.0)
		if vc2ParentProj.x < objParent.fltLength - 3.0:
			objCurrent = objParent
			fltPlayerS = vc2ParentProj.x
			fltPlayerLat = vc2ParentProj.y
			entered_section.emit(objCurrent)
	# Commit to an exit.
	if objCurrent != objCommittedSec and dicParentOf.get(objCurrent.strCode, "") == objCommittedSec.strCode and fltPlayerS > COMMIT_S and absf(fltPlayerLat) < objCurrent.fltHalfWidthArray[objCurrent.index_at(fltPlayerS)] + 3.0:
		objCommittedSec = objCurrent
		nodProgress.log_line("[gen] committed to %s (%s)" % [objCurrent.strCode, VRBiomes.TIER_NAMES[objCurrent.intTier]])
		_ensure_children(objCurrent)
		committed.emit(objCurrent)
	_fltPlanTimer -= fltDelta
	if _fltPlanTimer <= 0.0:
		_fltPlanTimer = 0.2
		_plan()
	_start_jobs()


func _plan() -> void:
	# Drop what is no longer needed.
	var dicKeep := {}
	dicKeep[objCommittedSec.strCode] = true
	dicKeep[objCurrent.strCode] = true
	for strCode in dicChildrenOf.get(objCommittedSec.strCode, []):
		dicKeep[strCode] = true
	if dicParentOf.has(objCommittedSec.strCode):
		var strParent: String = dicParentOf[objCommittedSec.strCode]
		if objCurrent != objCommittedSec or fltPlayerS < 700.0:
			dicKeep[strParent] = true
		# The exit not taken stays (road and valley) until you are as far down your own exit as
		# the road is built ahead, so it never vanishes while you can still see it.
		if fltPlayerS < GEN_AHEAD + 100.0 or objCurrent != objCommittedSec:
			for strCode in dicChildrenOf.get(strParent, []):
				dicKeep[strCode] = true
	var bolChanged := false
	for strCode in dicSections.keys():
		if not dicKeep.has(strCode):
			_drop_section(strCode)
			bolChanged = true
	if bolChanged:
		_rebuild_field()
	# Road chunks wanted, nearest first.
	var fltAhead := GEN_AHEAD_LIGHT if bolLightProfile else GEN_AHEAD
	var intIndex := objCurrent.index_at(fltPlayerS)
	fltAhead = maxf(fltAhead, objCurrent.fltSightFwdArray[intIndex] + 300.0)
	var dicWant := {}
	_want_range(dicWant, objCurrent, fltPlayerS - KEEP_BEHIND, fltPlayerS + fltAhead, 0.0)
	var fltPastEnd := fltPlayerS + fltAhead - objCurrent.fltLength
	if fltPastEnd > 0.0:
		for strCode in dicChildrenOf.get(objCurrent.strCode, []):
			if dicSections.has(strCode) and dicInnerFree.has(strCode):
				_want_range(dicWant, dicSections[strCode], 0.0, fltPastEnd, objCurrent.fltLength - fltPlayerS)
	if fltPlayerS - KEEP_BEHIND < 0.0 and dicParentOf.has(objCurrent.strCode) and dicSections.has(dicParentOf[objCurrent.strCode]):
		var objParent: SectionData = dicSections[dicParentOf[objCurrent.strCode]]
		_want_range(dicWant, objParent, objParent.fltLength + fltPlayerS - KEEP_BEHIND, objParent.fltLength, fltPlayerS)
	# The other exit of the fork you came through: its road stays built out to the same distance
	# (counted back through the fork), shrinking as you drive away.
	if dicParentOf.has(objCurrent.strCode):
		for strCode in dicChildrenOf.get(dicParentOf[objCurrent.strCode], []):
			if strCode != objCurrent.strCode and dicSections.has(strCode) and dicInnerFree.has(strCode):
				var fltSiblingReach := fltAhead - fltPlayerS
				if fltSiblingReach > 0.0:
					_want_range(dicWant, dicSections[strCode], 0.0, fltSiblingReach, fltPlayerS)
	for strKey in _dicChunks.keys():
		if not dicWant.has(strKey):
			_dicChunks[strKey].queue_free()
			_dicChunks.erase(strKey)
	_objQueueArray.clear()
	for strKey in dicWant:
		if not _dicChunks.has(strKey) and not _dicJobs.has(strKey):
			_objQueueArray.append([strKey, dicWant[strKey]])
	_objQueueArray.sort_custom(func(objAArray, objBArray): return objAArray[1] > objBArray[1]) # nearest last
	# Terrain detail along the visible road.
	_vc2FocusArray = PackedVector2Array()
	var fltAlong := maxf(fltPlayerS - KEEP_BEHIND, 0.0)
	while fltAlong < minf(fltPlayerS + FOCUS_AHEAD, objCurrent.fltLength):
		var vc3FocusPoint: Vector3 = objCurrent.frame(fltAlong).pos
		_vc2FocusArray.append(Vector2(vc3FocusPoint.x, vc3FocusPoint.z))
		fltAlong += 60.0
	if fltPlayerS + FOCUS_AHEAD > objCurrent.fltLength:
		for strCode in dicChildrenOf.get(objCurrent.strCode, []):
			if dicSections.has(strCode):
				var objExitSection: SectionData = dicSections[strCode]
				var fltExitAlong := 0.0
				while fltExitAlong < fltPlayerS + FOCUS_AHEAD - objCurrent.fltLength:
					var vc3FocusPoint2: Vector3 = objExitSection.frame(fltExitAlong).pos
					_vc2FocusArray.append(Vector2(vc3FocusPoint2.x, vc3FocusPoint2.z))
					fltExitAlong += 60.0


func _want_range(dicWant: Dictionary, objSection: SectionData, fltAlong0: float, fltAlong1: float, fltBaseDist: float) -> void:
	var intC0 := maxi(int(floor(maxf(fltAlong0, 0.0) / RoadBuilder.CHUNK)), 0)
	var intC1 := int(floor(minf(fltAlong1, objSection.fltLength - 0.01) / RoadBuilder.CHUNK))
	for intChoice in range(intC0, intC1 + 1):
		var strKey := "%s:%d" % [objSection.strCode, intChoice]
		var fltMid := (float(intChoice) + 0.5) * RoadBuilder.CHUNK
		var fltDist := fltBaseDist + absf(fltMid - (fltPlayerS if objSection == objCurrent else fltMid))
		if objSection != objCurrent:
			fltDist = fltBaseDist + fltMid
		dicWant[strKey] = fltDist


func _start_jobs() -> void:
	var intLimit := 3
	var intStarted := 0
	while not _objQueueArray.is_empty() and intStarted < intLimit:
		var objItemArray: Array = _objQueueArray.pop_back()
		var strKey: String = objItemArray[0]
		var strPartsArray := strKey.split(":")
		if not dicSections.has(strPartsArray[0]):
			continue
		var objSection: SectionData = dicSections[strPartsArray[0]]
		var dicOpts := {
			"terrain": nodTerrain.settings, "ctx": objModifier.snapshot(),
			"inner_side": inner_side(objSection), "inner_free_s": dicInnerFree.get(objSection.strCode, 0.0),
			"snow": 1.0 if objSection.intBiome == VRBiomes.SNOW else 0.0,
		}
		intStarted += 1
		if bolUseThreads:
			_dicJobs[strKey] = WorkerThreadPool.add_task(_chunk_job.bind(strKey, objSection, int(strPartsArray[1]), dicOpts), false, "ValleyRoad chunk")
		else:
			_dicJobs[strKey] = -1
			_chunk_job(strKey, objSection, int(strPartsArray[1]), dicOpts)


func _chunk_job(strKey: String, objSection: SectionData, intChunk: int, dicOpts: Dictionary) -> void:
	if _bolClosing:
		return
	var dicResult := RoadBuilder.build(objSection, intChunk, dicOpts)
	dicResult.key = strKey
	dicResult.kind = "chunk"
	_objMutex.lock()
	_objResultsArray.append(dicResult)
	_objMutex.unlock()


func _collect() -> void:
	_objMutex.lock()
	var dicBatchArray := _objResultsArray.duplicate()
	_objResultsArray.clear()
	_objMutex.unlock()
	var bolAddedSections := false
	for dicResult in dicBatchArray:
		if dicResult.kind == "section":
			if _dicJobs.has(dicResult.job) and _dicJobs[dicResult.job] >= 0:
				WorkerThreadPool.wait_for_task_completion(_dicJobs[dicResult.job])
			_dicJobs.erase(dicResult.job)
			var objSection: SectionData = dicResult.sec
			nodProgress.log_line("[gen] %s  route %d samples, %d attempt(s), %.0f ms (worker)" % [objSection.strCode, objSection.intSampleCount, objSection.intAttempts, objSection.fltGenMs])
			if dicParentOf.has(objSection.strCode) or dicChildrenOf.has(dicResult.parent):
				_add_section(objSection, dicResult.parent)
				bolAddedSections = true
				nodTerrain.invalidate_region(objSection.objBounds)
		else:
			if _dicJobs.has(dicResult.key) and _dicJobs[dicResult.key] >= 0:
				WorkerThreadPool.wait_for_task_completion(_dicJobs[dicResult.key])
			_dicJobs.erase(dicResult.key)
			var strCode: String = dicResult.code
			if not dicSections.has(strCode):
				continue
			var nodNode := RoadBuilder.make_node(dicResult, _resRoadMat, _resConcreteMat, _resPierMesh)
			_add_signs(dicSections[strCode], int(dicResult.chunk), nodNode)
			nodWorldRoot.add_child(nodNode)
			_dicChunks[dicResult.key] = nodNode
	if bolAddedSections:
		_rebuild_field()


## Warning signs (before bends tighter than 90 m and before three-lane stretches) and street lamps.
func _sign_list(objSection: SectionData) -> Array:
	if _dicSigns.has(objSection.strCode):
		return _dicSigns[objSection.strCode]
	var objOutArray: Array = []
	var bolInBend := false
	for intIndex in objSection.intSampleCount:
		var bolTight := absf(objSection.fltCurvatureArray[intIndex]) > 1.0 / 90.0
		if bolTight and not bolInBend:
			var fltAlong := objSection.s_of(intIndex) - 110.0
			if fltAlong > 20.0 and (objOutArray.is_empty() or fltAlong - float(objOutArray[-1][0]) > 150.0):
				objOutArray.append([fltAlong, "Sign_Bend"])
		bolInBend = bolTight
	for objZArray in objSection.objLaneZonesArray:
		objOutArray.append([float(objZArray[0]) - 140.0, "Sign_PassingLane"])
	# Occasional street lamps: short runs of 3-6, one side of the road, seeded per section.
	var objRng := RandomNumberGenerator.new()
	objRng.seed = VRHash.combine([objSection.intSectionSeed, 41])
	var fltLampS := SectionGenerator.EXIT_LEN + objRng.randf_range(100.0, 700.0)
	var fltLampEnd := objSection.fltLength - SectionGenerator.VILLAGE_LEN - 60.0
	while fltLampS < fltLampEnd:
		var fltSide := 1.0 if objRng.randf() < 0.5 else -1.0
		var intRun := objRng.randi_range(3, 6)
		for intL in intRun:
			var fltAt := fltLampS + float(intL) * 42.0
			if fltAt < fltLampEnd:
				objOutArray.append([fltAt, "LampPost", fltSide])
		fltLampS += float(intRun) * 42.0 + objRng.randf_range(450.0, 1300.0)
	_dicSigns[objSection.strCode] = objOutArray
	return objOutArray


func _add_signs(objSection: SectionData, intChunk: int, nodNode: Node3D) -> void:
	var fltAlong0 := float(intChunk) * RoadBuilder.CHUNK
	for objEntryArray in _sign_list(objSection):
		var fltAlong: float = objEntryArray[0]
		if fltAlong < fltAlong0 or fltAlong >= fltAlong0 + RoadBuilder.CHUNK:
			continue
		var dicFrame := objSection.frame(fltAlong)
		var nodSignNode := VRKit.piece(objEntryArray[1])
		var fltSide: float = (-1.0 if resSettings.bolDriveOnLeft else 1.0) if objEntryArray.size() < 3 else float(objEntryArray[2])
		nodSignNode.position = dicFrame.pos + dicFrame.right * (dicFrame.half_width + 1.3) * fltSide - nodNode.position
		nodSignNode.rotation.y = atan2(dicFrame.tangent.x, dicFrame.tangent.z) # -Z (the sign face) toward the driver
		if objEntryArray[1] == "LampPost":
			# Local +X is the road's left, so this points back over the road.
			nodSignNode.set_meta("aim", Vector3(fltSide, 0.0, 0.0))
			nodSignNode.add_to_group("vr_lamps")
		nodNode.add_child(nodSignNode)


## Road chunks built / wanted near the player (for the loading screen).
func chunks_ready_near(fltDist: float) -> Vector2i:
	var intWant := 0
	var intHave := 0
	var intC0 := int(floor(maxf(fltPlayerS - fltDist, 0.0) / RoadBuilder.CHUNK))
	var intC1 := int(floor(minf(fltPlayerS + fltDist, objCurrent.fltLength - 0.01) / RoadBuilder.CHUNK))
	for intChoice in range(intC0, intC1 + 1):
		intWant += 1
		if _dicChunks.has("%s:%d" % [objCurrent.strCode, intChoice]):
			intHave += 1
	return Vector2i(intHave, intWant)


func chunk_count() -> int:
	return _dicChunks.size()


func pending_jobs() -> int:
	return _dicJobs.size() + _objQueueArray.size()


func village_node(strCode: String) -> Node3D:
	return _dicVillages.get(strCode)


func children(objSection: SectionData) -> Array:
	var objOutArray: Array = []
	for strCode in dicChildrenOf.get(objSection.strCode, []):
		if dicSections.has(strCode):
			objOutArray.append(dicSections[strCode])
	return objOutArray


func parent(objSection: SectionData) -> SectionData:
	var strCode: String = dicParentOf.get(objSection.strCode, "")
	return dicSections.get(strCode)


## True if any river/road point lies within fltMargin of the rect (to bin precision).
func _near_corridor(rctCell: Rect2, fltMargin: float) -> bool:
	var rctGrown := rctCell.grow(fltMargin)
	var fltBin := BIN_COARSE if rctGrown.size.x > 2000.0 else BIN_FINE
	var dicBins := _dicCorridorCoarse if fltBin == BIN_COARSE else _dicCorridorFine
	var intX0 := floori(rctGrown.position.x / fltBin)
	var intX1 := floori(rctGrown.end.x / fltBin)
	var intZ0 := floori(rctGrown.position.y / fltBin)
	var intZ1 := floori(rctGrown.end.y / fltBin)
	for intZ in range(intZ0, intZ1 + 1):
		for intX in range(intX0, intX1 + 1):
			if dicBins.has(Vector2i(intX, intZ)):
				return true
	return false


## Terrain hook: the finest detail level a cell may have, by its distance from the valleys.
func _detail_limit(fltX: float, fltZ: float, fltSize: float) -> int:
	if _dicCorridorFine.is_empty():
		return nodTerrain.max_lod
	var rctCell := Rect2(fltX, fltZ, fltSize, fltSize)
	if _near_corridor(rctCell, NEAR_VALLEY):
		return nodTerrain.max_lod
	if _near_corridor(rctCell, MID_VALLEY):
		return MID_LEVEL
	return FAR_LEVEL


## Terrain hook: keep cells along the visible road at detail level max_lod - 1 or finer.
func _detail_focus(fltX: float, fltZ: float, fltSize: float) -> int:
	if _vc2FocusArray.is_empty() or fltSize < 200.0:
		return 0
	var objResult := Rect2(fltX - 40.0, fltZ - 40.0, fltSize + 80.0, fltSize + 80.0)
	for vc2Point in _vc2FocusArray:
		if objResult.has_point(vc2Point):
			return nodTerrain.max_lod - 1
	return 0
