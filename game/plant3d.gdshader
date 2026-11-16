shader_type spatial;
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

varying vec3 w_nrm;
varying float culture;
varying float mclass;
varying float occ;

void vertex() {
	culture = INSTANCE_CUSTOM.r;
	if (INSTANCE_CUSTOM.g > 0.0) {
		// A tower's (or bastion's) deck at the walk's height (custom: g the deck's height in the mesh, b the walk's height in
		// metres, a the scale of what stands above the deck): the body under the deck is squeezed or stretched to it, the
		// parapet above keeps its own size, so the men the sim stands at the walk's height stand on the deck.
		float sz = max(length(MODEL_MATRIX[1].xyz), 0.0001);
		float deck = INSTANCE_CUSTOM.g;
		float to = INSTANCE_CUSTOM.b / sz;
		VERTEX.y = VERTEX.y <= deck ? VERTEX.y * to / deck : to + (VERTEX.y - deck) * INSTANCE_CUSTOM.a;
	}
	mclass = UV2.x;
	occ = UV2.y;
	w_nrm = MODEL_NORMAL_MATRIX * NORMAL;
}

void fragment() {
	vec4 a4 = texture(kit_tex, UV);
	vec3 a = a4.rgb;
	ALPHA = a4.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	bool palm = culture > 7.5;
	int ci = clamp(int(culture + 0.5) - (palm ? 8 : 0), 0, 7);
	vec3 col = a * occ;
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
