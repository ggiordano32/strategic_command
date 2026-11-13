shader_type spatial;
// The 3D view's men on the GPU path with the animation set on (Graphics High, game/soldiers3d.gdshader plus the extra sheet pages 2 and
// 3: rest, crouch, attack2, fall, gallop; game/sprite_ob.gd enable_anim). The same body, the ground height from the fine lift field.
render_mode unshaded, cull_disabled, world_vertex_coords;
stencil_mode write, compare_always, 1;   // (the ghost pass reads it: game/soldiers3d_ghost.gdshader)
#define ANIM_PAGES
#include "res://game/soldiers3d.gdshaderinc"
