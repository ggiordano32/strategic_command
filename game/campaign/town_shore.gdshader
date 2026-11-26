shader_type canvas_item;
// A narrow band of the coast's sand along the shore where a town's footprint meets it (town_paint.gd draws it over the
// earth, before the coast mask): the earth ends in sand, not in the sea. The band's edge wanders with a value noise
// (features of 3 to 6 m) and fades out away from the town.
uniform sampler2D coast : filter_linear, repeat_disable;
uniform vec2 field_px = vec2(2760.0, 1400.0);
uniform vec3 sand = vec3(0.90, 0.82, 0.60);
uniform vec2 town_c = vec2(0.0);
uniform vec2 town_r = vec2(50.0, 80.0);   // full strength inside, gone outside (px from the centre)
varying vec2 wp;

float h21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1.0, 0.0)), f.x), mix(h21(i + vec2(0.0, 1.0)), h21(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	wp = VERTEX;
}

void fragment() {
	float d = texture(coast, wp / field_px).r * 255.0 - 128.0;
	d += (vnoise(wp / 4.2) - 0.5) * 1.1;
	float band = smoothstep(-2.0, -1.0, d) * (1.0 - smoothstep(0.7, 1.6, d));
	float prox = 1.0 - smoothstep(town_r.x, town_r.y, length(wp - town_c));
	float a = band * prox * (0.78 + 0.2 * vnoise(wp / 1.6));
	COLOR = vec4(sand, a);
}
