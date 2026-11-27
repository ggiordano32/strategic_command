// Texture-unit budget: at most 14 sampler uniforms with the includes in a spatial shader (phones give 16 units, Godot takes some); this one is at 14; tests/shader_budget_test.gd.
// The 3D battle view's men (game/view3d.gd, docs/design/art_pipeline.md "The 3D battle view, step one"): every man a painted
// card standing on the board at his feet, facing the camera, cut from the oblique sheets (game/sprite_ob.gd), his sheet direction
// picked against the camera's yaw (the sheets' contract: 8 directions relative to the camera, the key light in camera space, so a
// figure seen from a turned camera is the same figure turned the other way: `cam_yaw` added on soldiers.gdshaderinc's one line).
// The action, frame, tints and palette are soldiers.gdshaderinc's oblique branch (place_ob, atlas_frame, place: copied here, the
// same numbers); an action the set has no upright frames for (the stand-in's death) lies on the board as the top-down sprite.
//
// Data: one MultiMesh (TRANSFORM_3D, no custom data) whose buffer is the soldier layer's CPU-fed buffer as it is (12 floats a man,
// game/soldier_layer.gd STRIDE): the 2D layout's first 8 floats land where the 3D transform's do (MODEL_MATRIX [3].xy current
// position, [0].xy previous, [1].x facing, [1].y state + 16 x heading code) and its custom data (sprite + 16 x height dm, flags,
// sprite set + 64 x palette, index) in the transform's third row ([0..3].z), read back here; no texture is read in the vertex stage
// for the data. The ground height: the fine lift field (one texture read in the vertex stage, soldiers3d.gdshader) or the coarse
// grid's uniforms (`#define CPU_FED`, soldiers3d_cpu.gdshader: the compatible path, the board mesh then the same grid).
// Depth sorts men, houses, walls and trees (no per-tick order, no occluder, no ghosts behind walls): the card is moved toward the
// camera along the view (its screen place unchanged) just enough that the sheet's part below the feet clears the ground in front.
// Unshaded (the light is painted in), alpha-cut so it writes depth and casts a shadow. The world lamp (2026-11-06): in the shadow
// pass (the view is not the camera's) the card stands upright at the feet facing the lamp, so a man's shadow is the same at every
// yaw (a card in the camera's plane leans back and its shadow grew and shrank as the table turned); and the paint's highlight is
// on the camera's left, so with the table turned the card is shaded across (side_k: the side toward the lamp lighter, the side
// away darker, 0 at the opening yaw). `BASES` (soldier_bases3d.gdshader): the round flocked base with the faction's rim, flat on the board.
#define V3D
#include "res://game/board_view.gdshaderinc"
#include "res://game/fx_light3d.gdshaderinc"
#ifndef CPU_FED
#define CPU_FED   // (after board_view: the fine variant keeps its texture; the frame table is always the constants)
#endif
#include "res://game/sprite_frames.gdshaderinc"

uniform sampler2D ob_shade : filter_linear_mipmap, repeat_disable;
uniform sampler2D ob_mask : filter_linear_mipmap, repeat_disable;
uniform sampler2D ob_tab : filter_nearest, repeat_disable;
uniform vec4 ob_cell[64];
uniform vec4 ob_cell2[16];   // the animation pilot's counts (game/sprite_ob.gd cells2): set -> [set / 4][set % 4], 4 bits an action
uniform vec2 ob_sheet = vec2(1024.0, 1024.0);   // page 0 (game/sprite_pages_ob.gdshaderinc: page 1)
#include "res://game/sprite_pages_ob.gdshaderinc"
uniform float ob_maxf = 8.0;
uniform float sheet_ppm = 24.0;       // sheet px per metre (SpriteOb.ppm)
uniform float ppm = 10.0;             // world px per metre
uniform float alpha = 1.0;
uniform float px_per_unit = 0.01;
uniform float now = 0.0;
uniform float anim_on = 1.0;
uniform vec3 color_side0 = vec3(0.35, 0.6, 1.0);
uniform vec3 color_side1 = vec3(1.0, 0.36, 0.28);
uniform sampler2D atlas_shade : filter_linear_mipmap, repeat_disable;
uniform sampler2D atlas_mask : filter_linear_mipmap, repeat_disable;
uniform sampler2D pal_tex : filter_nearest, repeat_disable;
uniform sampler2D proc_tex : filter_linear, repeat_disable;   // the procedural sprites (soldier_layer.gd _make_atlas)
uniform vec3 cam_r = vec3(1.0, 0.0, 0.0);
uniform vec3 cam_u = vec3(0.0, 0.766, -0.643);
uniform vec3 cam_b = vec3(0.0, 0.643, 0.766);
uniform float cam_yaw = 0.0;
uniform float side_k = 0.0;           // view3d.gd SIDE_K turned by the camera's yaw against the lamp's
uniform float low = 0.0;
uniform float own_side = -1.0;        // the ghost pass (GHOST): the viewer's side, the only men it draws
uniform float ghost_k = 0.35;         // ... its strength (view3d.gd GHOST_K, faded by the zoom)
uniform ivec4 fig_hide = ivec4(0);   // sprite sets drawn as 3D figures instead (game/figures3d.gd): their cards are skipped here. A bit mask, 24 bits a lane: set s is hidden when bit (s % 24) of lane (s / 24) is 1 (sets 0..95)

const int SPRITES = 12;
const float CELL_X0 = -1.6;
const float CELL_W = 6.0;
const float CELL_Y0 = -1.25;
const float CELL_H = 2.5;
const float OB_SIN_REF = 0.7660444431;   // the stored lifts' 40 degrees (BoardView.OBLIQUE_SIN)

varying vec4 v_color;
varying vec4 v_look;
varying vec4 v_ob;
varying vec4 v_b;
varying vec2 v_c;
varying float v_seed;
varying float v_side;

vec4 sprite_rect(int spr) {
	if (spr == 0) { return vec4(-0.6, 0.85, -0.6, 0.6); }
	if (spr == 1) { return vec4(-0.6, 2.35, -0.6, 0.6); }
	if (spr == 2) { return vec4(-0.75, 4.45, -0.6, 0.6); }
	if (spr == 3) { return vec4(-0.6, 0.75, -0.62, 0.62); }
	if (spr == 4) { return vec4(-0.6, 1.5, -0.62, 0.62); }
	if (spr == 5) { return vec4(-1.45, 1.7, -0.62, 0.62); }
	if (spr == 6) { return vec4(-0.55, 0.6, -0.55, 0.55); }
	if (spr == 7) { return vec4(-1.2, 1.45, -1.05, 1.05); }
	if (spr == 9) { return vec4(-1.55, 1.95, -0.62, 0.62); }
	if (spr == 10) { return vec4(-1.6, 2.55, -1.25, 1.25); }
	if (spr == 11) { return vec4(-0.6, 0.65, -0.3, 0.3); }
	return vec4(-1.6, 1.75, -1.0, 1.0);
}

void tint(inout vec3 add, inout float k, vec3 target, float amt) {
	add = add * (1.0 - amt) + target * amt;
	k *= 1.0 - amt;
}

// The animation pilot's actions (game/sprite_ob.gd): 6 rest (looping easy stance), 7 crouch (0-1 going down, 2-3 held), 8 attack2
// (a second attack; a musket's loading, a bow's nocking), 9 fall (a forward fall). Their fps (spec.json actions).
float ob_fps(int a) {
	if (a == 6) { return 4.0; }
	if (a == 7) { return 6.0; }
	if (a == 8) { return 9.0; }
	if (a == 9) { return 8.0; }
	if (a == 10) { return 11.0; }
	return action_fps(a);
}

// The pilot's frame counts of a set: x rest, y crouch, z attack2, w fall; and the set's kind (1 musket, 2 bow, 0 other).
vec4 ob_pilot(int set, out float kind, out float gal) {
	int q = set / 4;
	float p = set > 0 ? ob_cell2[q][set - q * 4] : 0.0;
	gal = mod(floor(p / 65536.0), 16.0);
	kind = mod(floor(p / 1048576.0), 16.0);
	return vec4(mod(p, 16.0), mod(floor(p / 16.0), 16.0), mod(floor(p / 256.0), 16.0), mod(floor(p / 4096.0), 16.0));
}

float ob_count(float packed, int a) {
	float d = 1.0;
	if (a == 1) { d = 16.0; }
	if (a == 2) { d = 256.0; }
	if (a == 3) { d = 4096.0; }
	if (a == 4) { d = 65536.0; }
	if (a == 5) { d = 1048576.0; }
	return mod(floor(packed / d), 16.0);
}

// The melee sets (game/side_view.gd) have no top-down frames: the flat stand-in draws the base set's. Ids 50..56 (atlas.sets order,
// tools/sprites/spec.json; the top-down sheet has 49 sets) -> the base set's id.
const int TD_SETS = 49;
int td_set(int set) {
	if (set <= TD_SETS) { return set; }
	if (set == 50) { return 17; }
	if (set == 51) { return 3; }
	if (set == 52) { return 16; }
	if (set == 53) { return 35; }
	if (set == 54) { return 27; }
	if (set == 55) { return 37; }
	return 22;
}

// The top-down atlas frame (soldiers.gdshaderinc atlas_frame): uv in -> atlas uv out, lp = the quad corner in metres.
void atlas_frame(int set, int st, vec2 vel, float ang, bool shoot, bool fired, bool gun, float idx, inout vec2 uv, out vec2 lp) {
	set = td_set(set);
	float moved = length(vel);
	int act = 0;
	float pick = 0.0;
	float fix = -1.0;
	if (st >= 6) {
		if (st == 7) {
			act = 3;
			pick = -1.0;
		} else if (st >= 9) {
			act = 2;
			fix = float(st - 9);
		} else if (st == 6 && moved >= 20.0) {
			act = 1;
		}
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
	int k = ((set - 1) * ACTIONS + act) * 2;
	vec4 a = frame_entry(k);
	vec4 b = frame_entry(k + 1);
	float n = b.w;
	float fr = 0.0;
	if (fix >= 0.0) {
		fr = min(fix, n - 1.0);
	} else if (pick < 0.0) {
		fr = n - 1.0;
	} else if (act == 3) {
		fr = min(pick, n - 1.0);
	} else if (anim_on > 0.5) {
		float phase = fract(idx * 0.6180339);
		float cyc = floor(now * 0.1 * action_fps(act) + phase * n);
		fr = mod(cyc, n);
	}
	vec2 px = vec2(uv.x * a.z, uv.y * a.w);
	lp = (px - b.xy) / 24.0;
	uv = (vec2(a.x + fr * b.z, a.y) + px) / ATLAS_SIZE;
}

// The flat stand-in (soldiers.gdshaderinc place): the top-down sprite lying on the ground, world px.
vec2 place_flat(vec2 p, float ang, int st, int spr, int set, int side, bool sel, bool fire, bool shoot, bool fired, bool gun,
		float idx, vec2 vel, int pal, float deadfade, inout vec2 uv, out vec4 col, out vec4 look) {
	vec4 r = sprite_rect(spr);
	bool engine = st >= 6;
	bool dead = st == 4 || st == 7 || st == 8;
	vec3 base = side == 0 ? color_side0 : color_side1;
	look = vec4(0.0);
	vec2 lp;
	if (set > 0) {
		atlas_frame(set, st, vel, ang, shoot, fired, gun, idx, uv, lp);
	} else {
		lp = vec2(mix(r.x, r.y, uv.x), mix(r.z, r.w, uv.y));
		uv = vec2((float(spr) + (lp.x - CELL_X0) / CELL_W) / float(SPRITES), (lp.y - CELL_Y0) / CELL_H);
	}
	vec2 v = lp * ppm;
	if (set > 0) {
		vec3 add = vec3(0.0);
		float k = 1.0;
		float a = 1.0;
		if (st == 8) {
			tint(add, k, vec3(0.24, 0.2, 0.16), 0.25);
		} else if (dead) {
			tint(add, k, vec3(0.22, 0.19, 0.16), 0.4);
			a = 0.9 * deadfade;
		} else {
			if (st == 2) { tint(add, k, vec3(1.0, 0.95, 0.5), 0.3); }
			else if (st == 3) { tint(add, k, vec3(0.1), 0.3); }
			if (fire) { tint(add, k, vec3(1.0, 0.7, 0.3), 0.15); }
			if (sel) { tint(add, k, vec3(1.0), 0.35); }
		}
		col = vec4(add, a);
		look = vec4(1.0, float(pal), k, 0.0);
	} else if (engine) {
		vec3 c = mix(vec3(0.85, 0.72, 0.52), base, 0.3);
		if (dead) { c = mix(c, vec3(0.15, 0.12, 0.1), 0.7); } else if (sel) { c = mix(c, vec3(1.0), 0.35); }
		col = vec4(c, 1.0);
	} else if (dead) {
		v *= vec2(0.8, 0.55);
		col = vec4(mix(base, vec3(0.22, 0.16, 0.12), 0.75), 0.75 * deadfade);
	} else {
		vec3 c = base;
		if (st == 1) { c = mix(c, vec3(1.0), 0.15); }
		else if (st == 2) { c = mix(c, vec3(1.0, 0.95, 0.5), 0.55); }
		else if (st == 3) { c = mix(c, vec3(0.1), 0.45); ang += 1.5708; v *= 0.85; }
		if (fire) { c = mix(c, vec3(1.0, 0.7, 0.3), 0.2); }
		if (sel) { c = mix(c, vec3(1.0), 0.45); }
		col = vec4(c, 1.0);
	}
	float cs = cos(ang);
	float sn = sin(ang);
	return vec2(v.x * cs - v.y * sn, v.x * sn + v.y * cs) + p;
}

// The base radius in metres by sprite (soldier_bases.gdshaderinc).
float base_radius(int spr) {
	if (spr == 11) { return 0.36; }
	if (spr == 5 || spr == 9) { return 0.65; }
	if (spr == 10) { return 1.1; }
	return 0.5;
}

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

// Fighting on the sim's beat: the strike frame of the swing (of the attack's 4: 0 wind-up .. 3 recovery), and whether the guard
// between blows is the rest action (true) or the attack's first frame.
const float DUEL_STRIKE = 2.0;
const bool DUEL_GUARD_REST = true;

void vertex() {
	float sbw = floor(MODEL_MATRIX[1].y + 0.5);   // state + 16 x hd
	float hdw = floor(sbw / 16.0);
	int hd = int(hdw);
	int st = int(sbw - hdw * 16.0);
	vec2 cur = MODEL_MATRIX[3].xy;
	vec2 prv = MODEL_MATRIX[0].xy;
	float facing = MODEL_MATRIX[1].x;
	float spx = floor(MODEL_MATRIX[0].z + 0.5);   // sprite + 16 x his height (dm)
	int spr = clamp(int(mod(spx, 16.0)), 0, SPRITES - 1);
	float ext_m = floor(spx / 16.0) * 0.1;
	float fl = floor(MODEL_MATRIX[1].z + 0.5);    // side + 2 selected + 4 under fire + 8 shooting + 16 fired + 32 gun
	int side = int(mod(fl, 2.0));
	bool sel = mod(floor(fl / 2.0), 2.0) > 0.5;
	bool fire = mod(floor(fl / 4.0), 2.0) > 0.5;
	bool shoot = mod(floor(fl / 8.0), 2.0) > 0.5;
	bool fired = mod(floor(fl / 16.0), 2.0) > 0.5;
	bool gun = mod(floor(fl / 32.0), 2.0) > 0.5;
	// Suppression's stand-in crouch (+ 64 x level: 1 suppressed, 2 pinned; soldiers.gdshaderinc crouch_ob): the card squashed
	// toward the feet, a little darker; a set with crouch frames (the pilot) kneels instead, no squash. + 256 x the ticks since
	// the unit's level rose, to 4 (soldier_layer.gd _crouch_age): the going-down frames.
	float crc = st == 0 ? mod(floor(fl / 64.0), 4.0) : 0.0;
	float cage = mod(floor(fl / 256.0), 8.0);
	bool runf = mod(floor(fl / 2048.0), 2.0) > 0.5;   // the unit runs or charges (soldier_layer.gd F_RUN): a mount's gallop
	vec2 crk = crc > 1.5 ? vec2(0.9, 0.6) : (crc > 0.5 ? vec2(0.94, 0.76) : vec2(1.0));
	float lk = floor(MODEL_MATRIX[2].z + 0.5);    // sprite set + 64 x palette
	int set = int(mod(lk, 64.0));
	int pal = int(floor(lk / 64.0));
	float idx_raw = MODEL_MATRIX[3].z;             // the column carries the 3D figures' kneel code in its high bits (+ 262144 x code); the cards ignore it (the reload kneel shows on the 3D figures only: the card sets' crouch frames read badly from behind)
	float idx = idx_raw - floor(idx_raw / 262144.0) * 262144.0;
	v_color = vec4(0.0);
	v_look = vec4(0.0);
	v_ob = vec4(0.0, 0.0, -1.0, 0.0);
	v_b = vec4(0.0);
	v_c = vec2(0.0);
	v_seed = 0.0;
	v_side = 0.0;
	vec2 uv = vec2(UV.x, 1.0 - UV.y);   // (the card's corner: world_vertex_coords hands VERTEX in already placed)
	if (st == 4) { prv = cur; }   // (a body lies where he fell)
	vec2 pw = mix(prv, cur, alpha) * px_per_unit;   // world px
	// (a dead man's hd: the sink of the oldest body of a full table, 32 -> 1 over 10 s, + 64 x the animation pilot's age code:
	// 1 + the tick he was first seen dead - 1, mod 1000, for the first 1.6 s; 0 = lying, soldier_layer.gd _casualties)
	int sinkc = st == 4 ? hd - (hd / 64) * 64 : 0;
	float dagec = st == 4 ? float(hd / 64) : 0.0;
	bool melk = dagec >= 1024.0;   // killed in melee by a man the view found (+ 1024: soldier_layer.gd / duel_view.gd): the fall on his back
	if (melk) { dagec -= 1024.0; }
	float deadfade = (st == 4 && sinkc > 0) ? float(sinkc) / 32.0 : 1.0;
	// The body sinks into the ground (the card goes under the board's surface) as its code runs down: the alpha cut would
	// only drop it at half.
	float gy = ob_lift_px(pw) / (ppm * OB_SIN_REF) + ext_m - (1.0 - deadfade) * 0.4;
	vec3 feet = vec3(pw.x / ppm, gy, pw.y / ppm);
#ifdef BASES
	if (st == 5 || st >= 6) {
		VERTEX = vec3(0.0, -10000.0, 0.0);
	} else {
		float r = base_radius(spr);
		vec2 c = (uv * 2.0 - 1.0) * 1.15;
		v_b = vec4(float(pal), deadfade * (st == 4 ? 0.9 : 1.0), 1.0, 0.0);
		v_c = c;
		v_seed = hash12(floor(cur * 0.004));
		VERTEX = feet + vec3(c.x * r, 0.03, c.y * r);
	}
#else
#ifdef GHOST
	bool gskip = float(side) != own_side || st >= 4;   // (the ghost: the viewer's living men only, never the enemy's)
#else
	bool gskip = false;
#endif
	if (st == 5 || gskip || ((fig_hide[set / 24] >> (set % 24)) & 1) != 0) {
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
		vec4 cell = set > 0 ? ob_cell[set] : vec4(0.0);
		// The animation pilot (art_pipeline.md "The animation pilot"): rest, crouch, attack2 and fall where the set has them.
		float kind = 0.0;
		float gal = 0.0;
		vec4 pc = ob_pilot(set, kind, gal);
		float pfix = -1.0;     // >= 0: the frame the pilot's rules pick (else the cycle below)
		float phs = fract(idx * 0.6180339);
		bool kneel = false;
		float dage = (st == 4 && dagec > 0.5) ? mod(now - (dagec - 1.0), 1000.0) : 99.0;   // ticks since he was seen dead
		if (anim_on > 0.5) {
			if (st == 1 && hd > 0) {
				// Fighting on the sim's beat (duel_view.gd; art_pipeline.md "Fighting on the sim's beat"): hd - 1 = in reach + 2 x the
				// next blow's hand + 4 x the next blow's tick - 1 (mod 64) + 256 x the last blow's tick - 1 (mod 64). One swing whose strike
				// frame (DUEL_STRIKE) lands on the blow's tick, alternating attack / attack2 blow to blow, the guard between; out of reach:
				// walking in, or the guard.
				float hh = hdw - 1.0;
				float dinr = mod(hh, 2.0);
				float dsec = mod(floor(hh / 2.0), 2.0);
				float dtn = mod(floor(hh / 4.0), 64.0);
				float dtl = mod(floor(hh / 256.0), 64.0);
				float ft = 10.0 / ob_fps(2);
				bool alt = pc.z > 0.5;
				float na = ob_count(cell.w, 2);
				float an = mod(now - dtn + 32.0, 64.0) - 32.0;
				float al = mod(now - dtl + 32.0, 64.0) - 32.0;
				bool gunk = gun && kind < 2.5;   // (kind 3: a melee set, the bayonet / cutlass: no flash frame, its two blows alternate)
				bool sec_n = alt && (gunk || dsec > 0.5);   // (a gun's attack frame 1 is the muzzle flash: its melee blows are the second action)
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
				} else if (DUEL_GUARD_REST && pc.x > 0.5) {
					act = 6;
				} else {
					act = 2;
					pfix = 0.0;
				}
			} else if (st == 0 && act == 0 && crc > 0.5 && pc.y > 0.5) {
				// held kneel: frames 2-3 alternating slowly; going down (0-1) from the level's rise, each man a little later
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
					// between shots: loading (a musket) or nocking (a bow) from the man's own phase, then the aim / the draw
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
			if (act == 1 && gal > 0.5 && (runf || st == 2)) {
				// a mount at a run or routing: the gallop in place of the walk (a rider, an elephant's crew are part of the frame)
				act = 10;
				rate = 1.0;
				rev = 1.0;
			}
			if (st == 4) {
				// a man seen dead: half the men (by index) the forward fall, the others the death frames played through, from the
				// tick he was first seen dead (dagec 0 = long since: the last frame, as the body lies); a man killed in melee by a
				// man the view found (melk) is turned to him and always falls on his back (the death frames), away from the blow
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
		float n = act >= 6 ? (act == 6 ? pc.x : (act == 7 ? pc.y : (act == 8 ? pc.z : (act == 9 ? pc.w : gal)))) : ob_count(cell.w, act);
		if (kneel) { crk = vec2(1.0); }
		if (act == 9) {
			// A forward fall carries the body out along his facing (over the rank in front of him): the card eases back half a metre
			// as he goes down, so he lies about where he stood. (dage 99: long since, the whole shift.)
			float sh = 0.5 * clamp(dage * 0.8 / 5.0, 0.0, 1.0);
			feet.x -= cos(yaw * (6.2831853 / 1024.0)) * sh;
			feet.z -= sin(yaw * (6.2831853 / 1024.0)) * sh;
		}
		// The map camera (battle.gd V3D_MAP_TILT, from V3D_FLAT_TILT = 75 degrees: sin 0.966): seen from nearly straight above a standing
		// card would be a figure smeared along the ground north of his feet, so in the camera's own pass the man lies on the board
		// as the top-down frame (the stand-in's path); the shadow pass keeps the upright card (the lamp's shadow of a standing man).
		bool flat_top = cam_b.y > 0.966 && dot(INV_VIEW_MATRIX[2].xyz, cam_b) >= 0.999;
		if (set <= 0 || n < 0.5 || flat_top) {
			vec4 col;
			vec4 look;
			vec2 pos = place_flat(pw, ang, st, spr, set, side, sel, fire, shoot, fired, gun, idx, vel, pal, deadfade, uv, col, look);
			VERTEX = vec3(pos.x / ppm, gy + 0.05, pos.y / ppm);
			UV = uv;
			v_color = col;
			v_look = look;
		} else {
			float fr = 0.0;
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
					float cg = floor(now * 0.1 * ob_fps(act) * 0.35 + phase * 3.0);
					float q = mod(cg, 3.0);
					fr = fired ? 1.0 : (q < 0.5 ? 0.0 : q + 1.0);
				} else {
					float cyc = floor(now * 0.1 * ob_fps(act) * rate + phase * n);
					fr = mod(rev < 0.0 ? n - 1.0 - cyc : cyc, n);
				}
			}
			// The direction against the camera (0 facing it, clockwise in 45 degree steps): the oblique view's line with the yaw.
			float dir = mod(floor((ang + cam_yaw - 1.5707963) / 0.7853982 + 0.5), 8.0);
			vec2 lp = vec2(mix(-cell.x, cell.x, uv.x), mix(-cell.y, cell.z, uv.y));   // sheet px from the feet
			// Toward the camera along the view: the sheet's lowest point (cell.z below the feet) clears the ground in front.
			float cot_e = length(cam_b.xz) / max(cam_b.y, 0.2);
			float dz = cell.z / sheet_ppm * cot_e + 0.12;
			vec3 cr = cam_r;
			vec3 cu = cam_u;
			if (dot(INV_VIEW_MATRIX[2].xyz, cam_b) < 0.999) {
				// The shadow pass: upright at the feet, facing the lamp (its view's x is level).
				cr = normalize(vec3(INV_VIEW_MATRIX[0].x, 0.0, INV_VIEW_MATRIX[0].z));
				cu = vec3(0.0, 1.0, 0.0);
				dz = 0.0;
			}
			VERTEX = feet + (cr * lp.x * crk.x - cu * lp.y * crk.y) / sheet_ppm + cam_b * dz;
			v_side = side_k * clamp(lp.x * crk.x / (0.32 * sheet_ppm), -1.0, 1.0);
			v_ob = vec4(lp, ((float(act) * 8.0 + dir) * ob_maxf + fr) * 2.0, float(set));
			vec3 add = vec3(0.0);
			float k = 1.0;
			float a = 1.0;
			bool dead = st == 4 || st == 7 || st == 8;
			if (st == 8) {
				tint(add, k, vec3(0.24, 0.2, 0.16), 0.25);
			} else if (dead) {
				tint(add, k, vec3(0.22, 0.19, 0.16), 0.4 * clamp(dage / 6.0, 0.0, 1.0));   // (the body darkens as he goes down)
				a = 0.9 * deadfade;
			} else {
				if (st == 2) { tint(add, k, vec3(1.0, 0.95, 0.5), 0.3); }
				else if (st == 3) { tint(add, k, vec3(0.1), 0.3); }
				if (fire) { tint(add, k, vec3(1.0, 0.7, 0.3), 0.15); }
				if (sel) { tint(add, k, vec3(1.0), 0.35); }
				if (crc > 0.5) { k *= crc > 1.5 ? 0.8 : 0.9; }
			}
			v_color = vec4(add, a);
			v_look = vec4(1.0, float(pal), k, 0.0);
		}
	}
#endif
}

vec3 recolour(vec4 s, vec4 m, int row, float k, vec3 add) {
	vec4 c3 = texelFetch(pal_tex, ivec2(3, row), 0);
	float pat = clamp((1.0 - m.a) * 2.0, 0.0, 1.0) * c3.a;
	vec3 team = m.r * mix(texelFetch(pal_tex, ivec2(0, row), 0).rgb, c3.rgb, pat)
		+ m.g * texelFetch(pal_tex, ivec2(1, row), 0).rgb + m.b * texelFetch(pal_tex, ivec2(2, row), 0).rgb;
	float rest = max(0.0, 1.0 - m.r - m.g - m.b);
	return s.rgb * (rest + team) * k + add;
}

#ifdef BASES
vec3 flock_col(vec2 c, float seed) {
	vec2 q = c / 0.2 + vec2(seed * 37.0, seed * 91.0);
	vec2 id = floor(q);
	vec2 f = fract(q) - 0.5;
	float h = hash12(id);
	float h2 = hash12(id + vec2(7.7, 3.1));
	vec2 jit = vec2(hash12(id + vec2(1.3, 9.9)), hash12(id + vec2(5.5, 2.2))) - 0.5;
	float rr = 0.26 + 0.22 * h2;
	float sp = 1.0 - smoothstep(rr - 0.12, rr, length(f - jit * 0.35));
	vec3 g1 = vec3(0.17, 0.34, 0.08);
	vec3 g2 = vec3(0.30, 0.48, 0.12);
	vec3 straw = vec3(0.62, 0.54, 0.28);
	vec3 sc = h < 0.45 ? g1 : (h < 0.8 ? g2 : straw);
	vec3 earth = vec3(0.24, 0.17, 0.09);
	vec3 col = mix(earth, sc, sp);
	vec3 mean = mix(earth, vec3(0.30, 0.43, 0.15), 0.45);
	return mix(col, mean, smoothstep(0.07, 0.14, fwidth(c.x)));
}

void fragment() {
	vec3 prim = texelFetch(pal_tex, ivec2(0, int(v_b.x + 0.5)), 0).rgb;
	float d = length(v_c);
	if (d > 1.0 || v_b.y < 0.5) {
		discard;
	}
	vec3 col;
	if (low > 0.5) {
		col = vec3(0.12, 0.1, 0.07);
	} else {
		float ring = step(0.74, d);
		float luma = dot(prim, vec3(0.3, 0.59, 0.11));
		vec3 inner = mix(flock_col(v_c, v_seed), mix(vec3(luma), prim, 0.5) * 0.9, 0.1) * 0.85;
		col = mix(inner, prim * 0.4, ring);
	}
	ALBEDO = col;
}
#elif defined(GHOST)
// The ghost (docs/design/art_pipeline.md "The ghost and the map camera"): the card's silhouette in the faction's colour, drawn only
// where the men's own pass left the stencil unset (a man the depth test hid behind a house, a wall or a crest; a visible man
// wrote the stencil), blended at ghost_k.
void fragment() {
	float a;
	vec3 col;
	if (v_ob.z >= 0.0) {
		ivec2 tc = ivec2(int(v_ob.z + 0.5), int(v_ob.w + 0.5));
		vec4 fr = texelFetch(ob_tab, tc, 0);
		vec4 an = texelFetch(ob_tab, tc + ivec2(1, 0), 0);
		vec2 lp = v_ob.xy;
		if (an.z > 0.5) {
			lp.x = -lp.x;
		}
		vec2 fp = an.xy + lp;
		float inside = step(0.0, fp.x) * step(0.0, fp.y) * step(fp.x, fr.z) * step(fp.y, fr.w);
		a = ob_read_s(fr.xy + clamp(fp, vec2(0.0), fr.zw)).a * inside;
	} else if (v_look.x > 0.5) {
		a = texture(atlas_shade, UV).a * v_color.a;
	} else {
		a = texture(proc_tex, UV).a * v_color.a;
	}
	if (a < 0.5) {
		discard;
	}
	col = own_side > 0.5 ? color_side1 : color_side0;
	if (v_look.x > 0.5) {
		col = texelFetch(pal_tex, ivec2(0, int(v_look.y + 0.5)), 0).rgb;
	}
	ALBEDO = mix(col, vec3(1.0), 0.18);
	ALPHA = ghost_k;
}
#else
void fragment() {
	vec4 outc;
	if (v_ob.z >= 0.0) {
		ivec2 tc = ivec2(int(v_ob.z + 0.5), int(v_ob.w + 0.5));
		vec4 fr = texelFetch(ob_tab, tc, 0);                  // x0, y0, w, h
		vec4 an = texelFetch(ob_tab, tc + ivec2(1, 0), 0);    // anchor x, anchor y, mirrored
		vec2 lp = v_ob.xy;
		if (an.z > 0.5) {
			lp.x = -lp.x;
		}
		vec2 fp = an.xy + lp;
		float inside = step(0.0, fp.x) * step(0.0, fp.y) * step(fp.x, fr.z) * step(fp.y, fr.w);
		vec2 pxo = fr.xy + clamp(fp, vec2(0.0), fr.zw);
		vec4 so = ob_read_s(pxo);
		vec4 mo = ob_read_m(pxo);
		outc = vec4(recolour(so, mo, int(v_look.y + 0.5), v_look.z, v_color.rgb) * (1.0 + v_side), so.a * v_color.a * inside);
	} else {
		vec4 s = texture(atlas_shade, UV);
		vec4 m = texture(atlas_mask, UV);
		if (v_look.x > 0.5) {
			outc = vec4(recolour(s, m, int(v_look.y + 0.5), v_look.z, v_color.rgb), s.a * v_color.a);
		} else {
			outc = texture(proc_tex, UV) * v_color;
		}
	}
	vec3 fcol = outc.rgb;
#ifdef PICK_DEBUG
	// (tests/anim_pilot_test.gd compiles this variant: the card's action and frame as colour, linear (action + 0.5) / 16 in red,
	// (frame + 0.5) / 16 in green, blue 1)
	if (v_ob.z >= 0.0) {
		float qq = floor(v_ob.z * 0.5 + 0.25);
		float frq = mod(qq, ob_maxf);
		float acq = floor(floor(qq / ob_maxf) / 8.0);
		fcol = vec3((acq + 0.5) / 16.0, (frq + 0.5) / 16.0, 1.0);
	}
#endif
	if (flash_n > 0) {
		// a muzzle flash going off near him lights him warm (game/fx3d.gd)
		vec3 fl = fx_flash_light((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
		fcol = fcol * (1.0 + fl * 0.6) + fl * 0.05;
	}
	ALBEDO = clamp(fcol, vec3(0.0), vec3(1.0));
	ALPHA = outc.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
#endif
