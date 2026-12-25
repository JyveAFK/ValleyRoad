extends SceneTree
## Builds main.tscn and valley_road/data/game_settings.tres. Edit this, not the .tscn, then
## re-run: godot --headless --path . -s tools/build_main.gd
## (The WorldEnvironment and Sun nodes are yours to edit in the editor afterwards; re-running
## this tool resets them.)

func _init() -> void:
	print("[build_main] stage 1/3: settings resource")
	var resSettings := GameSettings.new()
	resSettings.resScoreTuning = ScoreTuning.new()
	ResourceSaver.save(resSettings.resScoreTuning, "res://valley_road/data/score_tuning.tres")
	resSettings.resScoreTuning = load("res://valley_road/data/score_tuning.tres")
	ResourceSaver.save(resSettings, "res://valley_road/data/game_settings.tres")
	print("[build_main] stage 2/3: scene nodes")
	var nodSceneRoot := Node3D.new()
	nodSceneRoot.name = "Main"
	var nodEnv := WorldEnvironment.new()
	nodEnv.name = "WorldEnvironment"
	var resEntry := Environment.new()
	var resSky := Sky.new()
	var resSkyMat := ShaderMaterial.new()
	resSkyMat.shader = load("res://addons/noise_terrain/shaders/sky_clouds.gdshader")
	resSky.sky_material = resSkyMat
	resEntry.background_mode = Environment.BG_SKY
	resEntry.sky = resSky
	resEntry.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	resEntry.ambient_light_color = Color(0.62, 0.68, 0.78)
	resEntry.ambient_light_energy = 0.8
	resEntry.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	resEntry.fog_enabled = true
	resEntry.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	resEntry.fog_density = 0.00045
	resEntry.fog_light_color = Color(0.75, 0.8, 0.85)
	resEntry.fog_aerial_perspective = 0.3
	nodEnv.environment = resEntry
	nodSceneRoot.add_child(nodEnv)
	nodEnv.owner = nodSceneRoot
	var nodSun := DirectionalLight3D.new()
	nodSun.name = "Sun"
	nodSun.rotation = Vector3(-0.9, 0.6, 0.0)
	nodSun.shadow_enabled = true
	nodSun.directional_shadow_max_distance = 400.0
	nodSceneRoot.add_child(nodSun)
	nodSun.owner = nodSceneRoot
	var nodGame := Node3D.new()
	nodGame.name = "Game"
	nodGame.set_script(load("res://valley_road/game/vr_game.gd"))
	nodSceneRoot.add_child(nodGame)
	nodGame.owner = nodSceneRoot
	nodGame.set("resSettings", load("res://valley_road/data/game_settings.tres"))
	nodGame.set("nodWorldEnvironment", nodEnv)
	nodGame.set("nodSun", nodSun)
	print("[build_main] stage 3/3: saving main.tscn")
	var resPacked := PackedScene.new()
	resPacked.pack(nodSceneRoot)
	var intError := ResourceSaver.save(resPacked, "res://main.tscn")
	print("[build_main] done (error code %d)" % intError)
	quit()
