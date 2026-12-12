#include "journal.h"

#include "view.h"

namespace d3 {

namespace {

const uint32_t SIGNATURE = 0xDEADBEEF;

bin::View open(const uint8_t *data, size_t size, const std::string &build, size_t need, const char *what) {
	bin::View v{ data, size, build != "switch" };
	v.need(0, need, what);
	if (v.u32(0) != SIGNATURE) {
		bin::raise("bad SNO signature");
	}
	return v;
}

}  // namespace

bool parse_lore(const uint8_t *data, size_t size, const std::string &build, Lore &out, std::string &error) {
	out = Lore();
	try {
		bin::View v = open(data, size, build, 0x34, "lore record");  // the same in every build
		out.flags = v.u32(0x1C);
		out.category = v.i32(0x20);
		out.xp_level = v.i32(0x24);
		out.xp_tier = v.i32(0x28);
		out.conversation = v.i32(0x2C);
		out.signature = v.u32(0x30);
		return true;
	} catch (const bin::FormatError &e) {
		error = e.what();
		return false;
	}
}

bool parse_tutorial(const uint8_t *data, size_t size, const std::string &build, Tutorial &out, std::string &error) {
	out = Tutorial();
	try {
		bin::View v = open(data, size, build, 0x3C, "tutorial record");  // PS3 ends at 0x3C (no pad)
		out.flags = v.u32(0x1C);
		out.fade_ticks = v.i32(0x24);
		out.recur_ticks = v.i32(0x28);
		out.occurrences = v.i32(0x2C);
		out.arrow = v.i32(0x30);
		out.offset_x = v.i32(0x34);
		out.offset_y = v.i32(0x38);
		return true;
	} catch (const bin::FormatError &e) {
		error = e.what();
		return false;
	}
}

bool parse_observer(const uint8_t *data, size_t size, const std::string &build, Observer &out, std::string &error) {
	out = Observer();
	try {
		bool sw = build == "switch", ps3 = build == "ps3";
		// Switch has the orthographic height at 0x20; X360 and PS3 do not (4 bytes earlier from the
		// field of view on); PS3 also has no microphone panning distance (8 earlier from roll-off on)
		bin::View v = open(data, size, build, sw ? 0xA8 : ps3 ? 0xA0 : 0xA4, "observer record");
		size_t a = sw ? 0 : 4;
		size_t b = sw ? 0 : ps3 ? 8 : 4;
		out.orthographic = v.i32(0x1C) != 0;
		out.ortho_height = sw ? v.f32(0x20) : 0.0f;
		out.fov = v.f32(0x24 - a);
		out.z_far = v.f32(0x28 - a);
		out.z_near = v.f32(0x2C - a);
		out.max_vel_forward = v.f32(0x30 - a);
		out.yaw = v.f32(0x34 - a);
		out.pitch = v.f32(0x38 - a);
		out.distance = v.f32(0x3C - a);
		for (int i = 0; i < 3; i++) {
			out.camera_offset[i] = v.f32(0x40 - a + 4 * i);
			out.look_at_offset[i] = v.f32(0x4C - a + 4 * i);
		}
		out.mic_height = v.f32(0x58 - a);
		out.mic_xy_offset = v.f32(0x5C - a);
		out.mic_panning = ps3 ? 0.0f : v.f32(0x60 - a);
		out.rolloff = v.f32(0x64 - b);
		out.doppler = v.f32(0x68 - b);
		out.min_speed = v.f32(0x6C - b);
		out.max_speed = v.f32(0x70 - b);
		out.spring_magnitude = v.f32(0x74 - b);
		out.spring_stiffness = v.f32(0x78 - b);
		out.zoom_speed = v.f32(0x7C - b);
		out.orbit_slerp = v.f32(0x80 - b);
		out.orbit_exp = v.f32(0x84 - b);
		out.orbit_duration = v.f32(0x88 - b);
		for (int i = 0; i < 3; i++) {
			out.orbit_center[i] = v.f32(0x8C - b + 4 * i);
			out.shake_scale[i] = v.f32(0x9C - b + 4 * i);
		}
		out.orbit_max_angle = v.f32(0x98 - b);
		// Switch stores zeros where the orbit/zoom/shake group was never set: the defaults then
		bool unset = out.zoom_speed == 0 && out.orbit_slerp == 0 && out.orbit_exp == 0 && out.orbit_duration == 0
				&& out.shake_scale[0] == 0 && out.shake_scale[1] == 0 && out.shake_scale[2] == 0;
		if (unset) {
			out.zoom_speed = 1;
			out.orbit_center[0] = 1;
			out.shake_scale[0] = out.shake_scale[1] = out.shake_scale[2] = 1;
		}
		return true;
	} catch (const bin::FormatError &e) {
		error = e.what();
		return false;
	}
}

}  // namespace d3
