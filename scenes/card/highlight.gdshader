shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

// The glow of a card that answers the decision on screen, like a digital card game's:
// a solid band of colour hugging the card's rounded edge, crisp on both sides, and a
// short pale haze outside it. Drawn on a plane larger than the card, just under it, so
// only what lies outside the card shows. `intensity` tells a card that can be clicked
// (below 1: its haze breathes) from one already chosen (1: steady).

instance uniform vec4 aura_color : source_color = vec4(0.46, 0.98, 0.99, 1.0);
instance uniform float intensity = 1.0;
// Each card breathes at its own moment, so a row of choices doesn't pulse in step
instance uniform float seed = 0.0;

uniform vec2 plane_size = vec2(6.3, 8.3);
uniform vec2 card_half = vec2(2.5, 3.5);
uniform float corner_radius = 0.3;
// In the card's units (5 wide), with a floor in pixels so a small card on the table
// still shows a band
uniform float band_width = 0.085;
uniform float band_min_pixels = 2.5;
uniform float haze_width = 0.18;
uniform float haze_min_pixels = 7.0;
uniform float haze_strength = 0.55;

// Signed distance to the card's rounded rectangle: negative inside, in card units
float card_distance(vec2 p) {
	vec2 q = abs(p) - card_half + corner_radius;
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - corner_radius;
}

void fragment() {
	vec2 p = (UV - 0.5) * plane_size;
	float d = card_distance(p);
	float pixel = max(fwidth(d), 1e-5);

	float band = max(band_width, band_min_pixels * pixel);
	float haze_reach = max(haze_width, haze_min_pixels * pixel);

	// The band: solid from just under the card's edge to its outer edge, antialiased
	// over a pixel
	float solid = (1.0 - smoothstep(band - pixel, band + pixel, d)) * smoothstep(-0.05, -0.05 + pixel, d);

	// The haze: pale, fading out past the band
	float t = TIME + seed * 6.28;
	float breathe = mix(0.7 + 0.3 * sin(t * 1.6), 1.0, step(0.99, intensity));
	float beyond = max(d - band, 0.0);
	float haze = exp(-3.0 * beyond / haze_reach) * (1.0 - smoothstep(haze_reach * 0.9, haze_reach * 1.4, beyond));
	haze *= haze_strength * breathe * step(0.0, d);

	vec3 pale = mix(aura_color.rgb, vec3(1.0), 0.6);
	float alpha = max(solid, haze);
	ALBEDO = mix(pale, aura_color.rgb, solid / max(alpha, 1e-4));
	ALPHA = alpha * aura_color.a;
}
