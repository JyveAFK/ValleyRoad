extends SceneTree
## Loads every script so Godot prints its analyzer warnings (run with --debug):
##   godot --headless --path . --debug -s tools/warnings_check.gd
func _init() -> void:
	var strFilesArray: PackedStringArray = []
	_walk("res://valley_road", strFilesArray)
	_walk("res://tools", strFilesArray)
	for intIndex in strFilesArray.size():
		load(strFilesArray[intIndex])
	print("[warnings_check] loaded %d scripts" % strFilesArray.size())
	quit()

func _walk(strDirPath: String, strOutArray: PackedStringArray) -> void:
	var objSection := DirAccess.open(strDirPath)
	for strFrame in objSection.get_files():
		if strFrame.ends_with(".gd"):
			strOutArray.append(strDirPath + "/" + strFrame)
	for strSub in objSection.get_directories():
		_walk(strDirPath + "/" + strSub, strOutArray)
