#include "d3_cloth.h"

#include <godot_cpp/classes/rendering_server.hpp>
#include <godot_cpp/core/class_db.hpp>

#include <algorithm>
#include <cmath>
#include <cstring>

namespace godot {

static const float GRAVITY = 80.0f;   // game units a second squared, as viewer/physics.gd's
static const float STEP = 1.0f / 60.0f;
static const int MOST_STEPS = 3;      // a frame
static const int ROUNDS = 4;          // of the constraints a step
static const float REACH = 0.45f;     // how far of its way from the staple a point may leave its pose
static const float BEHIND = 0.06f;    // and how far of it behind its pose
static const float LOST = 30.0f;      // an owner moved farther in a step is somewhere else: set anew

bool D3Cloth::setup(const Dictionary &part, const Dictionary &settings) {
	const PackedVector3Array vertices = part.get("vertices", PackedVector3Array());
	const PackedInt32Array faces = part.get("faces", PackedInt32Array()), map = part.get("map", PackedInt32Array());
	const PackedInt32Array bones = part.get("bones", PackedInt32Array()), pinned = part.get("pinned", PackedInt32Array());
	const PackedFloat32Array weights = part.get("weights", PackedFloat32Array());
	const size_t n = size_t(vertices.size());
	if (n == 0 || map.size() == 0 || size_t(bones.size()) != n * 3 || weights.size() != bones.size()) {
		return false;
	}
	rest_.assign(vertices.ptr(), vertices.ptr() + n);
	faces_.assign(faces.ptr(), faces.ptr() + faces.size() / 3 * 3);
	map_.assign(map.ptr(), map.ptr() + map.size());
	bones_.assign(bones.ptr(), bones.ptr() + bones.size());
	weights_.assign(weights.ptr(), weights.ptr() + weights.size());
	auto bad = [n](int i) { return i < 0 || size_t(i) >= n; };
	if (std::any_of(faces_.begin(), faces_.end(), bad) || std::any_of(map_.begin(), map_.end(), bad)) {
		return false;
	}
	free_.assign(n, 1.0f);
	for (int64_t i = 0; i < pinned.size(); i++) {
		if (!bad(pinned[i])) {
			free_[size_t(pinned[i])] = 0.0f;
		}
	}
	links_.clear();
	const float stretch = std::clamp(float(settings.get("stretching", 1.0)), 0.0f, 1.0f);
	const float across = std::clamp(float(settings.get("horizontal", 1.0)), 0.0f, 1.0f);
	const float bend = std::clamp(float(settings.get("bending", 0.0)), 0.0f, 1.0f);
	auto take = [&](const char *pairs, const char *rests, const char *flat, float stiff, float stiff_flat) {
		const PackedInt32Array p = part.get(pairs, PackedInt32Array());
		const PackedFloat32Array r = part.get(rests, PackedFloat32Array()), h = part.get(flat, PackedFloat32Array());
		for (int64_t i = 0; i < r.size() && i * 2 + 1 < p.size(); i++) {
			if (!bad(p[i * 2]) && !bad(p[i * 2 + 1])) {
				links_.push_back({ p[i * 2], p[i * 2 + 1], std::sqrt(std::max(r[i], 0.0f)),
						i < h.size() && h[i] > 0.5f ? stiff_flat : stiff });
			}
		}
	};
	take("links", "rest", "horizontal", stretch, across);
	const size_t of_cloth = links_.size();
	take("bends", "bend_rest", "", bend, bend);
	// each point's way from the staples along the cloth
	way_.assign(n, 1e9f);
	for (size_t i = 0; i < n; i++) {
		if (free_[i] == 0.0f) {
			way_[i] = 0.0f;
		}
	}
	for (size_t round = 0; round < n; round++) {
		bool changed = false;
		for (size_t k = 0; k < of_cloth; k++) {
			const Link &l = links_[k];
			if (way_[l.a] + l.rest < way_[l.b] - 1e-5f) {
				way_[l.b] = way_[l.a] + l.rest;
				changed = true;
			}
			if (way_[l.b] + l.rest < way_[l.a] - 1e-5f) {
				way_[l.a] = way_[l.b] + l.rest;
				changed = true;
			}
		}
		if (!changed) {
			break;
		}
	}
	for (size_t i = 0; i < n; i++) {
		if (way_[i] > 1e8f) {  // held by nothing: it stays with its bones
			way_[i] = 0.0f;
			free_[i] = 0.0f;
		}
	}
	from_parent_ = std::clamp(float(settings.get("from_parent", 0.0)), 0.0f, 1.0f);
	damping_ = std::clamp(float(settings.get("damping", 0.0)), 0.0f, 1.0f);
	lift_ = float(settings.get("buoyancy", 0.0));
	wind_ = float(settings.get("wind", 1.0));
	local_wind_ = settings.get("local_wind", Vector3());
	// which way its faces look against the normals it is drawn with
	const PackedVector3Array drawn = part.get("normals", PackedVector3Array());
	std::vector<Vector3> own;
	normals_of(rest_, own);
	float same = 0;
	for (size_t i = 0; i < n && int64_t(i) < drawn.size(); i++) {
		same += own[i].dot(drawn[int64_t(i)]);
	}
	turned_ = same < 0 ? -1.0f : 1.0f;
	goal_.resize(n);
	x_.resize(n);
	before_.resize(n);
	placed_ = false;
	return true;
}

void D3Cloth::normals_of(const std::vector<Vector3> &p, std::vector<Vector3> &out) const {
	out.assign(p.size(), Vector3());
	for (size_t f = 0; f + 2 < faces_.size(); f += 3) {
		const int a = faces_[f], b = faces_[f + 1], c = faces_[f + 2];
		const Vector3 n = (p[b] - p[a]).cross(p[c] - p[a]);
		out[a] += n;
		out[b] += n;
		out[c] += n;
	}
	for (Vector3 &n : out) {
		const float l = n.length();
		n = l > 1e-9f ? n / l : Vector3(0, 0, 1);
	}
}

// Where the skeleton alone puts each point, in the world.
void D3Cloth::aim(Skeleton3D *skeleton, const Ref<Skin> &skin, const Transform3D &at) {
	std::vector<Transform3D> bones;
	if (skeleton != nullptr && skin.is_valid()) {
		const Transform3D world = skeleton->get_global_transform();
		bones.resize(size_t(skin->get_bind_count()));
		std::vector<bool> used(bones.size(), false);
		for (size_t i = 0; i < bones_.size(); i++) {
			const size_t j = size_t(bones_[i]);
			if (weights_[i] <= 0.0f || j >= bones.size() || used[j]) {
				continue;
			}
			used[j] = true;
			int bone = skin->get_bind_bone(int(j));
			if (bone < 0) {
				bone = skeleton->find_bone(skin->get_bind_name(int(j)));
			}
			bones[j] = bone >= 0 && bone < skeleton->get_bone_count()
					? world * skeleton->get_bone_global_pose(bone) * skin->get_bind_pose(int(j)) : world;
		}
	}
	for (size_t i = 0; i < rest_.size(); i++) {
		Vector3 p;
		float sum = 0;
		for (int k = 0; k < 3 && !bones.empty(); k++) {
			const float w = weights_[i * 3 + k];
			const size_t j = size_t(bones_[i * 3 + k]);
			if (w > 0.0f && j < bones.size()) {
				p += bones[j].xform(rest_[i]) * w;
				sum += w;
			}
		}
		goal_[i] = sum > 0.0f ? p / sum : at.xform(rest_[i]);
	}
}

void D3Cloth::solve(float dt, const Vector3 &wind, float scale) {
	const float keep = std::pow(1.0f - damping_, dt * 60.0f) * 0.985f;  // (a little of the air's own: ours)
	const Vector3 pull = Vector3(0, lift_ - GRAVITY, 0) * scale;
	normals_of(x_, facing_);
	for (size_t i = 0; i < x_.size(); i++) {
		if (free_[i] == 0.0f) {
			before_[i] = x_[i];
			x_[i] = goal_[i];
			continue;
		}
		const Vector3 v = x_[i] - before_[i];
		before_[i] = x_[i];
		const Vector3 blown = facing_[i] * facing_[i].dot(wind);  // the wind pushes on what faces it
		x_[i] += v * keep + (pull + blown) * dt * dt;
	}
	for (int round = 0; round < ROUNDS; round++) {
		for (const Link &l : links_) {
			const float wa = free_[l.a], wb = free_[l.b];
			if (wa + wb == 0.0f || l.stiffness <= 0.0f) {
				continue;
			}
			const Vector3 d = x_[l.b] - x_[l.a];
			const float now = d.length(), rest = l.rest * scale;
			if (now < 1e-6f) {
				continue;
			}
			const Vector3 by = d * ((now - rest) / now * l.stiffness / (wa + wb));
			x_[l.a] += by * wa;
			x_[l.b] -= by * wb;
		}
	}
	normals_of(goal_, facing_);
	for (size_t i = 0; i < x_.size(); i++) {
		if (free_[i] == 0.0f) {
			continue;
		}
		Vector3 off = x_[i] - goal_[i];
		const Vector3 out = facing_[i] * turned_;
		const float in = off.dot(out), most_in = -BEHIND * way_[i] * scale;
		if (in < most_in) {
			off += out * (most_in - in);
		}
		const float far = off.length(), most = REACH * way_[i] * scale;
		if (far > most) {
			off *= most / far;
		}
		x_[i] = goal_[i] + off;
	}
}

bool D3Cloth::step(double dt, Skeleton3D *skeleton, const Ref<Skin> &skin, const Transform3D &at, const Vector3 &wind, const RID &mesh) {
	if (rest_.empty()) {
		return false;
	}
	aim(skeleton, skin, at);
	const Transform3D body = skeleton != nullptr ? skeleton->get_global_transform() : at;
	const float scale = float(body.basis.get_column(0).length());
	const Vector3 moved = body.origin - owner_;
	owner_ = body.origin;
	if (!placed_ || moved.length() > LOST * std::max(scale, 1.0f) || dt > 0.5) {
		x_ = goal_;
		before_ = goal_;
		placed_ = true;
		left_ = 0;
	} else {
		for (size_t i = 0; i < x_.size(); i++) {  // the share of the owner's speed it takes with it
			if (free_[i] != 0.0f) {
				x_[i] += moved * from_parent_;
				before_[i] += moved * from_parent_;
			}
		}
		left_ += dt;
		time_ += dt;
		const Vector3 air = (local_wind_ != Vector3() ? body.basis.xform(local_wind_) : wind) * wind_;
		int steps = int(left_ / STEP);
		left_ -= steps * double(STEP);
		for (int i = 0; i < std::min(steps, MOST_STEPS); i++) {
			solve(STEP, air, scale);
		}
		if (steps == 0) {  // the stapled points still follow
			for (size_t i = 0; i < x_.size(); i++) {
				if (free_[i] == 0.0f) {
					x_[i] = goal_[i];
				}
			}
		}
	}
	// the vertices in the mesh's own space, and their normals
	const Transform3D back = at.affine_inverse();
	std::vector<Vector3> own(x_.size());
	for (size_t i = 0; i < x_.size(); i++) {
		own[i] = back.xform(x_[i]);
	}
	normals_of(own, facing_);
	const int64_t n = int64_t(map_.size());
	PackedByteArray places, faces;
	places.resize(n * 12);
	faces.resize(n * 8);  // each: the normal, then a tangent (none: as Godot stores it)
	float *p = reinterpret_cast<float *>(places.ptrw());
	uint16_t *q = reinterpret_cast<uint16_t *>(faces.ptrw());
	for (int64_t i = 0; i < n; i++) {
		const Vector3 &v = own[size_t(map_[size_t(i)])];
		p[i * 3] = v.x;
		p[i * 3 + 1] = v.y;
		p[i * 3 + 2] = v.z;
		const Vector2 o = (facing_[size_t(map_[size_t(i)])] * turned_).octahedron_encode();
		q[i * 4] = uint16_t(std::clamp(o.x * 65535.0f, 0.0f, 65535.0f));
		q[i * 4 + 1] = uint16_t(std::clamp(o.y * 65535.0f, 0.0f, 65535.0f));
		q[i * 4 + 2] = 0x7FFF;
		q[i * 4 + 3] = 0x8000;
	}
	RenderingServer *server = RenderingServer::get_singleton();
	server->mesh_surface_update_vertex_region(mesh, 0, 0, places);
	server->mesh_surface_update_vertex_region(mesh, 0, int32_t(n * 12), faces);
	return true;
}

PackedVector3Array D3Cloth::points() const {
	PackedVector3Array out;
	for (const Vector3 &p : x_) {
		out.push_back(p);
	}
	return out;
}

void D3Cloth::_bind_methods() {
	ClassDB::bind_method(D_METHOD("setup", "part", "settings"), &D3Cloth::setup);
	ClassDB::bind_method(D_METHOD("step", "delta", "skeleton", "skin", "at", "wind", "mesh"), &D3Cloth::step);
	ClassDB::bind_method(D_METHOD("reset"), &D3Cloth::reset);
	ClassDB::bind_method(D_METHOD("points"), &D3Cloth::points);
}

}  // namespace godot
