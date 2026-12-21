shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

// The glow of a card that answers the decision on screen: a bright rim hugging the
// card's rounded edge, a soft halo outside it, and wisps of light running around the
// card. Drawn on a plane larger than the card, just under it, so only what lies
// outside the card shows. `intensity` sets how strong it is: faint and breathing for a
// card that can be clicked, full and steady for one already chosen.

instance uniform vec4 aura_color : source_color = vec4(0.5, 1.0, 1.0, 1.0);
instance uniform float intensity = 1.0;
// Each card starts its wisps somewhere else, so a row of choices doesn't move in step
instance uniform float seed = 0.0;

uniform vec2 plane_size = vec2(6.9, 8.9);
uniform vec2 card_half = vec2(2.5, 3.5);
uniform float corner_radius = 0.3;
uniform float glow_strength = 2.2;

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float value = 0.0;
	float amplitude = 0.5;
	for (int i = 0; i < 4; i++) {
		value += amplitude * noise(p);
		p = p * 2.03 + vec2(1.7, 9.2);
		amplitude *= 0.5;
	}
	return value;
}

// Signed distance to the card's rounded rectangle: negative inside, in world units
float card_distance(vec2 p) {
	vec2 q = abs(p) - card_half + corner_radius;
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - corner_radius;
}

void fragment() {
	vec2 p = (UV - 0.5) * plane_size;
	float d = card_distance(p);
	float outside = max(d, 0.0);
	float t = TIME + seed * 17.0;

	// Where around the card this is, as a direction: an angle would jump from π to −π
	// on one side and leave a seam in the noise
	vec2 dir = p / card_half;
	dir /= max(length(dir), 1e-4);
	float spin = t * 0.35;
	vec2 around = vec2(dir.x * cos(spin) - dir.y * sin(spin), dir.x * sin(spin) + dir.y * cos(spin));

	// Wisps: noise carried around the card and drifting outward, so the halo reaches
	// further where they pass
	float wisps = fbm(around * 2.6 + vec2(-outside * 2.5 + t * 0.7, t * 0.3));
	float reach = mix(0.07, 0.5, smoothstep(0.38, 0.72, wisps));
	float halo = exp(-outside / reach);
	// A short even glow all around, so the edge reads where no wisp passes
	float band = exp(-outside * 9.0);
	float rim = exp(-outside * 40.0);

	// Sparks: small bright points slipping along the rim
	float sparks = smoothstep(0.78, 0.95, noise(around * 9.0 + vec2(t * 1.3, -t * 0.7)));
	sparks *= exp(-outside * 9.0);

	// The faint glow of a clickable card breathes; a chosen one holds steady
	float breathe = mix(0.75 + 0.25 * sin(t * 2.6), 1.0, step(0.99, intensity));

	vec3 hot = mix(aura_color.rgb, vec3(1.0), 0.35);
	vec3 color = aura_color.rgb * (halo * 1.1 + band * 0.6) + hot * rim * 1.6 + hot * sparks;
	// Nothing over the card itself, and nothing at the plane's edge
	float mask = smoothstep(-0.06, 0.02, d) * (1.0 - smoothstep(0.6, 0.95, outside));
	float strength = glow_strength * intensity * breathe * aura_color.a * mask;

	ALBEDO = color * strength;
	ALPHA = 1.0;
}
