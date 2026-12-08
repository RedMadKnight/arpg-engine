// A game folder: every .cpk archive below it, opened once, and the files they hold by name.
//
// Which copy of a file is read follows d3sno's export: the archives in order of their base name
// (case folded), cutscene archives last; within that, the entry without a "|locale" part first,
// then "|enUS", then the other locales sorted; the first copy that reads wins.
#pragma once

#include "cpk.h"

#include <memory>
#include <string>
#include <unordered_map>
#include <vector>

namespace d3 {

struct ArchiveProblem {
	std::string archive;
	std::string message;
};

class GameFolder {
public:
	// Open every archive below dir. False with error() set when no archive could be read, or the
	// archives are of several builds.
	bool open(const std::string &dir);
	const std::string &error() const { return error_; }
	const std::string &build() const { return build_; }

	const std::vector<std::string> &archive_names() const { return stems_; }
	const std::vector<ArchiveProblem> &unread() const { return unread_; }
	size_t file_count() const;

	// Every file name (with its "|locale" part, as the archive stores it) whose case-folded name
	// matches the glob pattern (* and ?, case folded, / and \ alike), each once, sorted.
	std::vector<std::string> list(const std::string &pattern) const;

	// The bytes of a file by name (the "|locale" part may be left out). False with *error set.
	bool read(const std::string &name, std::vector<uint8_t> &out, std::string *error) const;
	bool has(const std::string &name) const;

private:
	struct Copy {
		uint32_t archive;
		uint32_t file;
		int rank;            // 0 no locale, 1 enUS, 2 other
		std::string locale;  // for the order of the others
	};

	std::string error_;
	std::string build_;
	std::vector<std::string> stems_;
	std::vector<std::unique_ptr<CpkArchive>> archives_;
	std::vector<ArchiveProblem> unread_;
	std::unordered_map<std::string, std::vector<Copy>> by_name_;  // lowered name without locale
};

std::string lower_ascii(const std::string &s);
bool glob_match(const std::string &pattern, const std::string &text);  // both already lowered

}  // namespace d3
