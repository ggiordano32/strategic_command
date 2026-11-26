shader_type canvas_item;
render_mode blend_mul;
// Drawn last over a town's tile in the atlas (town_paint.gd), multiplying what is there by the land: where the coast
// field says sea (a quay's width past the shore is allowed) the tile's paint goes to nothing, so the ground is never
// painted over water.
uniform sampler2D coast : filter_linear, repeat_disable;  // 128 + signed km, sea positive
uniform vec2 field_px = vec2(2760.0, 1400.0);
varying vec2 wp;

void vertex() {
	wp = VERTEX;
}

void fragment() {
	float d = texture(coast, wp / field_px).r * 255.0 - 128.0;
	float m = 1.0 - smoothstep(0.9, 2.6, d);
	COLOR = vec4(m, m, m, m);
}
