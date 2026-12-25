class_name VRTerrain
extends RefCounted
## NoiseTerrain set-up for Valley Road: all land (no ocean), tall rugged mountains, no lakes
## (the valley carve makes the rivers), and the game's terrain shader.


static func make_settings(intWorldSeed: int) -> NoiseTerrainSettings:
	var resSettings := NoiseTerrainSettings.new()
	resSettings.seed = intWorldSeed
	resSettings.sea_level = 0.0
	resSettings.max_height = 1500.0
	resSettings.biome_scale = 16000.0
	resSettings.detail_scale = 2600.0
	resSettings.detail_height = 1100.0
	resSettings.ridge_amount = 0.75
	resSettings.height_curve = NoiseTerrainSettings._curve([[0.0, 0.25], [0.4, 0.32], [0.7, 0.5], [1.0, 0.7]], 0.0, 1.0)
	resSettings.roughness_curve = NoiseTerrainSettings._curve([[0.0, 0.45], [0.5, 0.7], [1.0, 1.0]], 0.0, 1.0)
	resSettings.lake_curve = NoiseTerrainSettings._curve([[0.0, 0.0], [1.0, 0.0]], 0.0, 1.0)
	resSettings.lake_max_altitude = -1000.0
	resSettings.tree_line = 1400.0
	resSettings.snow_line = 99999.0
	resSettings.dune_height = 14.0
	resSettings.forest_normal_min = 0.42 # Trees cling to steep valley sides (about 65 degrees).
	resSettings.forest_normal_max = 0.62
	return resSettings


static func make_terrain(intWorldSeed: int, objModifier: ValleyModifier, bolLight: bool) -> NoiseTerrain:
	var nodTerrain := NoiseTerrain.new()
	nodTerrain.name = "NoiseTerrain"
	nodTerrain.settings = make_settings(intWorldSeed)
	nodTerrain.settings.modifier = objModifier
	nodTerrain.view_cells = 2
	nodTerrain.light_view_cells = 2
	nodTerrain.max_lod = 5
	nodTerrain.lod_distance = 1.3 # Finer cells start a little closer (fewer cells to build).
	nodTerrain.cell_resolution = 48
	nodTerrain.tree_height = 14.0
	nodTerrain.tree_max_cell_size = 512.0 # Trees only in cells up to 512 m; fog hides forests further out.
	# Cells build at high priority, so leave threads for the game and the road. While driving, the addon
	# uses fewer of these when frames come late (target_fps).
	nodTerrain.max_jobs = clampi(OS.get_processor_count() - 2, 1, 8)
	nodTerrain.tree_grid = 24
	nodTerrain.tree_detail_boost = 0
	if bolLight:
		nodTerrain.profile = NoiseTerrain.Profile.LIGHT
	var resMaterial := ShaderMaterial.new()
	resMaterial.shader = load("res://valley_road/terrain/valley_terrain.gdshader")
	nodTerrain.terrain_material = resMaterial
	return nodTerrain
