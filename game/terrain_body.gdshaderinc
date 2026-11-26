// Texture-unit budget: at most 14 sampler uniforms with the includes in a spatial shader (phones give 16 units, Godot takes some); tests/shader_budget_test.gd.
#include "res://game/weather.gdshaderinc"
// The battlefield ground's shading, shared by game/terrain.gdshader (the top and oblique views) and game/terrain3d.gdshader (the
// 3D view's board mesh): the uniforms and `terrain_col`, the colour of the ground at a world point (px). Include
// board_view.gdshaderinc first. (Split out of terrain.gdshader on 2026-11-06, unchanged.)
uniform sampler2D hmap : filter_nearest, repeat_disable;
uniform ivec2 hmap_size = ivec2(2, 2);
uniform sampler2D vegmap : filter_linear, repeat_disable;
uniform sampler2D woodmap : filter_linear, repeat_disable;   // the woods' density (R, x 85 as the vegmap's), the view's smoothed and warped mask (wood_mask.gd)
uniform bool veg_on = false;
uniform bool trod_soft = false;  // a West town: the trodden-ground mask is blurred (terrain_layer) and drawn as bare earth, half as dark
uniform float trod_floor = 0.0;  // the native lesson's village (wring): the trodden earth covers the ground (0 a West town .. 1)
uniform vec2 veg_size_px = vec2(1.0);  // world pixels covered by the features texture
uniform float texel_px = 20.0;        // world pixels between texels (nodes)
uniform float h_range_m = 1.0;        // metres represented by 65535
uniform float h_mid_m = 0.0;          // tint is neutral at this height
uniform float h_base_m = 0.0;         // the commonest height: midway between two contours
uniform bool terrain_on = false;
// Tracks on the board (game/track_layer.gd): the ground-marks texture over the whole field, R foot wear, G ruts and furrows,
// B hoof churn, faded by the layer; marks_size_px = the field in world px (0: no layer).
#include "res://game/prints.gdshaderinc"
uniform sampler2D marks_tex : filter_linear, repeat_disable;
uniform vec2 marks_size_px = vec2(0.0);
uniform vec3 base_col = vec3(0.27, 0.38, 0.2);
uniform vec3 low_col = vec3(0.2, 0.33, 0.21);
uniform vec3 high_col = vec3(0.37, 0.42, 0.23);
uniform float tint_span_m = 22.0;     // full tint this far above / below h_mid
uniform float shade_k = 0.38;
uniform float terrace = 0.0;          // diorama: stepped height bands (sculpted foam), lit / shaded risers, slope tone
uniform float minor_m = 2.0;          // contour interval
uniform float major_every = 5.0;      // every 5th line (10 m) a little stronger
uniform vec4 line_col = vec4(0.09, 0.12, 0.05, 0.34);
uniform vec4 major_col = vec4(0.07, 0.09, 0.03, 0.52);
uniform float grid_px = 500.0;        // faint 50 m grid
uniform float grid_alpha = 0.045;
uniform vec3 wood_col = vec3(0.16, 0.24, 0.12);
uniform vec3 pave_col = vec3(0.56, 0.52, 0.45);
uniform vec3 field_col = vec3(0.70, 0.64, 0.38);
// The sea and a ditch (settlement maps): R sea, G ditch, one texel per 4 m.
uniform sampler2D seamap : filter_linear, repeat_disable;
uniform bool sea_on = false;
uniform vec3 sea_col = vec3(0.18, 0.36, 0.5);       // (the water's mid tone: game/impacts3d.gd reads it for splashes)
// The water of its place (game/water_look.gd, apply_land): the bottom's colour, the clear tone a few metres down, mid and deep tones;
// wl_par = (clarity, foam, wave size, sky reflection); the weather's sky and its overcast share; the breeze the ripples travel with
// and a river's flow (0 = none known: still).
uniform vec3 wl_bed = vec3(0.70, 0.72, 0.56);
uniform vec3 wl_clear = vec3(0.30, 0.62, 0.62);
uniform vec3 wl_mid = vec3(0.12, 0.40, 0.52);
uniform vec3 wl_deep = vec3(0.07, 0.24, 0.38);
uniform vec4 wl_par = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec3 wl_sky = vec3(0.56, 0.74, 0.96);
uniform float wl_ovc = 0.0;
uniform vec2 wl_wind = vec2(0.82, 0.57);
uniform vec2 wl_flow = vec2(0.0);
uniform vec3 ditch_col = vec3(0.27, 0.21, 0.15);
// A river crossing (field maps): R water (under a bridge too), G the ford's shallows, B the wet bank, A the depth profile (metres
// inside the bank over 8 m, game/terrain_layer.gd), one texel per metre.
uniform sampler2D rivmap : filter_linear, repeat_disable;
uniform bool riv_on = false;
uniform vec2 riv_size_px = vec2(1.0);
uniform vec3 ford_col = vec3(0.50, 0.58, 0.54);

// Ground variation, rock and wet sand (set by terrain_layer.gd).
uniform float ppm = 10.0;             // world pixels per metre
uniform vec3 patch_a = vec3(-0.02, 0.04, -0.02); // colour added in lusher patches
uniform vec3 patch_b = vec3(0.05, 0.02, -0.03);  // ... and in drier / stonier ones
uniform float patch_k = 1.0;
uniform vec3 rock_col = vec3(0.5, 0.48, 0.42);
uniform float tree_line = 2.0;        // fraction of the height range above which rock shows (> 1: none)
uniform vec3 sand_col = vec3(0.55, 0.49, 0.36);
// Splatted ground (battle look, game/battle_look.gd; tools/battlekit/pack_ground.py tiles, 64 m a tile):
// a tile (grass, or dry grass on arid palettes) modulates the palette colour, dirt for settlement ground,
// streets and plazas, plough for fields, rock on slopes and above the tree line, sand along water. At most
// four tiles are read per pixel in practice (ground + one or two of the others). Off on Graphics Low.
uniform bool splat_on = false;
// The five tiles are layers of one array (one texture unit, not five; tile_array, built by terrain_layer.gd _tile_array):
// 0 grass (dry grass on arid palettes), 1 dirt, 2 rock, 3 sand, 4 plough.
uniform sampler2DArray tile_array : filter_linear_mipmap, repeat_enable;
uniform vec3 grass_mean = vec3(0.39, 0.49, 0.235);
uniform float splat_sat = 1.0;
// The ground pass (game/ground2.gd; the 3D view on High only, false everywhere else so the flat views and Low draw as before): the array
// holds eight 512 px tiles at their true scale (0 grass or dry, 1 dirt, 2 rock, 3 sand, 4 plough, 5 cobble, 6 flag, 7 litter), the grass reads as
// flock close up, the tracks layer's leak is gated, the woods' floor can be litter instead of the lit crown discs (crown_discs 0.0).
uniform bool ground2 = false;
uniform bool g2_fa = false;           // the vegmap's A is the fields' code (game/field_sdf.gd), not the street / plaza mask: the streets come from the street texture
uniform bool g2_streets = false;      // the street texture (terrain3d.gdshader) paints the streets and the plaza: the vegmap's road / plaza channel stays quiet
uniform float crown_discs = 1.0;      // 1.0 the lit crown discs and their shadows (as before); 0.0 none: the litter floor under the wood (the plant models stand there)
const float G2_S8 = 8.0;              // metres a tile repeats over: grass, dry, sand, plough, litter
const float G2_S6 = 6.0;              // ... dirt, cobble, flag, rock
const vec3 G2_SAND_MEAN = vec3(0.80, 0.72, 0.53);
const vec3 G2_ROCK_MEAN = vec3(0.46, 0.445, 0.40);
const float G2_DIRT_K = 1.49;         // the old dirt tile's mean (0.487) x 2 over the new one's (0.654): streets and trodden ground keep their tone
// The painterly ground (2026-10-27): grass and earth patches in two octaves (one on Low), a brushed grain
// along the hill shade's light, and the woods' canopy drawn as clumped crowns (rounded clusters whose size
// follows the vegetation density, each with a soft shadow to the lower right and a darker scalloped rim).
// View only: the crowns read the same density the sim's cover reads and write nothing back.
uniform vec3 crown_a = vec3(0.15, 0.30, 0.13);
uniform vec3 crown_b = vec3(0.19, 0.35, 0.15);
uniform vec3 earth_col = vec3(0.40, 0.36, 0.22);
uniform float crown_cell = 5.5;       // metres: one crown per cell (jittered), radius ~45 % of it
// The terrain board (tabletop pass 2, 2026-10-29; diorama look only, game/terrain_layer.gd sets `board`): flock and static-grass
// tufts on open ground, felt under the woods, sand-strip streets, resin water. View only.
uniform bool board = false;
uniform bool tufts_on = false;        // static-grass tufts (High only)
uniform bool resin_on = false;        // glossy resin water edge and sheen (High only)
uniform vec3 felt_col = vec3(0.15, 0.27, 0.11);
// Graphics Low (game/quality.gd): no noise patches / grain / rock mottling, still water, plain ford.
uniform bool low = false;
// The pass-6 lamp on the hills (a soft cast shadow on the lee of a rise, a lit crest rim): on in the oblique view; the 3D view
// (game/view3d.gd) turns it off when its real lamp casts shadows.
uniform float fake_lamp = 1.0;
// Its direction (the way the light travels on the ground, world x right, y down): the 3D view turns it with its world lamp.
uniform vec2 fake_ld = vec2(0.6154, 0.7882);


highp vec3 node(ivec2 p) {
	vec4 t = texelFetch(hmap, clamp(p, ivec2(0), hmap_size - ivec2(1)), 0);
	highp float h = floor(t.r * 255.0 + 0.5) * 256.0 + floor(t.g * 255.0 + 0.5);
	return vec3(h, t.b, t.a);
}

// The smooth ground height in metres (above the texture's lowest node) at a world point: the four nodes, bilinear.
highp float hm_at(highp vec2 wp) {
	highp vec2 tp = wp / texel_px;
	highp vec2 f0 = floor(tp);
	highp vec2 fr = tp - f0;
	ivec2 i = ivec2(f0);
	highp float h = mix(mix(node(i).x, node(i + ivec2(1, 0)).x, fr.x), mix(node(i + ivec2(0, 1)).x, node(i + ivec2(1, 1)).x, fr.x), fr.y);
	return h * (h_range_m / 65535.0);
}

// Coverage of a line at distance `d` (in line units) given the derivative
// `fw` of those units per pixel; `half_px` is the half width in pixels.
float line_a(highp float d, highp float fw, float half_px) {
	highp float px = d / max(fw, 1e-6);
	return 1.0 - smoothstep(half_px - 0.5, half_px + 0.5, px);
}

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash12(i);
	float b = hash12(i + vec2(1.0, 0.0));
	float c = hash12(i + vec2(0.0, 1.0));
	float d = hash12(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// The edge wobble the ground pass cuts a soft zone field with, in metres (about +-0.6): two octaves, 1.2 m and 0.35 m.
float g2_wob(vec2 wm) {
	float a = vnoise(wm / 1.2 + vec2(3.7, 1.9));
	float b = vnoise(wm / 0.35 + vec2(9.1, 4.3));
	return ((a - 0.5) * 0.65 + (b - 0.5) * 0.35) * 1.2;
}

// A crop field of the ground pass (game/field_sdf.gd): fb the vegmap's B (the signed distance inside the edge, G2_FIELD_R metres across), fcode its A
// (kind, row turn), fg the distance's gradient in the world (metres per metre, pointing into the field). A raised bank about 1 m wide at the edge,
// lit from the lamp's side (darker on the far side), then the field by kind: 0 bare plough, 1 green rows, 2 ripe pale crop, 3 fallow. The furrows
// are the plough tile along the rows' own direction, so they run the way the plants' rows (game/plants3d.gd _maize) do.
const float G2_FIELD_R = 8.0;
vec3 g2_field(vec3 col, float fb, float fcode, vec2 fg, vec2 wm, float mpp, float n2) {
	float sd = (fb - 0.5) * G2_FIELD_R;
	float c1 = max(fcode, 1.0) - 1.0;
	float sk = floor(c1 / 31.0);
	float kind = mod(sk, 4.0);
	float rot = (c1 - sk * 31.0) / 30.0 * 0.3 - 0.15 + (sk >= 4.0 ? 1.5707963 : 0.0);
	vec2 u = vec2(cos(rot), sin(rot));
	vec2 fq = vec2(dot(wm, u), dot(wm, vec2(-u.y, u.x)));
	float d = sd + g2_wob(wm) * 0.4;
	float aa = max(mpp * 0.7, 0.012);
	float outer = smoothstep(-0.3 - aa, -0.3 + aa, d);
	if (outer < 0.002) {
		return col;
	}
	float inside = smoothstep(0.7 - aa, 0.7 + aa, d);
	float rowfade = 1.0 - smoothstep(0.16, 0.42, mpp);
	vec3 pt = texture(tile_array, vec3(fq / G2_S8, 4.0)).rgb;
	vec3 soil = pt * 1.25;
	float plum = dot(pt, vec3(0.3, 0.59, 0.11)) / 0.27;
	vec3 fcol;
	if (kind < 0.5) {
		fcol = soil * (0.9 + 0.2 * vnoise(wm / 9.0 + vec2(2.1, 5.7)));
	} else if (kind < 1.5) {
		float row = 0.5 + 0.5 * cos(6.2832 * fq.y / 1.3);
		vec3 leaf = vec3(0.24, 0.45, 0.13) * (0.8 + 0.4 * vnoise(wm / 0.5 + vec2(7.3, 1.9)));
		float lm = mix(0.55, smoothstep(0.3, 0.75, row), rowfade);
		fcol = mix(soil * 0.78, leaf, lm * 0.85);
	} else if (kind < 2.5) {
		float stripe = 0.5 + 0.5 * cos(6.2832 * fq.y / 1.5);
		vec3 straw = vec3(0.74, 0.64, 0.38) * (0.92 + 0.16 * vnoise(wm / 7.0 + vec2(3.3, 8.1)));
		fcol = mix(straw * 0.82, straw * 1.04, mix(0.5, stripe, rowfade * 0.8));
		fcol *= mix(1.0, clamp(plum, 0.8, 1.2), 0.1 * rowfade);
	} else {
		vec3 dt = texture(tile_array, vec3(wm / G2_S6, 1.0)).rgb * G2_DIRT_K;
		float patch_ = smoothstep(0.55, 0.8, vnoise(wm / 1.1 + vec2(4.4, 9.2)));
		fcol = mix(col * 0.95, vec3(0.50, 0.46, 0.26), 0.45);
		fcol = mix(fcol, dt * 0.6, patch_ * 0.4);
		fcol *= mix(1.0, clamp(plum, 0.8, 1.2), 0.5 * rowfade + 0.15);
	}
	fcol *= 0.92 + 0.16 * vnoise(wm / 6.0 + vec2(1.7, 3.9));
	fcol = mix(fcol, soil * 0.75, (1.0 - smoothstep(0.7, 2.4, d)) * 0.45);   // the headland, worn dark
	// the bank
	vec3 dtb = texture(tile_array, vec3(wm / G2_S6, 1.0)).rgb * G2_DIRT_K;
	vec3 bank = mix(col * 0.82, dtb * 0.58, 0.4);
	bank = mix(bank, col * 1.05, smoothstep(0.45, 0.72, vnoise(wm / 0.18 + vec2(5.5, 2.2))) * 0.6);
	float gl = length(fg);
	vec2 nrm = gl > 1e-4 ? fg / gl : vec2(0.0);
	float side = clamp((d - 0.2) / 0.35, -1.0, 1.0);   // the outer slope faces out, the inner one in
	float lit = dot(side * nrm, -fake_ld);
	bank *= 1.0 + 0.3 * lit - 0.22 * (1.0 - smoothstep(-0.3, 0.05, d));
	vec3 c1_ = mix(col, bank, outer);
	return mix(c1_, fcol, inside);
}

// Flock: short specks of coloured fibre on the board, a colour multiplier. The cell is snapped to an octave of
// the pixel size (about 1.6 px), so a grain never drops under a pixel; it fades away when far out.
vec3 flock_mul(vec2 wm, float mpp) {
	float amp = 1.0 - smoothstep(1.3, 2.6, mpp);
	if (amp < 0.01) {
		return vec3(1.0);
	}
	float cell = 0.16 * exp2(ceil(log2(max(mpp / 0.1, 1.0))));
	vec3 acc = vec3(1.0);
	for (int l = 0; l < 2; l++) {
		// two grids of different size and turn, so the specks do not read as a lattice
		vec2 w = l == 0 ? wm : vec2(wm.x * 0.8 - wm.y * 0.6, wm.x * 0.6 + wm.y * 0.8) + 13.7;
		float cl = l == 0 ? cell : cell * 1.43;
		vec2 q = w / cl;
		vec2 id = floor(q);
		vec2 f = fract(q) - 0.5;
		float h = hash12(id + vec2(7.7 + float(l) * 20.0, 1.9));
		float h2 = hash12(id + vec2(31.1, 12.3 + float(l) * 9.0));
		float h3 = hash12(id + vec2(3.9, 44.4));
		float rad = 0.2 + 0.2 * hash12(id + vec2(70.1, 3.3));
		float d = length(f - (vec2(h2, h3) - 0.5) * 0.5);
		float spk = (1.0 - smoothstep(rad - 0.07, rad + 0.05, d)) * step(0.45, h);
		vec3 m = h2 < 0.45 ? vec3(0.68, 0.9, 0.62) : (h2 < 0.86 ? vec3(0.98, 1.28, 0.7) : vec3(1.4, 1.2, 0.66));
		acc = mix(acc, acc * m, spk * 0.95 * amp);
	}
	return acc;
}

// Static-grass tufts: a few thin vertical blades (a stroke each, lighter towards the tip and on the lit left
// side) in sparse jittered 0.9 m cells. x = coverage, y = brightness. Only close up (fades 0.3..0.5 m a pixel).
vec2 tuft_at(vec2 wm, float mpp) {
	float amp = 1.0 - smoothstep(0.3, 0.5, mpp);
	if (amp < 0.01) {
		return vec2(0.0);
	}
	float cs = 0.9;
	vec2 id = floor(wm / cs);
	vec2 p = (wm / cs - id) * cs;
	float h = hash12(id + vec2(61.3, 9.1));
	if (h > 0.24) {
		return vec2(0.0);
	}
	float bx = (0.28 + 0.44 * hash12(id + vec2(2.2, 71.7))) * cs;
	float by = (0.5 + 0.3 * hash12(id + vec2(8.8, 5.5))) * cs;
	float hw = max(0.02, mpp * 0.5);
	float cov = 0.0;
	float br = 1.0;
	for (int i = 0; i < 3; i++) {
		float fi = float(i) - 1.0;
		float len = (0.2 + 0.12 * hash12(id + vec2(float(i) * 3.3, 19.9))) ;
		float lean = fi * 0.07 + (hash12(id + vec2(float(i), 55.5)) - 0.5) * 0.05;
		float ty = (by - p.y) / len;
		float cx = bx + fi * 0.045 + lean * clamp(ty, 0.0, 1.0);
		float w = hw * (1.0 - 0.55 * clamp(ty, 0.0, 1.0));
		float c = (1.0 - smoothstep(w * 0.6, w * 1.2, abs(p.x - cx))) * step(0.0, ty) * step(ty, 1.0);
		if (c > cov) {
			cov = c;
			br = 0.95 + 0.4 * clamp(ty, 0.0, 1.0) + (fi < 0.0 ? 0.18 : 0.0) + (p.x < cx ? 0.12 : 0.0);
		}
	}
	return vec2(cov * amp, br);
}

// Nearest crown at p (metres) for a wood of density vr (0..1): x = how far inside the crown (metres, 0 at
// its rim), y = a per-crown random number, zw = the offset from the crown's centre over its radius.
// 3 x 3 jittered cells; the same hash in game/tree_layer.gd (crown_at) keeps the tree sprites on the crowns.
vec4 crown_at(vec2 p, float vr) {
	vec2 cell = floor(p / crown_cell);
	float best = -9.0;
	vec4 out_v = vec4(-9.0, 0.0, 0.0, 0.0);
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 c = cell + vec2(float(i), float(j));
			float hx = hash12(c + vec2(17.3, 3.1));
			float hy = hash12(c + vec2(5.7, 29.9));
			float hr = hash12(c + vec2(41.1, 13.7));
			vec2 ctr = (c + 0.5 + (vec2(hx, hy) - 0.5) * 1.0) * crown_cell;   // (the full cell: no lattice rows of crowns)
			float r = crown_cell * (0.46 + 0.14 * hr) * (0.55 + 0.6 * vr);
			vec2 dv = p - ctr;
			float ins = r - length(dv);
			if (ins > best) {
				best = ins;
				out_v = vec4(ins, hr, dv / r);
			}
		}
	}
	return out_v;
}

vec3 terrain_col(highp vec2 world, float ob_in) {
	highp vec2 wm = world / ppm;  // metres
	float n1 = 0.5;
	float n2 = 0.5;
	float n3 = 0.5;
	if (!low) {
		n1 = vnoise(wm / 58.0 + vec2(3.1, 7.7));
		n2 = vnoise(wm / 21.0 + vec2(11.7, 2.3));
		n3 = vnoise(wm / 3.4 + vec2(5.3, 9.1));
	}
	// Patches of lusher / drier ground, then a fine grain.
	float patchv = (n1 - 0.5) * 1.5 + (n2 - 0.5) * 0.7;
	vec3 col = base_col + (patchv > 0.0 ? patch_a : patch_b) * abs(patchv) * 1.6 * patch_k;
	float mpp = fwidth(wm.x);
	// Painted patches: lush grass and bare earth, two octaves (one on Low), tinted from the palette.
	vec2 wq = wm + vec2(n3 - 0.5, n2 - 0.5) * 6.0;
	float pm = vnoise(wm / 17.0 + vec2(2.3, 8.1));
	if (!low) {
		pm = pm * 0.62 + vnoise(wq / 6.5 + vec2(13.1, 4.7)) * 0.38;
	}
	float earthm = smoothstep(0.56, 0.68, pm);
	float lushm = 1.0 - smoothstep(0.30, 0.42, pm);
	col = mix(col, earth_col * (0.92 + 0.16 * n2), earthm * 0.34 * patch_k);
	col *= 1.0 + 0.07 * lushm * patch_k;
	float grain = 0.0;
	if (!low) {
		// Brush strokes, long along the hill shade's light (upper left to lower right).
		vec2 bu = vec2(dot(wm, vec2(0.7071, 0.7071)), dot(wm, vec2(-0.7071, 0.7071)));
		float bs = vnoise(vec2(bu.x / 9.0, bu.y / 0.8) + vec2(7.7, 1.3)) * 0.65 + vnoise(vec2(bu.x / 4.0, bu.y / 0.45) + vec2(2.9, 6.1)) * 0.35;
		grain += (bs - 0.5) * 0.085 * (1.0 - smoothstep(0.2, 0.55, mpp));
	}
	if (!low) {
		grain += (n3 - 0.5) * 0.07 + (vnoise(wm / 1.15 + vec2(1.7, 4.1)) - 0.5) * 0.05 * (1.0 - smoothstep(0.25, 0.7, mpp));
	}
	col *= 1.0 + grain;
	bool splat = splat_on && !low;
	if (splat) {
		if (ground2) {
			// flock: the tile's own detail within a pixel of 0.12 m, the old brightness ratio past 0.5 m, the palette's tint on both;
			// a second read of the layer at 3.7 x the scale turned 30 degrees (35 %) hides the 8 m repeat
			vec3 gt = texture(tile_array, vec3(wm / G2_S8, 0.0)).rgb;
			vec2 wr2 = vec2(wm.x * 0.8660 - wm.y * 0.5, wm.x * 0.5 + wm.y * 0.8660) / (G2_S8 * 3.7);
			gt = mix(gt, texture(tile_array, vec3(wr2, 0.0)).rgb, 0.35);
			vec3 far_c = col * mix(vec3(1.0), clamp(gt / grass_mean, vec3(0.55), vec3(1.55)), 0.85);
			vec3 near_c = gt * (0.4 + 0.6 * col / grass_mean);
			col = mix(far_c, near_c, 1.0 - smoothstep(0.12, 0.5, mpp));
		} else {
			vec3 gt = texture(tile_array, vec3(wm / 64.0, 0.0)).rgb;
			col *= mix(vec3(1.0), clamp(gt / grass_mean, vec3(0.55), vec3(1.55)), 0.85);
		}
	}
	float contour_k = 1.0;
	highp float hm_w = 0.0;
	float sea = 0.0;
	float wet = 0.0;
	float ditch = 0.0;
	float wr = 0.0;   // the raw water mask (0.5 = the shore line), for the resin edge
	float dsea = 0.0; // the sea's distance from the shore, metres (the seamap's alpha: terrain_layer bakes it)
	float rivw = 0.0;
	float rivprof = 0.0;   // a river's depth profile: 0 at the bank, 1 eight metres in
	if (sea_on) {
		vec4 sv = texture(seamap, world / veg_size_px);
		wr = sv.r;
		sea = smoothstep(0.35, 0.65, sv.r);
		ditch = smoothstep(0.3, 0.7, sv.g);
		wet = sv.b;
		dsea = sv.a * 240.0;   // (metres / 240: terrain_layer.SEA_DIST_M)
	}
	float ford = 0.0;
	float pave_m = 0.0;     // streets, plaza and paved settlement ground (no flock)
	float felt_m = 0.0;     // under the woods
	float rock_o = 0.0;
	if (riv_on) {
		vec4 rw = texture(rivmap, world / riv_size_px);
		rivw = rw.r;
		rivprof = rw.a;
		wr = max(wr, rw.r);
		sea = max(sea, smoothstep(0.35, 0.65, rw.r));
		ford = smoothstep(0.3, 0.7, rw.g);
		wet = max(wet, rw.b);
	}
	float wfw = fwidth(wr);   // (derivatives taken here, in uniform flow, for the resin edge below)
	float wetw = fwidth(wet);
	vec2 wgr = vec2(dFdx(wr), dFdy(wr));
	if (veg_on) {
		vec4 v = texture(vegmap, world / veg_size_px);
		float fcode = 0.0;
		vec2 fgw = vec2(0.0);
		if (ground2) {
			// (the field's distance gradient in the world, from the screen derivatives: taken here, in uniform flow)
			vec2 ax = dFdx(wm);
			vec2 ay = dFdy(wm);
			float det = ax.x * ay.y - ax.y * ay.x;
			vec2 sg = vec2(dFdx(v.b), dFdy(v.b)) * G2_FIELD_R;
			if (abs(det) > 1e-9) {
				fgw = vec2(sg.x * ay.y - sg.y * ax.y, sg.y * ax.x - sg.x * ay.x) / det;
			}
			if (g2_fa) {
				fcode = floor(v.a * 255.0 + 0.5);
				v.a = 0.0;
			} else if (g2_streets) {
				v.a = 0.0;
			}
		}
		float wd = texture(woodmap, world / veg_size_px).r;
		// Forest floor: darker and a little greener under the trees.
		col = mix(col, wood_col, wd * 0.55);
		if (board) {
			// Model trees on felt: a darker green sheet cut to the wood's outline (a hand-cut wobble), with fibre
			// grain, a thin lighter rim and a dark line outside it.
			float thr = 0.075 + (vnoise(wm / 2.3 + vec2(4.4, 1.1)) - 0.5) * 0.035;
			float dpx = (wd - thr) / max(fwidth(wd), 1e-4);
			felt_m = smoothstep(-0.7, 0.7, dpx);
			if (felt_m > 0.0 || dpx > -3.0) {
				float fib = hash12(floor(wm / max(0.12, mpp * 1.2)) + vec2(9.1, 2.7));
				vec3 fc = felt_col * (0.9 + 0.2 * fib) * (0.85 + 0.3 * n2) * (1.0 + 0.5 * clamp(wd - 0.2, 0.0, 0.3));
				col = mix(col, fc, felt_m * (ground2 && crown_discs < 0.5 ? 0.9 * 0.4 : 0.9));
				float rim = (1.0 - smoothstep(0.8, 2.2, dpx)) * felt_m;
				col = mix(col, fc * 1.9 + vec3(0.03), rim * 0.55);
				col *= 1.0 - 0.28 * (1.0 - felt_m) * (1.0 - smoothstep(0.0, 3.0, -dpx)) * step(-3.0, dpx);
			}
		}
		float vgate = smoothstep(0.04, 0.14, wd);
		vec2 sh_off = vec2(1.5, 1.7);  // metres, the shadow falls to the lower right
		float vr_s = low ? 0.0 : texture(woodmap, (world - sh_off * ppm) / veg_size_px).r;
		if (ground2 && crown_discs < 0.5 && splat) {
			// The wood's floor without the discs: the litter tile by the drawn density, an edge cut by the wobble that fades out in about 3 m
			float lw = smoothstep(0.015, 0.10, wd + g2_wob(wm) * 0.03);
			vec3 lt = texture(tile_array, vec3(wm / G2_S8, 7.0)).rgb;
			col = mix(col, lt * (0.94 + 0.12 * n2), lw * 0.6);
		}
		if ((wd > 0.03 || vr_s > 0.03) && (crown_discs > 0.5 || !ground2)) {
			// Crowns: rounded clusters sized by the density, shadow to the lower right, a darker scalloped rim.
			vec4 cw = crown_at(wm, wd);
			float cm = smoothstep(-0.12, 0.3, cw.x) * smoothstep(0.27, 0.40, wd);  // discs only where the sim's density is real wood
			if (!low) {
				vec4 cs = crown_at(wm - sh_off, vr_s);
				float sm = smoothstep(-0.2, 0.5, cs.x) * smoothstep(0.04, 0.14, vr_s);
				col *= 1.0 - 0.36 * sm * (1.0 - cm);
			}
			float lit = clamp(-(cw.z + cw.w) * 0.6, -1.0, 1.0);
			vec3 cc = mix(crown_a, crown_b, cw.y) * (0.82 + 0.4 * cw.y);
			cc *= 1.0 + 0.26 * lit + 0.1 * clamp(cw.x * 0.5, 0.0, 1.0);
			float rim = (1.0 - smoothstep(0.0, 0.55, cw.x)) * (0.22 + 0.3 * (1.0 - wd));
			cc *= 1.0 - rim;
			col = mix(col * (1.0 - 0.2 * vgate), cc, cm * 0.92);
		}
		// Settlement ground, main streets and the plaza: paving.
		// worn: packed earth mottled, the plaza lighter and scuffed
		float worn = 0.88 + 0.24 * n2 + (n3 - 0.5) * 0.12;
		vec3 pv = pave_col * worn;
		vec3 pl = pave_col * 1.12 * (0.92 + 0.16 * n3);
		if (splat && (v.g > 0.02 || v.a > 0.02)) {
			vec3 dt = ground2 ? texture(tile_array, vec3(wm / G2_S6, 1.0)).rgb * G2_DIRT_K : texture(tile_array, vec3(wm / 24.0, 1.0)).rgb * 2.0;
			pv = dt * pave_col * 0.95 * worn;
			pl = dt * pave_col * 1.0 * (0.92 + 0.16 * n3);
		}
		if (board) {
			// Streets and plazas as strips of sand: lighter and warmer, with a faint raised edge from the paved mask.
			vec3 sandy = vec3(0.80, 0.69, 0.48) * (0.93 + 0.12 * n3);
			pv = mix(pv, sandy * 0.9, 0.35);
			pl = mix(pl, sandy, 0.45);
			float sa = clamp(v.a, 0.0, 1.0);
			float ed = abs(sa - 0.5) / max(fwidth(sa), 1e-4);
			col = mix(col, col * (1.0 + 0.22 * (0.5 - 0.5 * clamp(dot(normalize(vec2(dFdx(sa), dFdy(sa)) + 1e-6), vec2(-0.7, -0.7)), -1.0, 1.0))), (1.0 - smoothstep(0.6, 2.2, ed)) * step(0.05, sa) * 0.8);
			pave_m = clamp(v.g * 0.7 + sa, 0.0, 1.0);
		}
		float trod = v.g * (splat ? 0.7 : 0.45);
		if (trod_soft && v.g > 0.02) {
			// Bare earth, not a shadow: warmer, half the darkening, a hand-wobbled edge so no cell shows.
			float tw = 0.5 + vnoise(wm / 5.0 + vec2(2.3, 7.7)) * 0.9;
			pv = mix(pv, vec3(0.62, 0.48, 0.31) * worn, 0.45 + 0.35 * trod_floor);
			pv = mix(col, pv, 0.6 + 0.35 * trod_floor);
			trod = clamp(v.g * tw * (1.0 + 0.5 * trod_floor), 0.0, 1.0) * (splat ? 0.7 + 0.25 * trod_floor : 0.45 + 0.4 * trod_floor);
		}
		if (ground2) {
			// the 4 m trodden cells must not show at close range: the edge is cut by the wobble, not by the cell's blur
			trod *= clamp((v.g - 0.10 - g2_wob(wm) * 0.18) / 0.22, 0.0, 1.0);
		}
		col = mix(col, pv, trod);
		// (The native lesson's village: its plaza and streets beaten earth, paler than the floor, not grey.)
		pl = mix(pl, vec3(0.70, 0.58, 0.42) * (0.92 + 0.16 * n3), 0.65 * trod_floor);
		col = mix(col, pl, clamp(v.a, 0.0, 1.0) * (splat ? 0.75 : 0.55));
		// Fields: straw-coloured strips (ploughed earth with the splatted ground).
		float strip = 0.85 + 0.15 * step(0.5, fract(world.y / 30.0));
		if (ground2) {
			if (v.b > 0.02) {
				col = g2_field(col, v.b, fcode, fgw, wm, mpp, n2);
			}
		} else if (splat && v.b > 0.02) {
			vec3 pt = texture(tile_array, vec3(wm / (ground2 ? G2_S8 : 32.0), 4.0)).rgb * 1.25;
			col = mix(col, pt * strip, v.b * 0.8);
		} else {
			col = mix(col, field_col * strip * (0.92 + 0.16 * n2), v.b * 0.55);
		}
		contour_k = 1.0 - v.g * 0.5;
	}
	// A ditch: dark earth, its floor in shadow.
	col = mix(col, ditch_col, ditch * 0.85);
	contour_k *= 1.0 - max(max(sea, ditch), ford);
	if (terrain_on) {
		highp vec2 tp = world / texel_px;
		highp vec2 f0 = floor(tp);
		highp vec2 fr = tp - f0;
		ivec2 i = ivec2(f0);
		highp vec3 a = node(i);
		highp vec3 b = node(i + ivec2(1, 0));
		highp vec3 c = node(i + ivec2(0, 1));
		highp vec3 d = node(i + ivec2(1, 1));
		highp vec3 v = mix(mix(a, b, fr.x), mix(c, d, fr.x), fr.y);
		highp float hm = v.x * (h_range_m / 65535.0);
		hm_w = hm;
		float shade = (v.y * 255.0 - 128.0) / 160.0;
		float grade = v.z * (255.0 / 255.0) * 0.8;
		// Elevation tint (low ground darker and cooler, high ground paler and
		// warmer), then hill shading from the upper left.
		highp float lv0 = (hm - h_base_m) / minor_m;
		highp float hq = h_base_m + floor(lv0 + 0.5) * minor_m;   // the band's own height
		float e = clamp((mix(hm, hq, terrace * 0.8) - h_mid_m) / tint_span_m, -1.0, 1.0);
		vec3 tint = e < 0.0 ? mix(base_col, low_col, -e) : mix(base_col, high_col, e);
		col = col + (tint - base_col);
		// Lit slopes brighten less than shaded ones darken (no washed-out crests).
		// Foam steps: the step tops are flat, so the hill shade fades there and the risers carry the light.
		highp float fw0 = fwidth(lv0);
		bool stepsOn = ob_on > 0.5 && ob_fine > 0.5 && ob_fq.x > 0.0;   // pass 6: real foam steps (the tops are flat)
		float tf0 = stepsOn ? 1.0 : 1.0 - smoothstep(0.1, 0.2, fw0);
		float tshade = shade * (1.0 - 0.6 * terrace * tf0);
		col *= 1.0 + shade_k * (tshade > 0.0 ? tshade * 0.7 : tshade * (terrace > 0.0 ? 0.62 : 1.0)) * (1.0 - sea);
		// Slopes darken a little; steep ground and, on hill maps, ground
		// above the tree line turns to bare rock (less in the woods).
		float wood = veg_on ? texture(woodmap, world / veg_size_px).r : 0.0;
		col *= 1.0 - (stepsOn ? 0.05 : 0.2) * smoothstep(0.08, 0.45, grade) * (1.0 - sea);
		if (terrace > 0.0) {
			// Slope tone: steep grass turns to bare earth before it turns to rock.
			vec3 earth = mix(rock_col, base_col, 0.45) * 0.95;
			col = mix(col, earth * (1.0 + 0.5 * shade), terrace * (stepsOn ? 0.12 : 0.42) * smoothstep(0.12, 0.34, grade) * (1.0 - sea));
		}
		float hf = hm / h_range_m;
		float above = smoothstep(tree_line, tree_line + 0.12, hf + (n2 - 0.5) * 0.18);
		float rock = max(smoothstep(0.2, 0.5, grade + (n2 - 0.5) * 0.12), above * 0.7);
		rock *= (1.0 - wood * 0.7) * (1.0 - sea) * (1.0 - ford);
		rock_o = rock;
		vec3 rc = rock_col * (0.88 + 0.24 * n3);
		if (splat && rock > 0.02) {
			rc = ground2 ? texture(tile_array, vec3(wm / G2_S6, 2.0)).rgb * (rock_col / G2_ROCK_MEAN) * 0.95
				: texture(tile_array, vec3(wm / 24.0, 2.0)).rgb * (rock_col / vec3(0.5)) * 0.95;
		}
		col = mix(col, rc * (1.0 + shade_k * shade * 0.8), rock * 0.78);
		// Contours at h_base + (k + 0.5) * minor_m: the plain (the commonest
		// height) lies midway between two lines, never on one.
		highp float lv = (hm - h_base_m) / minor_m;
		highp float fw = fwidth(lv);
		highp float dist = abs(fract(lv) - 0.5);
		float k = floor(lv);
		if (stepsOn) {
			// Pass 6, true foam steps: the lift is quantised into these same bands (board_view.gdshaderinc ob_quant), so each
			// riser is a ramp of the first RAMP of a band's height, a vertical face on the board. The face is darker (and
			// lit or shaded by the way it looks), the step's top edge has a lit lip, the step below a soft foot shadow.
			float u = fract(lv + 0.5);
			highp vec2 gdir = vec2((b.x - a.x) + (d.x - c.x), (c.x - a.x) + (d.x - b.x));
			float lvpm = length(gdir) * (h_range_m / 65535.0) * 0.25 / minor_m;   // bands per metre along the slope
			float t = clamp(u / ob_fq.w, 0.0, 1.0);
			float face = smoothstep(0.0, 0.2, t) * (1.0 - smoothstep(0.8, 1.0, t)) * step(u, ob_fq.w) * (1.0 - sea);
			float lipw = clamp(0.5 * lvpm, 0.01, 0.12);
			float lip = (1.0 - smoothstep(0.0, lipw, u - ob_fq.w)) * step(ob_fq.w, u) * (1.0 - sea);
			float footw = clamp(1.4 * lvpm, 0.02, 0.3);
			float foot = (1.0 - smoothstep(0.0, footw, 1.0 - u)) * (1.0 - sea) * (1.0 - face);
			float foot2 = (1.0 - smoothstep(0.0, ob_fq.w * 0.5, u)) * step(u, ob_fq.w) * (1.0 - sea);
			float steep = smoothstep(0.0, 0.03, lvpm);
			float rl = clamp(dot(gdir / (length(gdir) + 1e-3), vec2(0.7071)) * 1.5, -1.0, 1.0);
			vec3 earthf = mix(rock_col, base_col, 0.5) * 0.9;   // the cut face: bare foam, a little earthier than the flock
			col = mix(col, earthf * (1.0 + 0.35 * shade), terrace * face * steep * 0.3);
			col *= 1.0 + terrace * face * steep * (rl > 0.0 ? 0.18 * rl - 0.14 : 0.30 * rl - 0.14);
			col = mix(col, vec3(0.86, 0.83, 0.68), terrace * face * steep * 0.09);
			col = mix(col, vec3(0.93, 0.9, 0.74), terrace * lip * steep * 0.32);
			col *= 1.0 + terrace * lip * steep * 0.12;
			float shaded = 0.25 + 0.75 * smoothstep(0.1, -0.5, rl);   // the lamp is upper left: a foot shadow falls to the lower right
			col *= 1.0 - terrace * (foot * 0.3 + foot2 * 0.3) * shaded * steep;
		} else if (terrace > 0.0) {
			// Layered-foam steps (tabletop pass 2)
			// on the upper-left faces and shaded on the lower-right ones (the NW hill shade), a pale lip along its
			// top edge and a thin dark shadow line at its foot; fades out where bands crowd.
			float tf = 1.0 - smoothstep(0.1, 0.2, fw);
			float u = fract(lv + 0.5);
			float gate = max(smoothstep(0.02, 0.2, grade), 0.45) * tf * (1.0 - sea);
			highp float fwc = max(fw, 1e-4);
			float rpx = u / fwc;
			float rwpx = clamp(0.2 / fwc, 2.0, 8.0);
			float riser = (1.0 - smoothstep(rwpx - 0.8, rwpx + 0.8, rpx)) * gate;
			float lip = riser * smoothstep(rwpx - 2.4, rwpx - 1.2, rpx);
			float foot = (1.0 - smoothstep(0.7, 2.3, (1.0 - u) / fwc)) * gate * (1.0 - riser);
			// which way the face looks: lit where the ground falls away to the upper left (height rises to the lower right)
			highp vec2 gdir = vec2((b.x - a.x) + (d.x - c.x), (c.x - a.x) + (d.x - b.x));
			float rl = clamp(dot(gdir / (length(gdir) + 1e-3), vec2(0.7071)) * 1.5, -1.0, 1.0);
			col *= 1.0 + terrace * riser * (rl > 0.0 ? 0.26 * rl : 0.42 * rl);
			col = mix(col, vec3(0.86, 0.83, 0.68), terrace * riser * 0.07 * (0.5 + 0.5 * (rl * 0.5 + 0.5)));
			col *= 1.0 + terrace * lip * 0.15;
			col *= 1.0 - terrace * foot * 0.3;
		}
		bool major = abs(mod(k, major_every) - floor(major_every * 0.5)) < 0.5;
		// Fade where lines would be packed tighter than ~6 px (minor) or
		// ~8 px apart (major), so a zoomed-out hill is shaded, not hatched.
		contour_k *= stepsOn ? 0.0 : 1.0;
		if (ob_on > 0.5 && board && !low && sea < 0.5 && ob_in > 0.5 && fake_lamp > 0.5) {
			// Pass 6, the lamp on the hills (the oblique view's diorama only): a soft cast shadow on the lee of a rise (lamp
			// upper left; the ground towards it is higher, scaled by how much), and a lit rim along a crest that faces it.
			vec2 ld = fake_ld;   // (0.6154, 0.7882): normalised (0.55, 0.7), world x right, y down; the lamp at -ld
			highp float h3 = hm_at(world - ld * 3.0 * ppm);
			highp float h8 = hm_at(world - ld * 8.0 * ppm);
			highp float ha = hm_at(world + ld * 3.0 * ppm);
			float cast_s = smoothstep(0.3, 2.4, h3 - hm) * 0.55 + smoothstep(0.8, 5.0, h8 - hm) * 0.45;
			col *= mix(vec3(1.0), vec3(0.74, 0.8, 0.9), 0.3 * cast_s * (1.0 - rock_o * 0.5));
			float convex = smoothstep(0.04, 0.35, hm - 0.5 * (h3 + ha));
			float facing = smoothstep(0.1, 0.9, hm - h3);
			col += vec3(0.1, 0.095, 0.06) * convex * facing;
		}
		if (major) {
			float fade = 1.0 - smoothstep(0.35, 0.6, fw);
			col = mix(col, major_col.rgb, major_col.a * contour_k * fade * line_a(dist, fw, 0.75));
		} else {
			float fade = 1.0 - smoothstep(0.1, 0.17, fw);
			col = mix(col, line_col.rgb, line_col.a * contour_k * fade * line_a(dist, fw, 0.5));
		}
	}
	// The weather pass: the season's grade on the ground (not water, little on streets), under the snow and the tracks.
	float veg_k = (1.0 - sea) * (1.0 - ford) * (1.0 - 0.6 * pave_m);
	if (veg_k > 0.001) {
		col = mix(col, wx_veg(col), veg_k);
	}
	if (wx_surf.y > 0.001) {
		// Snow cover (the weather pass): the board toward white, a little of its own tone and relief kept, less on bare rock
		// and the steep faces, none on water; the tracks below stamp dark prints into it.
		float lum0 = dot(col, vec3(0.3, 0.59, 0.11));
		float sk = wx_surf.y * (1.0 - sea) * (1.0 - ford) * (1.0 - 0.45 * rock_o) * (1.0 - 0.5 * pave_m);
		vec3 snow_c = vec3(0.90, 0.93, 0.99) * (0.86 + 0.5 * (lum0 - 0.35)) * (0.96 + 0.08 * n2);
		col = mix(col, snow_c, clamp(sk * 0.92, 0.0, 1.0));
	}
	if (marks_size_px.x > 0.0 && sea < 0.5 && ford < 0.5) {
		// Tracks on the board: trodden ground darker and a little browner (more on bare earth patches), ruts as dark lines,
		// hoof churn clodded. The stamp strength by ground kind is the layer's own table.
		vec2 mu = world / marks_size_px;
		if (mu.x >= 0.0 && mu.y >= 0.0 && mu.x <= 1.0 && mu.y <= 1.0) {
			vec3 mk = texture(marks_tex, mu).rgb;
			if (mk.r + mk.g + mk.b > 0.01) {
				// Worn ground: the grass trodden down to bare earth, a ragged-edged patch (a noise threshold on the wear, so
				// the edge breaks up and a thin trail is patchy), tan on grass and darker on ground that was earth already
				// (bare patches, streets). Footprints are drawn after this block (prints_dark).
				// Ruts: two dark lines. Hoof churn: clods.
				float bare = (0.85 + 0.4 * earthm) * 0.62;
				float thr = low ? 0.25 : 0.05 + 0.62 * vnoise(wm / 1.1 + vec2(2.1, 6.4)) + 0.3 * (n3 - 0.5);
				float far_k = smoothstep(0.25, 0.7, mpp);
				float wear = smoothstep(thr - 0.08, thr + 0.08, mk.r * bare);
				float damp = max(max(pave_m, earthm), 0.0);
				vec3 dirt = vec3(0.34, 0.265, 0.15) * (1.0 - 0.3 * damp) * (0.85 + 0.3 * n2);   // (wet brown earth)
				dirt *= 1.0 - 0.28 * wx_surf.z;   // (the weather pass: mud is darker)
				dirt = mix(dirt, vec3(0.62, 0.6, 0.6), wx_surf.y * 0.55);   // (trodden snow: slush, greyer than the earth)
				// (the ground pass: where the marks are nearly zero nothing shows; the old threshold let a speck through wherever it dipped to 0)
				float mk_gate = ground2 ? smoothstep(0.03, 0.09, max(mk.r, max(mk.g, mk.b))) : 1.0;
				wear *= mk_gate;
				col = mix(col, dirt, wear * (0.5 + 0.3 * far_k));   // (a faint wear near, where the prints read; the far look)
				float rut = smoothstep(0.1, 0.6, mk.g) * 0.85;
				col = mix(col, dirt * 0.7, rut);
				float clod = low ? 0.0 : step(0.62, hash12(floor(wm / 0.45) + vec2(3.3, 8.8)));   // (dark clods of turned earth)
				float hoof = smoothstep(thr - 0.1, thr + 0.1, mk.b * bare) * (0.4 + 0.45 * far_k) * mk_gate;   // (fainter near: the hoof prints carry it)
				col = mix(col, mix(dirt * 1.05, dirt * 0.58, clod), hoof);
			}
		}
	}
	if (prints_win.z > 0.0 && sea < 0.5 && ford < 0.5) {
		// Footprints (game/print_layer.gd): dark, soft-edged, darker on streets, earth and damp ground than on grass.
		float pk = prints_dark(wm, mpp);
		if (pk > 0.0) {
			float damp_p = max(max(pave_m, earthm), 0.0);
			vec3 pdirt = vec3(0.34, 0.265, 0.15) * 0.5 * (1.0 - 0.25 * damp_p);
			col = mix(col, pdirt, pk * (0.6 + 0.4 * damp_p) * 0.85);
		}
	}
	if (board) {
		// Flock on open ground (not on streets, plazas, the felt under woods, water, bare rock or wet sand) and
		// static-grass tufts close up; fields take the flock too, so a field decal's flock square shows it.
		float open_m = (1.0 - pave_m) * (1.0 - sea) * (1.0 - ford) * (1.0 - rock_o * 0.85) * (1.0 - wet * 0.7) * (1.0 - felt_m * 0.8);
		if (open_m > 0.02) {
			col *= mix(vec3(1.0), flock_mul(wm, mpp), open_m);
			if (tufts_on) {
				vec2 tt = tuft_at(wm, mpp);
				if (tt.x > 0.0) {
					col = mix(col, col * vec3(0.94, 1.3, 0.78) * tt.y, tt.x * open_m * 0.85);
				}
			}
		}
	}
	// Wet sand along the banks and the shore: darker, sandy, ragged edge.
	if (wet > 0.0) {
		float w2 = clamp(wet * (0.75 + 0.6 * n3), 0.0, 1.0) * (1.0 - sea) * (1.0 - ford);
		float wstrip = 0.0;
		if (ground2) {
			// the ground pass: the band's edge cut at the wobbled threshold (crisp and ragged, not the 4 m cells' blur), a darker wet strip along the water
			float wth = 0.42 + g2_wob(wm) * 0.22;
			w2 = smoothstep(wth - max(wetw * 0.6, 0.004), wth + max(wetw * 0.6, 0.004), wet) * (0.9 + 0.1 * n3) * (1.0 - sea) * (1.0 - ford);
			float wdm = (0.5 - wr) * mpp / max(wfw, 1e-5);   // metres from the waterline, on the land side
			wstrip = (1.0 - smoothstep(0.15, 0.9 + 0.5 * n3, wdm + g2_wob(wm) * 0.3)) * w2 * (1.0 - sea) * step(0.001, wfw);
		}
		vec3 sc = sand_col * (0.9 + 0.2 * n2);
		if (splat) {
			sc = ground2 ? texture(tile_array, vec3(wm / G2_S8, 3.0)).rgb * (sand_col / G2_SAND_MEAN)
				: texture(tile_array, vec3(wm / 20.0, 3.0)).rgb * (sand_col / vec3(0.76, 0.685, 0.49));
		}
		col = mix(col, sc, w2 * 0.8);
		col *= 1.0 - 0.18 * w2;
		col *= 1.0 - 0.3 * wstrip;
	}
	if ((sea_on || riv_on) && sea > 0.0) {
		// Water of its place: the colour is the depth. The bottom's own colour shows through the clear shallows with the red taken out
		// first, then the clear tone, then the deep one; the surface has two or three scales of small waves that travel with the
		// breeze, the sky thrown back at a grazing eye, a little sun glitter, and a soft lace where it meets the land.
		float t = TIME;
		bool is_river = riv_on && rivw > wr - 0.001 && rivw > 0.0;
		float wdm_w = (wr - 0.5) * mpp / max(wfw, 1e-5);   // metres from the waterline on the water side
		float dep;
		if (is_river) {
			// The depth profile across the channel (the rivmap's alpha: the distance to the bank, baked): shallow margins where the bed
			// shows, the deepest water in the middle.
			dep = 0.2 + 3.0 * smoothstep(0.0, 1.0, rivprof);
			dep = min(dep, 0.2 + 2.5 * max(wdm_w, 0.0));
		} else {
			dep = min(0.2 + dsea * 0.085, 30.0);
			dep = min(dep, 0.15 + 0.5 * max(wdm_w, 0.0));
		}
		dep = max(dep, 0.05);
		float clar = max(wl_par.x, 0.1);
		float dc = dep / clar;
		vec3 bed = wl_bed;
		if (!low) {
			bed *= 0.88 + 0.24 * vnoise(wm / 5.5 + vec2(4.4, 1.9));
		}
		vec3 wcol;
		if (is_river) {
			wcol = mix(wl_clear, wl_mid, smoothstep(0.35, 1.4, dep));
			wcol = mix(wcol, wl_deep, smoothstep(1.4, 3.0, dep) * 0.75);
		} else {
			// The sea's ramp is the distance from the shore (the clear sea reaches a little farther out): the clear tone to about 45 m,
			// the mid tone by about 100 m, the deep tone from 110 to 210 m.
			float sdm = dsea / pow(clar, 0.35);
			wcol = mix(wl_clear, wl_mid, smoothstep(45.0, 100.0, sdm));
			wcol = mix(wcol, wl_deep, smoothstep(110.0, 210.0, sdm));
		}
		vec3 bt = bed * exp(-vec3(0.55, 0.14, 0.07) * dc * 0.9);
		float vis = exp(-dc * 0.9);
		vec3 water = mix(wcol, bt, vis);
		float foam = 0.0;
		vec2 wd = normalize(wl_wind + 1e-4);
		vec2 wnrm = normalize(wgr + 1e-6);   // toward the water's inside
		if (!low) {
			// Caustics on the bottom: bright netted lines in clear shallows only (none under cloud, none in murky water).
			float cau = (is_river ? 0.0 : 1.0) * (1.0 - smoothstep(0.4, 2.2 * clar, dep)) * smoothstep(0.45, 1.0, clar) * (1.0 - wl_ovc);
			if (cau > 0.01 && mpp < 1.0) {
				float c1 = 1.0 - abs(2.0 * vnoise(wm / 2.2 + vec2(t * 0.25, -t * 0.17)) - 1.0);
				float c2 = 1.0 - abs(2.0 * vnoise(wm / 1.3 - vec2(t * 0.18, t * 0.23) + 7.3) - 1.0);
				water += vec3(0.10, 0.13, 0.10) * smoothstep(0.5, 0.95, c1 * c2) * cau * (1.0 - smoothstep(0.4, 1.0, mpp));
			}
			// The surface: three scales of waves before the breeze (a river's flow if the map has one), phases warped so nothing tiles.
			bool flows = dot(wl_flow, wl_flow) > 0.01;
			vec2 wv = flows ? normalize(wl_flow) : wd;
			float spd = flows ? 1.6 : 1.0;
			float rg = wl_par.z * (flows ? 0.8 : 1.0);
			vec2 wp1 = vec2(-wv.y, wv.x);
			float wpw = vnoise(wm / 13.0 + vec2(1.3, 9.1));
			float ph1 = dot(wm, wv) / 7.5 * 6.283 - t * 1.5 * spd + 2.6 * wpw;
			float ph2 = dot(wm, wv * 0.94 + wp1 * 0.34) / 3.1 * 6.283 - t * 2.3 * spd + 2.2 * vnoise(wm / 6.1 + vec2(7.7, 2.2));
			float ph3 = dot(wm, wv * 0.7 - wp1 * 0.71) / 1.25 * 6.283 - t * 3.1 * spd + 3.0 * vnoise(wm / 2.7 + vec2(3.9, 5.5));
			float l3 = 1.0 - smoothstep(0.35, 0.9, mpp);
			float l1 = 1.0 - smoothstep(1.6, 3.5, mpp);
			float l2 = 1.0 - smoothstep(0.6, 1.5, mpp);
			vec2 gs_big = wv * (cos(ph1) * 0.060 * 0.84) * l1 + (wv * 0.94 + wp1 * 0.34) * (cos(ph2) * 0.045 * 2.0) * l2;
			vec2 gs_fine = (wv * 0.7 - wp1 * 0.71) * (cos(ph3) * 0.016 * 5.0) * l3;
			vec2 gs = gs_big + gs_fine;
			vec3 wn = normalize(vec3(-gs.x * rg, 1.0, -gs.y * rg));
			// the lamp lights and darkens the wave faces: light and dark facets (the slopes are a few percent, so the gain is large)
			water *= 1.0 + (is_river ? 0.8 : 1.15) * rg * (gs_big.x * fake_ld.x + gs_big.y * fake_ld.y) + 0.3 * (wn.x * -fake_ld.x + wn.z * -fake_ld.y);
#ifdef V3D
			vec3 vw = normalize(wl_vw);
#else
			vec3 vw = vec3(0.0, 1.0, 0.0);
#endif
			float cv = clamp(dot(wn, vw), 0.0, 1.0);
			float fr = 0.02 + 0.98 * pow(1.0 - cv, 5.0);
			float far_k = 1.0 - 0.5 * smoothstep(0.5, 2.0, mpp);
			// the sky: the grazing term, and a broad soft one that grows as the eye comes down, so the far reach lifts toward the sky
			float broad = (is_river ? 0.4 : 0.25) * (1.0 - cv);
			water = mix(water, wl_sky * (0.78 + 0.22 * wn.y), clamp((fr * 1.1 + broad) * wl_par.w, 0.0, 0.6) * far_k);
			if (is_river) {
				// sparse bright streaks along the channel, drifting slowly (none under cloud)
				float s1 = vnoise(vec2(wm.x * 0.20 - t * 0.30, wm.y * 1.0) + 5.0);
				float s2 = vnoise(vec2(wm.x * 0.55 - t * 0.45, wm.y * 2.4) + 11.0);
				float stk = smoothstep(0.66, 0.9, s1 * 0.55 + s2 * 0.45 + 0.1 * (vnoise(wm / 9.0) - 0.5));
				water += wl_sky * stk * 0.30 * (1.0 - wl_ovc) * (1.0 - smoothstep(1.5, 4.0, mpp)) * smoothstep(0.3, 1.2, dep);
			}
			vec3 Ld = normalize(vec3(-fake_ld.x * 0.8, 0.85, -fake_ld.y * 0.8));
			float gl = pow(max(dot(wn, normalize(Ld + vw)), 0.0), 130.0);
			water += vec3(1.0, 0.96, 0.84) * gl * 0.32 * (1.0 - wl_ovc) * (1.0 - smoothstep(0.6, 1.8, mpp));
		}
		// The lace at the waterline: a soft line broken by noise, breathing in and out; more on windward shores and in a blow.
		float sdist = wr < 0.97 ? wdm_w : max(dsea, 2.0);
		if (is_river) {
			sdist = wdm_w;
		}
		float wx_blow = clamp(wx_surf.x * 0.5 + wl_ovc * 0.5, 0.0, 1.0);
		float fk = wl_par.y * (0.75 + 0.45 * clamp(dot(wd, -wnrm), -1.0, 1.0)) * (1.0 + 0.6 * wx_blow);
		float br = 0.5 + 0.5 * sin(t * 0.85 + wm.x * 0.06 + wm.y * 0.043 + (low ? 0.0 : 2.0 * vnoise(wm / 17.0)));
		float lacen = low ? 0.7 : smoothstep(0.28, 0.72, vnoise(wm / 1.4 + vec2(t * 0.1, -t * 0.07)) * 0.65 + vnoise(wm / 0.6) * 0.35);
		float reach = (is_river ? 0.14 : 0.35) + (is_river ? 0.3 : 1.3) * br * fk;
		foam = (1.0 - smoothstep(0.0, reach, sdist - 0.05)) * (0.3 + 0.7 * lacen) * smoothstep(-0.4, 0.1, sdist) * clamp(fk, 0.0, 1.6);
		foam += (is_river ? 0.0 : 1.0) * smoothstep(0.7, 0.95, vnoise(wm / 5.0 + vec2(t * 0.1, 2.0)) ) * (1.0 - smoothstep(1.5, 4.0, sdist)) * 0.15 * wl_par.y * wx_blow;
		float wdpx = (wr - 0.5) / max(wfw, 1e-4);   // pixels inside the shore line
		col = mix(col, water, sea);
		col = mix(col, vec3(0.90, 0.94, 0.93), clamp(foam, 0.0, 1.0) * (board ? 0.62 : 0.45));
		if (is_river) {
			// the thin pale edge at the water's margin, drawn against the grass
			float lwr = max(0.3, mpp * 0.9);
			float pe = (1.0 - smoothstep(0.0, lwr, wdm_w)) * smoothstep(-0.1 * lwr, 0.0, wdm_w);
			col = mix(col, vec3(0.80, 0.86, 0.78), pe * 0.45 * sea);
		}
		if (board) {
			// The cut edge where the resin meets the board: a soft dark meniscus line.
			col *= 1.0 - 0.3 * (1.0 - smoothstep(0.5, 1.5, abs(wdpx)));
			if (resin_on) {
				// Glossy specular band just inside the edge (brighter on the banks facing the lamp, upper left).
				float band = smoothstep(1.4, 2.8, wdpx) * (1.0 - smoothstep(5.0, 12.0, wdpx));
				col += vec3(0.8, 0.9, 0.95) * band * (0.14 + 0.28 * clamp(dot(wnrm, vec2(0.7071, 0.7071)), 0.0, 1.0)) * sea;
			}
		}
	}
	if (riv_on && sea < 0.5 && ford < 0.5) {
		// The wet line on the bank: a thin dark line at the river's edge on the land side.
		float lwb = max(0.45, mpp * 1.1);
		float wdl = (0.5 - wr) * mpp / max(wfw, 1e-5);
		col *= 1.0 - 0.34 * (1.0 - smoothstep(0.0, lwb, wdl)) * step(0.0, wdl);
	}
	if (riv_on && ford > 0.0) {
		// The ford: the whole width is shallow, so it is lighter than the channel: the water's clear tone over a pale grey-green
		// gravel bed, with riffles (short broken white flecks across the flow) and a light edge where it meets the deep water.
		float t = TIME;
		float gravel = 0.5 + 0.5 * sin(wm.x * 2.0 + sin(wm.y * 2.4) * 1.9) * sin(wm.y * 1.7 + wm.x * 0.5);
		vec3 shallow = mix(wl_clear, wl_sky, 0.32) * (0.94 + 0.1 * gravel);
		col = mix(col, shallow, ford * 0.94);
		float rif = 0.0;
		if (!low) {
			float cur = vnoise(vec2(wm.x * 1.5 - t * 0.9, wm.y * 0.45) + 3.0);
			float cur2 = vnoise(vec2(wm.x * 3.1 - t * 1.3, wm.y * 0.9) + 9.0);
			rif = smoothstep(0.60, 0.80, cur * 0.6 + cur2 * 0.4) * (1.0 - smoothstep(1.2, 3.0, mpp)) * (1.0 - 0.6 * wl_ovc);
			col = mix(col, vec3(0.94, 0.97, 0.96), rif * ford * 0.6);
		}
		float lip = ford * (1.0 - ford) * 4.0;
		col = mix(col, vec3(0.85, 0.9, 0.88), lip * 0.35);
	}
	// Faint 50 m grid, about one pixel wide at any zoom.
	highp vec2 g = world / grid_px;
	highp vec2 gd = abs(fract(g - 0.5) - 0.5);
	highp vec2 gw = fwidth(g);
	float ga = max(line_a(gd.x, gw.x, 0.5), line_a(gd.y, gw.y, 0.5));
	col = mix(col, vec3(1.0), grid_alpha * ga);
	if (splat) {
		float lm = dot(col, vec3(0.3, 0.59, 0.11));
		col = clamp(mix(vec3(lm), col, splat_sat), 0.0, 1.0);
	}
	// The weather pass: the rain's wet darkening (the season's grade is applied before the snow and the tracks).
	col *= 1.0 - 0.17 * wx_surf.x * (1.0 - sea) * (1.0 - ford);
	return col;
}
