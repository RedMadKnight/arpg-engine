// Monster brains, ported from d3sno's layouts (data/f62_layouts.tsv, Switch, record-relative; the
// record starts at file 0x10): AIBehaviorDefinition (.aib, group 3), AIStateDefinition (.ais,
// group 4) and the AI fields of MonsterDefinition (.mon, group 25).
//
// Brain: eight AI state slots (arAIState[0..7], +12 .. +40, -1 none), kept in place: an entry's
// state switch names a slot.
// State: two decision lists (arDecision[0].arEntries pair +32, arDecision[1].arEntries pair +56: the
// pair_offset column; +24 and +48 are their pointer slots), of
// AIEntry records of 184 bytes: priority +0, cool-up min +4 and delta +8 (int16 ticks), weight +12,
// five conditions of 28 bytes from +16 (condition +0, its target type +4, four float parameters +8,
// a power +24), the entry's power +156, movement style gbid +160, power target type +164, cool-down
// min +168 and delta +172 (int16 ticks), cool-down kind +176, state switch +180. d3sno gives these
// enums no names: they are numbers here.
// Monster: the skill kit +728, eight skills (tSkills, power +732 and level mod, 8 bytes each), their
// use (tMonsterSkills, from +796, 16 bytes: use range min, max, weight, timer), the brains
// (arAIBehaviors[0..5], +988).
#pragma once

#include <cstddef>
#include <cstdint>
#include <string>
#include <vector>

namespace d3 {

struct AICondition {
	int32_t kind = 0, target = 0;
	float params[4] = { 0, 0, 0, 0 };
	int32_t power = -1;
};

struct AIEntry {
	int32_t priority = 0, cool_up_min = 0, cool_up_delta = 0, weight = 0;
	AICondition conditions[5];
	int32_t power = -1, movement_style = -1, power_target = 0;
	int32_t cool_down_min = 0, cool_down_delta = 0, cool_down_kind = 0, state_switch = 0;
};

struct AIState {
	std::vector<AIEntry> decisions[2];
};

struct MonsterSkill {
	int32_t power = -1, level_mod = 0;
	float range_min = 0, range_max = 0;
	int32_t weight = 0;
	float timer = 0;
};

struct MonsterAI {
	int32_t skill_kit = -1;
	std::vector<MonsterSkill> skills;  // those with a power
	std::vector<int32_t> behaviors;    // brains, -1 left out
	std::vector<int32_t> behavior_kinds;  // the six by kind, -1 kept
};

// Switch only; false with `error` otherwise or for a damaged file.
bool parse_ai_behavior(const uint8_t *data, size_t size, const std::string &build, std::vector<int32_t> &states,
		std::string &error);
bool parse_ai_state(const uint8_t *data, size_t size, const std::string &build, AIState &out, std::string &error);
bool parse_monster_ai(const uint8_t *data, size_t size, const std::string &build, MonsterAI &out, std::string &error);

}  // namespace d3
