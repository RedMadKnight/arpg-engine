// The game's UI shader "sprite_masked": the control's picture, cut by the shape (alpha) of its mask picture.
// Both are frames of atlases: their places (x, y, width, height, 0..1) come with them.
shader_type canvas_item;

uniform sampler2D mask : filter_linear;
uniform vec4 own_place = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec4 mask_place = vec4(0.0, 0.0, 1.0, 1.0);

void fragment() {
	vec2 at = clamp((UV - own_place.xy) / own_place.zw, 0.0, 1.0);
	COLOR.a *= texture(mask, mask_place.xy + at * mask_place.zw).a;
}
