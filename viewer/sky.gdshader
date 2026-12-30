// A plate of a weather's sky (weather.gd _put_sky; scene_skybox_opaque, scene_skybox_transparent): its texture as
// painted, without light and fog. Drawn among the see-through things even when whole, so that it comes after the
// height fog's pass (height_fog.gdshader).
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable, hint_default_black;
uniform bool whole = false;  // opaque whatever its alpha holds

void fragment() {
	vec4 t = texture(albedo_tex, UV);
	ALBEDO = t.rgb;
	ALPHA = whole ? 1.0 : t.a;
}
