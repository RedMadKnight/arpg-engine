#include "d3/quest.h"

#include "d3/view.h"

namespace d3 {

namespace {

const uint32_t SIGNATURE = 0xDEADBEEF;
const uint64_t RECORD = 0x10, STEP = 176, SET = 24, OBJECTIVE = 88, RANGE = 16, ENTRY = 332;
const uint64_t BONUS_SET = 40, FAILURE_SET = 16, FAILURE = 72;

void check(const bin::View &v, uint64_t record_size, const char *what) {
	v.need(0, RECORD + record_size, what);
	if (v.u32(0) != SIGNATURE) {
		bin::raise("bad SNO signature");
	}
}

// A text pair's bytes up to the first zero.
std::string text(const bin::View &file, uint64_t pair_at) {
	bin::View t = file.pair_data(file.pair(pair_at, "text"), "text");
	std::string s;
	for (uint64_t i = 0; i < t.size && t.data[i]; i++) {
		s.push_back(char(t.data[i]));
	}
	return s;
}

std::string chars(const bin::View &v, uint64_t at, uint64_t n) {
	v.need(at, n, "text");
	std::string s;
	for (uint64_t i = 0; i < n && v.data[at + i]; i++) {
		s.push_back(char(v.data[at + i]));
	}
	return s;
}

// The records a pair holds, each `stride` bytes: their file offsets.
std::vector<uint64_t> records(const bin::View &file, uint64_t pair_at, uint64_t stride, const char *what) {
	bin::Pair pair = file.pair(pair_at, what);
	if (pair.size % stride) {
		bin::raise(std::string(what) + " of " + std::to_string(pair.size) + " bytes");
	}
	file.pair_data(pair, what);  // bounds
	std::vector<uint64_t> out;
	for (uint64_t at = pair.file_offset(); at < pair.file_offset() + pair.size; at += stride) {
		out.push_back(at);
	}
	return out;
}

void read_objectives(const bin::View &file, uint64_t pair_at, std::vector<QuestObjective> &out) {
	for (uint64_t o : records(file, pair_at, OBJECTIVE, "objectives")) {
		QuestObjective ob;
		ob.uid = file.i32(o);
		ob.kind = file.i32(o + 4);
		ob.param_1 = file.i32(o + 8);
		ob.param_2 = file.i32(o + 0xC);
		for (int k = 0; k < 2; k++) {
			ob.target_group[k] = file.i32(o + 0x10 + 8 * uint64_t(k));
			ob.target_handle[k] = file.i32(o + 0x14 + 8 * uint64_t(k));
			ob.row[k] = file.i32(o + 0x20 + 4 * uint64_t(k));
		}
		ob.text_1 = text(file, o + 0x30);
		ob.text_2 = text(file, o + 0x40);
		ob.hidden = file.i32(o + 0x48) != 0;
		ob.flags = file.u32(o + 0x4C);
		out.push_back(std::move(ob));
	}
}

void read_sets(const bin::View &file, uint64_t pair_at, std::vector<QuestObjectiveSet> &out) {
	for (uint64_t s : records(file, pair_at, SET, "objective sets")) {
		QuestObjectiveSet set;
		set.next_step = file.i32(s);
		read_objectives(file, s + 0x10, set.objectives);
		out.push_back(std::move(set));
	}
}

// Bonus objective sets (40 bytes: the objectives pair +0x20; they lead to no step).
void read_bonus_sets(const bin::View &file, uint64_t pair_at, std::vector<QuestObjectiveSet> &out) {
	for (uint64_t s : records(file, pair_at, BONUS_SET, "bonus sets")) {
		QuestObjectiveSet set;
		set.next_step = -1;
		set.xp_tier = file.i32(s);
		set.gold_tier = file.i32(s + 4);
		set.divisor = file.i32(s + 8);
		set.repeatable = file.i32(s + 0xC) != 0;
		set.inverse = file.i32(s + 0x10) != 0;
		read_objectives(file, s + 0x20, set.objectives);
		out.push_back(std::move(set));
	}
}

// Failure condition sets (16 bytes: the conditions pair +8; a condition 72 bytes: kind +0, param 1
// +4, param 2 +8, target 1 group and handle +0xC, text 1 pair +0x30).
void read_failure_sets(const bin::View &file, uint64_t pair_at, std::vector<std::vector<QuestFailure>> &out) {
	for (uint64_t s : records(file, pair_at, FAILURE_SET, "failure sets")) {
		std::vector<QuestFailure> set;
		for (uint64_t c : records(file, s + 8, FAILURE, "failure conditions")) {
			QuestFailure f;
			f.kind = file.i32(c);
			f.param_1 = file.i32(c + 4);
			f.param_2 = file.i32(c + 8);
			f.target_group = file.i32(c + 0xC);
			f.target_handle = file.i32(c + 0x10);
			f.text_1 = text(file, c + 0x30);
			set.push_back(std::move(f));
		}
		out.push_back(std::move(set));
	}
}

template <typename F>
bool guarded(const std::string &build, std::string &error, F body) {
	try {
		if (build == "ps3") {
			bin::raise("ps3 quests are not read");
		}
		body();
	} catch (const bin::FormatError &e) {
		error = e.what();
		return false;
	}
	return true;
}

}  // namespace

bool parse_quest(const uint8_t *data, size_t size, const std::string &build, Quest &out, std::string &error) {
	out = Quest();
	return guarded(build, error, [&]() {
		bin::View v{ data, size, build != "switch" };
		check(v, 0x70, "quest record");
		out.type = v.i32(RECORD + 0xC);
		out.uid = v.i32(RECORD + 0x18);
		out.act = v.i32(RECORD + 0x24);
		read_sets(v, RECORD + 0x38, out.unassigned);
		read_failure_sets(v, RECORD + 0x48, out.unassigned_failures);
		if (v.size >= RECORD + 0xD0) {
			out.level_area = v.i32(RECORD + 0xCC);
			for (int k = 0; k < 18; k++) {
				out.extra_areas[k] = v.i32(RECORD + 0x70 + 4 * uint64_t(k));
			}
			out.bounty_act = v.i32(RECORD + 0xC0);
			out.bounty_kind = v.i32(RECORD + 0xC4);
			out.bounty_reward_tier = v.i32(RECORD + 0xC8);
		}
		if (v.size >= RECORD + 0xE8) {
			out.bounty_world = v.i32(RECORD + 0xD0);
			out.bounty_actor = v.i32(RECORD + 0xDC);
			out.bounty_actor_world = v.i32(RECORD + 0xE0);
			out.bounty_actor_area = v.i32(RECORD + 0xE4);
		}
		if (v.size >= RECORD + 0xF0) {
			out.bounty_required_scene = v.i32(RECORD + 0xE8);
			out.bounty_required_scene_world = v.i32(RECORD + 0xEC);
		}
		if (v.size >= RECORD + 0x110) {
			out.bounty_label = v.i32(RECORD + 0xF0);
			out.bounty_adventure = v.i32(RECORD + 0xF4);
			out.bounty_adventure_world = v.i32(RECORD + 0xF8);
			out.bounty_adventure_area = v.i32(RECORD + 0xFC);
			out.bounty_encounter = v.i32(RECORD + 0x100);
			out.bounty_required_scene_2 = v.i32(RECORD + 0x104);
			out.bounty_required_scene_2_world = v.i32(RECORD + 0x108);
			out.bounty_label_2 = v.i32(RECORD + 0x10C);
		}
		if (v.size >= RECORD + 0x114) {
			out.bounty_conductor = v.i32(RECORD + 0x110);
		}
		if (v.size >= RECORD + 0x11C) {
			out.bounty_ping_time = v.f32(RECORD + 0x118);
		}
		for (uint64_t at : records(v, RECORD + 0x58, STEP, "quest steps")) {
			QuestStep step;
			step.name = text(v, at + 8);
			step.uid = v.i32(at + 0x10);
			step.flags = v.u32(at + 0x14);
			step.reward_kind = v.i32(at + 0x18);
			step.reward_treasure = v.i32(at + 0x38);
			step.reward_xp_tier = v.i32(at + 0x3C);
			step.reward_gold_tier = v.i32(at + 0x40);
			step.replay_kind = v.i32(at + 0x44);
			for (int k = 0; k < 7; k++) {
				step.reward_recipes[k] = v.i32(at + 0x1C + 4 * uint64_t(k));
				step.replay_recipes[k] = v.i32(at + 0x48 + 4 * uint64_t(k));
			}
			step.replay_treasure = v.i32(at + 0x64);
			step.replay_xp_tier = v.i32(at + 0x68);
			step.replay_gold_tier = v.i32(at + 0x6C);
			step.power_granted = v.i32(at + 0x70);
			step.waypoint_areas[0] = v.i32(at + 0x74);
			step.waypoint_areas[1] = v.i32(at + 0x78);
			read_sets(v, at + 0x88, step.sets);
			read_bonus_sets(v, at + 0x98, step.bonus_sets);
			read_failure_sets(v, at + 0xA8, step.failures);
			out.steps.push_back(std::move(step));
		}
		for (uint64_t at : records(v, RECORD + 0x68, 24, "completion steps")) {
			out.completion_steps.push_back(v.i32(at + 0x10));
		}
	});
}

bool parse_quest_range(const uint8_t *data, size_t size, const std::string &build,
		std::vector<QuestRangePart> &out, std::string &error) {
	out.clear();
	return guarded(build, error, [&]() {
		bin::View v{ data, size, build != "switch" };
		check(v, 0x20, "quest range record");
		for (uint64_t at : records(v, RECORD + 0x18, RANGE, "quest ranges")) {
			out.push_back({ v.i32(at), v.i32(at + 4), v.i32(at + 8), v.i32(at + 12) });
		}
	});
}

bool parse_conversation_list(const uint8_t *data, size_t size, const std::string &build,
		std::vector<ConversationListEntry> &out, std::string &error) {
	out.clear();
	return guarded(build, error, [&]() {
		bin::View v{ data, size, build != "switch" };
		check(v, 0x20, "conversation list record");
		for (uint64_t at : records(v, RECORD + 0x18, ENTRY, "list entries")) {
			ConversationListEntry e;
			e.conversation = v.i32(at);
			e.requirement = v.i32(at + 4);
			e.flags = v.u32(at + 8);
			e.crafter = v.i32(at + 0xC);
			e.item = v.i32(at + 0x10);
			e.label = chars(v, at + 0x14, 128);
			e.player_flag = chars(v, at + 0x94, 128);
			e.quest_current = v.i32(at + 0x114);
			e.quest_current_step = v.i32(at + 0x118);
			e.quest_assigned = v.i32(at + 0x11C);
			e.quest_active = v.i32(at + 0x120);
			e.quest_complete = v.i32(at + 0x124);
			e.quest_range = v.i32(at + 0x128);
			for (int k = 0; k < 6; k++) {
				e.level_areas[k] = v.i32(at + 0x12C + 4 * uint64_t(k));
			}
			e.special_event = v.i32(at + 0x144);
			e.class_flags = v.u32(at + 0x148);
			out.push_back(std::move(e));
		}
	});
}

}  // namespace d3
