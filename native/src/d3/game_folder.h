// A game folder: every .cpk archive below it, opened once, and the files they hold by name.
//
// Which copy of a file is read follows d3sno's export: the archives in order of their base name
// (case folded), cutscene archives last; within that, the entry without a "|locale" part first,
// then "|enUS", then the other locales sorted; the first copy that reads wins.
#pragma once

#include "cpk.h"

#include <atomic>
#include <map>
#include <memory>
#include <mutex>
#include <set>
#include <string>
#include <thread>
#include <unordered_map>
#include <vector>

namespace d3 {

struct ArchiveProblem {
	std::string archive;
	std::string message;
};

class GameFolder {
public:
	~GameFolder();
	// Open every archive below dir. False with error() set when no archive could be read, or the
	// archives are of several builds.
	bool open(const std::string &dir);
	const std::string &error() const { return error_; }
	const std::string &build() const { return build_; }

	const std::vector<std::string> &archive_names() const { return stems_; }
	const std::vector<ArchiveProblem> &unread() const { return unread_; }
	size_t file_count() const;

	// Read the archives named (archive_names), in their order, through once on a thread of its own, so
	// that the system keeps them in its file cache: a disk that has gone to sleep takes some 40 ms for the
	// first read, a visible hitch in play. Those that would take more than half the memory free are left
	// out. A new call replaces the one under way; archives already read for it are not read again.
	void warm(const std::vector<std::string> &stems);
	bool warming() const { return warming_; }

	// Every file name (with its "|locale" part, as the archive stores it) whose case-folded name
	// matches the glob pattern (* and ?, case folded, / and \ alike), each once, sorted.
	std::vector<std::string> list(const std::string &pattern) const;

	// The bytes of a file by name (the "|locale" part may be left out). False with *error set.
	bool read(const std::string &name, std::vector<uint8_t> &out, std::string *error) const;
	bool has(const std::string &name) const;

	// The CoreTOC index (d3sno's read_indexes): CoreTOC.dat (x360: CommonTOC.dat, Act1TOC.dat ..
	// Act5TOC.dat) below the folder, in sorted path order, then inside the archives (by base name,
	// entries by name); the first name of each (group, handle) wins. Read on first use.
	bool sno_name(uint32_t group, uint32_t handle, std::string &name) const;
	bool sno_handle(uint32_t group, const std::string &name, uint32_t &handle) const;  // name case folded
	size_t index_size() const;
	const std::map<std::pair<uint32_t, uint32_t>, std::string> &sno_names() const;
	const std::map<std::pair<uint32_t, std::string>, uint32_t> &sno_handles() const;  // (group, lowered name)
	std::vector<ArchiveProblem> index_unread() const;  // archive = the index file's name

private:
	struct Copy {
		uint32_t archive;
		uint32_t file;
		int rank;            // 0 no locale, 1 enUS, 2 other
		std::string locale;  // for the order of the others
	};

	void read_indexes() const;

	std::vector<std::string> paths_;  // of archives_
	std::thread warm_thread_;
	std::atomic<bool> warm_stop_{ false };
	std::atomic<bool> warming_{ false };
	std::set<size_t> warmed_;  // archives read through; the thread's while it runs

	std::string root_;
	std::string error_;
	std::string build_;
	std::vector<std::string> stems_;
	std::vector<std::unique_ptr<CpkArchive>> archives_;
	std::vector<ArchiveProblem> unread_;
	std::unordered_map<std::string, std::vector<Copy>> by_name_;  // lowered name without locale

	mutable std::once_flag indexes_once_;
	mutable std::map<std::pair<uint32_t, uint32_t>, std::string> sno_names_;
	mutable std::map<std::pair<uint32_t, std::string>, uint32_t> sno_handles_;
	mutable std::vector<ArchiveProblem> index_unread_;
};

std::string lower_ascii(const std::string &s);
bool glob_match(const std::string &pattern, const std::string &text);  // both already lowered

}  // namespace d3
