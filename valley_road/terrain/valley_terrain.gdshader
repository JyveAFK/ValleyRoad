shader_type spatial;
// Valley Road terrain. Same inputs as NoiseTerrain's terrain shader (COLOR.r moisture,
// COLOR.g forest cover, cloud shadows, tree fade, shade under trees, edges bent onto coarser cells) plus
// biome weights in CUSTOM3 (8 biomes: 0 green, 1 snow, 2 desert, 3 granite, 4 basalt, 5-7 added biomes;
// two in each number, see ValleyModifier.pack_weights()). Biome colours come from a table
// that Atmosphere fills from the BiomeDef resources. Made for NoiseTerrain's swap_style INSTANT.

#include "res://addons/noise_terrain/shaders/clouds.gdshaderinc"
#include "res://addons/noise_terrain/shaders/tree_fade.gdshaderinc"

uniform sampler2D detail_noise : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D detail_normal : repeat_enable, filter_linear_mipmap_anisotropic;
uniform float sea_level = 0.0;
uniform float snow_line = 1650.0; // Unused (biomes set their own); kept so NoiseTerrain can set it.
uniform vec3 sun_direction = vec3(0.3, 0.8, 0.3);
uniform float cloud_shadow_strength : hint_range(0.0, 1.0) = 0.65;
uniform vec3 forest_color : source_color = vec3(0.09, 0.19, 0.07);
uniform float forest_floor_strength : hint_range(0.0, 1.0) = 0.85;
uniform vec3 beach_color : source_color = vec3(0.55, 0.52, 0.45);
uniform vec3 snow_color : source_color = vec3(0.93, 0.95, 0.98);

uniform int biome_count = 5;
// Biome table, 8 columns (biomes) x 4 rows: rock colour A, rock colour B, ground colour,
// (cover slope limit, snow height above the river, unused). Filled by Atmosphere.
uniform sampler2D biome_table : filter_nearest, repeat_disable;
uniform float night = 0.0; // 0 day .. 1 night (darker albedo response is handled by lighting).

varying vec3 world_pos;
varying vec3 world_normal;
varying vec4 biome_w;
varying vec4 biome_w2;
varying float sun_shade;
varying float under_trees; // Shade from the trees round this point.

// Set per cell by NoiseTerrain: how many levels coarser the cell across each edge is, 4 bits for every
// eighth of it. As in the addon's terrain.gdshader; keep the two in step.
instance uniform ivec4 edge_drop = ivec4(0);

void vertex() {
	under_trees = UV.y;
	int edge = int(UV.x);
	if (edge > 0) {
		int drop;
		if (edge > 4) { // A corner, which has two edges: the coarser one counts.
			int row = (edge - 5) & 1;
			int column = (edge - 5) >> 1;
			drop = max((edge_drop[row] >> (column * 28)) & 15, (edge_drop[2 + column] >> (row * 28)) & 15);
		} else {
			int part = min(int(fract(UV.x) / 0.875 * 8.0 + 0.01), 7);
			drop = (edge_drop[edge - 1] >> (part * 4)) & 15;
		}
		VERTEX.y += drop > 4 ? CUSTOM2[drop - 5] : (drop > 0 ? CUSTOM0[drop - 1] : 0.0);
	}
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = MODEL_NORMAL_MATRIX * NORMAL;
	vec4 high = floor(CUSTOM3 / 4096.0);
	vec4 low = CUSTOM3 - high * 4096.0;
	biome_w = vec4(low.x, high.x, low.y, high.y) / 4095.0;
	biome_w2 = vec4(low.z, high.z, low.w, high.w) / 4095.0;
}

float hex_edge(vec2 p) {
	// Distance to the nearest edge of a hex-ish Voronoi cell (basalt columns), 0 at the edge.
	vec2 i = floor(p);
	vec2 f = fract(p);
	float d1 = 8.0;
	float d2 = 8.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 g = vec2(float(x), float(y));
			vec2 o = fract(sin(vec2(dot(i + g, vec2(127.1, 311.7)), dot(i + g, vec2(269.5, 183.3)))) * 43758.5453) * 0.7 + 0.15;
			float d = length(g + o - f);
			if (d < d1) { d2 = d1; d1 = d; } else if (d < d2) { d2 = d; }
		}
	}
	return d2 - d1;
}

void fragment() {
	vec3 n = normalize(world_normal);
	vec3 world = world_pos + vec3(world_origin.x, 0.0, world_origin.y);
	vec2 xz = world.xz;
	float dist = length(VERTEX);
	float steep = smoothstep(0.35, 0.75, 1.0 - n.y);
	// Vertical faces sample the noise sideways so it isn't stretched.
	vec2 side_uv = vec2(world.x + world.z, world.y);
	float n_fine = mix(texture(detail_noise, xz / 16.0).r, texture(detail_noise, side_uv / 16.0).r, steep);
	float n_mid = mix(texture(detail_noise, xz / 128.0).r, texture(detail_noise, side_uv / 96.0).r, steep);
	float n_big = texture(detail_noise, xz / 1024.0).r;

	vec3 bump = texture(detail_normal, xz / 32.0).rgb * 2.0 - 1.0;
	n = normalize(n + vec3(bump.x, 0.0, bump.y) * 0.3 * smoothstep(500.0, 30.0, dist));
	float slope = 1.0 - n.y;
	float h = world_pos.y;

	float w[8];
	w[0] = biome_w.x; w[1] = biome_w.y; w[2] = biome_w.z; w[3] = biome_w.w;
	w[4] = biome_w2.x; w[5] = biome_w2.y; w[6] = biome_w2.z; w[7] = biome_w2.w;

	vec3 rock = vec3(0.0);
	vec3 cover = vec3(0.0);
	float cover_lim = 0.0;
	float snow_h = 0.0;
	for (int b = 0; b < 8; b++) {
		if (b >= biome_count || w[b] <= 0.0005) { continue; }
		vec3 ra = texelFetch(biome_table, ivec2(b, 0), 0).rgb;
		vec3 rb = texelFetch(biome_table, ivec2(b, 1), 0).rgb;
		vec3 gc = texelFetch(biome_table, ivec2(b, 2), 0).rgb;
		vec3 bp = texelFetch(biome_table, ivec2(b, 3), 0).rgb;
		vec3 r = mix(ra, rb, n_mid);
		int style = int(bp.z + 0.5); // BiomeDef.Profile: 0 smooth, 1 strata, 2 domes, 3 columns
		if (style == 1) { // Strata (desert): horizontal sandstone bands.
			float band = sin(world.y * 0.55 + n_mid * 5.0) * 0.5 + 0.5;
			r = mix(ra, rb, band * 0.8 + n_fine * 0.2);
		} else if (style == 2) { // Domes (granite): vertical streaks and big slabs.
			float streak = texture(detail_noise, vec2((world.x + world.z) / 40.0, world.y / 400.0)).r;
			r = mix(ra, rb, streak) * (0.85 + 0.3 * n_fine);
		} else if (style == 3) { // Columns (basalt): column seams on steep faces, flow layers.
			float edge = smoothstep(0.02, 0.12, hex_edge(xz / 2.4));
			float layer = smoothstep(0.85, 1.0, sin(world.y * 0.21) * 0.5 + 0.5);
			r = mix(ra, rb, n_fine * 0.6) * mix(1.0, 0.45 + 0.55 * edge, steep) * (1.0 - layer * 0.35);
		}
		rock += r * w[b];
		cover += gc * w[b];
		cover_lim += bp.x * w[b];
		snow_h += bp.y * w[b];
	}
	rock *= 0.75 + 0.5 * n_fine;
	cover *= 0.8 + 0.4 * n_mid;

	float moist = COLOR.r;
	float forest = COLOR.g;
	vec3 colour = cover;
	float trees_here = pow(clamp(forest, 0.0, 1.0), 0.6);
	colour = mix(colour, forest_floor_color * (0.75 + 0.5 * n_mid), trees_here * forest_floor_strength);
	float canopy = trees_here * (1.0 - tree_drawn_share(tree_metric(world_pos)));
	colour = mix(colour, forest_color * (0.7 + 0.6 * n_mid), canopy * 0.9);
	colour = mix(colour, beach_color * (0.8 + 0.4 * n_fine), smoothstep(sea_level + 3.0, sea_level + 0.5, h + (n_mid - 0.5) * 2.0));
	colour = mix(colour, rock, smoothstep(cover_lim - 0.06, cover_lim + 0.06, slope + (n_mid - 0.5) * 0.12));

	float snow = smoothstep(snow_h - 30.0, snow_h + 30.0, h - sea_level + (n_big - 0.5) * 60.0) * smoothstep(0.62, 0.4, slope + (n_mid - 0.5) * 0.2);
	colour = mix(colour, snow_color, snow);
	colour *= tree_shade(under_trees, world_pos, -VERTEX.z);
	colour *= mix(1.0, 0.55, smoothstep(sea_level, sea_level - 4.0, h));

	ALBEDO = colour;
	ROUGHNESS = mix(0.95, 0.6, snow);
	SPECULAR = 0.2;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	sun_shade = 1.0 - cloud_shadow_strength * cloud_shadow_at(world, normalize(sun_direction), TIME);
}

void light() {
	float shade = LIGHT_IS_DIRECTIONAL ? sun_shade : 1.0;
	DIFFUSE_LIGHT += clamp(dot(NORMAL, LIGHT), 0.0, 1.0) * ATTENUATION * LIGHT_COLOR / PI * shade;
}
