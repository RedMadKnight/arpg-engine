#include "cpk.h"

#include "inflate.h"

#include <algorithm>

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#endif

namespace d3 {

namespace {

const uint64_t CIPHER_SEED = 0x873AE8E53C11D761ull;
const size_t SECTOR_CACHE = 16;  // per archive, shared by the D3Games that share the folder

std::FILE *open_utf8(const std::string &path) {
#ifdef _WIN32
	int n = MultiByteToWideChar(CP_UTF8, 0, path.c_str(), -1, nullptr, 0);
	std::wstring wide(n > 0 ? n : 1, L'\0');
	MultiByteToWideChar(CP_UTF8, 0, path.c_str(), -1, wide.data(), n);
	return _wfopen(wide.c_str(), L"rb");
#else
	return std::fopen(path.c_str(), "rb");
#endif
}

int seek64(std::FILE *f, uint64_t pos) {
#ifdef _WIN32
	return _fseeki64(f, int64_t(pos), SEEK_SET);
#else
	return fseeko(f, off_t(pos), SEEK_SET);
#endif
}

uint64_t size_of(std::FILE *f) {
#ifdef _WIN32
	_fseeki64(f, 0, SEEK_END);
	return uint64_t(_ftelli64(f));
#else
	fseeko(f, 0, SEEK_END);
	return uint64_t(ftello(f));
#endif
}

uint64_t ceil_div(uint64_t a, uint64_t b) { return (a + b - 1) / b; }


// Whole bytes in either byte order.
struct Bytes {
	const uint8_t *data;
	size_t size;
	bool big;

	uint64_t un(size_t pos, int n) const {
		uint64_t v = 0;
		for (int i = 0; i < n; i++) {
			uint64_t b = data[pos + i];
			v |= big ? b << (8 * (n - 1 - i)) : b << (8 * i);
		}
		return v;
	}
	uint32_t u16(size_t pos) const { return uint32_t(un(pos, 2)); }
	uint32_t u32(size_t pos) const { return uint32_t(un(pos, 4)); }
	uint64_t u64(size_t pos) const { return un(pos, 8); }
};

// MSB-first bit fields from a bit position (the CPK tables).
class BitReader {
public:
	BitReader(const uint8_t *data, size_t size, uint64_t bit) :
			data_(data), size_(size), bit_(bit) {}

	bool read(uint32_t width, uint64_t &value) {
		value = 0;
		if (width == 0) {
			return true;
		}
		if (((bit_ + width + 7) >> 3) > size_) {
			return false;
		}
		uint32_t left = width;
		while (left) {
			uint64_t byte = data_[bit_ >> 3];
			uint32_t inner = uint32_t(bit_ & 7);
			uint32_t avail = 8 - inner;
			uint32_t take = std::min(avail, left);
			uint64_t part = (byte >> (avail - take)) & ((1u << take) - 1);
			value = (value << take) | part;
			bit_ += take;
			left -= take;
		}
		return true;
	}
	void align() { bit_ = (bit_ + 7) & ~uint64_t(7); }
	uint64_t bit() const { return bit_; }

private:
	const uint8_t *data_;
	size_t size_;
	uint64_t bit_;
};

void decrypt(const uint8_t *stored, size_t n, std::vector<uint8_t> &plain) {
	plain.resize(n);
	for (size_t i = 0; i < n; i++) {
		uint8_t key = i < 8 ? uint8_t(CIPHER_SEED >> (8 * i)) : stored[i - 8];
		plain[i] = stored[i] ^ key;
	}
}

}  // namespace

uint64_t fnv1a64(const uint8_t *data, size_t size) {
	uint64_t value = 0xCBF29CE484222325ull;
	for (size_t i = 0; i < size; i++) {
		value = (value ^ data[i]) * 0x100000001B3ull;
	}
	return value;
}

uint64_t name_hash(const std::string &name) {
	std::string lowered = name;
	for (char &c : lowered) {
		if (c >= 'A' && c <= 'Z') {
			c = char(c - 'A' + 'a');
		}
	}
	return fnv1a64(reinterpret_cast<const uint8_t *>(lowered.data()), lowered.size());
}

uint64_t CpkHeader::start() const {
	if (flags & 0x08) {  // compact
		return header_sector;
	}
	return uint64_t(header_sector) * read_sector;
}

uint64_t CpkHeader::comp_sector_count() const {
	uint64_t s = start();
	return ceil_div(file_size > s ? file_size - s : 0, comp_sector);
}

uint64_t CpkHeader::decomp_sector_count() const { return ceil_div(stream_size, comp_sector); }

const char *CpkHeader::build() const {
	if (version == 6) {
		return "ps3";
	}
	return big_endian ? "x360" : "switch";
}

CpkArchive::~CpkArchive() {
	if (file_) {
		std::fclose(file_);
	}
}

bool CpkArchive::fail(const std::string &message) {
	error_ = message;
	return false;
}

bool CpkArchive::read_at(uint64_t pos, size_t size, std::vector<uint8_t> &out) {
	out.resize(size);
	if (size == 0) {
		return true;
	}
	std::lock_guard<std::mutex> lock(file_mutex_);
	if (seek64(file_, pos) != 0) {
		return false;
	}
	return std::fread(out.data(), 1, size, file_) == size;
}

bool CpkArchive::open(const std::string &path) {
	file_ = open_utf8(path);
	if (!file_) {
		return fail("cannot open the file");
	}
	CpkHeader &h = header_;
	h.file_size = size_of(file_);
	if (h.file_size < 4) {
		return fail("file too short for an archive");
	}
	std::vector<uint8_t> head;
	if (!read_at(0, size_t(std::min<uint64_t>(h.file_size, 72)), head)) {
		return fail("cannot read the header");
	}
	if (head[0] == 0xA1 && head[1] == 0xB2 && head[2] == 0xC3 && head[3] == 0xD4) {
		h.big_endian = true;
	} else if (head[0] == 0xD4 && head[1] == 0xC3 && head[2] == 0xB2 && head[3] == 0xA1) {
		h.big_endian = false;
	} else {
		return fail("bad CPK magic");
	}
	Bytes b{ head.data(), head.size(), h.big_endian };
	if (head.size() < 8) {
		return fail("CPK header: data too short");
	}
	h.version = b.u32(4);
	if (h.version != 6 && h.version != 7) {
		return fail("unknown CPK version " + std::to_string(h.version));
	}
	if (head.size() < h.header_size()) {
		return fail("CPK header: data too short");
	}
	h.stream_size = b.u64(8);
	h.flags = b.u32(0x10);
	h.file_count = b.u32(0x14);
	h.location_count = b.u32(0x18);
	h.header_sector = b.u32(0x1C);
	h.size_bits = b.u32(0x20);
	h.copies_bits = b.u32(0x24);
	h.first_location_bits = b.u32(0x28);
	h.location_bits = b.u32(0x2C);
	h.sector_offset_bits = b.u32(0x30);
	h.sector_index_bits = b.u32(0x34);
	h.crc = b.u32(0x38);
	if (h.version == 6) {
		h.read_sector = 0x10000;
		h.comp_sector = 0x4000;
	} else {
		h.read_sector = b.u32(0x3C);
		h.comp_sector = b.u32(0x40);
		h.reserved = b.u32(0x44);
		if (h.read_sector == 0) {
			return fail("read sector size is zero");
		}
		if (h.comp_sector == 0) {
			return fail("comp sector size is zero");
		}
	}
	if (h.start() > h.file_size) {
		return fail("sector region past the end of the file");
	}
	if (h.location_count && h.location_bits == 0) {
		return fail("locations declared with width 0");
	}
	if (h.compressed() && h.decomp_sector_count() && h.sector_index_bits == 0) {
		return fail("sector index declared with width 0");
	}
	for (uint32_t w : { h.size_bits, h.copies_bits, h.first_location_bits, h.location_bits, h.sector_index_bits }) {
		if (w > 64) {
			return fail("a table field is wider than 64 bits");
		}
	}

	// the tables and the names lie between the header and the sector region
	std::vector<uint8_t> tables;
	if (!read_at(0, size_t(h.start()), tables)) {
		return fail("cannot read the tables");
	}
	BitReader bits(tables.data(), tables.size(), uint64_t(h.header_size()) * 8);
	files_.resize(h.file_count);
	for (CpkFile &f : files_) {
		if (!bits.read(64, f.hash) || !bits.read(h.size_bits, f.size) || !bits.read(h.copies_bits, f.count) ||
				!bits.read(h.first_location_bits, f.first)) {
			return fail("the file table runs past the end");
		}
	}
	bits.align();
	locations_.resize(h.location_count);
	for (uint64_t &v : locations_) {
		if (!bits.read(h.location_bits, v)) {
			return fail("the location table runs past the end");
		}
	}
	bits.align();
	if (h.compressed()) {
		sector_offsets_.resize(size_t(h.comp_sector_count()));
		for (uint64_t &v : sector_offsets_) {
			if (!bits.read(h.location_bits, v)) {
				return fail("the sector table runs past the end");
			}
		}
		bits.align();
		uint64_t unused;
		for (uint64_t i = 0, n = h.decomp_sector_count(); i < n; i++) {
			if (!bits.read(h.sector_index_bits, unused)) {
				return fail("the sector index runs past the end");
			}
		}
		bits.align();
	}
	size_t pos = size_t(bits.bit() >> 3);
	if (pos + size_t(h.file_count) * 4 > tables.size()) {
		return fail("name offsets: data too short");
	}
	Bytes t{ tables.data(), tables.size(), h.big_endian };
	size_t blob = pos + size_t(h.file_count) * 4;
	names_.reserve(h.file_count);
	for (uint32_t i = 0; i < h.file_count; i++) {
		size_t offset = t.u32(pos + 4 * i);
		const uint8_t *begin = tables.data() + blob;
		size_t blob_size = tables.size() - blob;
		if (offset >= blob_size) {
			return fail("name offset " + std::to_string(offset) + " has no name");
		}
		const uint8_t *end = std::find(begin + offset, begin + blob_size, uint8_t(0));
		if (end == begin + blob_size) {
			return fail("name offset " + std::to_string(offset) + " has no name");
		}
		names_.emplace_back(reinterpret_cast<const char *>(begin + offset), size_t(end - (begin + offset)));
	}
	for (uint32_t i = 0; i < files_.size(); i++) {
		by_hash_.emplace(files_[i].hash, i);  // the first entry of a hash wins
	}
	for (size_t i = 0; i < names_.size(); i++) {
		auto it = by_hash_.find(name_hash(names_[i]));
		if (it != by_hash_.end()) {
			files_[it->second].name = int32_t(i);
		}
	}
	return true;
}

const CpkFile *CpkArchive::find_hash(uint64_t hash) const {
	auto it = by_hash_.find(hash);
	return it == by_hash_.end() ? nullptr : &files_[it->second];
}

const CpkFile *CpkArchive::find(const std::string &name) const { return find_hash(name_hash(name)); }

bool CpkArchive::read_file(const CpkFile &file, uint64_t copy, std::vector<uint8_t> &out, std::string *error) {
	if (copy >= file.count) {
		if (error) {
			*error = "file has no copy " + std::to_string(copy);
		}
		return false;
	}
	uint64_t index = file.first + copy;
	if (index >= locations_.size()) {
		if (error) {
			*error = "location " + std::to_string(index) + " past the location table";
		}
		return false;
	}
	return read_stream(locations_[size_t(index)], file.size, out, error);
}

bool CpkArchive::read_stream(uint64_t offset, uint64_t size, std::vector<uint8_t> &out, std::string *error) {
	const CpkHeader &h = header_;
	out.clear();
	if (offset + size > h.stream_size) {
		if (error) {
			*error = "stream range outside stream";
		}
		return false;
	}
	if (size == 0) {
		return true;
	}
	if (!h.compressed()) {
		uint64_t pos = h.start() + offset;
		if (pos + size > h.file_size || !read_at(pos, size_t(size), out)) {
			if (error) {
				*error = "raw payload runs past the end";
			}
			return false;
		}
		return true;
	}
	auto it = std::upper_bound(sector_offsets_.begin(), sector_offsets_.end(), offset);
	if (it == sector_offsets_.begin()) {
		if (error) {
			*error = "no sector holds this stream offset";
		}
		return false;
	}
	uint64_t k = uint64_t(it - sector_offsets_.begin()) - 1;
	out.reserve(size_t(size));
	uint64_t remaining = size, cursor = offset;
	while (remaining) {
		if (k >= sector_offsets_.size()) {
			if (error) {
				*error = "stream range past the last sector";
			}
			return false;
		}
		std::shared_ptr<const Sector> held = sector(k);
		const Sector &s = *held;
		if (!s.error.empty()) {
			if (error) {
				*error = "sector " + std::to_string(k) + ": " + s.error;
			}
			return false;
		}
		if (s.data.size() != s.expected) {
			if (error) {
				*error = "sector " + std::to_string(k) + " inflated to " + std::to_string(s.data.size()) +
						" bytes, its offset gap is " + std::to_string(s.expected);
			}
			return false;
		}
		int64_t inner = int64_t(cursor) - int64_t(sector_offsets_[size_t(k)]);
		if (inner >= 0 && uint64_t(inner) < s.data.size()) {
			uint64_t take = std::min<uint64_t>(remaining, s.data.size() - uint64_t(inner));
			out.insert(out.end(), s.data.begin() + inner, s.data.begin() + inner + int64_t(take));
			cursor += take;
			remaining -= take;
		}
		k++;
	}
	return true;
}

std::shared_ptr<const CpkArchive::Sector> CpkArchive::sector(uint64_t slot) {
	{
		std::lock_guard<std::mutex> lock(mutex_);
		for (auto it = cache_.begin(); it != cache_.end(); ++it) {
			if (it->first == slot) {
				cache_.splice(cache_.begin(), cache_, it);
				return cache_.front().second;
			}
		}
	}
	auto made = std::make_shared<const Sector>(decode_sector(slot));
	std::lock_guard<std::mutex> lock(mutex_);
	for (auto it = cache_.begin(); it != cache_.end(); ++it) {
		if (it->first == slot) {  // inflated by another thread meanwhile
			return it->second;
		}
	}
	cache_.emplace_front(slot, made);
	if (cache_.size() > SECTOR_CACHE) {
		cache_.pop_back();
	}
	return made;
}

CpkArchive::Sector CpkArchive::decode_sector(uint64_t slot) {
	const CpkHeader &h = header_;
	Sector result;
	uint64_t next = slot + 1 < sector_offsets_.size() ? sector_offsets_[size_t(slot + 1)] : h.stream_size;
	result.expected = next - sector_offsets_[size_t(slot)];
	uint64_t at = h.start() + slot * h.comp_sector;
	uint64_t stop = std::min<uint64_t>(at + h.comp_sector, h.file_size);
	std::vector<uint8_t> raw;
	if (stop > at && !read_at(at, size_t(stop - at), raw)) {
		result.error = "cannot read the sector";
		return result;
	}
	Bytes b{ raw.data(), raw.size(), h.big_endian };
	size_t pos = 0, end = raw.size();
	size_t packets = 0, padded_total = 0;
	std::vector<uint8_t> plain;
	while (end - pos >= 7) {
		uint32_t low = b.u16(pos), high = b.u16(pos + 2), word = b.u16(pos + 4);
		uint32_t stored = word & 0x7FFF;
		if (stored == 0) {
			if (low || high || packets) {
				break;
			}
			pos += 6;  // an empty header before any real data is hopped
			continue;
		}
		bool encrypted = (word & 0x8000) != 0;
		uint64_t declared = uint64_t(low) | (uint64_t(high) << 16);
		size_t payload = pos + 6;
		size_t stored_end;
		const uint8_t *feed;
		size_t feed_size;
		if (encrypted) {
			stored_end = std::min(payload + stored, end);
			decrypt(raw.data() + payload, stored_end - payload, plain);
			feed = plain.data();
			feed_size = plain.size();
		} else {
			stored_end = end;
			feed = raw.data() + payload;
			feed_size = end - payload;
		}
		InflateResult inflated = zlib_inflate(feed, feed_size, size_t(declared));
		if (!inflated.error.empty()) {
			result.error = "packet does not inflate: " + inflated.error;
			return result;
		}
		bool cut = !inflated.eof;
		size_t next_pos = cut ? stored_end : payload + inflated.consumed;
		std::vector<uint8_t> &out = inflated.out;
		if (out.size() > declared) {
			out.resize(size_t(declared));
		}
		if (out.size() < declared && cut) {
			padded_total += size_t(declared) - out.size();
			out.resize(size_t(declared), 0);
		}
		result.data.insert(result.data.end(), out.begin(), out.end());
		packets++;
		pos = next_pos;
	}
	if (padded_total && result.data.size() != result.expected &&
			result.data.size() - padded_total == result.expected) {
		result.data.resize(size_t(result.expected));
	}
	return result;
}

}  // namespace d3
