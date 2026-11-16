shader_type spatial;
// 2026-11-16 (game/plants3d.gd draws them): wind sway (grows with the height over the foot, none at the foot), a per-plant shade
// (INSTANCE_CUSTOM.b), the canopy cut away in a dither over men standing under it (INSTANCE_CUSTOM.g 1.0: the trees; the tree
// layer's occupancy texture), the season's grade and snow on what looks up. INSTANCE_CUSTOM: r culture (0), g fade 0/1, b shade,
// a sway factor.
// The plants' models (tools/battlekit/export_town.py "plants", keys pl_*): the towns' shader with the atlas's alpha as a cut-out
// (palm fronds, tufts, reeds) and both faces drawn.
// The towns' models (tools/battlekit/export_town.py; game/town3d.gd): the kit's mesh shader with a baked vertex occlusion (UV2.y)
// in place of the occlusion baked into the kit's textures; the same palette, deck fit, weather and light.
// The 3D battle view's kit pieces as meshes (step two, 2026-11-06; game/kit3d.gd, game/view3d.gd _build_meshes): a MultiMesh
// per piece kind, the instance's custom data its culture. The baked painted albedo (tools/battlekit/export3d.py: the kit's own
// materials times a soft ambient occlusion; the masked parts grey) recoloured by the culture's palette through the vertex's
// mask class (UV2.x: 1.0 none / 0.7 roof / 0.4 plaster / 0.1 accent, the kit atlases' classes), lit as battlekit.gdshader
// lights the painted sprites (an ambient with a sky term and one half-Lambert key, normalised so a face looking up reads at its
// painted value) with the key along the 3D lamp (key_dir, the world lamp's direction: the same faces lit from every yaw), then
// the battle look's saturation and contrast; the lamp adds only its shadows (as the kit's cards: lit 1.0, in shadow 0.71). No
// texture read in the vertex stage (the compatible path's rule): the ground's height is in the instance's transform.
render_mode diffuse_lambert, specular_disabled, cull_disabled;
#include "res://game/weather.gdshaderinc"

uniform sampler2D kit_tex : filter_linear_mipmap, repeat_disable;
uniform vec3 stone_tint[8];
uniform vec3 pal_r[8];
uniform vec3 pal_g[8];
uniform vec3 pal_b[8];
uniform float amb = 0.66;
uniform float key = 0.55;
uniform float sat = 0.86;
uniform float contrast = 1.04;
uniform vec3 key_dir = vec3(-0.40, 0.77, -0.50);   // world, toward the light
uniform sampler2D occ : filter_linear, repeat_disable;   // the tree layer's occupancy of men (4 m cells, R)
uniform vec2 occ_scale = vec2(1.0); // metres -> uv (1 / texture size in metres)
uniform float fade_keep = 0.38;     // the share of a canopy's pixels kept over men
uniform float sway_k = 0.012;       // metres of sway at 12 m high: calm .. storm
uniform float wind_lean = 0.0;      // a steady lean downwind (0 .. 0.6)
uniform vec2 wind_dir = vec2(0.958, 0.287);
uniform vec3 cam_b = vec3(0.0, 0.643, 0.766);   // (view3d.gd's card_mats set it: the shadow pass is told by it)

varying vec3 w_nrm;
varying float culture;
varying float mclass;
varying float occ_ao;
varying float shade_k;
varying float fade_on;
varying float local_h;
varying vec2 foot_xz;
varying float shadow_pass;

void vertex() {
	culture = INSTANCE_CUSTOM.r;
	fade_on = INSTANCE_CUSTOM.g;
	shade_k = INSTANCE_CUSTOM.b > 0.0 ? INSTANCE_CUSTOM.b : 1.0;
	vec3 foot = MODEL_MATRIX[3].xyz;
	foot_xz = foot.xz;
	float sy = length(MODEL_MATRIX[1].xyz);
	float sx = max(length(MODEL_MATRIX[0].xyz), 0.0001);
	float h = max(VERTEX.y, 0.0) * sy;
	local_h = h;
	// Wind: the sway grows with the height squared over the foot (a trunk bends, a frond tip travels), each plant on its own phase.
	float ph = foot.x * 0.37 + foot.z * 0.53;
	float wv = sin(TIME * (1.2 + wind_lean) + ph) * 0.6 + sin(TIME * 2.7 + ph * 1.9) * 0.4;
	float amt = sway_k * INSTANCE_CUSTOM.a * h * h / 12.0 * (wv + wind_lean * 2.0);
	vec3 xa = MODEL_MATRIX[0].xyz / sx;
	vec3 za = MODEL_MATRIX[2].xyz / sx;
	VERTEX += vec3(dot(vec3(wind_dir.x, 0.0, wind_dir.y), xa), 0.0, dot(vec3(wind_dir.x, 0.0, wind_dir.y), za)) * amt / sx;
	shadow_pass = dot(INV_VIEW_MATRIX[2].xyz, cam_b) < 0.999 ? 1.0 : 0.0;
	mclass = UV2.x;
	occ_ao = UV2.y;
	w_nrm = MODEL_NORMAL_MATRIX * NORMAL;
}

float bayer4(vec2 p) {
	int x = int(mod(p.x, 4.0));
	int y = int(mod(p.y, 4.0));
	int i = x + y * 4;
	const float B[16] = float[16](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
	return (B[i] + 0.5) / 16.0;
}

void fragment() {
	vec4 a4 = texture(kit_tex, UV);
	vec3 a = a4.rgb;
	ALPHA = a4.a;
	ALPHA_SCISSOR_THRESHOLD = 0.45;
	if (fade_on > 0.5 && shadow_pass < 0.5 && local_h > 1.8) {
		// Men under the canopy: a dithered cut-out of what is over them (no blending; the trunk and the foot stay).
		float o = texture(occ, foot_xz * occ_scale).r;
		float keep = mix(1.0, fade_keep, smoothstep(0.05, 0.5, o));
		if (bayer4(FRAGCOORD.xy) >= keep) {
			discard;
		}
	}
	bool palm = culture > 7.5;
	int ci = clamp(int(culture + 0.5) - (palm ? 8 : 0), 0, 7);
	vec3 col = a * occ_ao * shade_k;
	float mc = mclass;
	if (mc > 0.85) {
		if (palm) {
			float al = dot(a, vec3(0.3, 0.59, 0.11));
			col = mix(col, col * vec3(0.70, 0.76, 0.86), smoothstep(0.43, 0.52, al));
		}
		col *= stone_tint[ci];
	} else {
		vec3 p = mc > 0.55 ? pal_r[ci] : (mc > 0.25 ? pal_g[ci] : pal_b[ci]);
		col *= p / 0.85;
	}
	col = wx_veg(col);
	vec3 N = normalize(w_nrm) * (FRONT_FACING ? 1.0 : -1.0);
	if (wx_surf.y > 0.001) {
		// Snow on the roofs (the mask class 0.7) and the faces that look up (the weather pass).
		float roof = mclass > 0.55 && mclass < 0.85 ? 1.0 : 0.0;
		// Every face that looks up (wall tops, walks, decks, parapet and merlon tops, drums, rubble) takes it, the baked paint's own
		// grain breaking the edge so it is not flat paint; no snow on a vertical face. A few instructions.
		float grain = dot(a, vec3(0.3, 0.59, 0.11)) - 0.5;
		float up = smoothstep(0.5, 0.8, N.y + grain * 0.25);
		col = wx_snow_on(col, max(roof * (0.5 + 0.5 * smoothstep(0.2, 0.8, N.y)), up));
	}
	vec3 L = normalize(key_dir);
	// (half-Lambert and a floor: the painted sprites light a wall turned from the key at about 0.6 of its paint, not black)
	float diff = clamp(dot(N, L) * 0.5 + 0.5, 0.0, 1.0);
	float hemi = 0.5 + 0.5 * N.y;
	float lf = (amb * (0.7 + 0.3 * hemi) + key * diff) / (amb + key * (0.5 + 0.5 * L.y));
	lf = 0.25 + 0.75 * lf;
	col *= lf;
	float lum = dot(col, vec3(0.3, 0.59, 0.11));
	col = mix(vec3(lum), col, sat);
	col = (col - 0.5) * contrast + 0.5;
	ALBEDO = clamp(col, 0.0, 1.0);
}

// (A face turned from the lamp is already darkened by the key above: the shadow counts only on faces the lamp reaches, so a
// wall in its own shade is not darkened twice.)
void light() {
	float att = mix(1.0, ATTENUATION, smoothstep(0.0, 0.25, dot(NORMAL, LIGHT)));
	// (A point light, the muzzle flash's, adds its share only where its own falloff reaches: the flat 0.45 share was added to every
	// fragment of an object a flash's box touched, the multimesh's whole town; smooth to zero at the light's range (a window on the omni falloff, which is about d^-1.3 inside the range), 2026-11-11.)
	float reach = LIGHT_IS_DIRECTIONAL ? 1.0 : smoothstep(0.0, 0.04, ATTENUATION);
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * (0.45 + 0.29 * att) * reach;
}
