// The map-table land's colour, shared by the land (table_land.gdshader) and the towns' ground tiles
// (town_ground.gdshader): the ground texture, brighter and warmer, the landscape trees' shadows (`shade`), a town's tile
// laid over it, then one light: the relief's posterised bands from the real elevation, the higher ground's tan, the
// coast's sand, ink contours, the grade and the grain. A tile takes exactly the land's light because it goes through
// this function. View only.
#include "res://game/campaign/map_look.gdshaderinc"

uniform sampler2D ground : filter_linear, repeat_disable;
uniform sampler2D elev : filter_linear, repeat_disable;   // metres, R16F
uniform sampler2D coast : filter_linear, repeat_disable;  // 128 + signed km, sea positive
uniform vec2 field_px = vec2(2760.0, 1400.0);
uniform vec2 elev_texel = vec2(0.001, 0.001);
uniform float sample_m = 2500.0;                          // metres a sample
uniform float interval = 400.0;
uniform float exag = 5.0;
uniform sampler2D shade : filter_linear, repeat_disable;  // the landscape trees' and rocks' cast shadows (town_paint.gd), premultiplied
uniform vec2 shade_px = vec2(3760.0, 2350.0);             // world px it covers
uniform float shade_on = 0.0;
uniform vec2 ground_px = vec2(3760.0, 2350.0);            // world px the ground texture covers

float hgt(vec2 uv) {
	return max(texture(elev, uv).r, 0.0);
}

// wp: world px. tile: a town's ground, premultiplied (rgb already times a), laid over the ground before the light.
vec3 table_land_color(vec2 wp, vec4 tile, vec2 screen_uv, vec2 spx) {
	vec2 fuv = wp / field_px;
	vec3 g = texture(ground, wp / ground_px).rgb;
	// brighter, warmer, a little more saturated
	float l = dot(g, vec3(0.30, 0.59, 0.11));
	g = mix(vec3(l), g, 1.22) * vec3(1.04, 1.06, 0.96) + vec3(0.025, 0.03, 0.0);
	vec4 sp = texture(shade, wp / shade_px) * shade_on;
	g = g * (1.0 - sp.a) + sp.rgb;
	g = g * (1.0 - tile.a) + tile.rgb;
	float h = hgt(fuv);
	float hx = hgt(fuv + vec2(elev_texel.x * 1.5, 0.0)) - hgt(fuv - vec2(elev_texel.x * 1.5, 0.0));
	float hy = hgt(fuv + vec2(0.0, elev_texel.y * 1.5)) - hgt(fuv - vec2(0.0, elev_texel.y * 1.5));
	vec3 n = normalize(vec3(-hx / (3.0 * sample_m) * exag, -hy / (3.0 * sample_m) * exag, 1.0));
	vec3 ld = normalize(MAP_LIGHT);
	float lit = dot(n, ld) - ld.z;                   // 0 on flat ground
	float q = floor(clamp(lit * 5.0, -1.0, 1.0) * 2.0 + 0.5) / 2.0;   // -1 .. 1 in halves
	g *= 1.0 + q * 0.26;
	// higher ground: a drier, tanner tone in steps
	float lvl = floor(h / (interval * 3.0));
	g = mix(g, vec3(0.80, 0.68, 0.46), clamp(lvl * 0.07, 0.0, 0.4));
	// the coast: a sand band
	float d = texture(coast, fuv).r * 255.0 - 128.0;
	float sand = smoothstep(-2.2, -0.6, d);
	sand *= 1.0 - smoothstep(30.0, 90.0, h);
	g = mix(g, vec3(0.93, 0.85, 0.62), sand * 0.75);
	// ink contours: fade out when they crowd
	float fw = max(fwidth(h), 0.0001);
	float c1 = abs(fract(h / interval + 0.5) - 0.5) * interval;
	float line1 = (1.0 - smoothstep(0.45 * fw, 1.1 * fw, c1)) * smoothstep(3.0, 7.0, interval / fw) * step(interval * 0.5, h);
	float c5 = abs(fract(h / (interval * 5.0) + 0.5) - 0.5) * interval * 5.0;
	float line5 = (1.0 - smoothstep(0.6 * fw, 1.5 * fw, c5)) * smoothstep(3.0, 7.0, interval * 5.0 / fw) * step(interval * 2.0, h);
	g = mix(g, MAP_INK, clamp(line1 * 0.20 + line5 * 0.30, 0.0, 0.6));
	g = map_grade(g);
	g = map_grain(g, screen_uv, spx);
	return g;
}
