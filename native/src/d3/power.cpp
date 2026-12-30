#include "power.h"
#include "view.h"

#include <cmath>
#include <cstdio>
#include <set>

namespace d3 {

namespace {

using namespace bin;

const uint32_t SIGNATURE = 0xDEADBEEF;
struct MapAt {
	const char *name;
	uint64_t at;
};
const MapAt MAP_POSITIONS[] = {
	{ "Effect", 0x20 }, { "General", 0x30 }, { "PvpGeneral", 0x40 },
	{ "Contact0", 0x50 }, { "Contact1", 0x58 }, { "Contact2", 0x60 }, { "Contact3", 0x68 },
	{ "PvpContact0", 0x90 }, { "PvpContact1", 0x98 }, { "PvpContact2", 0xA0 }, { "PvpContact3", 0xA8 },
};

bool is_wide_4(int32_t kind) {
	return kind == POWER_TAG_INT || kind == POWER_TAG_FLOAT || kind == POWER_TAG_SNO || kind == POWER_TAG_BALANCE || kind == POWER_TAG_ACTOR_GROUP ||
			kind == POWER_TAG_ATTRIBUTE;
}

View open(const uint8_t *data, size_t size, const std::string &build) {
	if (build != "switch" && build != "x360" && build != "ps3") {
		raise("unknown build " + build);
	}
	if (size < 0x1C) {
		raise("file of " + std::to_string(size) + " bytes is too short for an SNO header");
	}
	View v{ data, size, build != "switch" };
	if (v.u32(0) != SIGNATURE) {
		raise("bad SNO signature");
	}
	return v;
}

uint64_t read_formula(const View &v, uint64_t pos, uint64_t end, PowerRecord &r) {
	if (pos + 32 > end) {
		raise("formula head overruns the map");
	}
	for (int i : { 0, 1, 2, 3, 4, 6 }) {
		if (v.u32(pos + i * 4) != 0) {
			raise("formula zero word " + std::to_string(i) + " is not zero");
		}
	}
	const uint32_t text_length = v.u32(pos + 20), code_length = v.u32(pos + 28);
	if (text_length == 0) {
		raise("formula text length omits the NUL");
	}
	if (code_length % 4) {
		raise("formula code length is not a multiple of 4");
	}
	const uint64_t text_at = pos + 32;
	const uint64_t padded = (uint64_t(text_length) + 3) & ~uint64_t(3);
	const uint64_t code_at = text_at + padded;
	if (code_at + code_length > end) {
		raise("formula overruns the map");
	}
	if (v.data[text_at + text_length - 1] != 0) {
		raise("formula text lacks its NUL");
	}
	for (uint64_t i = text_at + text_length; i < code_at; i++) {
		if (v.data[i] != 0) {
			raise("formula text padding is not zero");
		}
	}
	r.text.assign(reinterpret_cast<const char *>(v.data + text_at), text_length - 1);
	r.code.assign(v.data + code_at, v.data + code_at + code_length);
	return code_at + code_length;
}

void read_records(const View &v, const Pair &pair, PowerMap &m) {
	if (pair.size == 0) {
		return;
	}
	v.pair_data(pair, "tag map");  // bounds
	uint64_t pos = pair.file_offset();
	const uint64_t end = pos + pair.size;
	if (pair.size < 4) {
		raise("tag map " + m.name + " too short for its count");
	}
	const uint32_t count = v.u32(pos);
	pos += 4;
	std::set<uint32_t> seen;
	while (pos < end) {
		if (pos + 8 > end) {
			raise("record overruns tag map " + m.name);
		}
		PowerRecord r;
		r.type = v.i32(pos);
		r.tag = v.u32(pos + 4);
		pos += 8;
		if (r.type == POWER_TAG_FORMULA) {
			pos = read_formula(v, pos, end, r);
		} else if (is_wide_4(r.type)) {
			if (pos + 4 > end) {
				raise("record overruns tag map " + m.name);
			}
			if (r.type == POWER_TAG_FLOAT) {
				r.fvalue = v.f32(pos);
			} else {
				r.ivalue = v.i32(pos);
			}
			pos += 4;
		} else {
			raise("tag type " + std::to_string(r.type) + " rejected");
		}
		if (!seen.insert(r.tag).second) {
			raise("a tag repeats in map " + m.name);
		}
		m.records.push_back(std::move(r));
	}
	if (m.records.size() != count) {
		raise("tag map " + m.name + " declares " + std::to_string(count) + " records, holds " +
				std::to_string(m.records.size()));
	}
}

}  // namespace

const PowerRecord *PowerMap::get(uint32_t tag) const {
	for (const auto &r : records) {
		if (r.tag == tag) {
			return &r;
		}
	}
	return nullptr;
}

const PowerMap *Power::map(const std::string &name) const {
	for (const auto &m : maps) {
		if (m.name == name) {
			return &m;
		}
	}
	return nullptr;
}

uint32_t formula_tag(int slot) {
	return 0x41100 + uint32_t(slot / 10) * 0x100 + uint32_t(slot % 10) * 0x10;
}

bool parse_power(const uint8_t *data, size_t size, const std::string &build, Power &out, std::string *error) {
	out = Power();
	try {
		View v = open(data, size, build);
		const uint64_t trailer = build == "ps3" ? 0x178 : 0x2F8;
		v.need(0, trailer + 0x28, "power fixed part");
		out.handle = v.i32(0x10);
		out.build = build;
		std::vector<std::pair<uint64_t, uint64_t>> firsts;  // (offset, size) -> map index
		for (const auto &mp : MAP_POSITIONS) {
			PowerMap m;
			m.name = mp.name;
			const Pair pair = v.pair(mp.at);
			read_records(v, pair, m);
			if (pair.size) {
				for (size_t i = 0; i < firsts.size(); i++) {
					if (firsts[i].first == pair.offset && firsts[i].second == pair.size) {
						m.shares_with = MAP_POSITIONS[i].name;
						break;
					}
				}
			}
			firsts.push_back({ pair.size ? pair.offset : ~uint64_t(0), pair.size });
			out.maps.push_back(std::move(m));
		}
		out.power_bits = v.u32(0xD0);
		out.scripted = v.u32(trailer) != 0;
		out.uses_secondary_resource = v.u32(trailer + 4) != 0;
		out.formula_count = v.i32(trailer + 8);
		out.quest = v.i32(trailer + 0x20);
		return true;
	} catch (const FormatError &e) {
		if (error) {
			*error = e.what();
		}
		return false;
	}
}

bool parse_skill_kit(const uint8_t *data, size_t size, const std::string &build, SkillKit &out, std::string *error) {
	out = SkillKit();
	try {
		View v = open(data, size, build);
		const bool console = build != "ps3";
		v.need(0, console ? 0x50 : 0x40, "skill kit fixed part");
		out.handle = v.i32(0x10);
		const uint64_t trait_size = console ? 16 : 12, active_size = console ? 64 : 40;
		View traits = v.pair_data(v.pair(0x28), "traits");
		if (traits.size % trait_size) {
			raise("traits are not a whole number of records");
		}
		for (uint64_t p = 0; p < traits.size; p += trait_size) {
			out.traits.push_back({ traits.i32(p), traits.i32(p + 4), traits.i32(p + 8) });
		}
		View actives = v.pair_data(v.pair(0x38), "actives");
		if (actives.size % active_size) {
			raise("actives are not a whole number of records");
		}
		for (uint64_t p = 0; p < actives.size; p += active_size) {
			ActiveSkill a;
			a.power = actives.i32(p);
			a.category = actives.i32(p + 4);
			a.new_category = actives.i32(p + 8);
			a.unlock_level = actives.i32(p + 12);
			a.granted = actives.i32(p + 16);
			for (int i = 0; i < 5; i++) {
				a.rune_unlock_levels[i] = actives.i32(p + 20 + i * 4);
			}
			out.actives.push_back(a);
		}
		if (console) {
			View fallbacks = v.pair_data(v.pair(0x48), "power fallbacks");
			if (fallbacks.size % 4) {
				raise("power fallbacks are not whole words");
			}
			for (uint64_t p = 0; p < fallbacks.size; p += 4) {
				out.power_fallbacks.push_back(fallbacks.i32(p));
			}
		}
		return true;
	} catch (const FormatError &e) {
		if (error) {
			*error = e.what();
		}
		return false;
	}
}

// --- formulas (d3sno formula.py) -----------------------------------------------------------------------------

namespace {

const int STACK_LIMIT = 64;
const int RECURSION_LIMIT = 32;
const double EPSILON = 1e-6;
const uint32_t CURRENT_POWER = 0xFFFFFFFF;
const uint32_t CLASS_MONSTER_DAMAGE_TYPE = 5;
const uint32_t CLASS_OTHER_POWER = 22;
const uint32_t CLASS_FIRST_SLOT = 23;
const uint32_t LAST_CLASS_OFFSET = 26;
const char *const OP_NAMES[] = { "END", "CALL", "PAREN", "COMMA", "PUSHID1", "PUSHID", "PUSHF", "LT", "GT", "EQ",
	"NE", "ADD", "SUB", "MUL", "DIV", "POW", "NEG", "SELECT" };
const char *const FUNCTION_NAMES[] = { "Min", "Max", "Pin", "RangeInt", "RandomInt", "Floor", "Diminishing", "Pow",
	"Log", "RangeFloat", "RandomFloat", "Table" };
const int FUNCTION_ARGS[] = { 2, 2, 3, 2, 2, 1, 3, 2, 1, 2, 2, 2 };

double f32(double x) { return double(float(x)); }
const double DIMINISHING_LN4 = f32(1.3862944);
const double DIMINISHING_LOG4_7 = f32(1.4036775);
const double RANDOM_SCALE = f32(std::ldexp(1.0, -32));

uint32_t first_table(const std::string &build) { return build == "ps3" ? 63 : 87; }

int operand_words(uint8_t op) {
	switch (op) {
		case 1: case 4: case 6: return 1;
		case 5: return 4;
		default: return 0;
	}
}

struct Failed {
	std::string message;
	size_t offset;
};

uint32_t word_at(const std::vector<uint8_t> &code, size_t pos, bool big) {
	const uint8_t *p = code.data() + pos;
	return big ? uint32_t(p[0]) << 24 | uint32_t(p[1]) << 16 | uint32_t(p[2]) << 8 | p[3]
			   : uint32_t(p[3]) << 24 | uint32_t(p[2]) << 16 | uint32_t(p[1]) << 8 | p[0];
}

float float_at(const std::vector<uint8_t> &code, size_t pos, bool big) {
	uint32_t bits = word_at(code, pos, big);
	float f;
	std::memcpy(&f, &bits, 4);
	return f;
}

std::string hex(size_t v) {
	char b[24];
	std::snprintf(b, sizeof b, "0x%zX", v);
	return b;
}

int32_t trunc32(double x) {
	if (!std::isfinite(x)) {
		return INT32_MIN;
	}
	// truncate, then wrap to 32 bits
	const double t = std::trunc(x);
	const double m = std::fmod(t, 4294967296.0);
	int64_t i = int64_t(m);
	return int32_t(uint32_t(int64_t(i) & 0xFFFFFFFF));
}

double floor_(double x) { return std::isfinite(x) ? std::floor(x) : x; }

double pow_(double a, double b) {
	const double r = std::pow(a, b);
	if (std::isnan(r) && !std::isnan(a) && !std::isnan(b)) {
		return a < 0 ? NAN : INFINITY;
	}
	return r;
}

double log_(double x) {
	if (x > 0) {
		return std::log(x);
	}
	return x == 0 ? -INFINITY : NAN;
}

double diminishing(double a, double b, double c) {
	const double s = f32(a + 6);
	if (s < EPSILON) {
		return 0.0;
	}
	const double ratio = f32(f32(log_(s)) / DIMINISHING_LN4);
	return b + f32(c - b) * f32(ratio - DIMINISHING_LOG4_7);
}

struct Run {
	std::vector<double> items;
	FormulaContext &ctx;
	explicit Run(FormulaContext &c) : ctx(c) {}
	void note(const std::string &message, size_t pos) { ctx.warnings.push_back(message + " (offset " + hex(pos) + ")"); }
	void push(double v, size_t pos) {
		if (int(items.size()) >= STACK_LIMIT) {
			note("formula stack overflow, value dropped", pos);
			return;
		}
		items.push_back(f32(v));
	}
	double pop(size_t pos) {
		if (items.empty()) {
			note("formula stack underflow, 0 used", pos);
			return 0.0;
		}
		double v = items.back();
		items.pop_back();
		return v;
	}
};

uint32_t draw(FormulaContext &ctx, size_t pos) {
	if (!ctx.random_word) {
		throw Failed{ "context has no random source", pos };
	}
	return ctx.random_word();
}

// The context's random flags: true and the bound when forced.
bool forced(FormulaContext &ctx, double minimum, double maximum, double &out, size_t pos) {
	const std::string &mode = ctx.random_mode;
	if (mode.empty()) {
		return false;
	}
	if (mode.rfind("draw_", 0) == 0) {
		draw(ctx, pos);
	}
	out = mode.size() >= 7 && mode.compare(mode.size() - 7, 7, "maximum") == 0 ? maximum : minimum;
	return true;
}

double range_int(int32_t low, int32_t span, FormulaContext &ctx, size_t pos) {
	double f;
	if (forced(ctx, double(low), double(int64_t(low) + span), f, pos)) {
		return f;
	}
	const uint32_t word = draw(ctx, pos);
	const uint32_t modulus = uint32_t(span) + 1;
	// computed in 32 bits and converted as unsigned, so a negative sum becomes huge
	return double(uint32_t(uint32_t(low) + (modulus ? word % modulus : word)));
}

double range_float(double a, double b, FormulaContext &ctx, size_t pos) {
	double f;
	if (forced(ctx, a, f32(a + b), f, pos)) {
		return f;
	}
	return a + b * f32(f32(double(draw(ctx, pos))) * RANDOM_SCALE);
}

double call(int fn, const std::vector<double> &args, FormulaContext &ctx, Run &run, size_t pos) {
	switch (fn) {
		case 0: return args[0] < args[1] ? args[0] : args[1];
		case 1: return args[0] > args[1] ? args[0] : args[1];
		case 2: return args[0] < args[1] ? args[1] : (args[0] > args[2] ? args[2] : args[0]);
		case 3: return range_int(trunc32(args[0]), trunc32(args[1]), ctx, pos);
		case 4: {
			if (args[1] < args[0]) {
				run.note("RandomInt with hi below lo", pos);
				return args[0];
			}
			const int32_t low = trunc32(args[0]);
			return range_int(low, int32_t(uint32_t(trunc32(args[1])) - uint32_t(low)), ctx, pos);
		}
		case 5: return floor_(args[0]);
		case 6: return diminishing(args[0], args[1], args[2]);
		case 7: return pow_(args[0], args[1]);
		case 8: return log_(args[0]);
		case 9: return range_float(args[0], args[1], ctx, pos);
		case 10:
			if (args[1] < args[0]) {
				run.note("RandomFloat with hi below lo", pos);
				return args[0];
			}
			return range_float(args[0], f32(args[1] - args[0]), ctx, pos);
		default:
			if (!ctx.table) {
				throw Failed{ "context has no Table", pos };
			}
			return ctx.table(trunc32(args[0]), trunc32(args[1]));
	}
}

const PowerRecord *find_record(const Power &p, uint32_t tag, const FormulaContext &ctx) {
	if (ctx.pvp) {
		for (const char *name : { "PvpGeneral", "PvpContact0" }) {
			if (const PowerMap *m = p.map(name)) {
				if (const PowerRecord *r = m->get(tag)) {
					return r;
				}
			}
		}
	}
	if (const PowerMap *g = p.map("General")) {
		if (const PowerRecord *r = g->get(tag)) {
			return r;
		}
	}
	const PowerMap *c = p.map("Contact0");
	return c ? c->get(tag) : nullptr;
}

double run_code(const std::vector<uint8_t> &code, const std::string &build, FormulaContext &ctx, const Power *power,
		int depth);

double nested_value(const PowerRecord *r, const Power &p, FormulaContext &ctx, int depth) {
	if (r == nullptr) {
		return 0.0;
	}
	if (r->type == POWER_TAG_INT) {
		return double(r->ivalue);
	}
	if (r->type == POWER_TAG_FLOAT) {
		return double(r->fvalue);
	}
	if (r->type == POWER_TAG_FORMULA) {
		if (r->code.empty()) {
			return 0.0;
		}
		FormulaContext *inner = ctx.nested ? ctx.nested(p) : &ctx;
		const double v = run_code(r->code, p.build, inner ? *inner : ctx, &p, depth);
		if (inner && inner != &ctx) {
			ctx.warnings.insert(ctx.warnings.end(), inner->warnings.begin(), inner->warnings.end());
			inner->warnings.clear();
		}
		return v;
	}
	ctx.warnings.push_back("tag " + hex(r->tag) + " has type " + std::to_string(r->type) + ", value taken as 0");
	return 0.0;
}

double identifier(uint32_t cls, uint32_t a, uint32_t b, uint32_t c, const std::string &build, FormulaContext &ctx,
		const Power *power, int depth, Run &run, size_t pos) {
	const uint32_t first = first_table(build);
	if (cls == CLASS_MONSTER_DAMAGE_TYPE || cls > first + LAST_CLASS_OFFSET) {
		throw Failed{ "identifier class " + std::to_string(cls) + " is not handled", pos };
	}
	if (cls >= first) {  // a formula table row: 0-13 as is, 15-23 one less (14 and 24-26 have none)
		const uint32_t i = cls - first;
		if (i < 14) {
			return double(i);
		}
		if (i >= 15 && i < 24) {
			return double(i - 1);
		}
	}
	const Power *target = nullptr;
	uint32_t tag = 0;
	if (cls == CLASS_OTHER_POWER) {
		target = a == CURRENT_POWER ? power : (ctx.power ? ctx.power(a) : nullptr);
		tag = b;
	} else if (cls >= CLASS_FIRST_SLOT && cls < first && power != nullptr) {
		target = power;
		tag = formula_tag(int(cls - CLASS_FIRST_SLOT));
	}
	if (target == nullptr) {
		double v = 0;
		if (!ctx.identifier || !ctx.identifier(cls, a, b, c, v)) {
			throw Failed{ "no value for identifier class " + std::to_string(cls) + " a=" + std::to_string(int32_t(a)) +
					" b=" + std::to_string(int32_t(b)) + " c=" + std::to_string(int32_t(c)), pos };
		}
		return v;
	}
	if (depth >= RECURSION_LIMIT) {
		run.note("formula recursion reached 32, read gives 0", pos);
		return 0.0;
	}
	return nested_value(find_record(*target, tag, ctx), *target, ctx, depth + 1);
}

double execute(const std::vector<uint8_t> &code, const std::string &build, FormulaContext &ctx, const Power *power,
		int depth) {
	const bool big = build != "switch";
	Run run(ctx);
	const size_t size = code.size();
	size_t pos = 0;
	while (true) {
		if (pos + 4 > size) {
			throw Failed{ "formula ran off the end without END", pos };
		}
		const uint8_t op = code[pos];
		const size_t at = pos;
		pos += 4 + size_t(operand_words(op)) * 4;
		if (pos > size && operand_words(op)) {
			throw Failed{ "operand runs past the code", at };
		}
		if (op == 0) {
			if (run.items.empty()) {
				throw Failed{ "END on an empty stack", at };
			}
			return run.items.back();
		}
		if (op == 15) {
			throw Failed{ "opcode 15 is fatal", at };
		}
		if (op == 2 || op == 3 || op > 17) {
			throw Failed{ "opcode " + std::to_string(op) + " is invalid", at };
		}
		if (op == 1) {
			const int fn = code[at + 4];
			if (fn > 11) {
				run.note("unknown function " + std::to_string(fn), at);
				run.push(0.0, at);
				continue;
			}
			std::vector<double> args(FUNCTION_ARGS[fn]);
			for (int i = FUNCTION_ARGS[fn] - 1; i >= 0; i--) {
				args[i] = run.pop(at);
			}
			run.push(call(fn, args, ctx, run, at), at);
		} else if (op == 4) {
			run.push(identifier(word_at(code, at + 4, big), 0, 0, 0, build, ctx, power, depth, run, at), at);
		} else if (op == 5) {
			run.push(identifier(word_at(code, at + 4, big), word_at(code, at + 8, big), word_at(code, at + 12, big),
							 word_at(code, at + 16, big), build, ctx, power, depth, run, at),
					at);
		} else if (op == 6) {
			run.push(double(float_at(code, at + 4, big)), at);
		} else if (op == 16) {
			run.push(-run.pop(at), at);
		} else if (op == 17) {
			const double when_false = run.pop(at), when_true = run.pop(at), cond = run.pop(at);
			run.push(cond > EPSILON ? when_true : when_false, at);
		} else {
			const double bv = run.pop(at), av = run.pop(at);
			double v = 0;
			switch (op) {
				case 7: v = av < bv; break;
				case 8: v = av > bv; break;
				case 9: v = std::fabs(av - bv) < EPSILON; break;
				case 10: v = std::fabs(av - bv) >= EPSILON; break;
				case 11: v = av + bv; break;
				case 12: v = av - bv; break;
				case 13: v = av * bv; break;
				default: v = bv != 0 ? av / bv : 0.0; break;
			}
			run.push(v, at);
		}
	}
}

double run_code(const std::vector<uint8_t> &code, const std::string &build, FormulaContext &ctx, const Power *power,
		int depth) {
	if (code.empty()) {
		return 0.0;
	}
	try {
		return execute(code, build, ctx, power, depth);
	} catch (const Failed &f) {
		ctx.warnings.push_back(f.message + " (offset " + hex(f.offset) + ")");
		return 0.0;
	}
}

std::string class_name(uint32_t cls, const std::string &build) {
	switch (cls) {
		case 0: return "Attribute";
		case 1: return "SkillLevel";
		case 2: return "ItemLevel";
		case 3: return "GizmoOrMonsterLevel";
		case 4: return "PreviousSkillLevel";
		case 5: return "MonsterDamageType";
		case 22: return "OtherPowerTag";
		default: break;
	}
	static const char *const TYPES[] = { "Physical", "Fire", "Lightning", "Cold", "Poison", "Arcane", "Holy", "Siege" };
	if (cls >= 6 && cls <= 21) {
		const uint32_t index = (cls - 6) / 2;
		return std::string("MonsterDamage") + TYPES[index] + ((cls - 6) % 2 ? "Delta" : "Min");
	}
	const uint32_t first = first_table(build);
	if (cls < first) {
		return "ScriptSlot" + std::to_string(cls - CLASS_FIRST_SLOT);
	}
	const uint32_t index = cls - first;
	if (index < 7) {
		return "DmgTier" + std::to_string(index + 1);
	}
	switch (index) {
		case 7: return "Healing";
		case 8: return "WDCost";
		case 9: return "RuneDamageBonus";
		case 14: return "HealthMin";
		case 15: return "LegendaryProcDmg";
		case 16: return "OffhandDmgMinMin";
		case 24: return "AreaDamageMin";
		case 25: return "AreaDamageDelta";
		case 26: return "TraitActive";
		default: return "Table" + std::to_string(index);
	}
}

}  // namespace

double evaluate_tag(const Power &power, uint32_t tag, FormulaContext &ctx) {
	const PowerRecord *r = find_record(power, tag, ctx);
	if (r == nullptr) {
		return 0.0;
	}
	if (r->type == POWER_TAG_FORMULA) {
		return r->code.empty() ? 0.0 : run_code(r->code, power.build, ctx, &power, 1);
	}
	return nested_value(r, power, ctx, 1);
}

double evaluate_code(const std::vector<uint8_t> &code, const std::string &build, FormulaContext &ctx) {
	return run_code(code, build, ctx, nullptr, 0);
}

std::string disassemble(const std::vector<uint8_t> &code, const std::string &build) {
	const bool big = build != "switch";
	std::string out;
	size_t pos = 0;
	char line[160];
	while (pos + 4 <= code.size()) {
		const uint8_t op = code[pos];
		const int words = operand_words(op);
		std::string text = op <= 17 ? OP_NAMES[op] : "OP" + std::to_string(op);
		const size_t args = pos + 4;
		if (args + size_t(words) * 4 > code.size()) {
			text += " <operands run past the code>";
		} else if (op == 1) {
			const int fn = code[args];
			text += std::string(" ") + (fn <= 11 ? FUNCTION_NAMES[fn] : ("fn#" + std::to_string(fn)).c_str());
		} else if (op == 5) {
			const uint32_t cls = word_at(code, args, big);
			std::snprintf(line, sizeof line, " class=%u a=%d b=%d c=%d ; %s", cls, int32_t(word_at(code, args + 4, big)),
					int32_t(word_at(code, args + 8, big)), int32_t(word_at(code, args + 12, big)),
					class_name(cls, build).c_str());
			text += line;
		} else if (op == 4) {
			const uint32_t cls = word_at(code, args, big);
			text += " class=" + std::to_string(cls) + " ; " + class_name(cls, build);
		} else if (op == 6) {
			std::snprintf(line, sizeof line, " %.9g", double(float_at(code, args, big)));
			text += line;
		}
		std::snprintf(line, sizeof line, "%04zX  ", pos);
		out += line + text + "\n";
		if (args + size_t(words) * 4 > code.size() || op == 0 || op > 17) {
			break;
		}
		pos = args + size_t(words) * 4;
	}
	return out;
}

}  // namespace d3
