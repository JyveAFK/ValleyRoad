class_name Atmosphere
extends Node
## Time of day and biome tint. If world_environment / sun are set, this script fully controls
## them (fog, ambient, sky colours, exposure; sun direction, colour, energy). If left empty,
## the scene's own values are left alone. It never creates either node.

@export var nodWorldEnvironment: WorldEnvironment
@export var nodSun: DirectionalLight3D

var fltHour := 12.0 # Target hour; the shown hour follows it smoothly.
var fltShownHour := -1.0
var fltNight := 0.0
var fltBiomeWeightsArray := PackedFloat32Array([1, 0, 0, 0, 0])
var resBiomeDefsArray: Array[BiomeDef] = []
var resTerrainMaterial: ShaderMaterial
var resRoadMaterial: ShaderMaterial
var resWaterMaterial: ShaderMaterial
var fltFogExtra := 0.0

# Presets by hour: sun colour, sun energy, ambient colour, ambient energy, fog colour, zenith, horizon.
const KEYS := [
	[0.0, Color(0.55, 0.62, 0.85), 0.12, Color(0.18, 0.22, 0.35), 0.25, Color(0.05, 0.07, 0.12), Color(0.01, 0.02, 0.05), Color(0.06, 0.08, 0.14)],
	[5.5, Color(0.6, 0.6, 0.8), 0.15, Color(0.22, 0.25, 0.38), 0.3, Color(0.12, 0.13, 0.2), Color(0.04, 0.06, 0.14), Color(0.25, 0.22, 0.3)],
	[7.0, Color(1.0, 0.72, 0.5), 0.8, Color(0.55, 0.5, 0.52), 0.6, Color(0.75, 0.62, 0.55), Color(0.25, 0.4, 0.7), Color(0.95, 0.7, 0.55)],
	[10.0, Color(1.0, 0.96, 0.9), 1.25, Color(0.62, 0.68, 0.78), 0.8, Color(0.74, 0.8, 0.86), Color(0.16, 0.36, 0.72), Color(0.74, 0.83, 0.92)],
	[15.0, Color(1.0, 0.95, 0.86), 1.2, Color(0.62, 0.66, 0.74), 0.8, Color(0.75, 0.8, 0.85), Color(0.15, 0.34, 0.7), Color(0.75, 0.83, 0.9)],
	[18.0, Color(1.0, 0.7, 0.45), 0.85, Color(0.55, 0.5, 0.52), 0.6, Color(0.78, 0.68, 0.62), Color(0.2, 0.32, 0.62), Color(0.98, 0.7, 0.52)],
	[19.5, Color(0.8, 0.45, 0.4), 0.25, Color(0.3, 0.28, 0.4), 0.35, Color(0.3, 0.25, 0.32), Color(0.06, 0.08, 0.22), Color(0.45, 0.3, 0.35)],
	[21.0, Color(0.55, 0.62, 0.85), 0.12, Color(0.18, 0.22, 0.35), 0.25, Color(0.05, 0.07, 0.12), Color(0.01, 0.02, 0.05), Color(0.06, 0.08, 0.14)],
	[24.0, Color(0.55, 0.62, 0.85), 0.12, Color(0.18, 0.22, 0.35), 0.25, Color(0.05, 0.07, 0.12), Color(0.01, 0.02, 0.05), Color(0.06, 0.08, 0.14)],
]


func _sample(fltHeight: float) -> Array:
	fltHeight = fposmod(fltHeight, 24.0)
	for intIndex in KEYS.size() - 1:
		var objAArray: Array = KEYS[intIndex]
		var objBArray: Array = KEYS[intIndex + 1]
		if fltHeight >= objAArray[0] and fltHeight <= objBArray[0]:
			var fltBlend := smoothstep(objAArray[0], objBArray[0], fltHeight)
			var objOutArray := [fltHeight]
			for intIndexK in range(1, objAArray.size()):
				if objAArray[intIndexK] is Color:
					objOutArray.append((objAArray[intIndexK] as Color).lerp(objBArray[intIndexK], fltBlend))
				else:
					objOutArray.append(lerpf(objAArray[intIndexK], objBArray[intIndexK], fltBlend))
			return objOutArray
	return KEYS[0]


func push_biome_uniforms() -> void:
	if resTerrainMaterial == null:
		return
	var resImage := Image.create(VRBiomes.MAX_BIOMES, 4, false, Image.FORMAT_RGBAF)
	for intB in resBiomeDefsArray.size():
		var resDef := resBiomeDefsArray[intB]
		resImage.set_pixel(intB, 0, resDef.colRockColorA)
		resImage.set_pixel(intB, 1, resDef.colRockColorB)
		resImage.set_pixel(intB, 2, resDef.colGroundColor)
		resImage.set_pixel(intB, 3, Color(resDef.fltCoverSlope, resDef.fltSnowAboveWater, float(resDef.intProfile), 1.0))
	resTerrainMaterial.set_shader_parameter("biome_table", ImageTexture.create_from_image(resImage))
	resTerrainMaterial.set_shader_parameter("biome_count", resBiomeDefsArray.size())


func _process(fltDelta: float) -> void:
	if fltShownHour < 0.0:
		fltShownHour = fposmod(fltHour, 24.0)
	else:
		var fltGap := fposmod(fltHour - fltShownHour + 12.0, 24.0) - 12.0
		fltShownHour = fposmod(fltShownHour + fltGap * (1.0 - exp(-fltDelta / 2.0)), 24.0)
	var objPointArray := _sample(fltShownHour)
	fltNight = clampf(1.0 - objPointArray[2] / 0.6, 0.0, 1.0)
	var colFogTint := Color(0, 0, 0)
	var colWater := Color(0, 0, 0)
	for intB in resBiomeDefsArray.size():
		colFogTint += resBiomeDefsArray[intB].colFogTint * fltBiomeWeightsArray[intB]
		colWater += resBiomeDefsArray[intB].colWaterColor * fltBiomeWeightsArray[intB]
	var colFogCol: Color = (objPointArray[5] as Color).lerp(objPointArray[7], 0.4) * Color(colFogTint.r * 1.15, colFogTint.g * 1.15, colFogTint.b * 1.15)
	if nodSun != null:
		# Sun path: rises in the east (+X) around 6:00, highest at noon.
		var fltDayT := (fltShownHour - 6.0) / 12.0
		var fltSunElev := sin(clampf(fltDayT, -0.1, 1.1) * PI) * deg_to_rad(62.0)
		var fltSunAzim := lerpf(deg_to_rad(-80.0), deg_to_rad(80.0), clampf(fltDayT, 0.0, 1.0))
		# Moonlight from high up, crossing the sky through the night (18:00 to 6:00).
		var fltNightT := fposmod(fltShownHour - 18.0, 24.0) / 12.0
		var fltMoonElev := deg_to_rad(20.0) + sin(clampf(fltNightT, 0.0, 1.0) * PI) * deg_to_rad(25.0)
		var fltMoonAzim := lerpf(deg_to_rad(-60.0), deg_to_rad(60.0), clampf(fltNightT, 0.0, 1.0))
		var fltMoon := smoothstep(0.35, 0.75, fltNight)
		var fltElev := lerpf(fltSunElev, fltMoonElev, fltMoon)
		var fltAzim := lerp_angle(fltSunAzim, fltMoonAzim, fltMoon)
		nodSun.rotation = Vector3(-maxf(fltElev, deg_to_rad(4.0)), fltAzim + PI * 0.5, 0.0)
		nodSun.light_color = objPointArray[1]
		nodSun.light_energy = objPointArray[2]
	if nodWorldEnvironment != null and nodWorldEnvironment.environment != null:
		var resEnv := nodWorldEnvironment.environment
		resEnv.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		resEnv.ambient_light_color = objPointArray[3]
		resEnv.ambient_light_energy = objPointArray[4]
		resEnv.fog_enabled = true
		resEnv.fog_light_color = colFogCol
		resEnv.fog_density = lerpf(0.00028, 0.0005, fltNight) + fltFogExtra
		resEnv.fog_sky_affect = 0.6
		if resEnv.sky != null and resEnv.sky.sky_material is ShaderMaterial:
			var resSm: ShaderMaterial = resEnv.sky.sky_material
			resSm.set_shader_parameter("zenith_color", objPointArray[6])
			resSm.set_shader_parameter("horizon_color", (objPointArray[7] as Color).lerp(colFogCol, 0.35))
			resSm.set_shader_parameter("ground_color", colFogCol)
			resSm.set_shader_parameter("cloud_lit_color", (objPointArray[1] as Color).lerp(Color.WHITE, 0.5) * maxf(objPointArray[2], 0.15))
			resSm.set_shader_parameter("cloud_shade_color", (objPointArray[3] as Color))
	if resTerrainMaterial != null:
		resTerrainMaterial.set_shader_parameter("night", fltNight)
	if resRoadMaterial != null:
		resRoadMaterial.set_shader_parameter("night", fltNight)
	if resWaterMaterial != null:
		var fltLit := lerpf(1.0, 0.25, fltNight)
		resWaterMaterial.set_shader_parameter("shallow_color", Color(colWater.r * fltLit, colWater.g * fltLit, colWater.b * fltLit))
		resWaterMaterial.set_shader_parameter("deep_color", Color(colWater.r * 0.55 * fltLit, colWater.g * 0.6 * fltLit, colWater.b * 0.6 * fltLit))
		resWaterMaterial.set_shader_parameter("clear_depth", 3.0)
