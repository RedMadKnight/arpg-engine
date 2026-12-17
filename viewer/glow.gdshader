// An effect actor's shape of light (actor type 3: a ring's glow, a ground geo, Tempest Rush's rush of air;
// main.gd _glow_materials): its texture added to what is behind by its alpha, unlit, both sides. An alpha
// layer of its material with no colour of its own (barbarian_cleave_alphaWipe_02 on the rush of air) is a
// wipe across it, as d3sno describes actor_additive_alphaMult_charge (73_fx_shader_alphaMult_charge.md):
// the albedo's colour, its alpha times the wipe's alpha; the wipe's UV is the mesh's, tiled by its block's
// scale and moved by its scroll over the particle's age (actor_particles.gd sets `age`, else the clock),
// wrapped in U and clamped in V (the wipe's V edges are clear, so past them nothing shows). The sign of
// the move is d3sno's inferred +; `wipe_sign` keeps it switchable. The albedo is tiled and moved by its own
// scroll the same way (`diffuse_uv`: a fireball's flowing flame). The blend below is the additive one; the
// viewer makes copies with blend_mix, blend_premul_alpha or blend_sub for other shader maps (main.gd
// _glow_blend).
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled, blend_add;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D wipe_tex : filter_linear_mipmap, repeat_disable;  // V clamped; U wrapped below
uniform bool use_wipe = false;
uniform bool wipe_from_alpha = true;   // the wipe's shape is in its alpha (else in its red)
uniform vec4 wipe_uv = vec4(1.0, 1.0, 0.0, 0.0);  // xy scale, zw scroll in texture lengths a second
uniform vec4 diffuse_uv = vec4(1.0, 1.0, 0.0, 0.0);  // the albedo's: xy scale, zw scroll a second
uniform float age = -1.0;              // the particle's age in seconds; below 0 the clock
uniform float fade = 1.0;              // the particle's opacity
uniform float wipe_sign = 1.0;         // the wipe's way along its scroll (d3sno: + inferred)
// an edge-alpha shader map (edge_alpha_additive_unlit: a lantern's or a fire's glow sphere): its alpha
// falls to nothing where the surface turns away from the eye, a soft halo with no rim; 2 (invEdgeAlpha):
// the other way, clear facing the eye, seen at its rim (ours: the falloff linear in the facing)
uniform int edge_mode = 0;
// the particle colour's tint (actor_particles.gd, as D3Particles colours a card: its rgb; its 4th byte is not
// opacity); white when the glow is no particle's
uniform vec3 tint = vec3(1.0);
// an edge-alpha glow sphere is drawn by its facing half only (both halves added doubled it: a solid ball) and
// fades where it goes into the walls and the floor over `soft_range` (ours: a sphere cut by them stood with a
// hard rim)
uniform float soft_range = 1.0;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;

void fragment() {
	float clock = age >= 0.0 ? age : TIME;
	vec4 t = texture(albedo_tex, UV * diffuse_uv.xy + diffuse_uv.zw * clock);
	float a = t.a * fade;
	if (use_wipe) {
		vec2 at = UV * wipe_uv.xy + wipe_sign * wipe_uv.zw * clock;
		// U wrapped by hand (the sampler clamps both): the unwrapped UV's slopes keep the mip level
		vec4 w = textureGrad(wipe_tex, vec2(fract(at.x), at.y), dFdx(at), dFdy(at));
		a *= (at.y < 0.0 || at.y > 1.0) ? 0.0 : (wipe_from_alpha ? w.a : w.r);
	}
	if (edge_mode != 0) {
		float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
		a *= edge_mode == 1 ? facing : 1.0 - facing;
		if (!FRONT_FACING) {
			a = 0.0;
		}
		if (soft_range > 0.0) {
			float d = texture(depth_tex, SCREEN_UV).r;
			vec4 at_scene = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, d, 1.0);
			float behind = (-at_scene.z / at_scene.w) - (-VERTEX.z);
			a *= clamp(behind / soft_range, 0.0, 1.0);
		}
	}
	ALBEDO = t.rgb * tint;
	ALPHA = a;
}
