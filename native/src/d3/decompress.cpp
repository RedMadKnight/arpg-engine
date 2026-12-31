#include "decompress.h"

#include <algorithm>
#include <array>

namespace d3 {

namespace {

bool fail(std::string *error, const char *message) {
	if (error) {
		*error = message;
	}
	return false;
}

struct BitsIn {
	const uint8_t *data;
	size_t size;
	size_t pos = 0;
	uint32_t held = 0;
	int count = 0;
	bool over = false;

	uint32_t get(int n) {  // n <= 24, most significant bit first
		while (count < n) {
			if (pos >= size) {
				over = true;
				held <<= 8;
			} else {
				held = (held << 8) | data[pos++];
			}
			count += 8;
		}
		count -= n;
		return (held >> count) & ((1u << n) - 1);
	}
};

const int BZ_MAX_BITS = 20;

struct BzTable {
	int32_t limit[BZ_MAX_BITS + 2];
	int32_t base[BZ_MAX_BITS + 2];
	std::array<uint16_t, 258> symbols;
	int shortest = 0, longest = 0;
};

}  // namespace

bool bzip2_decompress(const uint8_t *data, size_t size, size_t limit, std::vector<uint8_t> &out, std::string *error) {
	out.clear();
	if (size < 4 || data[0] != 'B' || data[1] != 'Z' || data[2] != 'h' || data[3] < '1' || data[3] > '9') {
		return fail(error, "not a bzip2 stream");
	}
	const uint32_t block_max = uint32_t(data[3] - '0') * 100000;
	BitsIn in{ data, size, 4 };
	std::vector<uint32_t> tt;
	std::vector<uint8_t> selectors;
	while (!in.over) {
		const uint32_t hi = in.get(24), lo = in.get(24);
		if (hi == 0x177245 && lo == 0x385090) {  // the end of the stream
			return true;
		}
		if (hi != 0x314159 || lo != 0x265359) {
			return fail(error, "bzip2: no block where one should be");
		}
		in.get(16);  // the block's CRC, not checked: the archive has its own
		in.get(16);
		if (in.get(1)) {
			return fail(error, "bzip2: a randomised block");
		}
		const uint32_t origin = in.get(24);
		std::array<uint8_t, 256> used{};
		int used_count = 0;
		const uint32_t rows = in.get(16);
		for (int i = 0; i < 16; i++) {
			if (!(rows & (0x8000u >> i))) {
				continue;
			}
			const uint32_t row = in.get(16);
			for (int j = 0; j < 16; j++) {
				if (row & (0x8000u >> j)) {
					used[size_t(used_count++)] = uint8_t(i * 16 + j);
				}
			}
		}
		const int alphabet = used_count + 2;
		const int groups = int(in.get(3));
		const uint32_t selector_count = in.get(15);
		if (!used_count || groups < 2 || groups > 6 || !selector_count) {
			return fail(error, "bzip2: bad block tables");
		}
		std::array<uint8_t, 6> order{ 0, 1, 2, 3, 4, 5 };
		selectors.assign(selector_count, 0);
		for (uint8_t &s : selectors) {
			int j = 0;
			while (in.get(1)) {
				if (++j >= groups) {
					return fail(error, "bzip2: bad selector");
				}
			}
			const uint8_t g = order[size_t(j)];
			for (; j > 0; j--) {
				order[size_t(j)] = order[size_t(j - 1)];
			}
			order[0] = g;
			s = g;
		}
		std::vector<BzTable> tables(static_cast<size_t>(groups));
		for (BzTable &t : tables) {
			std::array<uint8_t, 258> lengths{};
			int len = int(in.get(5));
			for (int i = 0; i < alphabet; i++) {
				while (true) {
					if (len < 1 || len > BZ_MAX_BITS || in.over) {
						return fail(error, "bzip2: bad code length");
					}
					if (!in.get(1)) {
						break;
					}
					len += in.get(1) ? -1 : 1;
				}
				lengths[size_t(i)] = uint8_t(len);
			}
			t.shortest = BZ_MAX_BITS;
			t.longest = 1;
			int at = 0;
			std::array<int, BZ_MAX_BITS + 2> counts{};
			for (int i = 0; i < alphabet; i++) {
				t.shortest = std::min(t.shortest, int(lengths[size_t(i)]));
				t.longest = std::max(t.longest, int(lengths[size_t(i)]));
				counts[lengths[size_t(i)]]++;
			}
			for (int l = t.shortest; l <= t.longest; l++) {
				for (int i = 0; i < alphabet; i++) {
					if (lengths[size_t(i)] == l) {
						t.symbols[size_t(at++)] = uint16_t(i);
					}
				}
			}
			int32_t code = 0, first = 0;
			for (int l = t.shortest; l <= t.longest; l++) {
				t.base[l] = first - code;
				code += counts[size_t(l)];
				first += counts[size_t(l)];
				t.limit[l] = code - 1;
				code <<= 1;
			}
		}
		std::array<uint8_t, 256> mtf{};
		for (int i = 0; i < used_count; i++) {
			mtf[size_t(i)] = used[size_t(i)];
		}
		tt.clear();
		size_t selector = 0;
		int left = 0;
		const BzTable *t = nullptr;
		uint64_t run = 0, weight = 1;
		while (true) {
			if (!left) {
				if (selector >= selectors.size()) {
					return fail(error, "bzip2: the selectors run out");
				}
				t = &tables[selectors[selector++]];
				left = 50;
			}
			left--;
			int l = t->shortest;
			int32_t code = int32_t(in.get(l));
			while (l <= t->longest && code > t->limit[l]) {
				code = (code << 1) | int32_t(in.get(1));
				l++;
			}
			const int32_t place = l <= t->longest ? code + t->base[l] : -1;
			if (place < 0 || place >= alphabet || in.over) {
				return fail(error, "bzip2: bad code");
			}
			const int symbol = t->symbols[size_t(place)];
			if (symbol <= 1) {  // a run of the front byte, its length in base 2 with digits 1 and 2
				run += weight << symbol;
				weight <<= 1;
				if (run > block_max) {
					return fail(error, "bzip2: a run past the block");
				}
				continue;
			}
			if (run) {
				if (tt.size() + run > block_max) {
					return fail(error, "bzip2: a run past the block");
				}
				tt.insert(tt.end(), size_t(run), mtf[0]);
				run = 0;
				weight = 1;
			}
			if (symbol == alphabet - 1) {
				break;
			}
			if (tt.size() >= block_max) {
				return fail(error, "bzip2: the block is too long");
			}
			const uint8_t b = mtf[size_t(symbol - 1)];
			for (int i = symbol - 1; i > 0; i--) {
				mtf[size_t(i)] = mtf[size_t(i - 1)];
			}
			mtf[0] = b;
			tt.push_back(b);
		}
		if (origin >= tt.size()) {
			return fail(error, "bzip2: bad origin");
		}
		std::array<uint32_t, 256> starts{};
		for (uint32_t v : tt) {
			starts[v & 0xFF]++;
		}
		uint32_t sum = 0;
		for (uint32_t &s : starts) {
			const uint32_t n = s;
			s = sum;
			sum += n;
		}
		for (uint32_t i = 0; i < tt.size(); i++) {
			tt[starts[tt[i] & 0xFF]++] |= i << 8;
		}
		uint32_t next = tt[origin] >> 8;
		int same = 0, last = -1;
		for (size_t i = 0; i < tt.size(); i++) {
			const uint32_t v = tt[next];
			const uint8_t b = uint8_t(v & 0xFF);
			next = v >> 8;
			if (same == 4) {  // four alike, then how many more
				if (out.size() + b > limit) {
					return fail(error, "bzip2: more data than its size says");
				}
				out.insert(out.end(), b, uint8_t(last));
				same = 0;
				last = -1;
				continue;
			}
			same = int(b) == last ? same + 1 : 1;
			last = b;
			if (out.size() >= limit) {
				return fail(error, "bzip2: more data than its size says");
			}
			out.push_back(b);
		}
	}
	return fail(error, "bzip2: the data stops early");
}

namespace {

struct LzmaIn {
	const uint8_t *data;
	size_t size;
	size_t pos = 0;
	uint32_t range = 0xFFFFFFFF, code = 0;
	bool over = false;

	uint8_t byte() {
		if (pos >= size) {
			over = true;
			return 0;
		}
		return data[pos++];
	}
	void normalise() {
		if (range < (1u << 24)) {
			range <<= 8;
			code = (code << 8) | byte();
		}
	}
	int bit(uint16_t &p) {
		normalise();
		const uint32_t bound = (range >> 11) * p;
		if (code < bound) {
			range = bound;
			p = uint16_t(p + ((2048 - p) >> 5));
			return 0;
		}
		range -= bound;
		code -= bound;
		p = uint16_t(p - (p >> 5));
		return 1;
	}
	uint32_t direct(int n) {
		uint32_t v = 0;
		for (; n > 0; n--) {
			normalise();
			range >>= 1;
			const uint32_t b = code >= range ? 1 : 0;
			if (b) {
				code -= range;
			}
			v = (v << 1) | b;
		}
		return v;
	}
	uint32_t tree(uint16_t *p, int bits) {
		uint32_t m = 1;
		for (int i = 0; i < bits; i++) {
			m = (m << 1) | uint32_t(bit(p[m]));
		}
		return m - (1u << bits);
	}
	uint32_t tree_back(uint16_t *p, int bits) {
		uint32_t m = 1, v = 0;
		for (int i = 0; i < bits; i++) {
			const uint32_t b = uint32_t(bit(p[m]));
			m = (m << 1) | b;
			v |= b << i;
		}
		return v;
	}
};

struct LzmaLengths {
	uint16_t choice = 1024, choice2 = 1024;
	uint16_t low[16][8], mid[16][8], high[256];
	LzmaLengths() {
		std::fill(&low[0][0], &low[0][0] + 16 * 8, uint16_t(1024));
		std::fill(&mid[0][0], &mid[0][0] + 16 * 8, uint16_t(1024));
		std::fill(high, high + 256, uint16_t(1024));
	}
	uint32_t read(LzmaIn &in, uint32_t pos_state) {  // less the shortest, 2
		if (!in.bit(choice)) {
			return in.tree(low[pos_state], 3);
		}
		if (!in.bit(choice2)) {
			return 8 + in.tree(mid[pos_state], 3);
		}
		return 16 + in.tree(high, 8);
	}
};

}  // namespace

bool lzma_decompress(const uint8_t *props, const uint8_t *data, size_t size, size_t size_out,
		std::vector<uint8_t> &out, std::string *error) {
	out.clear();
	int d = props[0];
	if (d >= 9 * 5 * 5) {
		return fail(error, "LZMA: bad properties");
	}
	const int lc = d % 9;
	d /= 9;
	const uint32_t lp_mask = (1u << (d % 5)) - 1, pb_mask = (1u << (d / 5)) - 1;
	std::vector<uint16_t> literals(size_t(0x300) << (lc + d % 5), 1024);
	auto fresh = [](uint16_t *p, size_t n) { std::fill(p, p + n, uint16_t(1024)); };
	uint16_t is_match[12][16], is_rep[12], is_rep0[12], is_rep1[12], is_rep2[12], is_rep0_long[12][16];
	uint16_t slots[4][64], specials[115], aligned[16];
	fresh(&is_match[0][0], 12 * 16);
	fresh(is_rep, 12);
	fresh(is_rep0, 12);
	fresh(is_rep1, 12);
	fresh(is_rep2, 12);
	fresh(&is_rep0_long[0][0], 12 * 16);
	fresh(&slots[0][0], 4 * 64);
	fresh(specials, 115);
	fresh(aligned, 16);
	LzmaLengths match_lengths, rep_lengths;
	LzmaIn in{ data, size };
	if (in.byte() != 0) {
		return fail(error, "LZMA: bad first byte");
	}
	for (int i = 0; i < 4; i++) {
		in.code = (in.code << 8) | in.byte();
	}
	out.reserve(std::min(size_out, size * 8));
	uint32_t reps[4] = { 0, 0, 0, 0 };
	int state = 0;
	while (out.size() < size_out) {
		if (in.over) {
			return fail(error, "LZMA: the data stops early");
		}
		const uint32_t pos_state = uint32_t(out.size()) & pb_mask;
		if (!in.bit(is_match[state][pos_state])) {
			const uint32_t before = out.empty() ? 0 : out.back();
			const uint32_t which = ((uint32_t(out.size()) & lp_mask) << lc) + (before >> (8 - lc));
			uint16_t *p = &literals[size_t(0x300) * which];
			uint32_t symbol = 1;
			if (state >= 7) {
				uint32_t at_match = out[out.size() - reps[0] - 1];
				do {
					const uint32_t match_bit = (at_match >> 7) & 1;
					at_match <<= 1;
					const uint32_t b = uint32_t(in.bit(p[((1 + match_bit) << 8) + symbol]));
					symbol = (symbol << 1) | b;
					if (match_bit != b) {
						break;
					}
				} while (symbol < 0x100);
			}
			while (symbol < 0x100) {
				symbol = (symbol << 1) | uint32_t(in.bit(p[symbol]));
			}
			out.push_back(uint8_t(symbol));
			state = state < 4 ? 0 : (state < 10 ? state - 3 : state - 6);
			continue;
		}
		uint32_t length;
		if (in.bit(is_rep[state])) {
			if (out.empty()) {
				return fail(error, "LZMA: a repeat before any data");
			}
			if (!in.bit(is_rep0[state])) {
				if (!in.bit(is_rep0_long[state][pos_state])) {
					if (reps[0] >= out.size()) {
						return fail(error, "LZMA: a distance past the start");
					}
					state = state < 7 ? 9 : 11;
					out.push_back(out[out.size() - reps[0] - 1]);
					continue;
				}
			} else {
				uint32_t distance;
				if (!in.bit(is_rep1[state])) {
					distance = reps[1];
				} else {
					if (!in.bit(is_rep2[state])) {
						distance = reps[2];
					} else {
						distance = reps[3];
						reps[3] = reps[2];
					}
					reps[2] = reps[1];
				}
				reps[1] = reps[0];
				reps[0] = distance;
			}
			length = rep_lengths.read(in, pos_state);
			state = state < 7 ? 8 : 11;
		} else {
			reps[3] = reps[2];
			reps[2] = reps[1];
			reps[1] = reps[0];
			length = match_lengths.read(in, pos_state);
			state = state < 7 ? 7 : 10;
			const uint32_t slot = in.tree(slots[std::min<uint32_t>(length, 3)], 6);
			uint32_t distance = slot;
			if (slot >= 4) {
				const int extra = int(slot >> 1) - 1;
				distance = (2 | (slot & 1)) << extra;
				if (slot < 14) {
					distance += in.tree_back(specials + distance - slot, extra);
				} else {
					distance += in.direct(extra - 4) << 4;
					distance += in.tree_back(aligned, 4);
				}
			}
			reps[0] = distance;
			if (distance == 0xFFFFFFFF) {  // the end marker
				return out.size() == size_out || fail(error, "LZMA: ends before its size");
			}
		}
		if (reps[0] >= out.size()) {
			return fail(error, "LZMA: a distance past the start");
		}
		for (uint32_t n = length + 2; n > 0 && out.size() < size_out; n--) {
			out.push_back(out[out.size() - reps[0] - 1]);
		}
	}
	return true;
}

bool sparse_decompress(const uint8_t *data, size_t size, size_t limit, std::vector<uint8_t> &out, std::string *error) {
	out.clear();
	if (size < 4) {
		return fail(error, "sparse: too short");
	}
	const size_t want = (size_t(data[0]) << 24) | (size_t(data[1]) << 16) | (size_t(data[2]) << 8) | data[3];
	if (want > limit) {
		return fail(error, "sparse: more data than its size says");
	}
	size_t pos = 4;
	while (pos < size && out.size() < want) {
		const uint8_t b = data[pos++];
		size_t n = size_t(b & 0x7F);
		if (b & 0x80) {  // n + 1 bytes as they are
			n = std::min(n + 1, want - out.size());
			if (pos + n > size) {
				return fail(error, "sparse: the data stops early");
			}
			out.insert(out.end(), data + pos, data + pos + n);
			pos += n;
		} else {  // n + 3 zeros
			out.insert(out.end(), std::min(n + 3, want - out.size()), uint8_t(0));
		}
	}
	return out.size() == want || fail(error, "sparse: the data stops early");
}

}  // namespace d3
