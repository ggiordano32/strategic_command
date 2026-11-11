shader_type spatial;
// The 3D view's small solids (game/view3d.gd): the siege gear and the ships off the shore, built by game/siege_gear_ob.gd's
// emitter in world metres with their colours (already shaded by the key light) per vertex; lit softly by the lamp so its shadows
// fall on them (no N.L, as the kit: lit 1.0, in shadow 0.71 with the ambient).
render_mode diffuse_lambert, specular_disabled, cull_disabled;

void fragment() {
	ALBEDO = COLOR.rgb;
}

void light() {
	// (A point light, the muzzle flash's, adds its share only where its own falloff reaches: the flat 0.45 share was added to every
	// fragment of an object a flash's box touched, a multimesh's whole town; smooth to zero at the light's range (a window on the omni falloff, which is about d^-1.3 inside the range), 2026-11-11.)
	float reach = LIGHT_IS_DIRECTIONAL ? 1.0 : smoothstep(0.0, 0.04, ATTENUATION);
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * (0.45 + 0.29 * ATTENUATION) * reach;   // (LIGHT_COLOR carries PI, as the built-in Lambert divides it out)
}
