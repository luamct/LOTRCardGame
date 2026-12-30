shader_type canvas_item;

// Darkens the screen except inside rounded rectangles, each with a gold line and a
// glow around it

uniform vec4 holes[8];
uniform int hole_count = 0;
// One more line, inside a hole: what to look at on a card shown large
uniform vec4 ring = vec4(0.0);
uniform vec2 screen = vec2(1152.0, 648.0);
uniform float dim = 0.6;
uniform vec4 line_color : source_color = vec4(1.0, 0.8, 0.35, 1.0);
const float RADIUS = 7.0;

float distance_to(vec2 p, vec4 rect) {
	vec2 q = abs(p - rect.xy - rect.zw * 0.5) - rect.zw * 0.5 + RADIUS;
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - RADIUS;
}

void fragment() {
	vec2 p = UV * screen;
	float d = 100000.0;
	for (int i = 0; i < hole_count; i++) {
		d = min(d, distance_to(p, holes[i]));
	}
	float shade = dim * smoothstep(-1.0, 1.5, d);
	float pulse = 0.75 + 0.25 * sin(TIME * 3.5);
	float line = 1.0 - smoothstep(0.8, 2.0, abs(d));
	float glow = d > 0.0 ? 0.45 * exp(-d / 7.0) * pulse : 0.0;
	if (ring.z > 0.0) {
		float r = distance_to(p, ring);
		line = max(line, 1.0 - smoothstep(1.4, 2.8, abs(r)));
		glow = max(glow, 0.6 * exp(-abs(r) / 6.0) * pulse);
	}
	float light = max(line, glow);
	float alpha = light + shade * (1.0 - light);
	COLOR = vec4(line_color.rgb * light / max(alpha, 0.001), alpha);
}
