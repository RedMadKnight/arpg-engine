// D3Ragdoll: the joints of a falling body (viewer/physics.gd _solve) worked out in C++ for speed: in the
// script one body's took up to a millisecond a step, the fights' greatest cost.
//
//   D3Ragdoll.new().solve(group, dt)   # group: physics.gd's {sk, bodies, by_bone, joints, to_game, iterations}
//
// The same steps as the script's, in its order, on the same dictionaries: the bodies' "at", "turn", "v",
// "spin", "resting" (and "dx", "dturn" cleared) and the joints' "pull" and "broken" are written back.
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>

namespace godot {

class D3Ragdoll : public RefCounted {
	GDCLASS(D3Ragdoll, RefCounted)

public:
	void solve(const Dictionary &group, double dt) const;

protected:
	static void _bind_methods();
};

}  // namespace godot
