shader_type spatial;
// Clods of earth and chips of paving (game/impacts3d.gd, "Impact effects", 2026-11-26): the little spheres of fx_stone3d.gdshader
// made lumpy. Each instance (the custom data's x a seed) pushes every vertex of its low sphere in or out by a hash of the vertex, so
// no two clods have one outline, and is shaded flat per facet (the screen derivatives of the position) as a painted clump of earth
// is: hard-edged lumps, a lit top and a dark underside. Depth-tested and depth-written; the instance colour is the soil and its fade.
render_mode unshaded, cull_back, blend_mix, depth_draw_opaque, shadows_disabled;
uniform vec3 key_dir = vec3(-0.40, 0.77, -0.50);   // world, toward the light

varying vec3 v_pos;

float hsh(vec3 p) {
	return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}

void vertex() {
	float s = INSTANCE_CUSTOM.x;
	float h = hsh(floor(VERTEX * 7.0 + 0.5) + vec3(s, s * 0.37, s * 1.9));
	VERTEX *= 0.55 + 0.7 * h;
	VERTEX.y *= 0.8;
	v_pos = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 nv = normalize(cross(dFdx(v_pos), dFdy(v_pos)));
	if (dot(nv, VIEW) < 0.0) {
		nv = -nv;
	}
	vec3 N = normalize((INV_VIEW_MATRIX * vec4(nv, 0.0)).xyz);
	float diff = clamp(dot(N, normalize(key_dir)) * 0.5 + 0.5, 0.0, 1.0);
	float hemi = 0.5 + 0.5 * N.y;
	float lf = 0.3 + 0.7 * (0.6 * diff + 0.4 * hemi) * 1.25;
	ALBEDO = clamp(COLOR.rgb * lf, vec3(0.0), vec3(1.0));
	ALPHA = COLOR.a;
}
