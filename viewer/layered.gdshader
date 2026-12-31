// An actor part whose material is in layers (SHADERTEX_DIFFUSE_LAYER_1..4 with ALPHA_LAYER_1..4, d3sno's
// ShaderTex names; the town portal's actor_transparent_townPortal): our own reading, not the game's
// shader. Each layer's colour laid over those below by its alpha layer, each with its own tiling and
// scroll, masked by the material's alpha (SHADERTEX_ALPHA); drawn as added light. A grey layer (the
// portal's alpha3 band in a colour slot) lays its brightness in the hue of the layers below, not white. The diffuse slot there holds
// a distortion map and is not drawn.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_add, fog_disabled;

uniform sampler2D diffuse_tex[4] : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D alpha_tex[4] : filter_linear_mipmap, repeat_enable;
uniform sampler2D mask_tex : filter_linear_mipmap, repeat_enable;
uniform int layers = 0;
uniform bool use_mask = false;
uniform vec4 diffuse_uv[4];  // xy scale, zw scroll per second
uniform vec4 alpha_uv[4];
uniform vec4 mask_uv = vec4(1.0, 1.0, 0.0, 0.0);
uniform bool alpha_in_red[4];   // an alpha layer with no alpha channel: its red is the alpha
uniform bool grey[4];           // a grey diffuse layer (a mask in a colour slot): its brightness in the hue below
uniform bool mask_in_red = false;
uniform float strength = 1.0;

void fragment() {
	vec3 sum = vec3(0.0);
	for (int i = 0; i < 4; i++) {
		if (i >= layers) {
			break;
		}
		vec4 d = texture(diffuse_tex[i], UV * diffuse_uv[i].xy + diffuse_uv[i].zw * TIME);
		vec4 a = texture(alpha_tex[i], UV * alpha_uv[i].xy + alpha_uv[i].zw * TIME);
		float k = alpha_in_red[i] ? a.r : a.a;
		// each layer over those below; a grey one in the hue of those below (white would wash out the swirl)
		vec3 hue = sum / max(max(sum.r, sum.g), max(sum.b, 0.05));
		sum = mix(sum, grey[i] ? hue * d.r : d.rgb, k);
	}
	float m = 1.0;
	if (use_mask) {
		vec4 t = texture(mask_tex, UV * mask_uv.xy + mask_uv.zw * TIME);
		m = mask_in_red ? t.r : t.a;
	}
	ALBEDO = sum * m * strength;
	ALPHA *= 1.0;
}
