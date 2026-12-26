class_name VRHud
extends CanvasLayer
## Speed, time, score/combo, damage, section progress and code, fork preview, wrong-way warning,
## camera mode, score popups, repair prompt, and the F4 debug parameter overlay.

var bolDebugVisible := true

var _nodSpeed: Label
var _nodTime: Label
var _nodScore: Label
var _nodCombo: Label
var _nodDamage: ProgressBar
var _nodDamageLabel: Label
var _nodBoost: ProgressBar
var _nodProgress: ProgressBar
var _nodCode: Label
var _nodFork: Label
var _nodBanner: Label
var _nodCamera: Label
var _nodRepair: Label
var _nodDebug: Label
var _nodPopups: VBoxContainer
var _fltBannerT := 0.0


## Places a control by anchor (0..1 of the screen) and pixel offset from that anchor.
static func _put(nodChild: Control, vc2Anchor: Vector2, vc2PxOffset: Vector2, vc2Size: Vector2) -> void:
	nodChild.anchor_left = vc2Anchor.x
	nodChild.anchor_right = vc2Anchor.x
	nodChild.anchor_top = vc2Anchor.y
	nodChild.anchor_bottom = vc2Anchor.y
	nodChild.offset_left = vc2PxOffset.x
	nodChild.offset_top = vc2PxOffset.y
	nodChild.offset_right = vc2PxOffset.x + vc2Size.x
	nodChild.offset_bottom = vc2PxOffset.y + vc2Size.y


func _label(nodParent: Control, intFont: int, vc2Anchor: Vector2, vc2PxOffset: Vector2, vc2Size: Vector2, objAlign := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var nodLabel := Label.new()
	nodLabel.add_theme_font_size_override("font_size", intFont)
	nodLabel.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	nodLabel.add_theme_constant_override("outline_size", 6)
	nodLabel.horizontal_alignment = objAlign
	nodParent.add_child(nodLabel)
	_put(nodLabel, vc2Anchor, vc2PxOffset, vc2Size)
	return nodLabel


func _ready() -> void:
	layer = 10
	var nodRoot := Control.new()
	nodRoot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(nodRoot)
	nodRoot.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_nodTime = _label(nodRoot, 40, Vector2(0.5, 0), Vector2(-200, 10), Vector2(400, 50), HORIZONTAL_ALIGNMENT_CENTER)
	_nodScore = _label(nodRoot, 30, Vector2(0, 0), Vector2(20, 12), Vector2(400, 40))
	_nodCombo = _label(nodRoot, 20, Vector2(0, 0), Vector2(20, 50), Vector2(400, 30))
	_nodCode = _label(nodRoot, 15, Vector2(0, 0), Vector2(20, 80), Vector2(500, 24))
	_nodProgress = ProgressBar.new()
	_nodProgress.show_percentage = false
	nodRoot.add_child(_nodProgress)
	_put(_nodProgress, Vector2(0, 0), Vector2(20, 106), Vector2(260, 10))
	_nodCamera = _label(nodRoot, 14, Vector2(0, 0), Vector2(20, 122), Vector2(500, 22))
	_nodSpeed = _label(nodRoot, 54, Vector2(1, 1), Vector2(-330, -130), Vector2(300, 70), HORIZONTAL_ALIGNMENT_RIGHT)
	_nodDamage = ProgressBar.new()
	_nodDamage.show_percentage = false
	var resFill := StyleBoxFlat.new()
	resFill.bg_color = Color(0.9, 0.25, 0.15)
	_nodDamage.add_theme_stylebox_override("fill", resFill)
	nodRoot.add_child(_nodDamage)
	_put(_nodDamage, Vector2(1, 1), Vector2(-330, -40), Vector2(300, 16))
	_nodDamageLabel = _label(nodRoot, 14, Vector2(1, 1), Vector2(-330, -62), Vector2(300, 20))
	_nodBoost = ProgressBar.new()
	_nodBoost.show_percentage = false
	_nodBoost.max_value = 1.0
	_nodBoost.step = 0.0
	var resBoostFill := StyleBoxFlat.new()
	resBoostFill.bg_color = Color(0.2, 0.7, 1.0)
	_nodBoost.add_theme_stylebox_override("fill", resBoostFill)
	nodRoot.add_child(_nodBoost)
	_put(_nodBoost, Vector2(1, 1), Vector2(-330, -20), Vector2(300, 8))
	_nodFork = _label(nodRoot, 20, Vector2(0.5, 0), Vector2(-450, 64), Vector2(900, 80), HORIZONTAL_ALIGNMENT_CENTER)
	_nodBanner = _label(nodRoot, 48, Vector2(0.5, 0.5), Vector2(-450, -170), Vector2(900, 60), HORIZONTAL_ALIGNMENT_CENTER)
	_nodRepair = _label(nodRoot, 24, Vector2(0.5, 1), Vector2(-350, -190), Vector2(700, 40), HORIZONTAL_ALIGNMENT_CENTER)
	_nodPopups = VBoxContainer.new()
	_nodPopups.alignment = BoxContainer.ALIGNMENT_END
	nodRoot.add_child(_nodPopups)
	_put(_nodPopups, Vector2(1, 0.5), Vector2(-380, -150), Vector2(360, 300))
	_nodDebug = _label(nodRoot, 11, Vector2(1, 0), Vector2(-560, 12), Vector2(550, 700))
	_nodDebug.add_theme_color_override("font_color", Color(0.85, 1.0, 0.85))
	_nodDebug.add_theme_constant_override("outline_size", 4)


func set_values(dicVehicle: Dictionary) -> void:
	_nodSpeed.text = "%d km/h" % int(round(dicVehicle.speed * 3.6))
	if dicVehicle.timed:
		var fltBlend: float = maxf(dicVehicle.time_left, 0.0)
		var strState: String = dicVehicle.get("timer_state", "")
		_nodTime.text = "%d:%04.1f" % [floori(fltBlend / 60.0), fmod(fltBlend, 60.0)]
		_nodTime.modulate = Color(1, 0.3, 0.25) if fltBlend < 10.0 else Color.WHITE
		if strState == "paused":
			_nodTime.text = "VILLAGE  " + _nodTime.text
			_nodTime.modulate = Color(0.55, 0.85, 1.0)
		elif strState == "out":
			_nodTime.text = "OUT OF TIME - COAST!"
			_nodTime.modulate = Color(1, 0.3, 0.25)
	else:
		_nodTime.text = "FREE DRIVE  %.1f km" % (dicVehicle.distance / 1000.0)
	_nodScore.text = "%d" % dicVehicle.score if dicVehicle.timed else ""
	_nodCombo.text = ("combo x%.1f" % dicVehicle.combo) if dicVehicle.combo > 1.01 else ""
	_nodCode.text = "%s   %s   %s" % [dicVehicle.code, dicVehicle.tier, dicVehicle.biome]
	_nodProgress.value = 100.0 * dicVehicle.progress
	_nodCamera.text = "%s  (C)    F3 generation   F4 debug" % dicVehicle.camera
	_nodDamage.value = dicVehicle.damage
	_nodDamageLabel.text = "DAMAGE %d%%" % int(dicVehicle.damage)
	_nodDamage.visible = dicVehicle.timed
	_nodDamageLabel.visible = dicVehicle.timed
	_nodBoost.visible = dicVehicle.boost >= 0.0
	_nodBoost.value = maxf(dicVehicle.boost, 0.0)
	_nodBoost.modulate = Color(1.6, 1.4, 0.8) if dicVehicle.boosting else Color.WHITE
	_nodFork.text = dicVehicle.fork
	_nodRepair.text = dicVehicle.repair


func banner(strText: String, colColour := Color.WHITE, fltSeconds := 2.0) -> void:
	_nodBanner.text = strText
	_nodBanner.modulate = colColour
	_fltBannerT = fltSeconds


func popup(strText: String, colColour := Color(1.0, 0.9, 0.3)) -> void:
	var nodLabel := Label.new()
	nodLabel.text = strText
	nodLabel.add_theme_font_size_override("font_size", 22)
	nodLabel.add_theme_color_override("font_outline_color", Color.BLACK)
	nodLabel.add_theme_constant_override("outline_size", 6)
	nodLabel.modulate = colColour
	nodLabel.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_nodPopups.add_child(nodLabel)
	var resTween := create_tween()
	resTween.tween_interval(1.6)
	resTween.tween_property(nodLabel, "modulate:a", 0.0, 0.6)
	resTween.tween_callback(nodLabel.queue_free)
	if _nodPopups.get_child_count() > 6:
		_nodPopups.get_child(0).queue_free()


func set_debug_visible(bolOn: bool) -> void:
	bolDebugVisible = bolOn
	_nodDebug.visible = bolOn


func set_debug(strText: String) -> void:
	_nodDebug.visible = bolDebugVisible
	_nodDebug.text = strText


func _process(fltDelta: float) -> void:
	if _fltBannerT > 0.0:
		_fltBannerT -= fltDelta
		if _fltBannerT <= 0.0:
			_nodBanner.text = ""
