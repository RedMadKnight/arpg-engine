// Level layout (ported from d3sno's world.py): .scn scenes (beyond navigation), .mrk marker sets,
// .wrl worlds, and lay_out_world, which places every marker of a static world.
//
// A world lists scene entries (a scene handle, a rotation and the scene's minimum corner); a scene
// names its appearance (the terrain mesh), its collision mesh and its marker sets; a marker set
// holds markers (an actor, a light, a sub-scene slot, ...) in scene coordinates.
//
// A file d3sno refuses (a FormatError) is refused here too: the parse functions return false.
#pragma once

#include "tags.h"

#include <cstddef>
#include <cstdint>
#include <map>
#include <string>
#include <utility>
#include <vector>

namespace d3 {

const int SCENE_GROUP = 33;
const int MARKER_SET_GROUP = 24;
const uint32_t MARKER_ACTOR = 0;
const uint32_t MARKER_LIGHT = 1;
const uint32_t MARKER_SUB_SCENE = 16;

// An AABB as the game stores it (d3sno Q380): its centre, then its half extent on each axis.
struct Bounds {
	float centre[3] = { 0, 0, 0 }, half_extent[3] = { 0, 0, 0 };
};

struct SceneInfo {
	Bounds bounds, marker_bounds;
	std::vector<uint32_t> exclusions, inclusions, marker_sets;
	uint32_t look_hash = 0;
	bool has_xp_density = false;  // Switch only
	float xp_density = 0;
	int32_t appearance = -1;
	int32_t collision_mesh = -1;
	std::vector<std::string> warnings;
};

struct Marker {
	uint32_t name_hash = 0;
	uint32_t type = 0;
	float rotation[4] = { 0, 0, 0, 1 };  // x, y, z, w
	float position[3] = { 0, 0, 0 };
	int32_t group = 0;
	int32_t handle = -1;
	std::vector<TagRecord> tags;  // read leniently: up to the first record that cannot be read
	std::string tag_error;
	std::vector<std::pair<uint32_t, uint32_t>> links;
	float scale() const;  // tag 0x80000 when a float, else 1
};

struct MarkerSet {
	std::vector<Marker> markers;
	std::vector<std::vector<float>> circles;  // no-spawn circles, 3 floats each
	Bounds bounds;
	uint32_t flags = 0;
	int32_t label = 0;  // -1: always active
	std::vector<uint16_t> special_indices;
	bool always_active() const { return label == -1; }
};

struct SceneEntry {
	int32_t group = 0;
	uint32_t handle = 0;
	float rotation[4] = { 0, 0, 0, 1 };
	float position[3] = { 0, 0, 0 };  // the scene's minimum corner
	int32_t level_areas[4] = { 0, 0, 0, 0 };
	int32_t cluster_id = 0;
};

struct WorldFile {
	uint32_t is_generated = 0;
	bool has_server = false;
	size_t generator_count = 0;
	std::vector<std::vector<SceneEntry>> scene_lists;
	std::vector<uint32_t> marker_sets;
	int32_t skybox_word = -1, music = -1, ambient = -1, reverb = -1, weather = -1;
	int32_t script = -1, seed = 0;
	std::vector<std::string> warnings;
	std::vector<SceneEntry> scene_entries() const;
};

struct PlacedMarker {
	Marker marker;
	uint32_t marker_set = 0;
	bool in_scene = false;  // false for a set on the world itself
	SceneEntry scene;
	double position[3] = { 0, 0, 0 };
	double rotation[4] = { 0, 0, 0, 1 };
	bool conditional = false;
};

struct WorldLayout {
	std::vector<PlacedMarker> markers;
	size_t sub_scene_slots = 0;
	std::vector<uint32_t> missing_scenes, missing_marker_sets;
};

bool parse_scene_info(const uint8_t *data, size_t size, const std::string &build, SceneInfo &out, std::string *error);
bool parse_marker_set(const uint8_t *data, size_t size, const std::string &build, MarkerSet &out, std::string *error);
bool parse_world(const uint8_t *data, size_t size, const std::string &build, WorldFile &out, std::string *error);

// d3sno's lay_out_world without active labels (every set is made; a labelled one is conditional).
// Both maps are keyed by handle; a missing scene or set is listed, not an error.
WorldLayout lay_out_world(const WorldFile &world, const std::map<uint32_t, SceneInfo> &scenes,
		const std::map<uint32_t, MarkerSet> &sets);

}  // namespace d3
