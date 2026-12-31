#include "animation.h"
#include "tags.h"
#include "view.h"

#include <algorithm>
#include <cmath>
#include <cstring>

namespace d3 {

namespace {

using namespace bin;

const uint32_t SIGNATURE = 0xDEADBEEF;
const uint64_t PERMUTATION_SIZE = 360;
const uint64_t ATTACHMENT_SIZE = 192;
const uint64_t CURVE_ENTRY_SIZE = 16;
const uint64_t BLEND_WEIGHT_SIZE = 8;
const uint64_t NONLINEAR_SIZE = 12;
const uint64_t PS3_ANI_HEAD = 0x50;
const uint32_t SWITCH_TABLE_AT = 0x38;

void check_header(const uint8_t *data, size_t size, const std::string &build) {
	if (build != "ps3" && build != "switch" && build != "x360") {
		raise("unknown build " + build);
	}
	if (size < 0x1C) {
		raise("file of " + std::to_string(size) + " bytes is too short for an SNO header");
	}
	View view{ data, size, build != "switch" };
	if (view.u32(0) != SIGNATURE) {
		raise("bad SNO signature");
	}
}

std::vector<uint8_t> bytes_of(const View &v) { return std::vector<uint8_t>(v.data, v.data + v.size); }

AniPermutation read_permutation(const View &r) {
	AniPermutation p;
	p.flags = r.u32(0);
	r.need(0x04, 68, "permutation name");
	const char *name = reinterpret_cast<const char *>(r.data + 0x04);
	p.name.assign(name, strnlen(name, 68));
	p.frame_rate = r.f32(0x48);
	p.bone_count = r.u32(0x78);
	p.blend_weight_count = r.u32(0x90);
	p.keyframes = r.u32(0xA8);
	p.attachment_count = r.u32(0x12C);
	for (int i = 0; i < 3; i++) {
		p.average_velocity[i] = r.f32(0x148 + 4 * i);
	}
	p.weight = r.i32(0x64);
	p.blend_time = r.i32(0x5C);
	p.from_blend_time = r.i32(0x60);
	p.speed_min = r.f32(0x68);
	p.speed_delta = r.f32(0x6C);
	p.ragdoll_velocity = r.f32(0x70);
	p.ragdoll_momentum = r.f32(0x74);
	for (int i = 0; i < 4; i++) {
		p.contact_keyframes[i] = r.f32(0xE0 + 4 * i);
	}
	p.earliest_interrupt = r.f32(0x120);
	return p;
}

// _sized: a pair in the permutation record whose size must be exactly `size`
View sized(const View &view, const View &record, uint64_t at, uint64_t size, const char *what) {
	Pair pair = record.pair(at, what);
	if (pair.size != size) {
		raise(std::string(what) + ": pair size " + std::to_string(pair.size) + ", expected " + std::to_string(size));
	}
	return view.pair_data(pair, what);
}

void read_switch_data(const View &view, const View &r, AniPermutation &perm) {
	uint64_t bones = perm.bone_count;
	if (perm.blend_weight_count != 0 && perm.blend_weight_count != bones) {
		raise("blend weight count " + std::to_string(perm.blend_weight_count));
	}
	View hashes = sized(view, r, 0x7C, 4 * bones, "bone hashes");
	perm.track_hashes.clear();
	for (uint64_t i = 0; i < bones; i++) {
		perm.track_hashes.push_back(hashes.u32(4 * i));
	}
	View blend = sized(view, r, 0x98, BLEND_WEIGHT_SIZE * perm.blend_weight_count, "blend weights");
	perm.blend_weights.clear();
	for (uint64_t i = 0; i < 2 * uint64_t(perm.blend_weight_count); i++) {
		perm.blend_weights.push_back(blend.f32(4 * i));
	}
	const struct {
		uint64_t at;
		const char *name;
		std::vector<std::vector<uint8_t>> AniPermutation::*blobs;
	} tables[] = { { 0xAC, "translation table", &AniPermutation::translation },
		{ 0xC0, "rotation table", &AniPermutation::rotation }, { 0xD0, "scale table", &AniPermutation::scale } };
	for (const auto &t : tables) {
		std::vector<std::vector<uint8_t>> &blobs = perm.*(t.blobs);
		blobs.assign(size_t(bones), {});
		if (r.pair(t.at).size == 0) {
			continue;  // no table at all
		}
		View table = sized(view, r, t.at, CURVE_ENTRY_SIZE * bones, t.name);
		for (uint64_t track = 0; track < bones; track++) {
			blobs[size_t(track)] = bytes_of(view.pair_data(table.pair(track * CURVE_ENTRY_SIZE), "curve blob"));
		}
	}
	View events = sized(view, r, 0x124, ATTACHMENT_SIZE * perm.attachment_count, "attachments");
	perm.events.clear();
	for (uint64_t i = 0; i < perm.attachment_count; i++) {
		uint64_t at = ATTACHMENT_SIZE * i;
		AniEvent e;
		e.keyframe = events.f32(at);
		e.trigger = events.i32(at + 0x4);
		// the chance byte (+8, three padding bytes after it): 0 never; else a random 0..254 <= byte, so
		// (byte + 1) / 255 of the time, 255 always (the 0..254 range as described, ours)
		events.need(at + 0x8, 1, "chance");
		e.chance_byte = events.data[at + 0x8];  // one byte, either byte order
		e.chance = e.chance_byte == 0 ? 0.0f : std::min(1.0f, float(e.chance_byte + 1) / 255.0f);
		e.delay_min = events.i32(at + 0xC);
		e.delay_delta = events.i32(at + 0x10);
		e.attach = events.i32(at + 0x2C);
		e.look = events.u32(at + 0x60);
		if (events.i32(at + 0x94) != 0) {
			e.particle_scalar = events.f32(at + 0x98);
		}
		e.hardpoint = events.u32(at + 0x48);
		e.hardpoint2 = events.u32(at + 0x54);
		e.group = events.i32(at + 0x30);
		e.handle = events.i32(at + 0x34);
		e.footstep = events.i32(at + 0xA4);
		e.trigger_flags = events.u32(at + 0x80);
		e.ignore_owner_scale = events.i32(at + 0x84) != 0;
		e.scale = events.f32(at + 0x8C);
		e.actor_life = events.i32(at + 0xAC);
		if (e.trigger == 32) {
			e.flash_add = events.u32(at + 0xB0);
			e.flash_add_ticks = events.i32(at + 0xB4);
			e.flash_mul = events.u32(at + 0xB8);
			e.flash_mul_ticks = events.i32(at + 0xBC);
		}
		perm.events.push_back(e);
	}
	View nonlinear = sized(view, r, 0x138, NONLINEAR_SIZE * perm.keyframes, "nonlinear offsets");
	perm.nonlinear.clear();
	for (uint64_t i = 0; nonlinear.size && i < 3 * uint64_t(perm.keyframes); i++) {
		perm.nonlinear.push_back(nonlinear.f32(4 * i));
	}
	perm.has_data = true;
}

// --- .can (big-endian on ps3 and x360) ---

struct CanPermutation {
	std::vector<uint32_t> track_hashes;
	uint64_t blend_weights = 0, attachments = 0, nonlinear = 0;
	std::vector<std::vector<uint8_t>> translation, rotation, scale;
};

View can_section(const View &view, uint64_t &pos, uint64_t width, const char *what) {
	uint32_t size = view.u32(pos, what);
	if (size % width) {
		raise(std::string(what) + ": size " + std::to_string(size) + " is not a multiple of " + std::to_string(width));
	}
	view.need(pos + 4, size, what);
	View out = view.sub(pos + 4, size);
	pos += 4 + size;
	return out;
}

std::vector<std::vector<uint8_t>> can_curves(const View &view, uint64_t &pos, size_t tracks, const char *what) {
	uint64_t start = pos;
	View table_raw = can_section(view, pos, CURVE_ENTRY_SIZE, what);
	std::vector<std::vector<uint8_t>> blobs(tracks);
	if (table_raw.size == 0) {
		return blobs;  // no table at all
	}
	if (table_raw.size != CURVE_ENTRY_SIZE * tracks) {
		raise(std::string(what) + ": " + std::to_string(table_raw.size) + " table bytes for " + std::to_string(tracks) +
				" tracks");
	}
	uint64_t table = start + 4;
	uint64_t cursor = table_raw.size;
	for (size_t track = 0; track < tracks; track++) {
		uint64_t at = track * CURVE_ENTRY_SIZE;
		uint32_t offset = table_raw.u32(at), size = table_raw.u32(at + 4);
		if (table_raw.u32(at + 8) || table_raw.u32(at + 12)) {
			raise(std::string(what) + ": entry " + std::to_string(track) + " has non-zero reserved words");
		}
		if (size == 0) {
			continue;
		}
		uint64_t expected = (cursor + 7) & ~uint64_t(7);
		if (offset != expected) {
			raise(std::string(what) + ": blob " + std::to_string(track) + " at " + std::to_string(offset) + ", expected " +
					std::to_string(expected));
		}
		view.need(table + offset, size, what);
		blobs[track] = bytes_of(view.sub(table + offset, size));
		cursor = uint64_t(offset) + size;
	}
	pos = table + cursor;
	return blobs;
}

std::vector<CanPermutation> parse_can(const uint8_t *data, size_t size) {
	View view{ data, size, true };
	std::vector<CanPermutation> out;
	uint64_t pos = 0;
	while (pos < size) {
		CanPermutation p;
		View hashes = can_section(view, pos, 4, "bone hashes");
		size_t tracks = hashes.size / 4;
		for (size_t i = 0; i < tracks; i++) {
			p.track_hashes.push_back(hashes.u32(4 * i));
		}
		p.blend_weights = can_section(view, pos, BLEND_WEIGHT_SIZE, "blend weights").size / BLEND_WEIGHT_SIZE;
		p.translation = can_curves(view, pos, tracks, "translation");
		p.rotation = can_curves(view, pos, tracks, "rotation");
		p.scale = can_curves(view, pos, tracks, "scale");
		p.attachments = can_section(view, pos, ATTACHMENT_SIZE, "attachments").size / ATTACHMENT_SIZE;
		p.nonlinear = can_section(view, pos, NONLINEAR_SIZE, "nonlinear offsets").size / NONLINEAR_SIZE;
		out.push_back(std::move(p));
	}
	return out;
}

void merge_can(AniFile &ani, std::vector<CanPermutation> &can) {
	if (can.size() != ani.permutations.size()) {
		raise(".can has " + std::to_string(can.size()) + " permutations, .ani " + std::to_string(ani.permutations.size()));
	}
	for (size_t i = 0; i < can.size(); i++) {
		AniPermutation &perm = ani.permutations[i];
		CanPermutation &part = can[i];
		if (part.track_hashes.size() != perm.bone_count || part.blend_weights != perm.blend_weight_count ||
				part.attachments != perm.attachment_count || part.nonlinear != perm.keyframes) {
			raise(".can counts differ from .ani counts");
		}
		perm.track_hashes = std::move(part.track_hashes);
		perm.translation = std::move(part.translation);
		perm.rotation = std::move(part.rotation);
		perm.scale = std::move(part.scale);
		perm.has_data = true;
	}
}

// --- curves ---

int key_width(uint32_t keyframes) {
	if (keyframes < 256) {
		return 1;
	}
	return keyframes <= 65535 ? 2 : 4;
}

uint64_t align(uint64_t value, uint64_t alignment) { return (value + alignment - 1) / alignment * alignment; }

uint32_t key_at(const View &v, uint64_t pos, int width) {
	if (width == 1) {
		v.need(pos, 1, "curve frames");
		return v.data[pos];
	}
	return width == 2 ? v.u16(pos, "curve frames") : v.u32(pos, "curve frames");
}

std::vector<uint32_t> read_frames(const View &v, uint64_t pos, uint32_t count, int width, uint32_t keyframes) {
	v.need(pos, uint64_t(count) * width, "curve frames");
	std::vector<uint32_t> frames(count);
	for (uint32_t i = 0; i < count; i++) {
		frames[i] = key_at(v, pos + uint64_t(i) * width, width);
	}
	if (frames[0] != 0) {
		raise("first key is at frame " + std::to_string(frames[0]));
	}
	for (uint32_t i = 1; i < count; i++) {
		if (frames[i - 1] >= frames[i]) {
			raise("key frames are not strictly ascending");
		}
	}
	if (count >= 2 && frames[count - 1] != keyframes - 1) {
		raise("last key at " + std::to_string(frames[count - 1]) + ", expected " + std::to_string(keyframes - 1));
	}
	return frames;
}

uint32_t key_count(const View &v, int width) {
	uint32_t count = key_at(v, 0, width);
	if (count == 0) {
		raise("non-empty curve with no keys");
	}
	return count;
}

int codec_of(const View &v, int width) {
	v.need(uint64_t(width), 1, "curve codec");
	int codec = v.data[width];
	return codec == 1 || codec == 2 ? codec : 4;
}

void check_blob_end(const View &blob, uint64_t needed) {
	if (!(needed <= blob.size && blob.size <= align(needed, 4))) {
		raise("curve blob of " + std::to_string(blob.size) + " bytes, needed " + std::to_string(needed));
	}
}

double component(const View &v, uint64_t pos, int codec) {
	if (codec == 1) {
		v.need(pos, 1, "curve values");
		return v.data[pos];
	}
	return codec == 2 ? double(v.u16(pos, "curve values")) : double(v.f32(pos, "curve values"));
}

double to_f32(double v) { return double(float(v)); }

AniCurve decode_translation(const std::vector<uint8_t> &blob, uint32_t keyframes, bool big) {
	AniCurve c;
	if (blob.empty()) {
		return c;
	}
	View v{ blob.data(), blob.size(), big };
	int width = key_width(keyframes);
	uint32_t count = key_count(v, width);
	int codec = codec_of(v, width);
	double base[3] = { 0, 0, 0 };
	uint64_t frames_at = 2 * uint64_t(width);
	if (count >= 2) {
		uint64_t base_at = align(uint64_t(width) + 1, 4);
		for (int i = 0; i < 3; i++) {
			base[i] = v.f32(base_at + 4 * i, "curve base");
		}
		frames_at = base_at + 12;
	}
	c.frames = read_frames(v, frames_at, count, width, keyframes);
	uint64_t values_at = align(frames_at + uint64_t(count) * width, uint64_t(codec));
	v.need(values_at, uint64_t(count) * 3 * codec, "curve values");
	c.values.resize(size_t(count) * 3);
	for (size_t i = 0; i < c.values.size(); i++) {
		double x = component(v, values_at + i * codec, codec);
		if (codec == 1) {
			c.values[i] = base[i % 3] + x / 127 - 1;
		} else if (codec == 2) {
			c.values[i] = base[i % 3] + x / 32767 - 1;
		} else {
			c.values[i] = base[i % 3] + x;
		}
	}
	check_blob_end(v, values_at + uint64_t(count) * 3 * codec);
	return c;
}

AniCurve decode_rotation(const std::vector<uint8_t> &blob, uint32_t keyframes, bool big) {
	AniCurve c;
	if (blob.empty()) {
		return c;
	}
	View v{ blob.data(), blob.size(), big };
	int width = key_width(keyframes);
	uint32_t count = key_count(v, width);
	c.frames = read_frames(v, uint64_t(width), count, width, keyframes);
	uint64_t values_at = align(uint64_t(width) * (uint64_t(count) + 1), 2);
	v.need(values_at, uint64_t(count) * 8, "curve values");
	const double unit = to_f32(1.0 / 32767);
	c.values.resize(size_t(count) * 4);
	for (size_t i = 0; i < c.values.size(); i++) {
		c.values[i] = to_f32(v.i16(values_at + 2 * i) * unit);
	}
	check_blob_end(v, values_at + uint64_t(count) * 8);
	return c;
}

AniCurve decode_scale(const std::vector<uint8_t> &blob, uint32_t keyframes, bool big) {
	AniCurve c;
	if (blob.empty()) {
		return c;
	}
	View v{ blob.data(), blob.size(), big };
	int width = key_width(keyframes);
	uint32_t count = key_count(v, width);
	int codec = codec_of(v, width);
	uint64_t frames_at = align(uint64_t(width) + 1, uint64_t(width));
	c.frames = read_frames(v, frames_at, count, width, keyframes);
	uint64_t values_at = align(frames_at + uint64_t(count) * width, uint64_t(codec));
	v.need(values_at, uint64_t(count) * codec, "curve values");
	double divisor = codec == 1 ? 127 : codec == 2 ? 32767 : 1;
	c.values.resize(count);
	for (size_t i = 0; i < count; i++) {
		c.values[i] = component(v, values_at + i * codec, codec) / divisor;
	}
	check_blob_end(v, values_at + uint64_t(count) * codec);
	return c;
}

// --- tag maps (power.py read_tag_map, type 7 accepted) ---

std::vector<AnimTag> read_tag_map(const View &view, uint64_t at, const std::string &name) {
	std::vector<AnimTag> out;
	Pair pair = view.pair(at, "tag map pair");
	if (pair.size == 0) {
		return out;
	}
	view.pair_data(pair, "tag map");
	read_tag_records(view, pair.file_offset(), pair.file_offset() + pair.size, name, true, out);
	return out;
}

template <typename F>
bool guarded(std::string *error, F body) {
	try {
		body();
		return true;
	} catch (const FormatError &e) {
		if (error) {
			*error = e.what();
		}
		return false;
	}
}

}  // namespace

bool parse_ani(const uint8_t *data, size_t size, const std::string &build, const uint8_t *can, size_t can_size,
		AniFile &ani, std::string *error) {
	ani = AniFile();
	bool ok = guarded(error, [&] {
		check_header(data, size, build);
		View view{ data, size, build != "switch" };
		ani.build = build;
		ani.big = view.big;
		ani.version = view.u32(4);
		Pair table_pair = view.pair(0x28, "permutation table pair");
		uint64_t count, table_at;
		if (build != "switch") {  // x360 .ani is the ps3 form, its data in the .can
			if (size < PS3_ANI_HEAD || (size - PS3_ANI_HEAD) % PERMUTATION_SIZE) {
				raise("ps3 .ani of " + std::to_string(size) + " bytes is not 0x50 + 360 * n");
			}
			count = (size - PS3_ANI_HEAD) / PERMUTATION_SIZE;
			table_at = 0x10 + 0x40;
		} else {
			if (table_pair.size % PERMUTATION_SIZE) {
				raise("permutation table size " + std::to_string(table_pair.size));
			}
			count = table_pair.size / PERMUTATION_SIZE;
			table_at = table_pair.file_offset();
		}
		view.need(table_at, count * PERMUTATION_SIZE, "permutation table");
		for (uint64_t i = 0; i < count; i++) {
			View r = view.sub(table_at + i * PERMUTATION_SIZE, PERMUTATION_SIZE);
			AniPermutation perm = read_permutation(r);
			if (build == "switch") {
				read_switch_data(view, r, perm);
			}
			ani.permutations.push_back(std::move(perm));
		}
		ani.flags = view.u32(0x1C);
		ani.playback_mode = view.u32(0x20);
		ani.appearance_handle = view.i32(0x24);
		if (can != nullptr) {
			std::vector<CanPermutation> parts = parse_can(can, can_size);
			merge_can(ani, parts);
		}
	});
	if (!ok) {
		ani = AniFile();
	}
	return ok;
}

bool decode_permutation(const AniPermutation &perm, bool big, DecodedPermutation &out, std::string *error) {
	out = DecodedPermutation();
	bool ok = guarded(error, [&] {
		if (!perm.has_data) {
			raise("permutation " + perm.name + " has no data: its .can is missing");
		}
		for (const auto &blob : perm.translation) {
			out.translation.push_back(decode_translation(blob, perm.keyframes, big));
		}
		for (const auto &blob : perm.rotation) {
			out.rotation.push_back(decode_rotation(blob, perm.keyframes, big));
		}
		for (const auto &blob : perm.scale) {
			out.scale.push_back(decode_scale(blob, perm.keyframes, big));
		}
	});
	if (!ok) {
		out = DecodedPermutation();
	}
	return ok;
}

bool parse_anim_set(const uint8_t *data, size_t size, const std::string &build, AnimSetFile &set, std::string *error) {
	set = AnimSetFile();
	bool ok = guarded(error, [&] {
		check_header(data, size, build);
		View view{ data, size, build != "switch" };
		set.default_map = read_tag_map(view, 0x20, "default");
		int slots = build == "ps3" ? 19 : 28;
		for (int i = 0; i < slots; i++) {
			set.weapons.push_back(read_tag_map(view, 0x30 + 16 * uint64_t(i), "weapon" + std::to_string(i)));
		}
		set.parent = view.i32(0x1C);
	});
	if (!ok) {
		set = AnimSetFile();
	}
	return ok;
}

void read_msg_event(const View &view, uint64_t at, EffectItem &it) {
	ActorEvent &e = it.event;
	view.need(at, MSG_EVENT_SIZE, "message triggered event");
	e.message = view.i32(at, "dwMsgKey");
	e.chance_byte = view.data[at + 8];  // one byte, either byte order
	e.trigger = view.i32(at + 4, "eType");
	it.delay_min = view.i32(at + 12, "dwDelayMin") / 60.0f;
	it.delay_delta = view.i32(at + 16, "dwDelayDelta") / 60.0f;
	it.repeat_min = view.i32(at + 20, "dwRepeatTimeMin") / 60.0f;
	it.repeat_delta = view.i32(at + 24, "dwRepeatTimeDelta") / 60.0f;
	it.min_speed = view.i32(at + 156, "fUseMinimumSpeed") != 0 ? view.f32(at + 160, "flMinimumSpeed") : 0.0f;
	e.attach = view.i32(at + 44, "eAttachmentType");
	e.group = view.i32(at + 48, "snoname group");
	e.handle = view.i32(at + 52, "snoname handle");
	e.hardpoint = view.u32(at + 72, "hardpoint hash");
	e.hardpoint2 = view.u32(at + 84, "second hardpoint hash");
	e.look = view.u32(at + 96, "look hash");
	e.anim_tag = int32_t(view.u32(at + 112, "dwAnimTag"));
	e.trigger_flags = view.u32(at + 128, "dwTriggerFlags");
	e.ignore_owner_scale = view.i32(at + 132, "fIgnoreOwnerScale") != 0;
	e.ignore_owner_alpha = view.i32(at + 136, "fIgnoreOwnerAlpha") != 0;
	e.scale = view.f32(at + 140, "flScale");
	e.fade_time = view.f32(at + 144, "flFadeTime");
	e.event_id = view.i32(at + 56, "dwID");
	e.pin = view.i32(at + 60, "dwPinFlags");
	e.constraint = view.u32(at + 104, "constraint hash");
	e.alpha = view.f32(at + 116, "flAlpha");
	e.impulse_min = view.f32(at + 28, "impulse min");
	e.impulse_delta = view.f32(at + 32, "impulse delta");
	e.material = view.i32(at + 36, "condition material");
	e.use_particle_scalar = view.i32(at + 148, "fUseParticleScalar") != 0;
	e.particle_scalar = view.f32(at + 152, "flParticleScalar");
	e.actor_life = view.i32(at + 172, "dwSpawnedActorLife");
	if (e.trigger == 32) {  // hit flash: the event ends with its colours and ticks
		e.flash_add = view.u32(at + 0xB0, "flash add colour");
		e.flash_add_ticks = view.i32(at + 0xB4, "flash add ticks");
		e.flash_mul = view.u32(at + 0xB8, "flash multiply colour");
		e.flash_mul_ticks = view.i32(at + 0xBC, "flash multiply ticks");
	}
}

bool parse_effect_group(const uint8_t *data, size_t size, const std::string &build, EffectGroup &group, std::string *error) {
	return guarded(error, [&] {
		check_header(data, size, build);
		View view{ data, size, build != "switch" };
		group.flags = view.u32(0x10 + 12, "dwEffectFlags");
		group.min_pick = view.i32(0x10 + 40, "nMinToPick");
		group.max_pick = view.i32(0x10 + 44, "nMaxToPick");
		group.weight_method = view.i32(0x10 + 48, "nEffectWeightMethod");
		group.power = view.i32(0x10 + 52, "snoPower");
		Pair items = view.pair(0x10 + 16, "ptEffects pair");
		if (items.size) {
			view.pair_data(items, "ptEffects");
			if (items.size % 200) {
				raise("effect items are not whole 200-byte records");
			}
			for (uint64_t at = items.file_offset(); at < items.file_offset() + items.size; at += 200) {
				EffectItem it;
				it.weight = view.i32(at, "dwWeight");
				it.when_look = view.u32(at + 4, "look");
				read_msg_event(view, at + 8, it);
				group.items.push_back(it);
			}
		}
	});
}

bool parse_actor_links(const uint8_t *data, size_t size, const std::string &build, ActorLinks &links, std::string *error) {
	links = ActorLinks();
	return guarded(error, [&] {
		check_header(data, size, build);
		View view{ data, size, build != "switch" };
		links.appearance = view.i32(0x10 + 0x14, "appearance_ref");
		links.anim_set = view.i32(0x10 + 0x68, "anim_set_ref");
		links.type = view.i32(0x10 + 16, "eType");
		links.physics_mesh = view.i32(0x10 + 0x18, "physics_mesh_ref");
		links.physics = view.i32(0x10C, "physics_ref");
		links.material = view.i32(0x114, "material");
		links.explosion_factor = view.f32(0x118, "explosion_factor");
		links.wind_factor = view.f32(0x11C, "wind_factor");
		links.ragdoll_response = view.f32(0x120, "ragdoll_response");
		links.monster = view.i32(0x10 + 0x74, "monster_ref");
		links.flags = view.u32(0x10 + 0xC, "flags");
		for (uint64_t k = 0; k < 3; k++) {
			links.cylinder_base[k] = view.f32(0x10 + 0x1C + 4 * k, "bound_cylinder_base");
			links.box_min[k] = view.f32(0x10 + 0x40 + 4 * k, "bound_box_min");
			links.box_extent[k] = view.f32(0x10 + 0x4C + 4 * k, "bound_box_extent");
		}
		links.cylinder_height = view.f32(0x10 + 0x28, "bound_cylinder_height");
		for (uint64_t k = 0; k < 7; k++) {
			links.inv_images[k][0] = view.i32(0x10 + 0x160 + 8 * k, "inv_image");
			links.inv_images[k][1] = view.i32(0x10 + 0x164 + 8 * k, "inv_image_female");
		}
		links.cylinder_radius = view.f32(0x10 + 0x2C, "bound_cylinder_radius");
		links.anim_tree = view.i32(0x10 + 0x6C, "anim_tree");
		links.collision_stops = view.u32(0x10 + 0x114 + 0x8, "collision no-overlap flags");
		links.collision_kind = view.u32(0x10 + 0x114 + 0xC, "collision kind flags");
		Pair events = view.pair(0x10 + 0x78, "events pair");
		if (events.size) {
			view.pair_data(events, "events");
			if (events.size % 192) {
				raise("actor events are not whole 192-byte records");
			}
			for (uint64_t at = events.file_offset(); at < events.file_offset() + events.size; at += 192) {
				EffectItem it;  // the same record as an effect group's
				read_msg_event(view, at, it);
				it.event.delay = it.delay_min;
				it.event.delay_delta = it.delay_delta;
				links.events.push_back(it.event);
			}
		}
		for (const AnimTag &t : read_tag_map(view, 0x10 + 0x58, "actor")) {
			if (t.tag == 0x10301) {  // TAG_ACTOR_GIZMO_TYPE (d3sno cov_tags)
				links.gizmo_type = t.value;
			}
			if (t.tag == 0x10007 && t.type == 1) {  // TAG_ACTOR_SCALE_MIN
				links.scale_min = t.as_float();
			}
			if (t.tag == 0x10008 && t.type == 1) {  // TAG_ACTOR_SCALE_DELTA
				links.scale_delta = t.as_float();
			}
			if (t.type == 2 && t.value != -1) {
				links.sno_tags.emplace_back(t.tag, t.value);
			} else if (t.type == 1) {
				links.float_tags.emplace_back(t.tag, t.as_float());
			} else if (t.type != 2 && t.type != 4) {
				links.int_tags.emplace_back(t.tag, t.value);
			}
		}
		struct Row {
			uint32_t hash, padding;
			int32_t weight;
		};
		std::vector<Row> rows;
		for (uint64_t k = 0; k < 8; k++) {
			uint64_t at = 0x10 + 0x9C + 12 * k;
			rows.push_back({ view.u32(at, "look_hash"), view.u32(at + 4, "look_hash_padding"), view.i32(at + 8, "look_weight") });
		}
		while (!rows.empty() && !rows.back().hash && !rows.back().padding && !rows.back().weight) {
			rows.pop_back();
		}
		for (const Row &r : rows) {
			links.looks.emplace_back(r.hash, r.weight);
		}
	});
}

}  // namespace d3
