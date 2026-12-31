// See-through surfaces of a location that the game draws with shaders d3sno does not describe:
// waterfalls (scene_transparent_5_layer: the opacity in the alpha of the mask in texture slot 19,
// SHADERTEX_ALPHA), mist and fog planes (scene_fogPlanes*: the texture's alpha), clouds below the
// cliffs (scene_MistClouds, scene_SandStorm*: an opaque texture, so a fixed opacity of our own) and
// parts with vertex alpha (scene_vertalpha*). The stored vertex alpha (the colour's fourth byte)
// fades their edges. Our own choices, since the game's shaders are not described: the drift (the
// materials name no texture animation), and the soft fade where a surface meets what lies behind it
// (`soft`, in units; 0 for none) or comes near the camera.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D mask_tex : hint_default_white, filter_linear_mipmap;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform bool use_mask = false;          // opacity from the mask's alpha instead of the texture's
uniform bool use_texture_alpha = true;
uniform float opacity = 1.0;
uniform vec2 drift = vec2(0.0);         // UV per second
uniform vec2 churn = vec2(0.0);         // a second sample drifting this way (UV per second): foam that boils
uniform bool vertex_alpha = true;
uniform float soft = 0.0;
uniform float near_fade = 0.0;          // fully clear this close to the camera, full at twice that
uniform float ceiling = 1e9;            // world height above which it fades out (the hero's ground and a margin)
uniform float ceiling_fade = 10.0;      // over this many units
varying float world_height;

void vertex() {
	world_height = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
}

void fragment() {
	vec4 c = texture(albedo_tex, UV + drift * TIME);
	if (churn != vec2(0.0)) {
		c = mix(c, texture(albedo_tex, UV * 0.83 + vec2(0.37, 0.61) + churn * TIME), 0.5);
	}
	float a = opacity;
	if (use_mask) {
		a *= texture(mask_tex, UV).a;
	} else if (use_texture_alpha) {
		a *= c.a;
	}
	if (vertex_alpha) {
		a *= COLOR.a;
	}
	if (soft > 0.0) {
		float depth = textureLod(depth_tex, SCREEN_UV, 0.0).r;
		vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
		behind.xyz /= behind.w;
		a *= clamp((VERTEX.z - behind.z) / soft, 0.0, 1.0);
	}
	a *= clamp((ceiling - world_height) / ceiling_fade, 0.0, 1.0);
	if (near_fade > 0.0) {
		a *= clamp((-VERTEX.z - near_fade) / near_fade, 0.0, 1.0);
	}
	ALBEDO = c.rgb;
	ROUGHNESS = 0.9;
	SPECULAR = 0.0;
	ALPHA *= a;
}
