#include "d3_game.h"

#include "d3/texture.h"

#include <godot_cpp/classes/hashing_context.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/dictionary.hpp>

namespace godot {

namespace {

// Archive names are Latin-1 bytes; GDScript sees them as the same characters.
String from_latin1(const std::string &s) {
	return String(s.c_str());  // godot-cpp reads a char string as Latin-1; names hold no NUL
}

std::string to_latin1(const String &s) {
	std::string out;
	out.reserve(size_t(s.length()));
	for (int64_t i = 0; i < s.length(); i++) {
		char32_t c = s[i];
		out.push_back(c < 256 ? char(c) : '?');
	}
	return out;
}

std::string to_utf8(const String &s) {
	CharString u = s.utf8();
	return std::string(u.get_data(), size_t(u.length()));
}

}  // namespace

bool D3Game::open(const String &dir) {
	auto folder = std::make_unique<d3::GameFolder>();
	if (!folder->open(to_utf8(dir))) {
		error_ = String::utf8(folder->error().c_str());
		folder_.reset();
		return false;
	}
	folder_ = std::move(folder);
	error_ = "";
	return true;
}

String D3Game::get_build() const { return folder_ ? String(folder_->build().c_str()) : String(); }

PackedStringArray D3Game::archives() const {
	PackedStringArray out;
	if (folder_) {
		for (const std::string &s : folder_->archive_names()) {
			out.push_back(String::utf8(s.c_str()));
		}
	}
	return out;
}

Array D3Game::unread_archives() const {
	Array out;
	if (folder_) {
		for (const d3::ArchiveProblem &p : folder_->unread()) {
			Dictionary d;
			d["archive"] = String::utf8(p.archive.c_str());
			d["message"] = String::utf8(p.message.c_str());
			out.push_back(d);
		}
	}
	return out;
}

int D3Game::file_count() const { return folder_ ? int(folder_->file_count()) : 0; }

PackedStringArray D3Game::list(const String &pattern) const {
	PackedStringArray out;
	if (folder_) {
		for (const std::string &s : folder_->list(to_latin1(pattern))) {
			out.push_back(from_latin1(s));
		}
	}
	return out;
}

bool D3Game::has(const String &name) const { return folder_ && folder_->has(to_latin1(name)); }

PackedByteArray D3Game::read(const String &name) {
	PackedByteArray out;
	if (!folder_) {
		error_ = "no game folder is open";
		return out;
	}
	std::vector<uint8_t> bytes;
	std::string message;
	if (!folder_->read(to_latin1(name), bytes, &message)) {
		error_ = from_latin1(message);
		return out;
	}
	out.resize(int64_t(bytes.size()));
	if (!bytes.empty()) {
		memcpy(out.ptrw(), bytes.data(), bytes.size());
	}
	error_ = "";
	return out;
}

String D3Game::sha256(const String &name) {
	PackedByteArray bytes = read(name);
	if (!error_.is_empty()) {
		return String();
	}
	Ref<HashingContext> ctx;
	ctx.instantiate();
	ctx->start(HashingContext::HASH_SHA256);
	if (bytes.size() > 0) {
		ctx->update(bytes);
	}
	return ctx->finish().hex_encode();
}

Ref<Image> D3Game::texture(const String &name, int level, int face, int z) {
	PackedByteArray bytes = read(name);
	if (!error_.is_empty()) {
		return Ref<Image>();
	}
	d3::Texture tex;
	std::string message;
	std::vector<uint8_t> rgba;
	uint32_t w = 0, h = 0;
	if (!d3::parse_texture(bytes.ptr(), size_t(bytes.size()), folder_->build(), tex, message) ||
			!d3::decode_texture(tex, level, face, z, rgba, w, h, message)) {
		error_ = from_latin1(message);
		return Ref<Image>();
	}
	PackedByteArray data;
	data.resize(int64_t(rgba.size()));
	memcpy(data.ptrw(), rgba.data(), rgba.size());
	return Image::create_from_data(int32_t(w), int32_t(h), false, Image::FORMAT_RGBA8, data);
}

Dictionary D3Game::texture_info(const String &name) {
	Dictionary out;
	PackedByteArray bytes = read(name);
	if (!error_.is_empty()) {
		return out;
	}
	d3::Texture tex;
	std::string message;
	if (!d3::parse_texture(bytes.ptr(), size_t(bytes.size()), folder_->build(), tex, message)) {
		error_ = from_latin1(message);
		return out;
	}
	out["format"] = tex.format;
	out["width"] = tex.width;
	out["height"] = tex.height;
	out["faces"] = tex.faces;
	out["depth"] = tex.depth;
	out["levels"] = tex.levels();
	return out;
}

String D3Game::sno_name(int group, int handle) const {
	std::string name;
	if (folder_ && folder_->sno_name(uint32_t(group), uint32_t(handle), name)) {
		return from_latin1(name);
	}
	return String();
}

int64_t D3Game::sno_handle(int group, const String &name) const {
	uint32_t handle = 0;
	if (folder_ && folder_->sno_handle(uint32_t(group), to_latin1(name), handle)) {
		return int64_t(int32_t(handle));
	}
	return -1;
}

int D3Game::index_size() const { return folder_ ? int(folder_->index_size()) : 0; }

Array D3Game::index_unread() const {
	Array out;
	if (folder_) {
		for (const d3::ArchiveProblem &p : folder_->index_unread()) {
			Dictionary d;
			d["index"] = from_latin1(p.archive);
			d["message"] = from_latin1(p.message);
			out.push_back(d);
		}
	}
	return out;
}

void D3Game::_bind_methods() {
	ClassDB::bind_method(D_METHOD("open", "dir"), &D3Game::open);
	ClassDB::bind_method(D_METHOD("is_open"), &D3Game::is_open);
	ClassDB::bind_method(D_METHOD("get_error"), &D3Game::get_error);
	ClassDB::bind_method(D_METHOD("get_build"), &D3Game::get_build);
	ClassDB::bind_method(D_METHOD("archives"), &D3Game::archives);
	ClassDB::bind_method(D_METHOD("unread_archives"), &D3Game::unread_archives);
	ClassDB::bind_method(D_METHOD("file_count"), &D3Game::file_count);
	ClassDB::bind_method(D_METHOD("list", "pattern"), &D3Game::list);
	ClassDB::bind_method(D_METHOD("has", "name"), &D3Game::has);
	ClassDB::bind_method(D_METHOD("read", "name"), &D3Game::read);
	ClassDB::bind_method(D_METHOD("sha256", "name"), &D3Game::sha256);
	ClassDB::bind_method(D_METHOD("texture", "name", "level", "face", "z"), &D3Game::texture, DEFVAL(0), DEFVAL(0),
			DEFVAL(0));
	ClassDB::bind_method(D_METHOD("texture_info", "name"), &D3Game::texture_info);
	ClassDB::bind_method(D_METHOD("sno_name", "group", "handle"), &D3Game::sno_name);
	ClassDB::bind_method(D_METHOD("sno_handle", "group", "name"), &D3Game::sno_handle);
	ClassDB::bind_method(D_METHOD("index_size"), &D3Game::index_size);
	ClassDB::bind_method(D_METHOD("index_unread"), &D3Game::index_unread);
}

}  // namespace godot
