// D3WalkGrid: the walk map's squares from the scenes' navigation grids (viewer/walk_map.gd build), in C++
// for speed: a large world has over half a million squares, which took the script about 2.5 s.
//
//   var r: Dictionary = D3WalkGrid.new().build([[scene transform, scene_navigation dictionary], ...], 2.5)
//   # r: square, heights {Vector2i: float}, walls {Vector2i: true}, and when anything is walkable region
//   # (Rect2i), component {Vector2i: area}, sizes (PackedInt32Array), largest (int)
//
// The dictionaries hold their keys in the order the script's build gives them, so the areas are numbered
// alike.
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>

namespace godot {

class D3WalkGrid : public RefCounted {
	GDCLASS(D3WalkGrid, RefCounted)

public:
	Dictionary build(const Array &scenes, double square) const;

protected:
	static void _bind_methods();
};

}  // namespace godot
