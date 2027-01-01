// Clouds, storms of sand and snow and sheets of smoke (scene_MistClouds, scene_SandStorm*, scene_SandVortex,
// scene_SnowStorm, scene_Crater_*SmokeSheet), as our clean-room description gives them (braki2 _opis_actor_programs
// A009, A010, A011, A027, A033, A046, A159): the colour of the picture in slot 1 under the place's light, the opacity
// the product of three pictures' (slots 12, 14, 16; of the first too, for some), each with its own scale and scroll,
// and of the vertices' alpha, and for the clouds and the sand of the weather's strength now (weather.gd): in calm
// weather there are none; most go out near the camera. Ours: the light is the place's as everywhere here, not the
// vertices' (the crater's smoke, whose sums are cut off on the way, takes half a light), the soft edge where a sheet
// meets the scene (`soft`, in units), and the height they end at (`ceiling`).
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled;

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform sampler2D colour_tex : filter_linear_mipmap, repeat_enable, hint_default_white;  // slot 1
uniform sampler2D veil_a : filter_linear_mipmap, repeat_enable, hint_default_white;      // slot 12
uniform sampler2D veil_b : filter_linear_mipmap, repeat_enable, hint_default_white;      // slot 14
uniform sampler2D veil_c : filter_linear_mipmap, repeat_enable, hint_default_white;      // slot 16
uniform vec4 uv_colour = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec4 uv_a = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec4 uv_b = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec4 uv_c = vec4(1.0, 1.0, 0.0, 0.0);
uniform float gain = 1.0;            // times the opacity
uniform float bright = 1.0;          // times the colour
uniform bool own_alpha = false;      // the first picture's alpha counts
uniform bool smoke = false;          // the crater's: the other pictures' colours in it too
uniform bool near_fade = true;
uniform bool by_weather = false;     // as strong as the weather is
global uniform float weather;
uniform vec3 tint = vec3(1.0);       // (water.gdshader)
uniform vec3 emissive = vec3(0.0);
uniform float soft = 6.0;
uniform float ceiling = 1e9;         // world height above which it fades out (the hero's ground and a margin)
uniform float ceiling_fade = 10.0;   // over this many units
varying float world_height;

void vertex() {
	world_height = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
}

void fragment() {
	vec4 c = texture(colour_tex, UV * uv_colour.xy + uv_colour.zw * TIME);
	vec4 a = texture(veil_a, UV * uv_a.xy + uv_a.zw * TIME);
	vec4 b = texture(veil_b, UV * uv_b.xy + uv_b.zw * TIME);
	vec4 d = texture(veil_c, UV * uv_c.xy + uv_c.zw * TIME);
	float o = clamp(gain * (by_weather ? weather : 1.0) * COLOR.a * a.a * b.a * (smoke ? 1.0 : d.a * (own_alpha ? c.a : 1.0)), 0.0, 1.0);
	vec3 body = c.rgb * bright;
	if (smoke) {
		o = clamp(2.0 * c.a * clamp(2.0 * d.a * o, 0.0, 1.0), 0.0, 1.0);
		body *= min(d.rgb * min(0.5 * tint + emissive + b.rgb, vec3(1.0)), vec3(1.0));
		EMISSION = pow(min(body, vec3(1.0)), vec3(2.2));
		ALBEDO = vec3(0.0);
	} else {
		ALBEDO = pow(min(body * tint, vec3(1.0)), vec3(2.2));
		EMISSION = pow(min(body * (0.5 * tint + emissive), vec3(1.0)), vec3(2.2)) - pow(min(body * tint, vec3(1.0)) * 0.5, vec3(2.2));
		EMISSION = max(EMISSION, vec3(0.0));
	}
	if (near_fade) {
		o *= clamp(-VERTEX.z * 0.025, 0.0, 1.0);
	}
	float depth = textureLod(depth_tex, SCREEN_UV, 0.0).r;
	vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	o *= clamp((VERTEX.z - behind.z / behind.w) / soft, 0.0, 1.0);
	o *= clamp((ceiling - world_height) / ceiling_fade, 0.0, 1.0);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	ALPHA *= o;
}
