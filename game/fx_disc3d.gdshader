shader_type spatial;
// The 3D view's ground discs (game/impacts3d.gd; 2026-11-07): a flat quad on the ground, the instance colour its paint and alpha,
// the custom data's x the shape (0 a soft blob: the shadow under a stone in the air, the dust under a landing; 1 a ring: the dust
// ring where a stone or a ball came down; 2 a fan of dirt: thrown from the quad's left edge to the right in rays, the quad turned to
// the shot's direction; 3 a ragged scar: a blot with a wandering outline), the y a seed for the rays and the outline (2026-11-26).
// Depth-tested, not written: a house or a man in front hides it.
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, shadows_disabled;

varying float shape;
varying float seed;

void vertex() {
	shape = INSTANCE_CUSTOM.x;
	seed = INSTANCE_CUSTOM.y;
}

void fragment() {
	vec2 q = (UV - vec2(0.5)) * 2.0;
	float r = length(q);
	float s;
	if (shape < 0.5) {
		s = 1.0 - smoothstep(0.25, 1.0, r);
	} else if (shape < 1.5) {
		float band = 1.0 - smoothstep(0.0, 0.22, abs(r - 0.78));
		s = band * (1.0 - smoothstep(0.9, 1.0, r));
	} else if (shape < 2.5) {
		vec2 o = vec2(q.x + 0.85, q.y);
		float u = o.x / 1.85;
		float hw = 0.1 + 0.78 * u;
		float a = atan(o.y, max(o.x, 0.001));
		float rays = 0.55 + 0.45 * sin(a * 13.0 + seed) * sin(a * 5.0 - seed * 1.7 + u * 6.0);
		float body = smoothstep(hw, hw * 0.35, abs(o.y)) * smoothstep(1.0, 0.45, u) * smoothstep(0.0, 0.08, u);
		s = body * rays;
	} else {
		float a = atan(q.y, q.x);
		float e = 0.62 + 0.17 * sin(a * 3.0 + seed) + 0.1 * sin(a * 7.0 + seed * 2.3);
		s = 1.0 - smoothstep(e * 0.4, e, r);
	}
	ALBEDO = COLOR.rgb;
	ALPHA = COLOR.a * s;
}
