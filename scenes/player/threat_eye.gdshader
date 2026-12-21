shader_type canvas_item;

// The threat dial's medallion: an iron rim around an almond eye of fire with a slit
// pupil, all drawn from noise (no texture). heat (0..1) is how close the threat is
// to 50: the fire brightens, grows and churns faster. flare (0..1) is a short flash,
// set when the threat goes up and eased back to 0 by the dial.

uniform float heat : hint_range(0.0, 1.0) = 0.3;
uniform float flare : hint_range(0.0, 1.0) = 0.0;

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
	for (int i = 0; i < 5; i++) {
		value += amplitude * noise(p);
		p = p * 2.03 + vec2(1.7, 9.2);
		amplitude *= 0.5;
	}
	return value;
}

// Black, ember red, orange, yellow, white: fire by how hot it is
vec3 fire_ramp(float t) {
	t = clamp(t, 0.0, 1.0);
	vec3 color = mix(vec3(0.0), vec3(0.55, 0.04, 0.0), smoothstep(0.0, 0.3, t));
	color = mix(color, vec3(1.0, 0.35, 0.02), smoothstep(0.3, 0.6, t));
	color = mix(color, vec3(1.0, 0.8, 0.25), smoothstep(0.6, 0.85, t));
	return mix(color, vec3(1.0, 0.97, 0.85), smoothstep(0.85, 1.0, t));
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	// The direction, not the angle: atan jumps from pi to -pi on the left, and noise
	// read along it showed that jump as a seam
	vec2 dir = p / max(r, 1e-4);
	float speed = 0.6 + heat * 1.4;
	float t = TIME * speed;

	// Iron rim: a bevel lit from the top left, with a thin gold inner edge
	float rim_inner = 0.84;
	float rim = smoothstep(rim_inner - 0.01, rim_inner + 0.01, r) * (1.0 - smoothstep(0.97, 0.995, r));
	float bevel = dot(normalize(p + 1e-4), normalize(vec2(-0.6, -0.8)));
	vec3 iron = vec3(0.16, 0.14, 0.13) + vec3(0.12, 0.10, 0.08) * bevel * smoothstep(rim_inner, 0.99, r);
	iron *= 0.85 + 0.3 * noise(p * 22.0);
	float gold_edge = smoothstep(0.03, 0.0, abs(r - rim_inner));

	// The almond of the eye: wide across, pointed at the corners
	float half_height = 0.36 * (1.0 - pow(abs(p.x) / 0.78, 2.0));
	float eye = smoothstep(0.02, -0.02, abs(p.y) - half_height) * step(abs(p.x), 0.78);
	float eye_soft = smoothstep(0.14, -0.04, abs(p.y) - half_height) * smoothstep(0.86, 0.7, abs(p.x));

	// Fire: noise streaming out from the middle, hotter towards the pupil
	vec2 polar = dir * 2.5 + vec2(t * 0.4, r * 3.0 - t);
	float n = fbm(polar + fbm(p * 3.0 + t * 0.3) * 1.5);
	float core = 1.0 - smoothstep(0.0, 0.75, length(p * vec2(0.8, 1.6)));
	float hot = core * (0.75 + heat * 0.55) + (n - 0.5) * 0.7;
	vec3 color = fire_ramp(hot) * eye;

	// Flames licking out of the eye over the dark disc, longer as the heat grows
	float licks = fbm(dir * 3.5 + vec2(r * 4.0 - t * 1.6, t * 0.3)) * eye_soft;
	float reach = 0.35 + heat * 0.45;
	color += fire_ramp(licks * reach * 1.6) * (1.0 - eye) * smoothstep(rim_inner, 0.3, r);

	// The slit pupil: black, wider in the middle, ringed by its own glow
	float slit_width = 0.075 * (1.0 - pow(p.y / 0.34, 2.0)) * (1.0 - heat * 0.35);
	float slit = smoothstep(0.012, -0.012, abs(p.x) - max(slit_width, 0.0)) * step(abs(p.y), 0.34);
	float slit_glow = exp(-abs(abs(p.x) - max(slit_width, 0.0)) * 40.0) * step(abs(p.y), 0.34);
	color = mix(color, vec3(0.02, 0.0, 0.0), slit * eye);
	color += vec3(1.0, 0.6, 0.15) * slit_glow * eye * 0.5;

	// Dark disc behind it all, warming with the heat
	vec3 disc = vec3(0.05, 0.01, 0.0) + vec3(0.18, 0.03, 0.0) * heat * (1.0 - r);
	color += disc * (1.0 - eye);

	color *= 1.0 + flare * 0.9;
	color = mix(color, iron, rim);
	color += vec3(0.85, 0.65, 0.3) * gold_edge * 0.6;

	float alpha = 1.0 - smoothstep(0.975, 1.0, r);
	COLOR = vec4(color, alpha);
}
