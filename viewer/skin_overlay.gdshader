// A material overlay on a creature's skin (viewer/skin_overlays.gd): one of the material's own overlay
// textures (frost, chill, poison, char, ...) laid over the part along the appearance's projection axis
// in the model's own space, tiled by the slot's scale, blended by its alpha times `skin_share`.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, shadows_disabled;

uniform sampler2D skin_tex : source_color, repeat_enable, filter_linear_mipmap;
uniform vec2 tiles = vec2(0.5);
uniform int axis = 0; // the axis looked along: 0 X, 1 Y, 2 Z
uniform sampler2D cut_tex : source_color, filter_linear_mipmap; // the part's own texture: its clear parts stay clear
uniform bool cut = false;
instance uniform float skin_share : instance_index(2) = 1.0;

varying vec2 on_skin;

void vertex() {
	on_skin = (axis == 0 ? VERTEX.yz : axis == 1 ? VERTEX.xz : VERTEX.xy) * tiles;
}

void fragment() {
	vec4 c = texture(skin_tex, on_skin);
	if (cut && texture(cut_tex, UV).a < 0.5) {
		discard;
	}
	ALBEDO = c.rgb;
	ALPHA *= c.a * skin_share;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
