// Missiles in flight, one MultiMesh instance per projectile slot of the sim:
// the body shared by projectiles.gdshader (data texture, the default) and
// projectiles_cpu.gdshader (CPU-fed, the compatible fallback; see
// soldiers.gdshaderinc). The sim stores only the firing point and tick and
// the landing point and tick; this shader interpolates between them (no
// per-frame flight physics anywhere). Arcing missiles swell toward
// mid-flight to suggest height. Bolts are long and flat; stones are big
// round shapes that swell a lot (lobbed high). Stone impact marks are drawn
// by overlay.gd.
//
// Texture variant, blocks (each `rows_per_block` rows of `tex_width` texels):
//   0 sx, 1 sy, 2 x, 3 y, 4 t0, 5 t1 (-1 = free slot), 6 shooter unit,
//   7 unit flags (indexed by unit: bit0 side, bits 1-3 kind: 0 arrow,
//     1 javelin, 2 bolt, 3 stone, 4 sling bullet, 5 musket / pistol ball),
//   8 ammunition kind of the slot's missile (fire kinds: bits of fire_mask),
//   9 heights above the ground (dm): the firing point's + 1024 x the landing point's (a wall walk; soldier_layer._pr_heights)
// CPU-fed variant (skip_vertex_transform), through MODEL_MATRIX: [3].xy
// firing point, [0].xy landing point, [1].x t0, [1].y t1; INSTANCE_CUSTOM.x
// the shooter's flags (side + 2 x kind, + 16 for a fire missile), .y / .z the firing / landing height (dm).
// Fire missiles (arrows, javelins, pots) glow at the head and trail a short
// flame fading to smoke (view only).

// The oblique view (`#define OBLIQUE`, tabletop pass 3): the missile flies a real arc over the board (its ground track
// squashed and lifted, its height up to a fifth of the range for the arcing kinds), turned along its board path.
#ifdef OBLIQUE
#include "res://game/board_view.gdshaderinc"
#endif
uniform float now = 0.0;            // sim tick of the frame being drawn
uniform float px_per_unit = 0.01;
uniform float fire_mask = 0.0;      // sum of 2^k over the ammunition rows that set fire

varying vec4 v_color;
varying vec2 v_uv;
varying float v_kind;
varying float v_fire;
varying float v_aspect;

#ifndef CPU_FED
uniform sampler2D data_tex : filter_nearest;
uniform int rows_per_block = 1;
uniform int tex_width = 1024;

// Portability (mobile WebGL drivers), as in soldiers.gdshaderinc.
int slot_index(vec4 cd) {
	return int(cd.x + 0.5) + int(cd.y + 0.5) * 2048;
}

int fetch_int(int block, int idx) {
	int row = idx / tex_width;
	ivec2 p = ivec2(idx - row * tex_width, block * rows_per_block + row);
	vec4 b = floor(texelFetch(data_tex, p, 0) * 255.0 + 0.5);
	if (b.a >= 128.0) {
		vec4 c = vec4(255.0) - b;  // negative: two's complement
		return -int(c.r + c.g * 256.0 + c.b * 65536.0 + c.a * 16777216.0) - 1;
	}
	return int(b.r + b.g * 256.0 + b.b * 65536.0 + b.a * 16777216.0);
}
#endif

// One missile in flight from s to e (sim units) at fraction f; side 0 / 1,
// kind 0 arrow, 1 javelin, 2 bolt, 3 stone, 4 sling bullet, 5 gunpowder ball (6, a gun's round shot, is drawn as 5 here). Returns the corner's position
// in the layer's space; col: its colour.
vec2 place(vec2 s, vec2 e, float f, int side, int kind, bool fire, float hs_dm, float he_dm, vec2 uv, out vec4 col) {
	if (kind > 5) {
		kind = 5;  // kind 6 (a gun's round shot) has no 2D look of its own: the gunpowder ball's
	}
	vec2 p = mix(s, e, f) * px_per_unit;
	// Its height above the ground (a wall walk, as the men on it are drawn), from the firing point's to the landing point's, in world px.
	float hs = hs_dm * 0.1 * px_per_unit * 1024.0;
	float he = he_dm * 0.1 * px_per_unit * 1024.0;
	vec2 d = e - s;
	float ang = atan(d.y, d.x);
	float m = px_per_unit * 1024.0;
	// Arrow 0.9 m, javelin 1.6 m, bolt 2 m; width a fixed fraction.
	// Stone 0.9 m across, swelling to ~3x at the top of its arc.
	vec2 size = vec2(0.9, 0.12);
	float lift = 0.8;
	if (kind == 1) {
		size = vec2(1.6, 0.16);
		lift = 0.25;
	} else if (kind == 2) {
		size = vec2(2.0, 0.24);
		lift = 0.12;
	} else if (kind == 3) {
		size = vec2(0.9, 0.9);
		lift = 2.2;
	} else if (kind == 4) {
		size = vec2(0.45, 0.3);  // a sling bullet: small, a little drawn out along its flight
		lift = 0.8;
	} else if (kind == 5) {
		size = vec2(3.0, 0.3);  // a musket or pistol ball: a short pale streak, the ball at its head
		lift = 0.0;
	}
#ifdef OBLIQUE
	// The arc's height (world px): arrows and stones lobbed, bolts and javelins flatter.
	float hk = kind == 2 ? 0.03 : (kind == 1 ? 0.08 : (kind == 3 ? 0.28 : (kind == 5 ? 0.01 : 0.18)));
	float span = length(d) * px_per_unit;
	float h0 = hk * span * 4.0 * f * (1.0 - f);
	float f1 = min(f + 0.02, 1.0);
	float f0 = f1 - 0.02;
	// The shot flies a straight line through the air: the ground's lift under the shooter blended to the lift under the
	// target (the men stand on the ground at both ends), plus its own arc; the lift of the ground between does not enter.
	vec2 sp = s * px_per_unit;
	vec2 ep = e * px_per_unit;
	float l_s = ob_lift_px(sp);
	float l_e = ob_lift_px(ep);
	vec2 b0 = vec2(mix(sp.x, ep.x, f0), mix(sp.y, ep.y, f0) * OB_COS) - vec2(0.0, mix(l_s, l_e, f0) + (mix(hs, he, f0) + hk * span * 4.0 * f0 * (1.0 - f0)) * OB_SIN);
	vec2 b1 = vec2(mix(sp.x, ep.x, f1), mix(sp.y, ep.y, f1) * OB_COS) - vec2(0.0, mix(l_s, l_e, f1) + (mix(hs, he, f1) + hk * span * 4.0 * f1 * (1.0 - f1)) * OB_SIN);
	ang = atan(b1.y - b0.y, b1.x - b0.x);
	p = vec2(p.x, p.y * OB_COS) - vec2(0.0, mix(l_s, l_e, f) + (mix(hs, he, f) + h0) * OB_SIN);
	lift = 0.0;
#else
	// The top view: a missile above the ground (from or onto a wall) is drawn a little larger, as the arc's swell is.
	lift += 0.06 * mix(hs_dm, he_dm, f) * 0.1;
#endif
	size *= 1.0 + lift * sin(3.14159 * f);
	vec2 v = (uv - vec2(0.5)) * size * m;
	if (fire && kind < 3) {
		// The quad is a glowing head (at uv.x 0.8) and a trail behind it.
		float q = size.x * 3.2;
		float w = 0.6 * (1.0 + lift * sin(3.14159 * f));
		v = vec2((uv.x - 0.8) * q, (uv.y - 0.5) * w) * m;
	}
	float cs = cos(ang);
	float sn = sin(ang);
	vec3 tint = side == 0 ? vec3(0.75, 0.85, 1.0) : vec3(1.0, 0.82, 0.75);
	if (kind == 2) {
		tint = mix(tint, vec3(0.35, 0.25, 0.15), 0.55);
	} else if (kind == 5) {
		tint = vec3(0.92, 0.9, 0.84);
	} else if (kind >= 3) {
		tint = mix(tint, vec3(0.45, 0.43, 0.4), 0.8);
	}
	if (fire && kind >= 3) {
		tint = mix(tint, vec3(1.0, 0.55, 0.15), 0.55);
	}
	col = vec4(tint, 0.95);
	return vec2(v.x * cs - v.y * sn, v.x * sn + v.y * cs) + p;
}

void vertex() {
#ifdef CPU_FED
	float t0 = MODEL_MATRIX[1].x;
	float t1 = MODEL_MATRIX[1].y;
#else
	int i = slot_index(INSTANCE_CUSTOM);
	float t0 = float(fetch_int(4, i));
	float t1 = float(fetch_int(5, i));
#endif
	v_uv = UV;
	v_kind = 0.0;
	v_fire = 0.0;
	v_aspect = 1.0;
	if (t1 < 0.0 || now < t0 || now > t1 || t1 <= t0) {
		VERTEX = vec2(-100000.0);
		v_color = vec4(0.0);
	} else {
		float f = (now - t0) / (t1 - t0);
		vec4 col;
		int kind;
		bool fire = false;
#ifdef CPU_FED
		float fl = floor(INSTANCE_CUSTOM.x + 0.5);  // side + 2 x kind (+ 16: fire)
		if (fl >= 16.0) {
			fire = true;
			fl -= 16.0;
		}
		kind = int(floor(fl / 2.0));
		VERTEX = place(MODEL_MATRIX[3].xy, MODEL_MATRIX[0].xy, f, int(mod(fl, 2.0)), kind, fire, INSTANCE_CUSTOM.y, INSTANCE_CUSTOM.z, UV, col);
#else
		vec2 s = vec2(float(fetch_int(0, i)), float(fetch_int(1, i)));
		vec2 e = vec2(float(fetch_int(2, i)), float(fetch_int(3, i)));
		int flags = fetch_int(7, fetch_int(6, i));
		int side = flags - (flags / 2) * 2;
		kind = flags / 2 - (flags / 16) * 8;
		int ak = fetch_int(8, i);
		fire = ak >= 0 && mod(floor(fire_mask / exp2(float(ak)) + 0.001), 2.0) > 0.5;
		int hh = fetch_int(9, i);
		int hsi = hh - (hh / 1024) * 1024;
		VERTEX = place(s, e, f, side, kind, fire, float(hsi), float(hh / 1024), UV, col) - MODEL_MATRIX[3].xy;
#endif
		v_kind = float(kind);
		if (fire) {
			v_fire = 1.0;
			v_aspect = (kind == 1 ? 1.6 : (kind == 2 ? 2.0 : 0.9)) * 3.2 / 0.6;
		}
		v_color = col;
	}
}

void fragment() {
	if (v_kind > 4.5) {
		// A gunpowder ball: a dark dot at the head (uv.x 0.9) and a short pale streak fading behind it.
		float dx = (0.9 - v_uv.x) * 10.0;  // 3 m quad: units of 0.3 m
		float dy = (v_uv.y - 0.5) * 2.0;
		float ball = 1.0 - smoothstep(0.6, 1.0, length(vec2(dx, dy)));
		float t = clamp((0.9 - v_uv.x) / 0.9, 0.0, 1.0);
		float streak = (1.0 - smoothstep(0.0, 0.7, abs(dy))) * (1.0 - t) * step(v_uv.x, 0.9) * 0.55;
		vec3 c = mix(v_color.rgb, vec3(0.12, 0.1, 0.09), ball);
		COLOR = vec4(c, max(streak, ball) * v_color.a);
	} else if (v_kind > 2.5) {
		// Stone (and a sling bullet): a shaded ball with a dark rim.
		vec2 q = (v_uv - vec2(0.5)) * 2.0;
		float r = length(q);
		float a = 1.0 - smoothstep(0.85, 1.0, r);
		vec3 c = v_color.rgb * (1.1 - 0.5 * clamp(dot(q, vec2(0.6, 0.6)), 0.0, 1.0));
		if (r > 0.75) {
			c *= 0.45;
		}
		COLOR = vec4(c, v_color.a * a);
	} else if (v_fire > 0.5) {
		// Fire missile: a hot head and a flame tail fading to smoke.
		float dx = (v_uv.x - 0.8) * v_aspect;
		float dy = (v_uv.y - 0.5) * 2.0;
		float r = length(vec2(dx, dy));
		float glow = 1.0 - smoothstep(0.2, 1.0, r);
		float core = 1.0 - smoothstep(0.0, 0.5, r);
		float t = clamp((0.8 - v_uv.x) / 0.8, 0.0, 1.0);
		float across = abs(dy);
		float tail = (1.0 - smoothstep(0.0, 0.55 * (1.0 - t) + 0.05, across)) * (1.0 - t) * step(v_uv.x, 0.8);
		vec3 flame = mix(vec3(1.0, 0.55, 0.12), vec3(0.3, 0.27, 0.25), smoothstep(0.35, 0.9, t));
		vec3 c = mix(flame, vec3(1.0, 0.92, 0.55), core);
		float a = max(max(glow * 0.9, tail * 0.85), core);
		COLOR = vec4(c, a);
	} else {
		// A shaft with a darker head at the front.
		float across = abs(v_uv.y - 0.5) * 2.0;
		float a = 1.0 - smoothstep(0.35, 1.0, across);
		vec3 c = v_color.rgb;
		if (v_uv.x > 0.82) {
			c *= 0.35;
		}
		COLOR = vec4(c, v_color.a * a);
	}
}
