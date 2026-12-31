// Animations (ported from d3sno's animation.py, anims.py and the actor links of export.py):
//
//  - .ani: the permutation table; on Switch each permutation's tracks are in the file, on ps3 and
//    x360 they are in the companion "Anim\<stem>\0000.can" (parse_ani with the .can bytes);
//  - curve decoding (translation, rotation, scale per track), as d3sno decodes them;
//  - .ans anim sets: the parent set, the default tag map and the weapon tag maps;
//  - .acr actors: the appearance and anim set handles.
//
// A file d3sno refuses (a FormatError) is refused here too: the parse functions return false.
#pragma once

#include "tags.h"

#include <cstddef>
#include <cstdint>
#include <string>
#include <utility>
#include <vector>

namespace d3 {

// A keyed attachment: an actor event's 192 bytes (d3sno layouts nx actor_event) whose first word,
// the message key, holds the key frame (f32): trigger kind +4 (8 footstep), attachment kind +0x2C (1
// particle system, 3 sound), chance +8, target group and handle +0x30, footstep kind +0xA4 (0 run, 1 walk, 2 slide).
// The chance is ONE BYTE at +8 (0..255; the three bytes after it are padding, zero in all 63,988
// keyed attachments of the Switch .ani files; 255 in 90 % of them): the event goes ahead when the byte
// is not 0 and a random 0..254 is <= it (braki 63). Delay min +0xC and delta +0x10, in ticks (1/60 s).
struct AniEvent {
	float keyframe = 0, chance = 1;  // chance: the byte as a share, 0 never .. 1 always
	uint8_t chance_byte = 255;
	float particle_scalar = 1;       // its particle system's message scalar
	int32_t delay_min = 0, delay_delta = 0;  // ticks
	int32_t trigger = -1, attach = -1, group = -1, handle = -1, footstep = 0;
	uint32_t look = 0;  // tLookLink.dwLookHash (TriggerEvent +0x5c): a change-look event's look
	// the two hardpoint links' hashes (TriggerEvent +0x44, +0x50): a trail (eType 4) runs between them
	uint32_t hardpoint = 0, hardpoint2 = 0;
	uint32_t flash_add = 0, flash_mul = 0;  // a hit flash (trigger 32), as an actor's event has it
	int32_t flash_add_ticks = 0, flash_mul_ticks = 0;
	int32_t actor_life = 0;  // dwSpawnedActorLife, ticks
	uint32_t trigger_flags = 0;
	float scale = 1;
	bool ignore_owner_scale = false;
};

struct AniPermutation {
	uint32_t flags = 0;
	std::string name;
	float frame_rate = 0;  // frames per tick; fps() = frame_rate * 60
	uint32_t bone_count = 0, blend_weight_count = 0, keyframes = 0, attachment_count = 0;
	float average_velocity[3] = { 0, 0, 0 };
	std::vector<float> nonlinear;  // per key frame: the root's place off its even way (x, y, z); most have none
	// a play's speed: a random one in [speed_min, speed_min + speed_delta] (+0x68, +0x6C); the hit
	// moments (+0xE0, four keyframes, negative: none) and the earliest interrupt (+0x120, negative:
	// none), d3sno's Permutation
	float speed_min = 1, speed_delta = 0;
	// ticks (60 a second) of cross-fade into it (+0x5C), and from another permutation of its file (+0x60)
	int32_t blend_time = 0, from_blend_time = 0;
	// how often it is picked among the file's permutations (dwWeight, +0x64; all 0: permutation 0)
	int32_t weight = 0;
	float contact_keyframes[4] = { -1, -1, -1, -1 };
	float earliest_interrupt = -1;
	// a ragdoll started in this animation: its bones' speeds from the pose change times this (+0x70),
	// then the whole body's momentum times this (+0x74) (d3sno AnimPermutation flRagdollVelocityFactor,
	// flRagdollMomentumFactor)
	float ragdoll_velocity = 1, ragdoll_momentum = 1;
	bool has_data = false;  // false on ps3 and x360 until the .can is merged
	std::vector<uint32_t> track_hashes;
	std::vector<float> blend_weights;  // two a track (BoneBlendWeights: the trees' Bone Weight Set 0 and 1), or none
	std::vector<AniEvent> events;  // the keyed attachments (Switch)
	// the curve blob of each track per kind; an empty blob is no curve
	std::vector<std::vector<uint8_t>> translation, rotation, scale;
	double fps() const { return double(frame_rate) * 60; }
};

struct AniFile {
	std::string build;
	uint32_t version = 0, flags = 0, playback_mode = 0;
	int32_t appearance_handle = -1;
	bool big = false;  // byte order of the curve blobs
	std::vector<AniPermutation> permutations;
};

// Read an .ani of the given build. On ps3 and x360 pass the .can bytes (can == nullptr when there
// is none: the permutations then have no data). False with *error set.
bool parse_ani(const uint8_t *data, size_t size, const std::string &build, const uint8_t *can, size_t can_size,
		AniFile &ani, std::string *error);

struct AniCurve {
	std::vector<uint32_t> frames;
	std::vector<double> values;  // components per key: translation 3, rotation 4 (as stored), scale 1
};

struct DecodedPermutation {
	std::vector<AniCurve> translation, rotation, scale;  // one per track
};

// d3sno's decode_permutation. False with *error set (also for a permutation without data).
bool decode_permutation(const AniPermutation &perm, bool big, DecodedPermutation &out, std::string *error);

using AnimTag = TagRecord;  // type 2: an .ani handle

struct AnimSetFile {
	int32_t parent = -1;
	std::vector<AnimTag> default_map;
	std::vector<std::vector<AnimTag>> weapons;  // 19 maps on ps3, 28 on Switch and x360
};

bool parse_anim_set(const uint8_t *data, size_t size, const std::string &build, AnimSetFile &set, std::string *error);

// One message-triggered event of an actor (d3sno layouts actor_event, 192 bytes on every build).
struct ActorEvent {
	int32_t message = 0;      // message_key: the message id that fires it
	int32_t trigger = 0;      // trigger_kind (0 add object, 1 detach object, 7 delete object, ...)
	int32_t attach = -1;      // attach_kind (0 actor, 1 particle system, 2 light, 3 sound, ...)
	int32_t group = -1, handle = -1;  // target_file
	uint32_t hardpoint = 0;   // the first hardpoint_hash
	uint32_t hardpoint2 = 0;  // the second (TriggerEvent +0x50): a trail's other end
	uint32_t look = 0;        // tLookLink.dwLookHash: the look a change-look event (trigger 13) puts on
	int32_t anim_tag = -1;    // dwAnimTag: the animation a play-animation event (trigger 9) plays
	float scale = 1;          // scale
	uint8_t chance_byte = 255;  // +8 from the message key: 0 never, else a random 0..254 <= it (the description's 9.9)
	// a hit flash (trigger 32): the event's last four words (+0xB0): an additive colour (RGBA8) and its
	// ticks, a multiplicative colour (RGBA8) and its ticks (braki 65, checked in g_hitFlash.efg)
	uint32_t flash_add = 0, flash_mul = 0;
	int32_t flash_add_ticks = 0, flash_mul_ticks = 0;
	bool use_particle_scalar = false;  // fUseParticleScalar: the input 1 (message scalar) of its particles' curves
	float particle_scalar = 1;
	uint32_t trigger_flags = 0;        // dwTriggerFlags
	bool ignore_owner_scale = false, ignore_owner_alpha = false;
	float fade_time = 0;               // flFadeTime
	// what other kinds of event go by: the id a detach (1) names and an attachment is made with, a shadow event's (14)
	// switch, a transparency event's (10) alpha, the ragdoll joint a constraint event (28) takes out; a collision's
	// least impulse and its span, whether that span is an upper bound (condition flags bit 0), its material
	int32_t event_id = 0, pin = 0;
	float alpha = 1;
	uint32_t constraint = 0;
	float impulse_min = 0, impulse_delta = 0;
	int32_t material = 0;
	int32_t actor_life = 0;            // dwSpawnedActorLife, ticks
	float delay = 0, delay_delta = 0;  // an actor's own event: seconds from its message (an effect group's item has its own)
};

struct ActorLinks {
	int32_t appearance = -1;
	int32_t anim_set = -1;
	int32_t anim_tree = -1;  // snoAnimTree (group 67), -1 none
	int32_t type = 0;  // eType (d3sno cov_enums_records actor_kind: 1 monster, 2 gizmo, 6 critter, ...)
	int32_t physics_mesh = -1;  // physics_mesh_ref (group 61), -1 none
	// its physics (our clean-room description): physics_ref (group 28, .phy), surface material,
	// explosion and wind factors, partial ragdoll responsiveness
	int32_t physics = -1;
	int32_t material = 0;
	float explosion_factor = 1, wind_factor = 1, ragdoll_response = 0.5f;
	std::vector<ActorEvent> events;
	int32_t monster = -1;     // monster_ref (group 25), -1 none
	int32_t gizmo_type = -1;  // the actor tag map's Gizmo Type (tag 0x10301, gActorGizmoNames), -1 none
	uint32_t flags = 0;       // actor flags (+0xC; bit 0: the scale comes from the actor)
	float scale_min = 1.0f, scale_delta = 0.0f;  // tags Scale Min 0x10007, Scale Delta 0x10008 (cov_tags)
	// the actor's bounds in its own space (d3sno layouts: bound_cylinder_*, bound_box_*)
	float cylinder_base[3] = { 0, 0, 0 };
	float cylinder_height = 0, cylinder_radius = 0;
	float box_min[3] = { 0, 0, 0 };
	// what it is to a mover (d3sno layouts tCollFlags +0xC; bits, braki2 _opis_sand_walls 2): 0 actor,
	// 1 pet, 2 projectile, 3 player, 4 gizmo, 5 sight blocker, 6 gate, 9 wreckable, 10 projectile blocker,
	// 11 teleport blocker; and which of those it may not overlap itself (+0x8)
	uint32_t collision_kind = 0, collision_stops = 0;
	float box_extent[3] = { 0, 0, 0 };
	// arActorLooks: (look hash, weight) in stored order, the all-zero rows after the last used one left out
	std::vector<std::pair<uint32_t, int32_t>> looks;
	// the actor tag map's SNO records (type 2): (tag, handle), e.g. its sounds (d3sno cov_tags, group 40)
	std::vector<std::pair<uint32_t, int32_t>> sno_tags;
	std::vector<std::pair<uint32_t, float>> float_tags;    // the actor's tag map: float records (type 1)
	std::vector<std::pair<uint32_t, int32_t>> int_tags;    // and integer ones (types 0, 3, 5, 6)
	// an item actor's inventory image per hero class (d3sno layouts inv_image, inv_image_female at
	// +0x160 + 8 * class): frame hashes of the game's inventory atlases, the female 0 when the same
	int32_t inv_images[7][2] = {};
};

// The two handles an actor links (record fields appearance_ref, anim_set_ref), its type and looks.
bool parse_actor_links(const uint8_t *data, size_t size, const std::string &build, ActorLinks &links, std::string *error);

// An effect group (.efg, group 14; d3sno layouts EffectGroupDefinition and EffectItem, the same on
// Switch and x360): a list of weighted items, each a message-triggered event laid out as an actor's
// (the 192 bytes from dwMsgKey, after a weight and a hash), of which nMinToPick..nMaxToPick are played.
struct EffectItem {
	int32_t weight = 0;
	uint32_t when_look = 0;  // the owner look it is for (weight method 10)
	ActorEvent event;
	float delay_min = 0, delay_delta = 0;  // seconds (ticks of 1/60 s in the file)
	float repeat_min = 0, repeat_delta = 0;  // again after so long, 0: once
	float min_speed = 0;  // of the particle it is for, units a tick (when the event uses one)
};

struct EffectGroup {
	uint32_t flags = 0;                    // dwEffectFlags
	int32_t min_pick = 0, max_pick = 0;    // nMinToPick, nMaxToPick
	int32_t weight_method = 0;             // nEffectWeightMethod
	int32_t power = -1;                    // snoPower (group 29)
	std::vector<EffectItem> items;
};

const uint64_t MSG_EVENT_SIZE = 192;       // a MsgTriggeredEvent: an effect group's item is its weight, then one
namespace bin { struct View; }
void read_msg_event(const bin::View &view, uint64_t at, EffectItem &it);  // at the message key

bool parse_effect_group(const uint8_t *data, size_t size, const std::string &build, EffectGroup &group, std::string *error);

}  // namespace d3
