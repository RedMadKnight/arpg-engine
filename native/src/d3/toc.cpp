#include "toc.h"

namespace d3 {

namespace {

const int GROUP_SLOTS = 70;
const size_t SWITCH_HEADER = GROUP_SLOTS * 3 * 4 + 4;

uint32_t u32(const uint8_t *p, bool big) {
	return big ? (uint32_t(p[0]) << 24) | (uint32_t(p[1]) << 16) | (uint32_t(p[2]) << 8) | p[3]
			   : (uint32_t(p[3]) << 24) | (uint32_t(p[2]) << 16) | (uint32_t(p[1]) << 8) | p[0];
}

int32_t i32(const uint8_t *p, bool big) { return int32_t(u32(p, big)); }

bool fail(std::string *error, const std::string &message) {
	if (error) {
		*error = message;
	}
	return false;
}

std::string latin1(const uint8_t *p, size_t n) { return std::string(reinterpret_cast<const char *>(p), n); }

bool parse_ps3(const uint8_t *data, size_t size, std::vector<TocEntry> &out, std::string *error) {
	if (size < 4) {
		return fail(error, "CoreTOC count: needs 4 bytes at 0x0, file has " + std::to_string(size));
	}
	uint64_t count = u32(data, true);
	if (size != 4 + count * 136) {
		return fail(error, "CoreTOC size " + std::to_string(size) + " does not fit count " + std::to_string(count));
	}
	out.reserve(out.size() + count);
	for (uint64_t i = 0; i < count; i++) {
		const uint8_t *p = data + 4 + i * 136;
		size_t n = 0;
		while (n < 128 && p[8 + n]) {
			n++;
		}
		out.push_back({ i32(p, true), i32(p + 4, true), latin1(p + 8, n) });
	}
	return true;
}

bool parse_switch(const uint8_t *data, size_t size, bool x360, bool pc, std::vector<TocEntry> &out, std::string *error) {
	if (size < SWITCH_HEADER) {
		return fail(error, "CoreTOC header: needs " + std::to_string(SWITCH_HEADER) + " bytes, file has " +
				std::to_string(size));
	}
	std::vector<TocEntry> entries;
	for (int g = 0; g < GROUP_SLOTS; g++) {
		int32_t count = i32(data + g * 4, x360);
		int32_t offset = i32(data + (GROUP_SLOTS + g) * 4, x360);
		int32_t count2 = i32(data + (2 * GROUP_SLOTS + g) * 4, x360);
		std::string where = "group " + std::to_string(g) + ": ";
		if (count != count2 && !x360 && !pc) {
			return fail(error, where + "count " + std::to_string(count) + " != count2 " + std::to_string(count2));
		}
		if (count < 0) {
			return fail(error, where + "negative count");
		}
		if (count == 0) {
			continue;
		}
		if (offset < 0) {
			return fail(error, where + "negative offset");
		}
		if (x360 && offset % 4) {
			return fail(error, where + "block offset " + std::to_string(offset) + " is not 4-aligned");
		}
		uint64_t base = SWITCH_HEADER + uint64_t(offset);
		uint64_t names_base = base + uint64_t(count) * 12;
		if (names_base > size) {
			return fail(error, "CoreTOC records: block of group " + std::to_string(g) + " runs past the end");
		}
		for (int32_t i = 0; i < count; i++) {
			const uint8_t *p = data + base + uint64_t(i) * 12;
			int32_t name_offset = i32(p + 8, x360);
			if (pc && i32(p, x360) != g) {
				return fail(error, where + "holds a record of group " + std::to_string(i32(p, x360)));
			}
			if (name_offset < 0) {
				return fail(error, "negative name offset");
			}
			uint64_t start = names_base + uint64_t(name_offset);
			uint64_t end = start;
			while (end < size && data[end]) {
				end++;
			}
			if (start >= size || end >= size) {
				return fail(error, "CoreTOC name has no terminator");
			}
			entries.push_back({ i32(p, x360), i32(p + 4, x360), latin1(data + start, size_t(end - start)) });
		}
	}
	out.insert(out.end(), entries.begin(), entries.end());
	return true;
}

}  // namespace

bool parse_core_toc(const uint8_t *data, size_t size, const std::string &build, std::vector<TocEntry> &out,
		std::string *error) {
	if (build == "ps3") {
		return parse_ps3(data, size, out, error);
	}
	if (build == "switch" || build == "x360" || build == "pc") {
		return parse_switch(data, size, build == "x360", build == "pc", out, error);
	}
	return fail(error, "unknown build " + build);
}

const SnoKind *sno_kind(int group) {
	static const SnoKind KINDS[] = { { 1, "Actor", "acr" }, { 2, "Adventure", "adv" }, { 3, "AIBehavior", "aib" },
		{ 4, "AIState", "ais" }, { 5, "AmbientSound", "ams" }, { 6, "Anim", "ani" }, { 7, "Anim2D", "an2" },
		{ 8, "AnimSet", "ans" }, { 9, "Appearance", "app" }, { 11, "Cloth", "clt" }, { 12, "Conversation", "cnv" },
		{ 13, "ConversationList", "cnl" }, { 14, "EffectGroup", "efg" }, { 15, "Encounter", "enc" },
		{ 17, "Explosion", "xpl" }, { 18, "FlagSet", "flg" }, { 19, "Font", "fnt" }, { 20, "GameBalance", "gam" },
		{ 21, "Globals", "glo" }, { 22, "LevelArea", "lvl" }, { 23, "Light", "lit" }, { 24, "MarkerSet", "mrk" },
		{ 25, "Monster", "mon" }, { 26, "Observer", "obs" }, { 27, "Particle", "prt" }, { 28, "Physics", "phy" },
		{ 29, "Power", "pow" }, { 31, "Quest", "qst" }, { 32, "Rope", "rop" }, { 33, "Scene", "scn" },
		{ 34, "SceneGroup", "scg" }, { 35, "Script", "scr" }, { 36, "ShaderMap", "shm" }, { 37, "Shaders", "shd" }, { 38, "Shakes", "shk" },
		{ 39, "SkillKit", "skl" }, { 40, "Sound", "snd" }, { 41, "SoundBank", "sbk" }, { 42, "StringList", "stl" },
		{ 43, "Surface", "srf" }, { 44, "Textures", "tex" }, { 45, "Trail", "trl" }, { 46, "UI", "ui" },
		{ 47, "Weather", "wth" }, { 48, "Worlds", "wrl" }, { 49, "Recipe", "rcp" }, { 51, "Condition", "cnd" },
		{ 52, "TreasureClass", "trs" }, { 54, "Conductor", "con" }, { 55, "TimedEvent", "tme" }, { 56, "Act", "act" },
		{ 57, "Material", "mat" }, { 58, "QuestRange", "qsr" }, { 59, "Lore", "lor" }, { 60, "Reverb", "rev" },
		{ 61, "PhysMesh", "phm" }, { 62, "Music", "mus" }, { 63, "Tutorial", "tut" }, { 64, "BossEncounter", "bos" },
		{ 65, "ControlScheme", "ctr" }, { 66, "Accolade", "aco" },
		{ 67, "AnimTree", "ant" }, { 68, "Vibrations", "vib" }, { 69, "DungeonFinder", "dfn" } };
	for (const SnoKind &k : KINDS) {
		if (k.group == group) {
			return &k;
		}
	}
	return nullptr;
}

bool is_index_name(const std::string &base_name) {
	std::string s;
	for (char c : base_name) {
		s += (c >= 'A' && c <= 'Z') ? char(c - 'A' + 'a') : c;
	}
	if (s == "coretoc.dat" || s == "commontoc.dat") {
		return true;
	}
	return s.size() == 11 && s.compare(0, 3, "act") == 0 && s[3] >= '1' && s[3] <= '5' && s.compare(4, 7, "toc.dat") == 0;
}

}  // namespace d3
