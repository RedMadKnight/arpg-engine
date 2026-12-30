#include "d3_ragdoll.h"

#include <godot_cpp/classes/skeleton3d.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/array.hpp>

#include <algorithm>
#include <cmath>
#include <unordered_map>
#include <vector>

using namespace godot;

namespace {

constexpr double SKIN = 0.1;  // physics.gd SKIN

struct Body {
	Dictionary from;
	int bone = 0;
	Transform3D to_skeleton;
	Vector3 at, v, spin, centre, dx, dturn;
	Basis turn, basis0, to_game, from_game;
	double mass = 1, reach = 1, low = 0, floor_z = 0;
	bool has_floor = false, resting = false, done = false;
};

// One end of a joint: the body of its bone (-1: none), or where the skeleton holds the bone.
struct End {
	int body = -1;
	int bone_index = 0;
	bool held = false;  // no body that moves: none, or down for good
	Transform3D bone;   // of a bone without a body, in game space
	Basis bone_turn;
};

struct Joint {
	Dictionary from;
	End a, b;
	Vector3 anchor_a, anchor_b, axis, perp;
	Basis frame_a, frame_b, rel0;
	int type = 0;
	double cone = 0, twist_low = 0, twist_high = 0, hinge_low = 0, hinge_high = 0, friction = 0, strength = 0;
	double pull = 0;
	bool broken = false;
};

}  // namespace

struct D3Ragdoll::Solver {
	std::vector<Body> bodies;
	std::vector<Joint> joints;
	std::unordered_map<int, int> by_bone;
	Transform3D to_game;
	int passes = 1;
	bool read = false;

	void read_once(const Dictionary &group);
	void read_now(const Dictionary &group);

	Body *moving(const End &e) { return e.held ? nullptr : &bodies[e.body]; }

	Vector3 anchor(const End &e, const Vector3 &local) const {
		if (e.body < 0) {
			return e.bone.xform(local);
		}
		const Body &b = bodies[e.body];
		return b.at + b.to_game.xform((b.turn * b.basis0).xform(local - b.centre));
	}

	Basis orient(const End &e) const {
		if (e.body < 0) {
			return e.bone_turn;
		}
		const Body &b = bodies[e.body];
		return (b.to_game * (b.turn * b.basis0)).orthonormalized();
	}

	static double inv_mass(const Body *b) { return b ? 1.0 / b->mass : 0.0; }
	static double inv_turn(const Body *b) { return b ? 1.0 / (b->mass * b->reach * b->reach) : 0.0; }

	static void shift(Body *b, const Vector3 &dx, const Vector3 &rot) {
		if (!b) {
			return;
		}
		b->at += dx;
		b->dx += dx;
		const double angle = rot.length();
		if (angle > 0.000001) {
			const Vector3 way = b->from_game.xform(rot).normalized();
			if (way.length_squared() < 0.5) {
				return;  // too small a turn to have an axis
			}
			b->turn = (Basis(way, angle) * b->turn).orthonormalized();
			b->dturn += way * angle;
		}
	}

	static double turn_apart(Body *a, Body *b, const Vector3 &rot) {
		const double wa = inv_turn(a), wb = inv_turn(b);
		if (wa + wb <= 0.0) {
			return 0.0;
		}
		shift(a, Vector3(), -rot * wa / (wa + wb));
		shift(b, Vector3(), rot * wb / (wa + wb));
		return rot.length() / (wa + wb);
	}

	static Vector3 rotation_between(const Basis &from, const Basis &to) {
		const Quaternion q((to * from.inverse()).orthonormalized());
		double angle = q.get_angle();
		if (angle < 0.000001) {
			return Vector3();
		}
		if (angle > Math_PI) {
			angle -= Math_TAU;
		}
		return q.get_axis() * angle;
	}

	void limit_twist(const Joint &j, Body *a, Body *b, double low, double high) {
		if (low > high) {
			return;
		}
		const Basis ja = orient(j.a) * j.frame_a, jb = orient(j.b) * j.frame_b;
		const Vector3 axis = ja.xform(j.axis);
		Vector3 pb = jb.xform(j.perp);
		pb = (pb - axis * axis.dot(pb)).normalized();
		const Vector3 pa = ja.xform(j.perp);
		const double angle = std::atan2(double(axis.dot(pa.cross(pb))), double(pa.dot(pb)));
		const double held = std::min(std::max(angle, low), high);
		if (std::fabs(angle - held) > 0.0001) {
			turn_apart(a, b, axis * (held - angle));
		}
	}

	void pass(Joint &j) {
		Body *a = moving(j.a), *b = moving(j.b);
		if (!a && !b) {
			return;
		}
		const Vector3 pa = anchor(j.a, j.anchor_a), pb = anchor(j.b, j.anchor_b);
		const Vector3 d = pb - pa;
		const double gap = d.length();
		if (gap > 0.0001) {  // the two anchors together
			const Vector3 n = d / gap;
			const Vector3 ra = a ? pa - a->at : Vector3(), rb = b ? pb - b->at : Vector3();
			const double w = inv_mass(a) + inv_turn(a) * ra.cross(n).length_squared()
					+ inv_mass(b) + inv_turn(b) * rb.cross(n).length_squared();
			if (w > 0.0) {
				const Vector3 push = n * (gap / w);
				shift(a, push * inv_mass(a), ra.cross(push) * inv_turn(a));
				shift(b, -push * inv_mass(b), -rb.cross(push) * inv_turn(b));
				j.pull += gap / w;
			}
		}
		const Basis turn_a = orient(j.a), turn_b = orient(j.b);
		const Vector3 ta = (turn_a * j.frame_a).xform(j.axis), tb = (turn_b * j.frame_b).xform(j.axis);
		const double swing = std::acos(std::min(std::max(double(ta.dot(tb)), -1.0), 1.0));
		const Vector3 about = tb.cross(ta);
		switch (j.type) {
			case 3:
			case 4:  // weld, breakable: as they stood
				j.pull += turn_apart(a, b, rotation_between(turn_b, turn_a * j.rel0)) / (a ? a->reach : b->reach);
				break;
			case 1:  // ragdoll: within the cone, then the twist
				if (swing > j.cone && about.length() > 0.000001) {
					turn_apart(a, b, about.normalized() * (swing - j.cone));
				}
				limit_twist(j, a, b, j.twist_low, j.twist_high);
				break;
			case 0:  // hinge: on its axis, between its limits
				if (about.length() > 0.000001) {
					turn_apart(a, b, about.normalized() * swing);
				}
				limit_twist(j, a, b, j.hinge_low, j.hinge_high);
				break;
			default:
				break;
		}
	}
};

D3Ragdoll::D3Ragdoll() : kept(std::make_unique<Solver>()) {}
D3Ragdoll::~D3Ragdoll() = default;

// What stays as it is while the body falls.
void D3Ragdoll::Solver::read_once(const Dictionary &group) {
	if (read) {
		return;
	}
	read = true;
	to_game = group["to_game"];
	passes = int(group["iterations"]);
	const Array all = group["bodies"];
	bodies.reserve(all.size());
	for (int64_t i = 0; i < all.size(); i++) {
		Body b;
		b.from = all[i];
		const Dictionary &d = b.from;
		b.bone = d["bone"];
		b.centre = d["centre"];
		b.basis0 = d["basis0"];
		b.to_game = Transform3D(d["to_game"]).basis;
		b.to_skeleton = d["from_game"];
		b.from_game = b.to_skeleton.basis;
		b.mass = d["mass"];
		b.reach = d["reach"];
		b.low = d["low"];
		by_bone[b.bone] = int(bodies.size());
		bodies.push_back(b);
	}
	auto end = [&](int bone) {
		End e;
		auto it = by_bone.find(bone);
		e.bone_index = bone;
		e.body = it != by_bone.end() ? it->second : -1;
		return e;
	};
	const Array joints = group["joints"];
	this->joints.reserve(joints.size());
	for (int64_t i = 0; i < joints.size(); i++) {
		Joint j;
		j.from = joints[i];
		const Dictionary &d = j.from;
		if (bool(d.get("broken", false))) {
			continue;
		}
		j.a = end(int(d["a"]));
		j.b = end(int(d["b"]));
		j.anchor_a = d["anchor_a"];
		j.anchor_b = d["anchor_b"];
		j.frame_a = d["frame_a"];
		j.frame_b = d["frame_b"];
		j.axis = d.get("axis", Vector3(1, 0, 0));
		j.perp = d["perp"];
		j.rel0 = d["rel0"];
		j.type = int(d["type"]);
		j.cone = d.get("cone", 0.0);
		j.twist_low = d.get("twist_low", 0.0);
		j.twist_high = d.get("twist_high", 0.0);
		j.hinge_low = d.get("hinge_low", 0.0);
		j.hinge_high = d.get("hinge_high", 0.0);
		j.friction = d.get("friction", 0.0);
		j.strength = d.get("strength", 0.0);
		this->joints.push_back(j);
	}
}

// What the script's steps, a blast or ground giving way changed since.
void D3Ragdoll::Solver::read_now(const Dictionary &group) {
	for (Body &b : bodies) {
		const Dictionary &d = b.from;
		b.done = d.get("done", false);
		b.at = d["at"];
		b.turn = d["turn"];
		if (b.done) {
			continue;  // (it only holds the others)
		}
		b.v = d["v"];
		b.spin = d["spin"];
		b.dx = d["dx"];
		b.dturn = d["dturn"];
		b.resting = d["resting"];
		b.has_floor = d.has("floor_z");
		if (b.has_floor) {
			b.floor_z = d["floor_z"];
		}
	}
	// (its creature may be freed since: validated)
	Skeleton3D *sk = Object::cast_to<Skeleton3D>(group["sk"].get_validated_object());
	for (Joint &j : joints) {
		j.pull = 0;
		for (End *e : { &j.a, &j.b }) {
			if (e->body >= 0) {
				e->held = bodies[e->body].done;
				continue;
			}
			e->held = true;
			e->bone = to_game * (sk ? sk->get_bone_global_pose(e->bone_index) : Transform3D());
			e->bone_turn = e->bone.basis.orthonormalized();
		}
	}
}

void D3Ragdoll::solve(const Dictionary &group, double dt) {
	Solver &s = *kept;
	s.read_once(group);
	s.read_now(group);
	for (int n = 0; n < s.passes; n++) {
		for (Joint &j : s.joints) {
			s.pass(j);
		}
		if (n == 0) {
			for (Joint &j : s.joints) {
				if (j.type == 4 && j.pull / dt > j.strength) {
					j.broken = true;  // pulled harder than it holds
				}
			}
		}
	}
	// the speeds: what the joints moved, and their friction
	for (Body &b : s.bodies) {
		if (b.done) {
			continue;
		}
		if (b.dx.length_squared() > 0.0 || b.dturn.length_squared() > 0.0) {
			b.v += b.dx / dt;
			b.spin += b.dturn / dt;
			if (b.has_floor && b.at.z - b.low < b.floor_z) {
				b.at.z = b.floor_z + b.low + SKIN * 0.5;
				b.v.z = std::max(b.v.z, real_t(0));
			}
			if (b.resting && b.dx.length() > 0.01) {
				b.resting = false;  // a joint pulls it on
			}
		}
	}
	for (Joint &j : s.joints) {
		if (j.broken) {
			continue;
		}
		Body *a = s.moving(j.a), *b = s.moving(j.b);
		const double wa = Solver::inv_turn(a), wb = Solver::inv_turn(b);
		if (wa + wb <= 0.0) {
			continue;
		}
		const Vector3 rel = (b ? b->spin : Vector3()) - (a ? a->spin : Vector3());
		const double slow = std::min(std::max(j.friction * dt, 0.0), 0.5);
		if (a) {
			a->spin += rel * slow * wa / (wa + wb);
		}
		if (b) {
			b->spin -= rel * slow * wb / (wa + wb);
		}
	}
	for (Body &b : s.bodies) {
		if (b.done || !b.at.is_finite() || !b.v.is_finite() || !b.spin.is_finite() || !b.turn.is_finite()) {
			continue;  // (no numbers: it stays as it was)
		}
		b.from["at"] = b.at;
		b.from["turn"] = b.turn;
		b.from["v"] = b.v;
		b.from["spin"] = b.spin;
		b.from["resting"] = b.resting;
		b.from["dx"] = Vector3();
		b.from["dturn"] = Vector3();
	}
	for (Joint &j : s.joints) {
		j.from["pull"] = j.pull;
		if (j.broken) {
			j.from["broken"] = true;
		}
	}
	s.joints.erase(std::remove_if(s.joints.begin(), s.joints.end(), [](const Joint &j) { return j.broken; }), s.joints.end());
}

void D3Ragdoll::write(const Dictionary &group) {
	Skeleton3D *sk = Object::cast_to<Skeleton3D>(group["sk"].get_validated_object());
	if (!sk) {
		return;
	}
	Solver &s = *kept;
	s.read_once(group);
	std::unordered_map<int, Transform3D> now;
	for (Body &b : s.bodies) {  // (parents first, as they were let go)
		const Vector3 at = b.from["at"];
		const Basis turn = b.from["turn"];
		if (!at.is_finite() || !turn.is_finite()) {
			continue;  // no place: the bone stays as it is
		}
		const Basis basis = turn * b.basis0;
		const Transform3D world(basis, b.to_skeleton.xform(at) - basis.xform(b.centre));
		now[b.bone] = world;
		const int parent = sk->get_bone_parent(b.bone);
		Transform3D parent_world;
		if (parent >= 0) {
			auto it = now.find(parent);
			parent_world = it != now.end() ? it->second : sk->get_bone_global_pose(parent);
		}
		if (Math::is_zero_approx(parent_world.basis.determinant()) || Math::is_zero_approx(world.basis.determinant())) {
			continue;  // a part its animation has shrunk to nothing: not seen, and no turn to undo
		}
		const Transform3D local = parent_world.affine_inverse() * world;
		sk->set_bone_pose_position(b.bone, local.origin);
		sk->set_bone_pose_rotation(b.bone, local.basis.get_rotation_quaternion());
	}
}

void D3Ragdoll::_bind_methods() {
	ClassDB::bind_method(D_METHOD("solve", "group", "dt"), &D3Ragdoll::solve);
	ClassDB::bind_method(D_METHOD("write", "group"), &D3Ragdoll::write);
}
