// Lore entries (.lor, SNO group 59), tutorial tips (.tut, group 63) and cameras (.obs, "Observer",
// group 26): one small fixed record each, on Switch, X360 and PS3. The layouts and meanings come from
// a clean-room description of the game files (field names from d3sno's type tables).
//
// A lore entry's title and a tip's text are not in the files: they are found by the entry's name in a
// string list (Lore.stl, Tutorials.stl; label = hash33 of the name, a tip's title of name + "_title").
#pragma once

#include <cstddef>
#include <cstdint>
#include <string>

namespace d3 {

const int LORE_GROUP = 59, TUTORIAL_GROUP = 63, OBSERVER_GROUP = 26;

// LoreCategory
const int32_t LORE_QUEST = 0, LORE_WORLD = 1, LORE_PEOPLE = 2, LORE_BESTIARY = 3;

struct Lore {
	uint32_t flags = 0;          // bit 0 on bestiary and boss entries
	int32_t category = 0;
	int32_t xp_level = 0;        // the ExperienceLevel row its reading reward is sized by
	int32_t xp_tier = 0;         // which LoreRewardTier column (0 = the first)
	int32_t conversation = -1;   // group 12: its text and voice (a "Lore Book" conversation)
	uint32_t signature = 0xFFFFFFFF;  // label hash in LoreSignatures.stl, 0xFFFFFFFF none
};

// Tutorial flag bits
const uint32_t TUTORIAL_FREESTANDING = 1u << 0, TUTORIAL_ONCE_PER_ACCOUNT = 1u << 1,
		TUTORIAL_CLOSE_BUTTON = 1u << 2, TUTORIAL_RECURS_UNTIL_LEARNED = 1u << 3,
		TUTORIAL_CANNOT_BE_DISABLED = 1u << 4, TUTORIAL_CENTER_H = 1u << 6, TUTORIAL_CENTER_V = 1u << 7;

struct Tutorial {
	uint32_t flags = 0;
	int32_t fade_ticks = 0;      // shown this long before it fades by itself (0: until closed)
	int32_t recur_ticks = 0;     // may come again after this long when not learned (0: never)
	int32_t occurrences = 1;     // showings that make it learned (0: never learned)
	int32_t arrow = 0;           // the pointer's side (17..20 the sides, 21 none: which is which unknown)
	int32_t offset_x = 0, offset_y = 0;  // pixels from its anchor
};

struct Observer {
	bool orthographic = false;
	float ortho_height = 0;      // Switch only
	float fov = 0;               // vertical, radians
	float z_far = 0, z_near = 0;
	float max_vel_forward = 0;
	float yaw = 0, pitch = 0, distance = 0;  // yaw from +y towards +x, pitch above the horizon
	float camera_offset[3] = { 0, 0, 0 };    // = distance * (cos p sin y, cos p cos y, sin p)
	float look_at_offset[3] = { 0, 0, 0 };   // from the followed actor
	float mic_height = 0, mic_xy_offset = 0, mic_panning = 0, rolloff = 0, doppler = 0;
	float min_speed = 0, max_speed = 0, spring_magnitude = 0, spring_stiffness = 0, zoom_speed = 0;
	float orbit_slerp = 0, orbit_exp = 0, orbit_duration = 0;
	float orbit_center[3] = { 0, 0, 0 };
	float orbit_max_angle = 0;
	float shake_scale[3] = { 1, 1, 1 };       // per axis, for camera shakes on console
};

bool parse_lore(const uint8_t *data, size_t size, const std::string &build, Lore &out, std::string &error);
bool parse_tutorial(const uint8_t *data, size_t size, const std::string &build, Tutorial &out, std::string &error);
bool parse_observer(const uint8_t *data, size_t size, const std::string &build, Observer &out, std::string &error);

}  // namespace d3
