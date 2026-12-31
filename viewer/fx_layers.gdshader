// An effect's surface made of up to four texture layers (a blow's shockwave, a swipe's trail, a flash's
// column, the level-up wave), as our clean-room description of the game's materials gives it
// (viewer/fx_layers.gd holds each shader map's recipe): the colours of the layers it names multiplied
// together times a gain, its opacity the layers' alphas multiplied times a gain (and times a fall-off
// where the surface turns from the eye, or the vertices' alpha), each held to 0 .. 1. Worked out on the
// stored (sRGB) values, as the game does; no light, no fog. Each layer is tiled and moved by its own
// scroll and wraps or clamps as the game's pass says.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled, blend_mix;

uniform sampler2D layer_0 : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D layer_1 : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D layer_2 : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D layer_3 : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform vec4 uv_0 = vec4(1.0, 1.0, 0.0, 0.0);  // xy scale, zw scroll in texture lengths a second
uniform vec4 uv_1 = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec4 uv_2 = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec4 uv_3 = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec4 clamp_u = vec4(0.0);   // 1: that layer is clamped across
uniform vec4 clamp_v = vec4(0.0);   // ... down
uniform vec4 second_uv = vec4(0.0); // 1: that layer lies on the mesh's second UV set
uniform vec4 colour_of = vec4(0.0); // 1: that layer's colour counts
uniform vec4 alpha_of = vec4(0.0);  // 1: that layer's alpha counts
uniform float colour_gain = 1.0;
uniform float alpha_gain = 1.0;
// 0 the products; 1 the colour already times the opacity, added; 2, 3 a floor portal's (added; laid over)
uniform int kind = 0;
// 0 none; 1 seen where it faces the eye, clear at its outline and behind; 2 the same with its back sides
// whole; 3 the vertices' alpha
uniform int edge = 0;
uniform float edge_power = 2.0;
uniform float age = -1.0;           // the particle's age in seconds; below 0 the clock
uniform float fade = 1.0;           // the effect's opacity

// a pass that draws whatever is in front of it (depth function "always": most spells' premultiplied cards):
// cut hard along the uneven ground it lies on otherwise. Ours: not always, but this much nearer the eye than it
// is, so that a wall well before it still hides it
uniform float lift = 0.0;

#include "res://viewer/appearance_fx.gdshaderinc"

varying float edge_alpha;

void vertex() {
	edge_alpha = 1.0;
	if (edge == 3) {
		edge_alpha = COLOR.a;
	} else if (edge != 0) {
		vec3 n = normalize(MODELVIEW_NORMAL_MATRIX * NORMAL);
		vec3 v = normalize(-(MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
		float d = dot(n, v);
		edge_alpha = d <= 0.0 ? (edge == 2 ? 1.0 : 0.0) : pow(min(d, 1.0), edge_power * fx_value(TIME));
	}
	vec3 eye = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// (always: a shader that names POSITION anywhere has no place of its own on the screen without it)
	POSITION = PROJECTION_MATRIX * vec4(eye, 1.0);
	if (lift > 0.0) {  // its depth taken `lift` nearer the eye, its place on the screen unchanged
		vec4 near_by = PROJECTION_MATRIX * vec4(eye * max(1.0 - lift / max(length(eye), 0.001), 0.1), 1.0);
		POSITION.z = near_by.z / near_by.w * POSITION.w;
	}
}

vec4 look(sampler2D t, vec2 at, float hold_u, float hold_v) {
	vec2 half_texel = 0.5 / vec2(textureSize(t, 0));
	vec2 held = clamp(at, half_texel, 1.0 - half_texel);
	// (the slopes of the coordinate as it was keep the mip level)
	return textureGrad(t, vec2(hold_u > 0.5 ? held.x : at.x, hold_v > 0.5 ? held.y : at.y), dFdx(at), dFdy(at));
}

vec3 linear(vec3 c) {
	return mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045)));
}

void fragment() {
	float clock = age >= 0.0 ? age : TIME;
	vec4 a = look(layer_0, mix(UV, UV2, second_uv.x) * uv_0.xy + uv_0.zw * clock, clamp_u.x, clamp_v.x);
	vec4 b = look(layer_1, mix(UV, UV2, second_uv.y) * uv_1.xy + uv_1.zw * clock, clamp_u.y, clamp_v.y);
	vec4 c = look(layer_2, mix(UV, UV2, second_uv.z) * uv_2.xy + uv_2.zw * clock, clamp_u.z, clamp_v.z);
	vec4 d = look(layer_3, mix(UV, UV2, second_uv.w) * uv_3.xy + uv_3.zw * clock, clamp_u.w, clamp_v.w);
	vec3 rgb = colour_gain * mix(vec3(1.0), a.rgb, colour_of.x) * mix(vec3(1.0), b.rgb, colour_of.y)
			* mix(vec3(1.0), c.rgb, colour_of.z) * mix(vec3(1.0), d.rgb, colour_of.w);
	float alpha = clamp(alpha_gain * mix(1.0, a.a, alpha_of.x) * mix(1.0, b.a, alpha_of.y)
			* mix(1.0, c.a, alpha_of.z) * mix(1.0, d.a, alpha_of.w) * edge_alpha * fade, 0.0, 1.0);
	if (kind == 1) {
		rgb *= alpha * COLOR.rgb;
		alpha = 1.0;
	} else if (kind == 2) {
		rgb = clamp(clamp(a.rgb + b.rgb, 0.0, 1.0) + c.rgb, 0.0, 1.0) * d.rgb * fade;
		alpha = 1.0;
	} else if (kind == 3) {
		rgb *= alpha;
	}
	ALBEDO = linear(clamp(rgb, 0.0, 1.0)) * (kind == 3 ? ALPHA : 1.0);  // (added whole: what a fade leaves of it)
	ALPHA *= alpha;
}
