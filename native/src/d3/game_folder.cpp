#include "game_folder.h"

#include "toc.h"

#include <algorithm>
#include <filesystem>
#include <fstream>
#include <set>

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#endif

namespace fs = std::filesystem;

namespace d3 {

std::string lower_ascii(const std::string &s) {
	std::string out = s;
	for (char &c : out) {
		if (c >= 'A' && c <= 'Z') {
			c = char(c - 'A' + 'a');
		}
	}
	return out;
}

namespace {

char fold(char c) { return c == '/' ? '\\' : c; }

}  // namespace

bool glob_match(const std::string &pattern, const std::string &text) {
	size_t p = 0, t = 0, star = std::string::npos, mark = 0;
	while (t < text.size()) {
		if (p < pattern.size() && (pattern[p] == '?' || fold(pattern[p]) == fold(text[t]))) {
			p++;
			t++;
		} else if (p < pattern.size() && pattern[p] == '*') {
			star = p++;
			mark = t;
		} else if (star != std::string::npos) {
			p = star + 1;
			t = ++mark;
		} else {
			return false;
		}
	}
	while (p < pattern.size() && pattern[p] == '*') {
		p++;
	}
	return p == pattern.size();
}

namespace {

// Bytes of memory a program could still take (file cache included); 0 when unknown.
uint64_t memory_available() {
#ifdef _WIN32
	MEMORYSTATUSEX m;
	m.dwLength = sizeof(m);
	return GlobalMemoryStatusEx(&m) ? uint64_t(m.ullAvailPhys) : 0;
#else
	std::ifstream in("/proc/meminfo");
	std::string word;
	while (in >> word) {
		if (word == "MemAvailable:") {
			uint64_t kb = 0;
			in >> kb;
			return kb * 1024;
		}
	}
	return 0;
#endif
}

}  // namespace

GameFolder::~GameFolder() {
	warm_stop_ = true;
	if (warm_thread_.joinable()) {
		warm_thread_.join();
	}
}

void GameFolder::warm(const std::vector<std::string> &stems) {
	warm_stop_ = true;
	if (warm_thread_.joinable()) {
		warm_thread_.join();
	}
	warm_stop_ = false;
	const uint64_t room = memory_available() / 2;
	uint64_t taken = 0;
	std::vector<size_t> todo;
	std::set<size_t> kept;
	for (const std::string &stem : stems) {
		for (size_t a = 0; a < stems_.size(); a++) {
			const uint64_t size = archives_[a]->header().file_size;
			if (stems_[a] != stem || taken + size > room) {
				continue;
			}
			taken += size;
			if (warmed_.count(a)) {
				kept.insert(a);
			} else {
				todo.push_back(a);
			}
		}
	}
	warmed_ = std::move(kept);  // the others may be dropped from the cache by now
	if (todo.empty()) {
		return;
	}
	warming_ = true;
	warm_thread_ = std::thread([this, todo]() {
		std::vector<char> part(1 << 20);
		for (size_t a : todo) {
			std::ifstream in(fs::u8path(paths_[a]), std::ios::binary);
			while (!warm_stop_ && in.read(part.data(), std::streamsize(part.size()))) {
			}
			if (warm_stop_) {
				break;
			}
			warmed_.insert(a);
		}
		warming_ = false;
	});
}

bool GameFolder::open(const std::string &dir) {
	struct Found {
		fs::path path;
		std::string stem, stem_key, rel_key;
	};
	std::vector<Found> found;
	std::error_code ec;
	root_ = dir;
	fs::path root = fs::u8path(dir);
	for (fs::recursive_directory_iterator it(root, fs::directory_options::skip_permission_denied, ec), end;
			it != end; it.increment(ec)) {
		if (ec) {
			break;
		}
		if (!it->is_regular_file(ec) || lower_ascii(it->path().extension().u8string()) != ".cpk") {
			continue;
		}
		Found f;
		f.path = it->path();
		f.stem = f.path.stem().u8string();
		f.stem_key = lower_ascii(f.stem);
		f.rel_key = lower_ascii(fs::relative(f.path, root, ec).u8string());
		found.push_back(std::move(f));
	}
	if (ec && found.empty()) {
		error_ = "cannot read the folder: " + ec.message();
		return false;
	}
	std::sort(found.begin(), found.end(), [](const Found &a, const Found &b) {
		return a.stem_key != b.stem_key ? a.stem_key < b.stem_key : a.rel_key < b.rel_key;
	});
	std::set<std::string> builds, seen;
	for (const Found &f : found) {
		if (!seen.insert(f.stem_key).second) {
			unread_.push_back({ f.stem, "a second archive with this base name" });
			continue;
		}
		auto cpk = std::make_unique<CpkArchive>();
		if (!cpk->open(f.path.u8string())) {
			unread_.push_back({ f.stem, cpk->error() });
			continue;
		}
		builds.insert(cpk->header().build());
		stems_.push_back(f.stem);
		archives_.push_back(std::move(cpk));
		paths_.push_back(f.path.u8string());
	}
	if (archives_.empty()) {
		error_ = "no recognised archive";
		return false;
	}
	if (builds.size() > 1) {
		error_ = "the archives are of several builds";
		return false;
	}
	build_ = *builds.begin();

	// the copies of each name, in reading order
	for (uint32_t a = 0; a < archives_.size(); a++) {
		const CpkArchive &cpk = *archives_[a];
		const auto &names = cpk.names();
		for (uint32_t i = 0; i < cpk.files().size(); i++) {
			int32_t n = cpk.files()[i].name;
			if (n < 0) {
				continue;
			}
			const std::string &full = names[size_t(n)];
			size_t bar = full.find('|');
			Copy copy{ a, i, 0, "" };
			if (bar != std::string::npos && bar + 1 < full.size()) {
				copy.locale = full.substr(bar + 1);
				copy.rank = copy.locale == "enUS" ? 1 : 2;
			}
			by_name_[lower_ascii(full.substr(0, bar))].push_back(copy);
		}
	}
	for (auto &item : by_name_) {
		std::stable_sort(item.second.begin(), item.second.end(), [this](const Copy &x, const Copy &y) {
			bool cx = lower_ascii(stems_[x.archive]).find("cutscene") != std::string::npos;
			bool cy = lower_ascii(stems_[y.archive]).find("cutscene") != std::string::npos;
			if (cx != cy) {
				return cy;  // cutscene archives last
			}
			if (x.rank != y.rank) {
				return x.rank < y.rank;
			}
			return x.rank == 2 && x.locale < y.locale;
		});
	}
	return true;
}

size_t GameFolder::file_count() const {
	size_t n = 0;
	for (const auto &a : archives_) {
		n += a->files().size();
	}
	return n;
}

std::vector<std::string> GameFolder::list(const std::string &pattern) const {
	std::string wanted = lower_ascii(pattern);
	std::set<std::string> found;
	for (const auto &a : archives_) {
		for (const CpkFile &f : a->files()) {
			if (f.name >= 0) {
				const std::string &name = a->names()[size_t(f.name)];
				if (glob_match(wanted, lower_ascii(name))) {
					found.insert(name);
				}
			}
		}
	}
	return std::vector<std::string>(found.begin(), found.end());
}

bool GameFolder::has(const std::string &name) const {
	return by_name_.count(lower_ascii(name.substr(0, name.find('|')))) != 0;
}

bool GameFolder::read(const std::string &name, std::vector<uint8_t> &out, std::string *error) const {
	size_t bar = name.find('|');
	auto it = by_name_.find(lower_ascii(name.substr(0, bar)));
	if (it == by_name_.end()) {
		if (error) {
			*error = name + ": no file of the archives has this name";
		}
		return false;
	}
	std::string wanted_locale = bar == std::string::npos ? "" : name.substr(bar + 1);
	std::string first_error;
	for (const Copy &c : it->second) {
		if (!wanted_locale.empty() && c.locale != wanted_locale) {
			continue;
		}
		CpkArchive &cpk = *archives_[c.archive];
		const CpkFile &f = cpk.files()[c.file];
		for (uint64_t k = 0; k < std::max<uint64_t>(f.count, 1); k++) {
			std::string message;
			if (cpk.read_file(f, k, out, &message)) {
				return true;
			}
			if (first_error.empty()) {
				first_error = stems_[c.archive] + ": " + message;
			}
		}
	}
	if (error) {
		*error = first_error.empty() ? name + ": no copy in this locale" : first_error;
	}
	return false;
}

void GameFolder::read_indexes() const {
	std::vector<std::pair<std::string, fs::path>> loose;  // (sort key, path)
	std::error_code ec;
	fs::path root = fs::u8path(root_);
	for (fs::recursive_directory_iterator it(root, fs::directory_options::skip_permission_denied, ec), end;
			it != end; it.increment(ec)) {
		if (ec) {
			break;
		}
		if (it->is_regular_file(ec) && is_index_name(it->path().filename().u8string())) {
			loose.emplace_back(lower_ascii(it->path().generic_u8string()), it->path());
		}
	}
	std::sort(loose.begin(), loose.end());
	auto take = [this](const std::string &label, const std::vector<uint8_t> &data) {
		std::vector<TocEntry> entries;
		std::string message;
		if (!parse_core_toc(data.data(), data.size(), build_, entries, &message)) {
			index_unread_.push_back({ label, message });
			return;
		}
		for (const TocEntry &e : entries) {
			std::pair<uint32_t, uint32_t> key(uint32_t(e.group), uint32_t(e.handle));
			sno_names_.emplace(key, e.name);
			sno_handles_.emplace(std::make_pair(key.first, lower_ascii(e.name)), key.second);
		}
	};
	for (const auto &l : loose) {
		std::ifstream in(l.second, std::ios::binary);
		std::vector<uint8_t> data((std::istreambuf_iterator<char>(in)), std::istreambuf_iterator<char>());
		if (!in.good() && !in.eof()) {
			index_unread_.push_back({ l.second.filename().u8string(), "cannot read the file" });
			continue;
		}
		take(l.second.filename().u8string(), data);
	}
	for (size_t a = 0; a < archives_.size(); a++) {
		CpkArchive &cpk = *archives_[a];
		std::vector<std::pair<std::string, uint32_t>> found;  // (lowered name, file)
		for (uint32_t i = 0; i < cpk.files().size(); i++) {
			int32_t n = cpk.files()[i].name;
			if (n < 0) {
				continue;
			}
			const std::string &full = cpk.names()[size_t(n)];
			size_t slash = full.find_last_of("/\\");
			if (is_index_name(slash == std::string::npos ? full : full.substr(slash + 1))) {
				found.emplace_back(lower_ascii(full), i);
			}
		}
		std::sort(found.begin(), found.end());
		for (const auto &f : found) {
			std::vector<uint8_t> data;
			std::string message;
			const std::string &full = cpk.names()[size_t(cpk.files()[f.second].name)];
			if (!cpk.read_file(cpk.files()[f.second], 0, data, &message)) {
				index_unread_.push_back({ full, message });
				continue;
			}
			take(full, data);
		}
	}
}

bool GameFolder::sno_name(uint32_t group, uint32_t handle, std::string &name) const {
	std::call_once(indexes_once_, [this] { read_indexes(); });
	auto it = sno_names_.find({ group, handle });
	if (it == sno_names_.end()) {
		return false;
	}
	name = it->second;
	return true;
}

bool GameFolder::sno_handle(uint32_t group, const std::string &name, uint32_t &handle) const {
	std::call_once(indexes_once_, [this] { read_indexes(); });
	auto it = sno_handles_.find({ group, lower_ascii(name) });
	if (it == sno_handles_.end()) {
		return false;
	}
	handle = it->second;
	return true;
}

size_t GameFolder::index_size() const {
	std::call_once(indexes_once_, [this] { read_indexes(); });
	return sno_names_.size();
}

const std::map<std::pair<uint32_t, uint32_t>, std::string> &GameFolder::sno_names() const {
	std::call_once(indexes_once_, [this] { read_indexes(); });
	return sno_names_;
}

const std::map<std::pair<uint32_t, std::string>, uint32_t> &GameFolder::sno_handles() const {
	std::call_once(indexes_once_, [this] { read_indexes(); });
	return sno_handles_;
}

std::vector<ArchiveProblem> GameFolder::index_unread() const {
	std::call_once(indexes_once_, [this] { read_indexes(); });
	return index_unread_;
}

}  // namespace d3
