shader_type spatial;
render_mode cull_disabled;
// Road deck. UV.x = metres across from the centre, UV.y = metres along, UV2.x = half width
// (negative on the deck sides/bottom), UV2.y = lane width. COLOR.r = overtaking allowed (dashed centre line),
// COLOR.g = three-lane share, COLOR.b = snow, COLOR.a = village/bridge.

uniform vec3 asphalt : source_color = vec3(0.16, 0.16, 0.17);
uniform vec3 concrete : source_color = vec3(0.55, 0.54, 0.52);
uniform vec3 line_white : source_color = vec3(0.92, 0.92, 0.9);
uniform vec3 line_yellow : source_color = vec3(0.95, 0.72, 0.1);
uniform float night = 0.0;

float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }

float line(float u, float centre, float width) {
	float d = abs(u - centre);
	float aa = fwidth(u) * 0.7 + 0.001;
	return 1.0 - smoothstep(width * 0.5 - aa, width * 0.5 + aa, d);
}

void fragment() {
	float hw = UV2.x;
	if (hw < 0.0) {
		ALBEDO = concrete * (0.85 + 0.15 * hash(floor(UV * 4.0)));
		ROUGHNESS = 0.9;
	} else {
		float u = UV.x;
		float v = UV.y;
		vec3 col = asphalt * (0.9 + 0.2 * hash(floor(vec2(u, v) * 6.0)));
		float wear = smoothstep(0.6, 0.0, abs(abs(u - sign(u) * hw * 0.5) - 0.9));
		col *= 1.0 - 0.08 * wear;
		float edge = line(abs(u), hw - 0.35, 0.15);
		float t = COLOR.g;
		float lane = UV2.y;
		float off = 0.5 * lane * t;
		float dash = step(fract(v / 12.0), 0.5);
		float three = step(0.02, t);
		float passing = step(0.5, COLOR.r);
		// Two lanes, overtaking allowed: one dashed line. Not allowed: double solid line.
		// Three lanes: dashed lines either side of the shared centre lane.
		float two_dashed = line(u, 0.0, 0.13) * dash * passing;
		float two_solid = max(line(u, 0.15, 0.11), line(u, -0.15, 0.11)) * (1.0 - passing);
		float three_lines = max(line(u, off, 0.13), line(u, -off, 0.13)) * dash;
		float centre = mix(max(two_dashed, two_solid), three_lines, three);
		vec3 marks = mix(col, line_white, edge);
		marks = mix(marks, line_yellow, clamp(centre, 0.0, 1.0));
		// Snow: white everywhere except the two wheel tracks per lane.
		float lane_c = abs(abs(u) - 0.5 * lane);
		float tracks = smoothstep(0.5, 0.2, abs(lane_c - 0.85));
		marks = mix(marks, vec3(0.9, 0.92, 0.95), COLOR.b * (1.0 - tracks * 0.8) * 0.85);
		ALBEDO = marks;
		ROUGHNESS = mix(0.85, 0.5, max(edge, centre));
		// Retroreflective markings at night.
		EMISSION = (line_white * edge + line_yellow * centre) * 0.08 * night;
	}
}
