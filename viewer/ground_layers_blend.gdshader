// The layered ground of a location that fades into the ground around it (scene_vertalpha*_5_layer*:
// the sub-scenes' patches of ground): as ground_layers.gdshaderinc, its opacity the stored vertex
// alpha (the colour's fourth byte, 0 at the patch's edges). Without a lightmap it is unlit by one.
shader_type spatial;
render_mode blend_mix, depth_draw_never;
#define VERTEX_BLEND
#include "res://viewer/ground_layers.gdshaderinc"
