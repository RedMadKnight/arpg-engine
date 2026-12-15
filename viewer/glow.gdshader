// An effect actor's shape of light (actor type 3: a ring's glow, a ground geo, Tempest Rush's rush of air;
// main.gd _glow_materials): its texture added to what is behind, unlit. An alpha layer of its material
// with no colour of its own (barbarian_cleave_alphaWipe_02 on the rush of air) is a wipe across it, moved
// by its scroll: over the particle's age when the actor is a particle (actor_particles.gd sets `age`),
// else over the clock. Ours: the game's FX shaders (actor_additive_alphaMult_charge...) are not read, and
// the wipe's texture moves along its scroll (the rush of air's lights from the monk back along it, once
// in a particle's 0.5 s life: its scroll is 2 lengths a second, and what it has passed stays dark);
// moved the other way its front, ahead of him, lit last.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_add;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D wipe_tex : filter_linear_mipmap, repeat_enable;
uniform bool use_wipe = false;
uniform bool wipe_from_alpha = true;   // the wipe's shape is in its alpha (else in its red)
uniform vec4 wipe_uv = vec4(1.0, 1.0, 0.0, 0.0);  // xy scale, zw scroll in texture lengths a second
uniform float age = -1.0;              // the particle's age in seconds; below 0 the clock
uniform float fade = 1.0;              // the particle's opacity

void fragment() {
	vec4 t = texture(albedo_tex, UV);
	float a = t.a * fade;
	if (use_wipe) {
		vec2 at = UV * wipe_uv.xy - wipe_uv.zw * (age >= 0.0 ? age : TIME);
		vec4 w = texture(wipe_tex, at);
		a *= wipe_from_alpha ? w.a : w.r;
		if (age >= 0.0 && (at.x < 0.0 || at.y < 0.0) && (wipe_uv.z != 0.0 || wipe_uv.w != 0.0)) {
			a = 0.0;  // a particle's wipe goes by once: what it has passed is gone, not wiped again
		}
	}
	ALBEDO = t.rgb;
	ALPHA = a;
}
