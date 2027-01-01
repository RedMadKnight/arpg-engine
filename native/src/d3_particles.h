// D3Particles: the simulation of one game particle system for viewer/particle_system.gd, in C++ for speed.
// It runs the curves D3Game.particle_info gives (d3sno's render view) as d3sno's description says the game
// does (70_particles.md PA10: the draw of each curve, its time and loop, spawning, emitter shapes, motion,
// roll, the flipbook) and fills a MultiMesh buffer: per card a transform (size as its scale), a colour
// (opacity in alpha) and custom data (roll, stretch, flipbook frame, 0).
//
//   var sim := D3Particles.new()
//   sim.setup(info, {"frames": 4, "start": 0, "start_random": 3, "rate": 24.0, "rate_random": 0.0,
//           "loop": true}, 200)
//   sim.step(delta); multimesh.buffer = sim.buffer(); multimesh.visible_instance_count = sim.count()
//
// A running system's frame is one call instead: run() steps it and fills its multimesh (of as many
// instances as it needs), and skip() leaves one the camera does not see (look()) to run only every
// OUT_OF_VIEW seconds, with the time that passed.
#pragma once

#include <godot_cpp/classes/multi_mesh.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/transform3d.hpp>

#include <cstdint>
#include <random>
#include <string>
#include <vector>

namespace godot {

class D3Particles : public RefCounted {
	GDCLASS(D3Particles, RefCounted)

public:
	// flipbook: the texture's frame count ("frames") and its animation block's start, start_random, rate,
	// rate_random (frames per second) and loop (PA7); {} for a still card.
	void setup(const Dictionary &info, const Dictionary &flipbook, int max_particles);
	void step(float dt);
	// The inputs of the curves' scalar functions (d3sno ScalarFunction 0..13; the clean-room description braki2
	// _opis_effect_scalars): a curve's value x (at zero + (at one - at zero) x input), the input not limited.
	// The message scalar is what the event that made the system says (1 when it says none).
	void set_message_scalar(float value);
	// The others by their number, NAN for one without its actor (no effect then).
	void set_inputs(const PackedFloat32Array &values);
	// Whether its particles' births and deaths are kept for take_events(): each [0 born, 1 died; its number; its
	// place; the way it goes; the units it moves a tick (1/60 s)], 9 floats, in the system's space.
	void track(bool on) { tracked_ = on; }
	PackedFloat32Array take_events();
	// Where the particle of that number is, x along its way (the system's space); null once it is dead.
	Variant place_of(int64_t number) const;
	// Whether its cards turn by themselves and are drawn with their own axes, not the camera's.
	bool spins() const { return spins_; }
	bool wants_inputs() const { return wants_inputs_; }  // a curve goes by an actor, the hero or the weather
	// Emits from these triangles (three points each, in the system's space): the owner's mesh, for the
	// emitter types d3sno finds naming a part of it (6, 7, 11). Picked by area.
	void set_emitter_triangles(const PackedVector3Array &points);
	// The cards' basis from the particle's motion (d3sno 70_particles.md PA10.7): 1 its z along the way
	// it moves (side or poster of arrow, spiky ball); 2 a frisbee's: its y along that way, its x the level
	// side across it, its z their cross (flat along its flight); 0 the system's axes.
	void set_arrow(int mode) { arrow_ = mode; }
	// Where the system stands now (its node's global transform). Its particles live in the world (the
	// system's earlier frames carried over: d3sno 70_particles.md, the clean-room description's point 1),
	// unless the file's flag bit 8 sticks them to it (bit 29: its moves only, not its turns); the new ones
	// of a frame are born along its way since the last; its speed feeds spawning and shortens lives.
	void set_frame(const Transform3D &xf);
	void stop();
	bool finished() const;
	void prepump();  // runs the file's prepump time, once (after the emitter is set)
	PackedFloat32Array buffer();
	int count() const { return int(parts_.size()); }
	// What the camera sees: its frustum's planes in world space (pointing out), for every system; none: all.
	static void look(const Array &planes);
	// The game world's axes in the engine's space (its up is z). An emitter's shape, the cylinder's axis, the
	// world motion curves and "up" are along these, however the system is turned (a bone's axes, its owner's
	// facing). Identity until set.
	static void set_world(const Basis &axes) { world_ = axes; }
	// The weather's wind, units a second in the engine's space: it carries the point masses its physics files let it.
	static void set_wind(const Vector3 &wind) { wind_ = wind; }
	// Whether this frame may pass the system by: out of the camera's view where it last ran, and not yet
	// OUT_OF_VIEW seconds since. The time is kept for its next run.
	bool skip(float dt);
	// A frame of a system in the world: at `xf`, stepped by `dt` and what skip() kept, its cards put in
	// `mesh`. `tall`: how many times taller than wide a card is drawn at most. False once it is finished.
	bool run(float dt, const Transform3D &xf, const Ref<MultiMesh> &mesh, float tall);
	// How far from its origin its cards reach, in its own space, after run().
	float extent() const { return extent_; }

protected:
	static void _bind_methods();

private:
	struct Node {
		float t = 0;
		float lo[4] = {}, hi[4] = {};
	};
	struct Curve {
		int width = 0;  // 0: not in the file
		int distribution = 0;  // DistributionFunction: how r is drawn (PA10.1)
		float loop_start = 0, loop_end = 1, gain = 1;  // gain: its scalar function's factor now
		int function = 0;
		float at_zero = 1, at_one = 1;
		std::vector<Node> nodes;
		float time(float x) const;  // the curve's time for x = age / its axis's duration (loop, PA10.1)
		void sample(float x, const float *r, float *out) const;  // r: one draw per component
		void sample_at(float u, const float *r, float *out) const;  // at the curve's own time u, no loop
		float scalar(float x, const float *r, float fallback) const;
	};
	enum Key {
		EMITTER_RADIUS, EMITTER_HEIGHT, EMITTER_BOX, SYSTEM_SCALE, SYSTEM_COUNT, SYSTEM_ALPHA, PARTICLE_DURATION,
		INITIAL_SCALE, SPAWN_RATE, COLOR, ALPHA, SCALE, STRETCH, ANGLE, ANGULAR_VELOCITY, CYL_RADIAL_VEL,
		CYL_ANGLE_VEL, CART_POS, CART_VEL, CART_ACC, REL_POS, REL_VEL, INIT_SOURCE_VEL, INIT_WORLD_VEL,
		SPHERE_RADIAL_VEL, CYL_AXIS, CYL_RADIAL_POS, SPHERE_RADIAL_POS, REL_ACC, ATTRACTOR_VEL, ATTRACTOR_POS,
		SPEED_SPAWN, SPEED_LIFE, ALPHA_AUX, SPREAD, ORIENT_AXIS, ORIENT_VEL, ORIENT_POS,
		KEY_COUNT
	};
	struct Part {
		float pos[3] = {}, vel[3] = {};
		float age = 0, life = 1, start = 1, roll = 0;
		float dir[3] = { 1, 0, 0 };  // the way it last moved (the system's x until it has)
		float across[3] = { 1, 0, 0 };  // its way out from the cylinder axis, drawn at spawn
		float r[KEY_COUNT][3] = {};  // each curve's own draw (three for a vector)
		float last[KEY_COUNT][3] = {};  // position curves' last value: their change moves it
		float frame = 0, frame_rate = 0;  // flipbook position and speed (frames per second)
		uint32_t number = 0;
		float went = 0;  // units it moved a tick in its last step
		float own[3][3] = {};  // a spinning card's own axes x, y, z in the system's space (spins_)
		float about[3] = { 0, 0, 1 };  // what it spins about when its file names no axis
		float seed = 0;  // its own draw for the texture's scroll and turn (the shader's)
	};
	static const char *const KEY_NAMES[KEY_COUNT];

	PackedFloat32Array cards(int room);
	float widest(float tall) const;

	float rand01() { return std::uniform_real_distribution<float>(0.0f, 1.0f)(rng_); }
	void draw(float (*r)[3]);
	static bool of_system(int key);
	void gains();
	void gains_of(const Part &p) const;
	float system_x() const { return duration_ > 0 ? float(time_ / duration_) : 0.0f; }
	void spawn(float sx, int k, int n);
	void delta(Part &p, int key, float a, float *out);

	mutable Curve curves_[KEY_COUNT];  // (their gain by the particle at hand: gains_of)
	std::vector<int> placed_;  // the particles' curves that go by where the particle is (functions 3, 6)
	float inputs_[14];
	bool wants_inputs_ = false;
	float up_[3] = { 0, 0, 1 };
	float widest_radius_ = 0, tallest_ = 0;  // the emitter's largest radius and height now
	std::vector<float> tris_;  // 9 floats a triangle
	std::vector<float> area_sum_;  // running area, for picking by area
	std::vector<Part> parts_;
	bool tracked_ = false;
	uint32_t born_ = 0;
	std::vector<float> told_;  // take_events()
	void tell(int what, const Part &p);
	std::mt19937 rng_{ 12345 };
	float sr_[KEY_COUNT][3] = {};  // the system's draws
	double time_ = 0;
	float duration_ = 1, carry_ = 0, carry_angle_ = 0, last_dt_ = 0;  // carry_angle_: shape 9's start angle this frame
	bool infinite_ = true, attract_world_ = false, launch_spin_ = false;
	bool no_roll_ = false;
	bool frozen_ = false;
	int kind_ = 0;
	bool stopped_ = false;  // told to stop: the system curves play their outro (PA10.1)
	float outro_ = 0, outro_time_ = 0;
	float outro_share() const { return outro_ > 0 ? std::min(outro_time_ / outro_, 1.0f) : 1.0f; }
	float sys(int key, float sx, float fallback) const;
	float tail(int key, float fallback) const;  // a system curve's value at its end (the outro's spawn rate)
	float part_x(const Part &p) const;  // a particle's curve time: age / life, 0 for a life of a tick or less
	void pc(int key, const Part &p, float a, float *out) const;  // a particle curve, blended into its outro
	bool has_frame_ = false, finite_done_ = false;
	Transform3D frame_, last_frame_;
	float speed_ = 0;  // the system's speed this frame (game units a second)
	float from_[3] = {};  // last frame's origin in this frame's system space (new particles along the way)
	uint32_t flags_ = 0;
	float bound_radius_ = 0;  // a system curve, blended into its outro once stopped  // eType 4, 5 and 7: not stepped once spawned, static decoration (PA10.6)  // eType 6 and 8 cards never roll (d3sno 70_particles.md PA10.3, PA10.6)
	int arrow_ = 0;
	int max_ = 200, emitter_ = 1, walk_ = 0;
	int frames_ = 1, start_frame_ = 0, start_random_ = 0;
	float frame_rate_ = 0, frame_rate_random_ = 0;
	bool frame_loop_ = false;
	float prepump_ = 0;
	bool prepump_waits_ = false;  // to be run once its frame is known: its first particles take the world's axes too
	static std::vector<Plane> view_;
	static Basis world_;
	static Vector3 eye_;  // the way to the camera (look)
	bool spins_ = false;  // its cards turn by themselves (the orientation curves)
	static Vector3 wind_;
	// Kinds 2, 3 and 9 with a physics file are point masses: that file's forces move them, not the motion curves.
	void step_body(Part &p, float dt);
	void wrap(Part &p) const;  // a rain drop (kind 9) that leaves its box comes in on its other side
	bool body_ = false;
	uint32_t body_flags_ = 0;
	float body_drag_ = 0, body_buoyancy_ = 0, body_accel_max_ = 0, body_speed_max_ = 0, body_random_min_ = 0, body_random_delta_ = 0;
	Basis to_system_;  // a direction in the world's axes -> the system's space, this frame
	void turned(float *v) const;  // that, on three floats
	float kept_ = 0;  // seconds passed by (skip)
	float extent_ = 0;
	bool ran_ = false;
	Vector3 seen_at_;  // where it last ran, and how far it reached there (world space)
	float seen_reach_ = 0;
};

}  // namespace godot
