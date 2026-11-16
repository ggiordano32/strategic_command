shader_type spatial;
// The 3D battle view's board (game/view3d.gd): the heightfield mesh, coloured by the terrain shader's own body
// (game/terrain_body.gdshaderinc, the same uniforms the 2D terrain layer built) at the fragment's world point, lit by the lamp.
// The 2D shading's display values go to ALBEDO as they are: the Compatibility renderer's 3D output matches the 2D layers that way
// (measured against the oblique view; linearising first made the board far too dark).
render_mode diffuse_lambert, specular_schlick_ggx;
#define V3D
#include "res://game/board_view.gdshaderinc"
#include "res://game/terrain_body.gdshaderinc"

// Ground decals the 2D views draw as their own layers: the settlement's streets (game/city_streets.gd's texture over its rect, world
// px) and the Paths overlay's hatch (game/city_layer.gd: the sim's 2 m cells, faded by its alpha; the same hatch shader's maths).
uniform sampler2D gc_tex : filter_linear, repeat_disable;   // the drawn decals and the rubble (game/view3d.gd _GroundDraw)
uniform vec4 gc_rect = vec4(0.0, 0.0, 0.0, 0.0);
uniform sampler2D street_tex : filter_linear, repeat_disable;
uniform vec4 street_rect = vec4(0.0, 0.0, 0.0, 0.0);
uniform sampler2D paths_tex : filter_nearest, repeat_disable;
uniform vec4 paths_rect = vec4(0.0, 0.0, 0.0, 0.0);
uniform float paths_alpha = 0.0;
uniform float paths_period = 9.0;
// The ground pass (game/ground2.gd, game/city_streets.gd): with `ground2` the street texture holds soft zone fields (R streets, G yards and
// lanes, B the plaza, A the foot against a house wall; 8 bit, a ramp of g2_ramp_m metres, 0.5 at the edge) that this shader cuts at a
// threshold wobbled by noise, so an edge is a crisp, slightly ragged line at any zoom; the plaza is drawn from its own rectangle.
uniform vec3 street_tone = vec3(0.76, 0.69, 0.55);   // the street's packed earth (paved: the cobbles' tone)
uniform vec3 yard_tone = vec3(0.62, 0.50, 0.35);     // the yards and lanes round the houses
uniform float st_paved = 0.0;                        // 1: a Rome-pack town with paved streets (cobble streets, flag plaza, straight kerbs)
uniform vec3 plaza_m = vec3(0.0);                    // the plaza's centre (x, y) and half size in metres, z = 0: none (earth plaza)
uniform float g2_ramp_m = 2.0;
uniform float g2_dbg = 0.0;
const vec3 G2_DIRT_MEAN = vec3(0.654, 0.556, 0.399);
const vec3 G2_COBBLE_MEAN = vec3(0.538, 0.503, 0.439);
const vec3 G2_FLAG_MEAN = vec3(0.674, 0.635, 0.557);
varying highp vec2 vworld;   // world px

void vertex() {
	vworld = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz * ppm;
}

float g2_cut(float f, float th) {
	float w = max(fwidth(f) * 0.6, 0.004);
	return smoothstep(th - w, th + w, f);
}

// The weather on a drawn street: the season's grade a little, snow half, the rain's darkening (terrain_col's passes, which the street covers).
vec3 g2_wx(vec3 col) {
	col = mix(col, wx_veg(col), 0.4);
	float lum = dot(col, vec3(0.3, 0.59, 0.11));
	col = mix(col, vec3(0.90, 0.93, 0.99) * (0.86 + 0.5 * (lum - 0.35)), clamp(wx_surf.y * 0.46, 0.0, 1.0));
	return col * (1.0 - 0.17 * wx_surf.x);
}

// Streets, lanes, yards, the houses' foot and the plaza over the board's colour c.
vec3 g2_ground(vec3 c, vec4 sf, highp vec2 vw) {
	vec2 wm = vw / ppm;
	float mpp = fwidth(wm.x);
	bool paved = st_paved > 0.5;
	float wob = paved ? 0.0 : g2_wob(wm);
	float th = 0.5 + wob / g2_ramp_m;
	float cs = g2_cut(sf.r, th);
	float cy = g2_cut(sf.g, 0.5 + wob * 0.8 / g2_ramp_m);
	float cf = g2_cut(sf.a, 0.5 + wob * 0.35);
	float dsr = (sf.r - th) * g2_ramp_m;   // metres in from the street's edge (about)
	if (cs > 0.001 || cy > 0.001 || cf > 0.001) {
		vec3 dn = texture(tile_array, vec3(wm / G2_S6, paved ? 5.0 : 1.0)).rgb / (paved ? G2_COBBLE_MEAN : G2_DIRT_MEAN);
		float ydeep = smoothstep(0.0, 2.0, (sf.g - 0.5) * g2_ramp_m);
		float ypatch = paved ? 0.0 : smoothstep(0.42, 0.7, vnoise(wm / 1.6 + vec2(8.0, 2.0)));
		vec3 ycol = yard_tone * dn * (0.98 - 0.08 * (1.0 - ydeep));
		float ya = cy * (0.9 - 0.45 * ypatch * (1.0 - ydeep));
		c = mix(c, g2_wx(ycol), ya);
		float inner = smoothstep(0.3, 1.8, dsr);
		float margin = 1.0 - smoothstep(0.1, 0.8, dsr);
		vec3 dn2 = max(vec3(1.0) + (dn - 1.0) * 1.5, vec3(0.5));   // (the street keeps the tile's grain: packed earth is not smooth)
		vec3 scol = street_tone * dn2;
		scol = mix(scol, street_tone * 1.06 * (0.7 + 0.3 * dn2), inner * 0.35);
		scol *= 1.0 - 0.16 * margin * (paved ? 0.0 : 1.0);
		scol *= 1.0 + (vnoise(wm / 0.22 + vec2(1.1, 6.3)) - 0.5) * 0.18 * margin * (paved ? 0.0 : 1.0);
		float vn = vnoise(wm / 0.3 + vec2(4.1, 8.8)) * 0.6 + vnoise(wm / 0.8 + vec2(1.3, 2.9)) * 0.4;
		float hole = paved ? 0.0 : smoothstep(-0.04, 0.04, margin * 0.62 - vn);   // the grass breaking in at the margin (a verge)
		if (paved) {
			scol *= 1.0 - 0.28 * (1.0 - smoothstep(0.0, 0.2, dsr));   // the kerb
		}
		c = mix(c, g2_wx(scol), cs * (1.0 - hole * 0.9));
		c = mix(c, g2_wx(ycol * 0.85), cf * 0.92 * (1.0 - cs));   // the darker foot against the wall
	}
	if (plaza_m.z > 0.0) {
		vec2 pq = wm - plaza_m.xy;
		vec2 ad = abs(pq) - vec2(plaza_m.z);
		float dbox = max(ad.x, ad.y);
		float aa = max(mpp * 0.7, 0.01);
		float inside = 1.0 - smoothstep(-aa, aa, dbox);
		if (inside > 0.001) {
			vec3 pcol;
			vec3 flg = texture(tile_array, vec3(wm / G2_S6, 6.0)).rgb * mix(vec3(1.0), pave_col / G2_FLAG_MEAN, 0.5);
			if (paved) {
				pcol = flg;
			} else {
				vec3 cob = texture(tile_array, vec3(wm / G2_S6, 5.0)).rgb * mix(vec3(1.0), pave_col / G2_COBBLE_MEAN, 0.5);
				vec2 q = abs(mod(pq + 4.5, 9.0) - 4.5);   // bands every 9 m in the plaza's own frame, one through its centre
				float band = 1.0 - smoothstep(0.45 - aa, 0.45 + aa, min(q.x, q.y));
				float border = 1.0 - smoothstep(-1.2 - aa, -1.2 + aa, dbox);
				border = 1.0 - border;
				float fl = max(band, border);
				pcol = mix(cob, flg, fl);
				float joint = 1.0 - smoothstep(0.03, 0.03 + aa, abs(dbox + 1.2));
				joint = max(joint, (1.0 - smoothstep(0.03, 0.03 + aa, abs(min(q.x, q.y) - 0.45))) * step(dbox, -1.2));
				pcol *= 1.0 - 0.22 * joint;
			}
			float kerb = 1.0 - smoothstep(0.075, 0.075 + aa, abs(dbox + 0.075));   // the clean straight edge: a 0.15 m dark joint
			pcol *= 1.0 - 0.45 * kerb;
			c = mix(c, g2_wx(pcol), inside);
		}
	}
	return c;
}

void fragment() {
	vec3 c = clamp(terrain_col(vworld, 1.0), vec3(0.0), vec3(1.0));
	if (gc_rect.z > 0.0) {
		vec4 gc = texture(gc_tex, (vworld - gc_rect.xy) / gc_rect.zw);
		c = mix(c, gc.rgb / max(gc.a, 0.001), clamp(gc.a, 0.0, 1.0));
	}
	if (street_rect.z > 0.0) {
		vec2 su = (vworld - street_rect.xy) / street_rect.zw;
		if (su.x >= 0.0 && su.y >= 0.0 && su.x <= 1.0 && su.y <= 1.0) {
			vec4 sc = texture(street_tex, su);
			if (ground2 && g2_streets) {
				c = g2_ground(c, sc, vworld);
				if (g2_dbg > 0.5) { c = sc.rgb; }
			} else {
				c = mix(c, sc.rgb, sc.a);
			}
		}
	}
	if (paths_alpha > 0.001 && paths_rect.z > 0.0) {
		vec2 pu = (vworld - paths_rect.xy) / paths_rect.zw;
		float m = (pu.x >= 0.0 && pu.y >= 0.0 && pu.x <= 1.0 && pu.y <= 1.0) ? texture(paths_tex, pu).r : 0.0;
		float h = fract((vworld.x + vworld.y) / paths_period);
		float d = abs(h - 0.5) * 2.0;
		float w = max(fwidth(d), 0.02);
		float line = smoothstep(0.62 - w, 0.62 + w, d);
		if (m > 0.75) {
			c = mix(c, vec3(0.95, 0.30, 0.22), (0.10 + 0.55 * line) * paths_alpha);
		} else {
			float h2 = fract((vworld.x - vworld.y) / (paths_period * 1.6));
			float d2 = abs(h2 - 0.5) * 2.0;
			float w2 = max(fwidth(d2), 0.02);
			float l2 = smoothstep(0.75 - w2, 0.75 + w2, d2);
			c = mix(c, vec3(0.98, 0.72, 0.25), step(0.25, m) * (0.06 + 0.5 * l2) * paths_alpha);
		}
	}
	ALBEDO = c;
	// (the weather pass: a wet board is glossy under the lamp; wx_surf.w is 0 on Graphics Low and in dry weather)
	ROUGHNESS = mix(1.0, 0.28, wx_surf.x * wx_surf.w * (1.0 - clamp(wx_surf.y, 0.0, 1.0)));
	SPECULAR = 0.6 * wx_surf.x * wx_surf.w;
}
