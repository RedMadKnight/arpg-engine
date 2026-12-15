#include "d3_walk_grid.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/rect2i.hpp>
#include <godot_cpp/variant/transform3d.hpp>
#include <godot_cpp/variant/vector2i.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <climits>
#include <cmath>
#include <cstdint>
#include <algorithm>
#include <vector>

using namespace godot;

namespace {

constexpr int32_t WALK = 1;  // navigation flag bit 0
constexpr int32_t PROJECTILE = 1 << 10;  // bit 10, missiles pass

inline int64_t key_of(int64_t x, int64_t y) {
	return (x << 32) ^ (y & 0xffffffffLL);
}

// Square -> a number (or -1): open addressing, linear probing; std::unordered_map took most of the time.
class SquareMap {
public:
	explicit SquareMap(size_t expected) {
		size_t n = 16;
		while (n < expected * 2) {
			n <<= 1;
		}
		keys_.assign(n, 0);
		values_.assign(n, -1);
		mask_ = n - 1;
	}
	int32_t get(int64_t k) const {
		for (size_t i = slot(k);; i = (i + 1) & mask_) {
			if (values_[i] < 0 || keys_[i] == k) {
				return values_[i];
			}
		}
	}
	// the value kept for k: `value` when it had none
	int32_t put(int64_t k, int32_t value) {
		if ((count_ + 1) * 2 > keys_.size()) {
			grow();
		}
		for (size_t i = slot(k);; i = (i + 1) & mask_) {
			if (values_[i] < 0) {
				keys_[i] = k;
				values_[i] = value;
				count_++;
				return value;
			}
			if (keys_[i] == k) {
				return values_[i];
			}
		}
	}

private:
	size_t slot(int64_t k) const {
		return size_t((uint64_t(k) * 0x9E3779B97F4A7C15ULL) >> 20) & mask_;
	}
	void grow() {
		std::vector<int64_t> keys;
		std::vector<int32_t> values;
		keys.swap(keys_);
		values.swap(values_);
		keys_.assign(keys.size() * 2, 0);
		values_.assign(keys.size() * 2, -1);
		mask_ = keys_.size() - 1;
		count_ = 0;
		for (size_t i = 0; i < keys.size(); i++) {
			if (values[i] >= 0) {
				put(keys[i], values[i]);
			}
		}
	}
	std::vector<int64_t> keys_;
	std::vector<int32_t> values_;
	size_t mask_ = 0, count_ = 0;
};

}  // namespace

Dictionary D3WalkGrid::build(const Array &scenes, double square) const {
	std::vector<Vector2i> keys;  // walkable squares, in the order first seen
	std::vector<double> tops;
	size_t cells = 0;
	for (int64_t s = 0; s < scenes.size(); s++) {
		const Dictionary nav = Array(scenes[s])[1];
		cells += size_t(std::max<int64_t>(0, int64_t(nav.get("width", 0)) * int64_t(nav.get("height", 0))));
	}
	SquareMap index(cells / 2 + 16);  // square -> its place in keys
	std::vector<Vector2i> wall_keys;  // in the order first seen
	SquareMap wall_set(64), flies(64);  // 1: in the set
	for (int64_t s = 0; s < scenes.size(); s++) {
		const Array pair = scenes[s];
		const Transform3D xf = pair[0];
		const Dictionary nav = pair[1];
		const int64_t w = int64_t(nav.get("width", 0));
		const int64_t h = int64_t(nav.get("height", 0));
		const PackedInt32Array flags = nav.get("flags", PackedInt32Array());
		const PackedFloat32Array zs = nav.get("heights", PackedFloat32Array());
		square = double(nav.get("square", square));
		if (flags.size() != w * h || zs.size() < w * h) {
			continue;
		}
		const int32_t *f = flags.ptr();
		const float *z = zs.ptr();
		for (int64_t y = 0; y < h; y++) {
			for (int64_t x = 0; x < w; x++) {
				const int64_t i = y * w + x;
				const Vector3 p = xf.xform(Vector3(real_t((x + 0.5) * square), real_t((y + 0.5) * square), z[i]));
				const Vector2i key(int32_t(std::floor(double(p.x) / square)), int32_t(std::floor(double(p.y) / square)));
				const int64_t k = key_of(key.x, key.y);
				if ((f[i] & (WALK | PROJECTILE)) == 0) {
					if (wall_set.get(k) < 0) {
						wall_set.put(k, 1);
						wall_keys.push_back(key);
					}
					continue;
				}
				if (f[i] & PROJECTILE) {
					flies.put(k, 1);
				}
				if ((f[i] & WALK) == 0) {
					continue;
				}
				const int32_t at = index.put(k, int32_t(keys.size()));
				if (at == int32_t(keys.size())) {
					keys.push_back(key);
					tops.push_back(double(p.z));
				} else if (double(p.z) > tops[at]) {
					tops[at] = double(p.z);
				}
			}
		}
	}
	Dictionary out;
	out["square"] = square;
	Dictionary heights;
	for (size_t i = 0; i < keys.size(); i++) {
		heights[keys[i]] = tops[i];
	}
	out["heights"] = heights;
	Dictionary walls;  // a square one scene walls and another lets missiles over, or walks, is open
	for (const Vector2i &key : wall_keys) {
		const int64_t k = key_of(key.x, key.y);
		if (flies.get(k) < 0 && index.get(k) < 0) {
			walls[key] = true;
		}
	}
	out["walls"] = walls;
	if (keys.empty()) {
		return out;
	}
	Vector2i lo(INT_MAX, INT_MAX), hi(INT_MIN, INT_MIN);
	for (const Vector2i &key : keys) {
		lo = Vector2i(std::min(lo.x, key.x), std::min(lo.y, key.y));
		hi = Vector2i(std::max(hi.x, key.x), std::max(hi.y, key.y));
	}
	out["region"] = Rect2i(lo, hi - lo + Vector2i(1, 1));
	// the connected areas (steps to the four side neighbours), numbered as walk_map.gd's _label_areas does
	std::vector<int32_t> area(keys.size(), -1);
	std::vector<size_t> labelled;  // the order the squares get their number
	labelled.reserve(keys.size());
	PackedInt32Array sizes;
	int64_t largest = -1;
	const Vector2i steps[4] = { Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1) };
	std::vector<size_t> todo;
	for (size_t start = 0; start < keys.size(); start++) {
		if (area[start] >= 0) {
			continue;
		}
		const int32_t id = int32_t(sizes.size());
		int32_t count = 0;
		todo.assign(1, start);
		area[start] = id;
		labelled.push_back(start);
		while (!todo.empty()) {
			const size_t c = todo.back();
			todo.pop_back();
			count++;
			for (const Vector2i &d : steps) {
				const Vector2i n = keys[c] + d;
				const int32_t at = index.get(key_of(n.x, n.y));
				if (at >= 0 && area[at] < 0) {
					area[at] = id;
					labelled.push_back(size_t(at));
					todo.push_back(size_t(at));
				}
			}
		}
		sizes.push_back(count);
		if (largest < 0 || count > sizes[largest]) {
			largest = id;
		}
	}
	Dictionary component;
	for (size_t i : labelled) {
		component[keys[i]] = area[i];
	}
	out["component"] = component;
	out["sizes"] = sizes;
	out["largest"] = largest;
	return out;
}

void D3WalkGrid::_bind_methods() {
	ClassDB::bind_method(D_METHOD("build", "scenes", "square"), &D3WalkGrid::build);
}
