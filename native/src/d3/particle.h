// Particle files (.prt, group 27), ported from d3sno particle.py (read_particle, the render view) and the
// particle rows of d3sno's layouts.tsv (record-relative offsets; the record starts at file 0x10), on Switch
// and x360. PS3 files (an older revision, other offsets) are refused for now.
//
// A curve is a list of 0 or 1 records of 0x30 bytes: node count, loop start and end, distribution, scalar
// function, its values at 0 and 1, and the node pair at +0x28. A node is min, max, time; min and max are
// one value (float, int, ticks), three floats (vectors) or four colour bytes R, G, B, A. Values are given
// converted as d3sno's render view gives them: ticks to seconds, per tick to per second (x60), per tick
// squared to per second squared (x3600), colour bytes to 0..1.
//
// What the values do when the game draws them is d3sno's description (70_particles.md: much INFERRED);
// the viewer's simulation of them is its own.
#pragma once

#include "animation.h"

#include <cstddef>
#include <cstdint>
#include <string>
#include <vector>

namespace d3 {

namespace bin {
struct View;
}

const int PARTICLE_GROUP = 27;
const int TICKS_PER_SECOND = 60;

struct CurveNode {
	float time = 0;
	float min[4] = {}, max[4] = {};  // 1, 3 or 4 values used, by the curve's width
};

struct Curve {
	std::string key;      // the render view's name (system_spawn_rate, particle_color, ...)
	bool particle = false;  // time axis: the particle's age over its lifetime (else the system's time)
	int width = 1;        // values per min and max: 1, 3 (vectors) or 4 (colour)
	int32_t count = 0;    // the stored node count
	float loop_start = 0, loop_end = 1;
	int32_t distribution = 0, scalar_function = 0;
	float at_zero = 0, at_one = 1;
	std::vector<CurveNode> nodes;
};

struct ParticleTexture {
	int32_t slot = 0;      // ShaderTex: 1 diffuse, 19 alpha, ...
	int32_t texture = -1;  // group 44 handle
	bool has_block = false;  // the 144-byte animation block (d3sno 70_particles.md PA7, from the game's code)
	int32_t mode = 0;      // 1 still, 2 UV transform and scroll, 3 flipbook
	float uv_scale[2] = {};  // the matrix's diagonal (words 1, 6)
	// mode 2: U and V start offsets (words 17, 20; random 0..1 when flag bit 0 / 1), speeds per second, base
	// and random extra (words 18, 19 and 21, 22: base + r x extra), clamped to 0..1 instead of wrapped (26)
	float uv_start[2] = {}, uv_speed[2] = {}, uv_speed_random[2] = {};
	bool uv_random_start[2] = {}, uv_clamp = false;
	float rotation_start = 0, rotation_speed = 0, rotation_speed_random = 0;  // radians, per second (23-25)
	// mode 3: start frame + a random whole number 0..start_frame_random (33, 34), frames per second base and
	// random extra (31, 32), loop or play once and stop on the last frame (30); always over all its frames
	int32_t start_frame = 0, start_frame_random = 0;
	float frame_rate = 0, frame_rate_random = 0;
	bool frame_loop = false;
	bool game_clock = false;  // flag bit 2: advanced by the game clock
	bool rotate_about_centre = false;  // flag bit 3: turned and scaled about (0.5, 0.5), not the corner
	bool frame_scale = false;  // word 29: the UV scaled to one frame before moved to its corner (mode 3)
};

struct Particle {
	int32_t handle = 0;
	int32_t kind = 0;  // 0 camera cards, 1 mesh (the actor's)
	uint32_t flags = 0;
	float duration = 0, outro = 0, prepump = 0;  // seconds
	// flFoliageFrequency, DampingRatio, MaxOffsetFactor, OscWindFactor, PrevailingWindFactor, ExplosionFactor
	// (record +176 .. +196, d3sno f62_layouts; meaning by name only)
	float foliage[6] = { 0, 0, 0, 0, 0, 0 };
	int32_t shader_map = -1;  // group 36
	int32_t sort_priority = 0;
	int32_t actor = -1;       // group 1, mesh particles
	int32_t emitter_type = 0;
	uint32_t emitter_sub_object_hash = 0;
	int32_t facing = 0;
	float bounding_radius = 0;
	int32_t physics = -1;  // snoPhysics: what moves a card of kind 2, 3 or 9 (its point mass)
	int32_t events = 0;
	std::vector<EffectItem> event_items;  // its message-triggered events (record +0x2AC), weights unused
	int32_t max_systems = 0;  // that many of the file at once, 0: any number
	std::vector<ParticleTexture> textures;
	std::vector<Curve> curves;  // only those the file has
};

void read_textures(const bin::View &v, uint64_t pair_at, std::vector<ParticleTexture> &out);  // throws FormatError
bool parse_particle(const uint8_t *data, size_t size, const std::string &build, Particle &out, std::string *error);

}  // namespace d3
