#include "d3_particles.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/color.hpp>
#include <godot_cpp/variant/vector2.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <algorithm>
#include <cmath>

namespace godot {

namespace {

const float TAU = 6.2831853f;
const uint32_t ATTRACTOR_VEL_WORLD_SPACE = 1u << 30;  // d3sno PA10.3
const uint32_t RANDOM_LAUNCH_SPIN = 1u << 12;
// the definition's flags (+0x10), the clean-room description's points 1, 3, 4
const uint32_t STICK_TO_SYSTEM = 1u << 8;
const uint32_t DIE_AT_FLIPBOOK_END = 1u << 9;
const uint32_t DIE_AT_LIFE_END = 1u << 10;
const uint32_t DIE_OUTSIDE_RADIUS = 1u << 26;
const uint32_t NO_SPEED_SPAWN_FAST = 1u << 28;
const uint32_t IGNORE_SYSTEM_TURN = 1u << 29;
const float FAST = 300.0f;      // game units a second: bit 28's limit
const float TELEPORT = 60.0f;   // game units in one step: a jump (a skipped wait, a teleport), not a way (ours)
const float TICK = 1.0f / 60;

// d3sno PA10.1: the distribution turns a uniform u into r (clamped to 0..1).
float distribute(float u, int distribution) {
	const float v = u - 0.5f;
	float r = u;
	switch (distribution) {
		case 1: r = u * u; break;
		case 2: r = 0.5f + (v < 0 ? -2.0f : 2.0f) * v * v; break;
		case 3: r = 1.0f - u * u; break;
		case 4: r = v < 0 ? 2.0f * v * v : 1.0f - 2.0f * v * v; break;
		case 5: r = 1.0f - std::sqrt(u); break;
		case 6: {
			const float s = 0.5f * std::sqrt(2.0f * std::fabs(v));
			r = v < 0 ? s : 1.0f - s;
			break;
		}
		case 7: r = std::sqrt(u); break;
		case 8: {
			const float s = 0.5f * std::sqrt(2.0f * std::fabs(v));
			r = v < 0 ? 0.5f - s : 0.5f + s;
			break;
		}
		default: break;
	}
	return std::clamp(r, 0.0f, 1.0f);
}

void rotate_about(float *p, const float *axis, float angle) {  // Rodrigues, axis a unit vector
	const float c = std::cos(angle), s = std::sin(angle);
	const float d = axis[0] * p[0] + axis[1] * p[1] + axis[2] * p[2];
	const float x[3] = { axis[1] * p[2] - axis[2] * p[1], axis[2] * p[0] - axis[0] * p[2], axis[0] * p[1] - axis[1] * p[0] };
	for (int k = 0; k < 3; k++) {
		p[k] = p[k] * c + x[k] * s + axis[k] * d * (1 - c);
	}
}

}  // namespace

// d3sno's ScalarFunction
static constexpr int MESSAGE_SCALAR = 1, WEATHER = 2, RADIAL_SHARE = 3, HEIGHT_SHARE = 6, NEAR_DEATH = 7, RANDOM = 10,
		BONE_X = 11;

static bool needs_actor(int function) {
	return function == 4 || function == 5 || function == 8 || function == 9 || function >= BONE_X;
}

const char *const D3Particles::KEY_NAMES[KEY_COUNT] = {
	"emitter_radius", "emitter_height", "emitter_box_extents", "system_scale", "system_count", "system_alpha",
	"particle_duration", "initial_scale", "system_spawn_rate", "particle_color", "particle_alpha", "particle_scale",
	"particle_stretch", "angular_position", "angular_velocity", "motion_cylinder_radial_vel",
	"motion_cylinder_angle_vel", "motion_cartesian_pos", "motion_cartesian_vel", "motion_cartesian_acc",
	"motion_relative_cartesian_pos", "motion_relative_cartesian_vel", "ext_initial_source_relative_velocity",
	"ext_initial_world_relative_velocity", "ext_motion_sphere_radial_vel", "motion_cylinder_axis",
	"ext_motion_cylinder_radial_pos", "ext_motion_sphere_radial_pos", "ext_motion_relative_cartesian_acc",
	"ext_motion_attractor_vel", "ext_motion_attractor_pos", "ext_system_speed_spawn_rate",
	"system_speed_duration_factor", "ext_particle_alpha_aux", "initial_source_relative_spread",
	"orientation_axis", "ext_orientation_velocity", "ext_orientation_position",
};

// The curves read of the system itself or at a particle's birth, by its own actor's inputs.
bool D3Particles::of_system(int key) {
	switch (key) {
		case EMITTER_RADIUS: case EMITTER_HEIGHT: case SYSTEM_SCALE: case SYSTEM_COUNT: case SYSTEM_ALPHA:
		case PARTICLE_DURATION: case INITIAL_SCALE: case SPAWN_RATE: case SPEED_SPAWN: case SPEED_LIFE: case SPREAD:
		case INIT_SOURCE_VEL: case INIT_WORLD_VEL:
			return true;
		default:
			return false;
	}
}

// d3sno PA10.1: t = x until the loop's end, then it wraps inside [loop start, loop end].
float D3Particles::Curve::time(float x) const {
	if (x <= loop_end) {
		return std::max(x, 0.0f);
	}
	if (loop_end > loop_start) {
		return loop_start + std::fmod(x - loop_start, loop_end - loop_start);
	}
	return loop_end;
}

// Each node's min and max lerped separately between nodes (held past the last), then min + r x (max - min).
// Of nodes at one and the same time the last counts from that time on (the trap's rune: red, then its true grey,
// both at 0; our reading: 600 curves begin so, the first a leftover).
void D3Particles::Curve::sample(float x, const float *r, float *out) const {
	sample_at(time(x), r, out);
}

void D3Particles::Curve::sample_at(float u, const float *r, float *out) const {
	const Node *a = &nodes[0], *b = &nodes[0];
	float k = 0;
	if (u >= nodes[0].t) {
		for (size_t i = 1; i < nodes.size(); i++) {
			a = &nodes[i - 1];
			b = &nodes[i];
			if (u < b->t || i + 1 == nodes.size()) {
				float span = b->t - a->t;
				k = span > 0 ? std::clamp((u - a->t) / span, 0.0f, 1.0f) : 1.0f;
				break;
			}
		}
	}
	for (int i = 0; i < width; i++) {
		float lo = a->lo[i] + (b->lo[i] - a->lo[i]) * k;
		float hi = a->hi[i] + (b->hi[i] - a->hi[i]) * k;
		// a vector draws one r per component; a colour (not said) one for all four
		out[i] = (lo + (hi - lo) * r[width == 3 ? i : 0]) * gain;
	}
}

float D3Particles::Curve::scalar(float x, const float *r, float fallback) const {
	if (width == 0 || nodes.empty()) {
		return fallback;
	}
	float v;
	sample(x, r, &v);
	return v;
}

void D3Particles::setup(const Dictionary &info, const Dictionary &flipbook, int max_particles) {
	Dictionary curves = info.get("curves", Dictionary());
	for (int k = 0; k < KEY_COUNT; k++) {
		curves_[k] = Curve();
		Variant c = curves.get(KEY_NAMES[k], Variant());
		if (c.get_type() != Variant::DICTIONARY) {
			continue;
		}
		Dictionary cd = c;
		Vector2 loop = cd.get("loop", Vector2(0, 1));
		curves_[k].loop_start = loop.x;
		curves_[k].loop_end = loop.y;
		curves_[k].distribution = int(cd.get("distribution", 0));
		if (int(cd.get("scalar_function", 0)) != 0) {
			curves_[k].function = int(cd.get("scalar_function", 0));
			curves_[k].at_zero = float(cd.get("at_zero", 1.0));
			curves_[k].at_one = float(cd.get("at_one", 1.0));
		}
		Array nodes = cd.get("nodes", Array());
		for (int i = 0; i < nodes.size(); i++) {
			Array n = nodes[i];
			Node node;
			node.t = float(n[0]);
			for (int side = 0; side < 2; side++) {
				const Variant &v = n[1 + side];
				float *dst = side == 0 ? node.lo : node.hi;
				if (v.get_type() == Variant::COLOR) {
					Color col = v;
					dst[0] = col.r; dst[1] = col.g; dst[2] = col.b; dst[3] = col.a;
					curves_[k].width = 4;
				} else if (v.get_type() == Variant::VECTOR3) {
					Vector3 vec = v;
					dst[0] = vec.x; dst[1] = vec.y; dst[2] = vec.z;
					curves_[k].width = 3;
				} else {
					dst[0] = float(v);
					curves_[k].width = 1;
				}
			}
			curves_[k].nodes.push_back(node);
		}
		if (curves_[k].nodes.empty()) {
			curves_[k].width = 0;
		}
	}
	duration_ = std::max(float(info.get("duration", 1.0)), 1.0f / 60);
	infinite_ = bool(info.get("infinite", true));
	const uint32_t flags = uint32_t(int64_t(info.get("flags", 0)));
	attract_world_ = flags & ATTRACTOR_VEL_WORLD_SPACE;
	flags_ = flags;
	bound_radius_ = float(info.get("bounding_radius", 0.0));
	has_frame_ = false;
	prepump_waits_ = false;
	to_system_ = Basis();
	finite_done_ = false;
	speed_ = 0;
	from_[0] = from_[1] = from_[2] = 0;
	launch_spin_ = flags & RANDOM_LAUNCH_SPIN;
	{
		const int kind = int(info.get("kind", 0));
		kind_ = kind;
		const Dictionary file = info.get("physics", Dictionary());
		body_ = (kind == 2 || kind == 3 || kind == 9) && !file.is_empty();
		body_flags_ = uint32_t(int64_t(file.get("flags", 0)));
		body_drag_ = std::max(float(file.get("drag", 0.0)), 0.0f);
		body_buoyancy_ = float(file.get("air_buoyancy", 0.0));
		body_accel_max_ = float(file.get("acceleration_max", 0.0));
		body_speed_max_ = float(file.get("speed_max", 0.0));
		body_random_min_ = float(file.get("random_accel_min", 0.0));
		body_random_delta_ = float(file.get("random_accel_delta", 0.0));
		no_roll_ = kind == 6 || kind == 8;
		frozen_ = kind == 4 || kind == 5 || kind == 7;
	}
	{
		// A plain card with a spin above 0 anywhere turns by itself; the facings that set it anew each frame hide
		// that: seen with BILLBOARD (0), UP (1) and FULL_SCREEN (8) (_opis_particle_cards 5)
		const int facing = int(info.get("facing", 7));
		spins_ = false;
		for (int key : { ORIENT_VEL, ORIENT_POS }) {
			for (const Node &n : curves_[key].nodes) {
				spins_ = spins_ || std::max(n.lo[0], n.hi[0]) > 1e-6f;
			}
		}
		spins_ = spins_ && kind_ == 0 && (facing == 0 || facing == 1 || facing == 8);
	}
	emitter_ = int(info.get("emitter_type", 1));
	frames_ = std::max(int(flipbook.get("frames", 1)), 1);
	start_frame_ = std::clamp(int(flipbook.get("start", 0)), 0, frames_ - 1);
	start_random_ = std::max(int(flipbook.get("start_random", 0)), 0);
	frame_rate_ = float(flipbook.get("rate", 0.0));
	frame_rate_random_ = float(flipbook.get("rate_random", 0.0));
	frame_loop_ = bool(flipbook.get("loop", false));
	max_ = std::max(max_particles, 1);
	rng_.seed(uint32_t(int64_t(info.get("handle", 0))) * 2654435761u + uint32_t(std::rand()));
	placed_.clear();
	wants_inputs_ = false;
	for (int i = 0; i < 14; i++) {
		inputs_[i] = i == MESSAGE_SCALAR ? 1.0f : NAN;
	}
	for (int k = 0; k < KEY_COUNT; k++) {
		const int f = curves_[k].width ? curves_[k].function : 0;
		if ((f == RADIAL_SHARE || f == HEIGHT_SHARE) && !of_system(k)) {
			placed_.push_back(k);
		}
		wants_inputs_ = wants_inputs_ || f == WEATHER || f == NEAR_DEATH || (needs_actor(f) && of_system(k));
	}
	gains();
	draw(sr_);
	parts_.clear();
	told_.clear();
	tracked_ = false;
	born_ = 0;
	time_ = 0;
	carry_ = 0;
	walk_ = 0;
	prepump_ = float(info.get("prepump", 0.0));
	outro_ = std::max(float(info.get("outro", 0.0)), 0.0f);
	stopped_ = false;
	outro_time_ = 0;
}

void D3Particles::set_message_scalar(float value) {
	inputs_[MESSAGE_SCALAR] = value;
	gains();
}

void D3Particles::set_inputs(const PackedFloat32Array &values) {
	for (int64_t i = 0; i < values.size() && i < 14; i++) {
		if (i != MESSAGE_SCALAR) {
			inputs_[i] = values[i];
		}
	}
	gains();
}

// Each curve's factor now. The actor's inputs reach only the system's own curves; those that go by the place of a
// particle are set for each (gains_of), for the system's own that input is 0.
void D3Particles::gains() {
	for (int k = 0; k < KEY_COUNT; k++) {
		Curve &c = curves_[k];
		if (c.function <= 0 || c.function > 13) {
			c.gain = 1;
			continue;
		}
		float in = c.function == RANDOM ? rand01() : inputs_[c.function];
		if (c.function == RADIAL_SHARE || c.function == HEIGHT_SHARE || c.function == BONE_X) {
			in = 0;
		} else if (needs_actor(c.function) && !of_system(k)) {
			in = NAN;
		}
		c.gain = std::isnan(in) ? 1.0f : c.at_zero + (c.at_one - c.at_zero) * in;
	}
}

void D3Particles::gains_of(const Part &p) const {
	for (int k : placed_) {
		Curve &c = curves_[k];
		float in = 0;
		if (c.function == RADIAL_SHARE && widest_radius_ > 0) {
			in = std::sqrt(p.pos[0] * p.pos[0] + p.pos[1] * p.pos[1] + p.pos[2] * p.pos[2]) / widest_radius_;
		} else if (c.function == HEIGHT_SHARE && tallest_ > 0) {
			in = (p.pos[0] * up_[0] + p.pos[1] * up_[1] + p.pos[2] * up_[2]) / tallest_;
		}
		c.gain = c.at_zero + (c.at_one - c.at_zero) * in;
	}
}

// One draw per curve and component, each turned by the curve's distribution (PA10.1).
void D3Particles::draw(float (*r)[3]) {
	for (int k = 0; k < KEY_COUNT; k++) {
		for (int i = 0; i < 3; i++) {
			r[k][i] = distribute(rand01(), curves_[k].distribution);
		}
	}
}

// At least a tick, at most the system's duration less a tick (when finite) and 1000 s, in ticks.
void D3Particles::prepump() {
	if (!has_frame_ && !(kind_ >= 4 && kind_ <= 8)) {  // (those are filled at once and stand still)
		prepump_waits_ = true;
		return;
	}
	prepump_waits_ = false;
	float most = std::min(prepump_, 1000.0f);
	most = std::min(most, duration_ - TICK);
	most = std::max(most, TICK);
	for (float t = 0; t < most; t += TICK) {
		step(TICK);
	}
	prepump_ = 0;
	told_.clear();  // (those come and gone before it was seen are not heard; the ones there are born now)
	if (tracked_) {
		for (const Part &p : parts_) {
			tell(0, p);
		}
	}
}

void D3Particles::set_frame(const Transform3D &xf) {
	frame_ = xf;
	if (!has_frame_) {
		last_frame_ = xf;
		has_frame_ = true;
	}
	if (std::fabs(xf.basis.determinant()) > 1e-12f) {
		to_system_ = xf.basis.orthonormalized().inverse() * world_;
	}
}

void D3Particles::turned(float *v) const {
	const Vector3 w = to_system_.xform(Vector3(v[0], v[1], v[2]));
	v[0] = w.x; v[1] = w.y; v[2] = w.z;
}

float D3Particles::part_x(const Part &p) const {
	return p.life > TICK + 1e-6f ? p.age / p.life : 0.0f;
}

void D3Particles::pc(int key, const Part &p, float a, float *out) const {
	const Curve &c = curves_[key];
	c.sample(a, p.r[key], out);
	if (!stopped_ || (flags_ & DIE_AT_LIFE_END)) {
		return;
	}
	const float f = outro_share();
	float b[4];
	c.sample_at(c.loop_end + f * (1.0f - c.loop_end), p.r[key], b);
	for (int i = 0; i < c.width; i++) {
		out[i] += (b[i] - out[i]) * f;
	}
}

float D3Particles::tail(int key, float fallback) const {
	const Curve &c = curves_[key];
	if (c.width == 0 || c.nodes.empty()) {
		return fallback;
	}
	float b;
	c.sample_at(c.loop_end + outro_share() * (1.0f - c.loop_end), sr_[key], &b);
	return b;
}

void D3Particles::set_emitter_triangles(const PackedVector3Array &points) {
	tris_.clear();
	area_sum_.clear();
	float sum = 0;
	for (int64_t i = 0; i + 2 < points.size(); i += 3) {
		Vector3 a = points[i], b = points[i + 1], c = points[i + 2];
		float area = (b - a).cross(c - a).length() * 0.5f;
		if (area <= 0) {
			continue;
		}
		for (const Vector3 &v : { a, b, c }) {
			tris_.push_back(v.x); tris_.push_back(v.y); tris_.push_back(v.z);
		}
		sum += area;
		area_sum_.push_back(sum);
	}
}

// A new particle at system time sx; the k-th of n spawned this frame (shape 9 spreads them at even angles).
void D3Particles::spawn(float sx, int k, int n) {
	if (int(parts_.size()) >= max_) {
		return;
	}
	Part p;
	draw(p.r);
	// lifetime (1 tick when absent), at least one tick (PA10.4)
	p.life = std::max(sys(PARTICLE_DURATION, sx, TICK), TICK);
	if (curves_[SPEED_LIFE].width && speed_ > 0) {  // its value as it is (the reader's x60 taken off)
		const float k = sys(SPEED_LIFE, sx, 0.0f) / 60.0f;
		p.life = std::clamp(p.life * (1.0f - speed_ * k * last_dt_), TICK, p.life);
	}
	p.seed = rand01();
	// the emitter's shape (PA10.5): radius and height are ranges (their min and max), the box two corners
	const float zero[3] = { 0, 0, 0 }, one[3] = { 1, 1, 1 };
	float r_lo = curves_[EMITTER_RADIUS].scalar(sx, zero, 0.0f);
	float r_hi = curves_[EMITTER_RADIUS].scalar(sx, one, 0.0f);
	int shape = emitter_;
	if ((shape == 6 || shape == 7 || shape == 11) && area_sum_.empty()) {
		// the owner's mesh, but none given (an effect standing on its own): its radius range as a ring and
		// its box, as if shape 5 and 8 (ours)
		shape = curves_[EMITTER_BOX].width == 3 && !curves_[EMITTER_RADIUS].width ? 8 : 5;
	}
	switch (shape) {
		case 4:
		case 10: {  // sphere (10: its upper half), spread evenly over the area
			float z = rand01() * 2 - 1, angle = rand01() * TAU;
			if (shape == 10) z = std::fabs(z);
			const float ring = std::sqrt(std::max(1 - z * z, 0.0f));
			const float f = r_hi != 0 ? r_lo / r_hi : 0.0f;
			const float d = r_hi * std::sqrt(f * f + rand01() * (1 - f * f));
			p.pos[0] = std::cos(angle) * ring * d;
			p.pos[1] = std::sin(angle) * ring * d;
			p.pos[2] = z * d;
			break;
		}
		case 5:
		case 9: {  // a level circle at a distance in the radius range, a height in the height range
			float angle = rand01() * TAU;
			if (shape == 9 && n > 0) {
				if (k == 0) carry_angle_ = angle;
				angle = carry_angle_ + TAU * float(k) / float(n);
			}
			const float d = r_lo + (r_hi - r_lo) * rand01();
			p.pos[0] = std::cos(angle) * d;
			p.pos[1] = std::sin(angle) * d;
			const float h_lo = curves_[EMITTER_HEIGHT].scalar(sx, zero, 0.0f);
			const float h_hi = curves_[EMITTER_HEIGHT].scalar(sx, one, 0.0f);
			p.pos[2] = h_lo + (h_hi - h_lo) * rand01();
			break;
		}
		case 8: {  // box between two corners
			if (curves_[EMITTER_BOX].width == 3) {
				float lo[3], hi[3];
				curves_[EMITTER_BOX].sample(sx, zero, lo);
				curves_[EMITTER_BOX].sample(sx, one, hi);
				for (int i = 0; i < 3; i++) p.pos[i] = lo[i] + (hi[i] - lo[i]) * rand01();
			}
			break;
		}
		case 6:
		case 7:
		case 11: {  // the owner's mesh: a random point (11: its points in order)
			if (area_sum_.empty()) break;
			if (shape == 11) {
				const size_t points = tris_.size() / 3;
				const float *v = &tris_[(size_t(walk_++) % points) * 3];
				for (int i = 0; i < 3; i++) p.pos[i] = v[i];
				break;
			}
			float pick = rand01() * area_sum_.back();
			size_t t = std::min(size_t(std::lower_bound(area_sum_.begin(), area_sum_.end(), pick) - area_sum_.begin()),
					area_sum_.size() - 1);
			float s = rand01(), q = rand01();
			if (s + q > 1) { s = 1 - s; q = 1 - q; }
			const float *v = &tris_[t * 9];
			for (int i = 0; i < 3; i++) p.pos[i] = v[i] + (v[3 + i] - v[i]) * s + (v[6 + i] - v[i]) * q;
			break;
		}
		default: break;  // 1: a point
	}
	if (shape != 6 && shape != 7 && shape != 11) {
		turned(p.pos);  // the shape is in the world's axes (PA10.5)
	}
	{  // born along the system's way this frame: at a random share of it from the last frame's origin
		const float back = 1.0f - rand01();
		for (int i = 0; i < 3; i++) p.pos[i] += from_[i] * back;
	}
	// position curves: their value at birth places it, their change afterwards moves it
	for (int key : { CART_POS, REL_POS }) {
		if (curves_[key].width == 3 && !body_) {
			curves_[key].sample(0, p.r[key], p.last[key]);
			float at[3] = { p.last[key][0], p.last[key][1], p.last[key][2] };
			if (key == CART_POS) turned(at);
			for (int i = 0; i < 3; i++) p.pos[i] += at[i];
		}
	}
	wrap(p);
	gains_of(p);
	for (int key : { ATTRACTOR_POS, ANGLE }) {  // (the radial ones: below)
		p.last[key][0] = curves_[key].scalar(0, p.r[key], 0.0f);
	}
	for (int key : { INIT_SOURCE_VEL, INIT_WORLD_VEL }) {  // what a physics card is launched with; plain ones ignore it
		if ((kind_ == 2 || kind_ == 3) && curves_[key].width == 3) {
			float v[3];
			curves_[key].sample(sx, p.r[key], v);
			const float len = std::sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2]);
			if (key == INIT_WORLD_VEL) {
				turned(v);
			} else if (curves_[SPREAD].width && len > 1e-5f) {  // tilted by just that angle, any way round (_opis_particle_cards 3)
				const float tilt = sys(SPREAD, sx, 0.0f);
				float way[3] = { v[0] / len, v[1] / len, v[2] / len };
				const float ref[3] = { std::fabs(way[0]) > 0.9f ? 0.0f : 1.0f, std::fabs(way[0]) > 0.9f ? 1.0f : 0.0f, 0.0f };
				float side[3] = { way[1] * ref[2] - way[2] * ref[1], way[2] * ref[0] - way[0] * ref[2], way[0] * ref[1] - way[1] * ref[0] };
				const float sl = std::sqrt(side[0] * side[0] + side[1] * side[1] + side[2] * side[2]);
				for (float &c : side) c /= sl;
				rotate_about(side, way, rand01() * TAU);
				for (int i = 0; i < 3; i++) v[i] = (way[i] * std::cos(tilt) + side[i] * std::sin(tilt)) * len;
			}
			for (int i = 0; i < 3; i++) p.vel[i] += v[i];
		}
	}
	{  // a way out across the cylinder axis
		float axis[3] = { 0, 0, 1 };
		if (curves_[CYL_AXIS].width == 3) {
			curves_[CYL_AXIS].sample(0, p.r[CYL_AXIS], axis);
		}
		turned(axis);
		float len = std::sqrt(axis[0] * axis[0] + axis[1] * axis[1] + axis[2] * axis[2]);
		if (len < 1e-6f) { axis[0] = axis[1] = 0; axis[2] = len = 1; }
		for (float &c : axis) c /= len;
		float ref[3] = { 1, 0, 0 };
		if (std::fabs(axis[0]) > 0.9f) { ref[0] = 0; ref[1] = 1; }
		float x[3] = { axis[1] * ref[2] - axis[2] * ref[1], axis[2] * ref[0] - axis[0] * ref[2], axis[0] * ref[1] - axis[1] * ref[0] };
		float xl = std::sqrt(x[0] * x[0] + x[1] * x[1] + x[2] * x[2]);
		for (int i = 0; i < 3; i++) p.across[i] = x[i] / xl;
		rotate_about(p.across, axis, rand01() * TAU);
		if (!body_ && curves_[SPHERE_RADIAL_POS].width) {  // the radial curves' first values: a jump outwards before it is seen
			const float d = p.last[SPHERE_RADIAL_POS][0] = curves_[SPHERE_RADIAL_POS].scalar(0, p.r[SPHERE_RADIAL_POS], 0.0f);
			const float far = std::sqrt(p.pos[0] * p.pos[0] + p.pos[1] * p.pos[1] + p.pos[2] * p.pos[2]);
			float way[3];
			for (int i = 0; i < 3; i++) way[i] = far < 1e-4f ? p.across[i] : p.pos[i] / far;
			for (int i = 0; i < 3; i++) p.pos[i] += way[i] * d;
		}
		if (!body_ && curves_[CYL_RADIAL_POS].width) {
			const float d = p.last[CYL_RADIAL_POS][0] = curves_[CYL_RADIAL_POS].scalar(0, p.r[CYL_RADIAL_POS], 0.0f);
			const float high = p.pos[0] * axis[0] + p.pos[1] * axis[1] + p.pos[2] * axis[2];
			float flat[3];
			for (int i = 0; i < 3; i++) flat[i] = p.pos[i] - axis[i] * high;
			const float away = std::sqrt(flat[0] * flat[0] + flat[1] * flat[1] + flat[2] * flat[2]);
			if (away >= 0.001f) {
				for (int i = 0; i < 3; i++) p.across[i] = flat[i] / away;
			}
			for (int i = 0; i < 3; i++) p.pos[i] += p.across[i] * d;
		}
	}
	if (spins_) {  // it starts facing the camera, its top up, and turns from there about an axis of the world
		float sky[3] = { 0, 0, 1 };
		turned(sky);
		const Vector3 up(sky[0], sky[1], sky[2]);
		Vector3 d = has_frame_ && std::fabs(frame_.basis.determinant()) > 1e-12f
				? frame_.basis.orthonormalized().inverse().xform(eye_) : to_system_.xform(world_.inverse().xform(eye_));
		d = d.length_squared() > 1e-8f ? d.normalized() : up;
		Vector3 x = up.cross(d);
		if (x.length_squared() < 1e-8f) {
			x = std::fabs(d.x) < 0.9f ? Vector3(1, 0, 0).cross(d) : Vector3(0, 1, 0).cross(d);
		}
		x = x.normalized();
		const Vector3 y = d.cross(x);
		const Vector3 axes[3] = { x, y, d };
		for (int i = 0; i < 3; i++) {
			p.own[i][0] = axes[i].x; p.own[i][1] = axes[i].y; p.own[i][2] = axes[i].z;
		}
		const float h = rand01() * 2 - 1, turn = rand01() * TAU, level = std::sqrt(1 - h * h);
		p.about[0] = std::cos(turn) * level; p.about[1] = std::sin(turn) * level; p.about[2] = h;
	}
	p.start = sys(INITIAL_SCALE, sx, 1.0f);
	p.roll = no_roll_ ? 0.0f : p.last[ANGLE][0] + (launch_spin_ ? rand01() * TAU : 0.0f);
	// the flipbook: start frame plus a random whole number up to start_random, its own rate (PA7)
	p.frame = float(std::min(start_frame_ + int(rand01() * float(start_random_ + 1)), frames_ - 1));
	p.frame_rate = frame_rate_ + rand01() * frame_rate_random_;
	p.number = ++born_;
	if (tracked_) {  // its speed as it sets off
		float v[3] = { p.vel[0], p.vel[1], p.vel[2] }, w[3];
		for (int key : { CART_VEL, REL_VEL }) {
			if (curves_[key].width == 3 && !body_) {
				curves_[key].sample(0, p.r[key], w);
				if (key == CART_VEL) turned(w);
				for (int i = 0; i < 3; i++) v[i] += w[i];
			}
		}
		const float out = body_ ? 0.0f : curves_[SPHERE_RADIAL_VEL].scalar(0, p.r[SPHERE_RADIAL_VEL], 0.0f);
		const float level = body_ ? 0.0f : curves_[CYL_RADIAL_VEL].scalar(0, p.r[CYL_RADIAL_VEL], 0.0f);
		const float far = std::sqrt(p.pos[0] * p.pos[0] + p.pos[1] * p.pos[1] + p.pos[2] * p.pos[2]);
		for (int i = 0; i < 3; i++) v[i] += p.across[i] * level + (far > 1e-4f ? p.pos[i] / far : p.across[i]) * out;
		const float speed = std::sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2]);
		p.went = speed * TICK;
		if (speed > 0.001f) {
			for (int i = 0; i < 3; i++) p.dir[i] = v[i] / speed;
		}
		tell(0, p);
	}
	parts_.push_back(p);
}

void D3Particles::tell(int what, const Part &p) {
	const size_t most = 32 * 9;  // (none asked for them: not kept without end)
	if (told_.size() < most) {
		told_.insert(told_.end(), { float(what), float(p.number), p.pos[0], p.pos[1], p.pos[2], p.dir[0], p.dir[1], p.dir[2], p.went });
	}
}

PackedFloat32Array D3Particles::take_events() {
	PackedFloat32Array out;
	out.resize(int64_t(told_.size()));
	std::copy(told_.begin(), told_.end(), out.ptrw());
	told_.clear();
	return out;
}

Variant D3Particles::place_of(int64_t number) const {
	for (const Part &p : parts_) {
		if (int64_t(p.number) == number) {
			const Vector3 way(p.dir[0], p.dir[1], p.dir[2]);
			const Basis turn = way.length_squared() > 1e-8f ? Basis(Quaternion(Vector3(1, 0, 0), way.normalized())) : Basis();
			return Transform3D(turn, Vector3(p.pos[0], p.pos[1], p.pos[2]));
		}
	}
	return Variant();
}

// A point mass a frame on (its .phy; ticks of 1/60 s): gravity (flag bit 2) with the file's buoyancy, a random push
// each tick (bit 14; each axis its own), no more than the most acceleration (bit 8) and speed (bit 9). Ours: the drag
// grows with the square of its speed through the air (the wind with bit 3, else still): by it the files' flies fly
// about and their snow and rain fall as such; one by the speed alone leaves the flies hanging.
void D3Particles::step_body(Part &p, float dt) {
	enum : uint32_t { GRAVITY = 1 << 2, WIND = 1 << 3, MAX_ACCEL = 1 << 8, MAX_SPEED = 1 << 9, RANDOM_ACCEL = 1 << 14 };
	const float ticks = dt / TICK;
	float push[3] = { 0, 0, body_flags_ & GRAVITY ? -0.012f + body_buoyancy_ : 0.0f };  // units a tick squared, the world's axes
	if (body_flags_ & RANDOM_ACCEL) {
		for (float &c : push) c += body_random_min_ + rand01() * body_random_delta_;
	}
	const auto shortened = [](float *v, float most) {
		const float len = std::sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2]);
		if (most > 0 && len > most) {
			for (int k = 0; k < 3; k++) v[k] *= most / len;
		}
	};
	if (body_flags_ & MAX_ACCEL) shortened(push, body_accel_max_);
	turned(push);
	float air[3] = { 0, 0, 0 };
	if ((body_flags_ & WIND) && has_frame_) {
		const Vector3 w = frame_.basis.inverse().xform(wind_);
		air[0] = w.x; air[1] = w.y; air[2] = w.z;
	}
	float through[3];
	for (int k = 0; k < 3; k++) through[k] = (p.vel[k] - air[k]) * TICK + push[k] * ticks;  // units a tick
	const float fast = std::sqrt(through[0] * through[0] + through[1] * through[1] + through[2] * through[2]);
	// (the speed after the drag, solved for: v + drag v^2 ticks = fast)
	const float k2 = body_drag_ * ticks;
	const float held = k2 * fast > 1e-6f ? (std::sqrt(1.0f + 4.0f * k2 * fast) - 1.0f) / (2.0f * k2 * fast) : 1.0f;
	for (int k = 0; k < 3; k++) p.vel[k] = air[k] + through[k] * held / TICK;
	if (body_flags_ & MAX_SPEED) shortened(p.vel, body_speed_max_ / TICK);
	for (int k = 0; k < 3; k++) p.pos[k] += p.vel[k] * dt;
}

// The box is the emitter's (the world's axes): round the system level, from its foot up (ours: the files' rain lives
// long enough to fall through it several times).
void D3Particles::wrap(Part &p) const {
	if (!body_ || kind_ != 9 || curves_[EMITTER_BOX].width != 3) return;
	const float zero[3] = { 0, 0, 0 }, one[3] = { 1, 1, 1 };
	float lo[3], hi[3];
	curves_[EMITTER_BOX].sample(0, zero, lo);
	curves_[EMITTER_BOX].sample(0, one, hi);
	Vector3 at = to_system_.inverse().xform(Vector3(p.pos[0], p.pos[1], p.pos[2]));
	for (int k = 0; k < 3; k++) {
		const float size = hi[k] - lo[k];
		if (size < 1.0f) continue;
		const float from = k < 2 ? -size * 0.5f : lo[k];
		at[k] -= std::floor((at[k] - from) / size) * size;
	}
	at = to_system_.xform(at);
	p.pos[0] = at.x; p.pos[1] = at.y; p.pos[2] = at.z;
}

// A scalar position curve's change since the last frame.
void D3Particles::delta(Part &p, int key, float a, float *out) {
	const float now = curves_[key].scalar(a, p.r[key], 0.0f);
	*out = now - p.last[key][0];
	p.last[key][0] = now;
}

void D3Particles::step(float dt) {
	if (frozen_ && !parts_.empty()) {
		return;  // static decoration: no motion, age or spawning after its first particles
	}
	time_ += dt;
	last_dt_ = dt;
	if (stopped_) {
		outro_time_ += dt;
	}
	// a finite system ends with all its particles at its duration's end; one in its outro at the outro's
	// end (the description's point 6)
	if ((!infinite_ && time_ >= duration_) || (stopped_ && outro_share() >= 1.0f)) {
		parts_.clear();
		finite_done_ = true;
		return;
	}
	// the system's move since the last step: the particles stay where they are in the world (their
	// system-space places moved back by it), unless stuck to it; its speed; the way the new ones are born on
	speed_ = 0;
	from_[0] = from_[1] = from_[2] = 0;
	if (has_frame_) {
		const Vector3 moved = frame_.origin - last_frame_.origin;
		const float way = moved.length();
		if (way < TELEPORT) {
			speed_ = dt > 0 ? way / dt : 0.0f;
			if (!(flags_ & STICK_TO_SYSTEM) || body_) {  // stuck ones are born where it is now
				const Vector3 back = frame_.affine_inverse().xform(last_frame_.origin);
				from_[0] = back.x; from_[1] = back.y; from_[2] = back.z;
			}
		}
		const bool stick = (flags_ & STICK_TO_SYSTEM) && !body_;  // (a point mass never is)
		Basis turn;  // last space -> this space, for directions
		Transform3D carry;  // last space -> this space, for places
		bool any = false;
		if (!stick && way < TELEPORT) {
			carry = frame_.affine_inverse() * last_frame_;
			turn = carry.basis;
			any = true;
		} else if (stick && (flags_ & IGNORE_SYSTEM_TURN)) {  // with it, but not turned with it
			turn = frame_.basis.inverse() * last_frame_.basis;
			carry = Transform3D(turn, Vector3());
			any = true;
		}
		if (any && !carry.is_equal_approx(Transform3D())) {
			for (Part &p : parts_) {
				const Vector3 at = carry.xform(Vector3(p.pos[0], p.pos[1], p.pos[2]));
				p.pos[0] = at.x; p.pos[1] = at.y; p.pos[2] = at.z;
				for (float *d : { p.vel, p.dir, p.across, p.own[0], p.own[1], p.own[2] }) {
					const Vector3 w = turn.xform(Vector3(d[0], d[1], d[2]));
					if (d == p.vel) {
						d[0] = w.x; d[1] = w.y; d[2] = w.z;
					} else if (w.length_squared() > 1e-12f) {  // (a way: of length 1 however the system's size changes)
						const Vector3 one = w.normalized();
						d[0] = one.x; d[1] = one.y; d[2] = one.z;
					}
				}
			}
		}
		last_frame_ = frame_;
	}
	const float sx = system_x();
	gains();
	if (!placed_.empty()) {
		const float one[3] = { 1, 1, 1 };
		widest_radius_ = curves_[EMITTER_RADIUS].scalar(sx, one, 0.0f);
		tallest_ = curves_[EMITTER_HEIGHT].scalar(sx, one, 0.0f);
		up_[0] = up_[1] = 0;
		up_[2] = 1;
		turned(up_);
	}
	const float end_frame = float(frames_) - 0.0001f;
	for (size_t i = 0; i < parts_.size();) {
		Part &p = parts_[i];
		p.age += dt;
		// a particle dies at its life's end only with flag bit 10; else its curves loop on and it lives as
		// long as its system (the description's point 4); bit 9 at its flipbook's last frame (played once),
		// bit 26 out of the bounding radius (level, from the system)
		const bool dies = ((flags_ & DIE_AT_LIFE_END) && p.age >= p.life)
				|| ((flags_ & DIE_AT_FLIPBOOK_END) && !frame_loop_ && frames_ > 1 && p.frame >= end_frame)
				|| ((flags_ & DIE_OUTSIDE_RADIUS) && bound_radius_ > 0
						&& p.pos[0] * p.pos[0] + p.pos[1] * p.pos[1] > bound_radius_ * bound_radius_);
		if (dies) {
			if (tracked_) {
				tell(1, p);
			}
			p = parts_.back();
			parts_.pop_back();
			continue;
		}
		const float a = part_x(p);
		gains_of(p);
		float v[3] = { p.vel[0], p.vel[1], p.vel[2] }, w[3], move[3] = { 0, 0, 0 };
		const float was[3] = { p.pos[0], p.pos[1], p.pos[2] };
		if (body_) {
			step_body(p, dt);
		} else {
			for (int key : { CART_VEL, REL_VEL }) {
				if (curves_[key].width == 3) {
					curves_[key].sample(a, p.r[key], w);
					if (key == CART_VEL) turned(w);
					for (int k = 0; k < 3; k++) v[k] += w[k];
				}
			}
			for (int key : { CART_POS, REL_POS }) {
				if (curves_[key].width == 3) {
					curves_[key].sample(a, p.r[key], w);
					float by[3];
					for (int k = 0; k < 3; k++) {
						by[k] = w[k] - p.last[key][k];
						p.last[key][k] = w[k];
					}
					if (key == CART_POS) turned(by);
					for (int k = 0; k < 3; k++) move[k] += by[k];
				}
			}
			if (curves_[SPHERE_RADIAL_VEL].width || curves_[SPHERE_RADIAL_POS].width) {  // out from the origin
				float out_dir[3] = { p.pos[0], p.pos[1], p.pos[2] };
				float len = std::sqrt(out_dir[0] * out_dir[0] + out_dir[1] * out_dir[1] + out_dir[2] * out_dir[2]);
				if (len < 1e-4f) {  // at the origin: the way chosen at spawn
					for (int k = 0; k < 3; k++) out_dir[k] = p.across[k];
					len = 1;
				}
				float d = 0;
				delta(p, SPHERE_RADIAL_POS, a, &d);
				const float speed = curves_[SPHERE_RADIAL_VEL].scalar(a, p.r[SPHERE_RADIAL_VEL], 0.0f);
				for (int k = 0; k < 3; k++) {
					v[k] += out_dir[k] / len * speed;
					move[k] += out_dir[k] / len * d;
				}
			}
			if (curves_[ATTRACTOR_VEL].width && attract_world_) {  // towards the attractor: the system's origin
				float len = std::sqrt(p.pos[0] * p.pos[0] + p.pos[1] * p.pos[1] + p.pos[2] * p.pos[2]);
				float d = 0;
				delta(p, ATTRACTOR_POS, a, &d);
				const float speed = curves_[ATTRACTOR_VEL].scalar(a, p.r[ATTRACTOR_VEL], 0.0f);
				if (len > 1e-4f) {
					for (int k = 0; k < 3; k++) {
						v[k] -= p.pos[k] / len * speed;
						move[k] -= p.pos[k] / len * d;
					}
				}
			}
			for (int key : { CART_ACC, REL_ACC }) {
				if (curves_[key].width == 3) {
					curves_[key].sample(a, p.r[key], w);
					if (key == CART_ACC) turned(w);
					for (int k = 0; k < 3; k++) p.vel[k] += w[k] * dt;
				}
			}
			for (int k = 0; k < 3; k++) {
				move[k] += v[k] * dt;
			}
			if (curves_[CYL_RADIAL_VEL].width || curves_[CYL_RADIAL_POS].width || curves_[CYL_ANGLE_VEL].width) {
				float axis[3] = { 0, 0, 1 };
				if (curves_[CYL_AXIS].width == 3) {
					curves_[CYL_AXIS].sample(a, p.r[CYL_AXIS], axis);
				}
				turned(axis);
				float len = std::sqrt(axis[0] * axis[0] + axis[1] * axis[1] + axis[2] * axis[2]);
				if (len < 1e-6f) { axis[0] = axis[1] = 0; axis[2] = len = 1; }
				for (float &c : axis) c /= len;
				float d = 0;
				delta(p, CYL_RADIAL_POS, a, &d);
				d += curves_[CYL_RADIAL_VEL].scalar(a, p.r[CYL_RADIAL_VEL], 0.0f) * dt;
				// out from the axis where it stands now; the way drawn at its birth only while it has never left the axis
				const float high = p.pos[0] * axis[0] + p.pos[1] * axis[1] + p.pos[2] * axis[2];
				float flat[3];
				for (int k = 0; k < 3; k++) flat[k] = p.pos[k] - axis[k] * high;
				const float away = std::sqrt(flat[0] * flat[0] + flat[1] * flat[1] + flat[2] * flat[2]);
				if (away >= 0.001f) {
					for (int k = 0; k < 3; k++) p.across[k] = flat[k] / away;
				}
				for (int k = 0; k < 3; k++) move[k] += p.across[k] * d;
				const float turn = curves_[CYL_ANGLE_VEL].scalar(a, p.r[CYL_ANGLE_VEL], 0.0f) * dt;
				if (turn != 0) {
					for (int k = 0; k < 3; k++) p.pos[k] += move[k];
					rotate_about(p.pos, axis, turn);
					rotate_about(p.across, axis, turn);
					for (float &m : move) m = 0;
				}
			}
			for (int k = 0; k < 3; k++) p.pos[k] += move[k];
		}
		// the way it moved this frame, by whatever moved it
		const float went[3] = { p.pos[0] - was[0], p.pos[1] - was[1], p.pos[2] - was[2] };
		const float far = std::sqrt(went[0] * went[0] + went[1] * went[1] + went[2] * went[2]);
		p.went = dt > 0 ? far / dt * TICK : 0.0f;
		if (far > 0.001f) {
			for (int k = 0; k < 3; k++) p.dir[k] = went[k] / far;
		}
		wrap(p);
		float spin = 0;
		delta(p, ANGLE, a, &spin);
		if (!no_roll_) {
			p.roll = std::fmod(p.roll + spin + curves_[ANGULAR_VELOCITY].scalar(a, p.r[ANGULAR_VELOCITY], 0.0f) * dt, TAU);
		}
		if (spins_) {  // the two curves turn opposite ways
			float by = 0;
			delta(p, ORIENT_POS, a, &by);
			by = curves_[ORIENT_VEL].scalar(a, p.r[ORIENT_VEL], 0.0f) * dt - by;
			float axis[3] = { 0, 0, 0 };
			if (curves_[ORIENT_AXIS].width == 3) {
				curves_[ORIENT_AXIS].sample(a, p.r[ORIENT_AXIS], axis);
			}
			float len = std::sqrt(axis[0] * axis[0] + axis[1] * axis[1] + axis[2] * axis[2]);
			if (len < 1e-5f) {
				for (int k = 0; k < 3; k++) axis[k] = p.about[k];
				len = 1;
			}
			for (float &k : axis) k /= len;
			turned(axis);
			for (float *own : { p.own[0], p.own[1], p.own[2] }) rotate_about(own, axis, by);
		}
		// the flipbook: loops over all frames, or stops on the last (PA7)
		const float end = float(frames_) - 0.0001f;
		p.frame += p.frame_rate * dt;
		if (p.frame > end) {
			p.frame = frame_loop_ ? std::fmod(p.frame, end) : end;
		}
		i++;
	}
	// new particles after the old have moved: drawn at age 0 (a one-tick particle shows for a frame)
	if ((infinite_ || time_ < duration_) && (!stopped_ || outro_share() < 1.0f)) {
		// spawn rate, and the count as a minimum alive (1 when absent) (PA10.4); in the outro by their
		// curves' tails (no count kept up once the count curve is absent: ours)
		// in the outro the spawn rate is its tail's, unblended (the count blended); a system's speed adds
		// its speed spawn rate x speed x dt x dt, not at FAST and over with bit 28 (point 3)
		carry_ += std::max(stopped_ ? tail(SPAWN_RATE, 0.0f) : sys(SPAWN_RATE, sx, 0.0f), 0.0f) * dt;
		if (curves_[SPEED_SPAWN].width && speed_ > 0 && !((flags_ & NO_SPEED_SPAWN_FAST) && speed_ >= FAST)) {
			carry_ += std::max(sys(SPEED_SPAWN, sx, 0.0f), 0.0f) * dt * speed_ * dt;
		}
		int n = int(carry_);
		carry_ -= float(n);
		const int least = int(sys(SYSTEM_COUNT, sx, stopped_ ? 0.0f : 1.0f));
		n = std::max(n, least - int(parts_.size()));
		for (int i = 0; i < n; i++) {
			spawn(sx, i, n);
		}
	}
}

std::vector<Plane> D3Particles::view_;
Basis D3Particles::world_;
Vector3 D3Particles::wind_;
Vector3 D3Particles::eye_(0, 0.7071f, 0.7071f);
static constexpr float OUT_OF_VIEW = 0.1f;  // seconds between the runs of a system not seen (the longest step)
static constexpr float VIEW_MARGIN = 10.0f;  // units it may move, or the view, between two of them
static constexpr int ROOM_LEAST = 8;

void D3Particles::look(const Array &planes) {
	view_.clear();
	for (int64_t i = 0; i < planes.size(); i++) {
		view_.push_back(planes[i]);
	}
	if (!view_.empty()) {
		eye_ = view_[0].normal;  // (the near plane's: out of the view, to the camera)
	}
}

bool D3Particles::skip(float dt) {
	// (not one that spawns by its speed: a missile's trail, by the step's square)
	if (!ran_ || view_.empty() || curves_[SPEED_SPAWN].width || kept_ + dt >= OUT_OF_VIEW) {
		return false;
	}
	for (const Plane &p : view_) {
		if (p.distance_to(seen_at_) > seen_reach_ + VIEW_MARGIN) {
			kept_ += dt;
			return true;
		}
	}
	return false;
}

// The farthest a card's corner is from the system's origin, in its space: drawn from its middle or its
// bottom, turned any way.
float D3Particles::widest(float tall) const {
	const float system_scale = sys(SYSTEM_SCALE, system_x(), 1.0f);
	float most = 0;
	for (const Part &p : parts_) {
		const float a = part_x(p);
		gains_of(p);
		float sc = 1.0f, st = 1.0f;
		if (curves_[SCALE].width) pc(SCALE, p, a, &sc);
		if (curves_[STRETCH].width) pc(STRETCH, p, a, &st);
		const float size = std::max(sc * p.start * system_scale, 0.001f);
		const float at = std::sqrt(p.pos[0] * p.pos[0] + p.pos[1] * p.pos[1] + p.pos[2] * p.pos[2]);
		most = std::max(most, at + size * (0.5f + std::max(st, 0.01f) * tall));
	}
	return most;
}

bool D3Particles::run(float dt, const Transform3D &xf, const Ref<MultiMesh> &mesh, float tall) {
	set_frame(xf);
	if (prepump_waits_) {
		prepump();
	}
	step(std::min(dt, OUT_OF_VIEW) + kept_);
	kept_ = 0;
	if (finished()) {
		return false;
	}
	extent_ = widest(tall);
	const Vector3 scale = xf.basis.get_scale_abs();
	ran_ = true;
	seen_at_ = xf.origin;
	seen_reach_ = extent_ * std::max(scale.x, std::max(scale.y, scale.z));
	if (mesh.is_valid()) {
		const int n = count();
		int room = mesh->get_instance_count();
		if (n > room || room == 0) {  // more room, doubled each time
			room = std::max(room, ROOM_LEAST);
			while (room < n) {
				room *= 2;
			}
			mesh->set_visible_instance_count(0);
			mesh->set_instance_count(room);
		}
		if (n > 0) {
			mesh->set_buffer(cards(room));
		}
		if (mesh->get_visible_instance_count() != n) {
			mesh->set_visible_instance_count(n);
		}
	}
	return true;
}

PackedFloat32Array D3Particles::buffer() {
	return cards(max_);
}

// The cards as a MultiMesh buffer with room for `room` of them.
PackedFloat32Array D3Particles::cards(int room) {
	PackedFloat32Array out;
	out.resize(int64_t(room) * 20);
	float *b = out.ptrw();
	std::fill(b, b + int64_t(room) * 20, 0.0f);
	const float sx = system_x();
	const float system_scale = sys(SYSTEM_SCALE, sx, 1.0f);
	const float system_alpha = sys(SYSTEM_ALPHA, sx, 1.0f);
	float sky[3] = { 0, 0, 1 };  // the world's up
	turned(sky);
	for (size_t i = 0; i < parts_.size(); i++) {
		const Part &p = parts_[i];
		const float a = part_x(p);
		gains_of(p);
		float sc = 1.0f, al = 1.0f, st = 1.0f;
		if (curves_[SCALE].width) pc(SCALE, p, a, &sc);
		if (curves_[ALPHA].width) pc(ALPHA, p, a, &al);
		if (curves_[STRETCH].width) pc(STRETCH, p, a, &st);
		float size = std::max(sc * p.start * system_scale, 0.001f);
		float c[4] = { 1, 1, 1, 1 };
		if (curves_[COLOR].width == 4) {
			pc(COLOR, p, a, c);
		}
		c[3] = al * system_alpha;  // the colour's 4th byte is not opacity
		if (curves_[ALPHA_AUX].width) {
			// a second alpha, what eats a dissolving card away: whole thousandths before the opacity's fraction
			// (particle.gdshader takes them apart again)
			float aux = 0;
			pc(ALPHA_AUX, p, a, &aux);
			c[3] = std::floor(std::min(std::max(aux, 0.0f), 1.0f) * 1000.0f + 0.5f) + std::min(std::max(c[3], 0.0f), 1.0f) * 0.999f;
		}
		const float *pos = p.pos;
		const int frame = std::min(int(p.frame), frames_ - 1);
		// the basis's columns: x, y, z (z along the motion for arrow cards); rows of the 3x4 buffer
		float x[3] = { 1, 0, 0 }, y[3] = { 0, 1, 0 }, z[3] = { 0, 0, 1 };
		if (spins_) {
			for (int k = 0; k < 3; k++) { x[k] = p.own[0][k]; y[k] = p.own[1][k]; z[k] = p.own[2][k]; }
		} else if (arrow_ == 2) {  // frisbee: d, side = d x up, side x d (PA10.7); no level side: +X
			const float *dd = p.dir;
			float side[3] = { dd[1] * sky[2] - dd[2] * sky[1], dd[2] * sky[0] - dd[0] * sky[2], dd[0] * sky[1] - dd[1] * sky[0] };  // d x up
			float n = std::sqrt(side[0] * side[0] + side[1] * side[1] + side[2] * side[2]);
			if (n < 1e-4f) {
				side[0] = 0; side[1] = -1; side[2] = 0; n = 1;  // d up or down: (+X) x up
				turned(side);
			}
			for (int k = 0; k < 3; k++) { x[k] = side[k] / n; y[k] = dd[k]; }
			z[0] = x[1] * y[2] - x[2] * y[1]; z[1] = x[2] * y[0] - x[0] * y[2]; z[2] = x[0] * y[1] - x[1] * y[0];
		} else if (arrow_ == 5) {  // UP: level in the world, however the system is turned
			for (int k = 0; k < 3; k++) z[k] = sky[k];
			turned(x);
			turned(y);
		} else if (arrow_ == 1 || arrow_ == 3 || arrow_ == 4 || arrow_ == 6) {
			// 1: z along the motion; 3 SPHERE: the face along (particle - system origin); 4 CYLINDER: that
			// flattened to the ground (PA10.7); 6 SPIKY_BALL: as 3, what the shader takes for a card's long axis
			for (int k = 0; k < 3; k++) z[k] = arrow_ == 1 ? p.dir[k] : pos[k];
			if (arrow_ == 4) {
				const float high = z[0] * sky[0] + z[1] * sky[1] + z[2] * sky[2];
				for (int k = 0; k < 3; k++) z[k] -= sky[k] * high;
			}
			float zn = std::sqrt(z[0] * z[0] + z[1] * z[1] + z[2] * z[2]);
			if (zn < 1e-3f) {  // on the origin: the way it last moved
				for (int k = 0; k < 3; k++) z[k] = p.dir[k];
				zn = std::max(std::sqrt(z[0] * z[0] + z[1] * z[1] + z[2] * z[2]), 1e-6f);
			}
			for (int k = 0; k < 3; k++) z[k] /= zn;
			// its top as far up as its face lets it; only a face straight up or down has no such way (one near it
			// has its own: with a common one all of a level-up's crystals lay to the same side)
			float up[3] = { sky[0], sky[1], sky[2] };
			if (std::fabs(z[0] * up[0] + z[1] * up[1] + z[2] * up[2]) > 0.999999f) {
				const float ahead = z[0];  // its x along the system's then
				float right[3] = { 1 - z[0] * ahead, -z[1] * ahead, -z[2] * ahead };
				if (std::fabs(ahead) > 0.9f) {
					right[0] = -z[0] * z[1]; right[1] = 1 - z[1] * z[1]; right[2] = -z[2] * z[1];
				}
				up[0] = z[1] * right[2] - z[2] * right[1];
				up[1] = z[2] * right[0] - z[0] * right[2];
				up[2] = z[0] * right[1] - z[1] * right[0];
			}
			x[0] = up[1] * z[2] - up[2] * z[1]; x[1] = up[2] * z[0] - up[0] * z[2]; x[2] = up[0] * z[1] - up[1] * z[0];
			float n = std::sqrt(x[0] * x[0] + x[1] * x[1] + x[2] * x[2]);
			for (int k = 0; k < 3; k++) x[k] /= n;
			y[0] = z[1] * x[2] - z[2] * x[1]; y[1] = z[2] * x[0] - z[0] * x[2]; y[2] = z[0] * x[1] - z[1] * x[0];
		}
		float *d = b + i * 20;
		d[0] = x[0] * size; d[1] = y[0] * size; d[2] = z[0] * size; d[3] = pos[0];
		d[4] = x[1] * size; d[5] = y[1] * size; d[6] = z[1] * size; d[7] = pos[1];
		d[8] = x[2] * size; d[9] = y[2] * size; d[10] = z[2] * size; d[11] = pos[2];
		d[12] = c[0]; d[13] = c[1]; d[14] = c[2]; d[15] = c[3];
		// custom: roll, stretch, the frame with the particle's own draw in its fraction (under 0.45: the
		// shader rounds it to the frame), its age (its texture's scroll and turn, the description's point 8)
		d[16] = p.roll; d[17] = st; d[18] = float(frame) + p.seed * 0.45f; d[19] = p.age;
	}
	return out;
}

// d3sno PA10.1: once stopped, a system curve's value goes from its looping value A towards
// B = the curve at loopEnd + p x (1 - loopEnd), by p = time since the stop / the outro's length.
float D3Particles::sys(int key, float sx, float fallback) const {
	const Curve &c = curves_[key];
	if (c.width == 0 || c.nodes.empty()) {
		return fallback;
	}
	float a;
	c.sample(sx, sr_[key], &a);
	if (!stopped_) {
		return a;
	}
	const float p = outro_share();
	float b;
	c.sample_at(c.loop_end + p * (1.0f - c.loop_end), sr_[key], &b);
	return a + (b - a) * p;
}

// Told to stop (PlayOutro): eType 4 to 8 go at once, the others play their outro (PA10.6, PA10.1).
void D3Particles::stop() {
	if (kind_ >= 4 && kind_ <= 8) {
		parts_.clear();
		frozen_ = false;
		outro_ = 0;  // no outro: nothing more is spawned
		stopped_ = true;
		return;
	}
	// a finite system plays on to its duration's end; only an infinite one takes the outro (audit)
	if (infinite_) {
		stopped_ = true;
	}
}

// Stopped, its outro played and its last particles gone (or eType 4 to 8, at once).
bool D3Particles::finished() const {
	return finite_done_ || (stopped_ && (parts_.empty() && (outro_share() >= 1.0f || (kind_ >= 4 && kind_ <= 8))));
}

void D3Particles::_bind_methods() {
	ClassDB::bind_method(D_METHOD("stop"), &D3Particles::stop);
	ClassDB::bind_method(D_METHOD("finished"), &D3Particles::finished);
	ClassDB::bind_method(D_METHOD("setup", "info", "flipbook", "max_particles"), &D3Particles::setup);
	ClassDB::bind_method(D_METHOD("step", "dt"), &D3Particles::step);
	ClassDB::bind_static_method("D3Particles", D_METHOD("set_world", "axes"), &D3Particles::set_world);
	ClassDB::bind_static_method("D3Particles", D_METHOD("set_wind", "wind"), &D3Particles::set_wind);
	ClassDB::bind_method(D_METHOD("set_emitter_triangles", "points"), &D3Particles::set_emitter_triangles);
	ClassDB::bind_method(D_METHOD("buffer"), &D3Particles::buffer);
	ClassDB::bind_method(D_METHOD("prepump"), &D3Particles::prepump);
	ClassDB::bind_method(D_METHOD("set_arrow", "on"), &D3Particles::set_arrow);
	ClassDB::bind_method(D_METHOD("set_frame", "xf"), &D3Particles::set_frame);
	ClassDB::bind_method(D_METHOD("set_message_scalar", "value"), &D3Particles::set_message_scalar);
	ClassDB::bind_method(D_METHOD("set_inputs", "values"), &D3Particles::set_inputs);
	ClassDB::bind_method(D_METHOD("wants_inputs"), &D3Particles::wants_inputs);
	ClassDB::bind_method(D_METHOD("spins"), &D3Particles::spins);
	ClassDB::bind_method(D_METHOD("track", "on"), &D3Particles::track);
	ClassDB::bind_method(D_METHOD("take_events"), &D3Particles::take_events);
	ClassDB::bind_method(D_METHOD("place_of", "number"), &D3Particles::place_of);
	ClassDB::bind_method(D_METHOD("count"), &D3Particles::count);
	ClassDB::bind_static_method("D3Particles", D_METHOD("look", "planes"), &D3Particles::look);
	ClassDB::bind_method(D_METHOD("skip", "dt"), &D3Particles::skip);
	ClassDB::bind_method(D_METHOD("run", "dt", "xf", "mesh", "tall"), &D3Particles::run);
	ClassDB::bind_method(D_METHOD("extent"), &D3Particles::extent);
}

}  // namespace godot
