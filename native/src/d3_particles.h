// D3Particles: the simulation of one game particle system for viewer/particle_system.gd, in C++ for speed.
// It runs the curves D3Game.particle_info gives (d3sno's render view) as the viewer's own reading of
// d3sno's description (70_particles.md) and fills a MultiMesh buffer: per card a transform (size as its
// scale), a colour (opacity in alpha) and custom data (roll, stretch, flipbook frame, 0).
//
//   var sim := D3Particles.new()
//   sim.setup(info, frame_count, first_frame, last_frame, frame_rate, 200)
//   sim.step(delta); multimesh.buffer = sim.buffer(); multimesh.visible_instance_count = sim.count()
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>

#include <random>
#include <string>
#include <vector>

namespace godot {

class D3Particles : public RefCounted {
	GDCLASS(D3Particles, RefCounted)

public:
	void setup(const Dictionary &info, int frame_count, int first_frame, int last_frame, float frame_rate, int max_particles);
	void step(float dt);
	// Emits from these triangles (three points each, in the system's space): the owner's mesh, for the
	// emitter types d3sno finds naming a part of it (6, 7, 11). Picked by area.
	void set_emitter_triangles(const PackedVector3Array &points);
	// Cards along the particle's motion (ParticleFacing side or poster of arrow): each card's basis gets
	// its z axis along the way it moves (else the system's axes).
	void set_arrow(bool on) { arrow_ = on; }
	void prepump();  // runs the file's prepump time, once (after the emitter is set)
	PackedFloat32Array buffer();
	int count() const { return int(parts_.size()); }

protected:
	static void _bind_methods();

private:
	struct Node {
		float t = 0;
		float lo[4] = {}, hi[4] = {};
	};
	struct Curve {
		int width = 0;  // 0: not in the file
		std::vector<Node> nodes;
		void sample(float u, float r, float *out) const;
		float scalar(float u, float r, float fallback) const;
	};
	struct Part {
		float pos[3] = {}, vel[3] = {};
		float age = 0, life = 1, r = 0, start = 1, roll = 0;
		float dir[3] = { 0, 0, 1 };  // the way it last moved
	};
	enum Key {
		EMITTER_RADIUS, EMITTER_HEIGHT, EMITTER_BOX, SYSTEM_SCALE, SYSTEM_COUNT, SYSTEM_ALPHA, PARTICLE_DURATION,
		INITIAL_SCALE, SPAWN_RATE, COLOR, ALPHA, SCALE, STRETCH, ANGLE, ANGULAR_VELOCITY, CYL_RADIAL_VEL,
		CYL_ANGLE_VEL, CART_POS, CART_VEL, CART_ACC, REL_POS, REL_VEL, INIT_SOURCE_VEL, INIT_WORLD_VEL,
		SPHERE_RADIAL_VEL, KEY_COUNT
	};
	static const char *const KEY_NAMES[KEY_COUNT];

	float rand01() { return std::uniform_real_distribution<float>(0.0f, 1.0f)(rng_); }
	float system_u() const;
	void spawn(float u);

	Curve curves_[KEY_COUNT];
	std::vector<float> tris_;  // 9 floats a triangle
	std::vector<float> area_sum_;  // running area, for picking by area
	std::vector<Part> parts_;
	std::mt19937 rng_{ 12345 };
	float duration_ = 1, time_ = 0, carry_ = 0, run_r_ = 0.5f;
	bool infinite_ = true, burst_done_ = false, arrow_ = false;
	int max_ = 200, frames_ = 1, first_ = 0, last_ = 0;
	float frame_rate_ = 0, prepump_ = 0;
};

}  // namespace godot
