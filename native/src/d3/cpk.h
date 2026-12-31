// CPK archives (versions 6 and 7: ps3, Switch, x360), read-only: the header, the file, location
// and sector tables, the file names, and reading a file's bytes. The layout is the one d3sno's
// archive.py reads (D3CPKUnpack, MIT); this is a port of that reader for the engine.
#pragma once

#include "archive.h"

#include <cstdint>
#include <cstdio>
#include <list>
#include <memory>
#include <mutex>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

namespace d3 {

uint64_t fnv1a64(const uint8_t *data, size_t size);
// FNV-1a 64 of the name with A..Z lowered (other bytes as they are), "|locale" suffix included.
uint64_t name_hash(const std::string &name);

struct CpkHeader {
	bool big_endian = false;
	uint32_t version = 0;
	uint64_t stream_size = 0;
	uint32_t flags = 0;
	uint32_t file_count = 0;
	uint32_t location_count = 0;
	uint32_t header_sector = 0;
	uint32_t size_bits = 0, copies_bits = 0, first_location_bits = 0, location_bits = 0;
	uint32_t sector_offset_bits = 0, sector_index_bits = 0;
	uint32_t crc = 0;
	uint32_t read_sector = 0, comp_sector = 0, reserved = 0;
	uint64_t file_size = 0;

	uint32_t header_size() const { return version == 6 ? 64 : 72; }
	bool compressed() const { return (flags & 0x02) != 0; }
	uint64_t start() const;  // file position of the sector region
	uint64_t comp_sector_count() const;
	uint64_t decomp_sector_count() const;
	const char *build() const;  // "ps3", "switch" or "x360"
};

using CpkFile = ArchiveFile;

class CpkArchive : public Archive {
public:
	~CpkArchive() override;

	// Open the file and read its tables. False with error() set when it is not a readable archive.
	bool open(const std::string &path) override;
	const std::string &error() const override { return error_; }
	uint64_t file_size() const override { return header_.file_size; }
	const char *build() const override { return header_.build(); }

	const CpkHeader &header() const { return header_; }
	const std::vector<CpkFile> &files() const override { return files_; }
	const std::vector<std::string> &names() const override { return names_; }
	// The entry of this name (or hash), or nullptr.
	const CpkFile *find(const std::string &name) const;
	const CpkFile *find_hash(uint64_t hash) const;

	// The bytes of one copy of a file. False with *error set when it cannot be read (a sector that
	// does not inflate, or inflates to a length other than its table says).
	bool read_file(const CpkFile &file, uint64_t copy, std::vector<uint8_t> &out, std::string *error) override;

private:
	struct Sector {
		std::vector<uint8_t> data;
		uint64_t expected = 0;
		std::string error;
	};

	bool read_at(uint64_t pos, size_t size, std::vector<uint8_t> &out);  // under file_mutex_
	bool read_stream(uint64_t offset, uint64_t size, std::vector<uint8_t> &out, std::string *error);
	// The sector inflated, from the cache or inflated here (outside the cache's lock, so that
	// threads reading one archive inflate side by side).
	std::shared_ptr<const Sector> sector(uint64_t slot);
	Sector decode_sector(uint64_t slot);
	bool fail(const std::string &message);

	std::FILE *file_ = nullptr;
	std::string error_;
	CpkHeader header_;
	std::vector<CpkFile> files_;
	std::vector<uint64_t> locations_;
	std::vector<uint64_t> sector_offsets_;
	std::vector<std::string> names_;
	std::unordered_map<uint64_t, uint32_t> by_hash_;  // hash -> first entry with it
	std::mutex file_mutex_;  // the file's position: one seek and read at a time
	std::mutex mutex_;       // the cache
	std::list<std::pair<uint64_t, std::shared_ptr<const Sector>>> cache_;  // most recent first, a few sectors
};

}  // namespace d3
