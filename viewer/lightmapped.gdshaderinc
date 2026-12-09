// A location's part with a lightmap (texture slot 2, SHADERTEX_LIGHTMAP): the diffuse texture times
// the lightmap's red channel (d3sno: a lightmap carries its value in red only), sampled at the
// second texture coordinate (TEXCOORD_1, d3sno's Draw.uv2) with V times the lightmap's own V scale
// (flConsoleLightmapVScale of its .tex). That the value multiplies the colour is our reading: the
// game's shaders are not described. Our own lights still light the part on top.
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D lightmap_tex : filter_linear, repeat_disable;
uniform float lightmap_v_scale = 1.0;
uniform float lightmap_strength = 1.0;  // 0: as before, 1: the full lightmap

vec4 lightmapped(vec2 uv, vec2 uv2) {
	vec4 c = texture(albedo_tex, uv);
	float light = texture(lightmap_tex, vec2(uv2.x, uv2.y * lightmap_v_scale)).r;
	c.rgb *= mix(1.0, light, lightmap_strength);
	return c;
}
