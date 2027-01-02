// An effect's surface as its shader map's own steps say (viewer/actor_programs.gd, fx_layers.gd): up to six
// textures multiplied and added in turn, each on its own coordinates, worked out on the stored (sRGB) values as the
// game does; no light, no fog (but for a program marked "lit"). The blend, the culling and the depth are replaced per material.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled, blend_mix;

uniform sampler2D tex_0 : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D tex_1 : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D tex_2 : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D tex_3 : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D tex_4 : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D tex_5 : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform vec4 uv_of[6];     // xy scale, zw scroll in texture lengths a second
uniform vec4 how_of[6];    // x read at all, y held across, z held down, w which coordinates (actor_programs.gd "uv")
uniform float shifted[6];  // the flow shifts it
uniform float flowing[6];  // it is the flow's
uniform float flow_gain = 0.0;
uniform vec4 colour_steps[8];   // what, stage, gain, held
uniform vec4 opacity_steps[8];
uniform int colour_count = 0;
uniform int opacity_count = 0;
uniform int edge = 0;
uniform float edge_power = 2.0;
uniform bool front_only = false;     // its far sides, an inverse fall-off never clamped, show nothing
uniform bool fade_twice = false;     // the opacity is in the vertex's value and in the pixel's
uniform float soft_range = 0.0;      // world units before the scene over which it goes out; 0: none
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
// an added light that fades towards its edge: its opacity taken on the stored values too, as the game's blend does.
// Taken on the linear ones a faint rim came out far too bright and a soft halo stood as a solid ball. Exact over the
// dark, a little faint over the bright (ours: the blend itself is the renderer's).
uniform bool stored_fade = false;
uniform bool added_whole = false;  // premultiplied: a fade takes from the colour itself
uniform bool times_opacity = false;  // the colour is times the opacity
uniform float alpha_ref = 0.0;
uniform float age = -1.0;  // the particle's age in seconds; below 0 the clock
uniform float fade = 1.0;  // the effect's opacity
uniform float lift = 0.0;  // as fx_layers.gdshader's

#include "res://viewer/appearance_fx.gdshaderinc"
uniform bool fx_colour = false;  // the program multiplies its colour by the function's value
uniform bool fx_opacity = false; // ... its opacity

varying float edge_alpha;
varying vec3 own_place;
varying vec3 turned_place;

void vertex() {
	vec3 eye = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	edge_alpha = 1.0;
	if (edge == 3) {
		edge_alpha = COLOR.a;
	} else if (edge != 0) {
		float facing = dot(normalize(MODELVIEW_NORMAL_MATRIX * NORMAL), normalize(-eye));
		float d = clamp(facing, 0.0, 1.0);
		edge_alpha = d > 0.0 ? pow(d, edge_power * fx_value(TIME)) : 0.0;
		if (edge == 4) {
			edge_alpha = front_only && facing < 0.0 ? 0.0 : 1.0 - edge_alpha;
		}
	}
	own_place = VERTEX;
	turned_place = mat3(VIEW_MATRIX) * (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	POSITION = PROJECTION_MATRIX * vec4(eye, 1.0);
	if (lift > 0.0) {  // its depth taken `lift` nearer the eye, its place on the screen unchanged
		vec4 near_by = PROJECTION_MATRIX * vec4(eye * max(1.0 - lift / max(length(eye), 0.001), 0.1), 1.0);
		POSITION.z = near_by.z / near_by.w * POSITION.w;
	}
}

vec4 look(sampler2D t, vec2 at, vec4 how) {
	vec2 half_texel = 0.5 / vec2(textureSize(t, 0));
	vec2 held = clamp(at, half_texel, 1.0 - half_texel);
	// (the slopes of the coordinate as it was keep the mip level)
	return textureGrad(t, vec2(how.y > 0.5 ? held.x : at.x, how.z > 0.5 ? held.y : at.y), dFdx(at), dFdy(at));
}

vec4 stage(int i, vec2 at) {
	switch (i) {
		case 0: return look(tex_0, at, how_of[0]);
		case 1: return look(tex_1, at, how_of[1]);
		case 2: return look(tex_2, at, how_of[2]);
		case 3: return look(tex_3, at, how_of[3]);
		case 4: return look(tex_4, at, how_of[4]);
	}
	return look(tex_5, at, how_of[5]);
}

vec3 linear(vec3 c) {
	return mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045)));
}

void fragment() {
	float clock = age >= 0.0 ? age : TIME;
	vec2 at[6];
	vec4 t[6];
	vec3 n = normalize(NORMAL);
	vec2 flow = vec2(flow_gain);
	for (int i = 0; i < 6; i++) {
		int from = int(how_of[i].w);
		vec2 uv = from == 1 ? UV2 : from == 3 ? own_place.xy : from == 4 ? VERTEX.xy : from == 5 ? turned_place.xy : UV;
		// (the surroundings' picture takes no matrix)
		at[i] = from == 2 ? 0.5 - 0.5 * n.xy : uv * uv_of[i].xy + uv_of[i].zw * clock;
		if (how_of[i].x > 0.5 && flowing[i] > 0.5) {
			flow *= stage(i, at[i]).rg;
		}
	}
	for (int i = 0; i < 6; i++) {
		t[i] = how_of[i].x > 0.5 ? stage(i, at[i] + (flow_gain > 0.0 ? shifted[i] * (flow - 0.25) : vec2(0.0))) : vec4(1.0);
	}
	vec3 rgb = vec3(1.0);
	for (int k = 0; k < colour_count; k++) {
		vec4 s = colour_steps[k];
		int what = int(s.x);
		vec3 by = t[int(s.y)].rgb;
		rgb = (what == 1 ? rgb * by : what == 2 ? rgb + by : what == 3 ? rgb * COLOR.rgb : what == 4 ? rgb : vec3(0.0)) * s.z;
		rgb = s.w > 0.5 ? clamp(rgb, 0.0, 1.0) : rgb;
	}
	rgb *= fx_colour ? fx_value(TIME) : 1.0;
	float a = 1.0;
	float faded = fade;
	for (int k = 0; k < opacity_count; k++) {
		vec4 s = opacity_steps[k];
		int what = int(s.x);
		faded = what == 3 ? 1.0 : faded;
		float by = t[int(s.y)].a;
		a = (what == 1 ? a * by : what == 2 ? a + by : what == 3 ? a * edge_alpha * fade : 0.0) * s.z;
		a = s.w > 0.5 ? clamp(a, 0.0, 1.0) : a;
	}
	a = clamp(a, 0.0, 1.0) * faded;  // (a program that knows no opacity fades all the same; ours)
	a *= fade_twice ? fade : 1.0;
	a = fx_opacity ? clamp(a * fx_value(TIME), 0.0, 1.0) : a;
	if (soft_range > 0.0) {
		float d = texture(depth_tex, SCREEN_UV).r;
		vec4 scene = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, d, 1.0);
		a *= clamp((VERTEX.z - scene.z / scene.w) / soft_range, 0.0, 1.0);
	}
	if (a <= alpha_ref) {
		discard;
	}
	if (stored_fade) {
		ALBEDO = linear(clamp(rgb, 0.0, 1.0) * a);
		ALPHA *= 1.0;
	} else {
		ALBEDO = linear(clamp(rgb, 0.0, 1.0)) * (times_opacity ? a : 1.0) * (added_whole ? ALPHA : 1.0);
		ALPHA *= a;
	}
}
