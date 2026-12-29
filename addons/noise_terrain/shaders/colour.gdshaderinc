#ifndef NOISE_TERRAIN_COLOUR
#define NOISE_TERRAIN_COLOUR
// To do sums in light in every renderer.
//
// Forward+ and Mobile take ALBEDO as linear light, and turn source_color uniforms and textures into it.
// Compatibility (web and phones) leaves those as they are (sRGB, as on a screen), and turns ALBEDO into light
// itself.
//
// source_light(): round a source_color uniform or texture, before any sum with it.
// scene_colour(): round what goes into ALBEDO.
//
// The two are exact opposites, unlike in newer versions of NoisyTerrain: only the impostors here do their sums in light, the tree
// models don't, so a colour that goes there and back must come out the same.

#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
vec3 source_light(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

vec3 scene_colour(vec3 light) {
	return mix(light * 12.92, 1.055 * pow(max(light, vec3(0.0)), vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), light));
}
#else
vec3 source_light(vec3 c) {
	return c;
}

vec3 scene_colour(vec3 light) {
	return light;
}
#endif
#endif
