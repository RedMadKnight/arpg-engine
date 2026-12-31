// Scripts (.scr, group 35), ported from d3sno scripts.py and luachunk.py. A script is a message map
// (pair +0x30, count +0x40; Switch entries of 192 bytes: event id +0, unique id +4, four filters from
// +8, 24 bytes each: value +0, second value +4, kind +16; the filters' string pairs from +0x68, 16
// bytes apart; the handler name's pair +0xA8) and a compiled Lua 5.1 chunk (pair +0x20; header
// "\x1BLuaQ", format 0, little-endian on Switch with 4-byte ints, 8-byte size_t, 4-byte
// instructions and 8-byte numbers). Filter kinds with a float value: 2; a float range: 3, 22; no
// value: -1, 0, 12, 20, 25 (d3sno _NO_VALUE_KINDS); others an integer or a handle.
#pragma once

#include <cstddef>
#include <cstdint>
#include <memory>
#include <string>
#include <vector>

namespace d3 {

struct ScriptFilter {
	int32_t kind = -1;
	uint32_t value = 0, second = 0;
	std::string text;
};

struct ScriptMessage {
	int32_t event = -1, unique_id = 0;
	uint32_t flags = 0;  // listener flags: bit 0 no attachment before the arguments, bit 1 heard once
	int32_t count = 0;   // heard so many times first
	ScriptFilter filters[4];
	std::string handler;
};

struct LuaConstant {
	int kind = 0;  // 0 nil, 1 boolean, 3 number, 4 string
	bool boolean = false;
	double number = 0.0;
	std::string text;
};

struct LuaFunction {
	int upvalues = 0, params = 0, vararg = 0, max_stack = 0;
	std::vector<uint32_t> code;
	std::vector<LuaConstant> constants;
	std::vector<std::unique_ptr<LuaFunction>> protos;
};

struct Script {
	std::vector<ScriptMessage> messages;
	std::unique_ptr<LuaFunction> chunk;  // null: no chunk
};

bool parse_script(const uint8_t *data, size_t size, const std::string &build, Script &out, std::string &error);
// A conversation's compiled chunk (.cnv, Switch: the script pair at 0xE8); null without one.
bool parse_conversation_script(const uint8_t *data, size_t size, const std::string &build, std::unique_ptr<LuaFunction> &out,
		std::string &error);

// A power's compiled chunk (.pow, Switch: the script pair at 0x310, the chunk at its offset + 0x10); null
// when the power has none.
bool parse_power_script(const uint8_t *data, size_t size, const std::string &build, std::unique_ptr<LuaFunction> &out,
		std::string &error);

// A conductor (.con, group 54; d3sno ConductorDefinition): phases (pair +0x20 of the record, count
// +0x0C, 32 bytes each: hash +0, sequences pair +16, count +24), each sequence (32 bytes: repeatable
// +0, its message map pair +16, count +24) started by its message map's message (event -1: when its
// phase begins); the compiled chunk (pair +0x38) holds Phase_<p>_Init and
// Phase_<p>_Sequence_<s>_Start / _Interrupted. Run Only Once at +0x10.
struct ConductorSequence {
	bool repeatable = false;
	std::vector<ScriptMessage> messages;
};

struct ConductorPhase {
	uint32_t hash = 0;
	std::vector<ConductorSequence> sequences;
};

struct Conductor {
	bool run_once = false;
	std::vector<ConductorPhase> phases;
	std::unique_ptr<LuaFunction> chunk;
};

bool parse_conductor(const uint8_t *data, size_t size, const std::string &build, Conductor &out, std::string &error);

}  // namespace d3
