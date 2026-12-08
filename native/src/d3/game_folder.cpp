#include "game_folder.h"

#include <algorithm>
#include <filesystem>
#include <set>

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

bool GameFolder::open(const std::string &dir) {
	struct Found {
		fs::path path;
		std::string stem, stem_key, rel_key;
	};
	std::vector<Found> found;
	std::error_code ec;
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

}  // namespace d3
