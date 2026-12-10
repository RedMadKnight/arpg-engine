#include "d3/script.h"

#include <cstring>

#include "d3/view.h"

namespace d3 {

namespace {

const uint32_t SIGNATURE = 0xDEADBEEF;
const uint64_t ENTRY = 192, FILTER_AT = 8, FILTER_SIZE = 24, STRINGS_AT = 0x68, HANDLER_AT = 0xA8;
const int MAX_NESTING = 200;

bool no_value(int32_t kind) { return kind == -1 || kind == 0 || kind == 12 || kind == 20 || kind == 25; }

std::string pair_text(const bin::View &v, uint64_t at) {
	bin::Pair p = v.pair(at, "script string");
	if (p.size == 0 || p.file_offset() + p.size > v.size) {
		return std::string();
	}
	std::string s;
	for (uint64_t i = 0; i < p.size && v.data[p.file_offset() + i]; i++) {
		s.push_back(char(v.data[p.file_offset() + i]));
	}
	return s;
}

struct ChunkReader {
	const uint8_t *data;
	size_t size;
	uint64_t pos = 12;

	void need(uint64_t n, const char *what) const {
		if (pos + n > size) {
			bin::raise(std::string("Lua chunk ") + what + " runs past the end");
		}
	}
	uint8_t byte() {
		need(1, "byte");
		return data[pos++];
	}
	int32_t i32() {
		need(4, "int");
		uint32_t v = uint32_t(data[pos]) | uint32_t(data[pos + 1]) << 8 | uint32_t(data[pos + 2]) << 16 |
				uint32_t(data[pos + 3]) << 24;
		pos += 4;
		return int32_t(v);
	}
	uint64_t u64() {
		need(8, "size");
		uint64_t v = 0;
		for (int i = 7; i >= 0; i--) {
			v = v << 8 | data[pos + uint64_t(i)];
		}
		pos += 8;
		return v;
	}
	int32_t count(uint64_t width, const char *what) {
		int32_t n = i32();
		if (n < 0) {
			bin::raise(std::string("negative ") + what + " count");
		}
		need(uint64_t(n) * width, what);
		return n;
	}
	std::string string() {
		uint64_t n = u64();
		if (n == 0) {
			return std::string();
		}
		need(n, "string");
		if (data[pos + n - 1] != 0) {
			bin::raise("Lua string lacks its terminator");
		}
		std::string s(reinterpret_cast<const char *>(data + pos), size_t(n - 1));
		pos += n;
		return s;
	}
	std::unique_ptr<LuaFunction> function(int depth) {
		if (depth > MAX_NESTING) {
			bin::raise("Lua functions nested too deeply");
		}
		auto f = std::make_unique<LuaFunction>();
		string();  // source
		i32();  // line defined
		i32();  // last line defined
		f->upvalues = byte();
		f->params = byte();
		f->vararg = byte();
		f->max_stack = byte();
		int32_t n = count(4, "code");
		for (int32_t i = 0; i < n; i++) {
			f->code.push_back(uint32_t(i32()));
		}
		n = count(1, "constants");
		for (int32_t i = 0; i < n; i++) {
			LuaConstant c;
			c.kind = byte();
			if (c.kind == 1) {
				c.boolean = byte() != 0;
			} else if (c.kind == 3) {
				uint64_t bits = u64();
				std::memcpy(&c.number, &bits, 8);
			} else if (c.kind == 4) {
				c.text = string();
			} else if (c.kind != 0) {
				bin::raise("Lua constant type " + std::to_string(c.kind));
			}
			f->constants.push_back(std::move(c));
		}
		n = count(1, "prototypes");
		for (int32_t i = 0; i < n; i++) {
			f->protos.push_back(function(depth + 1));
		}
		n = count(4, "line info");
		pos += uint64_t(n) * 4;
		n = count(1, "locals");
		for (int32_t i = 0; i < n; i++) {
			string();
			i32();
			i32();
		}
		n = count(1, "upvalue names");
		for (int32_t i = 0; i < n; i++) {
			string();
		}
		return f;
	}
};

}  // namespace

bool parse_script(const uint8_t *data, size_t size, const std::string &build, Script &out, std::string &error) {
	out = Script();
	try {
		if (build != "switch") {
			bin::raise("only Switch scripts are read");
		}
		bin::View v{ data, size, false };
		v.need(0, 0x10 + 0x48, "script fixed part");
		if (v.u32(0) != SIGNATURE) {
			bin::raise("bad SNO signature");
		}
		int32_t count = v.i32(0x40);
		bin::Pair map = v.pair(0x30, "message map");
		if (count < 0 || uint64_t(map.size) != uint64_t(count) * ENTRY) {
			bin::raise("message map size " + std::to_string(map.size) + " for " + std::to_string(count) + " entries");
		}
		v.pair_data(map, "message map");
		for (int32_t i = 0; i < count; i++) {
			uint64_t base = map.file_offset() + uint64_t(i) * ENTRY;
			ScriptMessage m;
			m.event = v.i32(base);
			m.unique_id = v.i32(base + 4);
			for (int k = 0; k < 4; k++) {
				uint64_t at = base + FILTER_AT + uint64_t(k) * FILTER_SIZE;
				ScriptFilter &f = m.filters[k];
				f.value = v.u32(at);
				f.second = v.u32(at + 4);
				f.kind = v.i32(at + 16);
				if (!no_value(f.kind)) {
					f.text = pair_text(v, base + STRINGS_AT + uint64_t(k) * 16);
				}
			}
			m.handler = pair_text(v, base + HANDLER_AT);
			out.messages.push_back(std::move(m));
		}
		bin::Pair chunk = v.pair(0x20, "script pair");
		bin::View c = v.pair_data(chunk, "script pair");
		if (c.size > 0) {
			if (c.size < 12 || std::memcmp(c.data, "\x1BLuaQ", 5) != 0) {
				bin::raise("script pair does not address a Lua chunk");
			}
			if (c.data[5] != 0 || c.data[6] != 1 || c.data[7] != 4 || c.data[8] != 8 || c.data[9] != 4 ||
					c.data[10] != 8 || c.data[11] != 0) {
				bin::raise("Lua chunk header is not the Switch one");
			}
			ChunkReader r{ c.data, c.size };
			out.chunk = r.function(0);
		}
	} catch (const bin::FormatError &e) {
		error = e.what();
		return false;
	}
	return true;
}

}  // namespace d3
