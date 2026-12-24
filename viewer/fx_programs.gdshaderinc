// Shared by particle.gdshader and rope.gdshader: the game's shader maps worked out by their recipes
// (viewer/particle_programs.gd).
// a shader map whose formula is known (viewer/particle_programs.gd): up to four textures, worked out on the stored
// (sRGB) values as the game does. x the diffuse, y the alpha slot's, z and w the further ones
uniform bool program = false;
uniform int prog_kind = 0;
uniform sampler2D tex_a : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D tex_b : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D tex_c : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D tex_d : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform vec4 colour_of = vec4(0.0);
uniform float colour_gain = 1.0;
uniform bool tinted = true;
uniform vec4 alpha_gain = vec4(0.0);  // 0: that texture's alpha does not count
uniform bool alpha_last = false;      // the particle's own alpha after the textures'
uniform int dissolve = 0;
uniform vec4 moved_of = vec4(0.0);    // the textures the flow shifts
uniform vec4 flow_of = vec4(0.0);     // the flow's textures: red across, green down
uniform vec4 added_of = vec4(0.0);    // the texture added on top
uniform vec4 clamp_u = vec4(0.0);
uniform vec4 clamp_v = vec4(0.0);
uniform float alpha_ref = -1.0;       // seen only over this opacity
uniform bool alpha_above = false;     // ... only under it
uniform vec2 c_uv_scale = vec2(1.0);
uniform vec2 c_scroll = vec2(0.0);
uniform vec2 c_scroll_start = vec2(0.0);
uniform bool c_scroll_clamp = false;
uniform vec2 c_uv_turn = vec2(0.0);
uniform float c_uv_pivot = 0.0;
uniform vec2 c_scroll_random = vec2(0.0);
uniform float c_uv_turn_random = 0.0;
uniform vec2 c_scroll_random_start = vec2(0.0);
uniform bool c_scroll_client_time = false;
uniform vec2 d_uv_scale = vec2(1.0);
uniform vec2 d_scroll = vec2(0.0);
uniform vec2 d_scroll_start = vec2(0.0);
uniform bool d_scroll_clamp = false;
uniform vec2 d_uv_turn = vec2(0.0);
uniform float d_uv_pivot = 0.0;
uniform vec2 d_scroll_random = vec2(0.0);
uniform float d_uv_turn_random = 0.0;
uniform vec2 d_scroll_random_start = vec2(0.0);
uniform bool d_scroll_client_time = false;
uniform bool two_alphas = false;      // the file has a second alpha curve (none: 0.1, the plain texture; ours)

// A texture's UV under its animation block (d3sno PA7): tiled and turned about the pivot (the corner, or
// the middle with word 35 bit 3), then offset by start + speed x time, wrapped or clamped to 0..1.
vec2 moved(vec2 uv, vec2 scale, vec2 start, vec2 speed, bool held, vec2 turn, float pivot, vec2 extra,
		float turn_extra, vec2 random_start, bool clock, float seed, float age) {
	float t = clock ? TIME : age;
	vec2 s0 = mix(start, fract(vec2(seed * 7.13, seed * 3.71) + vec2(0.17, 0.53)), random_start);
	vec2 off = s0 + (speed + seed * extra) * t;
	off = held ? clamp(off, 0.0, 1.0) : fract(off);
	float a = turn.x + (turn.y + seed * turn_extra) * t;
	vec2 q = (uv - pivot) * scale;
	q = vec2(cos(a) * q.x - sin(a) * q.y, sin(a) * q.x + cos(a) * q.y) + pivot;
	return q + off;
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

// [the colour, the opacity], the colour already times what covers when `whole`
vec4 worked_out(vec2 ua, vec2 ub, vec4 more_uv, vec3 tint, vec2 opacity, float seen, out bool whole) {
	vec2 shift = vec2(0.0);
	float flows = dot(flow_of, vec4(1.0));
	if (flows > 0.5) {
		vec2 f = vec2(1.0);
		if (flow_of.y > 0.5) { f *= look(tex_b, ub, clamp_u.y, clamp_v.y).rg; }
		if (flow_of.z > 0.5) { f *= look(tex_c, more_uv.xy, clamp_u.z, clamp_v.z).rg; }
		if (flow_of.w > 0.5) { f *= look(tex_d, more_uv.zw, clamp_u.w, clamp_v.w).rg; }
		shift = flows < 1.5 ? (f - 0.5) * 0.5 : flows < 2.5 ? f - 0.25 : 2.0 * f - 0.25;
	}
	vec4 a = look(tex_a, ua + shift * moved_of.x, clamp_u.x, clamp_v.x);
	vec4 b = look(tex_b, ub + shift * moved_of.y, clamp_u.y, clamp_v.y);
	vec4 c = look(tex_c, more_uv.xy + shift * moved_of.z, clamp_u.z, clamp_v.z);
	vec4 d = look(tex_d, more_uv.zw + shift * moved_of.w, clamp_u.w, clamp_v.w);
	vec4 extra = a * added_of.x + b * added_of.y + c * added_of.z + d * added_of.w;
	whole = prog_kind == 1;
	if (whole) {
		return vec4(seen * (linear(tinted ? a.rgb * tint : a.rgb) * a.a + linear(extra.rgb * tint) * extra.a), clamp(seen * a.a, 0.0, 1.0));
	}
	vec3 rgb = colour_gain * mix(vec3(1.0), a.rgb, colour_of.x) * mix(vec3(1.0), b.rgb, colour_of.y)
			* mix(vec3(1.0), c.rgb, colour_of.z) * mix(vec3(1.0), d.rgb, colour_of.w) * (tinted ? tint : vec3(1.0));
	float own = dissolve == 1 || alpha_last ? 1.0 : opacity.x;
	float acc = own;
	if (alpha_gain.x > 0.0) { acc = clamp(acc * a.a * alpha_gain.x, 0.0, 1.0); }
	if (alpha_gain.y > 0.0) { acc = clamp(acc * b.a * alpha_gain.y, 0.0, 1.0); }
	if (alpha_gain.z > 0.0) { acc = clamp(acc * c.a * alpha_gain.z, 0.0, 1.0); }
	if (alpha_gain.w > 0.0) { acc = clamp(acc * d.a * alpha_gain.w, 0.0, 1.0); }
	if (prog_kind == 2) {
		rgb += extra.rgb;
	} else if (prog_kind == 3) {
		rgb = clamp(rgb, 0.0, 1.0) + extra.rgb;
		if (alpha_last) { rgb *= tint; }
		acc = clamp(acc + extra.a, 0.0, 1.0);
	} else if (prog_kind == 4) {
		acc = clamp(acc + extra.a, 0.0, 1.0);
	}
	if (dissolve != 0) {
		acc = acc > 0.0 ? min(pow(acc, 10.0 * opacity.y), 1.0) : 0.0;
	}
	if (dissolve == 1 || alpha_last) {
		acc *= opacity.x;
	}
	if (alpha_ref >= 0.0 && (alpha_above ? acc >= alpha_ref : acc <= alpha_ref)) {
		acc = 0.0;
	}
	return vec4(linear(clamp(rgb, 0.0, 1.0)), acc * seen / max(opacity.x, 1e-5));
}
