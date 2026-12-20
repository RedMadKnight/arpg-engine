#include "d3/ai.h"

#include "d3/view.h"

namespace d3 {

namespace {

const uint32_t SIGNATURE = 0xDEADBEEF;
const uint64_t RECORD = 0x10, ENTRY = 184;

void check(const bin::View &v, uint64_t record_size, const std::string &build) {
	if (build != "switch") {
		bin::raise("AI files are read on Switch only (" + build + ")");
	}
	v.need(0, RECORD + record_size, "AI record");
	if (v.u32(0) != SIGNATURE) {
		bin::raise("bad SNO signature");
	}
}

int32_t i16(const bin::View &v, uint64_t at) {
	v.need(at, 2, "int16");
	return int32_t(int16_t(uint16_t(v.data[at]) | uint16_t(v.data[at + 1]) << 8));
}

}  // namespace

bool parse_ai_behavior(const uint8_t *data, size_t size, const std::string &build, std::vector<int32_t> &states,
		std::string &error) {
	states.clear();
	try {
		bin::View v{ data, size, false };
		check(v, 48, build);
		for (int k = 0; k < 8; k++) {
			states.push_back(v.i32(RECORD + 12 + 4 * uint64_t(k)));  // a slot: -1 none
		}
	} catch (const bin::FormatError &e) {
		error = e.what();
		return false;
	}
	return true;
}

bool parse_ai_state(const uint8_t *data, size_t size, const std::string &build, AIState &out, std::string &error) {
	out = AIState();
	try {
		bin::View v{ data, size, false };
		check(v, 64, build);
		for (int d = 0; d < 2; d++) {
			bin::Pair pair = v.pair(RECORD + (d == 0 ? 32 : 56), "decisions");
			if (pair.size % ENTRY) {
				bin::raise("decisions of " + std::to_string(pair.size) + " bytes");
			}
			v.pair_data(pair, "decisions");
			for (uint64_t e = pair.file_offset(); e < pair.file_offset() + pair.size; e += ENTRY) {
				AIEntry a;
				a.priority = v.i32(e);
				a.cool_up_min = i16(v, e + 4);
				a.cool_up_delta = i16(v, e + 8);
				a.weight = v.i32(e + 12);
				for (int c = 0; c < 5; c++) {
					uint64_t at = e + 16 + 28 * uint64_t(c);
					a.conditions[c].kind = v.i32(at);
					a.conditions[c].target = v.i32(at + 4);
					for (int p = 0; p < 4; p++) {
						a.conditions[c].params[p] = v.f32(at + 8 + 4 * uint64_t(p));
					}
					a.conditions[c].power = v.i32(at + 24);
				}
				a.power = v.i32(e + 156);
				a.movement_style = v.i32(e + 160);
				a.power_target = v.i32(e + 164);
				a.cool_down_min = i16(v, e + 168);
				a.cool_down_delta = i16(v, e + 172);
				a.cool_down_kind = v.i32(e + 176);
				a.state_switch = v.i32(e + 180);
				out.decisions[d].push_back(a);
			}
		}
	} catch (const bin::FormatError &e) {
		error = e.what();
		return false;
	}
	return true;
}

bool parse_monster_ai(const uint8_t *data, size_t size, const std::string &build, MonsterAI &out, std::string &error) {
	out = MonsterAI();
	try {
		bin::View v{ data, size, false };
		check(v, 1012, build);
		out.skill_kit = v.i32(RECORD + 728);
		for (int k = 0; k < 8; k++) {
			MonsterSkill s;
			s.power = v.i32(RECORD + 732 + 8 * uint64_t(k));
			s.level_mod = v.i32(RECORD + 736 + 8 * uint64_t(k));
			uint64_t use = RECORD + 796 + 16 * uint64_t(k);
			s.range_min = v.f32(use);
			s.range_max = v.f32(use + 4);
			s.weight = v.i32(use + 8);
			s.timer = v.f32(use + 12);
			if (s.power != -1 && s.power != 0) {
				out.skills.push_back(s);
			}
		}
		for (int k = 0; k < 6; k++) {
			int32_t h = v.i32(RECORD + 988 + 4 * uint64_t(k));
			out.behavior_kinds.push_back(h);
			if (h != -1 && h != 0) {
				out.behaviors.push_back(h);
			}
		}
	} catch (const bin::FormatError &e) {
		error = e.what();
		return false;
	}
	return true;
}

}  // namespace d3
