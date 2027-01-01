// CASC storage (the PC game's from patch 2.2.0 on), read-only and offline: the installed copy's .build.info and
// build config, its index files (.idx, version 2), the data files with their BLTE parts (stored or zlib), the
// encoding table, and Diablo III's own root with its folders (Base, the languages, Windows), CoreTOC.dat and
// Packages.dat. Written from a description of the format. Not read, and said so: encrypted parts, and parts packed
// in ways only other games use. A file the root lists but the copy has not (another language, a download under
// way) is left out of files(); note() counts those that belong to no language.
#pragma once

#include "archive.h"

#include <array>
#include <cstdio>
#include <memory>
#include <mutex>

namespace d3 {

class CascArchive : public Archive {
public:
	~CascArchive() override;

	// `path`: the game's .build.info.
	bool open(const std::string &path) override;
	const std::string &error() const override { return error_; }
	std::string note() const override { return note_; }
	uint64_t file_size() const override { return total_; }  // of the files in the index, packed
	const char *build() const override { return "switch"; }  // the records: as MpqArchive's
	// The platform's files come first, then Base's, then each language's (ArchiveFile::locale).
	const std::vector<ArchiveFile> &files() const override { return files_; }
	const std::vector<std::string> &names() const override { return names_; }
	bool read_file(const ArchiveFile &file, uint64_t copy, std::vector<uint8_t> &out, std::string *error) override;

private:
	using Key = std::array<uint8_t, 16>;
	struct Place {
		std::array<uint8_t, 9> key;  // the start of the encoded key
		uint16_t archive;
		uint32_t offset, size;       // in data.NNN, the 30-byte header included
	};
	struct DataFile {
		std::mutex mutex;
		std::FILE *file = nullptr;
		uint64_t size = 0;
		bool tried = false;
	};
	struct Encoding;

	bool fail(const std::string &message);
	bool open_build(const std::string &build_key);
	bool load_indexes();
	bool load_index(const std::string &path, int bucket, std::vector<Place> &out) const;
	const Place *find_place(const uint8_t *encoded_key) const;
	bool read_place(const Place &place, uint64_t want, std::vector<uint8_t> &out, std::string *error);
	bool read_content(const Encoding &encoding, const Key &key, std::vector<uint8_t> &out, std::string *error);
	bool load_root(const Encoding &encoding, const Key &root);

	std::string data_dir_;  // <game>/Data
	std::string error_, note_;
	uint64_t total_ = 0;
	std::vector<Place> places_;     // by key
	std::vector<uint32_t> copies_;  // places_ of each file: ArchiveFile::first, ::count
	std::vector<std::unique_ptr<DataFile>> data_;
	std::vector<ArchiveFile> files_;
	std::vector<std::string> names_;
};

}  // namespace d3
