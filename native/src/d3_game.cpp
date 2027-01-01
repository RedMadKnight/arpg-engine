#include "d3_game.h"

#include <functional>
#include <map>
#include <memory>
#include <atomic>
#include <mutex>
#include <system_error>
#include <thread>
#include <random>
#include <set>
#include "d3/balance.h"
#include "d3/collision.h"
#include "d3/light.h"
#include "d3/journal.h"
#include "d3/surface.h"
#include "d3/ui.h"
#include "d3/explosion.h"
#include "d3/cloth_trail.h"
#include "d3/text.h"
#include "d3/particle.h"
#include "d3/navigation.h"
#include "d3/sound.h"
#include "d3/save.h"
#include "d3/conversation.h"
#include "d3/ai.h"
#include "d3/quest.h"
#include "d3/script.h"

#include <cstring>

#include <algorithm>
#include <cstdlib>
#ifdef __GLIBC__
#include <malloc.h>
#endif
#include <cstdio>
#include <ctime>

#include "d3/gltf.h"
#include "d3/texture.h"
#include "d3/world.h"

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

namespace {
std::mutex open_folders_mutex;
std::map<std::string, std::weak_ptr<d3::GameFolder>> open_folders;  // folder path -> its tables, while open
}  // namespace

bool D3Game::open(const String &dir) {
	actor_infos_.clear();
	monster_infos_.clear();
	masters_.clear();
	std::string path = to_utf8(dir);
	std::shared_ptr<d3::GameFolder> folder;
	{
		std::lock_guard<std::mutex> lock(open_folders_mutex);
		auto it = open_folders.find(path);
		if (it != open_folders.end()) {
			folder = it->second.lock();
		}
	}
	if (!folder) {
		folder = std::make_shared<d3::GameFolder>();
		if (!folder->open(path)) {
			error_ = String::utf8(folder->error().c_str());
			folder_.reset();
			return false;
		}
		std::lock_guard<std::mutex> lock(open_folders_mutex);
		open_folders[path] = folder;
	}
	folder_ = std::move(folder);
	actors_read_ = false;
	sno_groups_.clear();
	actors_by_app_.clear();
	formula_tables_.clear();
	std::vector<uint8_t> bytes;
	std::string message;
	if (read_bytes("GameBalance\\PowerFormulaTables.gam", bytes)) {
		d3::parse_formula_tables(bytes.data(), bytes.size(), folder_->build(), formula_tables_, message);
	}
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

void D3Game::warm(const PackedStringArray &archives) {
	if (!folder_) {
		return;
	}
	std::vector<std::string> stems;
	for (const String &s : archives) {
		stems.push_back(to_utf8(s));
	}
	folder_->warm(stems);
}

bool D3Game::is_warming() const { return folder_ && folder_->warming(); }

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

// A volume texture's slices (level 0) as RGBA8 images, the file read once; empty when one is not read.
Array D3Game::texture_slices(const String &name) {
	Array out;
	PackedByteArray bytes = read(name);
	if (!error_.is_empty()) {
		return out;
	}
	d3::Texture tex;
	std::string message;
	std::vector<uint8_t> rgba;
	uint32_t w = 0, h = 0;
	if (!d3::parse_texture(bytes.ptr(), size_t(bytes.size()), folder_->build(), tex, message)) {
		error_ = from_latin1(message);
		return out;
	}
	for (int z = 0; z < int(tex.depth); z++) {
		if (!d3::decode_texture(tex, 0, 0, z, rgba, w, h, message)) {
			error_ = from_latin1(message);
			return Array();
		}
		PackedByteArray data;
		data.resize(int64_t(rgba.size()));
		memcpy(data.ptrw(), rgba.data(), rgba.size());
		out.push_back(Image::create_from_data(int32_t(w), int32_t(h), false, Image::FORMAT_RGBA8, data));
	}
	return out;
}

// An appearance's overlay projection axis and the fade-out ticks of its overlays: critical-hit blood,
// stoned, chilled, frozen, poisoned (.app +0x1B8..+0x1CC as the files hold them); empty when not read.
PackedInt32Array D3Game::overlay_times(const String &name) {
	PackedInt32Array out;
	if (!folder_ || folder_->build() != "switch") {
		return out;
	}
	PackedByteArray bytes = read(name);
	for (int64_t at = 0x1B8; error_.is_empty() && bytes.size() >= 0x1D0 && at < 0x1D0; at += 4) {
		out.push_back(int32_t(bytes.decode_s32(at)));
	}
	return out;
}

// A scene appearance's sampling grid: {"low", "high" (its heights), "grids": [{"nx", "ny", "base", "box",
// "samples": three ints a sample, from the low bits up (walkable height 8 and surface 24, clutter height and particle, density 4, mask 4 and
// colour 24), a block of nx * ny per look}]}; the samples lie 5 units apart. {} when it has none.
Dictionary D3Game::sample_grids(const String &name) {
	Dictionary out;
	if (!folder_ || folder_->build() != "switch") {
		return out;
	}
	PackedByteArray d = read(name);
	const int64_t size = d.size();
	if (!error_.is_empty() || size < 0x218) {
		return out;
	}
	const int64_t at = int64_t(d.decode_s32(0x210)) + 16, long_ = d.decode_s32(0x214);
	Array grids;
	bool any = false;
	for (int64_t g = at; long_ > 0 && at > 0 && g + 56 <= at + long_ && g + 56 <= size; g += 56) {
		const int64_t nx = d.decode_s32(g), ny = d.decode_s32(g + 4);
		const int64_t from = int64_t(d.decode_s32(g + 16)) + 16, bytes = d.decode_s32(g + 20);
		if (nx < 1 || ny < 1 || nx > 4096 || ny > 4096 || bytes < nx * ny * 12 || from < 16 || from + bytes > size) {
			continue;
		}
		PackedInt32Array samples;
		samples.resize(bytes / 4);
		memcpy(samples.ptrw(), d.ptr() + from, size_t(bytes / 4 * 4));
		for (int64_t i = 1; i + 1 < samples.size() && !any; i += 3) {
			any = (uint32_t(samples[i]) >> 8) != 0xFFFFFF && (samples[i + 1] & 0xF) != 0;
		}
		Dictionary one;
		one["nx"] = nx;
		one["ny"] = ny;
		one["base"] = Vector2(d.decode_float(g + 8), d.decode_float(g + 12));
		Vector3 mid(d.decode_float(g + 32), d.decode_float(g + 36), d.decode_float(g + 40));
		Vector3 half(d.decode_float(g + 44), d.decode_float(g + 48), d.decode_float(g + 52));
		one["box"] = AABB(mid - half, half * 2.0f);
		one["samples"] = samples;
		grids.push_back(one);
	}
	if (!any) {
		return out;
	}
	out["low"] = d.decode_float(0x1E8);
	out["high"] = d.decode_float(0x1EC);
	out["grids"] = grids;
	return out;
}

void D3Game::trim_memory() {
#ifdef __GLIBC__
	malloc_trim(0);
#endif
}

Dictionary D3Game::texture_ready(const String &name, bool mipmaps) {
	Dictionary out;
	PackedByteArray bytes = read(name);
	if (!error_.is_empty()) {
		return out;
	}
	d3::Texture tex;
	std::string message;
	std::vector<uint8_t> rgba;
	uint32_t w = 0, h = 0;
	if (!d3::parse_texture(bytes.ptr(), size_t(bytes.size()), folder_->build(), tex, message) ||
			!d3::decode_texture(tex, 0, 0, 0, rgba, w, h, message)) {
		error_ = from_latin1(message);
		return out;
	}
	bool alpha = false;
	for (size_t i = 3; i < rgba.size() && !alpha; i += 4) {
		alpha = rgba[i] != 255;
	}
	bool grey = true;
	for (uint32_t i = 0; i < 64 && grey; i++) {
		const uint8_t *c = &rgba[(size_t(i * 53 % h) * w + i * 37 % w) * 4];
		grey = std::max({ c[0], c[1], c[2] }) - std::min({ c[0], c[1], c[2] }) <= 20;  // 0.08 of 255
	}
	double sum = 0;
	size_t n = 0;
	uint32_t step = std::max<uint32_t>(1, w / 32);
	for (uint32_t y = 0; y < h; y += step) {
		for (uint32_t x = 0; x < w; x += step, n++) {
			const uint8_t *c = &rgba[(size_t(y) * w + x) * 4];
			int most = std::max({ c[0], c[1], c[2] }), least = std::min({ c[0], c[1], c[2] });
			sum += most ? double(most - least) / most : 0.0;
		}
	}
	int kind = d3::block_format(tex);
	std::vector<uint8_t> blocks;
	bool chain = mipmaps;
	bool stored = kind && !(kind == 1 && alpha) && d3::texture_blocks(tex, chain, blocks, message);
	const std::vector<uint8_t> &from = stored ? blocks : rgba;
	PackedByteArray data;
	data.resize(int64_t(from.size()));
	memcpy(data.ptrw(), from.data(), from.size());
	Image::Format format = !stored ? Image::FORMAT_RGBA8
			: kind == 1 ? Image::FORMAT_DXT1 : kind == 3 ? Image::FORMAT_DXT3 : Image::FORMAT_DXT5;
	Ref<Image> image = Image::create_from_data(int32_t(w), int32_t(h), stored && chain, format, data);
	if (image.is_null() || image->is_empty()) {
		error_ = "the image was not taken";
		return out;
	}
	if (!stored && mipmaps) {
		image->generate_mipmaps();
	}
	out["image"] = image;
	out["alpha"] = alpha;
	out["grey"] = grey;
	out["coloured"] = n ? sum / double(n) : 0.0;
	return out;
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
	out["lightmap_v_scale"] = tex.lightmap_v_scale;
	Array frames;  // each frame's rectangle in 0..1 texture space: Rect2(u0, v0, u1 - u0, v1 - v0)
	for (const auto &f : tex.frames) {
		frames.push_back(Rect2(f.u0, f.v0, f.u1 - f.u0, f.v1 - f.v0));
	}
	out["frames"] = frames;
	PackedInt64Array hashes;  // each frame's name hash, as stored (a power's icon tags name one)
	for (const auto &f : tex.frames) {
		hashes.push_back(int64_t(int32_t(f.hash)));
	}
	out["frame_hashes"] = hashes;
	return out;
}

bool D3Game::read_appearance(const String &name, d3::Appearance &app) {
	PackedByteArray bytes = read(name);
	if (!error_.is_empty()) {
		return false;
	}
	std::string message;
	if (!d3::parse_appearance(bytes.ptr(), size_t(bytes.size()), folder_->build(), app, &message)) {
		error_ = from_latin1(message);
		return false;
	}
	for (d3::Material &m : app.materials) {
		for (d3::MaterialLook &look : m.per_look) {
			if (look.material_handle == -1) {
				continue;
			}
			auto found = masters_.find(look.material_handle);
			if (found == masters_.end()) {
				std::unique_ptr<d3::MaterialLook> master;
				std::vector<uint8_t> data;
				d3::MaterialLook read_look;
				std::string path = path_of(d3::MATERIAL_GROUP, "Material", "mat", look.material_handle);
				if (!path.empty() && folder_->has(path) && read_bytes(path, data)
						&& d3::parse_master_material(data.data(), data.size(), folder_->build(), read_look)) {
					master = std::make_unique<d3::MaterialLook>(std::move(read_look));
				}
				found = masters_.emplace(look.material_handle, std::move(master)).first;
			}
			if (found->second) {
				d3::apply_master_material(*found->second, look);
			}
		}
	}
	return true;
}

PackedByteArray D3Game::appearance_glb(const String &name, bool low_poly) {
	PackedByteArray out;
	d3::Appearance app;
	if (!read_appearance(name, app)) {
		return out;
	}
	std::vector<uint8_t> glb = d3::appearance_glb(app, low_poly);
	out.resize(int64_t(glb.size()));
	memcpy(out.ptrw(), glb.data(), glb.size());
	return out;
}

// A cloth part for D3Cloth.setup: each point's place, normal, bones and weights (a stapled one's own, the others'
// of the fat vertex drawn there), the stapled ones, the faces, constraints and the drawn vertices' points.
static Dictionary cloth_data(const d3::SubObject &s, size_t bone_count) {
	const d3::ClothRecord &c = s.cloth;
	const size_t n = c.inv_mass.size();
	PackedVector3Array points, normals;
	PackedInt32Array bones, pinned, faces, map;
	PackedFloat32Array weights;
	bones.resize(int64_t(n) * 3);
	bones.fill(0);
	weights.resize(int64_t(n) * 3);
	weights.fill(0.0f);
	for (size_t i = 0; i < n; i++) {
		points.push_back(Vector3(c.points[i * 3], c.points[i * 3 + 1], c.points[i * 3 + 2]));
		const size_t fat = c.fat_vertex[i] < 0 ? SIZE_MAX : size_t(c.fat_vertex[i]);
		normals.push_back(fat < s.fat.normals.size() / 3
				? Vector3(s.fat.normals[fat * 3], s.fat.normals[fat * 3 + 1], s.fat.normals[fat * 3 + 2]) : Vector3());
		for (size_t k = 0; k < 3 && fat < s.influences.size() / 6; k++) {
			if (s.influences[fat * 6 + 2 * k] < bone_count) {
				bones.set(int64_t(i * 3 + k), s.influences[fat * 6 + 2 * k]);
				weights.set(int64_t(i * 3 + k), s.influences[fat * 6 + 2 * k + 1] / 255.0f);
			}
		}
	}
	for (const d3::ClothRecord::Staple &t : c.staples) {
		if (t.vertex < 0 || size_t(t.vertex) >= n) {
			continue;
		}
		pinned.push_back(t.vertex);
		for (int k = 0; k < 3; k++) {
			const bool good = t.bones[k] >= 0 && size_t(t.bones[k]) < bone_count;
			bones.set(int64_t(t.vertex) * 3 + k, good ? t.bones[k] : 0);
			weights.set(int64_t(t.vertex) * 3 + k, good ? t.weights[k] : 0.0f);
		}
	}
	for (int32_t f : c.faces) {
		faces.push_back(f);
	}
	for (uint16_t v : c.map) {
		map.push_back(v);
	}
	Dictionary out;
	out["vertices"] = points;
	out["normals"] = normals;
	out["bones"] = bones;
	out["weights"] = weights;
	out["pinned"] = pinned;
	out["faces"] = faces;
	out["map"] = map;
	for (int which = 0; which < 2; which++) {
		PackedInt32Array links;
		PackedFloat32Array rest, flat;
		for (const d3::ClothRecord::Constraint &l : which == 0 ? c.distance : c.bending) {
			links.push_back(l.a);
			links.push_back(l.b);
			rest.push_back(l.rest_squared);
			flat.push_back(l.horizontal);
		}
		out[which == 0 ? "links" : "bends"] = links;
		out[which == 0 ? "rest" : "bend_rest"] = rest;
		if (which == 0) {
			out["horizontal"] = flat;
		}
	}
	return out;
}

Dictionary D3Game::appearance_info(const String &name) {
	Dictionary out;
	d3::Appearance app;
	if (!read_appearance(name, app)) {
		return out;
	}
	Array bones;
	for (const d3::Bone &b : app.bones) {
		Dictionary d;
		d["hash"] = int64_t(b.name_hash);
		d["parent"] = b.parent;
		if (!b.constraints.empty()) {  // its joints' own names (an ambient sound may go by one's turning)
			Array joints;
			for (const d3::Constraint &c : b.constraints) {
				joints.push_back(int64_t(c.name_hash));
			}
			d["joints"] = joints;
		}
		d["particle"] = from_latin1(b.particle == 0 ? std::string() : path_of(27, "Particle", "prt", b.particle));
		bones.push_back(d);
	}
	Array hardpoints;  // as d3sno hardpoints_json, without the name (the caller hashes the names it knows)
	for (size_t i = 0; i < app.hardpoints.size(); i++) {
		const d3::Hardpoint &h = app.hardpoints[i];
		Dictionary d;
		d["index"] = int64_t(i);
		d["hash"] = int64_t(h.hash);
		d["flag"] = int64_t(h.flag);
		d["bone"] = h.bone;
		d["rotation"] = Quaternion(h.rotation[0], h.rotation[1], h.rotation[2], h.rotation[3]);
		d["position"] = Vector3(h.position[0], h.position[1], h.position[2]);
		hardpoints.push_back(d);
	}
	out["bones"] = bones;
	out["hardpoints"] = hardpoints;
	out["sub_objects"] = int64_t(app.sub_objects.size());
	// per sub-object: its node name in appearance_glb, its material, and the diffuse texture of each
	// look by archive name (through the CoreTOC index; "" when there is none or no name for it)
	Array looks;
	for (uint32_t h : app.looks) {
		looks.push_back(int64_t(h));
	}
	out["looks"] = looks;
	std::vector<std::string> names = d3::sub_object_names(app);
	Array parts;
	for (size_t i = 0; i < app.sub_objects.size(); i++) {
		const d3::SubObject &s = app.sub_objects[i];
		Dictionary d;
		d["node"] = from_latin1(names[i]);
		d["geo_set"] = s.geo_set;
		d["index"] = s.index;
		d["material"] = int64_t(s.material_hash);
		d["fade_group"] = s.fade_group;
		d["fade_alpha"] = s.fade_alpha;
		d["fade_child"] = bool(s.flags >> 7 & 1);  // never in the way itself, only with its group
		d["fade_coarse"] = bool(s.flags >> 17 & 1);  // tested by its bounds
		d["surface"] = from_latin1(s.surface == -1 ? std::string() : path_of(d3::SURFACE_GROUP, "Surface", "srf", s.surface));
		Dictionary part;  // as the export's extras.d3sno_part (d3sno parts_looks.part_json)
		if (s.has_name_info) {
			uint32_t v = s.name_info;
			part["name_info"] = int64_t(v);
			part["hair"] = bool(v & 1);
			part["is_slot"] = bool(v >> 1 & 1);
			part["is_component"] = bool(v >> 2 & 1);
			part["missed_hydra_combine"] = bool(v >> 3 & 1);
			part["hair_style"] = int64_t(v >> 8 & 0xFF);
			part["slot"] = int64_t(v >> 16 & 0xFF);
			part["component"] = int64_t(v >> 24 & 0xFF);
		} else {
			part["name"] = from_latin1(s.name);
		}
		part["material_hash"] = int64_t(s.material_hash);
		part["sub_hash"] = int64_t(s.sub_hash);
		d["part"] = part;
		PackedStringArray diffuse;
		PackedInt32Array drawn;
		Array slots;  // per look: {slot type: texture name} of every texture slot that names one
		Array moving;  // per look: {slot type: {"scale": Vector2, "speed": Vector2}} of the slots that scroll
		Array tilings;  // per look: {slot type: Vector2} of the slots whose UV is scaled (their animation's scale)
		PackedStringArray shaders;  // per look: the shader map's name
		PackedStringArray cloths;   // per look: the cloth settings it moves by
		PackedFloat32Array edge_powers;  // per look: its material's EdgeAlpha Falloff Power (1: none given)
		PackedVector4Array fx;  // per look: its FX function, its two values and its time (function 0: none)
		PackedInt32Array fx_flags;  // per look: 1 No Receive FX
		Array lit;  // per look: {"specular", "emissive", "power"}
		PackedFloat32Array flash_powers;  // per look: its Hit Flash Power (0.5: none given)
		const d3::Material *m = app.material(s.material_hash);
		size_t look_count = m ? m->per_look.size() : 0;
		auto texture_name = [&](int32_t handle) {
			std::string tex;
			if (handle != -1 && folder_->sno_name(44, uint32_t(handle), tex)) {
				return "Textures\\" + tex + ".tex";
			}
			return std::string();
		};
		for (size_t k = 0; k < look_count; k++) {
			diffuse.push_back(from_latin1(texture_name(m->per_look[k].texture(1))));
			drawn.push_back(int32_t(m->per_look[k].flags & 1));
			Dictionary by_type, scrolls, tiling;
			for (const d3::TextureSlot &t : m->per_look[k].textures) {
				std::string tex = texture_name(t.handle);
				if (!tex.empty() && !by_type.has(int64_t(t.type))) {
					by_type[int64_t(t.type)] = from_latin1(tex);
					const d3::TextureAnimation &a = t.animation;
					if (a.kind != d3::TextureAnimation::NONE && (a.scale[0] != 1.0f || a.scale[1] != 1.0f)) {
						tiling[int64_t(t.type)] = Vector2(a.scale[0], a.scale[1]);  // a slot's UV times this
					}
					// per tick (60 a second); the full form's U and V speeds are its translation's
					// second values (initial, speed, delta each)
					Vector2 speed = a.kind == d3::TextureAnimation::SCROLL ? Vector2(a.speed[0], a.speed[1])
							: a.kind == d3::TextureAnimation::FULL ? Vector2(a.translation[1], a.translation[4]) : Vector2();
					if (speed != Vector2() || a.turn != 0.0f) {
						Dictionary one;
						one["kind"] = a.kind == d3::TextureAnimation::SCROLL ? "scroll" : "full";
						one["scale"] = Vector2(a.scale[0], a.scale[1]);
						one["speed"] = speed;
						if (a.turn != 0.0f) {
							one["turn"] = a.turn;  // radians per tick
						}
						scrolls[int64_t(t.type)] = one;
					}
				}
			}
			slots.push_back(by_type);
			moving.push_back(scrolls);
			tilings.push_back(tiling);
			edge_powers.push_back(m->per_look[k].edge_power);
			flash_powers.push_back(m->per_look[k].flash_power);
			const float *f = m->per_look[k].fx;
			fx.push_back(Vector4(f[0], f[1], f[2], f[3]));
			fx_flags.push_back(int32_t(m->per_look[k].fx_flags));
			const d3::MaterialLook &l = m->per_look[k];
			Dictionary colours;
			colours["ambient"] = Color(l.ambient[0], l.ambient[1], l.ambient[2], l.ambient[3]);
			colours["diffuse"] = Color(l.diffuse[0], l.diffuse[1], l.diffuse[2], l.diffuse[3]);
			colours["normal_scale"] = l.normal_scale;
			colours["specular"] = Color(l.specular[0], l.specular[1], l.specular[2], l.specular[3]);
			colours["emissive"] = Color(l.emissive[0], l.emissive[1], l.emissive[2], l.emissive[3]);
			colours["power"] = l.power;
			lit.push_back(colours);
			cloths.push_back(from_latin1(m->per_look[k].cloth > 0 ? path_of(11, "Cloth", "clt", m->per_look[k].cloth) : std::string()));
			std::string shm;
			int32_t sm = m->per_look[k].shader_map;
			shaders.push_back(sm != -1 && folder_->sno_name(36, uint32_t(sm), shm) ? from_latin1(shm) : String());
		}
		d["diffuse"] = diffuse;
		d["drawn"] = drawn;
		d["slots"] = slots;
		d["scrolling"] = moving;
		d["tiling"] = tilings;
		d["shader"] = shaders;
		if (!s.cloth.points.empty()) {
			d["cloth"] = cloth_data(s, app.bones.size());
			d["cloths"] = cloths;
		}
		d["edge_power"] = edge_powers;
		d["flash_power"] = flash_powers;
		d["fx"] = fx;
		d["fx_flags"] = fx_flags;
		d["lit"] = lit;
		d["flags"] = int64_t(s.flags);  // bit 3 not walkable, 5 casts shadow, 6 receives shadow, 7 fade child
		parts.push_back(d);
	}
	out["parts"] = parts;
	return out;
}

// Attribute specifiers as the affixes give them: [{attribute, param, code}].
static Array attributes_array(const std::vector<d3::AffixAttribute> &attrs) {
	Array out;
	for (const d3::AffixAttribute &at : attrs) {
		Dictionary x;
		x["attribute"] = at.attribute;
		x["param"] = at.param;
		PackedByteArray code;
		code.resize(int64_t(at.code.size()));
		if (!at.code.empty()) {
			memcpy(code.ptrw(), at.code.data(), at.code.size());
		}
		x["code"] = code;
		out.push_back(x);
	}
	return out;
}

static Array pairs_array(const std::vector<std::pair<int32_t, int32_t>> &pairs) {
	Array out;
	for (const auto &p : pairs) {
		out.push_back(Array::make(p.first, p.second));
	}
	return out;
}

// A recipe (.rcp, group 49; d3sno RecipeDefinition, record at file 0x10): the item it makes
// (tSpecificItem.gbidItem, +0xC), its fixed affixes (count +0x10, gbids from +0x14, six), random
// affixes added (+0x2C, and its delta +0x30) and legendary affixes at least (+0x34).
Dictionary D3Game::recipe_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> bytes;
	if (!read_bytes(to_latin1(name), bytes) || bytes.size() < 0x10 + 0x38) {
		return out;
	}
	auto at = [&](size_t o) {
		int32_t x;
		memcpy(&x, bytes.data() + 0x10 + o, 4);
		return x;
	};
	out["item"] = at(0xC);
	PackedInt32Array affixes;
	for (int i = 0; i < 6 && i < at(0x10); i++) {
		affixes.push_back(at(0x14 + 4 * i));
	}
	out["affixes"] = affixes;
	out["random_affixes"] = at(0x2C);
	out["random_affixes_delta"] = at(0x30);
	out["legendary_affixes"] = at(0x34);
	return out;
}

Dictionary D3Game::balance_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> bytes;
	if (!read_bytes(to_latin1(name), bytes)) {
		return out;
	}
	d3::BalanceFile file;
	std::string message;
	if (!d3::parse_balance(bytes.data(), bytes.size(), folder_->build(), file, message)) {
		error_ = from_latin1(message);
		return out;
	}
	out["type"] = file.type;
	if (file.type == d3::BALANCE_ITEM_TYPES) {
		Array types;
		for (const d3::ItemType &t : file.item_types) {
			Dictionary d;
			d["name"] = from_latin1(t.name);
			d["gbid"] = t.gbid;
			d["parent"] = t.parent;
			d["flags"] = int64_t(t.flags);
			Array slots;
			for (int32_t slot : t.body_slots) {
				slots.push_back(slot);
			}
			d["body_slots"] = slots;
			d["labels"] = PackedInt32Array({ t.labels[0], t.labels[1], t.labels[2], t.labels[3], t.labels[4] });
			d["max_sockets"] = t.max_sockets;
			d["enchant_level"] = t.enchant_level;
			d["inherent_affixes"] = PackedInt32Array({ t.inherent_affixes[0], t.inherent_affixes[1], t.inherent_affixes[2] });
			d["inherent_family"] = t.inherent_family;
			types.push_back(d);
		}
		out["item_types"] = types;
	} else if (file.type == d3::BALANCE_ITEMS) {
		Array items;
		for (const d3::Item &it : file.items) {
			Dictionary d;
			d["name"] = from_latin1(it.name);
			d["gbid"] = it.gbid;
			d["actor"] = from_latin1(path_of(1, "Actor", "acr", it.actor));
			d["type"] = it.type;
			d["flags"] = int64_t(it.flags);
			d["level"] = it.level;
			d["required_level"] = it.required_level;
			d["labels"] = PackedInt32Array({ it.labels[0], it.labels[1], it.labels[2], it.labels[3], it.labels[4] });
			d["damage_min"] = it.damage_min;
			d["damage_delta"] = it.damage_delta;
			d["attacks_per_second"] = it.attacks_per_second;
			d["armor"] = it.armor;
			d["damage_min_variance"] = it.damage_min_variance;
			d["damage_delta_variance"] = it.damage_delta_variance;
			d["armor_delta"] = it.armor_delta;
			d["base_item"] = it.base_item;
			d["bonus_affixes"] = it.bonus_affixes;
			d["max_stack"] = it.max_stack;
			d["cost"] = it.cost;
			d["sell_override"] = it.sell_override;
			d["cost_alt"] = it.cost_alt;  // the special currency's price (Blood Shards)
			d["random_item_treasure"] = it.random_item_treasure == -1 || it.random_item_treasure == 0 ? String()
					: from_latin1(path_of(d3::TREASURE_GROUP, "TreasureClass", "trs", it.random_item_treasure));
			d["max_sockets"] = it.max_sockets;
			d["enchant_cost"] = it.enchant_cost;
			d["enchant_cost_x1"] = it.enchant_cost_x1;
			d["rare_prefix"] = it.rare_prefix;
			d["rare_suffix"] = it.rare_suffix;
			d["transmog_cost"] = it.transmog_cost;
			Array salvage;
			for (int32_t tc : it.salvage) {
				salvage.push_back(tc == -1 ? String() : from_latin1(path_of(d3::TREASURE_GROUP, "TreasureClass", "trs", tc)));
			}
			d["salvage"] = salvage;  // treasure classes: normal, magic, rare ("" none)
			d["identify_cost"] = it.identify_cost;
			d["crafter_level"] = it.crafter_level;
			d["durability"] = it.durability;
			d["durability_variance"] = it.durability_variance;
			d["transmog_level"] = it.transmog_level;
			d["set"] = it.set;
			PackedInt32Array granted, looks;
			for (int32_t r : it.recipes_granted) {
				granted.push_back(r);
			}
			for (int32_t t : it.transmogs_granted) {
				looks.push_back(t);
			}
			d["recipes_granted"] = granted;    // recipe gbids a plan teaches
			if (it.skill0 > 0) {
				d["skill0"] = from_latin1(path_of(29, "Power", "pow", it.skill0));
			}
			if (it.start_effect > 0 || it.main_effect > 0) {
				d["start_effect"] = it.start_effect;  // effect group handles
				d["main_effect"] = it.main_effect;
			}
			if (it.portrait[0] || it.portrait[1] || it.portrait[2] || it.portrait[3]) {
				d["portrait"] = Array::make(it.portrait[0], it.portrait[1], it.portrait[2], it.portrait[3]);
			}
			d["transmogs_granted"] = looks;   // item gbids whose look it unlocks
			d["enchant_ingredients"] = pairs_array(it.enchant_ingredients);
			d["enchant_ingredients_x1"] = pairs_array(it.enchant_ingredients_x1);
			d["bonus_major"] = it.bonus_major;
			d["bonus_minor"] = it.bonus_minor;
			d["affix_level"] = it.affix_level;
			d["legendary_weight"] = it.legendary_weight;
			d["legendary_families"] = PackedInt32Array({ it.legendary_families[0], it.legendary_families[1],
					it.legendary_families[2], it.legendary_families[3], it.legendary_families[4], it.legendary_families[5] });
			d["legendary_levels"] = PackedInt32Array({ it.legendary_levels[0], it.legendary_levels[1],
					it.legendary_levels[2], it.legendary_levels[3], it.legendary_levels[4], it.legendary_levels[5] });
			Array attrs;
			for (const d3::AffixAttribute &at : it.attributes) {
				Dictionary x;
				x["attribute"] = at.attribute;
				x["param"] = at.param;
				PackedByteArray code;
				code.resize(int64_t(at.code.size()));
				if (!at.code.empty()) {
					memcpy(code.ptrw(), at.code.data(), at.code.size());
				}
				x["code"] = code;
				attrs.push_back(x);
			}
			d["attributes"] = attrs;
			auto jewel = [](const d3::AffixAttribute &at) {
				Dictionary x;
				x["attribute"] = at.attribute;
				x["param"] = at.param;
				PackedByteArray code;
				code.resize(int64_t(at.code.size()));
				if (!at.code.empty()) {
					memcpy(code.ptrw(), at.code.data(), at.code.size());
				}
				x["code"] = code;
				return x;
			};
			d["jewel_upgrade"] = jewel(it.jewel_upgrade);
			d["jewel_secondary"] = jewel(it.jewel_secondary);
			d["jewel_secondary_rank"] = it.jewel_secondary_rank;
			d["jewel_max_rank"] = it.jewel_max_rank;
			items.push_back(d);
		}
		out["items"] = items;
	} else if (file.type == d3::BALANCE_MONSTER_LEVELS) {
		PackedFloat32Array health;
		for (float h : file.monster_health) {
			health.push_back(h);
		}
		out["monster_health"] = health;
		PackedFloat32Array xp;
		for (float x : file.monster_xp) {
			xp.push_back(x);
		}
		out["monster_xp"] = xp;
		PackedFloat32Array dmg, delta;
		for (size_t i = 0; i < file.monster_damage.size(); ++i) {
			dmg.push_back(file.monster_damage[i]);
			delta.push_back(i < file.monster_damage_delta.size() ? file.monster_damage_delta[i] : 0.0f);
		}
		out["monster_damage"] = dmg;
		out["monster_damage_delta"] = delta;
		PackedFloat32Array ch, cd;
		for (float x : file.monster_console_health) {
			ch.push_back(x);
		}
		for (float x : file.monster_console_damage) {
			cd.push_back(x);
		}
		out["monster_console_health"] = ch;
		out["monster_console_damage"] = cd;
		Array rows;
		for (const std::vector<float> &r : file.monster_rows) {
			PackedFloat32Array columns;
			for (float x : r) {
				columns.push_back(x);
			}
			rows.push_back(columns);
		}
		out["monster_rows"] = rows;
	} else if (file.type == d3::BALANCE_EXPERIENCE) {
		// per level from 1: {delta_xp, life_per_vitality, stats: per hero class (demon hunter,
		// barbarian, wizard, witch doctor, monk, crusader, necromancer) [str, dex, int, vit]}
		Array rows;
		for (const d3::ExperienceLevel &e : file.experience) {
			Dictionary d;
			d["delta_xp"] = e.delta_xp;
			d["life_per_vitality"] = e.life_per_vitality;
			d["quest_xp"] = PackedInt32Array({ e.quest_xp[0], e.quest_xp[1], e.quest_xp[2], e.quest_xp[3],
					e.quest_xp[4], e.quest_xp[5], e.quest_xp[6] });
			d["quest_gold"] = PackedInt32Array({ e.quest_gold[0], e.quest_gold[1], e.quest_gold[2],
					e.quest_gold[3], e.quest_gold[4], e.quest_gold[5] });
			Array stats;
			for (int c = 0; c < d3::HERO_CLASSES; c++) {
				stats.push_back(PackedInt32Array({ e.stats[c][0], e.stats[c][1], e.stats[c][2], e.stats[c][3] }));
			}
			d["stats"] = stats;
			auto five = [](const int32_t *a) { return PackedInt32Array({ a[0], a[1], a[2], a[3], a[4] }); };
			d["challenge_xp"] = five(e.challenge_xp);
			d["challenge_gold"] = five(e.challenge_gold);
			d["bounty_xp"] = five(e.bounty_xp);  // kill unique, kill boss, event, clear dungeon, camps
			d["bounty_gold"] = five(e.bounty_gold);
			Array hireling_stats;  // per follower class (none, templar, scoundrel, enchantress) [str, dex, int, vit]
			PackedFloat32Array absorb;
			for (int c = 0; c < 4; c++) {
				hireling_stats.push_back(PackedInt32Array({ e.hireling_stats[c][0], e.hireling_stats[c][1],
						e.hireling_stats[c][2], e.hireling_stats[c][3] }));
				absorb.push_back(e.hireling_absorb[c]);
			}
			d["hireling_stats"] = hireling_stats;
			d["lore_xp"] = PackedInt32Array({ e.lore_xp[0], e.lore_xp[1], e.lore_xp[2] });
			d["hireling_absorb"] = absorb;
			rows.push_back(d);
		}
		out["experience"] = rows;
	} else if (file.type == d3::BALANCE_HIRELINGS) {
		Array rows;
		for (const d3::Hireling &h : file.hirelings) {
			Dictionary d;
			d["name"] = from_latin1(h.name);
			d["actor"] = from_latin1(path_of(1, "Actor", "acr", h.actor));
			d["proxy"] = from_latin1(path_of(1, "Actor", "acr", h.proxy));
			d["summoned"] = from_latin1(path_of(1, "Actor", "acr", h.summoned));
			d["inventory"] = from_latin1(path_of(1, "Actor", "acr", h.inventory));
			d["primary_attribute"] = h.primary_attribute;
			d["stats"] = PackedFloat32Array({ h.stats[0], h.stats[1], h.stats[2], h.stats[3] });
			d["crit_damage_cap"] = h.crit_damage_cap;
			d["crit_base"] = h.crit_base;
			d["crit_cap"] = h.crit_cap;
			d["looks"] = PackedFloat32Array({ h.looks[0], h.looks[1], h.looks[2] });
			rows.push_back(d);
		}
		out["hirelings"] = rows;
	} else if (file.type == d3::BALANCE_HEROES) {
		Array rows;
		for (const d3::Hero &h : file.heroes) {
			Dictionary d;
			d["name"] = from_latin1(h.name);
			d["male"] = from_latin1(path_of(1, "Actor", "acr", h.male));
			d["female"] = from_latin1(path_of(1, "Actor", "acr", h.female));
			d["primary_attribute"] = h.primary_attribute;
			d["stats"] = PackedFloat32Array({ h.stats[0], h.stats[1], h.stats[2], h.stats[3] });
			d["life"] = h.life;
			d["life_per_level"] = h.life_per_level;
			d["resource"] = h.resource;
			d["crit_damage_cap"] = h.crit_damage_cap;
			d["crit_percent_base"] = h.crit_percent_base;
			d["crit_percent_cap"] = h.crit_percent_cap;
			PackedFloat32Array columns;
			for (float x : h.columns) {
				columns.push_back(x);
			}
			d["columns"] = columns;  // field k at +0x18 + 4k
			rows.push_back(d);
		}
		out["heroes"] = rows;
	} else if (file.type == d3::BALANCE_AFFIXES) {
		Array rows;
		for (const d3::Affix &a : file.affixes) {
			Dictionary d;
			d["name"] = from_latin1(a.name);
			d["gbid"] = d3::gbid(a.name);
			d["frequency"] = a.frequency;
			d["level_min"] = a.level_min;
			d["level_max"] = a.level_max;
			d["required_level"] = a.required_level;
			d["cost"] = a.cost;
			d["family"] = a.family;
			d["quality"] = a.quality;
			d["affix_type"] = a.affix_type;
			d["group"] = a.group;
			PackedInt32Array weights;
			for (int32_t w : a.class_frequency) {
				weights.push_back(w);
			}
			d["class_frequency"] = weights;
			d["effect_type"] = a.effect_type;
			d["effect_level"] = a.effect_level;
			d["uprank"] = a.uprank;
			d["rare_prefix"] = a.rare_prefix;
			d["rare_suffix"] = a.rare_suffix;
			d["family2"] = a.family2;
			d["player_class"] = a.player_class;
			PackedInt32Array types;
			for (int32_t t : a.allowed_types) {
				types.push_back(t);
			}
			d["allowed_types"] = types;
			PackedInt32Array more;
			for (int32_t t : a.legendary_types) {
				more.push_back(t);
			}
			d["legendary_types"] = more;
			d["converts_to"] = a.converts_to;
			d["exclusion"] = a.exclusion;
			d["excluded"] = PackedInt32Array({ a.excluded[0], a.excluded[1], a.excluded[2], a.excluded[3], a.excluded[4], a.excluded[5] });
			Array attrs;
			for (const d3::AffixAttribute &at : a.attributes) {
				Dictionary x;
				x["attribute"] = at.attribute;
				x["param"] = at.param;
				PackedByteArray code;
				code.resize(int64_t(at.code.size()));
				if (!at.code.empty()) {
					memcpy(code.ptrw(), at.code.data(), at.code.size());
				}
				x["code"] = code;
				attrs.push_back(x);
			}
			d["attributes"] = attrs;
			rows.push_back(d);
		}
		out["affixes"] = rows;
	} else if (file.type == d3::BALANCE_SOCKETED) {
		Array rows;
		for (const d3::SocketedEffect &e : file.socketed) {
			Dictionary d;
			d["name"] = from_latin1(e.name);
			d["item"] = e.item;
			d["item_type"] = e.item_type;
			Array attrs;
			for (const d3::AffixAttribute &at : e.attributes) {
				Dictionary x;
				x["attribute"] = at.attribute;
				x["param"] = at.param;
				PackedByteArray code;
				code.resize(int64_t(at.code.size()));
				if (!at.code.empty()) {
					memcpy(code.ptrw(), at.code.data(), at.code.size());
				}
				x["code"] = code;
				attrs.push_back(x);
			}
			d["attributes"] = attrs;
			rows.push_back(d);
		}
		out["socketed"] = rows;
	} else if (file.type == d3::BALANCE_RECIPES) {
		Array rows;
		for (const d3::RecipeEntry &r : file.recipes) {
			Dictionary d;
			d["name"] = from_latin1(r.name);
			d["gbid"] = r.gbid;
			d["recipe"] = r.recipe == -1 ? String() : from_latin1(path_of(49, "Recipe", "rcp", r.recipe));
			d["crafter"] = r.crafter;  // 0 blacksmith, 1 jeweler, 2 mystic (gCrafterTypes)
			d["flags"] = r.flags;
			d["level"] = r.level;
			d["cost"] = r.cost;
			d["ingredients"] = pairs_array(r.ingredients);  // [[item gbid, quantity]]
			rows.push_back(d);
		}
		out["recipes"] = rows;
	} else if (file.type == d3::BALANCE_SALVAGE) {
		Array rows;
		for (const d3::SalvageLevel &s : file.salvage) {
			Array tcs;
			for (int32_t tc : s.treasure) {
				tcs.push_back(tc == -1 || tc == 0 ? String() : from_latin1(path_of(d3::TREASURE_GROUP, "TreasureClass", "trs", tc)));
			}
			rows.push_back(tcs);  // normal, magic, rare, legendary
		}
		out["salvage"] = rows;
	} else if (file.type == d3::BALANCE_ENCHANT_SCALARS) {
		Array rows;
		for (const auto &s : file.enchant_scalars) {
			rows.push_back(Array::make(s.first, s.second));
		}
		out["enchant_scalars"] = rows;  // [[use count, cost multiplier]]
	} else if (file.type == d3::BALANCE_LABELS) {
		Array rows;
		for (const d3::Label &l : file.labels) {
			Dictionary d;
			d["name"] = from_latin1(l.name);
			d["gbid"] = d3::gbid(l.name);
			d["index"] = l.index;
			rows.push_back(d);
		}
		out["labels"] = rows;
	} else if (file.type == d3::BALANCE_LOOT) {
		// per row: {level, weight, min, delta: [no gold, small gold, large gold]}
		Array rows;
		for (const d3::LootLevel &l : file.loot) {
			Dictionary d;
			d["level"] = l.level;
			d["weight"] = PackedInt32Array({ l.weight[0], l.weight[1], l.weight[2] });
			d["min"] = PackedInt32Array({ l.min[0], l.min[1], l.min[2] });
			d["delta"] = PackedInt32Array({ l.delta[0], l.delta[1], l.delta[2] });
			PackedFloat32Array quality;
			for (float q : l.quality) {
				quality.push_back(q);
			}
			d["quality"] = quality;  // inferior, normal, superior, magic 1-3, rare 4-6, legendary, special
			rows.push_back(d);
		}
		out["loot"] = rows;
	} else if (file.type == d3::BALANCE_ITEM_LEVEL_MODIFIERS) {
		Array rows;  // {level_difference: loot level - item level, scalar: per item quality}
		for (const d3::ItemLevelModifier &m : file.level_modifiers) {
			Dictionary d;
			d["level_difference"] = m.level_difference;
			PackedFloat32Array scalar;
			for (float f : m.scalar) {
				scalar.push_back(f);
			}
			d["scalar"] = scalar;
			rows.push_back(d);
		}
		out["level_modifiers"] = rows;
	} else if (file.type == d3::BALANCE_QUALITY_CLASSES) {
		Array rows;  // {name, gbid, scalar, add: per item quality}
		for (const d3::QualityClass &q : file.quality_classes) {
			Dictionary d;
			d["name"] = from_latin1(q.name);
			d["gbid"] = d3::gbid(q.name);
			PackedFloat32Array scalar, add;
			for (int i = 0; i < d3::ITEM_QUALITIES; i++) {
				scalar.push_back(q.scalar[i]);
				add.push_back(q.add[i]);
			}
			d["scalar"] = scalar;
			d["add"] = add;
			rows.push_back(d);
		}
		out["quality_classes"] = rows;
	} else if (file.type == d3::BALANCE_HANDICAPS) {
		Array rows;
		for (const d3::Handicap &h : file.handicaps) {
			Dictionary d;
			d["health"] = h.health;
			d["damage"] = h.damage;
			d["magic_find"] = h.magic_find;
			d["gold_find"] = h.gold_find;
			d["xp_bonus"] = h.xp_bonus;
			rows.push_back(d);
		}
		out["handicaps"] = rows;
	} else if (file.type == d3::BALANCE_SET_BONUSES) {
		Array rows;
		for (const d3::SetBonus &b : file.set_bonuses) {
			Dictionary d;
			d["name"] = from_latin1(b.name);
			d["set"] = b.set;
			d["required"] = b.required;
			d["attributes"] = attributes_array(b.attributes);
			rows.push_back(d);
		}
		out["set_bonuses"] = rows;
	} else if (file.type == d3::BALANCE_PARAGON) {
		Array rows;
		for (const d3::ParagonBonus &b : file.paragon) {
			Dictionary d;
			d["name"] = from_latin1(b.name);
			d["icon"] = from_latin1(b.icon);
			d["points_max"] = b.points_max;
			d["category"] = b.category;
			d["index"] = b.index;
			d["player_class"] = b.player_class;
			d["attributes"] = attributes_array(b.attributes);
			rows.push_back(d);
		}
		out["paragon"] = rows;
	} else if (file.type == d3::BALANCE_EXPERIENCE_ALT) {
		PackedInt64Array xp;
		for (int64_t x : file.experience_alt) {
			xp.push_back(x);
		}
		out["experience_alt"] = xp;
	} else if (file.type == d3::BALANCE_TRANSMUTE) {
		Array rows;
		for (const d3::TransmuteRecipe &r : file.transmute) {
			Dictionary d;
			d["name"] = from_latin1(r.name);
			d["action"] = r.action;
			d["page"] = r.page;
			d["hidden"] = r.hidden != 0;
			Array ing;
			for (const auto &i : r.ingredients) {
				ing.push_back(PackedInt32Array({ i[0], i[1], i[2] }));
			}
			d["ingredients"] = ing;  // [[kind, value, quantity]]
			rows.push_back(d);
		}
		out["transmute"] = rows;
	} else if (file.type == d3::BALANCE_RIFT_TIERS) {
		Array rows;
		for (const d3::RiftTier &t : file.rift_tiers) {
			Dictionary d;
			d["health"] = t.health;
			d["damage"] = t.damage;
			d["magic_find"] = t.magic_find;
			d["gold_find"] = t.gold_find;
			d["xp_bonus"] = t.xp_bonus;
			d["legendary_bonus"] = t.legendary_bonus;
			d["blood_shard_bonus"] = t.blood_shard_bonus;
			d["ancient_chance"] = t.ancient_chance;
			d["gem_upgrades"] = t.gem_upgrades;
			d["empower_cost"] = t.empower_cost;
			d["xp_reduction"] = t.xp_reduction;
			rows.push_back(d);
		}
		out["rift_tiers"] = rows;
	}
	return out;
}

// A record asked for many times in a fight (0.2 to 0.6 ms each reading): kept once read, one read-only
// Dictionary for every asker; all let go when there are too many (a tool going through every file).
static const size_t INFOS_KEPT = 1500;

static Dictionary keep_info(std::map<std::string, Dictionary> &kept, const std::string &key, const Dictionary &info) {
	if (!info.is_empty()) {
		if (kept.size() >= INFOS_KEPT) {
			kept.clear();
		}
		Dictionary held = info;
		held.make_read_only();
		kept[key] = held;
	}
	return info;
}

Dictionary D3Game::monster_info(const String &name) {
	const std::string key = to_latin1(name);
	auto it = monster_infos_.find(key);
	if (it != monster_infos_.end()) {
		error_ = "";
		return it->second;
	}
	return keep_info(monster_infos_, key, read_monster_info(name));
}

Dictionary D3Game::read_monster_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> bytes;
	if (!read_bytes(to_latin1(name), bytes)) {
		return out;
	}
	d3::Monster m;
	std::string message;
	if (!d3::parse_monster(bytes.data(), bytes.size(), folder_->build(), m, message)) {
		error_ = from_latin1(message);
		return out;
	}
	out["flags"] = int64_t(m.flags);
	out["actor"] = from_latin1(path_of(1, "Actor", "acr", m.actor));
	out["type"] = m.type;
	out["race"] = m.race;
	out["idle_radius"] = m.idle_radius;
	out["combat_radius"] = m.combat_radius;
	out["abandon_time"] = m.abandon_time;
	out["warn_radius"] = m.warn_radius;
	out["require_los"] = m.require_los;
	out["flee_chance"] = m.flee_chance;
	out["flee_cooldown"] = m.flee_cooldown;
	out["flee_cooldown_delta"] = m.flee_cooldown_delta;
	PackedFloat32Array mods;
	for (float f : m.modifiers) {
		mods.push_back(f);
	}
	out["modifiers"] = mods;
	out["gold"] = m.gold;
	// treasure classes: first kill, normal, rare, champion, champion minion ("" for none)
	Array treasure;
	for (int32_t t : m.treasure) {
		treasure.push_back(from_latin1(t == -1 ? std::string() : path_of(d3::TREASURE_GROUP, "TreasureClass", "trs", t)));
	}
	out["treasure"] = treasure;
	// a vendor's goods: its Inventory and Secondary Inventory treasure classes ("" for none)
	out["inventory"] = from_latin1(m.inventory == -1 || m.inventory == 0 ? std::string()
			: path_of(d3::TREASURE_GROUP, "TreasureClass", "trs", m.inventory));
	out["secondary_inventory"] = from_latin1(m.secondary_inventory == -1 || m.secondary_inventory == 0 ? std::string()
			: path_of(d3::TREASURE_GROUP, "TreasureClass", "trs", m.secondary_inventory));
	Array summons;  // the actors its summoning powers bring ("" slots left out)
	for (int32_t a : m.summon_actors) {
		if (a != -1) {
			summons.push_back(from_latin1(path_of(1, "Actor", "acr", a)));
		}
	}
	out["summons"] = summons;
	out["summon_per_cast"] = m.summon_per_cast;
	out["summon_life"] = m.summon_life;
	out["summon_max_alive"] = m.summon_max_alive;
	out["summon_max_total"] = m.summon_max_total;
	out["no_corpse"] = m.no_corpse;
	out["bar_with_owner"] = m.bar_with_owner != 0;
	out["attacker_cap_state"] = m.attacker_cap_state;
	out["lore"] = from_latin1(m.lore == -1 ? std::string() : path_of(d3::LORE_GROUP, "Lore", "lor", m.lore));
	PackedInt32Array styles;  // AI target style: normal, champion, rare (-1 when not read)
	for (int32_t s : m.target_styles) {
		styles.push_back(s);
	}
	out["target_styles"] = styles;
	if (m.tags_read) {  // what a necromancer's Revive raises from its corpse ("" none)
		out["revived"] = from_latin1(m.revived == -1 ? std::string() : path_of(1, "Actor", "acr", m.revived));
		// its whole tag map: tag -> a float (type 1), the compiled code of a formula (type 4, a
		// PackedByteArray, empty when none was compiled) or an integer (an SNO handle, a number)
		Dictionary tags;
		for (size_t i = 0; i < m.tags.size(); i++) {
			const d3::TagRecord &t = m.tags[i];
			if (t.type == 1) {
				tags[int64_t(t.tag)] = t.as_float();
			} else if (t.type == 4) {
				PackedByteArray code;
				code.resize(int64_t(m.tag_codes[i].size()));
				if (!m.tag_codes[i].empty()) {
					std::memcpy(code.ptrw(), m.tag_codes[i].data(), m.tag_codes[i].size());
				}
				tags[int64_t(t.tag)] = code;
			} else {
				tags[int64_t(t.tag)] = int64_t(t.value);
			}
		}
		out["tags"] = tags;
	}
	d3::MonsterAI ai;  // the brains and skills (Switch), left out when they cannot be read
	if (d3::parse_monster_ai(bytes.data(), bytes.size(), folder_->build(), ai, message)) {
		Array brains, skills;
		for (int32_t h : ai.behaviors) {
			brains.push_back(from_latin1(group_path(3, h)));
		}
		for (const d3::MonsterSkill &k : ai.skills) {
			Dictionary d;
			d["power"] = from_latin1(group_path(29, k.power));
			d["level_mod"] = k.level_mod;
			d["range_min"] = k.range_min;
			d["range_max"] = k.range_max;
			d["weight"] = k.weight;
			d["timer"] = k.timer;
			skills.push_back(d);
		}
		out["brains"] = brains;
		out["skills"] = skills;
		Array by_kind;  // the six AI behaviours by kind (normal, escort follow, escort lead, guard object,
		// stalled, stationary), "" where it has none (braki2 357)
		for (int32_t h : ai.behavior_kinds) {
			by_kind.push_back(h != -1 && h != 0 ? from_latin1(group_path(3, h)) : String());
		}
		out["behaviors"] = by_kind;
	}
	return out;
}

Dictionary D3Game::ai_behavior_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> bytes;
	std::vector<int32_t> states;
	std::string message;
	if (!read_bytes(to_latin1(name), bytes) || !d3::parse_ai_behavior(bytes.data(), bytes.size(), folder_->build(), states, message)) {
		error_ = from_latin1(message);
		return out;
	}
	PackedStringArray list;
	for (int32_t h : states) {  // "" for an empty slot
		list.push_back(from_latin1(h == -1 || h == 0 ? std::string() : group_path(4, h)));
	}
	out["states"] = list;
	return out;
}

Dictionary D3Game::ai_state_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> bytes;
	d3::AIState state;
	std::string message;
	if (!read_bytes(to_latin1(name), bytes) || !d3::parse_ai_state(bytes.data(), bytes.size(), folder_->build(), state, message)) {
		error_ = from_latin1(message);
		return out;
	}
	Array decisions;
	for (const std::vector<d3::AIEntry> &list : state.decisions) {
		Array entries;
		for (const d3::AIEntry &a : list) {
			Dictionary e;
			e["priority"] = a.priority;
			e["cool_up_min"] = a.cool_up_min;
			e["cool_up_delta"] = a.cool_up_delta;
			e["weight"] = a.weight;
			Array conditions;
			for (const d3::AICondition &c : a.conditions) {
				// an unused slot: all zero (a condition 0 on target 0 with parameters is kept)
				if (c.kind == 0 && c.target == 0 && (c.power == -1 || c.power == 0) && c.params[0] == 0 &&
						c.params[1] == 0 && c.params[2] == 0 && c.params[3] == 0) {
					continue;
				}
				Dictionary d;
				d["kind"] = c.kind;
				d["target"] = c.target;
				d["params"] = PackedFloat32Array({ c.params[0], c.params[1], c.params[2], c.params[3] });
				d["power"] = from_latin1(c.power == -1 || c.power == 0 ? std::string() : group_path(29, c.power));
				conditions.push_back(d);
			}
			e["conditions"] = conditions;
			e["power"] = from_latin1(a.power == -1 || a.power == 0 ? std::string() : group_path(29, a.power));
			e["movement_style"] = a.movement_style;
			e["power_target"] = a.power_target;
			e["cool_down_min"] = a.cool_down_min;
			e["cool_down_delta"] = a.cool_down_delta;
			e["cool_down_kind"] = a.cool_down_kind;
			e["state_switch"] = a.state_switch;
			entries.push_back(e);
		}
		decisions.push_back(entries);
	}
	out["decisions"] = decisions;
	return out;
}

Dictionary D3Game::condition_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> bytes;
	if (!read_bytes(to_latin1(name), bytes)) {
		return out;
	}
	d3::Condition c;
	std::string message;
	if (!d3::parse_condition(bytes.data(), bytes.size(), folder_->build(), c, message)) {
		error_ = from_latin1(message);
		return out;
	}
	out["male"] = c.male;
	out["female"] = c.female;
	Array classes;
	for (bool b : c.classes) {
		classes.push_back(b);
	}
	out["classes"] = classes;  // demon hunter, barbarian, wizard, witch doctor, monk, crusader, necromancer
	out["level_min"] = c.level_min;
	out["level_max"] = c.level_max;
	out["story"] = c.story;
	out["adventure"] = c.adventure;
	out["at_max_level"] = c.at_max_level;
	out["below_max_level"] = c.below_max_level;
	Array ranks;
	for (bool b : c.ranks) {
		ranks.push_back(b);
	}
	out["ranks"] = ranks;  // normal, champion, rare, unique, boss
	PackedStringArray others;
	for (const std::string &o : c.others) {
		others.push_back(String(o.c_str()));
	}
	out["others"] = others;
	return out;
}

Dictionary D3Game::treasure_class_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> bytes;
	if (!read_bytes(to_latin1(name), bytes)) {
		return out;
	}
	d3::TreasureClass tc;
	std::string message;
	if (!d3::parse_treasure_class(bytes.data(), bytes.size(), folder_->build(), tc, message)) {
		error_ = from_latin1(message);
		return out;
	}
	out["no_drop_chance"] = tc.no_drop_chance;
	out["choose"] = tc.choose;
	out["forced_level"] = tc.forced_level;
	out["ancient_difficulty"] = tc.ancient_difficulty;
	Array mods;
	for (const d3::DropModifier &m : tc.modifiers) {
		Dictionary d;
		d["kind"] = m.kind;
		d["treasure"] = from_latin1(m.kind == 0 && m.sub_treasure != -1
						? path_of(d3::TREASURE_GROUP, "TreasureClass", "trs", m.sub_treasure)
						: std::string());
		d["chance"] = m.chance;
		d["weight"] = m.weight;
		d["quality"] = m.quality;
		d["label"] = m.label;
		d["condition"] = from_latin1(m.condition == -1 ? std::string() : path_of(d3::CONDITION_GROUP, "Condition", "cnd", m.condition));
		d["item"] = m.item;
		d["quantity"] = m.quantity;
		d["quantity_range"] = m.quantity_range;
		d["gold_scale"] = m.gold_scale;
		d["boss_drop"] = m.boss_drop;
		d["try_stack"] = m.try_stack;
		d["label_masks"] = PackedInt64Array({ m.label_masks[0], m.label_masks[1], m.label_masks[2], m.label_masks[3], m.label_masks[4] });
		mods.push_back(d);
	}
	out["modifiers"] = mods;
	return out;
}

Dictionary D3Game::sound_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> bytes;
	if (!read_bytes(to_latin1(name), bytes)) {
		return out;
	}
	std::vector<d3::SoundPermutation> perms;
	d3::SoundRecord r;
	std::string message;
	if (!d3::parse_sound(bytes.data(), bytes.size(), folder_->build(), perms, message, &r)) {
		error_ = from_latin1(message);
		return out;
	}
	Array list;
	for (const d3::SoundPermutation &p : perms) {
		Dictionary d;
		d["bank"] = from_latin1(path_of(d3::SOUND_BANK_GROUP, "SoundBank", "sbk", p.bank));
		d["sample_hash"] = int64_t(p.sample_hash);
		d["weight"] = int64_t(p.weight);
		// its random spread (dB, semitones) and its delay and fades (seconds; ticks of 1/60 s in the file)
		d["volume_min"] = p.volume_min;
		d["volume_delta"] = p.volume_delta;
		d["pitch_min"] = p.pitch_min;
		d["pitch_delta"] = p.pitch_delta;
		d["fade_in"] = p.fade_in / 60.0;
		d["fade_out"] = p.fade_out / 60.0;
		d["delay"] = p.delay / 60.0;
		list.push_back(d);
	}
	out["permutations"] = list;
	// the record's play rules (d3/sound.h SoundRecord); absent on ps3
	if (r.known) {
		out["flags"] = int64_t(r.flags);
		out["priority"] = r.priority;  // more: more important
		out["doppler"] = r.doppler;  // how much its pitch follows its speed to or from the listener (0 not at all)
		out["duck"] = r.duck;  // dB the others are lowered by while it plays (braki2 416)
		out["falloff_min"] = r.falloff_min;
		out["falloff_max"] = r.falloff_min + r.falloff_delta;
		out["rolloff"] = r.rolloff;
		out["falloff_type"] = r.falloff_type;
		out["volume"] = r.volume;
		out["pitch"] = r.pitch;
		out["impulse_min"] = r.impulse_min;
		out["impulse_delta"] = r.impulse_delta;
		out["impulse_att_min"] = r.impulse_att_min;
		out["impulse_att_max"] = r.impulse_att_max;
		out["type"] = r.type;
		out["limit"] = r.limit;
		out["limit_rule"] = r.limit_rule;
		out["cooldown"] = r.cooldown / 60.0;
		out["cross_fade"] = r.cross_fade / 60.0;
		Array effects;  // [type, its parameters' mins, their deltas] (d3/sound.h SoundDsp)
		for (const d3::SoundDsp &e : r.dsp) {
			PackedFloat32Array least, more;
			for (int k = 0; k < 8; k++) {
				least.push_back(e.min[k]);
				more.push_back(e.delta[k]);
			}
			effects.push_back(Array::make(e.type, least, more));
		}
		out["dsp"] = effects;
	}
	return out;
}

Dictionary D3Game::sound_sample(const String &bank, int64_t sample_hash) {
	Dictionary out;
	std::string path = to_latin1(bank);
	auto it = banks_.find(path);
	if (it == banks_.end()) {
		std::vector<uint8_t> bytes;
		std::vector<uint32_t> hashes;
		std::string message;
		if (!read_bytes(path, bytes)) {
			return out;
		}
		if (!d3::parse_sound_bank(bytes.data(), bytes.size(), folder_->build(), hashes, message)) {
			error_ = from_latin1(message);
			return out;
		}
		it = banks_.emplace(path, std::move(hashes)).first;
	}
	const std::vector<uint32_t> &hashes = it->second;
	auto row = std::find(hashes.begin(), hashes.end(), uint32_t(sample_hash));
	if (row == hashes.end()) {
		error_ = "the bank has no sample of that hash";
		return out;
	}
	char index[8];
	snprintf(index, sizeof(index), "%04d", int(row - hashes.begin()));
	std::string base = path.substr(0, path.size() - 4) + "\\" + index;
	std::vector<uint8_t> bytes;
	if (read_bytes(base + ".ogg", bytes)) {
		PackedByteArray data;
		data.resize(int64_t(bytes.size()));
		std::copy(bytes.begin(), bytes.end(), data.ptrw());
		out["format"] = "ogg";
		out["data"] = data;
		out["loop_start"] = -1;
		out["loop_end"] = -1;
		return out;
	}
	if (!read_bytes(base + ".fsb", bytes)) {
		return out;
	}
	d3::DecodedSample sample;
	std::string message;
	if (!d3::decode_fsb5(bytes.data(), bytes.size(), sample, message)) {
		error_ = from_latin1(message);
		return out;
	}
	if (!sample.ogg.empty()) {
		PackedByteArray data;
		data.resize(int64_t(sample.ogg.size()));
		std::copy(sample.ogg.begin(), sample.ogg.end(), data.ptrw());
		out["format"] = "ogg";
		out["data"] = data;
		out["loop_start"] = -1;
		out["loop_end"] = -1;
		return out;
	}
	PackedByteArray data;
	data.resize(int64_t(sample.pcm.size() * 2));
	uint8_t *w = data.ptrw();
	for (size_t i = 0; i < sample.pcm.size(); i++) {
		uint16_t v = uint16_t(sample.pcm[i]);
		w[2 * i] = uint8_t(v & 0xFF);
		w[2 * i + 1] = uint8_t(v >> 8);
	}
	out["format"] = "pcm";
	out["data"] = data;
	out["rate"] = sample.rate;
	out["channels"] = sample.channels;
	out["loop_start"] = sample.has_loop ? int64_t(sample.loop_start) : int64_t(-1);
	out["loop_end"] = sample.has_loop ? int64_t(sample.loop_end) : int64_t(-1);
	return out;
}

Dictionary D3Game::music_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> bytes;
	if (!read_bytes(to_latin1(name), bytes)) {
		return out;
	}
	d3::Music m;
	std::string message;
	if (!d3::parse_music(bytes.data(), bytes.size(), folder_->build(), m, message)) {
		error_ = from_latin1(message);
		return out;
	}
	const double tick = 1.0 / 60.0;
	out["flags"] = int64_t(m.flags);
	out["volume_db"] = m.volume_db;
	out["delay_min"] = m.delay_min * tick;
	out["delay_delta"] = m.delay_delta * tick;
	Array entries;
	for (const d3::MusicEntry &e : m.entries) {
		Dictionary d;
		d["bank"] = from_latin1(path_of(d3::SOUND_BANK_GROUP, "SoundBank", "sbk", e.bank));
		d["sample_hash"] = int64_t(e.sample_hash);
		d["volume_db"] = e.volume_db;
		d["start_min"] = e.start_min;
		d["start_delta"] = e.start_delta;
		d["end"] = e.end;
		d["loop_count"] = e.loop_count;
		d["loop_start"] = e.loop_start;
		d["loop_end"] = e.loop_end;
		d["fade_in_time"] = e.fade_in_time;
		d["fade_out_time"] = e.fade_out_time;
		entries.push_back(d);
	}
	out["entries"] = entries;
	Array random;
	for (const d3::RandomSound &r : m.random) {
		Dictionary d;
		d["sound"] = from_latin1(path_of(d3::SOUND_GROUP, "Sound", "snd", r.sound));
		d["period_min"] = r.period_min * tick;
		d["period_delta"] = r.period_delta * tick;
		random.push_back(d);
	}
	out["random"] = random;
	return out;
}

Dictionary D3Game::ambient_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> bytes;
	if (!read_bytes(to_latin1(name), bytes)) {
		return out;
	}
	d3::Ambient a;
	std::string message;
	if (!d3::parse_ambient(bytes.data(), bytes.size(), folder_->build(), a, message)) {
		error_ = from_latin1(message);
		return out;
	}
	const double tick = 1.0 / 60.0;
	out["background"] = from_latin1(path_of(d3::SOUND_GROUP, "Sound", "snd", a.background));
	Array random;
	for (const d3::RandomSound &r : a.random) {
		Dictionary d;
		d["sound"] = from_latin1(path_of(d3::SOUND_GROUP, "Sound", "snd", r.sound));
		d["radius_min"] = r.radius_min;
		d["radius_delta"] = r.radius_delta;
		d["period_min"] = r.period_min * tick;
		d["period_delta"] = r.period_delta * tick;
		random.push_back(d);
	}
	out["random"] = random;
	out["fixed"] = from_latin1(path_of(d3::SOUND_GROUP, "Sound", "snd", a.fixed));
	out["interval_offset"] = a.interval_offset * tick;
	out["interval_length"] = a.interval_length * tick;
	if (a.flags & 1) {  // by the turning of a joint
		out["joint"] = int64_t(a.joint);
		out["joint_volume"] = Vector2(a.joint_volume[0], a.joint_volume[1]);
		out["joint_pitch"] = Vector2(a.joint_pitch[0], a.joint_pitch[1]);
		out["joint_semitones"] = a.joint_semitones;
	}
	return out;
}

// A Reverb file's (.rev) properties (d3sno reverb.py; the definition starts at 0x10): levels in dB (the file
// has hundredths), times in seconds.
Dictionary D3Game::reverb_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> bytes;
	if (!read_bytes(to_latin1(name), bytes) || bytes.size() < 0x74) {
		return out;
	}
	try {
		const d3::bin::View v{ bytes.data(), bytes.size(), folder_->build() != "switch" };
		out["size"] = v.f32(0x20);
		out["diffusion"] = v.f32(0x24);
		out["room"] = v.i32(0x28) / 100.0;
		out["room_hf"] = v.i32(0x2C) / 100.0;
		out["decay_time"] = v.f32(0x34);
		out["decay_hf_ratio"] = v.f32(0x38);
		out["reflections"] = v.i32(0x40) / 100.0;
		out["reflections_delay"] = v.f32(0x44);
		out["reverb"] = v.i32(0x48) / 100.0;
		out["reverb_delay"] = v.f32(0x4C);
	} catch (const std::exception &e) {
		error_ = from_latin1(e.what());
		return Dictionary();
	}
	return out;
}

namespace {

Array conversation_nodes(const std::vector<d3::ConversationNode> &nodes) {
	Array out;
	for (const d3::ConversationNode &n : nodes) {
		Dictionary d;
		d["kind"] = n.kind;
		if (n.kind == 1) {
			d["branch"] = n.branch;
		}
		d["uid"] = n.line_uid;
		d["speaker"] = n.speaker;
		d["listener"] = n.listener;
		if (n.time_adjust != 0) {
			d["time_adjust"] = n.time_adjust;  // ticks
		}
		if (n.check_op >= 0) {
			d["check"] = Array::make(n.check_var, n.check_op, n.check_value);
		}
		if (n.set_op >= 0) {
			d["set"] = Array::make(n.set_var, n.set_op, n.set_value);
		}
		d["anim_tag"] = n.anim_tag;
		d["gender"] = n.gender;
		d["class"] = n.player_class;
		PackedInt64Array times;
		for (uint32_t t : n.display_times) {
			times.push_back(int64_t(t));
		}
		d["times"] = times;
		d["true"] = conversation_nodes(n.true_nodes);
		d["false"] = conversation_nodes(n.false_nodes);
		d["children"] = conversation_nodes(n.children);
		out.push_back(d);
	}
	return out;
}

}  // namespace

static Dictionary lua_function_dict(const d3::LuaFunction &f);

Dictionary D3Game::conversation_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> bytes;
	if (!read_bytes(to_latin1(name), bytes)) {
		return out;
	}
	d3::Conversation c;
	std::string message;
	if (!d3::parse_conversation(bytes.data(), bytes.size(), folder_->build(), c, message)) {
		error_ = from_latin1(message);
		return out;
	}
	out["kind"] = c.kind;
	out["icon"] = c.icon;
	out["piggyback"] = c.piggyback == -1 ? String() : from_latin1(path_of(12, "Conversation", "cnv", c.piggyback));
	Array unlocks;
	for (int32_t h : c.unlocks) {
		if (h != -1) {
			unlocks.push_back(from_latin1(path_of(12, "Conversation", "cnv", h)));
		}
	}
	out["unlocks"] = unlocks;
	out["flags"] = c.flags;
	out["player_flag"] = from_latin1(c.player_flag);
	out["boss_encounter"] = from_latin1(group_path(64, c.boss_encounter));
	Array npcs;
	for (int32_t h : c.npcs) {
		npcs.push_back(from_latin1(path_of(1, "Actor", "acr", h)));
	}
	out["npcs"] = npcs;
	out["nodes"] = conversation_nodes(c.roots);
	return out;
}

// A conversation's own script: the "chunk" of its conditional nodes' functions, empty with none.
Dictionary D3Game::conversation_script(const String &name) {
	Dictionary out;
	std::vector<uint8_t> bytes;
	std::string message;
	if (!read_bytes(to_latin1(name), bytes)) {
		return out;
	}
	std::unique_ptr<d3::LuaFunction> chunk;
	if (d3::parse_conversation_script(bytes.data(), bytes.size(), folder_->build(), chunk, message) && chunk) {
		out["chunk"] = lua_function_dict(*chunk);  // its conditional nodes' functions
	}
	return out;
}

void D3Game::ensure_conversation_index() {
	if (conversation_index_ready_ || !folder_) {
		return;
	}
	std::vector<uint8_t> bytes;
	std::string message;
	for (const std::string &name : folder_->list("Conversation\\*.cnv")) {
		d3::Conversation c;
		if (!folder_->read(name, bytes, &message) ||
				!d3::parse_conversation_head(bytes.data(), bytes.size(), folder_->build(), c)) {
			continue;
		}
		for (int role = 0; role < 5; role++) {
			if (c.npcs[role] != -1) {
				conversations_by_actor_[c.npcs[role]].push_back({ name, { c.kind, role } });
			}
		}
		for (int32_t h : c.unlocks) {  // heard, it unlocks these
			if (h != -1) {
				conversation_unlockers_[h].push_back(name);
			}
		}
	}
	conversation_index_ready_ = true;  // (last: adopt_conversation_index takes only a whole index)
}

void D3Game::build_conversation_index() {
	ensure_conversation_index();
}

bool D3Game::adopt_conversation_index(const Ref<D3Game> &other) {
	if (other.is_null() || other.ptr() == this || !other->conversation_index_ready_ || !folder_ || !other->folder_ ||
			other->folder_->build() != folder_->build()) {
		return false;
	}
	conversations_by_actor_ = other->conversations_by_actor_;
	conversation_unlockers_ = other->conversation_unlockers_;
	conversation_index_ready_ = true;
	return true;
}

Array D3Game::conversations_with(const String &actor) {
	Array out;
	if (!folder_) {
		return out;
	}
	ensure_conversation_index();
	std::string path = to_latin1(actor);
	size_t slash = path.find_last_of('\\');
	std::string base = path.substr(slash == std::string::npos ? 0 : slash + 1);
	base = base.substr(0, base.find_last_of('.'));
	int64_t handle = folder_ ? sno_handle(1, from_latin1(base)) : -1;
	auto it = conversations_by_actor_.find(int32_t(handle));
	if (handle == -1 || it == conversations_by_actor_.end()) {
		return out;
	}
	for (const auto &e : it->second) {
		Dictionary d;
		d["name"] = from_latin1(e.first);
		d["kind"] = e.second.first;
		d["role"] = e.second.second;
		Array locked_by;  // the conversations whose hearing unlocks it (none: open from the start)
		std::string own = e.first.substr(e.first.find_last_of('\\') + 1);
		own = own.substr(0, own.find_last_of('.'));
		auto u = conversation_unlockers_.find(int32_t(sno_handle(12, from_latin1(own))));
		if (u != conversation_unlockers_.end()) {
			for (const std::string &n : u->second) {
				locked_by.push_back(from_latin1(n));
			}
		}
		d["locked_by"] = locked_by;
		out.push_back(d);
	}
	return out;
}

int64_t D3Game::gbid(const String &name) { return d3::gbid(to_latin1(name)); }

namespace {
struct G { int32_t id; const char *folder, *ext; };
const G GROUPS[] = { { 1, "Actor", "acr" }, { 2, "Adventure", "adv" }, { 3, "AIBehavior", "aib" },
	{ 4, "AIState", "ais" }, { 12, "Conversation", "cnv" },
	{ 13, "ConversationList", "cnl" }, { 15, "Encounter", "enc" }, { 22, "LevelArea", "lvl" },
	{ 25, "Monster", "mon" }, { 28, "Physics", "phy" }, { 29, "Power", "pow" }, { 31, "Quest", "qst" }, { 33, "Scene", "scn" },
	{ 35, "Script", "scr" }, { 48, "Worlds", "wrl" }, { 49, "Recipe", "rcp" }, { 52, "TreasureClass", "trs" },
	{ 55, "TimedEvent", "tme" }, { 58, "QuestRange", "qsr" }, { 64, "BossEncounter", "bos" } };
}

std::string D3Game::group_path(int32_t group, int32_t handle) const {
	for (const G &g : GROUPS) {
		if (g.id == group) {
			return path_of(uint32_t(group), g.folder, g.ext, handle);
		}
	}
	return std::string();
}

PackedByteArray D3Game::file_bytes(const String &name) {
	PackedByteArray out;
	std::vector<uint8_t> bytes;
	if (read_bytes(to_latin1(name), bytes)) {
		out.resize(int64_t(bytes.size()));
		if (!bytes.empty()) {
			std::memcpy(out.ptrw(), bytes.data(), bytes.size());
		}
	}
	return out;
}

Dictionary D3Game::quest_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> bytes;
	if (!read_bytes(to_latin1(name), bytes)) {
		return out;
	}
	d3::Quest q;
	std::string message;
	if (!d3::parse_quest(bytes.data(), bytes.size(), folder_->build(), q, message)) {
		error_ = from_latin1(message);
		return out;
	}
	auto sets = [this](const std::vector<d3::QuestObjectiveSet> &list) {
		Array a;
		for (const d3::QuestObjectiveSet &set : list) {
			Dictionary sd;
			sd["next_step"] = set.next_step;
			Array obs;
			for (const d3::QuestObjective &o : set.objectives) {
				Dictionary od;
				od["uid"] = o.uid;
				od["kind"] = o.kind;
				od["param_1"] = o.param_1;
				od["param_2"] = o.param_2;
				Array targets;
				for (int k = 0; k < 2; k++) {
					targets.push_back(from_latin1(group_path(o.target_group[k], o.target_handle[k])));
				}
				od["targets"] = targets;
				od["item"] = o.row[0];  // the row ids: Possess Item's GBID
				od["row_2"] = o.row[1];
				od["text_1"] = from_latin1(o.text_1);
				od["text_2"] = from_latin1(o.text_2);
				od["hidden"] = o.hidden;
				od["flags"] = int64_t(o.flags);
				obs.push_back(od);
			}
			sd["objectives"] = obs;
			sd["xp_tier"] = set.xp_tier;  // bonus sets only (0 for the others)
			sd["gold_tier"] = set.gold_tier;
			sd["divisor"] = set.divisor;
			sd["repeatable"] = set.repeatable;
			sd["inverse"] = set.inverse;
			a.push_back(sd);
		}
		return a;
	};
	auto failures = [this](const std::vector<std::vector<d3::QuestFailure>> &list) {
		Array a;
		for (const std::vector<d3::QuestFailure> &set : list) {
			Array conditions;
			for (const d3::QuestFailure &f : set) {
				Dictionary fd;
				fd["kind"] = f.kind;
				fd["param_1"] = f.param_1;
				fd["param_2"] = f.param_2;
				fd["target"] = from_latin1(group_path(f.target_group, f.target_handle));
				fd["text_1"] = from_latin1(f.text_1);
				conditions.push_back(fd);
			}
			a.push_back(conditions);
		}
		return a;
	};
	out["type"] = q.type;
	out["uid"] = q.uid;
	out["act"] = q.act;
	out["level_area"] = from_latin1(group_path(22, q.level_area));
	PackedStringArray extra_areas;  // the 18 additional level areas (paths; none left out)
	for (int32_t a : q.extra_areas) {
		if (a != -1 && a != 0) {
			extra_areas.push_back(from_latin1(group_path(22, a)));
		}
	}
	out["extra_areas"] = extra_areas;
	out["bounty_act"] = q.bounty_act;
	out["bounty_kind"] = q.bounty_kind;
	out["bounty_reward_tier"] = q.bounty_reward_tier;
	out["bounty_world"] = from_latin1(group_path(48, q.bounty_world));
	out["bounty_actor"] = from_latin1(group_path(1, q.bounty_actor));
	out["bounty_actor_world"] = from_latin1(group_path(48, q.bounty_actor_world));
	out["bounty_actor_area"] = from_latin1(group_path(22, q.bounty_actor_area));
	out["bounty_required_scene"] = int64_t(q.bounty_required_scene);  // a Scene handle (-1 none; braki2 136)
	out["bounty_required_scene_world"] = from_latin1(group_path(48, q.bounty_required_scene_world));
	out["bounty_ping_time"] = q.bounty_ping_time;
	out["bounty_conductor"] = from_latin1(group_path(54, q.bounty_conductor));  // ("" none)
	out["bounty_label"] = q.bounty_label;  // the marker set labels it needs, the second's with its scene's world
	out["bounty_label_2"] = q.bounty_label_2;
	out["bounty_required_scene_2"] = int64_t(q.bounty_required_scene_2);
	out["bounty_required_scene_2_world"] = from_latin1(group_path(48, q.bounty_required_scene_2_world));
	out["bounty_adventure"] = int64_t(q.bounty_adventure);  // an Adventure and an Encounter handle (-1 none)
	out["bounty_adventure_world"] = from_latin1(group_path(48, q.bounty_adventure_world));
	out["bounty_adventure_area"] = from_latin1(group_path(22, q.bounty_adventure_area));
	out["bounty_encounter"] = int64_t(q.bounty_encounter);
	out["unassigned"] = sets(q.unassigned);
	out["unassigned_failures"] = failures(q.unassigned_failures);
	Array steps;
	for (const d3::QuestStep &st : q.steps) {
		Dictionary d;
		d["name"] = from_latin1(st.name);
		d["uid"] = st.uid;
		d["flags"] = int64_t(st.flags);
		d["reward_kind"] = st.reward_kind;
		d["reward_treasure"] = st.reward_treasure;
		d["reward_xp_tier"] = st.reward_xp_tier;
		d["reward_gold_tier"] = st.reward_gold_tier;
		d["replay_kind"] = st.replay_kind;
		d["replay_treasure"] = st.replay_treasure;
		d["replay_xp_tier"] = st.replay_xp_tier;
		d["replay_gold_tier"] = st.replay_gold_tier;
		Array recipes, replay_recipes;  // per hero class (recipe paths, "" for none)
		for (int k = 0; k < 7; k++) {
			recipes.push_back(from_latin1(group_path(49, st.reward_recipes[k])));
			replay_recipes.push_back(from_latin1(group_path(49, st.replay_recipes[k])));
		}
		d["reward_recipes"] = recipes;
		d["replay_recipes"] = replay_recipes;
		d["power_granted"] = from_latin1(group_path(29, st.power_granted));
		d["waypoint_areas"] = Array::make(from_latin1(group_path(22, st.waypoint_areas[0])),
				from_latin1(group_path(22, st.waypoint_areas[1])));
		d["sets"] = sets(st.sets);
		d["bonus_sets"] = sets(st.bonus_sets);
		d["failures"] = failures(st.failures);
		steps.push_back(d);
	}
	out["steps"] = steps;
	PackedInt32Array completion;
	for (int32_t uid : q.completion_steps) {
		completion.push_back(uid);
	}
	out["completion_steps"] = completion;
	return out;
}

Dictionary D3Game::act_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> bytes;
	if (!read_bytes(to_latin1(name), bytes)) {
		return out;
	}
	try {
		d3::bin::View v{ bytes.data(), bytes.size(), folder_->build() != "switch" };
		v.need(0, 0x10 + 4044, "act record");
		d3::bin::Pair p = v.pair(0x10 + 12, "act quests");
		d3::bin::View q = v.pair_data(p, "act quests");
		Array quests;
		for (uint64_t at = 0; at + 4 <= q.size; at += 4) {
			quests.push_back(from_latin1(group_path(31, q.i32(at))));
		}
		out["quests"] = quests;
		out["start_world"] = from_latin1(group_path(48, v.i32(0x10 + 4032)));
		out["start_entrance"] = v.i32(0x10 + 4036);
		out["start_area"] = from_latin1(group_path(22, v.i32(0x10 + 4040)));
		// aStartLocOverride: 6 entries of 24 bytes from +4044 (start world, entrance, level area, quest
		// range, hub world, disallow return to town); an entry with no start world is unused.
		Array overrides;
		for (int k = 0; k < 6 && bytes.size() >= 0x10 + 4044 + uint64_t(k + 1) * 24; ++k) {
			const uint64_t at = 0x10 + 4044 + uint64_t(k) * 24;
			const int32_t world = v.i32(at);
			if (world == -1 || world == 0) {
				continue;
			}
			Dictionary o;
			o["world"] = from_latin1(group_path(48, world));
			o["entrance"] = v.i32(at + 4);
			o["area"] = from_latin1(group_path(22, v.i32(at + 8)));
			o["quest_range"] = from_latin1(group_path(58, v.i32(at + 12)));
			o["hub_world"] = from_latin1(group_path(48, v.i32(at + 16)));
			o["disallow_return_to_town"] = v.i32(at + 20) != 0;
			overrides.push_back(o);
		}
		out["start_overrides"] = overrides;
		// aWaypointInfo: 100 entries of 40 bytes from +32 (flags, world, level area, three button
		// handles, quest range, zone label); an entry with no world ends the list.
		Array waypoints;
		for (int k = 0; k < 100; ++k) {
			const uint64_t at = 0x10 + 32 + uint64_t(k) * 40;
			const int32_t world = v.i32(at + 4);
			if (world == -1 || world == 0) {
				break;
			}
			Dictionary w;
			w["flags"] = v.i32(at);
			w["world"] = from_latin1(group_path(48, world));
			w["area"] = from_latin1(group_path(22, v.i32(at + 8)));
			w["area_handle"] = v.i32(at + 8);
			w["quest_range"] = v.i32(at + 24);
			w["label"] = int64_t(uint32_t(v.i32(at + 28)));
			waypoints.push_back(w);
		}
		out["waypoints"] = waypoints;
	} catch (const d3::bin::FormatError &e) {
		error_ = from_latin1(e.what());
		return Dictionary();
	}
	return out;
}

static Dictionary lua_function_dict(const d3::LuaFunction &f) {
	Dictionary d;
	d["upvalues"] = f.upvalues;
	d["params"] = f.params;
	d["vararg"] = f.vararg;
	d["max_stack"] = f.max_stack;
	PackedInt64Array code;
	for (uint32_t w : f.code) {
		code.push_back(int64_t(w));
	}
	d["code"] = code;
	Array constants;
	for (const d3::LuaConstant &c : f.constants) {
		if (c.kind == 1) {
			constants.push_back(c.boolean);
		} else if (c.kind == 3) {
			constants.push_back(c.number);
		} else if (c.kind == 4) {
			constants.push_back(String::utf8(c.text.c_str(), int64_t(c.text.size())));
		} else {
			constants.push_back(Variant());
		}
	}
	d["constants"] = constants;
	Array protos;
	for (const auto &p : f.protos) {
		protos.push_back(lua_function_dict(*p));
	}
	d["protos"] = protos;
	return d;
}

static Array messages_array(const std::vector<d3::ScriptMessage> &list) {
	Array messages;
	for (const d3::ScriptMessage &m : list) {
		Dictionary md;
		md["event"] = m.event;
		md["unique_id"] = m.unique_id;
		md["handler"] = from_latin1(m.handler);
		md["flags"] = int64_t(m.flags);
		md["count"] = m.count;
		Array filters;
		for (const d3::ScriptFilter &f : m.filters) {
			Dictionary fd;
			fd["kind"] = f.kind;
			fd["value"] = int64_t(f.value);
			fd["second"] = int64_t(f.second);
			fd["text"] = from_latin1(f.text);
			filters.push_back(fd);
		}
		md["filters"] = filters;
		messages.push_back(md);
	}
	return messages;
}

Dictionary D3Game::conductor_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> bytes;
	if (!read_bytes(to_latin1(name), bytes)) {
		return out;
	}
	d3::Conductor c;
	std::string message;
	if (!d3::parse_conductor(bytes.data(), bytes.size(), folder_->build(), c, message)) {
		error_ = from_latin1(message);
		return out;
	}
	Array phases;
	for (const d3::ConductorPhase &p : c.phases) {
		Dictionary pd;
		pd["hash"] = int64_t(p.hash);
		Array sequences;
		for (const d3::ConductorSequence &q : p.sequences) {
			Dictionary qd;
			qd["repeatable"] = q.repeatable;
			qd["messages"] = messages_array(q.messages);
			sequences.push_back(qd);
		}
		pd["sequences"] = sequences;
		phases.push_back(pd);
	}
	out["phases"] = phases;
	out["run_once"] = c.run_once;
	if (c.chunk) {
		out["chunk"] = lua_function_dict(*c.chunk);
	}
	return out;
}

Dictionary D3Game::script_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> bytes;
	if (!read_bytes(to_latin1(name), bytes)) {
		return out;
	}
	d3::Script sc;
	std::string message;
	if (!d3::parse_script(bytes.data(), bytes.size(), folder_->build(), sc, message)) {
		error_ = from_latin1(message);
		return out;
	}
	out["messages"] = messages_array(sc.messages);
	if (sc.chunk) {
		out["chunk"] = lua_function_dict(*sc.chunk);
	}
	return out;
}

Dictionary D3Game::power_script_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> bytes;
	if (!read_bytes(to_latin1(name), bytes)) {
		return out;
	}
	std::unique_ptr<d3::LuaFunction> chunk;
	std::string message;
	if (!d3::parse_power_script(bytes.data(), bytes.size(), folder_->build(), chunk, message)) {
		error_ = from_latin1(message);
		return out;
	}
	if (chunk) {
		out["chunk"] = lua_function_dict(*chunk);
	}
	return out;
}

Array D3Game::quest_range_info(const String &name) {
	Array out;
	std::vector<uint8_t> bytes;
	if (!read_bytes(to_latin1(name), bytes)) {
		return out;
	}
	std::vector<d3::QuestRangePart> parts;
	std::string message;
	if (!d3::parse_quest_range(bytes.data(), bytes.size(), folder_->build(), parts, message)) {
		error_ = from_latin1(message);
		return out;
	}
	for (const d3::QuestRangePart &r : parts) {
		Dictionary d;
		d["start_quest"] = from_latin1(group_path(31, r.start_quest));
		d["start_step"] = r.start_step;
		d["end_quest"] = from_latin1(group_path(31, r.end_quest));
		d["end_step"] = r.end_step;
		out.push_back(d);
	}
	return out;
}

Array D3Game::conversation_list_info(const String &name) {
	Array out;
	std::vector<uint8_t> bytes;
	if (!read_bytes(to_latin1(name), bytes)) {
		return out;
	}
	std::vector<d3::ConversationListEntry> entries;
	std::string message;
	if (!d3::parse_conversation_list(bytes.data(), bytes.size(), folder_->build(), entries, message)) {
		error_ = from_latin1(message);
		return out;
	}
	for (const d3::ConversationListEntry &e : entries) {
		Dictionary d;
		d["conversation"] = from_latin1(group_path(12, e.conversation));
		d["requirement"] = e.requirement;
		d["flags"] = int64_t(e.flags);
		d["label"] = from_latin1(e.label);
		d["player_flag"] = from_latin1(e.player_flag);
		d["quest_current"] = from_latin1(group_path(31, e.quest_current));
		d["quest_current_step"] = e.quest_current_step;
		d["quest_assigned"] = from_latin1(group_path(31, e.quest_assigned));
		d["quest_active"] = from_latin1(group_path(31, e.quest_active));
		d["quest_complete"] = from_latin1(group_path(31, e.quest_complete));
		d["quest_range"] = from_latin1(group_path(58, e.quest_range));
		d["crafter"] = e.crafter;
		d["item"] = e.item;
		Array areas;
		for (int32_t h : e.level_areas) {
			if (h != -1 && h != 0) {
				areas.push_back(from_latin1(group_path(22, h)));
			}
		}
		d["level_areas"] = areas;
		d["special_event"] = e.special_event;
		d["class_flags"] = int64_t(e.class_flags);
		out.push_back(d);
	}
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

int64_t D3Game::sno_group(const String &pattern) {
	if (!folder_) return -1;
	std::string key = to_latin1(pattern.to_lower());
	auto cached = sno_groups_.find(key);
	if (cached != sno_groups_.end()) return cached->second;
	for (const G &g : GROUPS) {  // a known folder: its group, when the index names any of it (the count below took 50 to 350 ms)
		if (key == to_latin1((String(g.folder) + "\\*." + g.ext).to_lower())) {
			const auto &names = folder_->sno_names();
			const auto first = names.lower_bound({ uint32_t(g.id), 0 });
			const int64_t group = first != names.end() && first->first.first == uint32_t(g.id) ? g.id : -1;
			sno_groups_[key] = group;
			return group;
		}
	}
	std::map<uint32_t, int> votes;
	PackedStringArray files = list(pattern);
	for (int64_t i = 0; i < files.size() && i < 2000; i++) {
		std::string name = to_latin1(files[i]);
		size_t bar = name.find('|');
		if (bar != std::string::npos) name.resize(bar);
		size_t slash = name.find_last_of("\\/");
		if (slash != std::string::npos) name = name.substr(slash + 1);
		size_t dot = name.rfind('.');
		if (dot != std::string::npos) name.resize(dot);
		uint32_t handle;
		for (uint32_t g = 0; g < 70; g++)
			if (folder_->sno_handle(g, name, handle)) votes[g]++;
	}
	int64_t best = -1;
	int most = 0;
	bool tied = false;
	for (const auto &v : votes) {
		if (v.second > most) {
			most = v.second;
			best = v.first;
			tied = false;
		} else if (v.second == most) {
			tied = true;
		}
	}
	if (tied) best = -1;  // as many names in two groups: not decided
	sno_groups_[key] = best;
	return best;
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

bool D3Game::read_bytes(const std::string &name, std::vector<uint8_t> &out) {
	if (!folder_) {
		error_ = "no game folder is open";
		return false;
	}
	std::string message;
	if (!folder_->read(name, out, &message)) {
		error_ = from_latin1(message);
		return false;
	}
	error_ = "";
	return true;
}

const d3::Power *D3Game::power_by_handle(int32_t handle) {
	auto it = powers_.find(handle);
	if (it != powers_.end()) {
		return it->second.get();
	}
	std::unique_ptr<d3::Power> p;
	const std::string path = path_of(d3::POWER_GROUP, "Power", "pow", handle);
	std::vector<uint8_t> data;
	if (!path.empty() && read_bytes(path, data)) {
		p = std::make_unique<d3::Power>();
		std::string message;
		if (!d3::parse_power(data.data(), data.size(), folder_->build(), *p, &message)) {
			error_ = from_latin1(message);
			p.reset();
		}
	}
	const d3::Power *raw = p.get();
	powers_[handle] = std::move(p);
	return raw;
}

const d3::Power *D3Game::power_named(const String &name) {
	std::vector<uint8_t> data;
	if (!read_bytes(to_latin1(name), data)) {
		return nullptr;
	}
	if (data.size() < 0x14) {
		error_ = "file too short for an SNO header";
		return nullptr;
	}
	const bool big = folder_->build() != "switch";
	const uint8_t *h = data.data() + 0x10;
	const int32_t handle = int32_t(big ? uint32_t(h[0]) << 24 | uint32_t(h[1]) << 16 | uint32_t(h[2]) << 8 | h[3]
									   : uint32_t(h[3]) << 24 | uint32_t(h[2]) << 16 | uint32_t(h[1]) << 8 | h[0]);
	auto it = powers_.find(handle);
	if (it != powers_.end() && it->second) {
		return it->second.get();
	}
	auto p = std::make_unique<d3::Power>();
	std::string message;
	if (!d3::parse_power(data.data(), data.size(), folder_->build(), *p, &message)) {
		error_ = from_latin1(message);
		return nullptr;
	}
	const d3::Power *raw = p.get();
	powers_[handle] = std::move(p);
	return raw;
}

Dictionary D3Game::power_info(const String &name) {
	Dictionary out;
	const d3::Power *p = power_named(name);
	if (p == nullptr) {
		return out;
	}
	out["handle"] = p->handle;
	out["scripted"] = p->scripted;
	out["uses_secondary_resource"] = p->uses_secondary_resource;
	out["formula_count"] = p->formula_count;
	out["power_bits"] = int64_t(p->power_bits);
	out["quest"] = p->quest;
	Dictionary maps, shares;
	for (const auto &m : p->maps) {
		Array records;
		for (const auto &r : m.records) {
			Dictionary d;
			d["type"] = r.type;
			d["tag"] = int64_t(r.tag);
			if (r.type == d3::POWER_TAG_FORMULA) {
				d["value"] = from_latin1(r.text);
			} else if (r.type == d3::POWER_TAG_FLOAT) {
				d["value"] = r.fvalue;
			} else {
				d["value"] = r.ivalue;
			}
			d["code"] = !r.code.empty();
			records.push_back(d);
		}
		maps[String(m.name.c_str())] = records;
		if (!m.shares_with.empty()) {
			shares[String(m.name.c_str())] = String(m.shares_with.c_str());
		}
	}
	out["maps"] = maps;
	out["shares"] = shares;
	error_ = "";
	return out;
}

namespace {

struct DictContext : d3::FormulaContext {
	Dictionary values;
	std::mt19937 rng;
	std::vector<std::unique_ptr<DictContext>> children;
};

void setup_context(DictContext &ctx, const Dictionary &values, const std::string &mode, uint32_t seed,
		std::function<const d3::Power *(uint32_t)> powers) {
	ctx.values = values;
	ctx.random_mode = mode;
	ctx.rng.seed(seed);
	DictContext *self = &ctx;
	ctx.identifier = [self](uint32_t cls, uint32_t a, uint32_t b, uint32_t c, double &v) {
		const String full = String::num_int64(cls) + "," + String::num_int64(int32_t(a)) + "," +
				String::num_int64(int32_t(b)) + "," + String::num_int64(int32_t(c));
		if (self->values.has(full)) {
			v = double(self->values[full]);
			return true;
		}
		if (self->values.has(int64_t(cls))) {
			v = double(self->values[int64_t(cls)]);
			return true;
		}
		return false;
	};
	ctx.power = powers;
	ctx.random_word = [self]() { return uint32_t(self->rng()); };
	ctx.nested = [self, mode, powers](const d3::Power &p) -> d3::FormulaContext * {
		// d3sno ValueContext.nested: skill and item levels do not carry over; "skill:HANDLE" is the
		// nested power's skill level
		Dictionary inner;
		const Array keys = self->values.keys();
		for (int i = 0; i < keys.size(); i++) {
			const Variant k = keys[i];
			if (k.get_type() == Variant::INT && (int64_t(k) == 1 || int64_t(k) == 2 || int64_t(k) == 4)) {
				continue;
			}
			inner[k] = self->values[k];
		}
		const String skill = "skill:" + String::num_int64(p.handle);
		if (self->values.has(skill)) {
			inner[int64_t(1)] = self->values[skill];
		}
		auto child = std::make_unique<DictContext>();
		setup_context(*child, inner, mode, self->rng(), powers);
		child->pvp = self->pvp;
		child->table = self->table;
		DictContext *raw = child.get();
		self->children.push_back(std::move(child));
		return raw;
	};
}

// Table(row, column) of a game's formula tables: 0 outside them.
std::function<double(int32_t, int32_t)> table_of(const std::vector<float> &rows) {
	if (rows.empty()) {
		return nullptr;
	}
	return [&rows](int32_t row, int32_t column) {
		const int64_t at = int64_t(row) * d3::FORMULA_TABLE_COLUMNS + column;
		return row >= 0 && column >= 0 && column < d3::FORMULA_TABLE_COLUMNS && at < int64_t(rows.size()) ? double(rows[size_t(at)]) : 0.0;
	};
}

}  // namespace

Dictionary D3Game::power_evaluate(const String &name, int64_t tag, const Dictionary &values, const String &random_mode,
		int64_t seed) {
	Dictionary out;
	const d3::Power *p = power_named(name);
	if (p == nullptr) {
		return out;
	}
	DictContext ctx;
	setup_context(ctx, values, to_latin1(random_mode), uint32_t(seed),
			[this](uint32_t h) { return power_by_handle(int32_t(h)); });
	ctx.table = table_of(formula_tables_);
	out["value"] = d3::evaluate_tag(*p, uint32_t(tag), ctx);
	PackedStringArray warnings;
	for (const auto &w : ctx.warnings) {
		warnings.push_back(from_latin1(w));
	}
	out["warnings"] = warnings;
	error_ = "";
	return out;
}

double D3Game::formula_table(int64_t row, int64_t column) const {
	const auto read = table_of(formula_tables_);
	return read && row < 4096 ? read(int32_t(row), int32_t(column)) : 0.0;
}

Dictionary D3Game::formula_run(const PackedByteArray &code, const Dictionary &values, const String &random_mode,
		int64_t seed) {
	Dictionary out;
	std::vector<uint8_t> bytes(code.ptr(), code.ptr() + code.size());
	DictContext ctx;
	setup_context(ctx, values, to_latin1(random_mode), uint32_t(seed),
			[this](uint32_t h) { return power_by_handle(int32_t(h)); });
	ctx.table = table_of(formula_tables_);
	out["value"] = d3::evaluate_code(bytes, folder_ ? folder_->build() : std::string("switch"), ctx);
	PackedStringArray warnings;
	for (const auto &w : ctx.warnings) {
		warnings.push_back(from_latin1(w));
	}
	out["warnings"] = warnings;
	return out;
}

String D3Game::power_disassemble(const String &name, int64_t tag) {
	const d3::Power *p = power_named(name);
	if (p == nullptr) {
		return String();
	}
	for (const auto &m : p->maps) {
		if (const d3::PowerRecord *r = m.get(uint32_t(tag))) {
			return r->type == d3::POWER_TAG_FORMULA ? from_latin1(d3::disassemble(r->code, p->build)) : String();
		}
	}
	return String();
}

Dictionary D3Game::skill_kit_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> data;
	if (!read_bytes(to_latin1(name), data)) {
		return out;
	}
	d3::SkillKit kit;
	std::string message;
	if (!d3::parse_skill_kit(data.data(), data.size(), folder_->build(), kit, &message)) {
		error_ = from_latin1(message);
		return out;
	}
	auto power_path = [this](int32_t h) {
		return from_latin1(h == -1 || h == 0 ? std::string() : path_of(d3::POWER_GROUP, "Power", "pow", h));
	};
	out["handle"] = kit.handle;
	Array traits, actives, fallbacks;
	for (const auto &t : kit.traits) {
		Dictionary d;
		d["power"] = power_path(t.power);
		d["hidden"] = t.hidden;
		d["unlock_level"] = t.unlock_level;
		traits.push_back(d);
	}
	for (const auto &a : kit.actives) {
		Dictionary d;
		d["power"] = power_path(a.power);
		d["category"] = a.category;
		d["new_category"] = a.new_category;
		d["unlock_level"] = a.unlock_level;
		d["granted"] = a.granted;
		Array runes;
		for (int r : a.rune_unlock_levels) {
			runes.push_back(r);
		}
		d["rune_unlock_levels"] = runes;
		actives.push_back(d);
	}
	for (int32_t h : kit.power_fallbacks) {
		fallbacks.push_back(power_path(h));
	}
	out["traits"] = traits;
	out["actives"] = actives;
	out["power_fallbacks"] = fallbacks;
	error_ = "";
	return out;
}

std::string D3Game::path_of(uint32_t group, const char *folder, const char *ext, int32_t handle) const {
	std::string name;
	if (handle == -1 || !folder_ || !folder_->sno_name(group, uint32_t(handle), name)) {
		return std::string();
	}
	return std::string(folder) + "\\" + name + "." + ext;
}

// A shader map (group 36, .shm; record at file 0x10: its tag map pair at +0x10, records of 12 bytes: type,
// tag, Shader handle) to the pass a particle system draws with (our clean-room description): the shader
// picked by tag 197890, 198736, 198704, 198144, then 197888 (the Switch's order, no MSAA); a Shader (group
// 37, .shd; record +0x0C its layers' mask, +0x14 its pass count, +0x18 the pair of its 0xE0-byte passes):
// pass 0's layer (+0), colour and alpha writes (+0x4C, +0x50), blend on, op, source and target factors
// (+0x54 .. +0x60). Distortion: the 197888 entry's shader has layer 3 in its mask. Empty when unreadable.
Dictionary D3Game::shader_pass(int32_t shader_map) {
	Dictionary out;
	if (shader_map == -1 || shader_map == 0 || !folder_) {
		return out;
	}
	std::vector<uint8_t> bytes;
	if (!read_bytes(path_of(36, "ShaderMap", "shm", shader_map), bytes) || bytes.size() < 0x30) {
		return out;
	}
	try {
		const d3::bin::View m{ bytes.data(), bytes.size(), folder_->build() != "switch" };
		const d3::bin::Pair tags = m.pair(0x10 + 0x10, "tag map pair");
		const uint64_t at = tags.file_offset();
		const uint32_t n = tags.size >= 4 ? m.u32(at, "tag count") : 0;
		std::vector<std::pair<uint32_t, int32_t>> entries;
		for (uint32_t i = 0; i < n && 4 + uint64_t(i + 1) * 12 <= tags.size; i++) {
			entries.emplace_back(m.u32(at + 4 + i * 12 + 4, "tag"), m.i32(at + 4 + i * 12 + 8, "shader"));
		}
		auto of = [&](uint32_t tag) -> int32_t {
			for (const auto &e : entries) {
				if (e.first == tag) {
					return e.second;
				}
			}
			return -1;
		};
		int32_t picked = -1;
		for (uint32_t tag : { 197890u, 198736u, 198704u, 198144u, 197888u }) {
			if ((picked = of(tag)) != -1) {
				break;
			}
		}
		auto read_shader = [&](int32_t handle, std::vector<uint8_t> &into) -> bool {
			return handle != -1 && read_bytes(path_of(37, "Shaders", "shd", handle), into) && into.size() >= 0x10 + 0x38;
		};
		std::vector<uint8_t> medium;
		bool distortion = false;
		if (read_shader(of(197888), medium)) {
			const d3::bin::View v{ medium.data(), medium.size(), folder_->build() != "switch" };
			distortion = (v.u32(0x10 + 0x0C, "layer mask") >> 3) & 1;
		}
		out["distortion"] = distortion;
		std::vector<uint8_t> sh;
		if (!read_shader(picked, sh)) {
			return out;
		}
		const d3::bin::View v{ sh.data(), sh.size(), folder_->build() != "switch" };
		out["mask"] = int64_t(v.u32(0x10 + 0x0C, "layer mask"));
		const int32_t count = v.i32(0x10 + 0x14, "pass count");
		out["passes"] = count;
		const d3::bin::Pair passes = v.pair(0x10 + 0x18, "passes pair");
		if (count >= 1 && passes.size >= 0xE0) {
			const uint64_t p = passes.file_offset();
			out["layer"] = v.i32(p, "layer");
			out["write_rgb"] = v.i32(p + 0x4C, "colour write") != 0;
			out["write_alpha"] = v.i32(p + 0x50, "alpha write") != 0;
			out["blend_on"] = v.i32(p + 0x54, "blend on") != 0;
			out["op"] = v.i32(p + 0x58, "blend op");
			out["src"] = v.i32(p + 0x5C, "source factor");
			out["dst"] = v.i32(p + 0x60, "target factor");
			out["cull"] = v.i32(p + 0x08, "cull");
			out["depth_test"] = v.i32(p + 0x10, "depth function");  // 4 not behind what is there, 8 always drawn
			const int32_t n_stages = v.i32(p + 0x6C, "stage count");
			const d3::bin::Pair list = v.pair(p + 0x70, "stage list pair");
			PackedInt32Array stages;  // per texture stage: its slot, its address modes across and down (1 clamp, 2 wrap, 3 mirror)
			for (int32_t i = 0; i < n_stages && uint64_t(i + 1) * 24 <= list.size; i++) {
				const uint64_t s = list.file_offset() + uint64_t(i) * 24;
				stages.push_back(v.i32(s, "stage slot"));
				stages.push_back(v.i32(s + 4, "address u"));
				stages.push_back(v.i32(s + 8, "address v"));
			}
			out["stages"] = stages;
		}
	} catch (const std::exception &) {
		return Dictionary();
	}
	return out;
}

Dictionary D3Game::material_pass(const String &shader_map) {
	return shader_pass(int32_t(sno_handle(36, shader_map)));
}

Ref<Image> D3Game::white_alpha(const Ref<Image> &coverage) {
	if (coverage.is_null()) {
		return Ref<Image>();
	}
	const PackedByteArray src = coverage->get_data();
	PackedByteArray out;
	out.resize(src.size() * 2);
	uint8_t *to = out.ptrw();
	const uint8_t *from = src.ptr();
	for (int64_t i = 0; i < src.size(); i++) {
		to[2 * i] = 255;
		to[2 * i + 1] = from[i];
	}
	return Image::create_from_data(coverage->get_width(), coverage->get_height(), false, Image::FORMAT_LA8, out);
}

namespace {
const uint32_t GROUP_ACTOR = 1, GROUP_ANIM = 6, GROUP_ANIM_SET = 8, GROUP_APPEARANCE = 9;
const uint32_t GROUP_PHYSICS = 28;
}

// An effect group (.efg): how many of its items are picked, and each item's event as actor_info's
// "events" give them (the file by its attach kind), with its weight and delay.
// A hit flash event's [additive colour, seconds, multiplicative colour, seconds] (RGBA8 read r, g, b, a
// from the low byte up; ticks of 1/60 s).
static Array flash_array(const d3::ActorEvent &e) {
	auto colour = [](uint32_t v) {
		return Color((v & 0xFF) / 255.0f, ((v >> 8) & 0xFF) / 255.0f, ((v >> 16) & 0xFF) / 255.0f, ((v >> 24) & 0xFF) / 255.0f);
	};
	Array a;
	a.push_back(colour(e.flash_add));
	a.push_back(e.flash_add_ticks / 60.0);
	a.push_back(colour(e.flash_mul));
	a.push_back(e.flash_mul_ticks / 60.0);
	return a;
}

// What only some kinds of event have, each when it is not its default.
static void event_fields(const d3::ActorEvent &e, Dictionary &d) {
	if (e.event_id != 0) {
		d["id"] = e.event_id;
	}
	if (e.trigger == 14) {
		d["pin"] = e.pin;
	}
	if (e.trigger == 10) {
		d["alpha"] = e.alpha;
	}
	if (e.trigger == 28) {
		d["constraint"] = int64_t(e.constraint);
	}
	if (e.impulse_min != 0) {
		d["impulse_min"] = e.impulse_min;
	}
	if (e.impulse_delta != 0) {
		d["impulse_delta"] = e.impulse_delta;
	}
	if (e.material != 0) {
		d["material"] = e.material;
	}
}

Dictionary D3Game::effect_item(const d3::EffectItem &it) const {
	const d3::ActorEvent &e = it.event;
	Dictionary d;
	d["weight"] = it.weight;
	d["when_look"] = int64_t(it.when_look);
	d["message"] = e.message;
	d["trigger"] = e.trigger;
	d["attach"] = e.attach;
	// the file by its attach kind (d3sno cov_enums_geometry eAttachmentType): actor 0, particle
	// system 1, light 2, sound 3, explosion 6, shake 11; an actor or particle item may name another
	// effect group (group 14) or a rope (group 32) instead
	d["file"] = from_latin1(e.trigger == 4 && e.group == 45 ? path_of(45, "Trail", "trl", e.handle)
			: e.group == 14 ? path_of(14, "EffectGroup", "efg", e.handle)
			: (e.attach == 0 || e.attach == 1) && e.group == d3::ROPE_GROUP ? path_of(d3::ROPE_GROUP, "Rope", "rop", e.handle)
			: e.attach == 0 && e.group == 1 ? path_of(1, "Actor", "acr", e.handle)
			: e.attach == 1 ? path_of(27, "Particle", "prt", e.handle)
			: e.attach == 2 ? path_of(d3::LIGHT_GROUP, "Light", "lit", e.handle)
			: e.attach == 3 && e.group == 40 ? path_of(40, "Sound", "snd", e.handle)
			: e.attach == 5 && e.group == d3::AMBIENT_GROUP ? path_of(d3::AMBIENT_GROUP, "AmbientSound", "ams", e.handle)
			: e.attach == 6 && e.group == 17 ? path_of(17, "Explosion", "xpl", e.handle)
			: e.attach == 11 && e.group == 38 ? path_of(38, "Shakes", "shk", e.handle)
			: e.trigger == 4 && e.group == 45 ? path_of(45, "Trail", "trl", e.handle) : std::string());
	d["group"] = e.group;
	d["handle"] = e.handle;
	d["hardpoint"] = int64_t(e.hardpoint);
	d["hardpoint2"] = int64_t(e.hardpoint2);
	d["scale"] = e.scale;
	if (e.trigger == 32) {
		d["flash"] = flash_array(e);
	}
	d["delay"] = it.delay_min;
	d["delay_delta"] = it.delay_delta;
	d["repeat"] = it.repeat_min;
	d["repeat_delta"] = it.repeat_delta;
	d["min_speed"] = it.min_speed;
	d["chance_byte"] = int64_t(e.chance_byte);  // played when a draw of 0..254 is at most this (0: never)
	d["trigger_flags"] = int64_t(e.trigger_flags);
	d["ignore_owner_scale"] = e.ignore_owner_scale;
	d["ignore_owner_alpha"] = e.ignore_owner_alpha;
	d["fade_time"] = e.fade_time;
	event_fields(e, d);
	d["actor_life"] = e.actor_life / 60.0;
	if (e.use_particle_scalar) {
		d["particle_scalar"] = e.particle_scalar;
	}
	if (e.look != 0 && e.look != 0xFFFFFFFFu) {
		d["look"] = int64_t(e.look);
	}
	return d;
}

Dictionary D3Game::effect_group_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> bytes;
	if (!read_bytes(to_latin1(name), bytes)) {
		return out;
	}
	d3::EffectGroup group;
	std::string message;
	if (!d3::parse_effect_group(bytes.data(), bytes.size(), folder_->build(), group, &message)) {
		error_ = from_latin1(message);
		return out;
	}
	out["flags"] = int64_t(group.flags);
	out["min_pick"] = group.min_pick;
	out["max_pick"] = group.max_pick;
	out["weight_method"] = group.weight_method;
	out["power"] = from_latin1(group.power == -1 || group.power == 0 ? std::string() : path_of(29, "Power", "pow", group.power));
	Array items;
	for (const d3::EffectItem &it : group.items) {
		items.push_back(effect_item(it));
	}
	out["items"] = items;
	return out;
}


// A Physics\*.phy (84 bytes; one layout in every build, only the byte order differs; our clean-room
// description): its flags (bit 2 gravity, 3 wind, 4 explosions, 17 collide with the same actor,
// 18 buoyancy, ...), friction, rolling resistance, restitution, damping, the 16-bit collision mask
// (bit 0: the static scene), drag, air buoyancy (per tick squared) and the capped or random motion.
Dictionary D3Game::physics_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> bytes;
	if (!read_bytes(to_latin1(name), bytes) || bytes.size() < 84) {
		return out;
	}
	d3::bin::View v{ bytes.data(), bytes.size(), folder_->build() != "switch" };
	if (v.u32(0) != 0xDEADBEEF) {
		error_ = "physics: bad signature";
		return out;
	}
	out["flags"] = int64_t(v.u32(0x1C));
	out["iterations"] = v.i32(0x20);
	out["friction"] = v.f32(0x24);
	out["rolling_resistance"] = v.f32(0x28);
	out["restitution"] = v.f32(0x2C);
	out["linear_damping"] = v.f32(0x30);
	out["angular_damping"] = v.f32(0x34);
	out["collision_mask"] = int64_t(v.u16(0x38));
	out["drag"] = v.f32(0x3C);
	out["air_buoyancy"] = v.f32(0x40);
	out["acceleration_max"] = v.f32(0x44);
	out["speed_max"] = v.f32(0x48);
	out["random_accel_min"] = v.f32(0x4C);
	out["random_accel_delta"] = v.f32(0x50);
	return out;
}

static Vector3 xyz(const float p[3]) { return Vector3(p[0], p[1], p[2]); }

static Dictionary constraint_dict(const d3::Constraint &c) {
	Dictionary d;
	d["type"] = c.type;
	d["bone1"] = c.bone1;
	d["bone2"] = c.bone2;
	d["flags"] = int64_t(c.flags);
	d["frame"] = Transform3D(Basis(Quaternion(c.frame_q[0], c.frame_q[1], c.frame_q[2], c.frame_q[3]).normalized()),
			xyz(c.frame_t));
	d["frame1"] = Transform3D(Basis(Quaternion(c.frame1_q[0], c.frame1_q[1], c.frame1_q[2], c.frame1_q[3]).normalized()),
			xyz(c.frame1_t));
	d["frame2"] = Transform3D(Basis(Quaternion(c.frame2_q[0], c.frame2_q[1], c.frame2_q[2], c.frame2_q[3]).normalized()),
			xyz(c.frame2_t));
	d["twist_axis"] = xyz(c.twist_axis);
	d["hinge_low"] = c.hinge_low;
	d["hinge_high"] = c.hinge_high;
	d["cone"] = c.cone;
	d["twist_low"] = c.twist_low;
	d["twist_high"] = c.twist_high;
	d["friction"] = c.friction;
	d["compliance"] = c.compliance;
	d["motor"] = c.motor;
	d["strength"] = c.strength;
	d["particle"] = from_latin1(c.particle);
	return d;
}

Dictionary D3Game::ragdoll(const String &appearance) {
	Dictionary out;
	d3::Appearance app;
	if (!read_appearance(appearance, app) || !app.ragdoll_read) {
		return out;
	}
	out["flags"] = int64_t(app.structure_flags);
	out["degrade"] = app.ragdoll_degrade;
	Array bones;
	for (const d3::Bone &b : app.bones) {
		Dictionary bd;
		Array shapes;
		for (const d3::CollisionShape &s : b.shapes) {
			Dictionary sd;
			sd["type"] = s.type;
			sd["flags"] = int64_t(s.flags);
			sd["material"] = s.material;
			sd["degrade"] = s.degrade;
			sd["density"] = s.density;
			sd["explosion"] = s.explosion;
			sd["velocity"] = s.velocity;
			sd["p1"] = xyz(s.p1);
			sd["p2"] = xyz(s.p2);
			sd["radius"] = s.radius;
			sd["centroid"] = xyz(s.centroid);
			sd["volume"] = s.volume;
			PackedVector3Array verts;
			for (size_t k = 0; k + 2 < s.vertices.size(); k += 3) {
				verts.push_back(Vector3(s.vertices[k], s.vertices[k + 1], s.vertices[k + 2]));
			}
			sd["vertices"] = verts;
			shapes.push_back(sd);
		}
		bd["shapes"] = shapes;
		Array joints;
		for (const d3::Constraint &c : b.constraints) {
			joints.push_back(constraint_dict(c));
		}
		bd["joints"] = joints;
		bd["particle"] = b.particle;
		bones.push_back(bd);
	}
	out["bones"] = bones;
	Array loops;
	for (const d3::Constraint &c : app.loop_constraints) {
		loops.push_back(constraint_dict(c));
	}
	out["loops"] = loops;
	return out;
}

Dictionary D3Game::actor_info(const String &name) {
	const std::string key = to_latin1(name);
	auto it = actor_infos_.find(key);
	if (it != actor_infos_.end()) {
		error_ = "";
		return it->second;
	}
	return keep_info(actor_infos_, key, read_actor_info(name));
}

Dictionary D3Game::read_actor_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> bytes;
	if (!read_bytes(to_latin1(name), bytes)) {
		return out;
	}
	d3::ActorLinks links;
	std::string message;
	if (!d3::parse_actor_links(bytes.data(), bytes.size(), folder_->build(), links, &message)) {
		error_ = from_latin1(message);
		return out;
	}
	out["appearance"] = from_latin1(path_of(GROUP_APPEARANCE, "Appearance", "app", links.appearance));
	std::string set_path = path_of(GROUP_ANIM_SET, "AnimSet", "ans", links.anim_set);
	out["anim_set"] = from_latin1(set_path);
	out["anim_tree"] = from_latin1(path_of(67, "AnimTree", "ant", links.anim_tree));
	out["type"] = links.type;
	out["collision"] = from_latin1(path_of(d3::COLLISION_GROUP, "PhysMesh", "phm", links.physics_mesh));
	out["physics"] = from_latin1(links.physics == -1 || links.physics == 0 ? std::string()
			: path_of(GROUP_PHYSICS, "Physics", "phy", links.physics));
	out["material"] = links.material;
	out["explosion_factor"] = links.explosion_factor;
	out["wind_factor"] = links.wind_factor;
	out["ragdoll_response"] = links.ragdoll_response;
	out["gizmo_type"] = links.gizmo_type;
	out["monster"] = from_latin1(path_of(d3::MONSTER_GROUP, "Monster", "mon", links.monster));
	Array events;
	for (const d3::ActorEvent &e : links.events) {
		Dictionary d;
		d["message"] = e.message;
		d["chance_byte"] = int64_t(e.chance_byte);  // 0 never, else a random 0..254 <= it
		d["trigger"] = e.trigger;
		d["attach"] = e.attach;
		// the target file by its attach kind: a particle system (1), a light (2), a sound (3), an
		// explosion (6) or a camera shake (11); an actor or particle one may name an effect group instead
		d["file"] = from_latin1(e.trigger == 4 && e.group == 45 ? path_of(45, "Trail", "trl", e.handle)
			: e.group == 14 ? path_of(14, "EffectGroup", "efg", e.handle)
				: e.attach == 1 ? path_of(27, "Particle", "prt", e.handle)
				: e.attach == 2 ? path_of(d3::LIGHT_GROUP, "Light", "lit", e.handle)
				: e.attach == 3 && e.group == 40 ? path_of(40, "Sound", "snd", e.handle)
				: e.attach == 5 && e.group == d3::AMBIENT_GROUP ? path_of(d3::AMBIENT_GROUP, "AmbientSound", "ams", e.handle)
				: e.attach == 6 && e.group == 17 ? path_of(17, "Explosion", "xpl", e.handle)
				: e.attach == 11 && e.group == 38 ? path_of(38, "Shakes", "shk", e.handle)
				: e.trigger == 4 && e.group == 45 ? path_of(45, "Trail", "trl", e.handle) : std::string());
		d["group"] = e.group;
		d["handle"] = e.handle;
		d["hardpoint"] = int64_t(e.hardpoint);
		d["hardpoint2"] = int64_t(e.hardpoint2);
		d["look"] = int64_t(e.look);
		d["anim"] = e.anim_tag;
		d["delay"] = e.delay;
		d["delay_delta"] = e.delay_delta;
		d["trigger_flags"] = int64_t(e.trigger_flags);
		d["ignore_owner_scale"] = e.ignore_owner_scale;
		d["ignore_owner_alpha"] = e.ignore_owner_alpha;
		d["fade_time"] = e.fade_time;
		event_fields(e, d);
		d["actor_life"] = e.actor_life / 60.0;
		d["scale"] = e.scale;
		d["particle_scalar"] = e.use_particle_scalar ? e.particle_scalar : 1.0f;
		if (e.trigger == 32) {
			d["flash"] = flash_array(e);
		}
		events.push_back(d);
	}
	out["events"] = events;
	out["cylinder_base"] = Vector3(links.cylinder_base[0], links.cylinder_base[1], links.cylinder_base[2]);
	out["cylinder_height"] = links.cylinder_height;
	out["cylinder_radius"] = links.cylinder_radius;
	out["collision_kind"] = int64_t(links.collision_kind);  // what it is to a mover, and what it may not overlap
	out["collision_stops"] = int64_t(links.collision_stops);
	out["box_min"] = Vector3(links.box_min[0], links.box_min[1], links.box_min[2]);
	out["box_extent"] = Vector3(links.box_extent[0], links.box_extent[1], links.box_extent[2]);
	Array looks;
	for (const auto &look : links.looks) {
		Dictionary d;
		d["hash"] = int64_t(look.first);
		d["weight"] = look.second;
		looks.push_back(d);
	}
	out["looks"] = looks;
	Array animations;
	Dictionary sno_tags;  // tag -> SNO handle (e.g. sounds, group 40)
	for (const auto &t : links.sno_tags) {
		sno_tags[int64_t(t.first)] = t.second;
	}
	out["sno_tags"] = sno_tags;
	Dictionary tags;  // tag -> int or float (the other records of the actor's tag map)
	for (const auto &t : links.int_tags) {
		tags[int64_t(t.first)] = t.second;
	}
	for (const auto &t : links.float_tags) {
		tags[int64_t(t.first)] = t.second;
	}
	out["tags"] = tags;
	out["flags"] = int64_t(links.flags);
	out["scale_min"] = links.scale_min;
	out["scale_delta"] = links.scale_delta;
	Array inv_images;  // per hero class: [male, female] inventory image hashes (female 0: the same)
	for (const auto &pair : links.inv_images) {
		Array p;
		p.push_back(int64_t(pair[0]));
		p.push_back(int64_t(pair[1]));
		inv_images.push_back(p);
	}
	out["inv_images"] = inv_images;
	std::vector<int32_t> seen_sets, seen_anims;
	int32_t handle = links.anim_set;
	while (handle != -1 && std::find(seen_sets.begin(), seen_sets.end(), handle) == seen_sets.end()) {
		seen_sets.push_back(handle);
		std::string path = path_of(GROUP_ANIM_SET, "AnimSet", "ans", handle);
		d3::AnimSetFile set;
		if (path.empty() || !read_bytes(path, bytes) ||
				!d3::parse_anim_set(bytes.data(), bytes.size(), folder_->build(), set, &message)) {
			break;
		}
		auto add = [&](const std::vector<d3::AnimTag> &map, const String &map_name) {
			for (const d3::AnimTag &t : map) {
				if (t.type != 2 || t.value == -1 ||
						std::find(seen_anims.begin(), seen_anims.end(), t.value) != seen_anims.end()) {
					continue;
				}
				seen_anims.push_back(t.value);
				Dictionary d;
				d["name"] = from_latin1(path_of(GROUP_ANIM, "Anim", "ani", t.value));
				d["handle"] = t.value;
				d["tag"] = int64_t(t.tag);
				d["map"] = map_name;
				d["anim_set"] = from_latin1(path);
				animations.push_back(d);
			}
		};
		add(set.default_map, "default");
		for (size_t i = 0; i < set.weapons.size(); i++) {
			add(set.weapons[i], "weapon" + String::num_int64(int64_t(i)));
		}
		handle = set.parent;
	}
	out["animations"] = animations;
	error_ = "";
	return out;
}

PackedStringArray D3Game::appearance_actors(const String &name) {
	PackedStringArray out;
	if (!folder_) {
		error_ = "no game folder is open";
		return out;
	}
	if (!actors_read_) {
		actors_read_ = true;
		std::vector<uint8_t> bytes;
		std::string message;
		for (const std::string &actor : folder_->list("actor\\*.acr")) {
			std::string bare = actor.substr(0, actor.find('|'));
			d3::ActorLinks links;
			if (!folder_->read(bare, bytes, &message) ||
					!d3::parse_actor_links(bytes.data(), bytes.size(), folder_->build(), links, &message)) {
				continue;
			}
			std::string app = path_of(GROUP_APPEARANCE, "Appearance", "app", links.appearance);
			if (!app.empty()) {
				std::vector<std::string> &list = actors_by_app_[d3::lower_ascii(app)];
				if (std::find(list.begin(), list.end(), bare) == list.end()) {
					list.push_back(bare);
				}
			}
		}
	}
	auto found = actors_by_app_.find(d3::lower_ascii(to_latin1(name)));
	if (found != actors_by_app_.end()) {
		for (const std::string &actor : found->second) {
			out.push_back(from_latin1(actor));
		}
	}
	error_ = "";
	return out;
}

bool D3Game::read_ani(const String &name, d3::AniFile &ani) {
	std::string path = to_latin1(name);
	std::vector<uint8_t> bytes, can;
	if (!read_bytes(path, bytes)) {
		return false;
	}
	bool has_can = false;
	if (folder_->build() != "switch") {  // Anim\<stem>\0000.can beside Anim\<stem>.ani
		size_t dot = path.rfind('.');
		std::string can_path = path.substr(0, dot) + "\\0000.can";
		std::string ignored;
		has_can = folder_->read(can_path, can, &ignored);
	}
	std::string message;
	if (!d3::parse_ani(bytes.data(), bytes.size(), folder_->build(), has_can ? can.data() : nullptr, can.size(), ani,
				&message)) {
		error_ = from_latin1(message);
		return false;
	}
	error_ = "";
	return true;
}

// Leads the bones' poses `amount` of the way toward `anim`'s at `time` (viewer/flinch_layer.gd): each track's bone
// (-1: none) by its own weight. Rotations and positions only.
void D3Game::overlay_pose(Skeleton3D *skeleton, const Ref<Animation> &anim, const PackedInt32Array &bones,
		const PackedFloat32Array &weights, double time, double amount) {
	if (skeleton == nullptr || anim.is_null()) {
		return;
	}
	int tracks = std::min({ anim->get_track_count(), int(bones.size()), int(weights.size()) });
	int count = skeleton->get_bone_count();
	for (int t = 0; t < tracks; t++) {
		double share = amount * weights[t];
		if (bones[t] < 0 || bones[t] >= count || share <= 0.0) {
			continue;
		}
		Animation::TrackType kind = anim->track_get_type(t);
		if (kind == Animation::TYPE_ROTATION_3D) {
			Quaternion to = anim->rotation_track_interpolate(t, time);
			skeleton->set_bone_pose_rotation(bones[t], skeleton->get_bone_pose_rotation(bones[t]).slerp(to, share));
		} else if (kind == Animation::TYPE_POSITION_3D) {
			Vector3 to = anim->position_track_interpolate(t, time);
			skeleton->set_bone_pose_position(bones[t], skeleton->get_bone_pose_position(bones[t]).lerp(to, share));
		}
	}
}

Array D3Game::animation_info(const String &ani_name) {
	Array out;
	d3::AniFile ani;
	if (!read_ani(ani_name, ani)) {
		return out;
	}
	for (const d3::AniPermutation &p : ani.permutations) {
		Dictionary d;
		d["name"] = from_latin1(p.name);
		d["fps"] = p.fps();
		d["keyframes"] = int64_t(p.keyframes);
		d["has_data"] = p.has_data;
		// at the authored speed, in seconds: the hit moments (contact keyframes; none negative) and the
		// earliest interrupt (-1: none); a play's speed range
		PackedFloat32Array contacts;
		for (float k : p.contact_keyframes) {
			if (k >= 0 && p.fps() > 0) {
				contacts.push_back(float(k / p.fps()));
			}
		}
		d["contacts"] = contacts;
		// the same by index (contact keyframe 0..3, the power's Contact0..3; -1: none at that index)
		PackedFloat32Array contact_slots;
		for (float k : p.contact_keyframes) {
			contact_slots.push_back(k >= 0 && p.fps() > 0 ? float(k / p.fps()) : -1.0f);
		}
		d["contact_slots"] = contact_slots;
		if (p.blend_weights.size() == 2 * p.track_hashes.size() && !p.track_hashes.empty()) {
			Dictionary by_bone;  // bone name's hash -> its weights in the trees' two sets
			for (size_t i = 0; i < p.track_hashes.size(); i++) {
				by_bone[int64_t(p.track_hashes[i])] = Vector2(p.blend_weights[2 * i], p.blend_weights[2 * i + 1]);
			}
			d["bone_weights"] = by_bone;
		}
		d["interrupt"] = p.earliest_interrupt >= 0 && p.fps() > 0 ? p.earliest_interrupt / p.fps() : -1.0;
		d["ragdoll_velocity"] = p.ragdoll_velocity;  // a ragdoll's start: bone speed and momentum factors
		d["ragdoll_momentum"] = p.ragdoll_momentum;
		d["weight"] = int64_t(p.weight);  // its share of the file's plays (dwWeight; all 0: the first)
		d["playback"] = int64_t(ani.playback_mode);  // ePlaybackMode: 0 once, 2 loop
		d["blend_time"] = p.blend_time / 60.0;  // seconds of cross-fade into it, and from its file's others
		d["from_blend_time"] = p.from_blend_time / 60.0;
		d["speed_min"] = p.speed_min;
		d["speed_delta"] = p.speed_delta;
		// per tick (60 a second): the root motion an in-place animation stands for (d3sno export W19-5)
		PackedVector3Array off;
		bool moved = false;
		for (size_t k = 0; k + 2 < p.nonlinear.size(); k += 3) {
			off.push_back(Vector3(p.nonlinear[k], p.nonlinear[k + 1], p.nonlinear[k + 2]));
			moved = moved || off[off.size() - 1].length() > 0.01f;
		}
		if (moved) {
			d["nonlinear"] = off;
		}
		d["average_velocity"] = Vector3(p.average_velocity[0], p.average_velocity[1], p.average_velocity[2]);
		// the keyed attachments: {time (seconds), trigger, attach, group, file (a sound's, a particle
		// system's, an effect group's, an explosion's or a shake's path, else ""), footstep}
		Array events;
		for (const d3::AniEvent &e : p.events) {
			Dictionary ev;
			ev["time"] = p.fps() > 0 ? e.keyframe / p.fps() : 0.0;
			ev["trigger"] = e.trigger;
			ev["attach"] = e.attach;
			ev["group"] = e.group;
			ev["file"] = from_latin1(e.attach == 3 && e.group == 40 ? path_of(40, "Sound", "snd", e.handle)
					: e.group == 14 ? path_of(14, "EffectGroup", "efg", e.handle)
					: e.attach == 0 && e.group == 1 ? path_of(1, "Actor", "acr", e.handle)
					: e.attach == 1 ? path_of(27, "Particle", "prt", e.handle)
					: e.attach == 2 ? path_of(d3::LIGHT_GROUP, "Light", "lit", e.handle)
					: e.attach == 5 && e.group == d3::AMBIENT_GROUP ? path_of(d3::AMBIENT_GROUP, "AmbientSound", "ams", e.handle)
					: e.attach == 6 && e.group == 17 ? path_of(17, "Explosion", "xpl", e.handle)
					: e.attach == 11 && e.group == 38 ? path_of(38, "Shakes", "shk", e.handle)
				: e.trigger == 4 && e.group == 45 ? path_of(45, "Trail", "trl", e.handle) : std::string());
			ev["footstep"] = e.footstep;
			ev["chance"] = e.chance;  // 0..1, from the chance byte
			ev["chance_byte"] = int64_t(e.chance_byte);
			// its delay (ticks of 1/60 s in the file): a random whole tick count in [min, min + delta]
			ev["delay_min"] = e.delay_min / 60.0;
			ev["delay_delta"] = e.delay_delta / 60.0;
			ev["look"] = int64_t(e.look);
			ev["particle_scalar"] = e.particle_scalar;
			ev["hardpoint"] = int64_t(e.hardpoint);
			ev["hardpoint2"] = int64_t(e.hardpoint2);
			ev["scale"] = e.scale;
			ev["trigger_flags"] = int64_t(e.trigger_flags);
			ev["ignore_owner_scale"] = e.ignore_owner_scale;
			ev["actor_life"] = e.actor_life / 60.0;
			if (e.trigger == 32) {
				d3::ActorEvent f;
				f.flash_add = e.flash_add;
				f.flash_add_ticks = e.flash_add_ticks;
				f.flash_mul = e.flash_mul;
				f.flash_mul_ticks = e.flash_mul_ticks;
				ev["flash"] = flash_array(f);
			}
			events.push_back(ev);
		}
		d["events"] = events;
		out.push_back(d);
	}
	return out;
}

PackedByteArray D3Game::animation_glb(const String &ani_name, const String &app_name) {
	PackedByteArray out;
	d3::AniFile ani;
	d3::Appearance app;
	if (!read_ani(ani_name, ani) || !read_appearance(app_name, app)) {
		return out;
	}
	bool any = false;
	for (const d3::AniPermutation &p : ani.permutations) {
		any = any || p.has_data;
	}
	if (!any) {
		error_ = folder_->build() == "switch" ? "no permutation holds animation data" : "the animation data (.can) is missing";
		return out;
	}
	std::string message;
	std::vector<uint8_t> glb = d3::animation_glb(app, ani, &message);
	if (glb.empty()) {
		error_ = from_latin1(message);
		return out;
	}
	out.resize(int64_t(glb.size()));
	memcpy(out.ptrw(), glb.data(), glb.size());
	error_ = "";
	return out;
}

// One marker set (.mrk, d3sno's MarkerSetDefinition) in its own space: its markers as world_info's
// (type, group, handle, actor, position, rotation, scale, hash, links, tags and a portal's way), its
// no-spawn circles [x, y, radius], its bounds, flags and label (-1: always active). An adventure places
// it (.adv snoMarkerSet).
Dictionary D3Game::marker_set_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> data;
	if (!read_bytes(to_latin1(name), data)) {
		return out;
	}
	d3::MarkerSet set;
	std::string message;
	if (!d3::parse_marker_set(data.data(), data.size(), folder_->build(), set, &message)) {
		error_ = from_latin1(message);
		return out;
	}
	Array markers;
	for (const d3::Marker &m : set.markers) {
		Dictionary d;
		d["type"] = int64_t(m.type);
		d["group"] = m.group;
		d["handle"] = m.handle;
		d["actor"] = from_latin1(m.type == d3::MARKER_ACTOR && m.group == int32_t(GROUP_ACTOR) ?
				path_of(GROUP_ACTOR, "Actor", "acr", m.handle) : std::string());
		if (m.type == d3::MARKER_LIGHT && m.group == d3::LIGHT_GROUP) {
			d["light"] = from_latin1(path_of(d3::LIGHT_GROUP, "Light", "lit", m.handle));
		}
		d["position"] = Vector3(m.position[0], m.position[1], m.position[2]);
		d["rotation"] = Quaternion(m.rotation[0], m.rotation[1], m.rotation[2], m.rotation[3]);
		d["scale"] = m.scale();
		d["hash"] = int64_t(int32_t(m.name_hash));
		Array links;
		for (const auto &link : m.links) {
			links.push_back(Array::make(int64_t(int32_t(link.first)), int64_t(int32_t(link.second))));
		}
		d["links"] = links;
		Dictionary tags;
		for (const d3::TagRecord &t : m.tags) {
			tags[int64_t(t.tag)] = t.type == 1 ? Variant(t.as_float()) : Variant(int64_t(t.value));
			switch (t.tag) {
				case 0x80a02: d["dest_world"] = from_latin1(path_of(48, "Worlds", "wrl", t.value)); break;
				case 0x80a05: d["dest_area"] = from_latin1(path_of(22, "LevelArea", "lvl", t.value)); break;
				case 0x80a03: d["entrance"] = int64_t(t.value); break;
				case 0x80a04: d["dest_entrance"] = int64_t(t.value); break;
				default: break;
			}
		}
		d["tags"] = tags;
		markers.push_back(d);
	}
	Array circles;
	for (const std::vector<float> &c : set.circles) {
		circles.push_back(Vector3(c.size() > 0 ? c[0] : 0.0f, c.size() > 1 ? c[1] : 0.0f, c.size() > 2 ? c[2] : 0.0f));
	}
	out["markers"] = markers;
	out["no_spawn"] = circles;
	out["centre"] = Vector3(set.bounds.centre[0], set.bounds.centre[1], set.bounds.centre[2]);
	out["half_extent"] = Vector3(set.bounds.half_extent[0], set.bounds.half_extent[1], set.bounds.half_extent[2]);
	out["flags"] = int64_t(set.flags);
	out["label"] = set.label;
	error_ = "";
	return out;
}


static d3::LabelGame label_game(const Dictionary &d) {
	d3::LabelGame out;
	out.seed = uint32_t(int64_t(d.get("seed", 0)));
	out.open_world = bool(d.get("open_world", false));
	out.attempts = int(d.get("attempts", 4));
	for (const char *key : { "required", "elsewhere" }) {
		Array list = d.get(key, Array());
		for (int64_t i = 0; i < list.size(); i++) {
			(key[0] == 'r' ? out.required : out.elsewhere).insert(int32_t(int64_t(list[i])));
		}
	}
	Array scenes = d.get("scenes", Array());  // [[scene handle, label or -1]]
	for (int64_t i = 0; i < scenes.size(); i++) {
		Array pair = scenes[i];
		if (pair.size() == 2) {
			out.scenes.push_back({ int32_t(int64_t(pair[0])), int32_t(int64_t(pair[1])) });
		}
	}
	return out;
}

static Array scene_label_lists(const d3::SceneLabels &on) {
	Array out;
	for (const std::set<int32_t> &labels : on) {
		PackedInt32Array list;
		for (int32_t l : labels) {
			list.push_back(l);
		}
		out.push_back(list);
	}
	return out;
}

// d3::run_label_rules by itself: `rules` as world_info's "label_rules", `potential` the labels of each
// scene's marker sets, `places` the scenes', `game` {"seed", "open_world", "required", "elsewhere",
// "attempts"}. The labels on in each scene, and after them whether the last attempt failed.
Array D3Game::run_label_rules(const Array &rules, const Array &potential, const PackedVector2Array &places,
		const Dictionary &game) {
	std::vector<d3::LabelRule> list;
	for (int64_t i = 0; i < rules.size(); i++) {
		Dictionary d = rules[i];
		d3::LabelRule r;
		r.condition = int32_t(int64_t(d.get("condition", 0)));
		r.condition_flags = int32_t(int64_t(d.get("flags", 0)));
		Array params = d.get("params", Array());
		for (int64_t k = 0; k < params.size() && k < 4; k++) {
			r.params[k] = int32_t(int64_t(params[k]));
		}
		r.choose = int32_t(int64_t(d.get("choose", -1)));
		Array entries = d.get("entries", Array());
		for (int64_t k = 0; k < entries.size(); k++) {
			Dictionary e = entries[k];
			r.entries.push_back({ int32_t(int64_t(e.get("label", -1))), int32_t(int64_t(e.get("flags", 0))),
					float(double(e.get("weight", 1.0))), int32_t(int64_t(e.get("count_min", 1))),
					int32_t(int64_t(e.get("count_max", 1))) });
		}
		list.push_back(r);
	}
	std::vector<std::vector<int32_t>> labels;
	std::vector<std::pair<double, double>> at;
	for (int64_t i = 0; i < potential.size(); i++) {
		Array of = potential[i];
		labels.emplace_back();
		for (int64_t k = 0; k < of.size(); k++) {
			labels.back().push_back(int32_t(int64_t(of[k])));
		}
		Vector2 p = i < places.size() ? places[i] : Vector2();
		at.emplace_back(p.x, p.y);
	}
	bool failed = false;
	Array out = scene_label_lists(d3::run_label_rules(list, labels, at, label_game(game), failed));
	out.push_back(failed);
	return out;
}

// `labels` ({"seed", "open_world", "required", "elsewhere", "attempts"}): the game the world's label
// rules are run for; the labelled marker sets they leave off are left out. Empty: every set is made, the
// labelled ones conditional.
namespace {

template <class T>
struct ReadJob {
	uint32_t handle;
	std::string path;
	bool read = false, parsed = false;
	T made{};
};

// The jobs' files read and parsed on several threads (a town's scenes and marker sets: some 700 ms on one).
// Each thread writes only the jobs it took.
template <class T, class Parse>
void read_side_by_side(const d3::GameFolder &folder, std::vector<ReadJob<T>> &jobs, const Parse &parse) {
	std::atomic<size_t> next{ 0 };
	auto work = [&]() {
		std::vector<uint8_t> bytes;
		std::string why;
		for (size_t i = next++; i < jobs.size(); i = next++) {
			ReadJob<T> &j = jobs[i];
			j.read = folder.read(j.path, bytes, &why);
			j.parsed = j.read && parse(bytes, j.made);
		}
	};
	const size_t most = std::min<size_t>(jobs.size() / 8, std::max(1u, std::thread::hardware_concurrency() / 2));
	std::vector<std::thread> threads;
	for (size_t i = 1; i < std::min<size_t>(most, 8); i++) {
		try {
			threads.emplace_back(work);
		} catch (const std::system_error &) {
			break;  // no more threads to be had: those started and this one read them all
		}
	}
	work();
	for (std::thread &t : threads) {
		t.join();
	}
}

}  // namespace

Dictionary D3Game::world_info(const String &name, const Array &placed, const Dictionary &labels) {
	Dictionary out;
	std::vector<uint8_t> data;
	if (!read_bytes(to_latin1(name), data)) {
		return out;
	}
	const std::string build = folder_->build();
	d3::WorldFile world;
	std::string message;
	if (!d3::parse_world(data.data(), data.size(), build, world, &message)) {
		error_ = from_latin1(message);
		return out;
	}
	if (!placed.is_empty()) {  // a generated world's scenes as the caller laid them out:
		std::vector<d3::SceneEntry> list;  // [{"handle", "position" (minimum corner), "area"}]
		for (int64_t i = 0; i < placed.size(); i++) {
			Dictionary p = placed[i];
			d3::SceneEntry e;
			e.handle = uint32_t(int64_t(p.get("handle", 0)));
			Vector3 at = p.get("position", Vector3());
			e.position[0] = at.x;
			e.position[1] = at.y;
			e.position[2] = at.z;
			e.level_areas[0] = int32_t(int64_t(p.get("area", 0)));
			list.push_back(e);
		}
		world.scene_lists.assign(1, list);
	}
	int64_t unread = 0;  // scenes and sets named by the index that do not parse
	std::map<uint32_t, d3::SceneInfo> scenes;
	std::map<uint32_t, std::string> scene_paths;
	std::map<uint32_t, d3::MarkerSet> sets;
	std::set<uint32_t> tried_scenes, tried_sets;
	auto load_scenes = [&]() {  // the scenes of the entries and their marker sets, each read once
		std::vector<ReadJob<d3::SceneInfo>> files;
		for (const d3::SceneEntry &e : world.scene_entries()) {
			std::string path = path_of(d3::SCENE_GROUP, "Scene", "scn", int32_t(e.handle));
			if (tried_scenes.insert(e.handle).second && !path.empty()) {
				files.push_back({ e.handle, path });
			}
		}
		read_side_by_side(*folder_, files, [&](const std::vector<uint8_t> &bytes, d3::SceneInfo &info) {
			std::string why;
			return d3::parse_scene_info(bytes.data(), bytes.size(), build, info, &why);
		});
		for (ReadJob<d3::SceneInfo> &f : files) {
			if (f.parsed) {
				scenes[f.handle] = std::move(f.made);
				scene_paths[f.handle] = f.path;
			} else if (f.read) {
				unread++;
			}
		}
		std::vector<uint32_t> wanted(world.marker_sets);
		for (const auto &s : scenes) {
			wanted.insert(wanted.end(), s.second.marker_sets.begin(), s.second.marker_sets.end());
		}
		std::vector<ReadJob<d3::MarkerSet>> marks;
		for (uint32_t h : wanted) {
			std::string path = path_of(d3::MARKER_SET_GROUP, "MarkerSet", "mrk", int32_t(h));
			if (tried_sets.insert(h).second && !path.empty()) {
				marks.push_back({ h, path });
			}
		}
		read_side_by_side(*folder_, marks, [&](const std::vector<uint8_t> &bytes, d3::MarkerSet &set) {
			std::string why;
			return d3::parse_marker_set(bytes.data(), bytes.size(), build, set, &why);
		});
		for (ReadJob<d3::MarkerSet> &f : marks) {
			if (f.parsed) {
				sets[f.handle] = std::move(f.made);
			} else if (f.read) {
				unread++;
			}
		}
	};
	load_scenes();
	d3::WorldLayout layout = d3::lay_out_world(world, scenes, sets);
	// the label rules, before the sub-scenes are filled: which labelled marker sets each scene has
	d3::SceneLabels on;
	const bool ruled = !labels.is_empty() && (world.label_rules_read || !world.has_server);  // (unread: every set stays)
	if (ruled) {
		std::vector<std::vector<int32_t>> potential;
		std::vector<std::pair<double, double>> places;
		for (const d3::SceneEntry &e : world.scene_entries()) {
			potential.emplace_back();
			places.emplace_back(e.position[0], e.position[1]);
			// a generated world's cap (dungeon.gd: a dead end nobody walks into) takes no label: a waypoint or an
			// event there could not be reached
			const size_t at = potential.size() - 1;
			if (at < size_t(placed.size()) && bool(Dictionary(placed[int64_t(at)]).get("cap", false))) {
				continue;
			}
			auto info = scenes.find(e.handle);
			for (uint32_t h : info == scenes.end() ? std::vector<uint32_t>() : info->second.marker_sets) {
				auto set = sets.find(h);
				if (set != sets.end() && !set->second.always_active()) {
					potential.back().push_back(set->second.label);
				}
			}
		}
		bool failed = false;
		on = d3::run_label_rules(world.label_rules, potential, places, label_game(labels), failed);
		out["labels_failed"] = failed;
	}
	// the sub-scene slots filled from the world's scene clusters (d3sno's fill_sub_scenes, D3_opis 72),
	// with the game's seed (none given: the world's own) and its mode's condition (story, open world): the filled scenes are laid out as the
	// world's others, their chosen labelled marker set on
	std::vector<d3::SubSceneFill> fills;
	if (placed.is_empty() && !world.clusters.empty() && layout.sub_scene_slots > 0) {
		std::vector<int32_t> conditions;
		uint32_t mode = 0;
		const d3::LabelGame game = label_game(labels);
		if (folder_->sno_handle(51, game.open_world ? "GameIsOpenWorld" : "GameIsStoryMode", mode)) {
			conditions.push_back(int32_t(mode));
		}
		fills = d3::fill_sub_scenes(world, layout, ruled ? game.seed : uint32_t(world.seed), conditions, game.scenes);
		if (!fills.empty()) {
			std::vector<d3::SceneEntry> list;
			for (const d3::SubSceneFill &f : fills) {
				list.push_back(f.entry);
			}
			world.scene_lists.push_back(list);
			load_scenes();
			if (ruled) {  // a filled scene has its parent's labels and its own
				for (const d3::SubSceneFill &f : fills) {
					std::set<int32_t> mine = f.parent < on.size() ? on[f.parent] : std::set<int32_t>();
					if (f.label != -1) {
						mine.insert(f.label);
					}
					on.push_back(mine);
				}
			} else {
				layout = d3::lay_out_world(world, scenes, sets);
			}
			for (d3::PlacedMarker &p : layout.markers) {
				for (const d3::SubSceneFill &f : fills) {
					if (p.in_scene && p.conditional && f.label != -1 && p.label == f.label && p.scene.handle == f.entry.handle
							&& p.scene.position[0] == f.entry.position[0] && p.scene.position[1] == f.entry.position[1]) {
						p.conditional = false;
					}
				}
			}
		}
	}
	if (ruled) {
		const size_t slots = layout.sub_scene_slots;  // (every slot counted, those of the sets left out too)
		layout = d3::lay_out_world(world, scenes, sets, &on);
		layout.sub_scene_slots = slots;
		PackedInt32Array list;  // the labels on somewhere in the world
		std::set<int32_t> all;
		for (const std::set<int32_t> &s : on) {
			all.insert(s.begin(), s.end());
		}
		for (int32_t l : all) {
			list.push_back(l);
		}
		out["labels"] = list;
	}
	Array scene_list;
	std::vector<d3::SceneEntry> entries = world.scene_entries();
	size_t entry_index = 0;
	for (const d3::SceneEntry &e : entries) {
		const size_t at = entry_index++;
		Dictionary d;
		auto info = scenes.find(e.handle);
		d["scene"] = from_latin1(scene_paths.count(e.handle) ? scene_paths[e.handle] : std::string());
		d["appearance"] = from_latin1(info == scenes.end() ? std::string() :
				path_of(GROUP_APPEARANCE, "Appearance", "app", info->second.appearance));
		d["position"] = Vector3(e.position[0], e.position[1], e.position[2]);
		d["rotation"] = Quaternion(e.rotation[0], e.rotation[1], e.rotation[2], e.rotation[3]);
		Array areas;  // the scene's level areas (LevelArea files), unset ones left out
		for (int32_t area : e.level_areas) {
			std::string path = area > 0 ? path_of(22, "LevelArea", "lvl", area) : std::string();
			if (!path.empty()) {
				areas.push_back(from_latin1(path));
			}
		}
		d["level_areas"] = areas;
		Array slots;  // the same by slot (0..3, "" unset): a navigation square's level area bits name one (braki2 129)
		for (int32_t area : e.level_areas) {
			slots.push_back(from_latin1(area > 0 ? path_of(22, "LevelArea", "lvl", area) : std::string()));
		}
		d["level_area_slots"] = slots;
		// the scene's own music and ambience ("" unset: the world's play)
		d["music"] = from_latin1(e.music > 0 ? path_of(d3::MUSIC_GROUP, "Music", "mus", e.music) : std::string());
		d["ambient"] = from_latin1(e.ambient > 0 ? path_of(d3::AMBIENT_GROUP, "AmbientSound", "ams", e.ambient) : std::string());
		d["reverb"] = from_latin1(e.reverb > 0 ? path_of(d3::REVERB_GROUP, "Reverb", "rev", e.reverb) : std::string());
		if (info != scenes.end()) {
			const d3::Bounds &b = info->second.bounds;
			d["centre"] = Vector3(b.centre[0], b.centre[1], b.centre[2]);
			d["half_extent"] = Vector3(b.half_extent[0], b.half_extent[1], b.half_extent[2]);
			d["collision"] = from_latin1(path_of(d3::COLLISION_GROUP, "PhysMesh", "phm", info->second.collision_mesh));
			d["dist_nodes"] = PackedInt32Array({ info->second.dist_nodes[0], info->second.dist_nodes[1],
					info->second.dist_nodes[2], info->second.dist_nodes[3] });  // braki2 130
			// its XP density multiplier (flXPDensityMultiplier, Switch 0x208; 1 where not read; braki2 131)
			d["xp_density"] = info->second.has_xp_density ? info->second.xp_density : 1.0f;
			// its "disable distribution spawning" flag (dwFlags bit 1, braki2 229)
			d["no_distribution"] = (info->second.flags & 2u) != 0;
			d["no_los"] = (info->second.flags & 1u) != 0;  // "disable LOS": nothing hidden by sight (braki2 410)
		}
		// its no-spawn circles (x, y, radius; scene space): those of its marker sets that are always
		// active (label -1) or whose label the rules or its sub-scene fill switched on (braki2 129)
		Array circles;
		if (info != scenes.end()) {
			int32_t filled = -1;
			for (const d3::SubSceneFill &f : fills) {
				if (f.label != -1 && f.entry.handle == e.handle && f.entry.position[0] == e.position[0]
						&& f.entry.position[1] == e.position[1]) {
					filled = f.label;
				}
			}
			for (uint32_t h : info->second.marker_sets) {
				auto set = sets.find(h);
				if (set == sets.end() || !(set->second.always_active() || (filled != -1 && set->second.label == filled)
						|| (at < on.size() && on[at].count(set->second.label) > 0))) {
					continue;
				}
				for (const std::vector<float> &c : set->second.circles) {
					circles.push_back(Vector3(c.size() > 0 ? c[0] : 0.0f, c.size() > 1 ? c[1] : 0.0f, c.size() > 2 ? c[2] : 0.0f));
				}
			}
		}
		d["no_spawn"] = circles;
		scene_list.push_back(d);
	}
	std::map<int32_t, std::string> actor_paths, light_paths;
	Array markers;
	for (const d3::PlacedMarker &p : layout.markers) {
		Dictionary d;
		d["type"] = int64_t(p.marker.type);
		d["group"] = p.marker.group;
		d["handle"] = p.marker.handle;
		std::string actor;
		if (p.marker.type == d3::MARKER_ACTOR && p.marker.group == int32_t(GROUP_ACTOR)) {
			auto found = actor_paths.find(p.marker.handle);
			if (found == actor_paths.end()) {
				found = actor_paths.emplace(p.marker.handle, path_of(GROUP_ACTOR, "Actor", "acr", p.marker.handle)).first;
			}
			actor = found->second;
		}
		d["actor"] = from_latin1(actor);
		if (p.marker.type == d3::MARKER_LIGHT && p.marker.group == d3::LIGHT_GROUP) {
			auto found = light_paths.find(p.marker.handle);
			if (found == light_paths.end()) {
				found = light_paths.emplace(p.marker.handle, path_of(d3::LIGHT_GROUP, "Light", "lit", p.marker.handle)).first;
			}
			d["light"] = from_latin1(found->second);
		}
		d["position"] = Vector3(real_t(p.position[0]), real_t(p.position[1]), real_t(p.position[2]));
		d["rotation"] = Quaternion(real_t(p.rotation[0]), real_t(p.rotation[1]), real_t(p.rotation[2]), real_t(p.rotation[3]));
		d["scale"] = p.marker.scale();
		d["conditional"] = p.conditional;
		d["label"] = p.label;  // its set's label (a GameBalance label's index; -1: always active)
		d["hash"] = int64_t(int32_t(p.marker.name_hash));  // signed, as the scripts' hashes
		Array links;  // d3sno Marker.ptMarkerLinks: [the linked marker's hash, the link's group hash]
		for (const auto &link : p.marker.links) {
			links.push_back(Array::make(int64_t(int32_t(link.first)), int64_t(int32_t(link.second))));
		}
		d["links"] = links;
		Dictionary tags;  // the marker's tags, tag -> value (floats as floats)
		for (const d3::TagRecord &t : p.marker.tags) {
			if (t.type == 1) {
				tags[int64_t(t.tag)] = t.as_float();
			} else {
				tags[int64_t(t.tag)] = int64_t(t.value);
			}
			switch (t.tag) {  // a portal's way: the world and level area it leads to, the entrances
				case 0x80a02: d["dest_world"] = from_latin1(path_of(48, "Worlds", "wrl", t.value)); break;
				case 0x80a05: d["dest_area"] = from_latin1(path_of(22, "LevelArea", "lvl", t.value)); break;
				case 0x80a03: d["entrance"] = int64_t(t.value); break;
				case 0x80a04: d["dest_entrance"] = int64_t(t.value); break;
				case 0x80100: d["quest_range"] = from_latin1(path_of(58, "QuestRange", "qsr", t.value)); break;
				default: break;
			}
		}
		d["tags"] = tags;
		// a portal that names no world but the one before its scene's or the one after (World To Choose
		// 2, 3; its own entrance number, when it has one, goes before the scene's)
		const int64_t choose = int64_t(tags.get(int64_t(0x80a01), int64_t(0)));
		if (p.in_scene && (choose == 2 || choose == 3) && String(d.get("dest_world", "")).is_empty()) {
			const int32_t *to = choose == 2 ? p.scene.previous : p.scene.next;
			const std::string world_to = to[0] > 0 ? path_of(48, "Worlds", "wrl", to[0]) : std::string();
			if (!world_to.empty()) {
				d["dest_world"] = from_latin1(world_to);
				d["dest_by_scene"] = true;
				if (int64_t(d.get("entrance", int64_t(-1))) < 0 && to[1] >= 0) {
					d["entrance"] = to[1];
				}
				if (String(d.get("dest_area", "")).is_empty() && to[2] > 0) {
					d["dest_area"] = from_latin1(path_of(22, "LevelArea", "lvl", to[2]));
				}
			}
		}
		int64_t scene_index = -1;
		if (p.in_scene) {
			for (size_t i = 0; i < entries.size(); i++) {
				if (entries[i].handle == p.scene.handle && entries[i].position[0] == p.scene.position[0] &&
						entries[i].position[1] == p.scene.position[1] && entries[i].position[2] == p.scene.position[2]) {
					scene_index = int64_t(i);
					break;
				}
			}
		}
		d["scene"] = scene_index;
		markers.push_back(d);
	}
	out["generated"] = int64_t(world.is_generated);
	out["sub_scene_slots"] = int64_t(layout.sub_scene_slots);  // the slots, the filled ones among them
	out["sub_scenes"] = int64_t(fills.size());
	out["generators"] = int64_t(world.generator_count);
	auto tag_dict = [](const std::vector<d3::TagRecord> &records) {
		Dictionary tags;
		for (const d3::TagRecord &t : records) {
			tags[int64_t(t.tag)] = t.type == 1 ? Variant(t.as_float()) : Variant(int64_t(t.value));
		}
		return tags;
	};
	Array drlg;  // d3sno 0.32: each generator's tiles, commands (with parents) and tags
	for (const d3::Generator &g : world.generators) {
		Array tiles;
		for (const d3::DrlgTile &t : g.tiles) {
			Dictionary d;
			d["exits"] = t.exits;
			d["tile_set"] = t.tile_set;
			d["scene"] = from_latin1(path_of(d3::SCENE_GROUP, "Scene", "scn", t.scene));
			d["handle"] = t.scene;
			d["weight"] = t.weight;
			d["tags"] = tag_dict(t.tags);
			d["custom"] = t.custom_kind;
			d["size"] = Vector2i(t.size_x, t.size_y);
			d["anchor"] = Vector2i(t.anchor[0], t.anchor[1]);
			Array cells;
			for (const d3::CustomCell &c : t.cells) {
				Dictionary cd;
				cd["enabled"] = c.enabled;
				cd["exits"] = c.tile_type;
				cd["tile_set"] = c.tile_set;
				cd["scene"] = from_latin1(path_of(d3::SCENE_GROUP, "Scene", "scn", c.scene));
				cd["handle"] = c.scene;
				cells.push_back(cd);
			}
			d["cells"] = cells;
			d["cluster"] = t.cluster_id;
			tiles.push_back(d);
		}
		Array commands;
		for (size_t i = 0; i < g.commands.size(); i++) {
			Dictionary d;
			d["name"] = from_latin1(g.commands[i].name);
			d["kind"] = g.commands[i].kind;
			d["tags"] = tag_dict(g.commands[i].tags);
			d["parent"] = i < g.parents.size() ? g.parents[i] : -1;
			commands.push_back(d);
		}
		Dictionary gd;
		gd["tiles"] = tiles;
		gd["commands"] = commands;
		gd["tags"] = tag_dict(g.tags);
		drlg.push_back(gd);
	}
	out["drlg"] = drlg;
	Array label_rules;  // which labelled marker sets are switched on (d3::LabelRule)
	for (const d3::LabelRule &r : world.label_rules) {
		Dictionary d;
		d["name"] = from_latin1(r.name);
		d["condition"] = r.condition;
		d["flags"] = r.condition_flags;
		d["params"] = Array::make(r.params[0], r.params[1], r.params[2], r.params[3]);
		d["choose"] = r.choose;
		Array list;
		for (const d3::LabelEntry &e : r.entries) {
			Dictionary ed;
			ed["label"] = e.label;
			ed["flags"] = e.flags;
			ed["weight"] = e.weight;
			ed["count_min"] = e.count_min;
			ed["count_max"] = e.count_max;
			list.push_back(ed);
		}
		d["entries"] = list;
		label_rules.push_back(d);
	}
	out["label_rules"] = label_rules;
	out["scenes"] = scene_list;
	out["markers"] = markers;
	out["music"] = from_latin1(path_of(d3::MUSIC_GROUP, "Music", "mus", world.music));
	out["ambient"] = from_latin1(path_of(d3::AMBIENT_GROUP, "AmbientSound", "ams", world.ambient));
	out["reverb"] = from_latin1(path_of(d3::REVERB_GROUP, "Reverb", "rev", world.reverb));
	out["irradiance"] = from_latin1(path_of(44, "Textures", "tex", world.irradiance));
	out["irradiance_dead"] = from_latin1(path_of(44, "Textures", "tex", world.irradiance_dead));
	out["sky_colour"] = Color((world.sky_colour & 0xFF) / 255.0f, ((world.sky_colour >> 8) & 0xFF) / 255.0f,
			((world.sky_colour >> 16) & 0xFF) / 255.0f);
	out["intro_music"] = from_latin1(path_of(d3::MUSIC_GROUP, "Music", "mus", world.intro_music));
	out["intro_cooldown"] = Vector2(world.intro_cooldown[0], world.intro_cooldown[1]);  // seconds
	out["weather"] = from_latin1(path_of(d3::WEATHER_GROUP, "Weather", "wth", world.weather));
	PackedStringArray weathers;
	for (int32_t h : world.weathers) {
		String file = from_latin1(path_of(d3::WEATHER_GROUP, "Weather", "wth", h));
		if (!file.is_empty()) {
			weathers.push_back(file);
		}
	}
	out["weathers"] = weathers;
	out["far_plane_cap"] = world.far_plane_cap;
	out["missing_scenes"] = int64_t(layout.missing_scenes.size());
	out["missing_sets"] = int64_t(layout.missing_marker_sets.size());
	out["unread"] = unread;
	error_ = "";
	return out;
}

Dictionary D3Game::scene_navigation(const String &name) {
	Dictionary out;
	std::vector<uint8_t> data, nav;
	const std::string path = to_latin1(name);
	if (!read_bytes(path, data)) {
		return out;
	}
	bool has_nav = false;
	if (folder_->build() != "switch") {  // Scene\<stem>\0000.nav beside Scene\<stem>.scn
		std::string ignored;
		has_nav = folder_->read(path.substr(0, path.rfind('.')) + "\\0000.nav", nav, &ignored);
	}
	d3::Navigation n;
	std::string message;
	if (!d3::parse_navigation(data.data(), data.size(), folder_->build(), has_nav ? nav.data() : nullptr, nav.size(), n,
				&message)) {
		error_ = from_latin1(message);
		return out;
	}
	const d3::NavHeader &h = n.header;
	PackedFloat32Array heights;
	PackedInt32Array flags;
	if (uint64_t(h.width) * h.height <= (1u << 24)) {
		heights.resize(int64_t(h.width) * h.height);
		flags.resize(int64_t(h.width) * h.height);
		for (uint32_t y = 0; y < h.height; y++) {
			for (uint32_t x = 0; x < h.width; x++) {
				float z = 0;
				uint32_t f = 0;
				bool edge = false;
				n.square(x, y, z, f, edge);
				heights.set(int64_t(y) * h.width + x, z);
				flags.set(int64_t(y) * h.width + x, int32_t(f));
			}
		}
	}
	PackedFloat32Array cells;
	PackedInt32Array cell_flags;
	for (const d3::NavCell &c : n.cells) {
		for (int k = 0; k < 3; k++) {
			cells.push_back(c.min[k]);
		}
		for (int k = 0; k < 3; k++) {
			cells.push_back(c.max[k]);
		}
		cell_flags.push_back(c.flags);
	}
	PackedStringArray warnings;
	for (const std::string &w : n.warnings) {
		warnings.push_back(from_latin1(w));
	}
	out["width"] = int64_t(h.width);
	out["height"] = int64_t(h.height);
	out["square"] = d3::SQUARE_SIZE;
	out["heights"] = heights;
	out["flags"] = flags;
	out["cells"] = cells;
	out["cell_flags"] = cell_flags;
	out["has_sections"] = n.has_sections;
	out["warnings"] = warnings;
	error_ = "";
	return out;
}

PackedVector3Array D3Game::collision_triangles(const String &name) {
	PackedVector3Array out;
	std::vector<uint8_t> data;
	if (!read_bytes(to_latin1(name), data)) {
		return out;
	}
	d3::CollisionFile c;
	std::string message;
	if (!d3::parse_collision(data.data(), data.size(), folder_->build(), c, &message)) {
		error_ = from_latin1(message);
		return out;
	}
	for (const d3::CollisionMesh &m : c.meshes) {
		for (const d3::CollisionTriangle &t : m.triangles) {
			for (int k = 0; k < 3; k++) {
				size_t v = size_t(t.vertices[k]);
				out.push_back(Vector3(real_t(m.position(v, 0)), real_t(m.position(v, 1)), real_t(m.position(v, 2))));
			}
		}
	}
	error_ = out.is_empty() ? String("no triangles") : String();
	return out;
}

// A material's textures by slot, each with its animation block (particles, ropes).
Array D3Game::texture_blocks(const std::vector<d3::ParticleTexture> &list) {
	Array textures;
	for (const auto &t : list) {
		Dictionary d;
		d["slot"] = t.slot;
		d["texture"] = from_latin1(t.texture == -1 || t.texture == 0 ? std::string() : path_of(44, "Textures", "tex", t.texture));
		d["has_block"] = t.has_block;
		d["mode"] = t.mode;
		d["uv_scale"] = Vector2(t.uv_scale[0], t.uv_scale[1]);
		d["uv_start"] = Vector2(t.uv_start[0], t.uv_start[1]);
		d["uv_random_start"] = Vector2(t.uv_random_start[0], t.uv_random_start[1]);
		d["uv_speed"] = Vector2(t.uv_speed[0], t.uv_speed[1]);
		d["uv_speed_random"] = Vector2(t.uv_speed_random[0], t.uv_speed_random[1]);
		d["uv_clamp"] = t.uv_clamp;
		d["rotation_start"] = t.rotation_start;
		d["rotation_speed"] = t.rotation_speed;
		d["rotation_speed_random"] = t.rotation_speed_random;
		d["start_frame"] = t.start_frame;
		d["start_frame_random"] = t.start_frame_random;
		d["frame_rate"] = t.frame_rate;
		d["frame_rate_random"] = t.frame_rate_random;
		d["frame_loop"] = t.frame_loop;
		d["game_clock"] = t.game_clock;
		d["rotate_about_centre"] = t.rotate_about_centre;
		d["frame_scale"] = t.frame_scale;
		textures.push_back(d);
	}
	return textures;
}

// A particle file (.prt) as d3sno's render view gives it (particle.read_particle): its fields, material
// (the shader map's name, whose tokens give the blend), textures (with the animation block's flipbook and
// scroll) and curves (by key: loop, distribution, scalar, nodes of [time, min, max], values converted to
// seconds and per second; vectors as Vector3, colours as Color). {} with get_error when it cannot be read.
Dictionary D3Game::particle_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> data;
	if (!read_bytes(to_latin1(name), data)) {
		return out;
	}
	d3::Particle p;
	std::string message;
	if (!d3::parse_particle(data.data(), data.size(), folder_->build(), p, &message)) {
		error_ = from_latin1(message);
		return out;
	}
	out["handle"] = p.handle;
	out["kind"] = p.kind;
	out["flags"] = int64_t(p.flags);
	out["infinite"] = bool(p.flags & 1);
	out["duration"] = p.duration;
	out["outro"] = p.outro;
	{
		Dictionary f;
		f["frequency"] = p.foliage[0];
		f["damping"] = p.foliage[1];
		f["max_offset"] = p.foliage[2];
		f["osc_wind"] = p.foliage[3];
		f["prevailing_wind"] = p.foliage[4];
		f["explosion"] = p.foliage[5];
		out["foliage"] = f;
	}
	out["prepump"] = p.prepump;
	std::string shm;
	out["shader_map"] = from_latin1(p.shader_map != -1 && p.shader_map != 0 && folder_->sno_name(36, uint32_t(p.shader_map), shm)
			? shm : std::string());
	out["shader_pass"] = shader_pass(p.shader_map);
	out["sort_priority"] = p.sort_priority;
	out["actor"] = from_latin1(p.actor == -1 || p.actor == 0 ? std::string() : path_of(1, "Actor", "acr", p.actor));
	out["emitter_type"] = p.emitter_type;
	out["emitter_sub_object_hash"] = int64_t(p.emitter_sub_object_hash);
	out["facing"] = p.facing;
	out["bounding_radius"] = p.bounding_radius;
	if ((p.kind == 2 || p.kind == 3 || p.kind == 9) && p.physics > 0) {
		out["physics"] = physics_info(from_latin1(path_of(28, "Physics", "phy", p.physics)));
	}
	out["events"] = p.events;
	out["max_systems"] = p.max_systems;
	Array told;
	for (const d3::EffectItem &it : p.event_items) {
		told.push_back(effect_item(it));
	}
	out["event_items"] = told;
	out["textures"] = texture_blocks(p.textures);
	Dictionary curves;
	for (const auto &c : p.curves) {
		Dictionary d;
		d["particle"] = c.particle;
		d["loop"] = Vector2(c.loop_start, c.loop_end);
		d["distribution"] = c.distribution;
		d["scalar_function"] = c.scalar_function;
		d["at_zero"] = c.at_zero;
		d["at_one"] = c.at_one;
		Array nodes;
		for (const auto &n : c.nodes) {
			auto value = [&](const float *v) -> Variant {
				if (c.width == 4) return Color(v[0], v[1], v[2], v[3]);
				if (c.width == 3) return Vector3(v[0], v[1], v[2]);
				return v[0];
			};
			Array node;
			node.push_back(n.time);
			node.push_back(value(n.min));
			node.push_back(value(n.max));
			nodes.push_back(node);
		}
		d["nodes"] = nodes;
		curves[String(c.key.c_str())] = d;
	}
	out["curves"] = curves;
	return out;
}

// A string list (.stl, "StringList\<name>.stl|<locale>" as list() names it): its texts by label
// hash (hash33 of the label), {} with get_error when it cannot be read.
Dictionary D3Game::string_list(const String &name) {
	Dictionary out;
	std::vector<uint8_t> data;
	if (!read_bytes(to_latin1(name), data)) {
		return out;
	}
	d3::StringList list;
	std::string message;
	if (!d3::parse_string_list(data.data(), data.size(), folder_->build(), list, &message)) {
		error_ = from_latin1(message);
		return out;
	}
	for (const auto &e : list.entries) {
		if (!out.has(int64_t(e.label_hash))) {
			out[int64_t(e.label_hash)] = String::utf8(e.text.c_str(), int64_t(e.text.size()));
		}
	}
	return out;
}

int64_t D3Game::hash33(const String &text) {
	return int64_t(d3::hash33(to_latin1(text)));
}

// A weather (.wth): its intensity curve, particles, sound, lightning and thunder, and its two sets of
// fog and sun parameters (not raining, raining); file names resolved, times in seconds.
// A lore entry (.lor): category, flags, reward level and tier, its conversation (text and voice) and
// its signature's label in LoreSignatures.stl (-1 none).
Dictionary D3Game::lore_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> data;
	if (!read_bytes(to_latin1(name), data)) {
		return out;
	}
	d3::Lore l;
	std::string message;
	if (!d3::parse_lore(data.data(), data.size(), folder_->build(), l, message)) {
		error_ = from_latin1(message);
		return out;
	}
	out["flags"] = int64_t(l.flags);
	out["category"] = l.category;
	out["xp_level"] = l.xp_level;
	out["xp_tier"] = l.xp_tier;
	out["conversation"] = from_latin1(l.conversation == -1 ? std::string() : path_of(12, "Conversation", "cnv", l.conversation));
	out["signature"] = l.signature == 0xFFFFFFFF ? int64_t(-1) : int64_t(l.signature);
	return out;
}

// A tutorial tip (.tut): flags, fade and recur times (seconds), showings until learned, arrow, offset.
Dictionary D3Game::tutorial_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> data;
	if (!read_bytes(to_latin1(name), data)) {
		return out;
	}
	d3::Tutorial t;
	std::string message;
	if (!d3::parse_tutorial(data.data(), data.size(), folder_->build(), t, message)) {
		error_ = from_latin1(message);
		return out;
	}
	out["flags"] = int64_t(t.flags);
	out["fade"] = t.fade_ticks / 60.0;
	out["recur"] = t.recur_ticks / 60.0;
	out["occurrences"] = t.occurrences;
	out["arrow"] = t.arrow;
	out["offset"] = Vector2i(t.offset_x, t.offset_y);
	return out;
}

// A camera (.obs, Observer): projection, field of view (radians), clip planes, orbit placement (yaw
// from +y towards +x, pitch above the horizon, distance, offsets), listener, follow springs, shake scale.
Dictionary D3Game::observer_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> data;
	if (!read_bytes(to_latin1(name), data)) {
		return out;
	}
	d3::Observer o;
	std::string message;
	if (!d3::parse_observer(data.data(), data.size(), folder_->build(), o, message)) {
		error_ = from_latin1(message);
		return out;
	}
	auto vec = [](const float *f) { return Vector3(f[0], f[1], f[2]); };
	out["orthographic"] = o.orthographic;
	out["ortho_height"] = o.ortho_height;
	out["fov"] = o.fov;
	out["z_far"] = o.z_far;
	out["z_near"] = o.z_near;
	out["max_vel_forward"] = o.max_vel_forward;
	out["yaw"] = o.yaw;
	out["pitch"] = o.pitch;
	out["distance"] = o.distance;
	out["camera_offset"] = vec(o.camera_offset);
	out["look_at_offset"] = vec(o.look_at_offset);
	out["mic_height"] = o.mic_height;
	out["mic_xy_offset"] = o.mic_xy_offset;
	out["mic_panning"] = o.mic_panning;
	out["rolloff"] = o.rolloff;
	out["min_speed"] = o.min_speed;
	out["max_speed"] = o.max_speed;
	out["spring_magnitude"] = o.spring_magnitude;
	out["spring_stiffness"] = o.spring_stiffness;
	out["zoom_speed"] = o.zoom_speed;
	out["orbit_duration"] = o.orbit_duration;
	out["shake_scale"] = vec(o.shake_scale);
	return out;
}

// A surface (.srf): its type (SurfaceType: 0 grass, 1 dirt, 2 stone, 7 water, 10 slime, 11 wood, 12
// carpet, 13 bone, 14 snow ...) and its particles: splash, ripple, at each footstep, footprint.
Dictionary D3Game::surface_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> data;
	if (!read_bytes(to_latin1(name), data)) {
		return out;
	}
	d3::Surface s;
	std::string message;
	if (!d3::parse_surface(data.data(), data.size(), folder_->build(), s, message)) {
		error_ = from_latin1(message);
		return out;
	}
	auto particle = [&](int32_t h) { return from_latin1(h == -1 ? std::string() : path_of(d3::PARTICLE_GROUP, "Particle", "prt", h)); };
	out["type"] = s.type;
	out["splash"] = particle(s.splash);
	out["ripple"] = particle(s.ripple);
	out["footstep"] = particle(s.footstep);
	out["footprint"] = particle(s.footprint);
	return out;
}

// A scene material (.mat): shader map, colours, specular power, sort priority, textures by slot, the
// surface and clutter of each of its five layers, and whether it is walkable.
Dictionary D3Game::material_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> data;
	if (!read_bytes(to_latin1(name), data)) {
		return out;
	}
	d3::SceneMaterial m;
	std::string message;
	if (!d3::parse_scene_material(data.data(), data.size(), folder_->build(), m, message)) {
		error_ = from_latin1(message);
		return out;
	}
	auto colour = [](const float *c) { return Color(c[0], c[1], c[2], c[3]); };
	std::string shader;
	out["shader_map"] = from_latin1(m.shader_map != -1 && folder_->sno_name(36, uint32_t(m.shader_map), shader) ? shader : std::string());
	out["ambient"] = colour(m.ambient);
	out["diffuse"] = colour(m.diffuse);
	out["specular"] = colour(m.specular);
	out["emissive"] = colour(m.emissive);
	out["power"] = m.power;
	out["sort"] = m.sort;
	Dictionary textures;
	for (const d3::MaterialTexture &t : m.textures) {
		std::string tex;
		textures[t.slot] = from_latin1(t.texture != -1 && folder_->sno_name(44, uint32_t(t.texture), tex) ? "Textures\\" + tex + ".tex" : std::string());
	}
	out["textures"] = textures;
	Array surfaces, clutter;
	for (int i = 0; i < 5; i++) {
		surfaces.push_back(from_latin1(m.surface_layers[i] == -1 ? std::string() : path_of(d3::SURFACE_GROUP, "Surface", "srf", m.surface_layers[i])));
		clutter.push_back(from_latin1(m.clutter_layers[i] == -1 ? std::string() : path_of(d3::PARTICLE_GROUP, "Particle", "prt", m.clutter_layers[i])));
	}
	out["surface_layers"] = surfaces;
	out["clutter_layers"] = clutter;
	out["non_walkable"] = m.non_walkable;
	out["normal_scale"] = m.normal_scale;
	return out;
}

// A UI attribute set as {"strings": {id: text}, "ints": {id: value}, "floats": {id: value}} (ids as
// the build numbers them).
static Dictionary ui_attributes(const d3::UiAttributes &a) {
	Dictionary strings, ints, floats;
	for (const auto &e : a.strings) {
		strings[int64_t(e.first)] = String::utf8(e.second.c_str(), int64_t(e.second.size()));
	}
	for (const auto &e : a.ints) {
		ints[int64_t(e.first)] = e.second;
	}
	for (const auto &e : a.floats) {
		floats[int64_t(e.first)] = e.second;
	}
	Dictionary out;
	out["strings"] = strings;
	out["ints"] = ints;
	out["floats"] = floats;
	return out;
}

// A UI style's child specs: [{path (below what uses it), attributes}].
static Array ui_child_specs(const std::vector<d3::UiChildSpec> &specs) {
	Array out;
	for (const d3::UiChildSpec &s : specs) {
		Dictionary d;
		d["path"] = String::utf8(s.path.c_str(), int64_t(s.path.size()));
		d["attributes"] = ui_attributes(s.attributes);
		out.push_back(d);
	}
	return out;
}

// A control's key-framed animations: {tracks: [{name, type, first, last}] (each a range of its kind's keys),
// bindings: [{animation, property, scale}], ints: [[time, value]], floats: [[time, value]], points: [[time, Vector2]]}.
static Dictionary ui_animation(const d3::UiAnimation &a) {
	Dictionary out;
	Array tracks, bindings, ints, floats, points;
	for (const auto &t : a.tracks) {
		Dictionary d;
		d["name"] = String::utf8(t.name.c_str(), int64_t(t.name.size()));
		d["type"] = t.type;
		d["first"] = t.first;
		d["last"] = t.last;
		tracks.push_back(d);
	}
	for (const auto &b : a.bindings) {
		Dictionary d;
		d["animation"] = String::utf8(b.animation.c_str(), int64_t(b.animation.size()));
		d["property"] = b.property;
		d["scale"] = b.scale;
		bindings.push_back(d);
	}
	for (const auto &k : a.ints) {
		ints.push_back(Array::make(k.first, k.second));
	}
	for (const auto &k : a.floats) {
		floats.push_back(Array::make(k.first, k.second));
	}
	for (const auto &k : a.points) {
		points.push_back(Array::make(k.t, Vector2(k.x, k.y)));
	}
	out["tracks"] = tracks;
	out["bindings"] = bindings;
	out["ints"] = ints;
	out["floats"] = floats;
	out["points"] = points;
	return out;
}

// A dialog (.ui): its controls in authoring order {name, path (full dot path), key and parent key (as
// hex text: 64-bit), type (UIT_*), attributes, child_specs} and its named styles {name, attributes,
// child_specs}.
Dictionary D3Game::ui_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> data;
	if (!read_bytes(to_latin1(name), data)) {
		return out;
	}
	d3::UiDialog dialog;
	std::string message;
	if (!d3::parse_ui(data.data(), data.size(), folder_->build(), dialog, message)) {
		error_ = from_latin1(message);
		return out;
	}
	auto hex = [](uint64_t k) { return String::num_uint64(k, 16); };
	Array controls;
	for (const d3::UiControl &c : dialog.controls) {
		Dictionary d;
		d["name"] = String::utf8(c.name.c_str(), int64_t(c.name.size()));
		std::string path = c.parent_path.empty() ? c.name : c.parent_path + "." + c.name;
		d["path"] = String::utf8(path.c_str(), int64_t(path.size()));
		d["parent"] = String::utf8(c.parent_path.c_str(), int64_t(c.parent_path.size()));
		d["key"] = hex(c.key);
		d["parent_key"] = hex(c.parent_key);
		d["type"] = c.type;
		d["attributes"] = ui_attributes(c.attributes);
		d["child_specs"] = ui_child_specs(c.child_specs);
		if (!c.animation.tracks.empty() || !c.animation.bindings.empty()) {
			d["animation"] = ui_animation(c.animation);
		}
		controls.push_back(d);
	}
	out["controls"] = controls;
	Array styles;
	for (const d3::UiStyle &s : dialog.styles) {
		Dictionary d;
		d["name"] = String::utf8(s.name.c_str(), int64_t(s.name.size()));
		d["attributes"] = ui_attributes(s.attributes);
		d["child_specs"] = ui_child_specs(s.child_specs);
		styles.push_back(d);
	}
	out["styles"] = styles;
	return out;
}

String D3Game::ui_key(const String &text) {
	return String::num_uint64(d3::ui_key(text.utf8().get_data()), 16);
}

// A font (.fnt): its atlases {size, resolution flags, frames (Rect2 in pixels), image (L8 coverage;
// absent when not decoded)} and its point sizes {point_size, resolution, height, ascender, descender,
// line_gap, advance_y, icon_height, glyphs [{code, frame, atlas, bearing (Vector2), height,
// advance}], kernings [{first, second, x}]}.
Dictionary D3Game::font_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> data;
	if (!read_bytes(to_latin1(name), data)) {
		return out;
	}
	d3::Font f;
	std::string message;
	if (!d3::parse_font(data.data(), data.size(), folder_->build(), f, message)) {
		error_ = from_latin1(message);
		return out;
	}
	out["face"] = from_latin1(f.original);
	out["line_gap_adjustment"] = f.line_gap_adjustment;
	out["space_scalar"] = f.space_scalar;
	Array atlases;
	for (const d3::FontAtlas &a : f.atlases) {
		Dictionary d;
		d["size"] = Vector2i(int32_t(a.width), int32_t(a.height));
		d["resolution"] = int64_t(a.resolution);
		Array frames;
		for (size_t i = 0; i + 3 < a.frames.size(); i += 4) {
			float w = float(a.width), h = float(a.height);
			frames.push_back(Rect2(a.frames[i] * w, a.frames[i + 1] * h, (a.frames[i + 2] - a.frames[i]) * w,
					(a.frames[i + 3] - a.frames[i + 1]) * h));
		}
		d["frames"] = frames;
		if (!a.pixels.empty()) {
			PackedByteArray bytes;
			bytes.resize(int64_t(a.pixels.size()));
			std::memcpy(bytes.ptrw(), a.pixels.data(), a.pixels.size());
			d["image"] = Image::create_from_data(int32_t(a.width), int32_t(a.height), false, Image::FORMAT_L8, bytes);
		}
		atlases.push_back(d);
	}
	out["atlases"] = atlases;
	Array sizes;
	for (const d3::FontSize &s : f.sizes) {
		Dictionary d;
		d["point_size"] = s.point_size;
		d["resolution"] = int64_t(s.resolution);
		d["height"] = s.height;
		d["ascender"] = s.ascender;
		d["descender"] = s.descender;
		d["line_gap"] = s.line_gap;
		d["advance_y"] = s.advance_y;
		d["icon_height"] = s.icon_height;
		Array glyphs;
		for (const d3::FontGlyph &g : s.glyphs) {
			Dictionary e;
			e["code"] = int64_t(g.code);
			e["frame"] = g.frame;
			e["atlas"] = g.atlas;
			e["bearing"] = Vector2(g.bearing_x, g.bearing_y);
			e["height"] = g.height;
			e["advance"] = g.advance;
			glyphs.push_back(e);
		}
		d["glyphs"] = glyphs;
		Array kernings;
		for (const auto &k : s.kernings) {
			Dictionary e;
			e["first"] = int64_t(k.first);
			e["second"] = int64_t(k.second);
			e["x"] = k.x;
			kernings.push_back(e);
		}
		d["kernings"] = kernings;
		sizes.push_back(d);
	}
	out["sizes"] = sizes;
	return out;
}

// An Anim2D (.an2): its image collection (0 item, 1 map, 2 UI), mode (0 once, 2 loop), frames a
// second, and frames {name (a texture frame's), colour}.
Dictionary D3Game::anim2d_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> data;
	if (!read_bytes(to_latin1(name), data)) {
		return out;
	}
	d3::Anim2D a;
	std::string message;
	if (!d3::parse_anim2d(data.data(), data.size(), folder_->build(), a, message)) {
		error_ = from_latin1(message);
		return out;
	}
	out["collection"] = a.collection;
	out["loop"] = a.mode == 2;
	out["fps"] = a.rate * 60.0f;
	Array frames;
	for (const auto &f : a.frames) {
		Dictionary d;
		d["name"] = from_latin1(f.name);
		d["color"] = Color::from_rgba8(f.rgba[0], f.rgba[1], f.rgba[2], f.rgba[3]);
		frames.push_back(d);
	}
	out["frames"] = frames;
	return out;
}

// An explosion (.xpl): type (0 radial, 1 along its source's frame, 2 along the world's), direction
// (Vector3, not normalised), speed (game units a second; below 0 pulls in), radius and falloff (the
// span past it), scale and scale_delta (a random factor each body), duration (seconds; 0 one tick),
// chance (0..1), melee.
Dictionary D3Game::explosion_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> data;
	if (!read_bytes(to_latin1(name), data)) {
		return out;
	}
	d3::Explosion x;
	std::string message;
	if (!d3::parse_explosion(data.data(), data.size(), folder_->build(), x, message)) {
		error_ = from_latin1(message);
		return out;
	}
	out["type"] = x.type;
	out["direction"] = Vector3(x.direction[0], x.direction[1], x.direction[2]);
	out["speed"] = x.magnitude * 60.0f;
	out["radius"] = x.min_radius;
	out["falloff"] = x.delta_radius;
	out["scale"] = x.min_scale;
	out["scale_delta"] = x.delta_scale;
	out["duration"] = x.duration / 60.0f;
	out["chance"] = x.chance / 100.0f;
	out["melee"] = (x.flags & 1) != 0;
	return out;
}

// A camera shake (.shk): duration and outro (seconds), min_range and max_range, loops, own_only (the
// owning player's camera only), and its curves by name (position, position_rate, roll, roll_rate,
// pitch, pitch_rate, yaw, yaw_rate), each {loop (Vector2), distribution, nodes [{time (0..1), min,
// max (Vector3 for position and position_rate, else float: radians, or per second for a rate)}]}.
Dictionary D3Game::shake_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> data;
	if (!read_bytes(to_latin1(name), data)) {
		return out;
	}
	d3::Shake s;
	std::string message;
	if (!d3::parse_shake(data.data(), data.size(), folder_->build(), s, message)) {
		error_ = from_latin1(message);
		return out;
	}
	out["duration"] = s.duration / 60.0f;
	out["outro"] = s.outro / 60.0f;
	out["min_range"] = s.min_range;
	out["max_range"] = s.max_range;
	out["loops"] = (s.flags & 1) != 0;
	out["own_only"] = (s.flags & 2) != 0;
	static const char *names[8] = { "position", "position_rate", "roll", "roll_rate", "pitch", "pitch_rate", "yaw",
		"yaw_rate" };
	for (int c = 0; c < 8; c++) {
		const d3::ShakeCurve &curve = s.curves[c];
		Dictionary d;
		d["loop"] = Vector2(curve.loop_start, curve.loop_end);
		d["distribution"] = curve.distribution;
		Array nodes;
		for (const auto &k : curve.nodes) {
			Dictionary n;
			n["time"] = k.time;
			if (curve.components == 3) {
				n["min"] = Vector3(k.min[0], k.min[1], k.min[2]);
				n["max"] = Vector3(k.max[0], k.max[1], k.max[2]);
			} else {
				n["min"] = k.min[0];
				n["max"] = k.max[0];
			}
			nodes.push_back(n);
		}
		d["nodes"] = nodes;
		out[names[c]] = d;
	}
	return out;
}

// Cloth settings (.clt): flags (bit 1 collides with spheres, bit 2 with its owner's), pre_steps,
// density, from_parent (share of the owner's speed), stretching, horizontal and bending stiffness,
// explosion and wind factors, buoyancy (game units a second squared, on top of gravity), stability,
// damping, friction, planes, local_wind (Vector3, or ZERO when the level's wind is used).
Dictionary D3Game::cloth_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> data;
	if (!read_bytes(to_latin1(name), data)) {
		return out;
	}
	d3::Cloth c;
	std::string message;
	if (!d3::parse_cloth(data.data(), data.size(), folder_->build(), c, message)) {
		error_ = from_latin1(message);
		return out;
	}
	out["flags"] = int64_t(c.flags);
	out["pre_steps"] = c.pre_steps;
	out["density"] = c.density;
	out["from_parent"] = c.from_parent;
	out["stretching"] = c.stretching;
	out["horizontal"] = c.horizontal;
	out["bending"] = c.bending;
	out["explosion"] = c.explosion;
	out["wind"] = c.wind;
	out["buoyancy"] = c.buoyancy * 3600.0f;
	out["stability"] = c.stability;
	out["damping"] = c.damping;
	out["friction"] = c.friction;
	out["planes"] = Vector4i(c.planes[0], c.planes[1], c.planes[2], c.planes[3]);
	out["local_wind"] = c.wind_type == 1 ? Vector3(c.local_wind[0], c.local_wind[1], c.local_wind[2]) : Vector3();
	return out;
}

// A trail (.trl): flags, length and length_delta (samples), duration, duration_delta, outro and
// outro_delta (seconds; duration 0: while its event lasts), type, circle_segments, shader_map (its
// name), sort, its curves (color_over_time, color_over_length: nodes of Color min and max;
// alpha, alpha_over_length: of floats; each {loop (Vector2), nodes [{time, min, max}]}) and its
// shader_pass and textures as rope_info's.
Dictionary D3Game::trail_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> data;
	if (!read_bytes(to_latin1(name), data)) {
		return out;
	}
	d3::Trail t;
	std::string message;
	if (!d3::parse_trail(data.data(), data.size(), folder_->build(), t, message)) {
		error_ = from_latin1(message);
		return out;
	}
	out["flags"] = int64_t(t.flags);
	out["length"] = t.length;
	out["length_delta"] = t.length_delta;
	out["duration"] = t.duration / 60.0f;
	out["duration_delta"] = t.duration_delta / 60.0f;
	out["outro"] = t.outro / 60.0f;
	out["outro_delta"] = t.outro_delta / 60.0f;
	out["type"] = t.type;
	out["circle_segments"] = t.circle_segments;
	std::string shader;
	out["shader_map"] = from_latin1(t.shader_map != -1 && folder_->sno_name(36, uint32_t(t.shader_map), shader) ? shader : std::string());
	out["sort"] = t.sort;
	auto curve = [](const d3::TrailCurve &c) {
		Dictionary d;
		d["loop"] = Vector2(c.loop_start, c.loop_end);
		Array nodes;
		for (const auto &k : c.nodes) {
			Dictionary n;
			n["time"] = k.time;
			if (c.color) {
				n["min"] = Color(k.min[0], k.min[1], k.min[2], k.min[3]);
				n["max"] = Color(k.max[0], k.max[1], k.max[2], k.max[3]);
			} else {
				n["min"] = k.min[0];
				n["max"] = k.max[0];
			}
			nodes.push_back(n);
		}
		d["nodes"] = nodes;
		return d;
	};
	out["color_over_time"] = curve(t.color_over_time);
	out["color_over_length"] = curve(t.color_over_length);
	out["alpha"] = curve(t.alpha);
	out["alpha_over_length"] = curve(t.alpha_over_length);
	out["shader_pass"] = shader_pass(t.shader_map);
	out["textures"] = texture_blocks(t.textures);
	return out;
}

Dictionary D3Game::weather_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> data;
	if (!read_bytes(to_latin1(name), data)) {
		return out;
	}
	d3::Weather w;
	std::string message;
	if (!d3::parse_weather(data.data(), data.size(), folder_->build(), w, &message)) {
		error_ = from_latin1(message);
		return out;
	}
	out["flags"] = int64_t(w.flags);
	out["duration"] = w.duration;
	Array nodes;
	for (const d3::PathNode &n : w.intensity) {
		nodes.push_back(Vector3(n.min, n.max, n.time));
	}
	out["intensity"] = nodes;
	out["wind_duration"] = w.wind_duration;
	auto winds = [](const std::vector<std::array<float, 7>> &path) {  // [min, max (units a second, z up), time]
		Array list;
		for (const std::array<float, 7> &n : path) {
			list.push_back(Array::make(Vector3(n[0], n[1], n[2]) * 60.0, Vector3(n[3], n[4], n[5]) * 60.0, n[6]));
		}
		return list;
	};
	out["wind"] = winds(w.wind);
	out["wind_local"] = winds(w.wind_local);
	auto particle = [&](int32_t h) { return from_latin1(path_of(d3::PARTICLE_GROUP, "Particle", "prt", h)); };
	out["particle"] = particle(w.particle);
	out["fog_particle"] = particle(w.fog_particle);
	std::string sound = path_of(d3::SOUND_GROUP, "Sound", "snd", w.sound);
	out["sound"] = from_latin1(sound.empty() ? path_of(d3::AMBIENT_GROUP, "AmbientSound", "ams", w.sound) : sound);
	out["skybox"] = from_latin1(path_of(1, "Actor", "acr", w.skybox));
	out["lightning_threshold"] = w.lightning_threshold;
	out["lightning_delay"] = w.lightning_delay;
	out["lightning_delay_delta"] = w.lightning_delay_delta;
	out["thunder_delay_max"] = w.thunder_delay_max;
	out["lightning"] = from_latin1(path_of(d3::LIGHT_GROUP, "Light", "lit", w.lightning));
	out["lightning_group"] = from_latin1(path_of(14, "EffectGroup", "efg", w.lightning_group));
	out["thunder"] = from_latin1(path_of(d3::SOUND_GROUP, "Sound", "snd", w.thunder));
	Array params;
	for (const d3::WeatherParams &p : w.params) {
		Dictionary d;
		d["fogged"] = p.fogged;
		d["fog_color"] = Color::from_rgba8(p.fog_rgba[0], p.fog_rgba[1], p.fog_rgba[2], 255);
		d["shadow_color"] = Color::from_rgba8(p.shadow_rgba[0], p.shadow_rgba[1], p.shadow_rgba[2], 255);
		d["fog"] = Vector2(p.fog_start, p.fog_end);
		d["height_fog"] = Vector2(p.height_fog_start, p.height_fog_end);
		d["zoom_fog"] = Vector2(p.zoom_fog_start, p.zoom_fog_end);
		d["sun"] = Vector2(p.sun_altitude, p.sun_azimuth);
		d["shadow_strength"] = float(p.shadow_rgba[0]) / 255.0f;  // its red byte (braki2 319)
		d["ao"] = Vector3(p.ao, p.ao_shadow, p.normal_map);
		auto lit = [&](int32_t h) { return h > 0 ? from_latin1(path_of(d3::LIGHT_GROUP, "Light", "lit", h)) : String(); };
		d["sun_light_scene"] = lit(p.sun_light_scene);
		d["sun_light_actor"] = lit(p.sun_light_actor);
		d["player_light_scene"] = lit(p.player_light_scene);
		d["player_light_actor"] = lit(p.player_light_actor);
		d["head_light"] = lit(p.head_light);
		params.push_back(d);
	}
	out["params"] = params;
	out["blend_speed"] = w.blend_speed;
	Array grading;  // the mask, then its two colour tables ("" none)
	for (int32_t h : w.grading) {
		grading.push_back(from_latin1(h > 0 ? path_of(44, "Textures", "tex", h) : std::string()));
	}
	out["grading"] = grading;
	out["retro"] = w.retro != 0;
	Array random;
	for (int32_t h : w.random) {
		random.push_back(from_latin1(path_of(d3::WEATHER_GROUP, "Weather", "wth", h)));
	}
	out["random"] = random;
	out["weather_group"] = w.weather_group;
	return out;
}

// A rope (.rop): its width, texture repeat, shader map and textures, durations (seconds) and six
// curves of nodes [min, max, time] (colour ones as Colors): colour_time, colour_length, alpha,
// alpha_length, width_time, width_length.
Dictionary D3Game::rope_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> data;
	if (!read_bytes(to_latin1(name), data)) {
		return out;
	}
	d3::Rope rope;
	std::string message;
	if (!d3::parse_rope(data.data(), data.size(), folder_->build(), rope, &message)) {
		error_ = from_latin1(message);
		return out;
	}
	out["flags"] = int64_t(rope.flags);
	out["width"] = rope.width;
	out["knots_per_foot"] = rope.knots_per_foot;
	out["texture_repeat"] = rope.texture_repeat;
	out["stiffness"] = rope.stiffness;
	std::string shader;
	if (rope.shader_map != -1 && folder_) {
		folder_->sno_name(36, uint32_t(rope.shader_map), shader);
	}
	out["shader_map"] = from_latin1(shader);
	out["shader_pass"] = shader_pass(rope.shader_map);
	out["textures"] = texture_blocks(rope.textures);
	out["duration"] = rope.duration;
	out["duration_delta"] = rope.duration_delta;
	out["outro"] = rope.outro;
	out["outro_delta"] = rope.outro_delta;
	out["physics"] = from_latin1(rope.physics == -1 || rope.physics == 0 ? std::string() : path_of(28, "Physics", "phy", rope.physics));
	out["jitter_approach"] = rope.jitter_approach;
	out["expected_length"] = rope.expected_length;
	Array events;
	for (const d3::EffectItem &it : rope.events) {
		events.push_back(effect_item(it));
	}
	out["events"] = events;
	const char *names[d3::ROPE_PATH_COUNT] = { "colour_time", "colour_length", "alpha", "alpha_length", "width_time", "width_length",
		"from_up", "from_along", "from_side", "to_up", "to_along", "to_side", "jitter", "jitter_rate", "separation",
		"wave_x", "wave_y", "wave_frequency", "wave_speed" };
	for (int k = 0; k < d3::ROPE_PATH_COUNT; k++) {
		Array nodes;
		for (const d3::PathNode &n : rope.paths[k].nodes) {
			Array node;
			if (rope.paths[k].colour) {
				node.push_back(Color::from_rgba8(n.min_rgba[0], n.min_rgba[1], n.min_rgba[2], n.min_rgba[3]));
				node.push_back(Color::from_rgba8(n.max_rgba[0], n.max_rgba[1], n.max_rgba[2], n.max_rgba[3]));
			} else {
				node.push_back(n.min);
				node.push_back(n.max);
			}
			node.push_back(n.time);
			nodes.push_back(node);
		}
		for (const std::array<float, 7> &n : rope.paths[k].vectors) {
			Array node;
			node.push_back(Vector3(n[0], n[1], n[2]));
			node.push_back(Vector3(n[3], n[4], n[5]));
			node.push_back(n[6]);
			nodes.push_back(node);
		}
		out[names[k]] = nodes;
	}
	return out;
}

Dictionary D3Game::light_info(const String &name) {
	Dictionary out;
	std::vector<uint8_t> data;
	if (!read_bytes(to_latin1(name), data)) {
		return out;
	}
	d3::LightFile light;
	std::string message;
	if (!d3::parse_light(data.data(), data.size(), folder_->build(), light, &message)) {
		error_ = from_latin1(message);
		return out;
	}
	out["type"] = light.type;
	out["flags"] = int64_t(light.flags);
	out["ignore_flags"] = int64_t(light.ignore_flags);
	out["projected_texture"] = from_latin1(path_of(44, "Textures", "tex", light.projected_texture));
	out["duration"] = light.duration;
	out["priority"] = light.priority;
	out["max_player_distance"] = light.max_player_distance;
	Array states;
	for (const auto &state : light.states) {
		Dictionary paths;
		for (int i = 0; i < d3::PATH_COUNT; i++) {
			const d3::LightPath &p = state[size_t(i)];
			Dictionary d;
			d["count"] = p.count;
			d["loop"] = Vector2(p.loop_start, p.loop_end);
			d["distribution"] = p.distribution;
			d["function"] = p.scalar_function;
			d["at_zero"] = p.lerp_zero;
			d["at_one"] = p.lerp_one;
			Array nodes;
			for (const d3::PathNode &n : p.nodes) {
				Dictionary node;
				if (p.kind == d3::PathKind::Color) {
					node["min"] = Color::from_rgba8(n.min_rgba[0], n.min_rgba[1], n.min_rgba[2], n.min_rgba[3]);
					node["max"] = Color::from_rgba8(n.max_rgba[0], n.max_rgba[1], n.max_rgba[2], n.max_rgba[3]);
				} else {
					node["min"] = n.min;
					node["max"] = n.max;
				}
				node["time"] = n.time;
				nodes.push_back(node);
			}
			d["nodes"] = nodes;
			paths[d3::LIGHT_PATH_NAMES[i]] = d;
		}
		states.push_back(paths);
	}
	out["states"] = states;
	return out;
}

// ---- console save files ----

namespace {

namespace sv = d3::save;

PackedByteArray bytes_of(const std::string &s) {
	PackedByteArray out;
	out.resize(int64_t(s.size()));
	if (!s.empty()) memcpy(out.ptrw(), s.data(), s.size());
	return out;
}

std::string string_of(const PackedByteArray &b) {
	return b.is_empty() ? std::string() : std::string(reinterpret_cast<const char *>(b.ptr()), size_t(b.size()));
}

Variant value_of_entry(const sv::Entry &e);

Dictionary node_to_dict(const sv::Node &node) {
	Dictionary out;
	Array unknown;
	for (const sv::Entry &e : node.entries) {
		if (!e.field) {
			Dictionary u;
			u["field"] = int64_t(e.number);
			u["wire"] = int64_t(e.wire);
			if (e.wire == sv::LENGTH) {
				u["value"] = bytes_of(e.bytes);
			} else {
				u["value"] = int64_t(e.bits);
			}
			unknown.push_back(u);
			continue;
		}
		Variant v = value_of_entry(e);
		if (e.field->label == sv::Label::Repeated) {
			if (!out.has(e.field->name)) out[e.field->name] = Array();
			Array a = out[e.field->name];
			a.push_back(v);
		} else {
			out[e.field->name] = v;
		}
	}
	if (!unknown.is_empty()) out["_unknown"] = unknown;
	return out;
}

Variant value_of_entry(const sv::Entry &e) {
	switch (e.field->type) {
		case sv::Type::Message: return e.sub ? node_to_dict(*e.sub) : Dictionary();
		case sv::Type::String: return String::utf8(e.bytes.data(), int64_t(e.bytes.size()));
		case sv::Type::Bytes: return bytes_of(e.bytes);
		case sv::Type::Bool: return e.bits != 0;
		case sv::Type::Float:
		case sv::Type::Double: return sv::real_of(e.field->type, e.bits);
		default: return sv::value_of(e.field->type, e.bits);
	}
}

bool dict_to_node(const Dictionary &dict, const sv::Message &schema, sv::Node &node, const std::string &path,
		std::string &error);

bool make_entry(const sv::Field &f, const Variant &v, sv::Entry &e, const std::string &path, std::string &error) {
	e.number = f.number;
	e.wire = sv::wire_of(f.type);
	e.field = &f;
	Variant::Type t = v.get_type();
	switch (f.type) {
		case sv::Type::Message:
			if (t != Variant::DICTIONARY) break;
			e.sub = std::make_unique<sv::Node>();
			return dict_to_node(v, *f.msg, *e.sub, path + ".", error);
		case sv::Type::String:
			if (t != Variant::STRING && t != Variant::STRING_NAME) break;
			{
				String text = v;
				CharString u = text.utf8();
				e.bytes.assign(u.get_data(), size_t(u.length()));
			}
			return true;
		case sv::Type::Bytes:
			if (t != Variant::PACKED_BYTE_ARRAY) break;
			e.bytes = string_of(v);
			return true;
		case sv::Type::Float:
		case sv::Type::Double:
			if (t != Variant::FLOAT && t != Variant::INT) break;
			e.bits = sv::bits_of_real(f.type, double(v));
			return true;
		default:
			if (t != Variant::INT && t != Variant::BOOL) break;
			e.bits = sv::bits_of(f.type, t == Variant::BOOL ? (bool(v) ? 1 : 0) : int64_t(v));
			return true;
	}
	error = path + ": wrong value type " + std::string(Variant::get_type_name(t).utf8().get_data());
	return false;
}

bool dict_to_node(const Dictionary &dict, const sv::Message &schema, sv::Node &node, const std::string &path,
		std::string &error) {
	node.schema = &schema;
	node.entries.clear();
	Array keys = dict.keys();
	for (int64_t k = 0; k < keys.size(); k++) {
		String key_text = keys[k];
		std::string key = key_text.utf8().get_data();
		Variant value = dict[keys[k]];
		if (key == "_unknown") {
			if (value.get_type() != Variant::ARRAY) {
				error = path + "_unknown: not an Array";
				return false;
			}
			Array list = value;
			for (int64_t i = 0; i < list.size(); i++) {
				Dictionary u = list[i];
				sv::Entry e;
				int64_t number = u.get("field", 0);
				int64_t wire = u.get("wire", -1);
				Variant raw = u.get("value", Variant());
				if (number <= 0 || number > 0x1FFFFFFF || (wire != 0 && wire != 1 && wire != 2 && wire != 5)) {
					error = path + "_unknown[" + std::to_string(i) + "]: bad field or wire";
					return false;
				}
				e.number = uint32_t(number);
				e.wire = sv::Wire(wire);
				if (wire == 2) {
					if (raw.get_type() != Variant::PACKED_BYTE_ARRAY) {
						error = path + "_unknown[" + std::to_string(i) + "]: value must be a PackedByteArray";
						return false;
					}
					e.bytes = string_of(raw);
				} else {
					if (raw.get_type() != Variant::INT) {
						error = path + "_unknown[" + std::to_string(i) + "]: value must be an int";
						return false;
					}
					e.bits = uint64_t(int64_t(raw));
				}
				node.entries.push_back(std::move(e));
			}
			continue;
		}
		const sv::Field *f = schema.by_name(key);
		if (!f) {
			error = path + key + ": not a field of " + schema.name;
			return false;
		}
		if (f->label == sv::Label::Repeated) {
			Array list;
			switch (value.get_type()) {
				case Variant::ARRAY: list = value; break;
				case Variant::PACKED_INT32_ARRAY: {
					PackedInt32Array a = value;
					for (int64_t i = 0; i < a.size(); i++) list.push_back(a[i]);
					break;
				}
				case Variant::PACKED_INT64_ARRAY: {
					PackedInt64Array a = value;
					for (int64_t i = 0; i < a.size(); i++) list.push_back(a[i]);
					break;
				}
				default: error = path + key + ": a repeated field needs an Array"; return false;
			}
			for (int64_t i = 0; i < list.size(); i++) {
				sv::Entry e;
				if (!make_entry(*f, list[i], e, path + key + "[" + std::to_string(i) + "]", error)) return false;
				node.entries.push_back(std::move(e));
			}
		} else {
			sv::Entry e;
			if (!make_entry(*f, value, e, path + key, error)) return false;
			node.entries.push_back(std::move(e));
		}
	}
	return true;
}

Dictionary sub(const Dictionary &d, const char *key) {
	Variant v = d.get(key, Variant());
	Dictionary out;
	if (v.get_type() == Variant::DICTIONARY) out = v;
	return out;
}

int64_t num(const Dictionary &d, const char *key, int64_t def) {
	Variant v = d.get(key, Variant());
	return v.get_type() == Variant::INT || v.get_type() == Variant::BOOL ? int64_t(v) : def;
}

Dictionary hero_summary(const Dictionary &record) {
	Dictionary s;
	Dictionary digest = sub(record, "digest");
	Dictionary id = sub(digest, "hero_id");
	int64_t flags = num(digest, "player_flags", 0);
	s["has_digest"] = record.has("digest");
	s["version"] = num(record, "version", 0);
	s["id"] = num(id, "id_low", 0);
	s["id_high"] = num(id, "id_high", 0);
	s["name"] = digest.get("hero_name", String());
	s["class_gbid"] = num(digest, "gbid_class", 0);
	s["level"] = num(digest, "level", 0);
	int64_t attribute_level = -1;
	Array attributes = sub(record, "saved_attributes").get("attributes", Array());
	for (int64_t i = 0; i < attributes.size(); i++) {
		Dictionary a = attributes[i];
		if (num(a, "key", 0) == sv::attribute_key(sv::SAVED_LEVEL)) attribute_level = num(a, "value", -1);
	}
	s["attribute_level"] = attribute_level;
	s["flags"] = flags;
	s["hardcore"] = (flags & 1) != 0;
	s["female"] = (flags & 2) != 0;
	s["deceased"] = (flags & 8) != 0;
	int64_t season = num(digest, "season_created", 0);
	s["seasonal"] = season != 0;
	s["season"] = season;
	s["last_played_act"] = num(digest, "last_played_act", 0);
	s["highest_unlocked_act"] = num(digest, "highest_unlocked_act", 0);
	s["time_played"] = num(digest, "time_played", 0);
	s["is_new"] = !record.has("saved_data");
	s["file_name"] = record.has("digest") ? D3Game::hero_save_file_name(num(id, "id_low", 0)) : String();
	return s;
}

Dictionary account_summary(const Dictionary &record) {
	Dictionary s;
	Dictionary digest = sub(record, "digest");
	int64_t version = num(record, "version", 0);
	Dictionary console = sub(record, "console_data");
	int64_t required = num(console, "version_required", -1);
	s["version"] = version;
	s["last_played_hero_id"] = num(sub(digest, "last_played_hero_id"), "id_low", 0);
	s["flags"] = num(digest, "flags", 0);
	s["season_id"] = num(digest, "season_id", 0);
	Array ids;
	Array partitions = record.get("partitions", Array());
	for (int64_t i = 0; i < partitions.size(); i++) {
		Dictionary p = partitions[i];
		ids.push_back(num(p, "partition_id", 0));
	}
	s["partitions"] = ids;
	s["version_required"] = required;
	s["needs_upgrade"] = version < 115 || required != 265;
	return s;
}

Dictionary profile_summary(const Dictionary &record) {
	Dictionary s;
	Dictionary profile = sub(record, "account_profile");
	s["paragon_level"] = num(profile, "paragon_level", 0);
	s["paragon_level_hardcore"] = num(profile, "paragon_level_hardcore", 0);
	Array heroes = profile.get("heroes", Array());
	Array fallen = record.get("fallen_heroes", Array());
	s["heroes"] = heroes.size();
	s["fallen_heroes"] = fallen.size();
	return s;
}

}  // namespace

// Whether any of the points, taken by `to_view`, lies in a view down -z of these half-angle tangents and depths.
bool D3Game::any_in_view(const PackedVector3Array &points, const Transform3D &to_view, float tan_x, float tan_y, float near, float far) {
	const Vector3 *p = points.ptr();
	for (int64_t i = 0, n = points.size(); i < n; i++) {
		Vector3 v = to_view.xform(p[i]);
		float z = -v.z;
		if (z >= near && z <= far && Math::abs(v.x) <= z * tan_x && Math::abs(v.y) <= z * tan_y) {
			return true;
		}
	}
	return false;
}

// Whether a box (its 8 corners, bit 0/1/2 of the index the end along one axis) meets the view: apart when one side of the
// view has every corner beyond it, or one side of the box every corner of the view.
bool D3Game::box_in_view(const PackedVector3Array &corners, const Transform3D &to_view, float tan_x, float tan_y, float near, float far) {
	if (corners.size() != 8) {
		return false;
	}
	Vector3 c[8];
	int out[6] = {};
	for (int i = 0; i < 8; i++) {
		c[i] = to_view.xform(corners[i]);
		float z = -c[i].z;
		out[0] += z < near;
		out[1] += z > far;
		out[2] += c[i].x > z * tan_x;
		out[3] += c[i].x < -z * tan_x;
		out[4] += c[i].y > z * tan_y;
		out[5] += c[i].y < -z * tan_y;
	}
	for (int n : out) {
		if (n == 8) {
			return false;
		}
	}
	for (int axis = 0; axis < 3; axis++) {
		// (AABB::get_endpoint: bit 2 is x, bit 1 y, bit 0 z)
		const int a = 1 << axis, b = 1 << ((axis + 1) % 3);
		Vector3 normal = (c[a] - c[0]).cross(c[b] - c[0]);
		if (normal.length_squared() < 1e-9f) {
			continue;  // flat
		}
		float low = 1e30f, high = -1e30f, view_low = 1e30f, view_high = -1e30f;
		for (const Vector3 &p : c) {
			float d = normal.dot(p);
			low = MIN(low, d);
			high = MAX(high, d);
		}
		for (int i = 0; i < 8; i++) {
			float z = i & 4 ? far : near;
			float d = normal.dot(Vector3((i & 1 ? 1 : -1) * z * tan_x, (i & 2 ? 1 : -1) * z * tan_y, -z));
			view_low = MIN(view_low, d);
			view_high = MAX(view_high, d);
		}
		if (view_low > high || view_high < low) {
			return false;
		}
	}
	return true;
}

PackedByteArray D3Game::save_decode(const PackedByteArray &stored) {
	PackedByteArray out = stored;
	if (!out.is_empty()) sv::xor_decode(out.ptrw(), size_t(out.size()));
	return out;
}

PackedByteArray D3Game::save_encode(const PackedByteArray &plain) {
	PackedByteArray out = plain;
	if (!out.is_empty()) sv::xor_encode(out.ptrw(), size_t(out.size()));
	return out;
}

namespace {

Dictionary save_info(const PackedByteArray &bytes, bool obscured, const sv::Message &schema,
		Dictionary (*summary)(const Dictionary &), String &error) {
	error = String();
	std::string plain = string_of(bytes);
	if (obscured && !plain.empty()) sv::xor_decode(reinterpret_cast<uint8_t *>(&plain[0]), plain.size());
	sv::Node node;
	std::string message;
	if (!sv::parse(reinterpret_cast<const uint8_t *>(plain.data()), plain.size(), schema, node, &message)) {
		error = String(schema.name) + ": " + String(message.c_str());
		return Dictionary();
	}
	std::vector<std::string> missing;
	sv::missing_required(node, missing);
	sv::fill_required(node);
	PackedStringArray paths;
	for (const std::string &p : missing) paths.push_back(String(p.c_str()));
	Dictionary out;
	Dictionary record = node_to_dict(node);
	out["record"] = record;
	out["summary"] = summary(record);
	out["missing_required"] = paths;
	return out;
}

PackedByteArray save_bytes(const Dictionary &record, bool obscured, const sv::Message &schema, String &error) {
	error = String();
	sv::Node node;
	std::string message;
	if (!dict_to_node(record, schema, node, "", message)) {
		error = String(schema.name) + ": " + String::utf8(message.c_str());
		return PackedByteArray();
	}
	sv::fill_required(node);
	std::string plain = sv::encode(node);
	if (obscured && !plain.empty()) sv::xor_encode(reinterpret_cast<uint8_t *>(&plain[0]), plain.size());
	return bytes_of(plain);
}

}  // namespace

Dictionary D3Game::hero_save_info(const PackedByteArray &bytes, bool obscured) {
	return save_info(bytes, obscured, sv::HERO, hero_summary, error_);
}

Dictionary D3Game::account_save_info(const PackedByteArray &bytes, bool obscured) {
	return save_info(bytes, obscured, sv::ACCOUNT, account_summary, error_);
}

Dictionary D3Game::profile_save_info(const PackedByteArray &bytes, bool obscured) {
	return save_info(bytes, obscured, sv::PROFILE, profile_summary, error_);
}

PackedByteArray D3Game::hero_save_bytes(const Dictionary &record, bool obscured) {
	return save_bytes(record, obscured, sv::HERO, error_);
}

PackedByteArray D3Game::account_save_bytes(const Dictionary &record, bool obscured) {
	return save_bytes(record, obscured, sv::ACCOUNT, error_);
}

PackedByteArray D3Game::profile_save_bytes(const Dictionary &record, bool obscured) {
	return save_bytes(record, obscured, sv::PROFILE, error_);
}

PackedByteArray D3Game::hero_save_new(const Dictionary &hero) {
	error_ = String();
	String name = hero.get("name", String());
	Variant class_gbid = hero.get("class_gbid", Variant());
	if (name.is_empty() || class_gbid.get_type() != Variant::INT) {
		error_ = "hero_save_new needs \"name\" (String) and \"class_gbid\" (int)";
		return PackedByteArray();
	}
	int64_t version = num(hero, "version", 905);
	int64_t id;
	if (hero.has("hero_id")) {
		id = num(hero, "hero_id", 0);
	} else {
		std::vector<uint64_t> taken;
		Array existing = hero.get("existing_ids", Array());
		for (int64_t i = 0; i < existing.size(); i++) taken.push_back(uint64_t(int64_t(existing[i])));
		CharString u = name.utf8();
		id = int64_t(sv::hero_id_for_name(std::string(u.get_data(), size_t(u.length())), taken));
	}
	Dictionary hero_id;
	hero_id["id_high"] = 0;
	hero_id["id_low"] = id;
	Dictionary digest;
	digest["version"] = version;
	digest["hero_id"] = hero_id;
	digest["hero_name"] = name;
	digest["gbid_class"] = class_gbid;
	digest["level"] = 1;
	digest["player_flags"] = num(hero, "flags", 0);
	digest["visual_equipment"] = Dictionary();
	digest["last_played_act"] = 0;
	digest["highest_unlocked_act"] = 0;
	digest["last_played_quest"] = -1;
	digest["last_played_quest_step"] = -1;
	digest["time_played"] = 0;
	digest["create_time"] = num(hero, "create_time", int64_t(std::time(nullptr)));
	if (num(hero, "season_created", 0) != 0) digest["season_created"] = num(hero, "season_created", 0);
	Dictionary handle;
	handle["game_balance_type"] = 7;
	handle["gbid"] = -1;
	Dictionary level;
	level["key"] = sv::attribute_key(sv::SAVED_LEVEL);
	level["value"] = 1;
	Array attributes;
	attributes.push_back(level);
	Dictionary saved_attributes;
	saved_attributes["gb_handle"] = handle;
	saved_attributes["attributes"] = attributes;
	Dictionary record;
	record["version"] = version;
	record["digest"] = digest;
	record["saved_attributes"] = saved_attributes;
	return hero_save_bytes(record, true);
}

PackedByteArray D3Game::account_save_new(int64_t last_played_hero_id) {
	Dictionary hero_id;
	hero_id["id_high"] = 0;
	hero_id["id_low"] = last_played_hero_id;
	Dictionary digest;
	digest["version"] = 116;
	digest["last_played_hero_id"] = hero_id;
	digest["banner_configuration"] = Dictionary();  // every required field 0 / false
	digest["flags"] = 0;
	Dictionary partition;
	partition["partition_id"] = 0;
	partition["saved_attributes"] = Dictionary();
	Array partitions;
	partitions.push_back(partition);
	Dictionary console;
	console["version_required"] = 265;
	Dictionary record;
	record["version"] = 116;
	record["digest"] = digest;
	record["partitions"] = partitions;
	record["console_data"] = console;
	return account_save_bytes(record, true);
}

String D3Game::hero_save_file_name(int64_t hero_id) {
	char buf[32];
	snprintf(buf, sizeof(buf), "%016llx.dat", (unsigned long long)uint64_t(hero_id));
	return String(buf);
}

int64_t D3Game::save_attribute_key(int64_t saved_id, int64_t parameter) {
	return sv::attribute_key(int32_t(saved_id), int32_t(parameter));
}

PackedInt32Array D3Game::save_bits_unpack(const PackedByteArray &bitfield, int64_t leading_null_bytes) {
	PackedInt32Array out;
	if (bitfield.is_empty()) return out;
	for (int32_t i : sv::unpack_bits(bitfield.ptr(), size_t(bitfield.size()), int32_t(leading_null_bytes)))
		out.push_back(i);
	return out;
}

Dictionary D3Game::save_bits_pack(const PackedInt32Array &indices) {
	std::vector<int32_t> list(indices.ptr(), indices.ptr() + indices.size());
	std::sort(list.begin(), list.end());
	list.erase(std::unique(list.begin(), list.end()), list.end());
	list.erase(std::remove_if(list.begin(), list.end(), [](int32_t i) { return i < 0; }), list.end());
	std::string bits;
	int32_t leading = 0;
	sv::pack_bits(list, bits, leading);
	Dictionary out;
	out["bitfield"] = bytes_of(bits);
	out["bitfield_leading_null_bytes"] = leading;
	out["use_bitfield"] = !list.empty() && bits.size() < 4 * list.size();
	return out;
}

void D3Game::_bind_methods() {
	ClassDB::bind_static_method("D3Game", D_METHOD("box_in_view", "corners", "to_view", "tan_x", "tan_y", "near", "far"), &D3Game::box_in_view);
	ClassDB::bind_static_method("D3Game", D_METHOD("any_in_view", "points", "to_view", "tan_x", "tan_y", "near", "far"), &D3Game::any_in_view);
	ClassDB::bind_static_method("D3Game", D_METHOD("save_decode", "stored"), &D3Game::save_decode);
	ClassDB::bind_static_method("D3Game", D_METHOD("save_encode", "plain"), &D3Game::save_encode);
	ClassDB::bind_method(D_METHOD("hero_save_info", "bytes", "obscured"), &D3Game::hero_save_info, DEFVAL(true));
	ClassDB::bind_method(D_METHOD("account_save_info", "bytes", "obscured"), &D3Game::account_save_info, DEFVAL(true));
	ClassDB::bind_method(D_METHOD("profile_save_info", "bytes", "obscured"), &D3Game::profile_save_info, DEFVAL(true));
	ClassDB::bind_method(D_METHOD("hero_save_bytes", "record", "obscured"), &D3Game::hero_save_bytes, DEFVAL(true));
	ClassDB::bind_method(D_METHOD("account_save_bytes", "record", "obscured"), &D3Game::account_save_bytes, DEFVAL(true));
	ClassDB::bind_method(D_METHOD("profile_save_bytes", "record", "obscured"), &D3Game::profile_save_bytes, DEFVAL(true));
	ClassDB::bind_method(D_METHOD("hero_save_new", "hero"), &D3Game::hero_save_new);
	ClassDB::bind_method(D_METHOD("account_save_new", "last_played_hero_id"), &D3Game::account_save_new, DEFVAL(0));
	ClassDB::bind_static_method("D3Game", D_METHOD("hero_save_file_name", "hero_id"), &D3Game::hero_save_file_name);
	ClassDB::bind_static_method("D3Game", D_METHOD("save_attribute_key", "saved_id", "parameter"), &D3Game::save_attribute_key, DEFVAL(-1));
	ClassDB::bind_static_method("D3Game", D_METHOD("save_bits_unpack", "bitfield", "leading_null_bytes"), &D3Game::save_bits_unpack, DEFVAL(0));
	ClassDB::bind_static_method("D3Game", D_METHOD("save_bits_pack", "indices"), &D3Game::save_bits_pack);

	ClassDB::bind_method(D_METHOD("open", "dir"), &D3Game::open);
	ClassDB::bind_method(D_METHOD("is_open"), &D3Game::is_open);
	ClassDB::bind_method(D_METHOD("get_error"), &D3Game::get_error);
	ClassDB::bind_method(D_METHOD("get_build"), &D3Game::get_build);
	ClassDB::bind_method(D_METHOD("archives"), &D3Game::archives);
	ClassDB::bind_method(D_METHOD("warm", "archives"), &D3Game::warm);
	ClassDB::bind_method(D_METHOD("is_warming"), &D3Game::is_warming);
	ClassDB::bind_method(D_METHOD("unread_archives"), &D3Game::unread_archives);
	ClassDB::bind_method(D_METHOD("file_count"), &D3Game::file_count);
	ClassDB::bind_method(D_METHOD("list", "pattern"), &D3Game::list);
	ClassDB::bind_method(D_METHOD("has", "name"), &D3Game::has);
	ClassDB::bind_method(D_METHOD("read", "name"), &D3Game::read);
	ClassDB::bind_method(D_METHOD("sha256", "name"), &D3Game::sha256);
	ClassDB::bind_method(D_METHOD("texture", "name", "level", "face", "z"), &D3Game::texture, DEFVAL(0), DEFVAL(0),
			DEFVAL(0));
	ClassDB::bind_static_method("D3Game", D_METHOD("trim_memory"), &D3Game::trim_memory);
	ClassDB::bind_method(D_METHOD("overlay_times", "name"), &D3Game::overlay_times);
	ClassDB::bind_method(D_METHOD("sample_grids", "name"), &D3Game::sample_grids);
	ClassDB::bind_method(D_METHOD("texture_slices", "name"), &D3Game::texture_slices);
	ClassDB::bind_method(D_METHOD("texture_ready", "name", "mipmaps"), &D3Game::texture_ready, DEFVAL(true));
	ClassDB::bind_method(D_METHOD("texture_info", "name"), &D3Game::texture_info);
	ClassDB::bind_method(D_METHOD("appearance_glb", "name", "low_poly"), &D3Game::appearance_glb, DEFVAL(true));
	ClassDB::bind_method(D_METHOD("appearance_info", "name"), &D3Game::appearance_info);
	ClassDB::bind_method(D_METHOD("actor_info", "name"), &D3Game::actor_info);
	ClassDB::bind_method(D_METHOD("physics_info", "name"), &D3Game::physics_info);
	ClassDB::bind_method(D_METHOD("ragdoll", "appearance"), &D3Game::ragdoll);
	ClassDB::bind_method(D_METHOD("effect_group_info", "name"), &D3Game::effect_group_info);
	ClassDB::bind_method(D_METHOD("appearance_actors", "name"), &D3Game::appearance_actors);
	ClassDB::bind_method(D_METHOD("balance_info", "name"), &D3Game::balance_info);
	ClassDB::bind_method(D_METHOD("monster_info", "name"), &D3Game::monster_info);
	ClassDB::bind_method(D_METHOD("ai_behavior_info", "name"), &D3Game::ai_behavior_info);
	ClassDB::bind_method(D_METHOD("ai_state_info", "name"), &D3Game::ai_state_info);
	ClassDB::bind_method(D_METHOD("treasure_class_info", "name"), &D3Game::treasure_class_info);
	ClassDB::bind_method(D_METHOD("condition_info", "name"), &D3Game::condition_info);
	ClassDB::bind_method(D_METHOD("sound_info", "name"), &D3Game::sound_info);
	ClassDB::bind_method(D_METHOD("sound_sample", "bank", "sample_hash"), &D3Game::sound_sample);
	ClassDB::bind_method(D_METHOD("music_info", "name"), &D3Game::music_info);
	ClassDB::bind_method(D_METHOD("ambient_info", "name"), &D3Game::ambient_info);
	ClassDB::bind_method(D_METHOD("reverb_info", "name"), &D3Game::reverb_info);
	ClassDB::bind_method(D_METHOD("conversation_info", "name"), &D3Game::conversation_info);
	ClassDB::bind_method(D_METHOD("conversation_script", "name"), &D3Game::conversation_script);
	ClassDB::bind_method(D_METHOD("recipe_info", "name"), &D3Game::recipe_info);
	ClassDB::bind_method(D_METHOD("conversations_with", "actor"), &D3Game::conversations_with);
	ClassDB::bind_method(D_METHOD("build_conversation_index"), &D3Game::build_conversation_index);
	ClassDB::bind_method(D_METHOD("adopt_conversation_index", "other"), &D3Game::adopt_conversation_index);
	ClassDB::bind_method(D_METHOD("file_bytes", "name"), &D3Game::file_bytes);
	ClassDB::bind_method(D_METHOD("quest_info", "name"), &D3Game::quest_info);
	ClassDB::bind_method(D_METHOD("act_info", "name"), &D3Game::act_info);
	ClassDB::bind_method(D_METHOD("script_info", "name"), &D3Game::script_info);
	ClassDB::bind_method(D_METHOD("power_script_info", "name"), &D3Game::power_script_info);
	ClassDB::bind_method(D_METHOD("conductor_info", "name"), &D3Game::conductor_info);
	ClassDB::bind_method(D_METHOD("quest_range_info", "name"), &D3Game::quest_range_info);
	ClassDB::bind_method(D_METHOD("conversation_list_info", "name"), &D3Game::conversation_list_info);
	ClassDB::bind_static_method("D3Game", D_METHOD("gbid", "name"), &D3Game::gbid);
	ClassDB::bind_method(D_METHOD("world_info", "name", "placed", "labels"), &D3Game::world_info, DEFVAL(Array()),
			DEFVAL(Dictionary()));
	ClassDB::bind_static_method("D3Game", D_METHOD("run_label_rules", "rules", "potential", "places", "game"),
			&D3Game::run_label_rules);
	ClassDB::bind_method(D_METHOD("marker_set_info", "name"), &D3Game::marker_set_info);
	ClassDB::bind_method(D_METHOD("weather_info", "name"), &D3Game::weather_info);
	ClassDB::bind_method(D_METHOD("lore_info", "name"), &D3Game::lore_info);
	ClassDB::bind_method(D_METHOD("tutorial_info", "name"), &D3Game::tutorial_info);
	ClassDB::bind_method(D_METHOD("observer_info", "name"), &D3Game::observer_info);
	ClassDB::bind_method(D_METHOD("surface_info", "name"), &D3Game::surface_info);
	ClassDB::bind_method(D_METHOD("material_info", "name"), &D3Game::material_info);
	ClassDB::bind_method(D_METHOD("ui_info", "name"), &D3Game::ui_info);
	ClassDB::bind_method(D_METHOD("font_info", "name"), &D3Game::font_info);
	ClassDB::bind_method(D_METHOD("anim2d_info", "name"), &D3Game::anim2d_info);
	ClassDB::bind_method(D_METHOD("explosion_info", "name"), &D3Game::explosion_info);
	ClassDB::bind_method(D_METHOD("shake_info", "name"), &D3Game::shake_info);
	ClassDB::bind_method(D_METHOD("cloth_info", "name"), &D3Game::cloth_info);
	ClassDB::bind_method(D_METHOD("trail_info", "name"), &D3Game::trail_info);
	ClassDB::bind_method(D_METHOD("ui_key", "text"), &D3Game::ui_key);
	ClassDB::bind_method(D_METHOD("rope_info", "name"), &D3Game::rope_info);
	ClassDB::bind_method(D_METHOD("string_list", "name"), &D3Game::string_list);
	ClassDB::bind_method(D_METHOD("particle_info", "name"), &D3Game::particle_info);
	ClassDB::bind_method(D_METHOD("power_info", "name"), &D3Game::power_info);
	ClassDB::bind_method(D_METHOD("formula_table", "row", "column"), &D3Game::formula_table);
	ClassDB::bind_method(D_METHOD("formula_run", "code", "values", "random_mode", "seed"),
			&D3Game::formula_run, DEFVAL(Dictionary()), DEFVAL(String()), DEFVAL(0));
	ClassDB::bind_method(D_METHOD("power_evaluate", "name", "tag", "values", "random_mode", "seed"),
			&D3Game::power_evaluate, DEFVAL(Dictionary()), DEFVAL(String()), DEFVAL(0));
	ClassDB::bind_method(D_METHOD("power_disassemble", "name", "tag"), &D3Game::power_disassemble);
	ClassDB::bind_method(D_METHOD("skill_kit_info", "name"), &D3Game::skill_kit_info);
	ClassDB::bind_static_method("D3Game", D_METHOD("hash33", "text"), &D3Game::hash33);
	ClassDB::bind_method(D_METHOD("light_info", "name"), &D3Game::light_info);
	ClassDB::bind_method(D_METHOD("scene_navigation", "name"), &D3Game::scene_navigation);
	ClassDB::bind_method(D_METHOD("collision_triangles", "name"), &D3Game::collision_triangles);
	ClassDB::bind_method(D_METHOD("animation_glb", "ani_name", "app_name"), &D3Game::animation_glb);
	ClassDB::bind_method(D_METHOD("animation_info", "ani_name"), &D3Game::animation_info);
	ClassDB::bind_method(D_METHOD("overlay_pose", "skeleton", "anim", "bones", "weights", "time", "amount"), &D3Game::overlay_pose);
	ClassDB::bind_method(D_METHOD("sno_name", "group", "handle"), &D3Game::sno_name);
	ClassDB::bind_method(D_METHOD("sno_handle", "group", "name"), &D3Game::sno_handle);
	ClassDB::bind_method(D_METHOD("sno_group", "pattern"), &D3Game::sno_group);
	ClassDB::bind_method(D_METHOD("material_pass", "shader_map"), &D3Game::material_pass);
	ClassDB::bind_static_method("D3Game", D_METHOD("white_alpha", "coverage"), &D3Game::white_alpha);
	ClassDB::bind_method(D_METHOD("index_size"), &D3Game::index_size);
	ClassDB::bind_method(D_METHOD("index_unread"), &D3Game::index_unread);
}

}  // namespace godot
