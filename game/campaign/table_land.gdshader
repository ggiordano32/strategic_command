shader_type canvas_item;
// The map-table land (settings [map] style = table): the ground colours of landscape.gd's ground texture, brighter and
// warmer, with posterised hillshade bands (4 levels, north-west light) from the real elevation, thin ink contour lines
// (every `interval` metres, a stronger one every fifth), and a sand band along the coast. All of it is
// table_land.gdshaderinc, which the towns' ground tiles (town_ground.gdshader) go through too. map_view.gd draws the
// land polygons with it behind its own drawing (trees, rivers, borders, the owner's wash). The towns' ground is not
// here: it is the tiles' (town_paint.gd); `shade` carries the landscape trees' shadows only.
#include "res://game/campaign/table_land.gdshaderinc"

varying vec2 wp;

void vertex() {
	wp = VERTEX;
}

void fragment() {
	COLOR = vec4(table_land_color(wp, vec4(0.0), SCREEN_UV, SCREEN_PIXEL_SIZE), 1.0);
}
