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
#include <set>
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
	// dwFlags (SceneDefinition 0x0C; bit 1 "disable distribution spawning": no exact, rift elite or XP
	// density packs, braki2 229)
	uint32_t flags = 0;
	bool has_xp_density = false;  // Switch only
	float xp_density = 0;
	// its navigation's spawnable node count per level area slot (tNavMeshData.arNumNodesForDistByLevelArea,
	// SceneDefinition 0x70: d3sno cov_layouts NavMeshDef 0x30 at 0x40; braki2 130)
	int32_t dist_nodes[4] = { 0, 0, 0, 0 };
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
	// its scene specification's music (.mus), ambience (.ams) and reverb (d3sno cov_layouts
	// SceneSpecification snoMusic 0x34, snoAmbient 0x38, snoReverb 0x3c, at chunk 0x24; braki 67). Not
	// read on ps3 (its chunk is 16 bytes shorter; the places were not checked).
	int32_t music = -1, ambient = -1, reverb = -1;
	// the worlds before and after this scene's, for its portals that name none of their own (World To
	// Choose 2 and 3): the world, the entrance's number there and its level area (chunk 0x40 and 0x4c;
	// -1 none; not read on ps3)
	int32_t previous[3] = { -1, -1, -1 }, next[3] = { -1, -1, -1 };
};

// d3sno 0.32 (stage 32): a generated world's generator. Tiles: the exits as bits (1 N, 2 S, 4 E, 8 W),
// tile set, scene handle, weight, tags, cluster id and custom cells; commands by name, type and tags,
// each with its parent (-1 none); the generator's own tags.
struct CustomCell {
	int32_t enabled = 0, tile_type = 0, tile_set = 0, scene = 0, height = 0;
	int32_t exit_heights[4] = { 0, 0, 0, 0 };
};

struct DrlgTile {
	int32_t exits = 0, tile_set = 0, scene = 0, weight = 0;
	std::vector<TagRecord> tags;
	int32_t custom_kind = 0, size_x = 0, size_y = 0, anchor[2] = { 0, 0 };
	std::vector<CustomCell> cells;
	int32_t cluster_id = -1;
};

struct DrlgCommand {
	std::string name;
	int32_t kind = 0;
	std::vector<TagRecord> tags;
};

struct Generator {
	std::vector<DrlgTile> tiles;
	std::vector<DrlgCommand> commands;
	std::vector<int32_t> parents;
	std::vector<TagRecord> tags;
};

// d3sno 0.47 (scene clusters, D3_opis 72): the server block's cluster records. A cluster's groups each
// fill `count` of its sub-scene slots from their weighted scene entries when their condition (a
// Condition handle, -1 none) holds; the default group fills the rest. A label picks one labelled
// marker set of the chosen scene (-1: none).
struct SubSceneLabel {
	int32_t label = -1, weight = 0;
};

struct SubSceneEntry {
	int32_t scene = -1, weight = 0;
	std::vector<SubSceneLabel> labels;
};

struct SubSceneGroup {
	int32_t condition = -1, count = 0;
	std::vector<SubSceneEntry> entries;
};

struct SceneCluster {
	std::string name;
	int32_t id = -1;
	std::vector<SubSceneGroup> groups;
	SubSceneGroup default_group;
};

// The server block's label rules (d3sno cov_layouts LabelRuleSet, LabelRule, LabelCondition, LabelEntry):
// each rule picks `choose` of its entries, the labels of the marker sets it switches on.
struct LabelEntry {
	int32_t label = -1, flags = 0;
	float weight = 0;
	int32_t count_min = 0, count_max = 0;
};

struct LabelRule {
	std::string name;
	int32_t condition = 0, condition_flags = 0;
	int32_t params[4] = { 0, 0, 0, 0 };
	int32_t choose = 0;
	std::vector<LabelEntry> entries;
};

struct WorldFile {
	std::vector<SceneCluster> clusters;
	std::vector<LabelRule> label_rules;
	bool label_rules_read = false;
	uint32_t is_generated = 0;
	bool has_server = false;
	size_t generator_count = 0;
	std::vector<Generator> generators;
	std::vector<std::vector<SceneEntry>> scene_lists;
	std::vector<uint32_t> marker_sets;
	int32_t irradiance = -1, irradiance_dead = -1;  // tEnvironment.snoIrradianceTex, snoIrradianceTexDead (+0xA4, +0xA8)
	uint32_t sky_colour = 0;  // tEnvironment.rgbaSkyColor (+0x60): what is behind the scenes
	int32_t skybox_word = -1, music = -1, ambient = -1, reverb = -1, weather = -1;
	// its Environment's snoIntroMusic (+0x2C) and flIntroMusicCooldownSecsMin/Max (+0x30, +0x34)
	int32_t intro_music = -1;
	float intro_cooldown[2] = { 0, 0 };
	float far_plane_cap = 0;  // its Environment's flFarPlaneCap (Environment +0x4C; braki2 326)
	int32_t script = -1, seed = 0;
	std::vector<int32_t> weathers;  // ptServerData.arWeatherSNOs (+0x88): a generated world has one of them
	std::vector<std::string> warnings;
	std::vector<SceneEntry> scene_entries() const;
};

struct PlacedMarker {
	Marker marker;
	uint32_t marker_set = 0;
	bool in_scene = false;  // false for a set on the world itself
	size_t entry = 0;       // the scene entry's place in the world's lists (in_scene)
	SceneEntry scene;
	double position[3] = { 0, 0, 0 };
	double rotation[4] = { 0, 0, 0, 1 };
	bool conditional = false;
	int32_t label = -1;  // its set's label (-1: always active)
};

struct WorldLayout {
	std::vector<PlacedMarker> markers;
	size_t sub_scene_slots = 0;
	std::vector<uint32_t> missing_scenes, missing_marker_sets;
};

// A sub-scene slot filled (fill_sub_scenes): the scene placed at the slot (its minimum corner at the
// slot's point, the slot's rotation, the slot's scene's level areas) and the label of its marker set
// switched on (-1: none).
struct SubSceneFill {
	SceneEntry entry;
	size_t parent = 0;  // the place of the scene entry whose slot it fills
	int32_t label = -1;
};

// The labels switched on in each scene entry, by its place in the world's lists.
typedef std::vector<std::set<int32_t>> SceneLabels;

// What the label rules are run with (braki2 _opis_label_rules): the game's seed for the world, the
// adventure mode, the labels its open bounties need here, the labels on in the game's other worlds.
struct LabelGame {
	uint32_t seed = 0;
	bool open_world = false;
	std::set<int32_t> required, elsewhere;
	// The scenes they need here: each {scene handle, required label or -1} (the clusters' picks).
	std::vector<std::pair<int32_t, int32_t>> scenes;
	int attempts = 4;  // a fixed world is built with the last one's labels; a generated one is laid out anew
};

// Runs a world's label rules in their order over its scenes (`potential`: the labels of each scene's
// marker sets; `places`: x, y). A rule takes all its entries, or `choose` of them by weight without
// repeats; an entry puts its label on every scene that has it (flag 1), or on count_min..count_max of
// them at random or the farthest from those the rule chose before (flag 2), without those (flag 8); an
// entry that must spawn (flag 4) and cannot fails the attempt. `failed` says the last attempt did.
SceneLabels run_label_rules(const std::vector<LabelRule> &rules, const std::vector<std::vector<int32_t>> &potential,
		const std::vector<std::pair<double, double>> &places, const LabelGame &game, bool &failed);

// d3sno's fill_sub_scenes (D3_opis 72, SC7): the slots of `layout` grouped by their scene entry's
// cluster, each cluster with its own xorshift32 source from `seed`, the groups whose condition is -1 or
// in `conditions` picking `count` scenes each by weight (no entry twice while others are left), the
// default group the rest, the picks shuffled onto the slots, a label picked by weight. Slots with no
// cluster (or no scene to pick) are left out. `needed`: the scenes open bounties need in this world with
// their labels (-1: none; braki2 _opis_label_rules section 6): before a group's weighted pick its first
// entry with such a scene (whose labels have the needed one) is taken outright and gets that label.
std::vector<SubSceneFill> fill_sub_scenes(const WorldFile &world, const WorldLayout &layout, uint32_t seed,
		const std::vector<int32_t> &conditions, const std::vector<std::pair<int32_t, int32_t>> &needed = {});

bool parse_scene_info(const uint8_t *data, size_t size, const std::string &build, SceneInfo &out, std::string *error);
bool parse_marker_set(const uint8_t *data, size_t size, const std::string &build, MarkerSet &out, std::string *error);
bool parse_world(const uint8_t *data, size_t size, const std::string &build, WorldFile &out, std::string *error);

// d3sno's lay_out_world. Without `labels` every set is made, a labelled one conditional; with them a
// scene's labelled set is made only where its label is on (a set on the world itself always).
// Both maps are keyed by handle; a missing scene or set is listed, not an error.
WorldLayout lay_out_world(const WorldFile &world, const std::map<uint32_t, SceneInfo> &scenes,
		const std::map<uint32_t, MarkerSet> &sets, const SceneLabels *labels = nullptr);

}  // namespace d3
