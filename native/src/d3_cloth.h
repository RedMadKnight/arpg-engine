// D3Cloth: a cloth part of an appearance (a cape, a robe's skirt, a banner) moved by its own points and
// constraints, as its files give them (.app cloth record, .clt settings).
//
//   var c := D3Cloth.new()
//   c.setup(part["cloth"], cloth_info)            # D3Game.appearance_info's part, D3Game.cloth_info
//   c.step(delta, skeleton, skin, mesh_transform, wind, mesh_rid)   # moves it, writes the mesh's vertices
//
// Points are kept in world space; the stapled ones follow their bones, the others fall, blow and are held
// by the distance and bending constraints (position based, 60 steps a second). Ours: a free point stays
// within REACH of its way from its staple of where the skeleton alone would put it, and does not go far
// behind it (the body), in place of the game's collision with the body's spheres.
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/classes/skeleton3d.hpp>
#include <godot_cpp/classes/skin.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/transform3d.hpp>

#include <vector>

namespace godot {

class D3Cloth : public RefCounted {
	GDCLASS(D3Cloth, RefCounted)

public:
	bool setup(const Dictionary &part, const Dictionary &settings);
	// `at`: the mesh's place in the world; its vertices are written in that space. False when nothing moved.
	bool step(double dt, Skeleton3D *skeleton, const Ref<Skin> &skin, const Transform3D &at, const Vector3 &wind, const RID &mesh);
	void reset() { placed_ = false; }
	PackedVector3Array points() const;

protected:
	static void _bind_methods();

private:
	struct Link {
		int a, b;
		float rest, stiffness;
	};
	void aim(Skeleton3D *skeleton, const Ref<Skin> &skin, const Transform3D &at);
	void solve(float dt, const Vector3 &wind, float scale);
	void normals_of(const std::vector<Vector3> &p, std::vector<Vector3> &out) const;

	std::vector<Vector3> rest_, x_, before_, goal_, facing_;
	std::vector<float> free_, way_;  // 1: free, 0: stapled; the way along the cloth from its staple
	std::vector<int> bones_;         // three a point
	std::vector<float> weights_;
	std::vector<int> faces_, map_;
	std::vector<Link> links_;
	Vector3 owner_;
	float from_parent_ = 0, damping_ = 0, lift_ = 0, wind_ = 1, turned_ = 1;
	Vector3 local_wind_;
	double left_ = 0, time_ = 0;
	bool placed_ = false;
};

}  // namespace godot
