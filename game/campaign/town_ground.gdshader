shader_type canvas_item;
// The towns' ground tiles (town_paint.gd) drawn over the land and under the pieces: one mesh of one quad a town, each
// quad's uv a window of the atlas. A texel is a fraction of a map px, so at the closest zoom the ground is sharp; far
// away the atlas has no mipmaps (a viewport texture), so the fragment averages a 3 x 3 grid of taps spread over the
// pixel's footprint, which keeps the rows and the street edges from shimmering. The colour goes through the land's own
// function (table_land.gdshaderinc), so a tile takes the relief light, the bands, the grade and the grain of the land
// beside it. The quad is opaque only where the tile has paint: the sea is never covered. A crop row is thinner than
// 1.5 screen px from far: the taps then spread over a whole row period or more (fading 1.5 to 3 px), so a field reads as
// its flat mean tone and not as stripes that shimmer or darken.
#include "res://game/campaign/table_land.gdshaderinc"

uniform sampler2D atlas : filter_linear, repeat_disable;
uniform vec2 atlas_px = vec2(4096.0, 2048.0);
uniform float row_tex = 3.4;   // a crop row's period in texels

varying vec2 wp;

void vertex() {
	wp = VERTEX;
}

void fragment() {
	vec2 px = UV * atlas_px;
	float fp = max(length(dFdx(px)), length(dFdy(px)));   // texels under one screen pixel
	vec4 t = texture(atlas, UV);
	if (fp > 1.3) {
		float fade = 1.0 - smoothstep(1.5, 3.0, row_tex / fp);   // 1 when a row is under 1.5 screen px
		float s = max(fp, fade * row_tex * 1.1) / 3.0;
		vec4 a = vec4(0.0);
		for (int i = -1; i <= 1; i++) {
			for (int j = -1; j <= 1; j++) {
				a += texture(atlas, (px + vec2(float(i), float(j)) * s) / atlas_px);
			}
		}
		t = a / 9.0;
	}
	// a little tooth in the earth: the land's paper grain at the ground's own scale, so a flat tone is not a flat tone
	float tooth = texture(look_grain, wp / 23.0).r - 0.5;
	t.rgb *= 1.0 + tooth * 0.20 * t.a;
	vec3 c = table_land_color(wp, t, SCREEN_UV, SCREEN_PIXEL_SIZE);
	COLOR = vec4(c, smoothstep(0.0, 0.03, t.a));
}
