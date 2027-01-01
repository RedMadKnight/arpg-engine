// Water (shader maps scene_river*, scene_large_water*, prop_Water, portal_Water, scene_Bog_Water, scene_tarpits,
// scene_opaque_liquid), as our clean-room description of the game's programs gives it (braki2
// _opis_water_programs): two normal maps, each with a scale and a scroll of its own, and the ripple map's calm
// waves and rings make the surface's normal; what lies below is seen shifted by it, under the water's own colour (slot 19,
// its alpha how much it covers), then the foam where a mask is bright, then a picture of the surroundings shifted by
// the normal, the more of it the flatter the eye looks along the water. The vertices' alpha is the soft bank.
// Ours: what is seen through is the solid scene alone (the game's has the ground's decals too), no mirrored scene (the game adds one within 4 units of the plane); the highlight comes from every light, not from two; the light map's green is taken as 1, as
// elsewhere; the sum of lit and unlit is of stored values as if the light were a half (see lightmapped_gloss).
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D normal_a : filter_linear_mipmap_anisotropic, repeat_enable, hint_normal;  // slot 3
uniform sampler2D normal_b : filter_linear_mipmap_anisotropic, repeat_enable, hint_normal;  // slot 1
uniform sampler2D murk_tex : filter_linear_mipmap, repeat_enable, hint_default_transparent;  // slot 19
uniform sampler2D env_tex : filter_linear_mipmap, repeat_enable, hint_default_black;         // slot 4
uniform sampler2D foam_tex : filter_linear_mipmap, repeat_enable, hint_default_transparent;  // slot 11
uniform sampler2D foam_mask : filter_linear_mipmap, repeat_enable, hint_default_black;       // slot 55
uniform bool held_mask = false;  // that one is not repeated
uniform sampler2D cover_tex : filter_linear_mipmap, repeat_enable, hint_default_white;       // slot 12
uniform sampler2D waves_tex : filter_linear_mipmap, repeat_enable, hint_default_black;       // puddleWaves
// each slot's scale (xy) and scroll (zw, texture lengths a second), and its turning (radians a second)
uniform vec4 uv_a = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec4 uv_b = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec4 uv_murk = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec4 uv_env = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec4 uv_foam = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec4 turn = vec4(0.0);  // normal_a, normal_b, murk, env
uniform int kind = 0;           // 0 clear water, 1 a bog's or tar (nothing seen through), 2 a still liquid (no normal maps)
uniform bool foam = false;      // the rivers'
uniform bool cover = false;     // slot 12's alpha times the opacity (kind 1: times the surroundings)
uniform bool unlit = false;     // the High Heavens' pools: as in a full light
uniform bool env_by_screen = false;  // scene_large_water_fixedenv: its picture slides with the screen
uniform vec3 fresnel = vec3(0.2, 0.8, 5.0);
uniform float normal_scale = 1.0;
uniform vec3 tint = vec3(1.0);  // ours: halfway between its ambient and diffuse colours (one light here)
uniform vec3 emissive = vec3(0.0);
uniform vec3 specular = vec3(0.0);
uniform float power = 1.0;

#include "res://viewer/rings.gdshaderinc"

const float RIPPLES = 154.0;  // the ripple map's width in units; its background's two scales are below
varying vec3 world_pos;
varying vec3 shine_normal;

vec2 at(vec2 uv, vec4 how, float spin) {
	vec2 p = uv * how.xy;
	if (spin != 0.0) {
		float c = cos(spin * TIME), s = sin(spin * TIME);
		p = vec2(c * p.x - s * p.y, s * p.x + c * p.y);
	}
	return p + how.zw * TIME;
}

vec3 normal_at(sampler2D map, vec2 uv) {
	vec2 n = texture(map, uv).rg * 2.0 - 1.0;
	return vec3(n, sqrt(max(1.0 - dot(n, n), 0.0)));
}

float wave(vec2 q) {
	return 0.3 * (texture(waves_tex, q * 5.0 + vec2(0.005, 0.01) * TIME).r
			+ texture(waves_tex, q * 4.0 + vec2(-0.01, -0.005) * TIME).r);
}

vec3 stored(vec3 c) {
	return pow(max(c, vec3(0.0)), vec3(1.0 / 2.2));
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// the game's axes: x, y on the ground, z up; ours x, -z, y
	vec2 q = world_pos.xz / RIPPLES;
	const float e = 1.0 / 768.0;
	vec2 slope = vec2(wave(q + vec2(e, 0.0)) - wave(q - vec2(e, 0.0)), wave(q + vec2(0.0, e)) - wave(q - vec2(0.0, e)));
	vec3 n = normalize(vec3(slope + ring_slope(world_pos.xz), 64.0 / 255.0));
	if (kind != 2) {
		n = normalize(n + normal_at(normal_a, at(UV, uv_a, turn.x)) + normal_at(normal_b, at(UV, uv_b, turn.y)));
	}
	n.xy *= normal_scale;
	vec3 up = vec3(n.x, n.z, -n.y);
	vec3 eye = normalize(CAMERA_POSITION_WORLD - world_pos);
	float mirror = fresnel.x + fresnel.y * pow(1.0 - clamp(dot(up, eye), 0.0, 1.0), fresnel.z);

	vec4 murk = texture(murk_tex, at(UV, uv_murk, turn.z) + 0.12 * n.xy);
	vec2 env_at = at(UV, uv_env, turn.w) + 0.5 - 0.38 * n.xy;
	if (env_by_screen) {
		env_at = 0.5 + 0.5 * (vec2(SCREEN_UV.x, 1.0 - SCREEN_UV.y) * 2.0 - 1.0 + NORMAL.xy) + uv_env.zw * TIME + 0.12 * n.xy;
	}
	vec3 env = texture(env_tex, env_at).rgb;
	float over = texture(cover_tex, UV).a;
	float opacity = COLOR.a;
	vec3 lit_by = unlit ? vec3(0.0) : tint;
	vec3 held = unlit ? vec3(1.0) : 0.5 * tint + emissive;  // what it has without the lights: half the light, and its own
	float seen = 0.0;  // how much of what lies below comes through
	vec3 body = murk.rgb;
	if (kind == 0) {
		float w = murk.a * COLOR.a;
		body *= w;
		seen = 1.0 - w;
		if (foam) {
			vec4 f = texture(foam_tex, at(UV, uv_foam, 0.0));
			f.a *= texture(foam_mask, held_mask ? clamp(UV, vec2(0.0), vec2(1.0)) : UV).r;
			body = mix(body, f.rgb, f.a);
			seen *= 1.0 - f.a;
		}
		opacity *= cover ? over : 1.0;
	} else if (cover) {
		mirror *= over;
	}
	body = mix(body, env, mirror);  // (the surroundings are lit as the water is)
	seen *= 1.0 - mirror;
	vec3 below = vec3(0.0);
	if (seen > 0.004) {
		vec2 s = clamp(SCREEN_UV + 0.12 * n.xy, vec2(0.0), vec2(1.0));
		float d = textureLod(depth_tex, s, 0.0).r;  // (reversed: 0 is infinitely far)
		if (d >= FRAGCOORD.z || d <= 0.000001) {  // before the water, or nothing there
			s = SCREEN_UV;
		}
		below = stored(textureLod(screen_tex, s, 0.0).rgb) * seen;
	}
	body = min(body, vec3(1.0));
	ALBEDO = pow(body * lit_by, vec3(2.2));
	EMISSION = max(pow(min(body * held + below, vec3(1.0)), vec3(2.2)) - pow(body * 0.5 * lit_by, vec3(2.2)), vec3(0.0));
	shine_normal = normalize((VIEW_MATRIX * vec4(up, 0.0)).xyz);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	ALPHA *= opacity;  // (times what a fading wall leaves)
}

void light() {
	DIFFUSE_LIGHT += max(dot(NORMAL, LIGHT), 0.0) * ATTENUATION * LIGHT_COLOR / PI;
	if (specular != vec3(0.0)) {  // as the lit bodies' (lit_materials.gd), by the water's own normal
		float lobe = pow(max(dot(reflect(-LIGHT, shine_normal), VIEW), 0.0), power);
		float strength = SPECULAR_AMOUNT * (LIGHT_IS_DIRECTIONAL ? 1.0 : 0.5) * ATTENUATION;
		vec3 hue = LIGHT_COLOR / max(max(LIGHT_COLOR.r, max(LIGHT_COLOR.g, LIGHT_COLOR.b)), 0.0001);
		SPECULAR_LIGHT += pow(min(specular * lobe * strength, vec3(1.0)), vec3(2.2)) * hue;
	}
}
