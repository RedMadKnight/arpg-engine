// .phm collision meshes (ported from d3sno's collision.py): per mesh its bounds, vertices (stored
// relative to the mesh centre), the triangle table with neighbours, material and flags, and the
// tree over the triangles. On ps3 the triangles in use are those the tree's leaves hold, in leaf
// order; on Switch and x360 the whole table.
#pragma once

#include <cstddef>
#include <cstdint>
#include <string>
#include <vector>

namespace d3 {

const uint32_t COLLISION_GROUP = 61;  // PhysMesh\*.phm

struct CollisionTriangle {
	int32_t vertices[3];
	int32_t neighbours[3];  // -1 for none
	uint32_t material, flags;
};

struct CollisionMesh {
	float centre[3], half_extent[3], box_scale[3];
	int32_t tree_height = 0, triangle_count = 0;
	uint32_t flags = 0, material = 0;
	std::vector<float> rows;  // the stored vertex rows (x, y, z, w), relative to the centre
	std::vector<CollisionTriangle> triangles;  // in use
	size_t node_count = 0, table_count = 0;

	size_t vertex_count() const { return rows.size() / 4; }
	// A vertex in the scene's space: the stored row plus the centre (d3sno sums in doubles).
	double position(size_t vertex, int axis) const { return double(rows[vertex * 4 + axis]) + double(centre[axis]); }
};

struct CollisionFile {
	uint32_t flags = 0;
	std::vector<CollisionMesh> meshes;
	std::vector<std::string> warnings;
};

bool parse_collision(const uint8_t *data, size_t size, const std::string &build, CollisionFile &out, std::string *error);

}  // namespace d3
