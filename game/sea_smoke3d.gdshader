shader_type spatial;
// The sea battle's smoke and haze (game/sea_fx3d.gd, game/sea_weather3d.gd; stage D3): the land's cotton puffs (game/fx_smoke3d.gdshader,
// the atlas of game/gun_smoke.gd) as billboards with depth, plus a tint a puff from the instance colour (white gun smoke, black fire
// smoke, grey fog) so one MultiMesh serves every kind. Instance custom: radius m, alpha, code (0..3 a smoke tile, 8 the soft glow of
// a haze), 0. Depth-tested, not written; unshaded (the light is painted).
render_mode unshaded, cull_disabled, world_vertex_coords, blend_mix, depth_draw_never, shadows_disabled;

uniform sampler2D tex : filter_linear_mipmap, repeat_disable;
uniform vec3 cam_r = vec3(1.0, 0.0, 0.0);
uniform vec3 cam_u = vec3(0.0, 0.766, -0.643);
uniform vec3 cam_b = vec3(0.0, 0.643, 0.766);
uniform vec3 tint = vec3(1.0, 1.0, 0.99);
const float TILES = 6.0;

varying vec2 q;
varying vec4 cd;
varying vec4 ic;

void vertex() {
	cd = INSTANCE_CUSTOM;
	ic = COLOR;
	vec3 c = MODEL_MATRIX[3].xyz;
	vec2 k = UV * 2.0 - 1.0;
	VERTEX = c + cam_r * (k.x * cd.x) + cam_u * (k.y * cd.x) + cam_b * (cd.x * 0.6);
	q = vec2(UV.x, 1.0 - UV.y);
}

void fragment() {
	float code = cd.z;
	float tile = code > 7.5 ? 4.0 : mod(code, 4.0);
	vec4 t = texture(tex, vec2((tile + q.x) / TILES, q.y));
	vec3 base = code > 7.5 ? vec3(1.0) : t.rgb;
	ALBEDO = clamp(base * tint * ic.rgb, vec3(0.0), vec3(1.0));
	ALPHA = t.a * cd.y;
}
