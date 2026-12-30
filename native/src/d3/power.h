// Powers (.pow, group 29) and skill kits (.skl, group 39), ported from d3sno power.py and skills.py, and
// the formula bytecode evaluator, ported from d3sno formula.py.
//
// A power's fixed part holds eleven tag maps (Effect, General, PvpGeneral, Contact0-3, PvpContact0-3), each
// a pair addressing a count and records: {type, tag, value}. Types 0, 1, 2, 3, 5 and 6 hold a 4-byte
// value (type 1 a float); type 4 is a formula: eight words (six zero, the text length with its NUL at
// word 5, the code length at word 7), the text padded to 4 bytes, then the compiled code. Then the power
// bits (0xD0), and at the trailer (ps3 0x178, Switch and x360 0x2F8) whether it is scripted, whether it
// uses the secondary resource and the count of live formula slots. Script formula slot n is the tag
// 0x41100 + (n / 10) * 0x100 + (n % 10) * 0x10 in General.
//
// A skill kit lists a class's traits (passives: power, hidden, unlock level) and active skills (power,
// category, unlock level, granted, the unlock levels of its five runes).
//
// Formula code is a stack machine of 4-byte words (the opcode in the first byte): END, CALL fn, PUSHID1
// class, PUSHID class a b c, PUSHF value, comparisons, + - * /, NEG and SELECT. An identifier reads a
// value from the context (attributes, skill and item level), another formula slot of this power, a tag
// of another power (class 22), or a formula table row (classes from 63 on ps3, 87 on Switch). A failed
// run gives 0 and a warning, as in d3sno; so does opcode 15 (d3sno raises: no formula survives it).
#pragma once

#include <cstddef>
#include <cstdint>
#include <functional>
#include <map>
#include <string>
#include <vector>

namespace d3 {

const int POWER_GROUP = 29;
const int SKILL_KIT_GROUP = 39;
const int POWER_TAG_INT = 0, POWER_TAG_FLOAT = 1, POWER_TAG_SNO = 2, POWER_TAG_BALANCE = 3, POWER_TAG_FORMULA = 4, POWER_TAG_ACTOR_GROUP = 5,
		  POWER_TAG_ATTRIBUTE = 6;

struct PowerRecord {
	int32_t type = 0;
	uint32_t tag = 0;
	int32_t ivalue = 0;   // types 0, 2, 3, 5, 6
	float fvalue = 0;     // type 1
	std::string text;     // type 4: the formula as written
	std::vector<uint8_t> code;  // type 4: its compiled code (empty: none compiled)
};

struct PowerMap {
	std::string name;
	std::vector<PowerRecord> records;
	std::string shares_with;  // the earlier map whose block this one uses
	const PowerRecord *get(uint32_t tag) const;
};

struct Power {
	int32_t handle = 0;
	std::string build;
	std::vector<PowerMap> maps;  // in file order: Effect, General, PvpGeneral, Contact0-3, PvpContact0-3
	uint32_t power_bits = 0;
	bool scripted = false;
	bool uses_secondary_resource = false;
	int32_t formula_count = 0;
	int32_t quest = 0;
	const PowerMap *map(const std::string &name) const;
};

struct Trait {
	int32_t power = -1, hidden = 0, unlock_level = 0;
};

struct ActiveSkill {
	int32_t power = -1, category = 0, new_category = 0, unlock_level = 0, granted = 0;
	int32_t rune_unlock_levels[5] = {};
};

struct SkillKit {
	int32_t handle = 0;
	std::vector<Trait> traits;
	std::vector<ActiveSkill> actives;
	std::vector<int32_t> power_fallbacks;  // Switch and x360
};

bool parse_power(const uint8_t *data, size_t size, const std::string &build, Power &out, std::string *error);
bool parse_skill_kit(const uint8_t *data, size_t size, const std::string &build, SkillKit &out, std::string *error);
uint32_t formula_tag(int slot);  // the General tag of script formula slot n

// What the bytecode cannot compute by itself. random_mode: "" (draw), "maximum", "minimum",
// "draw_maximum", "draw_minimum" (one word drawn, then the bound).
struct FormulaContext {
	std::vector<std::string> warnings;
	std::string random_mode;
	bool pvp = false;
	// a value for identifier class cls with operands a, b, c; false: none (the run fails)
	std::function<bool(uint32_t cls, uint32_t a, uint32_t b, uint32_t c, double &value)> identifier;
	std::function<const Power *(uint32_t handle)> power;  // another power for class 22, or null
	std::function<double(int32_t row, int32_t column)> table;  // Table(row, column); null: none (the run fails)
	std::function<uint32_t()> random_word;                // null: no random source (the run fails)
	// the context of a nested run (another power's formula): skill and item levels do not carry over
	std::function<FormulaContext *(const Power &)> nested;
};

// The value of a power's tag (General, else Contact0; PvP maps first in a PvP game). A missing tag is 0.
double evaluate_tag(const Power &power, uint32_t tag, FormulaContext &ctx);
// Run code alone (no power: no slots, no class 22 with a = -1).
double evaluate_code(const std::vector<uint8_t> &code, const std::string &build, FormulaContext &ctx);
// The code as one instruction a line (d3sno disassemble).
std::string disassemble(const std::vector<uint8_t> &code, const std::string &build);

}  // namespace d3
