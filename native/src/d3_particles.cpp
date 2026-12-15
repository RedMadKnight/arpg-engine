#include "d3_particles.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/color.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <algorithm>
#include <cmath>

namespace godot {

const char *const D3Particles::KEY_NAMES[KEY_COUNT] = {
	"emitter_radius", "emitter_height", "emitter_box_extents", "system_scale", "system_count", "system_alpha",
	"particle_duration", "initial_scale", "system_spawn_rate", "particle_color", "particle_alpha", "particle_scale",
	"particle_stretch", "angular_position", "angular_velocity", "motion_cylinder_radial_vel",
	"motion_cylinder_angle_vel", "motion_cartesian_pos", "motion_cartesian_vel", "motion_cartesian_acc",
	"motion_relative_cartesian_pos", "motion_relative_cartesian_vel", "ext_initial_source_relative_velocity",
	"ext_initial_world_relative_velocity", "ext_motion_sphere_radial_vel",
};

// Each node's min and max lerped separately between nodes (held past the last), then lerp(min, max, r).
void D3Particles::Curve::sample(float u, float r, float *out) const {
	const Node *a = &nodes[0], *b = &nodes[0];
	float k = 0;
	if (u > nodes[0].t) {
		for (size_t i = 1; i < nodes.size(); i++) {
			a = &nodes[i - 1];
			b = &nodes[i];
			if (u <= b->t || i + 1 == nodes.size()) {
				float span = b->t - a->t;
				k = span > 0 ? std::clamp((u - a->t) / span, 0.0f, 1.0f) : 1.0f;
				break;
			}
		}
	}
	for (int i = 0; i < width; i++) {
		float lo = a->lo[i] + (b->lo[i] - a->lo[i]) * k;
		float hi = a->hi[i] + (b->hi[i] - a->hi[i]) * k;
		out[i] = lo + (hi - lo) * r;
	}
}

float D3Particles::Curve::scalar(float u, float r, float fallback) const {
	if (width == 0 || nodes.empty()) {
		return fallback;
	}
	float v;
	sample(u, r, &v);
	return v;
}

void D3Particles::setup(const Dictionary &info, int frame_count, int first_frame, int last_frame, float frame_rate,
		int max_particles) {
	Dictionary curves = info.get("curves", Dictionary());
	for (int k = 0; k < KEY_COUNT; k++) {
		curves_[k] = Curve();
		Variant c = curves.get(KEY_NAMES[k], Variant());
		if (c.get_type() != Variant::DICTIONARY) {
			continue;
		}
		Array nodes = Dictionary(c).get("nodes", Array());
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
	frames_ = std::max(frame_count, 1);
	first_ = first_frame;
	last_ = last_frame;
	frame_rate_ = frame_rate;
	max_ = std::max(max_particles, 1);
	rng_.seed(uint32_t(int64_t(info.get("handle", 0))) * 2654435761u + uint32_t(std::rand()));
	run_r_ = rand01();
	parts_.clear();
	time_ = carry_ = 0;
	burst_done_ = false;
	prepump_ = float(info.get("prepump", 0.0));
}

void D3Particles::prepump() {
	for (float t = 0; t < prepump_; t += 1.0f / 30) {
		step(1.0f / 30);
	}
	prepump_ = 0;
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

float D3Particles::system_u() const {
	if (infinite_) {
		return std::fmod(time_, duration_) / duration_;
	}
	return std::clamp(time_ / duration_, 0.0f, 1.0f);
}

void D3Particles::spawn(float u) {
	if (int(parts_.size()) >= max_) {
		return;
	}
	Part p;
	p.r = rand01();
	p.life = std::max(curves_[PARTICLE_DURATION].scalar(u, p.r, 1.0f), 0.05f);
	if (!area_sum_.empty()) {  // a point on the owner's mesh
		float pick = rand01() * area_sum_.back();
		size_t t = std::min(size_t(std::lower_bound(area_sum_.begin(), area_sum_.end(), pick) - area_sum_.begin()),
				area_sum_.size() - 1);
		float s = rand01(), q = rand01();
		if (s + q > 1) { s = 1 - s; q = 1 - q; }
		const float *v = &tris_[t * 9];
		for (int k = 0; k < 3; k++) {
			p.pos[k] = v[k] + (v[3 + k] - v[k]) * s + (v[6 + k] - v[k]) * q;
		}
	}
	float radius = curves_[EMITTER_RADIUS].scalar(u, p.r, 0.0f);
	if (radius > 0) {
		float angle = rand01() * 6.2831853f, d = std::sqrt(rand01()) * radius;
		p.pos[0] = std::cos(angle) * d;
		p.pos[1] = std::sin(angle) * d;
	}
	float height = curves_[EMITTER_HEIGHT].scalar(u, p.r, 0.0f);
	if (height != 0) {
		p.pos[2] += rand01() * height;
	}
	if (curves_[EMITTER_BOX].width == 3) {  // half or full extents is not known: full, centred
		float box[3];
		curves_[EMITTER_BOX].sample(u, p.r, box);
		for (int i = 0; i < 3; i++) {
			p.pos[i] += (rand01() - 0.5f) * box[i];
		}
	}
	float v[3];
	for (int key : { CART_POS }) {
		if (curves_[key].width == 3) {
			curves_[key].sample(0, p.r, v);
			for (int i = 0; i < 3; i++) p.pos[i] += v[i];
		}
	}
	for (int key : { INIT_SOURCE_VEL, INIT_WORLD_VEL }) {
		if (curves_[key].width == 3) {
			curves_[key].sample(u, p.r, v);
			for (int i = 0; i < 3; i++) p.vel[i] += v[i];
		}
	}
	p.start = curves_[INITIAL_SCALE].scalar(u, p.r, 1.0f);
	p.roll = curves_[ANGLE].scalar(0, p.r, 0.0f);
	parts_.push_back(p);
}

void D3Particles::step(float dt) {
	time_ += dt;
	if (infinite_ && time_ >= duration_) {
		time_ = std::fmod(time_, duration_);
		run_r_ = rand01();
		burst_done_ = false;
	}
	const float u = system_u();
	if (infinite_ || time_ < duration_) {
		if (curves_[SPAWN_RATE].width) {
			carry_ += std::max(curves_[SPAWN_RATE].scalar(u, run_r_, 0.0f), 0.0f) * dt;
			while (carry_ >= 1) {
				carry_ -= 1;
				spawn(u);
			}
		} else if (!burst_done_) {
			burst_done_ = true;
			int n = int(curves_[SYSTEM_COUNT].scalar(0, run_r_, 1.0f));
			for (int i = 0; i < n; i++) {
				spawn(0);
			}
		}
	}
	for (size_t i = 0; i < parts_.size();) {
		Part &p = parts_[i];
		p.age += dt;
		if (p.age >= p.life) {
			p = parts_.back();
			parts_.pop_back();
			continue;
		}
		const float a = p.age / p.life;
		float v[3] = { p.vel[0], p.vel[1], p.vel[2] }, w[3];
		for (int key : { CART_VEL, REL_VEL }) {
			if (curves_[key].width == 3) {
				curves_[key].sample(a, p.r, w);
				for (int k = 0; k < 3; k++) v[k] += w[k];
			}
		}
		if (curves_[SPHERE_RADIAL_VEL].width) {  // out from the system's origin (ours, by the curve's name)
			float out_dir[3] = { p.pos[0], p.pos[1], p.pos[2] };
			float len = std::sqrt(out_dir[0] * out_dir[0] + out_dir[1] * out_dir[1] + out_dir[2] * out_dir[2]);
			if (len < 1e-4f) {  // at the origin: a level way of its own
				out_dir[0] = std::cos(p.r * 6.2831853f);
				out_dir[1] = std::sin(p.r * 6.2831853f);
				out_dir[2] = 0;
				len = 1;
			}
			const float speed = curves_[SPHERE_RADIAL_VEL].scalar(a, p.r, 0.0f);
			for (int k = 0; k < 3; k++) v[k] += out_dir[k] / len * speed;
		}
		if (curves_[CART_ACC].width == 3) {
			curves_[CART_ACC].sample(a, p.r, w);
			for (int k = 0; k < 3; k++) p.vel[k] += w[k] * dt;
		}
		for (int k = 0; k < 3; k++) p.pos[k] += v[k] * dt;
		float speed = std::sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2]);
		if (speed > 1e-5f) {
			for (int k = 0; k < 3; k++) p.dir[k] = v[k] / speed;
		}
		if (curves_[CYL_RADIAL_VEL].width || curves_[CYL_ANGLE_VEL].width) {  // swirl about the system's z
			float radius = std::hypot(p.pos[0], p.pos[1]) + curves_[CYL_RADIAL_VEL].scalar(a, p.r, 0.0f) * dt;
			float angle = std::atan2(p.pos[1], p.pos[0]) + curves_[CYL_ANGLE_VEL].scalar(a, p.r, 0.0f) * dt;
			p.pos[0] = std::cos(angle) * radius;
			p.pos[1] = std::sin(angle) * radius;
		}
		p.roll += curves_[ANGULAR_VELOCITY].scalar(a, p.r, 0.0f) * dt;
		i++;
	}
}

PackedFloat32Array D3Particles::buffer() {
	PackedFloat32Array out;
	out.resize(int64_t(max_) * 20);
	float *b = out.ptrw();
	std::fill(b, b + int64_t(max_) * 20, 0.0f);
	const float u = system_u();
	const float system_scale = curves_[SYSTEM_SCALE].scalar(u, run_r_, 1.0f);
	const float system_alpha = curves_[SYSTEM_ALPHA].scalar(u, run_r_, 1.0f);
	const int frames = std::max(last_ - first_ + 1, 1);
	for (size_t i = 0; i < parts_.size(); i++) {
		const Part &p = parts_[i];
		const float a = p.age / p.life;
		float size = std::max(curves_[SCALE].scalar(a, p.r, 1.0f) * p.start * system_scale, 0.001f);
		float c[4] = { 1, 1, 1, 1 };
		if (curves_[COLOR].width == 4) {
			curves_[COLOR].sample(a, p.r, c);
		}
		c[3] = curves_[ALPHA].scalar(a, p.r, 1.0f) * system_alpha;  // the colour's 4th byte is not opacity
		float pos[3] = { p.pos[0], p.pos[1], p.pos[2] }, off[3];
		if (curves_[REL_POS].width == 3) {
			curves_[REL_POS].sample(a, p.r, off);
			for (int k = 0; k < 3; k++) pos[k] += off[k];
		}
		int frame = first_;
		if (frames > 1) {
			if (frame_rate_ < 0) {  // one frame each, drawn at random and kept (the viewer's RANDOM_FRAME)
				float pick = p.r * 7.31f;
				pick -= std::floor(pick);
				frame = first_ + std::min(int(pick * frames), frames - 1);
			} else {
				frame = first_ + (frame_rate_ > 0 ? int(p.age * frame_rate_) % frames : std::min(int(a * frames), frames - 1));
			}
		}
		// the basis's columns: x, y, z (z along the motion for arrow cards); rows of the 3x4 buffer
		float x[3] = { 1, 0, 0 }, y[3] = { 0, 1, 0 }, z[3] = { 0, 0, 1 };
		if (arrow_) {
			for (int k = 0; k < 3; k++) z[k] = p.dir[k];
			float a[3] = { 0, 0, 1 };
			if (std::fabs(z[2]) > 0.9f) { a[0] = 1; a[2] = 0; }
			x[0] = a[1] * z[2] - a[2] * z[1]; x[1] = a[2] * z[0] - a[0] * z[2]; x[2] = a[0] * z[1] - a[1] * z[0];
			float n = std::sqrt(x[0] * x[0] + x[1] * x[1] + x[2] * x[2]);
			for (int k = 0; k < 3; k++) x[k] /= n;
			y[0] = z[1] * x[2] - z[2] * x[1]; y[1] = z[2] * x[0] - z[0] * x[2]; y[2] = z[0] * x[1] - z[1] * x[0];
		}
		float *d = b + i * 20;
		d[0] = x[0] * size; d[1] = y[0] * size; d[2] = z[0] * size; d[3] = pos[0];
		d[4] = x[1] * size; d[5] = y[1] * size; d[6] = z[1] * size; d[7] = pos[1];
		d[8] = x[2] * size; d[9] = y[2] * size; d[10] = z[2] * size; d[11] = pos[2];
		d[12] = c[0]; d[13] = c[1]; d[14] = c[2]; d[15] = c[3];
		d[16] = p.roll; d[17] = curves_[STRETCH].scalar(a, p.r, 1.0f); d[18] = float(frame); d[19] = 0;
	}
	return out;
}

void D3Particles::_bind_methods() {
	ClassDB::bind_method(D_METHOD("setup", "info", "frame_count", "first_frame", "last_frame", "frame_rate", "max_particles"),
			&D3Particles::setup);
	ClassDB::bind_method(D_METHOD("step", "dt"), &D3Particles::step);
	ClassDB::bind_method(D_METHOD("set_emitter_triangles", "points"), &D3Particles::set_emitter_triangles);
	ClassDB::bind_method(D_METHOD("buffer"), &D3Particles::buffer);
	ClassDB::bind_method(D_METHOD("prepump"), &D3Particles::prepump);
	ClassDB::bind_method(D_METHOD("set_arrow", "on"), &D3Particles::set_arrow);
	ClassDB::bind_method(D_METHOD("count"), &D3Particles::count);
}

}  // namespace godot
