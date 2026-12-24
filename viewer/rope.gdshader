// A rope's ribbon (viewer/ropes.gd): its shader map's formula (fx_programs.gdshaderinc), or, unknown, its
// diffuse texture times the ribbon's colour, its opacity the textures' and the ribbon's, each times the
// strength the map's name gives. blend_mix is replaced per material.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled, blend_mix;

#include "res://viewer/fx_programs.gdshaderinc"
uniform bool premultiply = false;
uniform float alpha_multiplier = 1.0;
uniform vec2 uv_scale = vec2(1.0);
uniform vec2 scroll = vec2(0.0);
uniform vec2 scroll_start = vec2(0.0);
uniform vec2 uv_turn = vec2(0.0);
uniform float uv_pivot = 0.0;
uniform vec2 mask_uv_scale = vec2(1.0);
uniform vec2 mask_scroll = vec2(0.0);
uniform vec2 mask_scroll_start = vec2(0.0);
uniform vec2 mask_uv_turn = vec2(0.0);
uniform float mask_uv_pivot = 0.0;

vec2 along(vec2 uv, vec2 scale, vec2 start, vec2 speed, vec2 turn, float pivot) {
	return moved(uv, scale, start, speed, false, turn, pivot, vec2(0.0), 0.0, vec2(0.0), true, 0.0, 0.0);
}

// a flipbook's frames (a lightning's strikes side by side on one sheet): one at a time, by the clock
uniform vec4 frames[16];
uniform int frame_count = 1;
uniform float frame_rate = 0.0;
uniform float frame_first = 0.0;

vec2 framed(vec2 uv) {
	if (frame_count < 2) {
		return uv;
	}
	vec4 r = frames[int(mod(frame_first + floor(TIME * frame_rate), float(frame_count)))];
	return r.xy + vec2(r.z > 0.99 ? uv.x : fract(min(uv.x, 0.9999)) * r.z, r.w > 0.99 ? uv.y : fract(uv.y) * r.w);
}

void fragment() {
	vec2 ua = framed(along(UV, uv_scale, scroll_start, scroll, uv_turn, uv_pivot));
	vec2 ub = framed(along(UV, mask_uv_scale, mask_scroll_start, mask_scroll, mask_uv_turn, mask_uv_pivot));
	if (program) {
		bool whole;
		vec4 got = worked_out(ua, ub, vec4(along(UV, c_uv_scale, c_scroll_start, c_scroll, c_uv_turn, c_uv_pivot),
				along(UV, d_uv_scale, d_scroll_start, d_scroll, d_uv_turn, d_uv_pivot)), COLOR.rgb, vec2(COLOR.a, 0.1), COLOR.a, whole);
		ALPHA = clamp(got.a, 0.0, 1.0);
		ALBEDO = premultiply && !whole ? got.rgb * ALPHA : got.rgb;
	} else {
		vec4 t = texture(tex_a, ua);
		vec4 a = texture(tex_b, ub);
		ALBEDO = linear(clamp(t.rgb * COLOR.rgb * colour_gain, 0.0, 1.0));
		ALPHA = clamp(t.a * a.a * COLOR.a * alpha_multiplier, 0.0, 1.0);
		if (premultiply) {
			ALBEDO *= ALPHA;
		}
	}
}
