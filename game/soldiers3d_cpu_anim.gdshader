shader_type spatial;
// The 3D view's men on the compatible path with the animation set forced on (--anim-pilot=1 on the CPU path; off by default there):
// game/soldiers3d_cpu.gdshader plus the extra sheet pages (game/sprite_ob.gd enable_anim).
render_mode unshaded, cull_disabled, world_vertex_coords;
#define CPU_FED
#define ANIM_PAGES
#include "res://game/soldiers3d.gdshaderinc"
