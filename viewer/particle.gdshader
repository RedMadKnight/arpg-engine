// A game particle system's cards (viewer/particle_system.gd): one MultiMesh of unit quads, one card per
// particle. Our own drawing of what
// d3sno describes (70_particles.md): the card's size, roll and stretch, its flipbook frame, its colour and
// opacity; the facing modes are our reading of the ParticleFacing names. blend_mix is replaced per material.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, skip_vertex_transform, fog_disabled, blend_mix;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D mask_tex : filter_linear_mipmap, repeat_enable;
uniform bool use_mask = false;
uniform bool mask_from_alpha = true;
uniform bool mask_tints = false;   // the alpha texture is coloured: it colours the card too
uniform int facing = 0;            // 0 camera, 1 flat in the card's xy, 2 upright around the card's z,
                                   // 3 level, its y along the camera's heading (camera-locked-XY)
uniform bool bottom_aligned = false;  // the card grows from its bottom edge (flag bit 7)
uniform sampler2D depth_tex : hint_depth_texture, filter_linear;
uniform float soft_range = 0.0;    // soft particles (the map's name says soft): fade within this of what is behind
// a pass that draws whatever is in front of it (depth function "always": most spells' premultiplied cards):
// cut hard along the uneven ground it lies on otherwise. Ours: not always, but this much nearer the eye than it
// is, so that a wall well before it still hides it
uniform float lift = 0.0;
uniform float aspect = 1.0;
uniform bool premultiply = false;  // blend_premul_alpha: the colour times its alpha here (straight textures)        // the frame's height / width in pixels (a 32x128 ray: 4)
// particle_blendadd_pma: the first layer covers what is behind, untinted; the second is tinted and added
uniform bool layered = false;
#include "res://viewer/fx_programs.gdshaderinc"
varying vec4 more_uv;                 // tex_c's and tex_d's
varying vec2 opacity;                 // the particle's alpha and its second one
uniform vec4 frames[64];           // the texture's frames: x, y, width, height in 0..1
uniform vec4 mask_frames[64];      // the alpha texture's own frames, when it has some and the flipbook is the colour's
uniform int mask_frame_count = 1;
uniform bool frames_on_mask = false;  // the flipbook is the alpha texture's (a torch's flameAlpha); the colour tiles
uniform int frame_count = 1;
uniform vec2 uv_scale = vec2(1.0);
uniform vec2 scroll = vec2(0.0);   // texture units per second (the animation block's mode 2, d3sno PA7)
uniform vec2 scroll_start = vec2(0.0);  // its start offset
uniform bool scroll_clamp = false;  // the offset held in 0..1, not wrapped
uniform vec2 uv_turn = vec2(0.0);  // the UV's turn: start (radians), speed (radians per second)
uniform float uv_pivot = 0.0;      // turned and tiled about this point of the texture (0 corner, 0.5 middle)
uniform float mask_uv_pivot = 0.0;
uniform vec2 mask_uv_scale = vec2(1.0);  // the alpha texture's own tiling, scroll, start, clamp and turn
uniform vec2 mask_scroll = vec2(0.0);
uniform vec2 mask_scroll_start = vec2(0.0);
uniform bool mask_scroll_clamp = false;
uniform vec2 mask_uv_turn = vec2(0.0);
// each particle's own scroll and turn (the description's point 8): speeds of base + its draw x these extras, a
// random start where the block says so (x, y: 1 random), by its age (or the clock, the block's bit 2)
uniform vec2 scroll_random = vec2(0.0);
uniform float uv_turn_random = 0.0;
uniform vec2 scroll_random_start = vec2(0.0);
uniform bool scroll_client_time = false;
uniform vec2 mask_scroll_random = vec2(0.0);
uniform float mask_uv_turn_random = 0.0;
uniform vec2 mask_scroll_random_start = vec2(0.0);
uniform bool mask_scroll_client_time = false;
uniform float alpha_multiplier = 1.0;
uniform float length_scale = 1.0;  // the cards' height times this (ours: a passage's rays drawn longer)
uniform float fan_angle = 0.0;     // upright cards: each turned up to this (radians) about the vertical, by its
uniform vec3 fan_centre = vec3(0.0);  // place across the fan: left of this centre to the left (world space)
uniform float fan_half = 8.0;         // the place across that turns it fully
uniform float fan_widen = 0.0;     // and this much wider at its ends than at its middle (a fan of rays: ours)
uniform vec3 lean_dir = vec3(0.0);  // upright cards leant this way (world, flat) by their roll's size instead of
                                    // rolled toward the camera: a passage's rays into the open side (ours)
uniform float colour_multiplier = 1.0;

varying vec2 frame_uv;
varying float far_fade;
// eType 7 and 8 fade with distance from the camera: full up to 80 units, 0 at 85 (d3sno 70_particles.md PA10.9)
uniform bool fade_with_distance = false;
// eType 6 and 8 foliage sways (d3sno 70_particles.md PA10.6: the flFoliage fields; the game's sway formula
// is not known, so ours): the card's top moves along the weather's wind by size x sway_amount x a sine of
// sway_freq a second, leant by sway_lean, and is pushed away from push_from (the hero) within push_radius
global uniform vec3 wind;          // units a second (weather.gd)
const float WIND_USUAL = 8.0;      // the wind those sizes are for
uniform float sway_freq = 0.0;
uniform float sway_amount = 0.0;
uniform float sway_lean = 0.0;
uniform float push_strength = 0.0;
uniform float push_radius = 4.0;
uniform vec3 push_from = vec3(0.0, -10000.0, 0.0);
varying vec2 mask_uv;

void vertex() {
	// INSTANCE_CUSTOM: roll (radians), stretch (height / width), frame index (its fraction x 1/0.45: the
// particle's own draw), its age (seconds)
	float size = length(MODEL_MATRIX[0].xyz);
	vec2 q = VERTEX.xy;
	q.x *= 1.0 + fan_widen * abs(VERTEX.y) * 2.0;
	if (bottom_aligned) {
		q.y += 0.5;
	}
	q.y *= max(INSTANCE_CUSTOM.y, 0.01) * aspect * length_scale;
	float c = cos(INSTANCE_CUSTOM.x), s = sin(INSTANCE_CUSTOM.x);
	q = vec2(c * q.x - s * q.y, s * q.x + c * q.y);
	vec3 centre = MODEL_MATRIX[3].xyz;
	far_fade = fade_with_distance ? clamp((85.0 - distance(INV_VIEW_MATRIX[3].xyz, centre)) / 5.0, 0.0, 1.0) : 1.0;
	vec3 world;
	if (facing == 1) {
		world = (MODEL_MATRIX * vec4(q, 0.0, 1.0)).xyz;
	} else if (facing == 2) {
		vec3 up = normalize(MODEL_MATRIX[2].xyz);
		if (dot(lean_dir, lean_dir) > 0.0) {
			vec3 side = normalize(lean_dir);
			if (fan_angle != 0.0) {  // the fan spread about the vertical, round the leaning way
				vec3 across0 = normalize(cross(vec3(0.0, 1.0, 0.0), side));
				float a0 = fan_angle * clamp(dot(centre - fan_centre, across0) / fan_half, -1.0, 1.0);
				side = side * cos(a0) + cross(vec3(0.0, 1.0, 0.0), side) * sin(a0);
			}
			float lean = min(abs(INSTANCE_CUSTOM.x), 1.4);
			up = normalize(up * cos(lean) + side * sin(lean));
			q = vec2(c * q.x + s * q.y, -s * q.x + c * q.y);  // the roll undone: the lean is its turn
		} else if (fan_angle != 0.0) {
			vec3 across = normalize(cross(vec3(0.0, 1.0, 0.0), up));
			float a = fan_angle * clamp(dot(centre - fan_centre, across) / fan_half, -1.0, 1.0);
			up = normalize(up * cos(a) + cross(vec3(0.0, 1.0, 0.0), up) * sin(a));
		}
		vec3 to_camera = INV_VIEW_MATRIX[3].xyz - centre;
		vec3 right = normalize(cross(up, to_camera));
		world = centre + (right * q.x + up * q.y) * size;
	} else if (facing == 3) {
		// level, its y along the camera's heading (the view direction less its up part); the system's z is up
		vec3 up = normalize(MODEL_MATRIX[2].xyz);
		vec3 ahead = -INV_VIEW_MATRIX[2].xyz;
		ahead -= up * dot(ahead, up);
		ahead = dot(ahead, ahead) > 1e-6 ? normalize(ahead) : normalize(MODEL_MATRIX[1].xyz);
		vec3 across = normalize(cross(ahead, up));
		world = centre + (across * q.x + ahead * q.y) * size;
	} else {
		world = centre + (INV_VIEW_MATRIX[0].xyz * q.x + INV_VIEW_MATRIX[1].xyz * q.y) * size;
	}
	if (sway_amount > 0.0 || sway_lean != 0.0 || push_strength > 0.0) {
		float h = clamp(VERTEX.y + 0.5, 0.0, 1.0);  // the card's bottom stays, its top moves most
		vec3 up = normalize(MODEL_MATRIX[2].xyz);
		vec3 blown = (wind - up * dot(wind, up)) / WIND_USUAL;
		blown *= min(1.0, 2.5 / max(length(blown), 0.001));
		float phase = dot(centre, vec3(0.37, 0.53, 0.71));
		vec3 move = blown * (sway_lean + sway_amount * sin(TAU * sway_freq * TIME + phase));
		vec3 away = centre - push_from;
		away -= up * dot(away, up);
		float d = length(away);
		if (push_strength > 0.0 && d < push_radius && d > 1e-4) {
			move += away / d * push_strength * (1.0 - d / push_radius);
		}
		world += move * size * h;
	}
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	// (always: a shader that names POSITION anywhere has no place of its own on the screen without it)
	POSITION = PROJECTION_MATRIX * vec4(VERTEX, 1.0);
	if (lift > 0.0) {  // its depth taken `lift` nearer the eye, its place on the screen unchanged
		vec4 near_by = PROJECTION_MATRIX * vec4(VERTEX * max(1.0 - lift / max(length(VERTEX), 0.001), 0.1), 1.0);
		POSITION.z = near_by.z / near_by.w * POSITION.w;
	}
	NORMAL = vec3(0.0, 0.0, 1.0);
	// (a second alpha comes as whole thousandths before the alpha: D3Particles)
	opacity = two_alphas ? vec2(fract(COLOR.a) / 0.999, floor(COLOR.a) * 0.001) : vec2(COLOR.a, 0.1);
	int f = clamp(int(INSTANCE_CUSTOM.z + 0.5), 0, max(frame_count - 1, 0));
	float seed = clamp((INSTANCE_CUSTOM.z - floor(INSTANCE_CUSTOM.z + 0.5)) / 0.45, 0.0, 1.0);
	float age = INSTANCE_CUSTOM.w;
	vec4 rect = frame_count > 0 ? frames[f] : vec4(0.0, 0.0, 1.0, 1.0);
	vec2 uv = vec2(UV.x, UV.y);
	if (frames_on_mask) {
		frame_uv = moved(uv, uv_scale, scroll_start, scroll, scroll_clamp, uv_turn, uv_pivot, scroll_random, uv_turn_random, scroll_random_start, scroll_client_time, seed, age);
		mask_uv = rect.xy + uv * rect.zw;
	} else {
		frame_uv = frame_count > 1 ? rect.xy + uv * rect.zw : moved(uv, uv_scale, scroll_start, scroll, scroll_clamp, uv_turn, uv_pivot, scroll_random, uv_turn_random, scroll_random_start, scroll_client_time, seed, age);
		if (mask_frame_count > 1) {
			// its own frames, kept in step with the colour's (the same share of the run)
			int mf = clamp(f * mask_frame_count / max(frame_count, 1), 0, mask_frame_count - 1);
			vec4 mrect = mask_frames[mf];
			mask_uv = mrect.xy + uv * mrect.zw;
		} else {
			mask_uv = moved(uv, mask_uv_scale, mask_scroll_start, mask_scroll, mask_scroll_clamp, mask_uv_turn, mask_uv_pivot, mask_scroll_random, mask_uv_turn_random, mask_scroll_random_start, mask_scroll_client_time, seed, age);  // all of it over the card
		}
	}
	if (program) {
		more_uv = vec4(moved(uv, c_uv_scale, c_scroll_start, c_scroll, c_scroll_clamp, c_uv_turn, c_uv_pivot, c_scroll_random, c_uv_turn_random, c_scroll_random_start, c_scroll_client_time, seed, age),
				moved(uv, d_uv_scale, d_scroll_start, d_scroll, d_scroll_clamp, d_uv_turn, d_uv_pivot, d_scroll_random, d_uv_turn_random, d_scroll_random_start, d_scroll_client_time, seed, age));
	}
}

void fragment() {
	vec4 t = texture(albedo_tex, frame_uv);
	float a = t.a;
	if (use_mask) {
		vec4 m = texture(mask_tex, mask_uv);
		a *= mask_from_alpha ? m.a : m.r;
		if (mask_tints) {
			t.rgb *= m.rgb;
		}
	}
	ALBEDO = t.rgb * COLOR.rgb * colour_multiplier;
	float soft = 1.0;
	if (soft_range > 0.0) {
		float depth = textureLod(depth_tex, SCREEN_UV, 0.0).r;
		vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
		soft = clamp((-behind.z / behind.w - -VERTEX.z) / soft_range, 0.0, 1.0);
	}
	ALPHA = clamp(a * opacity.x * alpha_multiplier * soft * far_fade, 0.0, 1.0);
	if (program) {
		bool whole;
		vec4 got = worked_out(frame_uv, mask_uv, more_uv, COLOR.rgb, opacity, opacity.x * alpha_multiplier * soft * far_fade, whole);
		ALPHA = clamp(got.a, 0.0, 1.0);
		ALBEDO = premultiply && !whole ? got.rgb * ALPHA : got.rgb;
	} else if (layered) {
		vec4 m = use_mask ? texture(mask_tex, mask_uv) : vec4(0.0);
		float part = opacity.x * soft * far_fade;
		ALPHA = clamp(t.a * part, 0.0, 1.0);
		ALBEDO = part * (t.rgb * t.a + pow(m.rgb, vec3(2.2)) * m.a * COLOR.rgb);
	} else if (premultiply) {
		ALBEDO *= ALPHA;
	}
}
