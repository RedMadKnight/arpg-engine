// MPQ archives (the PC game's), read-only: header versions 1 to 4 with the classic hash and block tables, sectored
// and single-unit files, encryption, zlib, bzip2, LZMA and sparse sectors, and the patch files of an update
// archive. Written from the format's public descriptions. Not read, and said so: archives with only the newer
// HET and BET tables, PKWARE "implode" and the audio codecs (the game's files use none of them, as far as told).
#pragma once

#include "archive.h"

#include <cstdio>
#include <mutex>
#include <unordered_map>

namespace d3 {

class MpqArchive : public Archive {
public:
	~MpqArchive() override;

	bool open(const std::string &path) override;
	const std::string &error() const override { return error_; }
	uint64_t file_size() const override { return file_size_; }
	// The records of the PC game are little-endian, as the Switch copy's; the readers take them as such.
	const char *build() const override { return "switch"; }
	const std::vector<ArchiveFile> &files() const override { return files_; }
	const std::vector<std::string> &names() const override { return names_; }
	bool read_file(const ArchiveFile &file, uint64_t copy, std::vector<uint8_t> &out, std::string *error) override;

	// The files its own (listfile) does not name are looked for under these names too (the other archives' lists).
	void learn_names(const std::vector<std::string> &more);

private:
	struct Hash {
		uint32_t a, b;
		uint16_t locale, platform;
		uint32_t block;
	};
	struct Block {
		uint64_t offset;
		uint32_t packed, size, flags;
	};

	bool fail(const std::string &message);
	bool read_at(uint64_t pos, size_t size, std::vector<uint8_t> &out);
	bool read_table(uint64_t pos, uint64_t packed, uint64_t size, const char *key, std::vector<uint32_t> &out);

	std::FILE *file_ = nullptr;
	std::string error_;
	uint64_t file_size_ = 0, start_ = 0;
	uint32_t sector_size_ = 0;
	std::vector<Hash> hashes_;
	std::vector<Block> blocks_;
	std::vector<ArchiveFile> files_;
	std::vector<int32_t> file_of_hash_;  // the hash table's entry -> files_, or -1
	std::unordered_multimap<uint64_t, int32_t> by_hash_;  // both name hashes -> hash table entries
	std::vector<std::string> names_;
	std::mutex file_mutex_;
};

// The file a patch makes of `base`. False with *error set when the patch is of another file, or not read.
bool apply_patch(const std::vector<uint8_t> &patch, const std::vector<uint8_t> &base, std::vector<uint8_t> &out,
		std::string *error);

// The MD5 of some bytes (a patch names its two files by it).
void md5(const uint8_t *data, size_t size, uint8_t out[16]);

}  // namespace d3
