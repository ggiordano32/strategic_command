shader_type spatial;
// Flames at sea (game/sea_fx3d.gd; stage D3): additive billboards shaped as a flame tongue (a teardrop whose tip leans downwind and
// flickers with the game clock `t`, never the wall clock), yellow-white at the core through orange to red at the tip. Instance custom:
// half width m, alpha, seed, lean (m of the tip's sideways bend, along the camera's right). Not depth-tested (a burning ship's flames show through her own sails), not written.
render_mode unshaded, cull_disabled, world_vertex_coords, blend_add, depth_draw_never, depth_test_disabled, shadows_disabled;

uniform vec3 cam_r = vec3(1.0, 0.0, 0.0);
uniform vec3 cam_u = vec3(0.0, 0.766, -0.643);
uniform vec3 cam_b = vec3(0.0, 0.643, 0.766);
uniform float t = 0.0;

varying vec2 q;
varying vec4 cd;

void vertex() {
	cd = INSTANCE_CUSTOM;
	vec3 c = MODEL_MATRIX[3].xyz;
	vec2 k = UV * 2.0 - 1.0;
	// the quad is twice as tall as wide; its base sits at the centre point
	float up = (k.y * 0.5 + 0.5);
	float lean = cd.w * up * up;
	VERTEX = c + cam_r * (k.x * cd.x + lean) + cam_u * (up * cd.x * 2.4) + cam_b * (cd.x * 3.0);
	q = vec2(UV.x * 2.0 - 1.0, 1.0 - UV.y);   // (y of the fragment: 1 - q.y = UV.y, 0 at the base)
}

void fragment() {
	// q.y: 1 at the base, 0 at the tip (UV.y 0 is the base); x -1..1
	float y = 1.0 - q.y;   // 0 at the base .. 1 at the tip
	float flick = 0.12 * sin(t * 13.0 + cd.z * 7.0 + y * 5.0) + 0.08 * sin(t * 23.0 + cd.z * 3.0);
	float width = pow(max(1.0 - y, 0.0), 0.75) * (0.92 + flick);
	float d = abs(q.x + 0.18 * sin(t * 9.0 + cd.z + y * 4.0) * y) - width;
	float a = 1.0 - smoothstep(-0.3, 0.06, d);
	a *= 1.0 - smoothstep(0.9, 1.0, y);
	float core = clamp(1.0 - (abs(q.x) / max(width, 0.05)) * 1.2, 0.0, 1.0) * (1.0 - y * 0.7);
	vec3 col = mix(vec3(1.0, 0.72, 0.18), vec3(1.0, 0.25, 0.04), clamp(y * 1.3, 0.0, 1.0));
	col = mix(col, vec3(1.0, 0.9, 0.55), core * core * 0.7);
	ALBEDO = col;
	ALPHA = a * cd.y;
}
