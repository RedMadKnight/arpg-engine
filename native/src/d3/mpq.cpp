#include "mpq.h"

#include "decompress.h"
#include "inflate.h"

#include <algorithm>
#include <array>
#include <cstring>

#ifdef _WIN32
#include <filesystem>
#endif

namespace d3 {

namespace {

const uint32_t FLAG_IMPLODE = 0x00000100, FLAG_COMPRESS = 0x00000200, FLAG_ENCRYPTED = 0x00010000,
			   FLAG_FIX_KEY = 0x00020000, FLAG_PATCH = 0x00100000, FLAG_SINGLE = 0x01000000,
			   FLAG_DELETED = 0x02000000, FLAG_CRC = 0x04000000, FLAG_EXISTS = 0x80000000;
const uint32_t HASH_A = 1, HASH_B = 2, HASH_KEY = 3;
const uint32_t MOST_ENTRIES = 1u << 24;
const uint64_t HEADER_WITHIN = 16u << 20;  // ours: the game's archives start with it

const std::array<uint32_t, 0x500> &crypt_table() {
	static const std::array<uint32_t, 0x500> table = [] {
		std::array<uint32_t, 0x500> t{};
		uint32_t seed = 0x00100001;
		for (size_t i = 0; i < 0x100; i++) {
			for (size_t j = i; j < 0x500; j += 0x100) {
				seed = (seed * 125 + 3) % 0x2AAAAB;
				const uint32_t high = (seed & 0xFFFF) << 16;
				seed = (seed * 125 + 3) % 0x2AAAAB;
				t[j] = high | (seed & 0xFFFF);
			}
		}
		return t;
	}();
	return table;
}

uint32_t hash_name(const std::string &name, uint32_t kind) {
	const auto &t = crypt_table();
	uint32_t a = 0x7FED7FED, b = 0xEEEEEEEE;
	for (char c : name) {
		uint8_t u = uint8_t(c == '/' ? '\\' : c);
		if (u >= 'a' && u <= 'z') {
			u = uint8_t(u - 'a' + 'A');
		}
		a = t[kind * 0x100 + u] ^ (a + b);
		b = u + a + b + (b << 5) + 3;
	}
	return a;
}

uint32_t le32(const uint8_t *p) {
	return uint32_t(p[0]) | (uint32_t(p[1]) << 8) | (uint32_t(p[2]) << 16) | (uint32_t(p[3]) << 24);
}
uint16_t le16(const uint8_t *p) { return uint16_t(p[0] | (p[1] << 8)); }
uint64_t le64(const uint8_t *p) { return uint64_t(le32(p)) | (uint64_t(le32(p + 4)) << 32); }

// Whole words only; the odd bytes at the end are stored as they are.
void decrypt(uint8_t *data, size_t size, uint32_t key) {
	const auto &t = crypt_table();
	uint32_t seed = 0xEEEEEEEE;
	for (size_t i = 0; i + 4 <= size; i += 4) {
		seed += t[0x400 + (key & 0xFF)];
		const uint32_t v = le32(data + i) ^ (key + seed);
		key = ((~key << 21) + 0x11111111) | (key >> 11);
		seed = v + seed + (seed << 5) + 3;
		data[i] = uint8_t(v);
		data[i + 1] = uint8_t(v >> 8);
		data[i + 2] = uint8_t(v >> 16);
		data[i + 3] = uint8_t(v >> 24);
	}
}

bool failed(std::string *error, const std::string &message) {
	if (error) {
		*error = message;
	}
	return false;
}

// A sector or whole unit packed to fewer bytes than it holds: its first byte says how, applied last first.
bool unpack(const uint8_t *data, size_t size, size_t want, std::vector<uint8_t> &out, std::string *error) {
	if (size == 0) {
		return failed(error, "an empty packed sector");
	}
	uint32_t how = data[0];
	std::vector<uint8_t> held(data + 1, data + size);
	if (how == 0x12) {  // LZMA stands alone: a filter byte (0), the properties, a 64-bit size
		if (held.size() < 14 || held[0] != 0) {
			return failed(error, "an LZMA sector with a filter");
		}
		return lzma_decompress(held.data() + 1, held.data() + 14, held.size() - 14, want, out, error);
	}
	if (how & ~uint32_t(0x32)) {
		return failed(error, "a compression this reader does not have (" + std::to_string(how) + ")");
	}
	if (!how) {
		out = std::move(held);
		return true;
	}
	if (how & 0x10) {
		std::vector<uint8_t> plain;
		if (!bzip2_decompress(held.data(), held.size(), want, plain, error)) {
			return false;
		}
		held = std::move(plain);
	}
	if (how & 0x02) {
		InflateResult r = zlib_inflate(held.data(), held.size(), std::min(want, held.size() * 8), want);
		if (!r.error.empty()) {
			return failed(error, r.error);
		}
		held = std::move(r.out);
	}
	if (how & 0x20) {
		std::vector<uint8_t> plain;
		if (!sparse_decompress(held.data(), held.size(), want, plain, error)) {
			return false;
		}
		held = std::move(plain);
	}
	out = std::move(held);
	return true;
}

std::string locale_of(uint16_t id) {
	switch (id) {
		case 0x404: return "zhTW";
		case 0x405: return "csCZ";
		case 0x407: return "deDE";
		case 0x409: return "enUS";
		case 0x40A: return "esES";
		case 0x40C: return "frFR";
		case 0x410: return "itIT";
		case 0x411: return "jaJP";
		case 0x412: return "koKR";
		case 0x415: return "plPL";
		case 0x416: return "ptBR";
		case 0x419: return "ruRU";
		case 0x804: return "zhCN";
		case 0x809: return "enGB";
		case 0x80A: return "esMX";
		case 0x816: return "ptPT";
		case 0: return "";
		default: return "0x" + std::to_string(id);  // not known: its own, so that it does not pass for the neutral one
	}
}

}  // namespace

MpqArchive::~MpqArchive() {
	if (file_) {
		std::fclose(file_);
	}
}

bool MpqArchive::fail(const std::string &message) {
	error_ = message;
	return false;
}

bool MpqArchive::read_at(uint64_t pos, size_t size, std::vector<uint8_t> &out) {
	if (pos > file_size_ || size > file_size_ - pos) {
		return false;
	}
	out.resize(size);
	std::lock_guard<std::mutex> lock(file_mutex_);
#ifdef _WIN32
	if (_fseeki64(file_, int64_t(pos), SEEK_SET) != 0) {
#else
	if (fseeko(file_, off_t(pos), SEEK_SET) != 0) {
#endif
		return false;
	}
	return size == 0 || std::fread(out.data(), 1, size, file_) == size;
}

// A table of 16-byte entries: encrypted, and packed as one unit when it takes fewer bytes than it holds.
bool MpqArchive::read_table(uint64_t pos, uint64_t packed, uint64_t size, const char *key, std::vector<uint32_t> &out) {
	std::vector<uint8_t> raw, plain;
	if (!read_at(start_ + pos, size_t(std::min(packed, size)), raw)) {
		return fail(std::string(key) + " runs past the end");
	}
	decrypt(raw.data(), raw.size(), hash_name(key, HASH_KEY));
	if (packed < size) {
		std::string message;
		if (!unpack(raw.data(), raw.size(), size_t(size), plain, &message) || plain.size() != size) {
			return fail(std::string(key) + ": " + (message.empty() ? "wrong size" : message));
		}
		raw = std::move(plain);
	}
	out.resize(size_t(size / 4));
	for (size_t i = 0; i < out.size(); i++) {
		out[i] = le32(raw.data() + i * 4);
	}
	return true;
}

bool MpqArchive::open(const std::string &path) {
#ifdef _WIN32
	file_ = _wfopen(std::filesystem::u8path(path).c_str(), L"rb");
	if (file_) {
		_fseeki64(file_, 0, SEEK_END);
		file_size_ = uint64_t(_ftelli64(file_));
	}
#else
	file_ = std::fopen(path.c_str(), "rb");
	if (file_) {
		fseeko(file_, 0, SEEK_END);
		file_size_ = uint64_t(ftello(file_));
	}
#endif
	if (!file_) {
		return fail("cannot open the file");
	}
	std::vector<uint8_t> h;
	bool found = false;
	for (uint64_t at = 0; at + 32 <= file_size_ && at < HEADER_WITHIN && !found; at += 0x200) {  // at a 512-byte step
		if (!read_at(at, 32, h)) {
			break;
		}
		if (h[0] == 'M' && h[1] == 'P' && h[2] == 'Q' && h[3] == 0x1B) {  // user data first: it says where
			start_ = at + le32(h.data() + 8);
			if (!read_at(start_, 32, h)) {
				return fail("the header its user data names is past the end");
			}
			found = h[0] == 'M' && h[1] == 'P' && h[2] == 'Q' && h[3] == 0x1A;
			if (!found) {
				return fail("no header where its user data says");
			}
		} else if (h[0] == 'M' && h[1] == 'P' && h[2] == 'Q' && h[3] == 0x1A) {
			start_ = at;
			found = true;
		}
	}
	if (!found) {
		return fail("not an MPQ archive");
	}
	const uint32_t version = le16(h.data() + 12);
	const uint32_t shift = le16(h.data() + 14);
	if (version > 3 || shift > 15) {
		return fail("header version " + std::to_string(version) + ", sector shift " + std::to_string(shift));
	}
	sector_size_ = 512u << shift;
	uint64_t hash_pos = le32(h.data() + 16), block_pos = le32(h.data() + 20), high_pos = 0;
	const uint64_t hash_count = le32(h.data() + 24), block_count = le32(h.data() + 28);
	uint64_t hash_packed = hash_count * 16, block_packed = block_count * 16, high_packed = block_count * 2;
	if (version >= 1) {
		if (!read_at(start_, 44, h)) {
			return fail("the header is cut");
		}
		high_pos = le64(h.data() + 32);
		hash_pos |= uint64_t(le16(h.data() + 40)) << 32;
		block_pos |= uint64_t(le16(h.data() + 42)) << 32;
	}
	if (version >= 3) {
		if (!read_at(start_, 0x5C, h)) {
			return fail("the header is cut");
		}
		hash_packed = le64(h.data() + 0x44);
		block_packed = le64(h.data() + 0x4C);
		high_packed = le64(h.data() + 0x54);
	}
	if (!hash_pos || !hash_count) {
		return fail("only HET and BET tables, which are not read");
	}
	if (hash_count > MOST_ENTRIES || block_count > MOST_ENTRIES || (hash_count & (hash_count - 1))) {
		return fail("bad table sizes");
	}
	std::vector<uint32_t> words;
	if (!read_table(hash_pos, hash_packed, hash_count * 16, "(hash table)", words)) {
		return false;
	}
	for (size_t i = 0; i < hash_count; i++) {
		const uint32_t *w = &words[i * 4];
		hashes_.push_back({ w[0], w[1], uint16_t(w[2] & 0xFFFF), uint16_t(w[2] >> 16), w[3] });
	}
	if (!read_table(block_pos, block_packed, block_count * 16, "(block table)", words)) {
		return false;
	}
	std::vector<uint8_t> high;
	if (high_pos) {
		const size_t size = size_t(block_count * 2);
		if (high_pos > file_size_ || !read_at(start_ + high_pos, size_t(std::min<uint64_t>(high_packed, size)), high)) {
			return fail("the high part of the block table runs past the end");
		}
		if (high.size() < size) {
			std::vector<uint8_t> plain;
			std::string message;
			if (!unpack(high.data(), high.size(), size, plain, &message) || plain.size() != size) {
				return fail("the high part of the block table: " + (message.empty() ? "wrong size" : message));
			}
			high = std::move(plain);
		}
	}
	for (size_t i = 0; i < block_count; i++) {
		const uint32_t *w = &words[i * 4];
		const uint64_t top = high.empty() ? 0 : uint64_t(le16(high.data() + i * 2)) << 32;
		blocks_.push_back({ top | w[0], w[1], w[2], w[3] });
	}
	file_of_hash_.assign(hashes_.size(), -1);
	for (size_t i = 0; i < hashes_.size(); i++) {
		const Hash &e = hashes_[i];
		if (e.block >= blocks_.size() || !(blocks_[e.block].flags & FLAG_EXISTS)) {
			continue;  // free, removed, or a block that holds nothing
		}
		const Block &b = blocks_[e.block];
		ArchiveFile f;
		f.hash = i;
		f.size = b.size;
		f.count = 1;
		f.first = e.block;
		f.locale = locale_of(e.locale);
		f.patch = (b.flags & FLAG_PATCH) != 0;
		f.deleted = (b.flags & FLAG_DELETED) != 0;
		file_of_hash_[i] = int32_t(files_.size());
		files_.push_back(std::move(f));
		by_hash_.emplace(uint64_t(e.a) << 32 | e.b, int32_t(i));
	}
	learn_names({ "(listfile)", "(attributes)", "(signature)", "(patch_metadata)", "CoreTOC.dat", "TOC.dat" });
	for (const ArchiveFile &f : files_) {
		if (f.name >= 0 && names_[size_t(f.name)] == "(listfile)" && !f.patch) {
			std::vector<uint8_t> text;
			if (!read_file(f, 0, text, nullptr)) {
				break;
			}
			std::vector<std::string> listed;
			std::string line;
			for (uint8_t c : text) {
				if (c == '\r' || c == '\n' || c == ';' || c == 0) {
					if (!line.empty()) {
						listed.push_back(line);
					}
					line.clear();
				} else {
					line += char(c);
				}
			}
			if (!line.empty()) {
				listed.push_back(line);
			}
			learn_names(listed);
			break;
		}
	}
	return true;
}

void MpqArchive::learn_names(const std::vector<std::string> &more) {
	for (const std::string &name : more) {
		const auto hits = by_hash_.equal_range(uint64_t(hash_name(name, HASH_A)) << 32 | hash_name(name, HASH_B));
		int32_t known = -1;
		for (auto it = hits.first; it != hits.second; ++it) {
			ArchiveFile &f = files_[size_t(file_of_hash_[size_t(it->second)])];
			if (f.name >= 0) {
				continue;
			}
			if (known < 0) {
				known = int32_t(names_.size());
				names_.push_back(name);
			}
			f.name = known;
		}
	}
}

bool MpqArchive::read_file(const ArchiveFile &file, uint64_t, std::vector<uint8_t> &out, std::string *error) {
	out.clear();
	if (file.first >= blocks_.size()) {
		return failed(error, "no such block");
	}
	const Block &b = blocks_[size_t(file.first)];
	uint64_t at = start_ + b.offset;
	uint32_t size = b.size;
	uint64_t packed_size = b.packed;
	if (b.flags & FLAG_IMPLODE) {
		return failed(error, "an imploded file, which is not read");
	}
	std::vector<uint8_t> raw;
	if (b.flags & FLAG_PATCH) {  // before the data: the length of this, flags, the patch's size, its MD5
		if (!read_at(at, 28, raw)) {
			return failed(error, "the patch runs past the end");
		}
		const uint32_t head = le32(raw.data());
		size = le32(raw.data() + 8);
		at += head;
		packed_size -= std::min<uint64_t>(packed_size, head);
	}
	if (size == 0) {
		return true;
	}
	if (size > (1u << 31)) {
		return failed(error, "a size of " + std::to_string(size));
	}
	uint32_t key = 0;
	if (b.flags & FLAG_ENCRYPTED) {
		if (file.name < 0) {
			return failed(error, "encrypted, and its name is not known");
		}
		const std::string &full = names_[size_t(file.name)];
		const size_t slash = full.find_last_of("\\/");
		key = hash_name(slash == std::string::npos ? full : full.substr(slash + 1), HASH_KEY);
		if (b.flags & FLAG_FIX_KEY) {
			key = (key + uint32_t(b.offset)) ^ b.size;
		}
	}
	const bool packed = (b.flags & FLAG_COMPRESS) != 0;
	std::vector<uint8_t> part;
	if (b.flags & FLAG_SINGLE) {
		if (!read_at(at, size_t(packed ? packed_size : size), raw)) {
			return failed(error, "the data runs past the end");
		}
		if (key) {
			decrypt(raw.data(), raw.size(), key);
		}
		if (packed && raw.size() < size) {
			if (!unpack(raw.data(), raw.size(), size, out, error)) {
				return false;
			}
		} else {
			out = std::move(raw);
		}
		return out.size() == size || failed(error, "unpacked to " + std::to_string(out.size()) + " bytes of " +
				std::to_string(size));
	}
	if (!packed && (at > file_size_ || size > file_size_ - at)) {
		return failed(error, "the data runs past the end");
	}
	const size_t sectors = (size_t(size) + sector_size_ - 1) / sector_size_;
	std::vector<uint32_t> offsets;
	if (packed) {
		const size_t count = sectors + 1 + ((b.flags & FLAG_CRC) ? 1 : 0);
		if (!read_at(at, count * 4, raw)) {
			return failed(error, "the sector table runs past the end");
		}
		if (key) {
			decrypt(raw.data(), raw.size(), key - 1);
		}
		for (size_t i = 0; i <= sectors; i++) {
			offsets.push_back(le32(raw.data() + i * 4));
		}
	}
	for (size_t i = 0; packed && i < sectors; i++) {
		if (offsets[i + 1] < offsets[i] || offsets[i + 1] - offsets[i] > sector_size_ + 1) {
			return failed(error, "sector " + std::to_string(i) + ": bad offsets");
		}
	}
	const uint64_t from = packed ? offsets[0] : 0;
	const size_t held = packed ? size_t(offsets[sectors] - offsets[0]) : size_t(size);
	std::vector<uint8_t> whole;  // every sector in one read
	if (!read_at(at + from, held, whole)) {
		return failed(error, "the sectors run past the end");
	}
	out.reserve(std::min<uint64_t>(size, uint64_t(held) * 8));
	for (size_t i = 0; i < sectors; i++) {
		const size_t want = std::min<size_t>(sector_size_, size - i * sector_size_);
		const size_t first = packed ? size_t(offsets[i] - offsets[0]) : i * sector_size_;
		const size_t length = packed ? size_t(offsets[i + 1] - offsets[i]) : want;
		raw.assign(whole.begin() + ptrdiff_t(first), whole.begin() + ptrdiff_t(first + length));
		if (key) {
			decrypt(raw.data(), raw.size(), key + uint32_t(i));
		}
		if (packed && length < want) {
			std::string message;
			if (!unpack(raw.data(), raw.size(), want, part, &message)) {
				return failed(error, "sector " + std::to_string(i) + ": " + message);
			}
			raw.swap(part);
		}
		if (raw.size() != want) {
			return failed(error, "sector " + std::to_string(i) + ": " + std::to_string(raw.size()) + " bytes of " +
					std::to_string(want));
		}
		out.insert(out.end(), raw.begin(), raw.end());
	}
	return true;
}

// --- patches ---

void md5(const uint8_t *data, size_t size, uint8_t out[16]) {
	static const uint32_t K[64] = {
		0xd76aa478, 0xe8c7b756, 0x242070db, 0xc1bdceee, 0xf57c0faf, 0x4787c62a, 0xa8304613, 0xfd469501,
		0x698098d8, 0x8b44f7af, 0xffff5bb1, 0x895cd7be, 0x6b901122, 0xfd987193, 0xa679438e, 0x49b40821,
		0xf61e2562, 0xc040b340, 0x265e5a51, 0xe9b6c7aa, 0xd62f105d, 0x02441453, 0xd8a1e681, 0xe7d3fbc8,
		0x21e1cde6, 0xc33707d6, 0xf4d50d87, 0x455a14ed, 0xa9e3e905, 0xfcefa3f8, 0x676f02d9, 0x8d2a4c8a,
		0xfffa3942, 0x8771f681, 0x6d9d6122, 0xfde5380c, 0xa4beea44, 0x4bdecfa9, 0xf6bb4b60, 0xbebfbc70,
		0x289b7ec6, 0xeaa127fa, 0xd4ef3085, 0x04881d05, 0xd9d4d039, 0xe6db99e5, 0x1fa27cf8, 0xc4ac5665,
		0xf4292244, 0x432aff97, 0xab9423a7, 0xfc93a039, 0x655b59c3, 0x8f0ccc92, 0xffeff47d, 0x85845dd1,
		0x6fa87e4f, 0xfe2ce6e0, 0xa3014314, 0x4e0811a1, 0xf7537e82, 0xbd3af235, 0x2ad7d2bb, 0xeb86d391
	};
	static const int TURN[4][4] = { { 7, 12, 17, 22 }, { 5, 9, 14, 20 }, { 4, 11, 16, 23 }, { 6, 10, 15, 21 } };
	std::vector<uint8_t> tail(data + (size & ~size_t(63)), data + size);
	tail.push_back(0x80);
	while (tail.size() % 64 != 56) {
		tail.push_back(0);
	}
	for (int i = 0; i < 8; i++) {
		tail.push_back(uint8_t((uint64_t(size) * 8) >> (8 * i)));
	}
	uint32_t s[4] = { 0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476 };
	auto block = [&s](const uint8_t *p) {
		uint32_t a = s[0], b = s[1], c = s[2], d = s[3];
		for (uint32_t i = 0; i < 64; i++) {
			uint32_t f, g;
			if (i < 16) {
				f = (b & c) | (~b & d);
				g = i;
			} else if (i < 32) {
				f = (d & b) | (~d & c);
				g = (5 * i + 1) % 16;
			} else if (i < 48) {
				f = b ^ c ^ d;
				g = (3 * i + 5) % 16;
			} else {
				f = c ^ (b | ~d);
				g = (7 * i) % 16;
			}
			const uint32_t v = a + f + K[i] + le32(p + g * 4);
			const int turn = TURN[i / 16][i % 4];
			a = d;
			d = c;
			c = b;
			b += (v << turn) | (v >> (32 - turn));
		}
		s[0] += a;
		s[1] += b;
		s[2] += c;
		s[3] += d;
	};
	for (size_t i = 0; i + 64 <= size; i += 64) {
		block(data + i);
	}
	for (size_t i = 0; i < tail.size(); i += 64) {
		block(tail.data() + i);
	}
	for (int i = 0; i < 16; i++) {
		out[i] = uint8_t(s[i / 4] >> (8 * (i % 4)));
	}
}

bool apply_patch(const std::vector<uint8_t> &patch, const std::vector<uint8_t> &base, std::vector<uint8_t> &out,
		std::string *error) {
	// "PTCH", sizes (this, before, after); "MD5_", 40, the MD5 before and after; "XFRM", its size, the kind; the data
	const uint8_t *p = patch.data();
	if (patch.size() < 68 || std::memcmp(p, "PTCH", 4) || std::memcmp(p + 16, "MD5_", 4) || std::memcmp(p + 56, "XFRM", 4)) {
		return failed(error, "not a patch");
	}
	const size_t before = le32(p + 8), after = le32(p + 12);
	uint8_t sum[16];
	md5(base.data(), base.size(), sum);
	if (base.size() != before || std::memcmp(sum, p + 24, 16)) {
		return failed(error, "the patch is of another version of the file");
	}
	const size_t block = le32(p + 60);
	if (block < 12 || 56 + block > patch.size()) {
		return failed(error, "the patch is cut");
	}
	const uint8_t *data = p + 68;
	const size_t size = block - 12;
	out.clear();
	if (!std::memcmp(p + 64, "COPY", 4)) {
		out.assign(data, data + size);
	} else if (!std::memcmp(p + 64, "BSD0", 4)) {
		std::vector<uint8_t> plain;
		if (size >= 8 && !std::memcmp(data, "BSDIFF40", 8)) {
			plain.assign(data, data + size);
		} else {  // run-length packed: its size, then n + 1 bytes as they are (0x80) or n + 1 zeros
			if (size < 4) {
				return failed(error, "the patch is cut");
			}
			const size_t want = le32(data);
			if (want > (size_t(1) << 30) || want / 128 > size) {  // a byte gives 128 at most
				return failed(error, "a bad patch size");
			}
			size_t at = 4;
			while (at < size && plain.size() < want) {
				const uint8_t b = data[at++];
				size_t n = std::min<size_t>(size_t(b & 0x7F) + 1, want - plain.size());
				if (b & 0x80) {
					n = std::min(n, size - at);
					plain.insert(plain.end(), data + at, data + at + n);
					at += n;
				} else {
					plain.insert(plain.end(), n, uint8_t(0));
				}
			}
			plain.resize(want, 0);
		}
		if (plain.size() < 32 || std::memcmp(plain.data(), "BSDIFF40", 8)) {
			return failed(error, "the patch has no difference block");
		}
		const uint64_t control = le64(plain.data() + 8), differ = le64(plain.data() + 16), made = le64(plain.data() + 24);
		if (control > plain.size() || differ > plain.size() || 32 + control + differ > plain.size() || made != after) {
			return failed(error, "the patch's difference block is cut");
		}
		const uint8_t *steps = plain.data() + 32, *add = steps + control, *extra = add + differ;
		const uint8_t *add_end = extra, *extra_end = plain.data() + plain.size();
		int64_t old = 0;
		for (uint64_t c = 0; c + 12 <= control && out.size() < after; c += 12) {
			const uint32_t mix = le32(steps + c), copy = le32(steps + c + 4), move = le32(steps + c + 8);
			if (mix > size_t(add_end - add) || copy > size_t(extra_end - extra) || uint64_t(out.size()) + mix + copy > after) {
				return failed(error, "the patch's steps run past its data");
			}
			for (uint32_t i = 0; i < mix; i++, old++) {
				out.push_back(uint8_t(*add++ + (old >= 0 && old < int64_t(base.size()) ? base[size_t(old)] : 0)));
			}
			out.insert(out.end(), extra, extra + copy);
			extra += copy;
			old += (move & 0x80000000u) ? -int64_t(move & 0x7FFFFFFFu) : int64_t(move);
		}
	} else {
		return failed(error, "a kind of patch this reader does not have");
	}
	md5(out.data(), out.size(), sum);
	if (out.size() != after || std::memcmp(sum, p + 40, 16)) {
		return failed(error, "the patched file is not what the patch says");
	}
	return true;
}

}  // namespace d3
