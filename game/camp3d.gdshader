shader_type spatial;
// The fortified camp's pieces (assets/battlekit_ob/camp3d.res, tools/battlekit/export_camp.py): the painted swatch atlas times the
// baked occlusion (UV2.y); the class in UV2.x: 0.7 the army's colour (the swatch's grey takes `faction`: valances, standards,
// shields, drums), 0.2 fire (flames, embers, lantern glass: unlit, bright, the flames swaying and flickering; `fire` 0 puts them
// out in rain). Lit softly by the world lamp as the ship models are (a half-Lambert so no side goes black). `glow` lifts the fire
// in dim weather.
render_mode diffuse_lambert, specular_disabled, cull_disabled;

uniform sampler2D albedo_tex : filter_linear_mipmap, repeat_disable;
uniform vec3 faction = vec3(0.8, 0.2, 0.2);
uniform vec3 tint = vec3(1.0);
uniform float fire = 1.0;
uniform float glow = 1.0;

varying float mclass;
varying float occ;
varying float flick;

void vertex() {
	mclass = UV2.x;
	occ = UV2.y;
	flick = 1.0;
	if (mclass < 0.3) {
		vec3 w = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
		float ph = w.x * 1.7 + w.z * 2.3;
		float h = UV.y;   // (not the atlas v: only the sway's phase along the blade)
		float up = clamp(VERTEX.y - floor(VERTEX.y * 0.999), 0.0, 1.0);
		float s = sin(TIME * 9.0 + ph + VERTEX.y * 5.0) * 0.5 + sin(TIME * 14.3 + ph * 1.3) * 0.5;
		VERTEX.x += s * 0.05 * up * h * 8.0 * fire;
		VERTEX.z += cos(TIME * 11.0 + ph + VERTEX.y * 4.0) * 0.04 * up * h * 8.0 * fire;
		flick = 0.82 + 0.18 * sin(TIME * 17.0 + ph) * sin(TIME * 7.3 + ph * 0.7);
	}
}

void fragment() {
	vec3 a = texture(albedo_tex, UV).rgb;
	float l = dot(a, vec3(0.3, 0.59, 0.11));
	vec3 c = a;
	if (mclass < 0.3) {
		if (fire < 0.5) {
			ALBEDO = vec3(0.07, 0.06, 0.06);
		} else {
			ALBEDO = vec3(0.0);
			EMISSION = a * flick * (1.1 + 0.7 * glow);
		}
	} else {
		if (mclass > 0.55 && mclass < 0.85) {
			c = faction * (l / 0.6);
		}
		ALBEDO = clamp(c * occ * tint, vec3(0.0), vec3(1.0));
	}
}

void light() {
	float nl = dot(NORMAL, LIGHT) * 0.5 + 0.5;
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * (0.25 + 0.55 * nl * ATTENUATION);
}
