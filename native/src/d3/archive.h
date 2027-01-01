// What a game folder needs of an archive, whichever its form (cpk.h: the consoles', mpq.h and casc.h: the PC's).
#pragma once

#include <cstdint>
#include <string>
#include <vector>

namespace d3 {

struct ArchiveFile {
	uint64_t hash = 0;   // of the name (CPK); the hash table's entry (MPQ)
	uint64_t size = 0;
	uint64_t count = 0;  // copies
	uint64_t first = 0;  // first location (CPK); the block (MPQ)
	int32_t name = -1;   // index into names(), or -1 when no name is known for it
	std::string locale;  // MPQ: the entry's own locale ("" neutral); a CPK name has it after its '|'
	bool patch = false;    // its bytes are a patch of an older archive's file (apply_patch, mpq.h)
	bool deleted = false;  // an update takes the file away
};

class Archive {
public:
	virtual ~Archive() = default;
	virtual bool open(const std::string &path) = 0;
	virtual const std::string &error() const = 0;
	virtual std::string note() const { return ""; }  // what an opened archive does not give, for the user
	virtual uint64_t file_size() const = 0;
	virtual const char *build() const = 0;
	virtual const std::vector<ArchiveFile> &files() const = 0;
	virtual const std::vector<std::string> &names() const = 0;
	virtual bool read_file(const ArchiveFile &file, uint64_t copy, std::vector<uint8_t> &out, std::string *error) = 0;
};

}  // namespace d3
