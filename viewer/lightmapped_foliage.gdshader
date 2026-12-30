// Leaves and grass of a location (shader maps named scene_foliage*, alpha-tested in d3sno's shader
// list) with their lightmap (see lightmapped.gdshaderinc). Their textures are leaf atlases whose alpha
// is almost all 0 or 1, so the leaves are cut out sharply (alpha scissor, edges smoothed by alpha to
// coverage) instead of blended: they then hide one another in depth order rather than smearing into
// one flat sheet. Light also shines through a leaf from behind (BACKLIGHT).
//
// Wind (the *_weather_deform shaders): the second stored vertex colour (CUSTOM0, its first three bytes)
// is 0 on trunks and up to about 100/255 on leaves, so we read it as how far a vertex sways; the
// first byte also shifts the phase, so neighbouring leaves do not move as one. The weather's wind (weather.gd,
// units a second) says how strongly and which way they lean; the sway itself, its size and speed, are our own:
// the game's foliage shaders are not described.
shader_type spatial;
render_mode cull_disabled;
#include "res://viewer/lightmapped.gdshaderinc"
uniform float cutoff = 0.5;
uniform float translucency = 0.45;
uniform float sway = 0.0;        // units of sway at a weight of 1 (0: no wind)
global uniform vec3 wind;
const float WIND_USUAL = 8.0;    // units a second: the wind the sway's size is for
uniform float sway_speed = 1.6;  // radians per second

void vertex() {
	float blows = min(length(wind) / WIND_USUAL, 2.5);
	if (sway > 0.0 && blows > 0.0) {
		float weight = CUSTOM0.r + CUSTOM0.g + CUSTOM0.b;
		vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		float phase = dot(world.xz, vec2(0.031, 0.047)) + CUSTOM0.r * 6.0;
		float t = TIME * sway_speed + phase;
		// a slow lean and a faster flutter, both across the ground
		vec3 push = vec3(sin(t) + 0.35 * sin(t * 2.7 + 1.3), 0.0, 0.6 * cos(t * 0.8) + 0.3 * sin(t * 3.1));
		push.y = -0.25 * abs(sin(t));
		push = push * blows + 0.4 * normalize(wind) * blows;
		VERTEX += inverse(mat3(MODEL_MATRIX)) * (push * weight * sway);
	}
}

void fragment() {
	vec4 c = lightmapped(UV, UV2);
	ALBEDO = c.rgb;
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = cutoff;
	ALPHA_ANTIALIASING_EDGE = 0.3;
	ALPHA_TEXTURE_COORDINATE = UV * vec2(textureSize(albedo_tex, 0));
	BACKLIGHT = c.rgb * translucency;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
