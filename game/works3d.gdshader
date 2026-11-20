shader_type spatial;
// The 3D view's procedural field pieces (game/bridge3d.gd: the river crossing's timber or stone bridge): painted vertex colours
// (the same raw palette the kit's swatch atlas holds) and the vertex's baked darkening (UV.x: 1 open, lower under the deck), lit
// softly by the world lamp as the camp's pieces are (game/camp3d.gdshader: a half-Lambert, so no side goes black), so the table's
// light, shadows and time of day reach it as they reach its neighbours. No textures.
render_mode diffuse_lambert, specular_disabled, cull_disabled;

void fragment() {
	ALBEDO = clamp(COLOR.rgb * UV.x, vec3(0.0), vec3(1.0));
}

void light() {
	float nl = dot(NORMAL, LIGHT) * 0.5 + 0.5;
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * (0.25 + 0.55 * nl * ATTENUATION);
}
