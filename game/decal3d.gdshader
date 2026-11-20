shader_type spatial;
// Soft ground marks in the 3D view (game/ditch3d.gd: a camp's dug ditch and its spoil lip; game/bridge3d.gd: the worn track
// leading on and off a bridge): a mesh laid just above the ground, vertex colour and alpha giving soft, uneven edges (no hard
// outline), lit by the world lamp as the camp's pieces are (a half-Lambert on the mesh's own normals, so the lip takes light and
// shade). Drawn in the transparent pass without writing depth, so men, walls and the ground's hills order as they do. No textures.
render_mode blend_mix, depth_draw_never, diffuse_lambert, specular_disabled, cull_disabled;

void fragment() {
	ALBEDO = COLOR.rgb;
	ALPHA = COLOR.a;
}

void light() {
	float nl = dot(NORMAL, LIGHT) * 0.5 + 0.5;
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * (0.25 + 0.55 * nl * ATTENUATION);
}
