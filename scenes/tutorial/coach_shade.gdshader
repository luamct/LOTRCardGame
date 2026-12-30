shader_type canvas_item;

// Darkens the screen except inside the outlines of what is explained, each with a gold
// line and a glow around it. An outline is a polygon, so that it follows a card drawn in
// perspective, and `padding` is the gap to it, which also rounds its corners

const int MAX_POINTS = 8;
uniform vec2 points[64];
uniform int counts[8];
uniform int outline_count = 0;
uniform float padding = 4.0;
// One more line, inside an outline: what to look at on a card shown large
uniform vec4 ring = vec4(0.0);
uniform vec2 screen = vec2(1152.0, 648.0);
uniform float dim = 0.6;
uniform vec4 line_color : source_color = vec4(1.0, 0.8, 0.35, 1.0);
const float RING_RADIUS = 9.0;

float to_rect(vec2 p, vec4 rect) {
	vec2 q = abs(p - rect.xy - rect.zw * 0.5) - rect.zw * 0.5 + RING_RADIUS;
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - RING_RADIUS;
}

// Signed distance to a polygon, negative inside
float to_outline(vec2 p, int index) {
	int first = index * MAX_POINTS;
	int count = counts[index];
	float nearest = dot(p - points[first], p - points[first]);
	float side = 1.0;
	for (int i = 0; i < count; i++) {
		vec2 a = points[first + i];
		vec2 b = points[first + (i + count - 1) % count];
		vec2 edge = b - a;
		vec2 from_a = p - a;
		vec2 off = from_a - edge * clamp(dot(from_a, edge) / max(dot(edge, edge), 0.0001), 0.0, 1.0);
		nearest = min(nearest, dot(off, off));
		bvec3 crosses = bvec3(p.y >= a.y, p.y < b.y, edge.x * from_a.y > edge.y * from_a.x);
		if (all(crosses) || all(not(crosses))) {
			side = -side;
		}
	}
	return side * sqrt(nearest);
}

void fragment() {
	vec2 p = UV * screen;
	float d = 100000.0;
	for (int i = 0; i < outline_count; i++) {
		d = min(d, to_outline(p, i) - padding);
	}
	float shade = dim * smoothstep(-1.0, 1.5, d);
	float pulse = 0.75 + 0.25 * sin(TIME * 3.5);
	float line = 1.0 - smoothstep(0.8, 2.0, abs(d));
	float glow = d > 0.0 ? 0.45 * exp(-d / 7.0) * pulse : 0.0;
	if (ring.z > 0.0) {
		float r = to_rect(p, ring);
		line = max(line, 1.0 - smoothstep(1.4, 2.8, abs(r)));
		glow = max(glow, 0.6 * exp(-abs(r) / 6.0) * pulse);
	}
	float light = max(line, glow);
	float alpha = light + shade * (1.0 - light);
	COLOR = vec4(line_color.rgb * light / max(alpha, 0.001), alpha);
}
