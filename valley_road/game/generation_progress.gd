class_name GenerationProgress
extends CanvasLayer
## Progress for every generation step: console lines, a loading screen with a bar during the
## first load, and an F3 overlay afterwards (stage, task, counts and percentage).

var bolOverlayVisible := false
var bolLoading := true
var strStageText := ""
var intStageDone := 0
var intStageTotal := 1
var strLinesArray: PackedStringArray = []
var dicStats := {}

var _nodPanel: PanelContainer
var _nodTitle: Label
var _nodBar: ProgressBar
var _nodLog: Label
var _nodOverlay: Label


func _ready() -> void:
	layer = 50
	_nodPanel = PanelContainer.new()
	_nodPanel.set_anchors_preset(Control.PRESET_FULL_RECT)
	var resBackground := StyleBoxFlat.new()
	resBackground.bg_color = Color(0.04, 0.06, 0.07, 0.96)
	_nodPanel.add_theme_stylebox_override("panel", resBackground)
	add_child(_nodPanel)
	var nodBox := VBoxContainer.new()
	nodBox.alignment = BoxContainer.ALIGNMENT_CENTER
	nodBox.add_theme_constant_override("separation", 14)
	_nodPanel.add_child(nodBox)
	var nodTerrain := Label.new()
	nodTerrain.text = "VALLEY ROAD"
	nodTerrain.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nodTerrain.add_theme_font_size_override("font_size", 44)
	nodBox.add_child(nodTerrain)
	_nodTitle = Label.new()
	_nodTitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_nodTitle.add_theme_font_size_override("font_size", 20)
	nodBox.add_child(_nodTitle)
	_nodBar = ProgressBar.new()
	_nodBar.custom_minimum_size = Vector2(640, 26)
	_nodBar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	nodBox.add_child(_nodBar)
	_nodLog = Label.new()
	_nodLog.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_nodLog.add_theme_font_size_override("font_size", 13)
	_nodLog.modulate = Color(0.75, 0.8, 0.8)
	nodBox.add_child(_nodLog)
	_nodOverlay = Label.new()
	_nodOverlay.position = Vector2(12, 300)
	_nodOverlay.add_theme_font_size_override("font_size", 13)
	_nodOverlay.add_theme_color_override("font_outline_color", Color.BLACK)
	_nodOverlay.add_theme_constant_override("outline_size", 4)
	_nodOverlay.visible = false
	add_child(_nodOverlay)


var _intLastPrint := 0


func stage(strText: String, intDone: int, intTotal: int) -> void:
	var bolChanged := intDone != intStageDone or intTotal != intStageTotal
	strStageText = strText
	intStageDone = intDone
	intStageTotal = maxi(intTotal, 1)
	if bolChanged or Time.get_ticks_msec() - _intLastPrint > 2000:
		_intLastPrint = Time.get_ticks_msec()
		print("[gen] stage: %s (%d/%d, %d%%)" % [strText, intDone, intTotal, roundi(100.0 * intDone / maxi(intTotal, 1))])
	_refresh()


func log_line(strText: String) -> void:
	print(strText)
	strLinesArray.append(strText)
	if strLinesArray.size() > 8:
		strLinesArray = strLinesArray.slice(strLinesArray.size() - 8)
	_refresh()


func finish_loading() -> void:
	bolLoading = false
	_nodPanel.visible = false
	print("[gen] loading finished")


func toggle_overlay() -> void:
	bolOverlayVisible = not bolOverlayVisible
	_nodOverlay.visible = bolOverlayVisible


func _refresh() -> void:
	if _nodTitle == null:
		return
	_nodTitle.text = strStageText
	_nodBar.value = 100.0 * float(intStageDone) / float(intStageTotal)
	_nodLog.text = "\n".join(strLinesArray)


func _process(_fltDelta: float) -> void:
	if bolOverlayVisible:
		var strText := "GENERATION (F3)\nstage: %s %d/%d (%d%%)\n" % [strStageText, intStageDone, intStageTotal, roundi(100.0 * intStageDone / intStageTotal)]
		for strKey in dicStats:
			strText += "%s: %s\n" % [strKey, str(dicStats[strKey])]
		strText += "\n".join(strLinesArray.slice(maxi(strLinesArray.size() - 5, 0)))
		_nodOverlay.text = strText
