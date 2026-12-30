#include "particle.h"
#include "view.h"

namespace d3 {

namespace {

using namespace bin;

const uint32_t SIGNATURE = 0xDEADBEEF;
const uint64_t RECORD = 0x10;
const uint64_t RECORD_SIZE = 704;  // layouts.tsv: nx particle RECORD SIZE
const uint64_t CURVE_SIZE = 0x30;
const uint64_t CURVE_NODES = 0x28;
const uint64_t TEXTURE_ENTRY = 0x20;
const uint64_t BLOCK_BYTES = 144;
const uint64_t EXTENDED_SIZE = 0xC0;  // d3sno f62 ExtendedPath_Console: 12 curve lists of 16 bytes

// How a curve's stored values are read and scaled (d3sno particle._KINDS).
enum class Kind { Float, Int, Time, Angle, Velocity, AngularVelocity, Vector, VelocityVector, AccelVector, Colour };

struct Spec {
	const char *key;
	uint64_t at;  // the record-relative offset of the list's pair (layouts.tsv), or within the extended record
	bool particle;
	Kind kind;
};

// layouts.tsv nx particle: the pair:curve rows
const Spec CURVES[] = {
	{ "emitter_radius", 0xE8, false, Kind::Float },
	{ "emitter_height", 0xF0, false, Kind::Float },
	{ "emitter_box_extents", 0xF8, false, Kind::Vector },
	{ "system_scale", 0x118, false, Kind::Float },
	{ "system_count", 0x128, false, Kind::Int },
	{ "system_alpha", 0x138, false, Kind::Float },
	{ "particle_duration", 0x148, false, Kind::Time },
	{ "initial_scale", 0x158, false, Kind::Float },
	{ "initial_source_relative_spread", 0x168, false, Kind::Angle },
	{ "system_spawn_rate", 0x178, false, Kind::Velocity },
	{ "system_speed_duration_factor", 0x188, false, Kind::Velocity },
	{ "particle_color", 0x198, true, Kind::Colour },
	{ "particle_alpha", 0x1A8, true, Kind::Float },
	{ "particle_scale", 0x1B8, true, Kind::Float },
	{ "particle_stretch", 0x1C8, true, Kind::Float },
	{ "angular_position", 0x1D8, true, Kind::Angle },
	{ "angular_velocity", 0x1E8, true, Kind::AngularVelocity },
	{ "orientation_axis", 0x1F8, true, Kind::Vector },
	{ "motion_cylinder_radial_vel", 0x208, true, Kind::Velocity },
	{ "motion_cylinder_angle_vel", 0x218, true, Kind::AngularVelocity },
	{ "motion_cylinder_axis", 0x228, true, Kind::Vector },
	{ "motion_cartesian_pos", 0x238, true, Kind::Vector },
	{ "motion_cartesian_vel", 0x248, true, Kind::VelocityVector },
	{ "motion_cartesian_acc", 0x258, true, Kind::AccelVector },
	{ "motion_relative_cartesian_pos", 0x268, true, Kind::Vector },
	{ "motion_relative_cartesian_vel", 0x278, true, Kind::VelocityVector },
};
const uint64_t EXTENDED_PAIR = 0x288;
// f62 ExtendedPath_Console: each list's 16-byte slot, its pair at +8
const Spec EXTENDED[] = {
	{ "ext_initial_source_relative_velocity", 0, false, Kind::VelocityVector },
	{ "ext_initial_world_relative_velocity", 16, false, Kind::VelocityVector },
	{ "ext_system_speed_spawn_rate", 32, false, Kind::Velocity },
	{ "ext_particle_alpha_aux", 48, true, Kind::Float },
	{ "ext_orientation_velocity", 64, true, Kind::AngularVelocity },
	{ "ext_orientation_position", 80, true, Kind::Angle },
	{ "ext_motion_cylinder_radial_pos", 96, true, Kind::Float },
	{ "ext_motion_sphere_radial_pos", 112, true, Kind::Float },
	{ "ext_motion_sphere_radial_vel", 128, true, Kind::Velocity },
	{ "ext_motion_relative_cartesian_acc", 144, true, Kind::AccelVector },
	{ "ext_motion_attractor_vel", 160, true, Kind::Velocity },
	{ "ext_motion_attractor_pos", 176, true, Kind::Float },
};

int width_of(Kind k) {
	switch (k) {
		case Kind::Vector: case Kind::VelocityVector: case Kind::AccelVector: return 3;
		case Kind::Colour: return 4;
		default: return 1;
	}
}

float scale_of(Kind k) {
	switch (k) {
		case Kind::Time: return 1.0f / TICKS_PER_SECOND;
		case Kind::Velocity: case Kind::AngularVelocity: case Kind::VelocityVector: return float(TICKS_PER_SECOND);
		case Kind::AccelVector: return float(TICKS_PER_SECOND * TICKS_PER_SECOND);
		case Kind::Colour: return 1.0f / 255;
		default: return 1.0f;
	}
}

// One curve list at file offset `pair_at`: none, or its first curve (a second is not drawn; d3sno counts it).
bool read_curve(const View &v, uint64_t pair_at, const Spec &spec, Curve &out) {
	Pair list = v.pair(pair_at, spec.key);
	if (list.size == 0) {
		return false;
	}
	v.pair_data(list, spec.key);
	if (list.size % CURVE_SIZE) {
		raise(std::string(spec.key) + ": a curve list of " + std::to_string(list.size) + " bytes");
	}
	const uint64_t c = list.file_offset();
	out = Curve();
	out.key = spec.key;
	out.particle = spec.particle;
	out.width = width_of(spec.kind);
	out.count = v.i32(c, "node count");
	out.loop_start = v.f32(c + 0x4, "loop start");
	out.loop_end = v.f32(c + 0x8, "loop end");
	out.distribution = v.i32(c + 0xC, "distribution");
	out.scalar_function = v.i32(c + 0x10, "scalar function");
	out.at_zero = v.f32(c + 0x14, "scalar at zero");
	out.at_one = v.f32(c + 0x18, "scalar at one");
	Pair nodes = v.pair(c + CURVE_NODES, "nodes pair");
	v.pair_data(nodes, "nodes");
	const uint64_t node_size = spec.kind == Kind::Colour ? 12 : uint64_t(4 * (2 * out.width + 1));
	if (nodes.size % node_size) {
		raise(std::string(spec.key) + ": nodes of " + std::to_string(nodes.size) + " bytes");
	}
	const float scale = scale_of(spec.kind);
	for (uint64_t at = nodes.file_offset(); at < nodes.file_offset() + nodes.size; at += node_size) {
		v.need(at, node_size, "node");
		CurveNode n;
		if (spec.kind == Kind::Colour) {
			for (int i = 0; i < 4; i++) {  // PA3: the bytes R, G, B, A as stored, in both byte orders
				n.min[i] = v.data[at + i] * scale;
				n.max[i] = v.data[at + 4 + i] * scale;
			}
			n.time = v.f32(at + 8, "node time");
		} else {
			for (int i = 0; i < out.width; i++) {
				const uint64_t lo = at + 4 * i, hi = at + 4 * (out.width + i);
				bool integer = spec.kind == Kind::Int || spec.kind == Kind::Time;
				n.min[i] = (integer ? float(v.i32(lo, "node min")) : v.f32(lo, "node min")) * scale;
				n.max[i] = (integer ? float(v.i32(hi, "node max")) : v.f32(hi, "node max")) * scale;
			}
			n.time = v.f32(at + 4 * 2 * out.width, "node time");
		}
		out.nodes.push_back(n);
	}
	return true;
}

}  // namespace

// A list of material textures with their animation blocks (particles, ropes).
void read_textures(const View &v, uint64_t pair_at, std::vector<ParticleTexture> &out) {
	Pair textures = v.pair(pair_at, "textures pair");
	v.pair_data(textures, "textures");
	if (textures.size % TEXTURE_ENTRY) {
		raise("texture list of " + std::to_string(textures.size) + " bytes");
	}
	for (uint64_t at = textures.file_offset(); at < textures.file_offset() + textures.size; at += TEXTURE_ENTRY) {
		ParticleTexture t;
		t.slot = v.i32(at, "texture slot");
		t.texture = v.i32(at + 0x18, "texture");
		Pair block = v.pair(at + 0x8, "animation block pair");
		v.pair_data(block, "animation block");
		if (block.size == BLOCK_BYTES) {  // PA7: 36 words; 0, 26-30 and 33-35 integers, the rest floats
			const uint64_t b = block.file_offset();
			const float per_s = float(TICKS_PER_SECOND);
			t.has_block = true;
			t.mode = v.i32(b);
			t.uv_scale[0] = v.f32(b + 4 * 1);
			t.uv_scale[1] = v.f32(b + 4 * 6);
			const uint32_t flags = v.u32(b + 4 * 35);
			t.uv_start[0] = v.f32(b + 4 * 17);
			t.uv_start[1] = v.f32(b + 4 * 20);
			t.uv_speed[0] = v.f32(b + 4 * 18) * per_s;
			t.uv_speed_random[0] = v.f32(b + 4 * 19) * per_s;
			t.uv_speed[1] = v.f32(b + 4 * 21) * per_s;
			t.uv_speed_random[1] = v.f32(b + 4 * 22) * per_s;
			t.uv_random_start[0] = flags & 1;
			t.uv_random_start[1] = flags & 2;
			t.game_clock = flags & 4;
			t.rotate_about_centre = flags & 8;
			t.frame_scale = v.i32(b + 4 * 29) == 1;
			t.uv_clamp = v.i32(b + 4 * 26) == 1;
			t.rotation_start = v.f32(b + 4 * 23);
			t.rotation_speed = v.f32(b + 4 * 24) * per_s;
			t.rotation_speed_random = v.f32(b + 4 * 25) * per_s;
			t.frame_loop = v.i32(b + 4 * 30) == 2;
			t.frame_rate = v.f32(b + 4 * 31) * per_s;
			t.frame_rate_random = v.f32(b + 4 * 32) * per_s;
			t.start_frame = v.i32(b + 4 * 33);
			t.start_frame_random = v.i32(b + 4 * 34);
		}
		out.push_back(t);
	}
}

bool parse_particle(const uint8_t *data, size_t size, const std::string &build, Particle &out, std::string *error) {
	out = Particle();
	try {
		if (build == "ps3") {
			raise("PS3 particle files are not read yet (another layout)");
		}
		if (build != "switch" && build != "x360") {
			raise("unknown build " + build);
		}
		if (size < 0x10) {
			raise("file of " + std::to_string(size) + " bytes is too short for an SNO header");
		}
		View v{ data, size, build != "switch" };
		if (v.u32(0) != SIGNATURE) {
			raise("bad SNO signature");
		}
		v.need(RECORD, RECORD_SIZE, "ParticleDefinition");
		const uint64_t r = RECORD;
		out.handle = v.i32(r + 0x0);
		out.kind = v.i32(r + 0xC);
		out.flags = v.u32(r + 0x10);
		out.duration = float(v.i32(r + 0x14)) / TICKS_PER_SECOND;
		out.outro = float(v.i32(r + 0x18)) / TICKS_PER_SECOND;
		out.prepump = float(v.i32(r + 0x1C)) / TICKS_PER_SECOND;
		for (int i = 0; i < 6; i++) {
			out.foliage[i] = v.f32(r + 176 + 4 * i);
		}
		out.shader_map = v.i32(r + 0x38);
		out.sort_priority = v.i32(r + 0x80);
		out.actor = v.i32(r + 0xC8);
		out.emitter_type = v.i32(r + 0x100);
		out.emitter_sub_object_hash = v.u32(r + 0x104);
		out.facing = v.i32(r + 0x2A0);
		out.bounding_radius = v.f32(r + 0x2A4);
		out.physics = v.i32(r + 0xA0);
		out.max_systems = v.i32(r + 0xA8);
		out.events = v.i32(r + 0x2B4);
		Pair told = v.pair(r + 0x2AC, "events pair");
		if (told.size) {
			v.pair_data(told, "events");
			for (uint64_t at = told.file_offset(); at + MSG_EVENT_SIZE <= told.file_offset() + told.size; at += MSG_EVENT_SIZE) {
				EffectItem it;
				read_msg_event(v, at, it);
				out.event_items.push_back(it);
			}
		}

		read_textures(v, r + 0x84, out.textures);

		for (const Spec &spec : CURVES) {
			Curve c;
			if (read_curve(v, r + spec.at, spec, c)) {
				out.curves.push_back(std::move(c));
			}
		}
		Pair extended = v.pair(r + EXTENDED_PAIR, "extended curves pair");
		v.pair_data(extended, "extended curves");
		if (extended.size >= EXTENDED_SIZE) {  // its first record (d3sno: ptExtendedPath_Console[0])
			for (const Spec &spec : EXTENDED) {
				Curve c;
				if (read_curve(v, extended.file_offset() + spec.at + 8, spec, c)) {
					out.curves.push_back(std::move(c));
				}
			}
		}
	} catch (const FormatError &e) {
		if (error) {
			*error = e.what();
		}
		out = Particle();
		return false;
	}
	return true;
}

}  // namespace d3
