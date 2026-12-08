// d3sno's ByteView and Pair: bounds-checked reads at explicit positions in either byte order.
// A format problem throws FormatError; each reader catches it at its public entry point.
#pragma once

#include <cstddef>
#include <cstdint>
#include <cstring>
#include <stdexcept>
#include <string>

namespace d3 {
namespace bin {

struct FormatError : std::runtime_error {
	using std::runtime_error::runtime_error;
};

[[noreturn]] inline void raise(const std::string &message) { throw FormatError(message); }

struct Pair {
	uint32_t offset = 0, size = 0;
	uint64_t file_offset() const { return uint64_t(offset) + 0x10; }
};

// d3sno's ByteView: values at explicit positions, never past the end.
struct View {
	const uint8_t *data;
	size_t size;
	bool big;

	void need(uint64_t pos, uint64_t n, const char *what) const {
		if (pos + n > size) {
			raise(std::string(what) + ": " + std::to_string(n) + " bytes run past the end");
		}
	}
	uint16_t u16(uint64_t pos, const char *what = "read") const {
		need(pos, 2, what);
		const uint8_t *p = data + pos;
		return big ? uint16_t(p[0] << 8 | p[1]) : uint16_t(p[1] << 8 | p[0]);
	}
	uint32_t u32(uint64_t pos, const char *what = "read") const {
		need(pos, 4, what);
		const uint8_t *p = data + pos;
		return big ? uint32_t(p[0]) << 24 | uint32_t(p[1]) << 16 | uint32_t(p[2]) << 8 | p[3]
				   : uint32_t(p[3]) << 24 | uint32_t(p[2]) << 16 | uint32_t(p[1]) << 8 | p[0];
	}
	int32_t i32(uint64_t pos, const char *what = "read") const { return int32_t(u32(pos, what)); }
	int16_t i16(uint64_t pos, const char *what = "read") const { return int16_t(u16(pos, what)); }
	float f32(uint64_t pos, const char *what = "read") const {
		uint32_t bits = u32(pos, what);
		float f;
		std::memcpy(&f, &bits, 4);
		return f;
	}
	Pair pair(uint64_t pos, const char *what = "pair") const { return { u32(pos, what), u32(pos + 4, what) }; }
	// The bytes a pair addresses, as a view in the same order.
	View pair_data(const Pair &p, const char *what = "pair") const {
		if (p.size == 0) {
			if (p.offset != 0 && p.file_offset() > size) {
				raise(std::string(what) + ": offset past the end");
			}
			return { data, 0, big };
		}
		if (p.file_offset() + p.size > size) {
			raise(std::string(what) + ": data runs past the end of the file");
		}
		return { data + p.file_offset(), p.size, big };
	}
	View sub(uint64_t pos, uint64_t n) const {  // caller checked the bounds
		return { data + pos, size_t(n), big };
	}
	uint16_t le16(uint64_t pos) const {  // texture coordinates are little-endian on every build
		need(pos, 2, "read");
		return uint16_t(data[pos + 1] << 8 | data[pos]);
	}
};

}  // namespace bin
}  // namespace d3
