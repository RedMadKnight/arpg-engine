#include "light.h"
#include "view.h"

namespace d3 {

const char *const LIGHT_PATH_NAMES[PATH_COUNT] = {
	"inner_radius", "radius", "attenuation_0", "attenuation_1", "attenuation_2", "hotspot", "falloff",
	"ambient_color", "ambient_intensity", "color", "intensity", "specular_color", "specular_intensity",
};

namespace {

using namespace bin;

const uint32_t SIGNATURE = 0xDEADBEEF;
const uint64_t NODE_SIZE = 12;
const uint64_t TEXTURE_ANIMATION_PAIR = 24;  // tMatTexProjected.pTexAnimCompParams (bytes)

// Record positions (from file 0x10) of each build, from d3sno's LightDefinition rows.
struct Layout {
	uint64_t duration, priority, max_distance;
	uint64_t state[2];
	uint64_t path_size, nodes_pair;  // a path's size, and where in it the nodes pair is
	uint64_t size;                   // the record (the last field's end)
};
const Layout SWITCH_X360 = { 48, 52, 56, { 64, 688 }, 48, 40, 1312 };
const Layout PS3 = { 44, 48, 52, { 56, 576 }, 40, 32, 1096 };

PathKind kind_of(int path) {
	if (path == PATH_HOTSPOT || path == PATH_FALLOFF) {
		return PathKind::Angle;
	}
	if (path == PATH_AMBIENT_COLOR || path == PATH_COLOR || path == PATH_SPECULAR_COLOR) {
		return PathKind::Color;
	}
	return PathKind::Float;
}

LightPath read_path(const View &v, uint64_t at, const Layout &l, int index) {
	LightPath p;
	p.kind = kind_of(index);
	p.count = v.i32(at, "path header");
	p.loop_start = v.f32(at + 4);
	p.loop_end = v.f32(at + 8);
	p.distribution = v.i32(at + 12);
	p.scalar_function = v.i32(at + 16);
	p.lerp_zero = v.f32(at + 20);
	p.lerp_one = v.f32(at + 24);
	View nodes = v.pair_data(v.pair(at + l.nodes_pair, "path nodes"), "path nodes");
	for (uint64_t i = 0; i + NODE_SIZE <= nodes.size; i += NODE_SIZE) {
		PathNode n;
		if (p.kind == PathKind::Color) {
			for (int k = 0; k < 4; k++) {
				n.min_rgba[k] = nodes.data[i + k];
				n.max_rgba[k] = nodes.data[i + 4 + k];
			}
		} else {
			n.min = nodes.f32(i);
			n.max = nodes.f32(i + 4);
		}
		n.time = nodes.f32(i + 8);
		p.nodes.push_back(n);
	}
	return p;
}

}  // namespace

bool parse_light(const uint8_t *data, size_t size, const std::string &build, LightFile &out, std::string *error) {
	out = LightFile();
	try {
		if (build != "ps3" && build != "switch" && build != "x360") {
			raise("unknown build " + build);
		}
		if (size < 0x10) {
			raise("file of " + std::to_string(size) + " bytes is too short for an SNO header");
		}
		View v{ data, size, build != "switch" };
		if (v.u32(0) != SIGNATURE) {
			raise("bad SNO signature");
		}
		const Layout &l = build == "ps3" ? PS3 : SWITCH_X360;
		v.need(0x10, l.size, "LightDefinition");
		const uint64_t r = 0x10;
		out.handle = v.i32(r + 0);
		out.flags = v.u32(r + 12);
		out.ignore_flags = v.u32(r + 16);
		out.type = v.i32(r + 20);
		out.projected_texture = v.i32(r + 40);
		out.duration = v.i32(r + l.duration);
		out.priority = v.i32(r + l.priority);
		out.max_player_distance = v.f32(r + l.max_distance);
		v.pair_data(v.pair(r + TEXTURE_ANIMATION_PAIR, "texture animation"), "texture animation");
		for (int s = 0; s < 2; s++) {
			for (int i = 0; i < PATH_COUNT; i++) {
				out.states[s][i] = read_path(v, r + l.state[s] + uint64_t(i) * l.path_size, l, i);
			}
		}
		return true;
	} catch (const FormatError &e) {
		if (error) {
			*error = e.what();
		}
		out = LightFile();
		return false;
	}
}

bool parse_rope(const uint8_t *data, size_t size, const std::string &build, Rope &out, std::string *error) {
	out = Rope();
	try {
		if (build == "ps3") {
			raise("rope: no ps3 layout");
		}
		View v{ data, size, build != "switch" };
		if (size < 0x10 || v.u32(0) != SIGNATURE) {
			raise("bad SNO header");
		}
		v.need(0x10, 464, "RopeDefinition");
		const uint64_t r = 0x10;
		const float tick = 1.0f / 60.0f;
		out.flags = v.u32(r + 12, "dwRopeFlags");
		out.width = v.i32(r + 16, "nWidth");
		out.knots_per_foot = v.f32(r + 20, "flKnotsPerFoot");
		out.texture_repeat = v.f32(r + 36, "fTextureRepeatCount");
		out.stiffness = v.f32(r + 40, "flStiffness");
		out.shader_map = v.i32(r + 48, "snoShaderMap");
		read_textures(v, r + 124, out.textures);
		out.physics = v.i32(r + 152, "snoPhysics");
		out.duration = v.i32(r + 156, "tSystemDuration") * tick;
		out.duration_delta = v.i32(r + 160) * tick;
		out.outro = v.i32(r + 164) * tick;
		out.outro_delta = v.i32(r + 168) * tick;
		for (int k = 0; k < ROPE_PATH_COUNT; k++) {
			RopePath &p = out.paths[k];
			p.colour = k < 2;
			const uint64_t at = r + 176 + uint64_t(k) * 48 + (k > 13 ? 8 : 0);  // (two floats stand after the jitter's rate)
			View nodes = v.pair_data(v.pair(at + 40, "rope path nodes"), "rope path nodes");
			if (k == ROPE_JITTER_AMPLITUDE) {
				for (uint64_t i = 0; i + 28 <= nodes.size; i += 28) {
					std::array<float, 7> n;
					for (uint64_t c = 0; c < 7; c++) {
						n[size_t(c)] = nodes.f32(i + 4 * c);
					}
					p.vectors.push_back(n);
				}
				continue;
			}
			for (uint64_t i = 0; i + NODE_SIZE <= nodes.size; i += NODE_SIZE) {
				PathNode n;
				if (p.colour) {
					for (int c = 0; c < 4; c++) {
						n.min_rgba[size_t(c)] = nodes.data[i + uint64_t(c)];
						n.max_rgba[size_t(c)] = nodes.data[i + 4 + uint64_t(c)];
					}
				} else {
					n.min = nodes.f32(i);
					n.max = nodes.f32(i + 4);
				}
				n.time = nodes.f32(i + 8);
				p.nodes.push_back(n);
			}
		}
		out.jitter_approach = v.f32(r + 848, "flJitterApproachSpeed");
		out.expected_length = v.f32(r + 852, "flExpectedLength");
		const Pair events = v.pair(r + 1096, "ptMsgTriggeredEvents pair");
		if (events.size) {
			v.pair_data(events, "ptMsgTriggeredEvents");
			for (uint64_t at = events.file_offset(); at + MSG_EVENT_SIZE <= events.file_offset() + events.size; at += MSG_EVENT_SIZE) {
				EffectItem it;
				read_msg_event(v, at, it);
				out.events.push_back(it);
			}
		}
		return true;
	} catch (const FormatError &e) {
		if (error) {
			*error = e.what();
		}
		return false;
	}
}

bool parse_weather(const uint8_t *data, size_t size, const std::string &build, Weather &out, std::string *error) {
	out = Weather();
	try {
		if (build == "ps3") {
			raise("weather: no ps3 layout");
		}
		View v{ data, size, build != "switch" };
		if (size < 0x10 || v.u32(0) != SIGNATURE) {
			raise("bad SNO header");
		}
		v.need(0x10, 432, "WeatherDefinition");
		const uint64_t r = 0x10;
		const float tick = 1.0f / 60.0f;
		out.flags = v.u32(r + 12, "dwFlags");
		out.duration = v.i32(r + 120, "dwWeatherDuration") * tick;
		out.wind_duration = v.i32(r + 16, "dwWindDuration") * tick;
		for (int k = 0; k < 2; k++) {
			View path = v.pair_data(v.pair(r + (k == 0 ? 64 : 112), "wind nodes"), "wind nodes");
			for (uint64_t i = 0; i + 28 <= path.size; i += 28) {
				std::array<float, 7> n;
				for (uint64_t f = 0; f < 7; f++) {
					n[f] = path.f32(i + 4 * f);
				}
				(k == 0 ? out.wind : out.wind_local).push_back(n);
			}
		}
		View nodes = v.pair_data(v.pair(r + 168, "intensity nodes"), "intensity nodes");
		for (uint64_t i = 0; i + NODE_SIZE <= nodes.size; i += NODE_SIZE) {
			PathNode n;
			n.min = nodes.f32(i);
			n.max = nodes.f32(i + 4);
			n.time = nodes.f32(i + 8);
			out.intensity.push_back(n);
		}
		out.particle = v.i32(r + 176, "snoWeatherParticle");
		out.fog_particle = v.i32(r + 180, "snoFogParticle");
		out.sound = v.i32(r + 184, "snoSound");
		out.skybox = v.i32(r + 188, "snoSkyboxActor");
		out.lightning_threshold = v.f32(r + 192, "flLightningThreshold");
		out.lightning_delay = v.i32(r + 196, "dwLightningDelayMin") * tick;
		out.lightning_delay_delta = v.i32(r + 200, "dwLightningDelayDelta") * tick;
		out.thunder_delay_max = v.i32(r + 204, "dwThunderDelayMax") * tick;
		out.lightning = v.i32(r + 208, "snoLightning");
		out.lightning_group = v.i32(r + 212, "snoLightningEffectGroup");
		out.thunder = v.i32(r + 216, "snoThunder");
		for (int k = 0; k < 2; k++) {
			const uint64_t p = r + (k == 0 ? 232 : 308);
			WeatherParams &w = out.params[k];
			w.fogged = v.i32(p, "fIsFogged") != 0;
			for (int b = 0; b < 4; b++) {
				w.fog_rgba[size_t(b)] = data[p + 4 + uint64_t(b)];
				w.shadow_rgba[size_t(b)] = data[p + 24 + uint64_t(b)];
			}
			w.fog_start = v.f32(p + 8);
			w.fog_end = v.f32(p + 12);
			w.height_fog_start = v.f32(p + 16);
			w.height_fog_end = v.f32(p + 20);
			w.ao = v.f32(p + 28);
			w.ao_shadow = v.f32(p + 32);
			w.normal_map = v.f32(p + 36);
			w.sun_light_scene = v.i32(p + 40);
			w.sun_light_actor = v.i32(p + 44);
			w.sun_altitude = v.f32(p + 48);
			w.sun_azimuth = v.f32(p + 52);
			w.player_light_scene = v.i32(p + 56);
			w.player_light_actor = v.i32(p + 60);
			w.head_light = v.i32(p + 64);
			w.zoom_fog_start = v.f32(p + 68);
			w.zoom_fog_end = v.f32(p + 72);
		}
		out.blend_speed = v.f32(r + 384, "flBlendApproachSpeed");
		for (int k = 0; k < 3; k++) {
			out.grading[k] = v.i32(r + 388 + 4 * k, "tColorCorrection");
		}
		out.retro = v.i32(r + 400, "tColorCorrection.fRetro");
		View list = v.pair_data(v.pair(r + 416, "arRandomWeatherSNOs"), "arRandomWeatherSNOs");
		for (uint64_t i = 0; i + 4 <= list.size; i += 4) {
			out.random.push_back(list.i32(i));
		}
		out.weather_group = v.i32(r + 424, "eWeatherGroup");
		return true;
	} catch (const FormatError &e) {
		if (error) {
			*error = e.what();
		}
		return false;
	}
}

}  // namespace d3
