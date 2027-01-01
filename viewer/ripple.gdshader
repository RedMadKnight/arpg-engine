// A particle drawn into the water's map of rings or into the map that parts the mist (viewer/ripple_maps.gd): seen from
// straight above, added to what is there. Our clean-room descriptions: particle_water_sim (one + one: the texture times
// the particle's opacity) and particle_fog_sim (source alpha + one: the texture times its colour), values as stored.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_disabled, skip_vertex_transform, fog_disabled, blend_add;

uniform sampler2D albedo_tex : filter_linear_mipmap, repeat_disable;
uniform vec4 frames[64];
uniform int frame_count = 1;
uniform float aspect = 1.0;
uniform bool by_alpha = true;  // the mist's: the texture's own alpha and the particle's colour count too

varying vec2 frame_uv;

void vertex() {
	// INSTANCE_CUSTOM: as in particle.gdshader (roll, stretch, frame, age)
	float size = length(MODEL_MATRIX[0].xyz);
	vec2 q = VERTEX.xy * vec2(1.0, max(INSTANCE_CUSTOM.y, 0.01) * aspect);
	float c = cos(INSTANCE_CUSTOM.x), s = sin(INSTANCE_CUSTOM.x);
	q = vec2(c * q.x - s * q.y, s * q.x + c * q.y) * size;
	vec2 along = MODEL_MATRIX[0].xz;  // turned with the card, laid flat
	along = dot(along, along) > 1e-8 ? normalize(along) : vec2(1.0, 0.0);
	vec2 across = vec2(along.y, -along.x);
	vec2 flat_at = along * q.x + across * q.y;
	VERTEX = (VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz + vec3(flat_at.x, 0.0, flat_at.y), 1.0)).xyz;
	POSITION = PROJECTION_MATRIX * vec4(VERTEX, 1.0);
	NORMAL = vec3(0.0, 0.0, 1.0);
	vec4 rect = frames[clamp(int(INSTANCE_CUSTOM.z + 0.5), 0, max(frame_count - 1, 0))];
	frame_uv = rect.xy + UV * rect.zw;
}

void fragment() {
	vec4 t = texture(albedo_tex, frame_uv);
	ALBEDO = by_alpha ? t.rgb * COLOR.rgb : t.rgb;
	ALPHA = clamp(COLOR.a * (by_alpha ? t.a : 1.0), 0.0, 1.0);
}
