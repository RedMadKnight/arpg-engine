// Light definitions (.lit, SNO group 23), ported from d3sno: the LightDefinition rows of its layout
// table (f62_layouts.tsv) as effects.decode reads them, on Switch, x360 and ps3.
//
// The record starts at file 0x10. A light has a type, flags, a duration and two states (A and B),
// each of 13 curves ("paths"): a header (node count, loop points, distribution, scalar function)
// and a pair naming its nodes. A node is (min, max, time); in colour paths min and max are four
// RGBA bytes as stored, else floats (angles in the hotspot and falloff paths).
//
// What the values do when the game draws a light is not described by d3sno; the viewer's use of
// them (lights.gd / main.gd) is its own reading.
#pragma once

#include <array>
#include <cstddef>
#include <cstdint>
#include <string>
#include <vector>

#include "animation.h"
#include "particle.h"

namespace d3 {

const int LIGHT_GROUP = 23;

// LightType (d3sno f58_enums.tsv)
const int32_t LIGHT_DIRECTIONAL = 0, LIGHT_POINT = 1, LIGHT_SPOT = 2, LIGHT_CYLINDRICAL = 3, LIGHT_POINT_LINEAR = 4;

enum class PathKind { Float, Angle, Color };

struct PathNode {
	float min = 0, max = 0, time = 0;           // float and angle paths
	std::array<uint8_t, 4> min_rgba{}, max_rgba{};  // colour paths, as stored
};

struct LightPath {
	PathKind kind = PathKind::Float;
	int32_t count = 0;  // the stored node count (d3sno reports, and keeps, a count that differs)
	float loop_start = 0, loop_end = 0;
	int32_t distribution = 0, scalar_function = 0;
	float lerp_zero = 0, lerp_one = 0;
	std::vector<PathNode> nodes;  // as many as the pair holds (size / 12)
};

// The 13 paths of a state, in stored order.
enum LightPathIndex {
	PATH_INNER_RADIUS, PATH_RADIUS, PATH_ATTENUATION_0, PATH_ATTENUATION_1, PATH_ATTENUATION_2, PATH_HOTSPOT,
	PATH_FALLOFF, PATH_AMBIENT_COLOR, PATH_AMBIENT_INTENSITY, PATH_COLOR, PATH_INTENSITY, PATH_SPECULAR_COLOR,
	PATH_SPECULAR_INTENSITY, PATH_COUNT
};

extern const char *const LIGHT_PATH_NAMES[PATH_COUNT];

struct LightFile {
	int32_t handle = 0;
	uint32_t flags = 0;         // bit 0 infinite duration, bit 2 cross-fade with player distance
	uint32_t ignore_flags = 0;  // bit 0 actors, 1 interiors, 3 exteriors, 4 scenes and scene actors
	int32_t type = 0;           // LIGHT_*
	int32_t projected_texture = -1;
	int32_t duration = 0;       // ticks, 60 per second
	int32_t priority = 0;
	float max_player_distance = 0;
	std::array<std::array<LightPath, PATH_COUNT>, 2> states;
};

// false with *error set when d3sno would refuse the file.
bool parse_light(const uint8_t *data, size_t size, const std::string &build, LightFile &out, std::string *error);

// A weather (.wth, SNO group 47), from d3sno's WeatherDefinition rows (Switch and x360 alike; the
// record starts at file 0x10). Its intensity is a float curve over the weather's duration; a path's
// nodes pair sits 8 bytes after the layout's ptArrayNodes (as in the light paths). It has two sets
// of parameters, when it is not raining and when it is: fog (colour, start and end), shadow colour,
// the sun's altitude and azimuth.
const int WEATHER_GROUP = 47;

struct WeatherParams {
	bool fogged = false;
	std::array<uint8_t, 4> fog_rgba{}, shadow_rgba{};  // as stored
	float fog_start = 0, fog_end = 0, height_fog_start = 0, height_fog_end = 0;
	float sun_altitude = 0, sun_azimuth = 0, zoom_fog_start = 0, zoom_fog_end = 0;
	// set +28..+36: flAOFactor, flAOShadowFactor, flNormalMapFactor; +40..+64: the .lit handles
	// snoSunLightScene, snoSunLightActor, snoPlayerLightScene, snoPlayerLightActor,
	// snoLocalPlayerHeadLight (-1 or 0 for none; braki2 319)
	float ao = 1, ao_shadow = 1, normal_map = 1;
	int32_t sun_light_scene = -1, sun_light_actor = -1, player_light_scene = -1, player_light_actor = -1, head_light = -1;
};

struct Weather {
	uint32_t flags = 0;
	float duration = 0;                     // dwWeatherDuration, seconds
	std::vector<PathNode> intensity;        // pathWeatherIntensity nodes (min, max, time)
	int32_t particle = -1, fog_particle = -1, sound = -1, skybox = -1;
	float lightning_threshold = 0, lightning_delay = 0, lightning_delay_delta = 0, thunder_delay_max = 0;  // seconds
	int32_t lightning = -1, lightning_group = -1, thunder = -1;
	WeatherParams params[2];                // not raining, raining
	float blend_speed = 0;
	int32_t grading[3] = { -1, -1, -1 };    // tColorCorrection: snoTexSaturationVignette, snoTexCorrectionA, B
	int32_t retro = 0;  // tColorCorrection.fRetro (+0x190)
	std::vector<int32_t> random;            // arRandomWeatherSNOs
	int32_t weather_group = 0;
	float wind_duration = 0;                // dwWindDuration, seconds
	std::vector<std::array<float, 7>> wind, wind_local;  // pathWind, pathWindLocal: min x y z, max x y z (units a tick), time
};

bool parse_weather(const uint8_t *data, size_t size, const std::string &build, Weather &out, std::string *error);

// A rope (.rop, SNO group 32), from d3sno's RopeDefinition rows (Switch and x360; record at file
// 0x10): a textured strip between two points. Its texture list pair sits right after the material's
// nSortPri (record 124, as the particles' after theirs), each path's nodes pair 40 bytes into the
// path (as the lights'); colour nodes hold RGBA bytes, the others floats.
const int ROPE_GROUP = 32;
// colour over time and length, alpha over time and length, width over time and length, the source's and the far
// end's motion (up, along the rope, sideways), jitter's amplitude (a vector) and rate, the knots' separation,
// the wave's X and Y amplitude over length, its frequency and phase speed over time
const int ROPE_PATH_COUNT = 19;
const int ROPE_JITTER_AMPLITUDE = 12;

struct RopePath {
	bool colour = false;
	std::vector<PathNode> nodes;
	std::vector<std::array<float, 7>> vectors;  // the jitter's amplitude: min x y z, max x y z, time
};

struct Rope {
	uint32_t flags = 0;
	int32_t width = 0;
	float knots_per_foot = 0, texture_repeat = 0, stiffness = 0;
	int32_t shader_map = -1;                         // group 36
	std::vector<ParticleTexture> textures;
	float duration = 0, duration_delta = 0, outro = 0, outro_delta = 0;  // seconds
	int32_t physics = -1;                           // group 28: its knots are simulated
	float jitter_approach = 0, expected_length = 0;
	RopePath paths[ROPE_PATH_COUNT];
	std::vector<EffectItem> events;                 // what it sets off as it comes and goes (messages 4000, 4001)
};

bool parse_rope(const uint8_t *data, size_t size, const std::string &build, Rope &out, std::string *error);

}  // namespace d3
