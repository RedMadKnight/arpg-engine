#include "casc.h"

#include "inflate.h"
#include "mpq.h"  // md5
#include "toc.h"

#include <algorithm>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <map>
#include <new>
#include <unordered_map>

namespace fs = std::filesystem;

namespace d3 {

namespace {

const size_t RECORD_HEADER = 30;              // before each file's BLTE data in data.NNN
const uint64_t MOST_DECODED = uint64_t(1) << 31;  // ours: no file of the game comes near it

uint32_t le32(const uint8_t *p) {
	return uint32_t(p[0]) | (uint32_t(p[1]) << 8) | (uint32_t(p[2]) << 16) | (uint32_t(p[3]) << 24);
}

uint64_t big(const uint8_t *p, int bytes) {
	uint64_t v = 0;
	for (int i = 0; i < bytes; i++) {
		v = (v << 8) | p[i];
	}
	return v;
}

bool failed(std::string *error, const std::string &message) {
	if (error) {
		*error = message;
	}
	return false;
}

std::string lowered(std::string s) {
	for (char &c : s) {
		c = (c >= 'A' && c <= 'Z') ? char(c - 'A' + 'a') : c;
	}
	return s;
}

// Bob Jenkins' lookup3 (public domain), two seeds in and two results out (hashlittle2).
void lookup3(const uint8_t *k, size_t n, uint32_t &first, uint32_t &second) {
	auto rot = [](uint32_t x, int by) { return (x << by) | (x >> (32 - by)); };
	uint32_t a = 0xdeadbeef + uint32_t(n) + first, b = a, c = a + second;
	while (n > 12) {
		a += le32(k);
		b += le32(k + 4);
		c += le32(k + 8);
		a -= c; a ^= rot(c, 4); c += b;
		b -= a; b ^= rot(a, 6); a += c;
		c -= b; c ^= rot(b, 8); b += a;
		a -= c; a ^= rot(c, 16); c += b;
		b -= a; b ^= rot(a, 19); a += c;
		c -= b; c ^= rot(b, 4); b += a;
		n -= 12;
		k += 12;
	}
	if (n) {
		uint8_t rest[12] = {};
		std::memcpy(rest, k, n);
		a += le32(rest);
		b += le32(rest + 4);
		c += le32(rest + 8);
		c ^= b; c -= rot(b, 14);
		a ^= c; a -= rot(c, 11);
		b ^= a; b -= rot(a, 25);
		c ^= b; c -= rot(b, 16);
		a ^= c; a -= rot(c, 4);
		b ^= a; b -= rot(a, 14);
		c ^= b; c -= rot(b, 24);
	}
	first = c;
	second = b;
}

bool read_whole(const fs::path &path, std::vector<uint8_t> &out) {
	std::ifstream in(path, std::ios::binary);
	if (!in) {
		return false;
	}
	out.assign(std::istreambuf_iterator<char>(in), std::istreambuf_iterator<char>());
	return !in.bad();
}

// The lines of a text file, without a byte order mark and carriage returns.
std::vector<std::string> lines_of(const std::vector<uint8_t> &data) {
	std::vector<std::string> out(1);
	const size_t from = data.size() >= 3 && data[0] == 0xEF && data[1] == 0xBB && data[2] == 0xBF ? 3 : 0;
	for (size_t i = from; i < data.size(); i++) {
		if (data[i] == '\n') {
			out.emplace_back();
		} else if (data[i] != '\r') {
			out.back() += char(data[i]);
		}
	}
	return out;
}

std::vector<std::string> split(const std::string &s, char by) {
	std::vector<std::string> out(1);
	for (char c : s) {
		if (c == by) {
			out.emplace_back();
		} else {
			out.back() += c;
		}
	}
	return out;
}

bool hex_key(const std::string &text, std::array<uint8_t, 16> &out) {
	if (text.size() != 32) {
		return false;
	}
	for (size_t i = 0; i < 32; i++) {
		const char c = text[i];
		const int v = c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1;
		if (v < 0) {
			return false;
		}
		out[i / 2] = uint8_t(i % 2 ? out[i / 2] | v : v << 4);
	}
	return true;
}

// The bytes of BLTE data. `key`: the start of its encoded key, which is the MD5 of its header; with each part's
// own MD5 in that header, the whole is checked.
bool decode_blte(const uint8_t *data, size_t size, const std::array<uint8_t, 9> &key, std::vector<uint8_t> &out,
		std::string *error) {
	out.clear();
	if (size < 8 || std::memcmp(data, "BLTE", 4) != 0) {
		return failed(error, "no BLTE data in its place (not installed whole, or damaged)");
	}
	const uint64_t header = big(data + 4, 4);
	uint64_t parts = 1;
	if (header) {
		if (header > size || header < 12 || data[8] != 0x0F || (parts = big(data + 9, 3)) == 0 || header != 12 + parts * 24) {
			return failed(error, "a BLTE header of another form");
		}
	}
	uint8_t sum[16];
	md5(data, header ? size_t(header) : size, sum);
	if (std::memcmp(sum, key.data(), key.size()) != 0) {
		return failed(error, "its data is another file's, or damaged");
	}
	uint64_t total = 0;
	for (uint64_t i = 0; header && i < parts; i++) {
		total += big(data + 12 + i * 24 + 4, 4);
	}
	if (total > MOST_DECODED) {
		return failed(error, "too large");
	}
	uint64_t at = header ? header : 8;
	for (uint64_t i = 0; i < parts; i++) {
		const uint8_t *row = data + 12 + i * 24;
		const uint64_t packed = header ? big(row, 4) : size - at;
		const uint64_t want = header ? big(row + 4, 4) : MOST_DECODED;
		if (packed < 1 || packed > size - at) {
			return failed(error, "a part runs past the end");
		}
		const uint8_t *part = data + at;
		if (header) {
			md5(part, size_t(packed), sum);
			if (std::memcmp(sum, row + 8, 16) != 0) {
				return failed(error, "a damaged part");
			}
		}
		const size_t before = out.size();
		if (part[0] == 'N') {
			out.insert(out.end(), part + 1, part + packed);
		} else if (part[0] == 'Z') {
			// zlib makes at most some 1032 bytes of one: no more is set aside on the header's word
			InflateResult r = zlib_inflate(part + 1, size_t(packed - 1),
					size_t(header ? std::min(want, packed * 1040) : 0), size_t(want));
			if (!r.error.empty() || !r.eof) {
				return failed(error, r.error.empty() ? "a part is cut short" : r.error);
			}
			if (out.empty()) {
				out = std::move(r.out);
			} else {
				out.insert(out.end(), r.out.begin(), r.out.end());
			}
		} else if (part[0] == 'E') {
			static const char HEX[] = "0123456789abcdef";
			std::string name;
			for (int b = 9; b >= 2 && packed >= 10; b--) {
				name += HEX[part[b] >> 4];
				name += HEX[part[b] & 15];
			}
			return failed(error, "encrypted (key " + name + "), not read");
		} else {
			return failed(error, "a part packed in a way not read (" + std::to_string(part[0]) + ")");
		}
		if (header && out.size() - before != want) {
			return failed(error, "a part of the wrong size");
		}
		at += packed;
	}
	if (at != size) {
		return failed(error, "bytes left over behind its parts");
	}
	return true;
}

// Reads a buffer's little-endian numbers, keys and zero-ended texts, never past its end.
struct Cursor {
	const std::vector<uint8_t> &data;
	size_t at = 0;

	size_t left() const { return data.size() - at; }
	bool number(uint32_t &v) {
		if (left() < 4) {
			return false;
		}
		v = le32(data.data() + at);
		at += 4;
		return true;
	}
	bool key(std::array<uint8_t, 16> &k) {
		if (left() < 16) {
			return false;
		}
		std::memcpy(k.data(), data.data() + at, 16);
		at += 16;
		return true;
	}
	bool text(std::string &s) {
		if (!left()) {
			return false;
		}
		const void *end = std::memchr(data.data() + at, 0, left());
		if (!end) {
			return false;
		}
		const size_t n = size_t(static_cast<const uint8_t *>(end) - (data.data() + at));
		s.assign(reinterpret_cast<const char *>(data.data() + at), n);
		at += n + 1;
		return true;
	}
};

// A root folder named after a language: enUS and the like.
bool is_locale(const std::string &s) {
	auto in = [&s](size_t i, char from, char to) { return s[i] >= from && s[i] <= to; };
	return s.size() == 4 && in(0, 'a', 'z') && in(1, 'a', 'z') && in(2, 'A', 'Z') && in(3, 'A', 'Z');
}

}  // namespace

// The encoding table: content key -> the keys it is stored under.
struct CascArchive::Encoding {
	std::vector<uint8_t> data;
	size_t rows = 0, pages = 0, page_size = 0;  // rows: where the page rows start
	uint64_t count = 0;

	bool parse(std::string *error) {
		if (data.size() < 0x16 || data[0] != 'E' || data[1] != 'N' || data[2] != 1 || data[3] != 16 || data[4] != 16) {
			return failed(error, "an encoding table of another form");
		}
		page_size = size_t(big(&data[5], 2)) * 1024;
		count = big(&data[9], 4);
		const uint64_t start = 0x16 + big(&data[0x12], 4);
		if (!page_size || start + count * (32 + uint64_t(page_size)) > data.size()) {
			return failed(error, "the encoding table runs past its end");
		}
		rows = size_t(start);
		pages = rows + size_t(count) * 32;
		return true;
	}

	// The entry of a content key: its decoded size, and its encoded keys one after the other.
	const uint8_t *find(const Key &key, uint64_t &size, int &keys) const {
		uint64_t low = 0, high = count;  // the last page whose first key is not above it
		while (low < high) {
			const uint64_t mid = (low + high) / 2;
			if (std::memcmp(&data[rows + size_t(mid) * 32], key.data(), 16) <= 0) {
				low = mid + 1;
			} else {
				high = mid;
			}
		}
		if (!low) {
			return nullptr;
		}
		const uint8_t *p = data.data() + pages + size_t(low - 1) * page_size, *end = p + page_size;
		while (end - p >= 38 && p[0] && size_t(end - p) >= 22 + size_t(p[0]) * 16) {
			if (std::memcmp(p + 6, key.data(), 16) == 0) {
				keys = p[0];
				size = big(p + 1, 5);
				return p + 22;
			}
			p += 22 + size_t(p[0]) * 16;
		}
		return nullptr;
	}
};

CascArchive::~CascArchive() {
	for (auto &d : data_) {
		if (d && d->file) {
			std::fclose(d->file);
		}
	}
}

bool CascArchive::fail(const std::string &message) {
	error_ = message;
	return false;
}

bool CascArchive::open(const std::string &path) {
	const fs::path info = fs::u8path(path);
	data_dir_ = (info.parent_path() / "Data").u8string();
	std::error_code ec;
	if (!fs::is_directory(fs::u8path(data_dir_), ec)) {
		data_dir_ = (info.parent_path() / "data").u8string();
	}
	std::vector<uint8_t> text;
	if (!read_whole(info, text)) {
		return fail("cannot read .build.info");
	}
	int key_at = -1, active_at = -1, product_at = -1;
	bool head = false;
	std::vector<std::string> builds;
	for (const std::string &line : lines_of(text)) {
		if (line.empty() || line[0] == '#') {
			continue;
		}
		const std::vector<std::string> cells = split(line, '|');
		if (!head) {
			head = true;
			for (size_t i = 0; i < cells.size(); i++) {
				std::string name = lowered(cells[i].substr(0, cells[i].find('!')));
				name.erase(std::remove(name.begin(), name.end(), ' '), name.end());
				if (name == "buildkey") {
					key_at = int(i);
				} else if (name == "active") {
					active_at = int(i);
				} else if (name == "product") {
					product_at = int(i);
				}
			}
			continue;
		}
		auto cell = [&cells](int i) { return i >= 0 && size_t(i) < cells.size() ? cells[size_t(i)] : std::string(); };
		if (active_at >= 0 && cell(active_at) != "1") {
			continue;
		}
		// the game itself before its test version, should both be active
		builds.insert(cell(product_at) == "d3" ? builds.begin() : builds.end(), lowered(cell(key_at)));
	}
	if (builds.empty()) {
		return fail(".build.info names no active build");
	}
	if (!load_indexes()) {
		return false;
	}
	for (const std::string &b : builds) {
		if (open_build(b)) {
			error_.clear();
			return true;
		}
	}
	return false;
}

bool CascArchive::open_build(const std::string &build_key) {
	Key key;
	if (!hex_key(build_key, key)) {
		return fail(".build.info has no build key");
	}
	std::vector<uint8_t> text;
	if (!read_whole(fs::u8path(data_dir_) / "config" / build_key.substr(0, 2) / build_key.substr(2, 2) / build_key, text)) {
		return fail("the build's config file is missing");
	}
	std::map<std::string, std::vector<std::string>> config;
	for (const std::string &line : lines_of(text)) {
		const size_t equals = line.find('=');
		if (line.empty() || line[0] == '#' || equals == std::string::npos) {
			continue;
		}
		std::string name = line.substr(0, equals);
		name.erase(std::remove(name.begin(), name.end(), ' '), name.end());
		for (const std::string &v : split(line.substr(equals + 1), ' ')) {
			if (!v.empty()) {
				config[name].push_back(v);
			}
		}
	}
	Key root, encoding_content, encoding_key;
	const auto &r = config["root"], &e = config["encoding"];
	if (r.empty() || !hex_key(r[0], root) || e.size() < 2 || !hex_key(e[0], encoding_content) || !hex_key(e[1], encoding_key)) {
		return fail("the build's config file names no root or encoding table");
	}
	const Place *place = find_place(encoding_key.data());
	Encoding encoding;
	std::string message = "not in the index files";
	if (!place || !read_place(*place, 0, encoding.data, &message) || !encoding.parse(&message)) {
		return fail("the encoding table: " + message + " (is the game installed whole?)");
	}
	return load_root(encoding, root);
}

// The newest index file of each of the 16 buckets; where it is damaged, the one before it.
bool CascArchive::load_indexes() {
	std::map<int, std::map<uint32_t, std::string, std::greater<uint32_t>>> found;
	std::error_code ec;
	for (fs::directory_iterator it(fs::u8path(data_dir_) / "data", ec), end; !ec && it != end; it.increment(ec)) {
		const std::string name = lowered(it->path().filename().u8string());
		if (name.size() != 14 || name.compare(10, 4, ".idx") != 0 ||
				name.find_first_not_of("0123456789abcdef") != 10) {
			continue;
		}
		found[std::stoi(name.substr(0, 2), nullptr, 16)][uint32_t(std::stoul(name.substr(2, 8), nullptr, 16))] = it->path().u8string();
	}
	for (const auto &bucket : found) {
		for (const auto &version : bucket.second) {
			std::vector<Place> part;
			if (bucket.first < 16 && load_index(version.second, bucket.first, part)) {
				places_.insert(places_.end(), part.begin(), part.end());
				break;
			}
		}
	}
	if (places_.empty()) {
		return fail("no index files (.idx) that can be read in Data/data");
	}
	std::stable_sort(places_.begin(), places_.end(), [](const Place &a, const Place &b) { return a.key < b.key; });
	places_.erase(std::unique(places_.begin(), places_.end(), [](const Place &a, const Place &b) { return a.key == b.key; }),
			places_.end());
	uint16_t last = 0;
	for (const Place &p : places_) {
		last = std::max(last, p.archive);
		total_ += p.size;
	}
	data_.resize(size_t(last) + 1);
	for (auto &d : data_) {
		d = std::make_unique<DataFile>();
	}
	return true;
}

bool CascArchive::load_index(const std::string &path, int bucket, std::vector<Place> &out) const {
	const size_t ENTRY = 18, JOURNAL = 0x1000, PAGE = 0x200, ROW = 24;
	std::vector<uint8_t> d;
	if (!read_whole(fs::u8path(path), d) || d.size() < 0x28 || le32(&d[0]) != 0x10 || d[8] != 7 || d[9] != 0 ||
			d[0x0A] != bucket || d[0x0B] != 0 || d[0x0C] != 4 || d[0x0D] != 5 || d[0x0E] != 9 || d[0x0F] != 30) {
		return false;
	}
	uint32_t first = 0, second = 0;
	lookup3(&d[8], 0x10, first, second);
	if (first != le32(&d[4])) {
		return false;
	}
	auto take = [&out](const uint8_t *p) {
		Place place;
		std::memcpy(place.key.data(), p, 9);
		const uint64_t position = big(p + 9, 5);
		place.archive = uint16_t(position >> 30);
		place.offset = uint32_t(position & 0x3FFFFFFF);
		place.size = le32(p + 14);
		if (place.size > RECORD_HEADER) {  // the others hold no file
			out.push_back(place);
		}
	};
	const size_t length = le32(&d[0x20]);
	if (length && length % ENTRY == 0 && length <= d.size() - 0x28) {
		first = second = 0;
		for (size_t at = 0; at < length; at += ENTRY) {
			lookup3(&d[0x28 + at], ENTRY, first, second);
		}
		if (first == le32(&d[0x24])) {
			for (size_t at = 0; at < length; at += ENTRY) {
				take(&d[0x28 + at]);
			}
			return true;
		}
	}
	// its other form: pages of entries, each with a hash of its own; the last one of a key counts
	for (size_t page = JOURNAL; page + PAGE <= d.size(); page += PAGE) {
		for (size_t at = page; at + ROW <= page + PAGE; at += ROW) {
			first = second = 0;
			lookup3(&d[at + 4], 19, first, second);
			if ((first | 0x80000000u) != le32(&d[at])) {
				break;
			}
			take(&d[at + 4]);
		}
	}
	std::reverse(out.begin(), out.end());
	return !out.empty();
}

const CascArchive::Place *CascArchive::find_place(const uint8_t *encoded_key) const {
	auto it = std::lower_bound(places_.begin(), places_.end(), encoded_key,
			[](const Place &p, const uint8_t *k) { return std::memcmp(p.key.data(), k, 9) < 0; });
	return it != places_.end() && std::memcmp(it->key.data(), encoded_key, 9) == 0 ? &*it : nullptr;
}

// `want`: the size the file must have, 0 when it is not known.
bool CascArchive::read_place(const Place &place, uint64_t want, std::vector<uint8_t> &out, std::string *error) {
	DataFile &d = *data_[place.archive];
	std::string name = std::to_string(place.archive);
	name = "data." + std::string(name.size() < 3 ? 3 - name.size() : 0, '0') + name;
	std::vector<uint8_t> raw;
	{
		std::lock_guard<std::mutex> lock(d.mutex);
		if (!d.tried) {
			d.tried = true;
			const fs::path path = fs::u8path(data_dir_) / "data" / name;
#ifdef _WIN32
			d.file = _wfopen(path.c_str(), L"rb");  // others may go on reading and writing it
#else
			d.file = std::fopen(path.c_str(), "rb");
#endif
			std::error_code ec;
			d.size = d.file ? uint64_t(fs::file_size(path, ec)) : 0;
			if (ec) {
				d.size = 0;
			}
		}
		if (!d.file) {
			return failed(error, name + " is missing");
		}
		if (uint64_t(place.offset) + place.size > d.size) {
			return failed(error, name + " is too short (not installed whole)");
		}
		raw.resize(place.size);
#ifdef _WIN32
		const bool there = _fseeki64(d.file, int64_t(place.offset), SEEK_SET) == 0;
#else
		const bool there = fseeko(d.file, off_t(place.offset), SEEK_SET) == 0;
#endif
		if (!there || std::fread(raw.data(), 1, raw.size(), d.file) != raw.size()) {
			return failed(error, name + " cannot be read");
		}
	}
	// the 30-byte header may be anything in real copies: the BLTE data proves itself
	if (!decode_blte(raw.data() + RECORD_HEADER, raw.size() - RECORD_HEADER, place.key, out, error)) {
		out.clear();
		return false;
	}
	if (want && out.size() != want) {
		out.clear();
		return failed(error, "of the wrong size");
	}
	return true;
}

// A file the storage itself needs, checked against its content key.
bool CascArchive::read_content(const Encoding &encoding, const Key &key, std::vector<uint8_t> &out, std::string *error) {
	uint64_t size = 0;
	int keys = 0;
	const uint8_t *k = encoding.find(key, size, keys);
	failed(error, "not installed");
	for (int i = 0; k && i < keys; i++) {
		const Place *place = find_place(k + i * 16);
		if (place && read_place(*place, size, out, error)) {
			uint8_t sum[16];
			md5(out.data(), out.size(), sum);
			if (std::memcmp(sum, key.data(), 16) == 0) {
				return true;
			}
			failed(error, "damaged");
		}
	}
	out.clear();
	return false;
}

bool CascArchive::load_root(const Encoding &encoding, const Key &root) {
	const uint32_t ROOT = 0x8007D0C4, FOLDER = 0xEAF1FE87, PACKAGES = 0xAABB0002;
	std::string message;
	std::vector<uint8_t> data;
	if (!read_content(encoding, root, data, &message)) {
		return fail("the root: " + message);
	}
	struct Asset {
		Key key;
		uint32_t id;
		int64_t part;  // -1: the record itself
	};
	struct Folder {
		std::string name;
		Key key;
		int order = 0;
		std::vector<Asset> assets;
		std::vector<std::pair<Key, std::string>> named;
	};
	std::vector<Folder> folders;
	{
		Cursor in{ data };
		uint32_t mark = 0, count = 0;
		if (!in.number(mark) || mark != ROOT) {
			return fail("the storage of another game than Diablo III");
		}
		if (!in.number(count) || count > in.left() / 17) {
			return fail("the root runs past its end");
		}
		for (uint32_t i = 0; i < count; i++) {
			Folder f;
			if (!in.key(f.key) || !in.text(f.name)) {
				return fail("the root runs past its end");
			}
			f.order = f.name == "Windows" ? 0 : f.name == "Base" ? 2 : is_locale(f.name) ? 3 : 1;
			folders.push_back(std::move(f));
		}
	}
	std::stable_sort(folders.begin(), folders.end(), [](const Folder &a, const Folder &b) { return a.order < b.order; });
	bool windows = false;
	const Folder *base = nullptr;
	for (Folder &f : folders) {
		if (f.order == 1 && windows) {
			continue;  // another platform's
		}
		if (!read_content(encoding, f.key, data, &message)) {
			if (f.order == 2) {
				return fail("the folder Base: " + message);
			}
			continue;  // a language or a platform this copy has not
		}
		Cursor in{ data };
		uint32_t mark = 0, count = 0;
		bool whole = in.number(mark) && mark == FOLDER;
		for (int kind = 0; whole && kind < 2; kind++) {
			const size_t row = kind ? 24 : 20;
			whole = in.number(count) && count <= in.left() / row;
			for (uint32_t i = 0; whole && i < count; i++) {
				Asset a;
				uint32_t part = 0;
				whole = in.key(a.key) && in.number(a.id) && (!kind || in.number(part));
				a.part = kind ? int64_t(part) : -1;
				f.assets.push_back(a);
			}
		}
		whole = whole && in.number(count) && count <= in.left() / 17;
		for (uint32_t i = 0; whole && i < count; i++) {
			std::pair<Key, std::string> n;
			whole = in.key(n.first) && in.text(n.second);
			f.named.push_back(std::move(n));
		}
		if (!whole) {
			return fail("the folder " + f.name + " is of another form, or runs past its end");
		}
		windows = windows || f.order == 0;
		base = f.order == 2 ? &f : base;
	}
	if (!base) {
		return fail("the root has no folder Base");
	}

	// the names: each record's from CoreTOC.dat; its parts' extensions stand in Packages.dat alone
	std::unordered_map<uint32_t, std::pair<int32_t, std::string>> records;
	std::unordered_map<std::string, std::string> extensions;  // lowered path without it -> it, its dot included
	for (const auto &n : base->named) {
		const std::string low = lowered(n.second);
		const std::string file = low.substr(low.find_last_of("/\\") + 1);
		if (file == "coretoc.dat") {
			std::vector<TocEntry> entries;
			if (!read_content(encoding, n.first, data, &message) ||
					!parse_core_toc(data.data(), data.size(), "pc", entries, &message)) {
				return fail("CoreTOC.dat: " + message);
			}
			for (TocEntry &e : entries) {
				records.emplace(uint32_t(e.handle), std::make_pair(e.group, std::move(e.name)));
			}
		} else if (file == "packages.dat") {
			if (!read_content(encoding, n.first, data, &message)) {
				return fail("Packages.dat: " + message);
			}
			Cursor in{ data };
			uint32_t mark = 0, count = 0;
			if (!in.number(mark) || mark != PACKAGES || !in.number(count)) {
				return fail("Packages.dat is of another form");
			}
			std::string path;
			for (uint32_t i = 0; i < count && in.text(path); i++) {
				const size_t dot = path.rfind('.'), slash = path.rfind('\\');
				if (dot != std::string::npos && (slash == std::string::npos || dot > slash)) {
					extensions.emplace(lowered(path.substr(0, dot)), path.substr(dot));
				}
			}
		}
	}
	if (records.empty()) {
		return fail("the folder Base has no CoreTOC.dat");
	}

	std::unordered_map<std::string, int32_t> known;
	uint64_t missing = 0;
	auto add = [&](const Folder &f, const Key &key, const std::string &name) {
		uint64_t size = 0;
		int keys = 0;
		const uint8_t *k = encoding.find(key, size, keys);
		ArchiveFile file;
		file.first = copies_.size();
		for (int i = 0; k && i < keys; i++) {
			if (const Place *place = find_place(k + i * 16)) {
				copies_.push_back(uint32_t(place - places_.data()));
				file.count++;
			}
		}
		if (!file.count) {
			missing += f.order < 3;
			return;
		}
		file.size = size;
		file.locale = f.order == 3 ? f.name : "";
		const auto made = known.emplace(name, int32_t(names_.size()));
		if (made.second) {
			names_.push_back(name);
		}
		file.name = made.first->second;
		files_.push_back(std::move(file));
	};
	for (const Folder &f : folders) {
		for (const Asset &a : f.assets) {
			const auto record = records.find(a.id);
			std::string path, ext;
			if (record == records.end()) {
				path = "SNO\\" + std::to_string(a.id);  // ours: a record the index does not name
			} else {
				const int group = record->second.first;
				const SnoKind *kind = sno_kind(group);
				const std::string number = (group < 10 ? "0" : "") + std::to_string(group);
				path = (kind ? std::string(kind->folder) : "Asset" + number) + "\\" + record->second.second;
				ext = "." + (kind ? std::string(kind->ext) : "a" + number);
			}
			if (a.part >= 0) {
				const std::string number = std::to_string(a.part);
				path += "\\" + std::string(number.size() < 4 ? 4 - number.size() : 0, '0') + number;
				const auto own = extensions.find(lowered(path));
				ext = own == extensions.end() ? ext : own->second;
			}
			add(f, a.key, path + ext);
		}
		for (const auto &n : f.named) {
			add(f, n.first, n.second);
		}
	}
	if (missing) {
		note_ = std::to_string(missing) + " files are not installed";
	}
	return true;
}

bool CascArchive::read_file(const ArchiveFile &file, uint64_t, std::vector<uint8_t> &out, std::string *error) {
	failed(error, "not installed");
	for (uint64_t i = 0; i < file.count; i++) {  // the same content, packed in several ways
		if (read_place(places_[copies_[size_t(file.first + i)]], file.size, out, error)) {
			return true;
		}
	}
	return false;
}

}  // namespace d3
