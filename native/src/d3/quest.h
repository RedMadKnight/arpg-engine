// Quests (.qst, group 31), quest ranges (.qsr, 58) and conversation lists (.cnl, 13), ported from
// d3sno's layouts (data/layouts.tsv: quest, quest_step, objective_set, objective, list_entry;
// data/f55_layouts.tsv: QuestRangeDefinition). The record starts at file 0x10.
//
// Quest: type (+0xC), uid (+0x18), act (+0x24), the unassigned step's objective sets (pair +0x38),
// the steps (pair +0x58, 176 bytes: name text pair +8, uid +0x10, flags +0x14, reward kind +0x18, reward treasure
// class +0x38, experience tier +0x3C, gold tier +0x40, objective sets pair +0x88, bonus sets pair +0x98,
// failure condition sets pair +0xA8; the replay reward: kind +0x44, recipes +0x48, treasure class +0x64,
// experience tier +0x68, gold tier +0x6C; the first reward's recipes +0x1C (7, one per hero class); the
// power granted +0x70; two waypoint level areas +0x74), the unassigned step's failure sets (pair +0x48),
// the 18 additional level areas (+0x70) and the bounty block (+0xC0, d3sno layouts quest: act +0xC0,
// kind +0xC4, reward tier +0xC8, level area +0xCC, world +0xD0, required actor +0xDC with its world +0xE0
// and level area +0xE4, required scene +0xE8 with its world +0xEC: d3sno f58 tBountyData.snoRequiredScene,
// snoRequiredSceneWorld; braki2 136). A bonus set (40 bytes): experience tier +0, gold tier +4, divisor +8,
// repeatable +0xC, inverse +0x10, the objectives pair +0x20.
// Objective set (24 bytes): the step uid entered when it completes (+0, -1 ends the quest), the
// objectives (pair +0x10, 88 bytes: uid +0, kind +4, param 1 +8, param 2 +0xC, target 1 group and
// handle +0x10, target 2 +0x18, row ids +0x20 and +0x24 (Possess Item: the item's GBID), text 1 pair
// +0x30, text 2 pair +0x40, hidden until done +0x48).
// Quest range: count +0xC, the ranges (pointer slot +0x10, pair +0x18, 16 bytes: start quest, start step, end quest,
// end step). Conversation list: entries (pair +0x18, 332 bytes: conversation +0, requirement +4,
// flags +8, crafter +0xC, item +0x10 (a GBID), label char[128] +0x14, player flag char[128] +0x94,
// quest current +0x114 with its step +0x118, quest assigned +0x11C, active +0x120, complete +0x124,
// quest range +0x128, 6 level areas +0x12C, special event +0x144, class flags +0x148).
#pragma once

#include <cstddef>
#include <cstdint>
#include <string>
#include <vector>

namespace d3 {

struct QuestObjective {
	int32_t uid = -1, kind = -1, param_1 = 0, param_2 = 0;
	int32_t target_group[2] = { -1, -1 }, target_handle[2] = { -1, -1 };
	int32_t row[2] = { -1, -1 };  // row ids (+0x20, +0x24): an item's GBID
	std::string text_1, text_2;
	bool hidden = false;
	uint32_t flags = 0;  // +0x4C: bit 1 marks the actors it is about on the minimap; bit 4 not known
};

struct QuestObjectiveSet {
	int32_t next_step = -1;
	std::vector<QuestObjective> objectives;
	// bonus sets only
	int32_t xp_tier = 0, gold_tier = 0, divisor = 0;
	bool repeatable = false, inverse = false;
};

// A failure condition (0 monster died, 1 player died, 2 actor died, 3 timed event expired, 4 item used,
// 5 game flag set, 6 player flag set, 7 event received).
struct QuestFailure {
	int32_t kind = -1, param_1 = 0, param_2 = 0, target_group = -1, target_handle = -1;
	std::string text_1;
};

struct QuestStep {
	std::string name;
	int32_t uid = -1;
	uint32_t flags = 0;  // +0x14: bit 0 resumable, 1 save partial completion, 6 selectable
	int32_t reward_kind = 0, reward_treasure = -1, reward_xp_tier = 0, reward_gold_tier = 0;
	int32_t reward_recipes[7] = { -1, -1, -1, -1, -1, -1, -1 };
	int32_t replay_kind = 0, replay_treasure = -1, replay_xp_tier = 0, replay_gold_tier = 0;
	int32_t replay_recipes[7] = { -1, -1, -1, -1, -1, -1, -1 };
	int32_t power_granted = -1;
	int32_t waypoint_areas[2] = { -1, -1 };
	std::vector<QuestObjectiveSet> sets;
	std::vector<QuestObjectiveSet> bonus_sets;  // next_step -1: they lead nowhere
	std::vector<std::vector<QuestFailure>> failures;
};

struct Quest {
	int32_t type = -1, uid = -1, act = -1, level_area = -1;
	int32_t extra_areas[18] = {};
	int32_t bounty_act = -1, bounty_kind = -1, bounty_reward_tier = 0, bounty_world = -1;
	int32_t bounty_actor = -1, bounty_actor_world = -1, bounty_actor_area = -1;
	int32_t bounty_required_scene = -1, bounty_required_scene_world = -1;
	float bounty_ping_time = 60.0f;  // +0x118: seconds in its area until its target is pinged from any range
	int32_t bounty_conductor = -1;  // the scene that runs while the bounty is open (Conductor SNO)
	int32_t bounty_label = -1, bounty_label_2 = -1, bounty_required_scene_2 = -1, bounty_required_scene_2_world = -1;  // marker set labels (-1 none)
	int32_t bounty_adventure = -1, bounty_adventure_world = -1, bounty_adventure_area = -1, bounty_encounter = -1;
	std::vector<QuestObjectiveSet> unassigned;
	std::vector<std::vector<QuestFailure>> unassigned_failures;
	std::vector<QuestStep> steps;
	std::vector<int32_t> completion_steps;  // their uids (pair +0x68, 24 bytes: name pair +8, uid +0x10)
};

struct QuestRangePart {
	int32_t start_quest = -1, start_step = -1, end_quest = -1, end_step = -1;
};

struct ConversationListEntry {
	int32_t conversation = -1, requirement = 0;
	uint32_t flags = 0;
	std::string label, player_flag;
	int32_t quest_current = -1, quest_current_step = -1, quest_assigned = -1, quest_active = -1,
			quest_complete = -1, quest_range = -1;
	int32_t crafter = -1, item = -1, special_event = -1;
	int32_t level_areas[6] = { -1, -1, -1, -1, -1, -1 };
	uint32_t class_flags = 0;
};

bool parse_quest(const uint8_t *data, size_t size, const std::string &build, Quest &out, std::string &error);
bool parse_quest_range(const uint8_t *data, size_t size, const std::string &build,
		std::vector<QuestRangePart> &out, std::string &error);
bool parse_conversation_list(const uint8_t *data, size_t size, const std::string &build,
		std::vector<ConversationListEntry> &out, std::string &error);

}  // namespace d3
