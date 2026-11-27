shader_type spatial;
// The 3D figures, the pilot (2026-11-19; game/figures3d.gd, docs/design/art_pipeline.md "3D figures: the pilot"): a man as a low-poly
// rigid-bone model in a MultiMesh, in place of his card. The instance buffer is the soldier layer's CPU-fed one as it is (12 floats a man,
// game/soldier_layer.gd STRIDE: the layout game/soldiers3d.gdshaderinc reads), a unit's rows copied out. Every vertex carries its slot
// (CUSTOM0.x: a bone, or a part whose visibility changes), its colour class (y: 0 the fixed colour in COLOR, 1 / 2 / 3 the faction's
// primary / secondary / accent) and a metal flag (z). The slot's rest-to-posed 3 x 4 for an action frame is three texels of the
// RGBAH texture `fig_tex` (x = slot * 3 + row, y = the frame's row), read with texelFetch in the vertex stage (WebGL2: the texture is
// RGBA16F, nearest, no filter needed). The model-space position and normal come in CUSTOM1 and UV / UV2 (the card shader's trick: with
// world_vertex_coords VERTEX arrives placed by the buffer row, which holds the man's data). Two frames are blended (the position, not the matrix) while an action cycles.
// The action and the frame are the card's own (soldiers3d.gdshaderinc, the vertex stage: copied, the same numbers, the animation set
// on: this model has every action), the ground the card's (the fine lift field), the light the town models' (town3d.gdshader: the same
// ambient, key, saturation, contrast, weather and the lamp's shadow), the palette the card's (pal_tex).
render_mode diffuse_lambert, specular_disabled, cull_back, world_vertex_coords;
stencil_mode write, compare_always, 1;   // (the ghost pass reads it: a man the depth test hid leaves it unset; game/figures3d.gd ghost_shader)
#define V3D
#include "res://game/board_view.gdshaderinc"
#include "res://game/weather.gdshaderinc"

uniform sampler2D fig_tex : filter_nearest, repeat_disable;
uniform sampler2D pal_tex : filter_nearest, repeat_disable;
uniform vec4 fig_act[24];       // [variant * 12 + action] = first row, count, fps, loop (idle walk attack death sidestep backstep rest crouch attack2 fall gallop)
uniform float fig_slots = 16.0;
uniform vec2 fig_sets = vec2(16.0, 52.0);   // the sprite set of variant 0, and of variant 1 (the melee twin)
uniform vec2 fig_kinds = vec2(1.0, 3.0);   // the kind of variant 0 and of variant 1 (the melee twin), as the cards' (soldiers3d.gdshaderinc ob_pilot: 1 musket, 2 bow, 0 other; a melee set 3)
uniform float fig_shade = 0.6;  // the shade side's depth, the edge line's, the legs', the whole figure's gain and its colour's strength
uniform float fig_line = 0.42;
uniform float fig_low = 0.8;
uniform float fig_gain = 0.92;
uniform float fig_sat = 1.22;
uniform float fig_mini = 0.0;   // 1: the painted miniature's brush (--figures-look=mini): two tones, a highlight from above, the edge line only where a form turns down or aside
uniform float fig_ol = 0.0;     // (the outline's pass, FIG_OUTLINE: game/figures3d.gd builds it from this file) how far the hull stands out (m)
uniform float fig_var = 1.0;    // 1: each man his own hair, skin, beard, plume, hat's set, height, build and wear (by his index); 0: all alike
uniform float fig_blend = 1.0;  // 0: the card's whole frames; 1: blend the two frames an action cycles between
uniform float fig_guard = 0.0;  // 1: a melee guard holds attack frame 0 between strikes (the pack unit stands with the weapon upright at rest), not the rest action
uniform float alpha = 1.0;
uniform float tiny_gain = 1.0;   // the last tier (FIG_TINY): the shade of the far figure's lit and shadowed sides and its ink, per key
uniform float own_side = -1.0;  // the ghost pass (FIG_GHOST): the viewer's side, the only men it draws
uniform float ghost_inset = 0.0; // ... how far its hull is drawn inside the figure's (m)
uniform float ghost_k = 0.35;   // ... its strength (game/view3d.gd GHOST_K, faded by the zoom)
uniform float px_per_unit = 0.01;
uniform float ppm = 10.0;
uniform float now = 0.0;
uniform float anim_on = 1.0;
uniform float amb = 0.66;
uniform float key = 0.55;
uniform float sat = 0.86;
uniform float contrast = 1.04;
uniform vec3 key_dir = vec3(-0.40, 0.77, -0.50);   // world, toward the light

const float OB_SIN_REF = 0.7660444431;   // the stored lifts' 40 degrees (BoardView.OBLIQUE_SIN)
const float DUEL_STRIKE = 2.0;
const bool DUEL_GUARD_REST = true;
// A man's own tones (the kit's PAINT vertices are white x their shade): the first of each is the kit's.
const vec3 HAIR[6] = {vec3(0.33, 0.2, 0.11), vec3(0.14, 0.11, 0.1), vec3(0.45, 0.26, 0.13), vec3(0.66, 0.5, 0.28), vec3(0.52, 0.24, 0.12), vec3(0.6, 0.58, 0.55)};
const vec3 SKIN[5] = {vec3(0.93, 0.7, 0.52), vec3(0.96, 0.76, 0.6), vec3(0.82, 0.58, 0.4), vec3(0.92, 0.62, 0.48), vec3(0.7, 0.48, 0.33)};

varying vec3 v_albedo;
varying vec4 v_tint;        // rgb added, a the keep factor
varying float v_cls;
varying float v_wear;       // the man's cloth, faded or fresh (a factor on the faction's colours)
varying float v_metal;
varying float v_pal;
varying vec3 w_nrm;
varying float v_h;          // the vertex's height over the man's feet (m)
varying vec2 v_pick;        // (PICK_DEBUG: the action and frame, tests/figures3d_test.gd)

vec4 fa(int variant, int a) {
	return fig_act[variant * 12 + a];
}

float fpick(int variant, int a) {
	return fa(variant, a).y;
}

void tint(inout vec3 add, inout float k, vec3 target, float amt) {
	add = add * (1.0 - amt) + target * amt;
	k *= 1.0 - amt;
}

struct SM {
	vec4 a;
	vec4 b;
	vec4 c;
};

SM slot_m(int slot, int row) {
	// (three texels: the slot's 3 x 4 rows)
	SM m;
	m.a = texelFetch(fig_tex, ivec2(slot * 3, row), 0);
	m.b = texelFetch(fig_tex, ivec2(slot * 3 + 1, row), 0);
	m.c = texelFetch(fig_tex, ivec2(slot * 3 + 2, row), 0);
	return m;
}

vec3 slot_apply(SM m, vec3 p) {
	vec4 q = vec4(p, 1.0);
	return vec3(dot(m.a, q), dot(m.b, q), dot(m.c, q));
}

vec3 slot_rot(SM m, vec3 n) {
	return vec3(dot(m.a.xyz, n), dot(m.b.xyz, n), dot(m.c.xyz, n));
}

void vertex() {
	float sbw = floor(MODEL_MATRIX[1].y + 0.5);   // state + 16 x hd
	float hdw = floor(sbw / 16.0);
	int hd = int(hdw);
	int st = int(sbw - hdw * 16.0);
	vec2 cur = MODEL_MATRIX[3].xy;
	vec2 prv = MODEL_MATRIX[0].xy;
	float facing = MODEL_MATRIX[1].x;
	float spx = floor(MODEL_MATRIX[0].z + 0.5);   // sprite + 16 x his height (dm)
	float ext_m = floor(spx / 16.0) * 0.1;
	float fl = floor(MODEL_MATRIX[1].z + 0.5);    // side + 2 selected + 4 under fire + 8 shooting + 16 fired + 32 gun
	bool sel = mod(floor(fl / 2.0), 2.0) > 0.5;
	bool fire = mod(floor(fl / 4.0), 2.0) > 0.5;
	bool shoot = mod(floor(fl / 8.0), 2.0) > 0.5;
	bool fired = mod(floor(fl / 16.0), 2.0) > 0.5;
	bool gun = mod(floor(fl / 32.0), 2.0) > 0.5;
	float crc = st == 0 ? mod(floor(fl / 64.0), 4.0) : 0.0;
	float cage = mod(floor(fl / 256.0), 8.0);
	float lk = floor(MODEL_MATRIX[2].z + 0.5);    // sprite set + 64 x palette
	int set = int(mod(lk, 64.0));
	int pal = int(floor(lk / 64.0));
	float idx_raw = MODEL_MATRIX[3].z;             // the man's index + 262144 x his kneel code (soldier_layer.gd kneel_at, 0 none)
	float kcd = floor(idx_raw / 262144.0);
	float idx = idx_raw - kcd * 262144.0;
	int variant = float(set) == fig_sets.y ? 1 : 0;
	float kind = variant == 1 ? fig_kinds.y : fig_kinds.x;
	v_albedo = COLOR.rgb;
	// variety (fig3d_kit.py: CUSTOM0.w = paint + 4 x group + 32 on the hat), a few fractions of the man's index
	float vw = floor(CUSTOM0.w + 0.5);
	int vpaint = int(mod(vw, 4.0));
	int vgrp = int(mod(floor(vw / 4.0), 8.0));
	bool vhat = mod(floor(vw / 32.0), 2.0) > 0.5;
	bool vthin = vw >= 64.0;      // (a thin piece: a weapon, a strap, a flash: the outline's pass draws a hairline round it, not its full line)
	bool var_on = fig_var > 0.5;
	float r1 = fract(idx * 0.7548777 + 0.31);
	float r2 = fract(idx * 0.5698403 + 0.17);
	float r3 = fract(idx * 0.4142136 + 0.53);
	float r4 = fract(idx * 0.2360680 + 0.71);
	float r5 = fract(idx * 0.8660254 + 0.07);
	bool vgone = false;
	if (!var_on && vgrp >= 5 && vgrp <= 6) { vgone = true; }   // (variety off: the first alternative)
	v_wear = 1.0;
	if (vpaint == 1) {
		v_albedo *= HAIR[var_on ? int(r1 * 5.999) : 0];
	} else if (vpaint == 2) {
		v_albedo *= SKIN[var_on ? int(r2 * 4.999) : 0];
	}
	if (var_on) {
		v_wear = mix(0.84, 1.05, r3);
		// a beard on half the men, a moustache on three in four (always under a beard), a plume on two in three
		vgone = (vgrp == 1 && r4 < 0.5) || (vgrp == 2 && r4 < 0.5 && r5 < 0.5) || (vgrp == 3 && r5 > 0.66);
		// groups 4 to 6 are three alternatives (a levy's assorted hats): each man shows one
		if (vgrp >= 4 && vgrp <= 6) { vgone = int(r1 * 2.999) != vgrp - 4; }
	}
	v_cls = CUSTOM0.y;
	v_metal = CUSTOM0.z;
	v_pal = float(pal);
	v_tint = vec4(0.0, 0.0, 0.0, 1.0);
	w_nrm = vec3(0.0, 1.0, 0.0);
	v_h = 1.0;
	v_pick = vec2(-1.0);
	if (st == 4) { prv = cur; }   // (a body lies where he fell)
	vec2 pw = mix(prv, cur, alpha) * px_per_unit;   // world px
	int sinkc = st == 4 ? hd - (hd / 64) * 64 : 0;
	float dagec = st == 4 ? float(hd / 64) : 0.0;
	bool melk = dagec >= 1024.0;
	if (melk) { dagec -= 1024.0; }
	float deadfade = (st == 4 && sinkc > 0) ? float(sinkc) / 32.0 : 1.0;
	float gy = ob_lift_px(pw) / (ppm * OB_SIN_REF) + ext_m - (1.0 - deadfade) * 0.4;
	vec3 feet = vec3(pw.x / ppm, gy, pw.y / ppm);
#ifdef FIG_GHOST
	bool gskip = mod(fl, 2.0) != own_side || st >= 4;   // (the ghost: the viewer's living men only, as the cards' ghost)
#else
	bool gskip = false;
#endif
	if (st == 5 || gskip || (float(set) != fig_sets.x && float(set) != fig_sets.y)) {
		VERTEX = vec3(0.0, -10000.0, 0.0);
	} else {
		vec2 vel = cur - prv;
		float moved = length(vel);
		int act = 0;
		float pick = 0.0;
		float fix = -1.0;
		if (st >= 6) {
			if (st == 7) { act = 3; pick = -1.0; }
			else if (st >= 9) { act = 2; fix = float(st - 9); }
			else if (st == 6 && moved >= 20.0) { act = 1; }
		} else if (st == 4) {
			act = 3;
			pick = -1.0;
		} else if (st == 3) {
			act = 3;
			pick = 1.0;
		} else if (st == 1 || (shoot && moved < 20.0)) {
			act = 2;
		} else if (st == 2 || moved >= 20.0) {
			act = 1;
		}
		float yaw = facing;
		if (hd > 0 && st == 0) {
			int hh = hd - 1;
			int stp = hh / 1024;
			yaw = float(hh - stp * 1024) - float(stp - 64) * (1.0 - alpha);
		}
		float ang = yaw * (6.2831853 / 1024.0);
		float rate = st == 2 ? 1.6 : 1.0;
		float rev = 1.0;
		if (act == 1 && st == 0) {
			vec2 fwd = vec2(cos(ang), sin(ang));
			float along = dot(vel, fwd);
			if (along < -0.5 * moved) {
				rate = 0.5;
				rev = -1.0;
			} else if (along < 0.5 * moved) {
				rate = 0.7;
			}
		}
		// The animation pilot's rules (soldiers3d.gdshaderinc, the same lines): rest, crouch, attack2 and fall, the counts this model has.
		vec4 pc = vec4(fpick(variant, 6), fpick(variant, 7), fpick(variant, 8), fpick(variant, 9));
		float pfix = -1.0;
		float phs = fract(idx * 0.6180339);
		bool kneel = false;
		float dage = (st == 4 && dagec > 0.5) ? mod(now - (dagec - 1.0), 1000.0) : 99.0;
		bool cycle = false;
		if (anim_on > 0.5) {
			if (st == 1 && hd > 0) {
				float hh = hdw - 1.0;
				float dinr = mod(hh, 2.0);
				float dsec = mod(floor(hh / 2.0), 2.0);
				float dtn = mod(floor(hh / 4.0), 64.0);
				float dtl = mod(floor(hh / 256.0), 64.0);
				float ft = 10.0 / fa(variant, 8).z;
				bool alt = pc.z > 0.5;
				float na = fpick(variant, 2);
				float an = mod(now - dtn + 32.0, 64.0) - 32.0;
				float al = mod(now - dtl + 32.0, 64.0) - 32.0;
				bool gunk = gun && kind < 2.5;
				bool sec_n = alt && (gunk || dsec > 0.5);
				bool sec_l = alt && (gunk || dsec < 0.5);
				float fn = floor(an / ft + DUEL_STRIKE + 0.5);
				float fl2 = floor(al / ft + DUEL_STRIKE + 0.5);
				float chosen = -1.0;
				bool sec = false;
				if (dinr > 0.5 && fn >= 0.0 && fn < (sec_n ? pc.z : na)) {
					chosen = fn;
					sec = sec_n;
				} else if (dinr > 0.5 && fl2 >= 0.0 && fl2 < (sec_l ? pc.z : na)) {
					chosen = fl2;
					sec = sec_l;
				}
				if (chosen >= 0.0) {
					act = sec ? 8 : 2;
					pfix = chosen;
				} else if (dinr < 0.5 && moved >= 20.0) {
					act = 1;
				} else if (DUEL_GUARD_REST && fig_guard < 0.5 && pc.x > 0.5) {
					act = 6;
				} else {
					act = 2;
					pfix = 0.0;
				}
			} else if (st == 0 && kcd > 0.5 && pc.y > 0.5 && moved < 20.0) {
				// A man at a low wall reloading (soldier_layer.gd kneel_at; no shade: it is not under fire): code 1-5 the going-down
				// frames by the ticks since he went down (5 held: frames 2-3), 6 the rise (frame 1), 7 its last tick (frame 0).
				kneel = true;
				if (kcd > 6.5) {
					act = 7;
					pfix = 0.0;
				} else if (kcd > 5.5) {
					act = 7;
					pfix = 1.0;
				} else {
					float kdown = kcd >= 5.0 ? 99.0 : kcd - 1.0 + alpha - 2.0 * phs;
					if (kdown < 0.0) {
						if (pc.x > 0.5) { act = 6; }
						pfix = -1.0;
					} else {
						act = 7;
						pfix = kdown * 0.6 < 2.0 ? floor(kdown * 0.6) : 2.0 + mod(floor(now * 0.1 * 1.5 + phs * 2.0), 2.0);
					}
				}
			} else if (st == 0 && act == 0 && crc > 0.5 && pc.y > 0.5) {
				float down = cage >= 4.0 ? 99.0 : cage + alpha - 2.0 * phs;
				kneel = true;
				if (down < 0.0) {
					if (pc.x > 0.5) { act = 6; }
					pfix = -1.0;
				} else {
					act = 7;
					pfix = down * 0.6 < 2.0 ? floor(down * 0.6) : 2.0 + mod(floor(now * 0.1 * 1.5 + phs * 2.0), 2.0);
				}
			} else if (st == 0 && act == 0 && pc.x > 0.5) {
				act = 6;
			} else if (act == 2 && pc.z > 0.5 && (st == 0 || st == 1)) {
				float ucyc = floor((now * 0.1 * 9.0 * (st == 2 ? 1.6 : 1.0) + phs * 4.0) / 4.0);
				if (st == 0 && kind > 0.5 && kind < 2.5) {
					float per = kind < 1.5 ? 36.0 : 24.0;
					float cut = kind < 1.5 ? 0.4 : 0.45;
					float u = fract(now / per + phs);
					if (u < cut) {
						act = 8;
						pfix = min(floor(u / cut * 4.0), 3.0);
					} else if (kind > 1.5) {
						pfix = min(floor((u - cut) / (1.0 - cut) * 4.0), 3.0);
					}
				} else if (mod(ucyc + floor(fract(idx * 0.7548777) * 2.0), 2.0) > 0.5) {
					act = 8;
				}
			}
			if (st == 4) {
				if (pc.w > 0.5 && !melk && mod(floor(idx + 0.5), 2.0) < 0.5) {
					act = 9;
					pfix = dagec > 0.5 ? min(floor(dage * 0.8), pc.w - 1.0) : pc.w - 1.0;
					pick = 0.0;
				} else if (dagec > 0.5) {
					pfix = min(floor(dage * 0.6), 2.0);
					pick = 0.0;
				}
			}
		}
		vec4 ad = fa(variant, act);
		float n = ad.y;
		if (n < 0.5) {   // (an action this model lacks: stand)
			act = 0;
			ad = fa(variant, 0);
			n = ad.y;
		}
		if (act == 9) {
			float sh = 0.5 * clamp(dage * 0.8 / 5.0, 0.0, 1.0);
			feet.x -= cos(yaw * (6.2831853 / 1024.0)) * sh;
			feet.z -= sin(yaw * (6.2831853 / 1024.0)) * sh;
		}
		float fr = 0.0;
		float fr2 = -1.0;     // the frame blended in, < 0 none
		float tb = 0.0;
		if (pfix >= 0.0) {
			fr = min(pfix, n - 1.0);
		} else if (fix >= 0.0) {
			fr = min(fix, n - 1.0);
		} else if (pick < 0.0) {
			fr = n - 1.0;
		} else if (act == 3) {
			fr = min(pick, n - 1.0);
		} else if (anim_on > 0.5) {
			float phase = phs;
			if (act == 2 && gun && n > 3.0) {
				float cg = floor(now * 0.1 * ad.z * 0.35 + phase * 3.0);
				float q = mod(cg, 3.0);
				fr = fired ? 1.0 : (q < 0.5 ? 0.0 : q + 1.0);
			} else {
				float cf = now * 0.1 * ad.z * rate + phase * n;
				float cyc = floor(cf);
				fr = mod(rev < 0.0 ? n - 1.0 - cyc : cyc, n);
				if (n > 1.5 && ad.w > 0.5 && fig_blend > 0.5) {
					tb = cf - cyc;
					fr2 = mod(rev < 0.0 ? fr - 1.0 + n : fr + 1.0, n);
				}
			}
		}
		v_pick = vec2(float(act), fr);
		int slot = int(CUSTOM0.x + 0.5);
		int row = int(ad.x + fr + 0.5);
		SM m0 = slot_m(slot, row);
		vec3 rest = CUSTOM1.xyz;       // (world_vertex_coords hands VERTEX and NORMAL in already placed by the buffer row: the rest-space
		vec3 rnrm = vec3(UV, UV2.x);   // position and normal ride in CUSTOM1 and UV / UV2, tools/sprites/figures3d_res.gd)
		if (vhat && var_on) {
			// each man's hat sits his own way: turned a little, pushed back or pulled down, cocked to a side
			vec3 hc = vec3(-0.01, 0.0, 1.76);
			float ya = (r1 - 0.5) * 0.44;
			float pa = (r3 - 0.5) * 0.2;
			float ra = (r5 - 0.5) * 0.18;
			vec3 q = rest - hc;
			q = vec3(q.x * cos(ya) - q.y * sin(ya), q.x * sin(ya) + q.y * cos(ya), q.z);
			q = vec3(q.x * cos(pa) + q.z * sin(pa), q.y, -q.x * sin(pa) + q.z * cos(pa));
			q = vec3(q.x, q.y * cos(ra) - q.z * sin(ra), q.y * sin(ra) + q.z * cos(ra));
			rest = hc + q;
			vec3 qn = rnrm;
			qn = vec3(qn.x * cos(ya) - qn.y * sin(ya), qn.x * sin(ya) + qn.y * cos(ya), qn.z);
			qn = vec3(qn.x * cos(pa) + qn.z * sin(pa), qn.y, -qn.x * sin(pa) + qn.z * cos(pa));
			rnrm = vec3(qn.x, qn.y * cos(ra) - qn.z * sin(ra), qn.y * sin(ra) + qn.z * cos(ra));
		}
		vec3 p = slot_apply(m0, rest);
		vec3 nl = slot_rot(m0, rnrm);
		if (fr2 >= 0.0) {
			SM m1 = slot_m(slot, int(ad.x + fr2 + 0.5));
			p = mix(p, slot_apply(m1, rest), tb);
			nl = normalize(mix(nl, slot_rot(m1, rnrm), tb));
		}
		// the model's frame (x forward, y left, z up) to the world's (x east, y up, z south: his left is -z), turned to his facing
		float cs = cos(ang);
		float sn = sin(ang);
		if (var_on) {
			// tall men and short, lean and stout (about his feet: the piece and the hat go with him)
			p.z *= mix(0.95, 1.05, r2);
			p.xy *= mix(0.95, 1.07, r4);
		}
		if (vgone) {
			p = vec3(0.0, 0.0, 1.0);
		}
		vec3 g = vec3(p.x, p.z, -p.y);
		vec3 gn = vec3(nl.x, nl.z, -nl.y);
		vec3 wo = vec3(g.x * cs - g.z * sn, g.y, g.x * sn + g.z * cs);
		w_nrm = vec3(gn.x * cs - gn.z * sn, gn.y, gn.x * sn + gn.z * cs);
		VERTEX = feet + wo;
#ifdef FIG_OUTLINE
		VERTEX += normalize(w_nrm) * fig_ol * (vthin ? 0.25 : 1.0);
#endif
#ifdef FIG_GHOST
		VERTEX -= normalize(w_nrm) * ghost_inset;   // (the far mesh under a nearer tier: its silhouette drawn a little inside the men's)
#endif
		NORMAL = w_nrm;
		v_h = g.y;
		// the card's tints (soldiers3d.gdshaderinc): routing, dying, under fire, selected, the kneel's shade
		vec3 add = vec3(0.0);
		float k = 1.0;
		bool dead = st == 4 || st == 7 || st == 8;
		if (st == 8) {
			tint(add, k, vec3(0.24, 0.2, 0.16), 0.25);
		} else if (dead) {
			tint(add, k, vec3(0.22, 0.19, 0.16), 0.4 * clamp(dage / 6.0, 0.0, 1.0));
		} else {
			if (st == 2) { tint(add, k, vec3(1.0, 0.95, 0.5), 0.3); }
			else if (st == 3) { tint(add, k, vec3(0.1), 0.3); }
			if (fire) { tint(add, k, vec3(1.0, 0.7, 0.3), 0.15); }
			if (sel) { tint(add, k, vec3(1.0), 0.35); }
			if (crc > 0.5) { k *= crc > 1.5 ? 0.8 : 0.9; }
		}
		v_tint = vec4(add, k);
	}
}

void fragment() {
#ifdef PICK_DEBUG
	// (the card shader's PICK_DEBUG colours: (action + 0.5) / 16 in red, (frame + 0.5) / 16 in green, blue 1)
	ALBEDO = vec3(0.0);
	EMISSION = vec3((v_pick.x + 0.5) / 16.0, (v_pick.y + 0.5) / 16.0, 1.0);
#else
#ifdef FIG_GHOST
	// the cards' ghost's look (soldiers3d.gdshaderinc GHOST): the faction's primary colour, lifted a little, flat, at ghost_k
	ALBEDO = mix(texelFetch(pal_tex, ivec2(0, int(v_pal + 0.5)), 0).rgb, vec3(1.0), 0.18);
	ALPHA = ghost_k;
#elif defined(FIG_OUTLINE)
	// the dark line round the figure: the hull's back faces, pushed out along the normals
	ALBEDO = vec3(0.1, 0.07, 0.055);
#else
	vec3 col = v_albedo;
	int ci = int(v_cls + 0.5);
	if (ci > 0) {
		col = texelFetch(pal_tex, ivec2(ci - 1, int(v_pal + 0.5)), 0).rgb * v_albedo * v_wear;   // (the vertex colour of a class part is its painted shade)
	}
	col = col * v_tint.a + v_tint.rgb;
	vec3 N = normalize(w_nrm);
	vec3 L = normalize(key_dir);
	float diff = clamp(dot(N, L) * 0.5 + 0.5, 0.0, 1.0);
	float hemi = 0.5 + 0.5 * N.y;
	float lf = (amb * (0.7 + 0.3 * hemi) + key * diff) / (amb + key * (0.5 + 0.5 * L.y));
	lf = 0.25 + 0.75 * lf;
	// The painted miniature (the main session's look pass, 2026-11-19): a deeper shade on the side away from the lamp, a dark
	// line where a form turns from the eye (the black-lining the sprites carry), the legs in the figure's own shade.
	float shade = mix(fig_shade, 1.0, smoothstep(0.3, 0.8, diff));
	float edge = 1.0 - abs(dot(normalize(NORMAL), normalize(VIEW)));
	float line = mix(1.0, fig_line, smoothstep(0.6, 0.93, edge));
	float low = mix(fig_low, 1.0, smoothstep(0.0, 0.9, v_h));
	float hi = 0.0;
	if (fig_mini > 0.5) {
		// a base coat and a shade with a narrow turn between them, as a brush leaves it; a highlight on what faces up; the dark
		// line kept for forms that turn down or aside, a light catch where they turn up
		float tone = smoothstep(0.43, 0.57, diff);
		lf = (amb * 0.93 + key * mix(0.28, 0.86, tone)) / (amb + key * (0.5 + 0.5 * L.y));
		lf = 0.25 + 0.75 * lf;
		shade = mix(fig_shade * 0.92, 1.04, tone);
		float up = smoothstep(0.15, 0.65, N.y);
		line = mix(1.0, fig_line, smoothstep(0.6, 0.93, edge) * (1.0 - up));
		hi = 0.55 * smoothstep(0.5, 0.82, N.y) + 0.5 * smoothstep(0.55, 0.9, edge) * up;
	}
	col *= lf * shade * line * low * fig_gain;
#ifdef FIG_TINY
	col *= tiny_gain;
#endif
	col = mix(col, col * 1.25 + vec3(0.05), clamp(hi, 0.0, 1.0));
	col = mix(col, vec3(1.0), 0.16 * v_metal * smoothstep(0.55, 0.9, diff));   // (the paint's varnish on the metal, a lift, no lobe)
	float lum = dot(col, vec3(0.3, 0.59, 0.11));
	col = mix(vec3(lum), col, sat * fig_sat);
	col = (col - 0.5) * contrast + 0.5;
	ALBEDO = clamp(col, 0.0, 1.0);
#endif
#endif
}

// The lamp adds only its shadows (as the town models: lit 1.0, in shadow 0.71) and the muzzle flash's point light its share.
#ifndef FIG_GHOST
void light() {
	float att = mix(1.0, ATTENUATION, smoothstep(0.0, 0.25, dot(NORMAL, LIGHT)));
	float reach = LIGHT_IS_DIRECTIONAL ? 1.0 : smoothstep(0.0, 0.04, ATTENUATION);
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * (0.45 + 0.29 * att) * reach;
}
#endif
