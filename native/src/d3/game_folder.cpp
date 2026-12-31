#include "game_folder.h"

#include "toc.h"

#include <algorithm>
#include <new>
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

// The locale an MPQ is named after: four letters like enUS on their own ("" when none).
std::string locale_in(const std::string &stem) {
	auto letter = [&stem](size_t i, bool upper) {
		return i < stem.size() && (upper ? stem[i] >= 'A' && stem[i] <= 'Z' : stem[i] >= 'a' && stem[i] <= 'z');
	};
	auto word = [&](size_t i) { return letter(i, true) || letter(i, false); };
	for (size_t i = 0; i + 4 <= stem.size(); i++) {
		if ((i == 0 || !word(i - 1)) && letter(i, false) && letter(i + 1, false) && letter(i + 2, true)
				&& letter(i + 3, true) && !word(i + 4)) {
			return stem.substr(i, 4);
		}
	}
	return "";
}

// The build an update archive brings (the number its name ends in), 0 for one that is no update.
uint32_t update_in(const std::string &stem, bool surely) {
	if (!surely && lower_ascii(stem).find("update") == std::string::npos) {
		return 0;
	}
	size_t end = stem.size();
	while (end > 0 && (stem[end - 1] < '0' || stem[end - 1] > '9')) {
		end--;
	}
	size_t from = end;
	while (from > 0 && stem[from - 1] >= '0' && stem[from - 1] <= '9') {
		from--;
	}
	uint32_t n = 0;
	for (size_t i = from; i < end && i < from + 9; i++) {
		n = n * 10 + uint32_t(stem[i] - '0');
	}
	return std::max<uint32_t>(n, 1);
}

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
			const uint64_t size = archives_[a]->file_size();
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
		bool mpq = false;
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
		const std::string ext = lower_ascii(it->path().extension().u8string());
		if (!it->is_regular_file(ec) || (ext != ".cpk" && ext != ".mpq")) {
			continue;
		}
		Found f;
		f.mpq = ext == ".mpq";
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
	mpq_ = !found.empty() && std::all_of(found.begin(), found.end(), [](const Found &f) { return f.mpq; });
	if (!mpq_) {  // a console's folder: a stray .mpq in it is none of its archives
		found.erase(std::remove_if(found.begin(), found.end(), [](const Found &f) { return f.mpq; }), found.end());
	}
	std::sort(found.begin(), found.end(), [](const Found &a, const Found &b) {
		return a.stem_key != b.stem_key ? a.stem_key < b.stem_key : a.rel_key < b.rel_key;
	});
	std::set<std::string> builds, seen;
	std::vector<MpqArchive *> pc;
	for (const Found &f : found) {
		if (!seen.insert(f.mpq ? f.rel_key : f.stem_key).second) {
			unread_.push_back({ f.stem, "a second archive with this base name" });
			continue;
		}
		std::unique_ptr<Archive> cpk;
		if (f.mpq) {
			auto made = std::make_unique<MpqArchive>();
			pc.push_back(made.get());
			cpk = std::move(made);
		} else {
			cpk = std::make_unique<CpkArchive>();
		}
		bool opened = false;
		try {
			opened = cpk->open(f.path.u8string());
		} catch (const std::bad_alloc &) {
		}
		if (!opened) {
			unread_.push_back({ f.stem, cpk->error() });
			if (f.mpq) {
				pc.pop_back();
			}
			continue;
		}
		builds.insert(cpk->build());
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

	name_the_rest(pc);
	index_copies();
	return true;
}

// The copies of each name, in reading order.
void GameFolder::index_copies() {
	by_name_.clear();
	for (uint32_t a = 0; a < archives_.size(); a++) {
		const Archive &cpk = *archives_[a];
		const std::string own_locale = mpq_ ? locale_in(stems_[a]) : "";
		// an update by its name, or by what only an update holds
		const bool changes = mpq_ && std::any_of(cpk.files().begin(), cpk.files().end(),
				[](const ArchiveFile &f) { return f.patch || f.deleted; });
		const uint32_t update = mpq_ ? update_in(stems_[a], changes) : 0;
		const auto &names = cpk.names();
		for (uint32_t i = 0; i < cpk.files().size(); i++) {
			int32_t n = cpk.files()[i].name;
			if (n < 0) {
				continue;
			}
			const std::string &full = names[size_t(n)];
			if (mpq_ && full[0] == '(') {
				continue;  // the archive's own: (listfile), (attributes)
			}
			size_t bar = full.find('|');
			Copy copy{ a, i, 0, "" };
			if (bar != std::string::npos && bar + 1 < full.size()) {
				copy.locale = full.substr(bar + 1);
				copy.rank = copy.locale == "enUS" ? 1 : 2;
			}
			if (mpq_) {
				copy.update = update;
				copy.locale = cpk.files()[i].locale.empty() ? own_locale : cpk.files()[i].locale;
				copy.rank = copy.locale.empty() ? 0 : (copy.locale == "enUS" ? 1 : 2);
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
			if (x.locale != y.locale) {
				return x.locale < y.locale;
			}
			return x.update > y.update;
		});
	}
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
				if (glob_match(wanted, lower_ascii(name)) && (!mpq_ || has(name))) {
					found.insert(name);
				}
			}
		}
	}
	return std::vector<std::string>(found.begin(), found.end());
}

bool GameFolder::has(const std::string &name) const {
	auto it = by_name_.find(lower_ascii(name.substr(0, name.find('|'))));
	if (it == by_name_.end()) {
		return false;
	}
	const Copy &c = it->second.front();
	return !archives_[c.archive]->files()[c.file].deleted;
}

// A patch may be of the update before it or of the first file, in its own locale or not: its MD5 tells. So the
// older whole copies are tried, and what the older patches make of them.
bool GameFolder::read_copy(const std::vector<Copy> &copies, size_t at, std::vector<uint8_t> &out,
		std::string *error) const {
	auto file_of = [this](const Copy &c) -> const ArchiveFile & { return archives_[c.archive]->files()[c.file]; };
	const Copy &wanted = copies[at];
	if (file_of(wanted).deleted) {
		if (error) {
			*error = "an update took the file away";
		}
		return false;
	}
	if (!file_of(wanted).patch) {
		return archives_[wanted.archive]->read_file(file_of(wanted), 0, out, error);
	}
	std::vector<uint8_t> newest;
	if (!archives_[wanted.archive]->read_file(file_of(wanted), 0, newest, error)) {
		return false;
	}
	std::vector<const Copy *> older;
	for (const Copy &c : copies) {
		if (&c != &wanted && c.update <= wanted.update && !file_of(c).deleted) {
			older.push_back(&c);
		}
	}
	std::stable_sort(older.begin(), older.end(), [&wanted](const Copy *x, const Copy *y) {
		const int a = x->locale == wanted.locale ? 0 : (x->locale.empty() ? 1 : 2);
		const int b = y->locale == wanted.locale ? 0 : (y->locale.empty() ? 1 : 2);
		return a != b ? a < b : x->update < y->update;
	});
	std::string message = "a patch with no older copy of the file";
	std::vector<std::vector<uint8_t>> versions;
	auto from_version = [&](const std::vector<uint8_t> &patch, size_t first, std::vector<uint8_t> &made) {
		for (size_t v = versions.size(); v > first; v--) {
			if (apply_patch(patch, versions[v - 1], made, &message)) {
				return true;
			}
		}
		return false;
	};
	for (const Copy *c : older) {
		std::vector<uint8_t> data;
		if (!file_of(*c).patch && archives_[c->archive]->read_file(file_of(*c), 0, data, &message)) {
			versions.push_back(std::move(data));
			if (from_version(newest, versions.size() - 1, out)) {
				return true;
			}
		}
	}
	for (const Copy *c : older) {
		std::vector<uint8_t> patch, made;
		if (!versions.empty() && file_of(*c).patch && archives_[c->archive]->read_file(file_of(*c), 0, patch, &message) &&
				from_version(patch, 0, made)) {
			versions.push_back(std::move(made));
			if (from_version(newest, versions.size() - 1, out)) {
				return true;
			}
		}
	}
	out.clear();
	if (error) {
		*error = message;
	}
	return false;
}

// The names the archives' own lists leave out: every other list's, and the index's (group folder\\name.ext).
void GameFolder::name_the_rest(const std::vector<MpqArchive *> &archives) {
	if (archives.empty()) {
		return;
	}
	struct Kind {
		uint32_t group;
		const char *folder, *ext;
	};
	static const Kind KINDS[] = { { 1, "Actor", "acr" }, { 2, "Adventure", "adv" }, { 3, "AIBehavior", "aib" },
		{ 4, "AIState", "ais" }, { 5, "AmbientSound", "ams" }, { 6, "Anim", "ani" }, { 7, "Anim2D", "an2" },
		{ 8, "AnimSet", "ans" }, { 9, "Appearance", "app" }, { 11, "Cloth", "clt" }, { 12, "Conversation", "cnv" },
		{ 13, "ConversationList", "cnl" }, { 14, "EffectGroup", "efg" }, { 15, "Encounter", "enc" },
		{ 17, "Explosion", "xpl" }, { 18, "FlagSet", "flg" }, { 19, "Font", "fnt" }, { 20, "GameBalance", "gam" },
		{ 21, "Globals", "glo" }, { 22, "LevelArea", "lvl" }, { 23, "Light", "lit" }, { 24, "MarkerSet", "mrk" },
		{ 25, "Monster", "mon" }, { 26, "Observer", "obs" }, { 27, "Particle", "prt" }, { 28, "Physics", "phy" },
		{ 29, "Power", "pow" }, { 31, "Quest", "qst" }, { 32, "Rope", "rop" }, { 33, "Scene", "scn" },
		{ 35, "Script", "scr" }, { 36, "ShaderMap", "shm" }, { 37, "Shaders", "shd" }, { 38, "Shakes", "shk" },
		{ 39, "SkillKit", "skl" }, { 40, "Sound", "snd" }, { 41, "SoundBank", "sbk" }, { 42, "StringList", "stl" },
		{ 43, "Surface", "srf" }, { 44, "Textures", "tex" }, { 45, "Trail", "trl" }, { 46, "UI", "ui" },
		{ 47, "Weather", "wth" }, { 48, "Worlds", "wrl" }, { 49, "Recipe", "rcp" }, { 51, "Condition", "cnd" },
		{ 52, "TreasureClass", "trs" }, { 54, "Conductor", "con" }, { 55, "TimedEvent", "tme" }, { 56, "Act", "act" },
		{ 57, "Material", "mat" }, { 58, "QuestRange", "qsr" }, { 59, "Lore", "lor" }, { 60, "Reverb", "rev" },
		{ 61, "PhysMesh", "phm" }, { 62, "Music", "mus" }, { 63, "Tutorial", "tut" }, { 64, "BossEncounter", "bos" },
		{ 67, "AnimTree", "ant" }, { 68, "Vibrations", "vib" }, { 69, "DungeonFinder", "dfn" } };
	auto nameless = [](const MpqArchive *a) {
		return std::any_of(a->files().begin(), a->files().end(), [](const ArchiveFile &f) { return f.name < 0; });
	};
	if (std::none_of(archives.begin(), archives.end(), nameless)) {
		return;
	}
	std::set<std::string> all;
	for (MpqArchive *a : archives) {
		all.insert(a->names().begin(), a->names().end());
	}
	{
		const std::vector<std::string> listed(all.begin(), all.end());
		for (MpqArchive *a : archives) {
			a->learn_names(listed);
		}
	}
	index_copies();  // so that the index is read as its updates left it
	for (const auto &item : by_name_) {
		if (item.first != "coretoc.dat" && (item.first.size() < 12 ||
				item.first.compare(item.first.size() - 12, 12, "\\coretoc.dat") != 0)) {
			continue;
		}
		std::vector<uint8_t> data;
		std::vector<TocEntry> entries;
		if (read(item.first, data, nullptr) && parse_core_toc(data.data(), data.size(), build_, entries, nullptr)) {
			for (const TocEntry &e : entries) {
				for (const Kind &k : KINDS) {
					if (int32_t(k.group) == e.group) {
						all.insert(std::string(k.folder) + "\\" + e.name + "." + k.ext);
					}
				}
			}
		}
	}
	const std::vector<std::string> names(all.begin(), all.end());
	for (MpqArchive *a : archives) {
		if (nameless(a)) {
			a->learn_names(names);
		}
	}
	for (size_t i = 0; i < archives_.size(); i++) {
		const auto &files = archives_[i]->files();
		const auto n = std::count_if(files.begin(), files.end(), [](const ArchiveFile &f) { return f.name < 0; });
		if (n) {
			unread_.push_back({ stems_[i], std::to_string(n) + " files with no known name" });
		}
	}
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
	if (mpq_) {  // the first copy and no other: one that fails must not pass an older or foreign one for it
		for (size_t i = 0; i < it->second.size(); i++) {
			const Copy &c = it->second[i];
			if (!wanted_locale.empty() && c.locale != wanted_locale) {
				continue;
			}
			std::string message;
			try {
				if (read_copy(it->second, i, out, &message)) {
					return true;
				}
			} catch (const std::bad_alloc &) {
				message = "not enough memory";
			}
			out.clear();
			first_error = stems_[c.archive] + ": " + message;
			break;
		}
		if (error) {
			*error = first_error.empty() ? name + ": no copy in this locale" : first_error;
		}
		return false;
	}
	for (const Copy &c : it->second) {
		if (!wanted_locale.empty() && c.locale != wanted_locale) {
			continue;
		}
		Archive &cpk = *archives_[c.archive];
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
	if (mpq_) {  // the index as its updates left it
		for (const auto &item : by_name_) {
			const size_t slash = item.first.find_last_of("/\\");
			if (is_index_name(slash == std::string::npos ? item.first : item.first.substr(slash + 1))) {
				std::vector<uint8_t> data;
				std::string message;
				if (read(item.first, data, &message)) {
					take(item.first, data);
				} else {
					index_unread_.push_back({ item.first, message });
				}
			}
		}
		return;
	}
	for (size_t a = 0; a < archives_.size(); a++) {
		Archive &cpk = *archives_[a];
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
