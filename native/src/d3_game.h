// D3Game: a game folder for GDScript. Opens every .cpk archive (or a PC copy's .mpq, or its CASC storage) below a folder and reads files by
// name, with no export and no Python.
//
//   var game := D3Game.new()
//   if game.open("D:/Games/Diablo III/romfs/CPKs"):
//       var names := game.list("*.acr")
//       var bytes := game.read("Actor\\Ghoul_A.acr")
#pragma once

#include "d3/animation.h"
#include "d3/appearance.h"
#include "d3/game_folder.h"
#include "d3/particle.h"
#include "d3/power.h"

#include <godot_cpp/classes/animation.hpp>
#include <godot_cpp/classes/image.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/classes/skeleton3d.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>
#include <godot_cpp/variant/string.hpp>

#include <map>
#include <memory>
#include <vector>

namespace godot {

class D3Game : public RefCounted {
	GDCLASS(D3Game, RefCounted)

public:
	bool open(const String &dir);
	bool is_open() const { return folder_ != nullptr; }
	String get_error() const { return error_; }
	String get_build() const;
	PackedStringArray archives() const;
	void warm(const PackedStringArray &archives);  // read into the system's file cache behind the game (game_folder.h)
	bool is_warming() const;
	Array unread_archives() const;  // [{"archive": ..., "message": ...}]
	int file_count() const;
	PackedStringArray list(const String &pattern) const;
	bool has(const String &name) const;
	// The file's bytes; empty with get_error() set when it cannot be read.
	PackedByteArray read(const String &name);
	String sha256(const String &name);  // of the bytes read, "" when they cannot be read
	// A .tex decoded to RGBA8 (one level of one face, or one volume slice); null with get_error() set.
	Ref<Image> texture(const String &name, int level = 0, int face = 0, int z = 0);
	PackedInt32Array overlay_times(const String &name);
	Dictionary sample_grids(const String &name);
	Array texture_slices(const String &name);
	// Freed memory the C library keeps given back to the system (glibc; nothing elsewhere).
	static void trim_memory();
	// A .tex ready to draw: {image, alpha, grey, coloured}, {} with get_error() set. The image keeps the
	// file's DXT blocks and (mipmaps) its own levels, 4 to 8 times smaller than RGBA8; decoded to RGBA8, its
	// levels made here, when it is not in blocks, its levels end early, or it is DXT1 with clear pixels
	// (Godot draws DXT1 opaque). alpha: a pixel not opaque; grey: 64 sampled pixels without colour (within
	// 0.08); coloured: the mean saturation of up to 32 x 32 or so sampled pixels.
	Dictionary texture_ready(const String &name, bool mipmaps = true);
	// The texture's header: format, width, height, faces, depth, levels, lightmap_v_scale; {} when it
	// cannot be read.
	Dictionary texture_info(const String &name);
	// An .app as glTF binary (skeleton, skin, meshes; no materials yet), for GLTFDocument.append_from_buffer;
	// empty with get_error() set when it cannot be read.
	PackedByteArray appearance_glb(const String &name, bool low_poly = true);
	// An .app's skeleton and hardpoints: {"bones": [{"hash", "parent"}], "hardpoints": [{"hash", "bone",
	// "rotation": Quaternion, "position": Vector3}], "sub_objects": n, "parts": [{..., "diffuse", "drawn",
	// "slots": per look {texture slot type: texture name}}]}; {} when it cannot be read.
	Dictionary appearance_info(const String &name);

	// An actor's links: {"type" (eType: 1 monster, 2 gizmo, 6 critter, ... as d3sno's actor_kind),
	// "looks": [{"hash", "weight"}] (arActorLooks), "appearance": "Appearance\\<name>.app" ("" for none), "anim_set": "AnimSet\\...",
	// "animations": [{"name": "Anim\\<name>.ani", "handle", "tag", "map": "default" | "weapon<i>",
	// "anim_set": the set holding it}]}: every type-2 record of the set and its parents, in stored order
	// (default map, then the weapon maps), each animation once. {} with get_error() set when unreadable.
	Dictionary actor_info(const String &name);  // read once, one read-only record for every asker
	Dictionary physics_info(const String &name);  // a Physics\*.phy: its behaviour (clean-room layout)
	Dictionary ragdoll(const String &appearance);  // an .app's bones' collision shapes and joints
	Dictionary effect_group_info(const String &name);
	Dictionary weather_info(const String &name);
	Dictionary lore_info(const String &name);
	Dictionary tutorial_info(const String &name);
	Dictionary observer_info(const String &name);
	Dictionary surface_info(const String &name);
	Dictionary material_info(const String &name);
	Dictionary ui_info(const String &name);
	Dictionary font_info(const String &name);
	Dictionary anim2d_info(const String &name);
	Dictionary explosion_info(const String &name);
	Dictionary shake_info(const String &name);
	Dictionary cloth_info(const String &name);
	Dictionary trail_info(const String &name);
	String ui_key(const String &text);
	Dictionary rope_info(const String &name);
	// The actors whose appearance is this .app (names, sorted); every actor is read on the first call.
	PackedStringArray appearance_actors(const String &name);
	// An .ani bound to an .app's skeleton as glTF binary (d3sno's export anims/<handle>.glb layout: the
	// bone nodes, one animation per permutation with data); on ps3 and x360 the companion .can is read.
	// Empty with get_error() set.
	PackedByteArray animation_glb(const String &ani_name, const String &app_name);
	// An .ani's permutations: [{"name", "fps", "keyframes", "has_data"}]; [] with get_error() set.
	Array animation_info(const String &ani_name);
	void overlay_pose(Skeleton3D *skeleton, const Ref<Animation> &anim, const PackedInt32Array &bones,
			const PackedFloat32Array &weights, double time, double amount);
	// A .wrl laid out (d3sno's lay_out_world, every marker set made): {"generated", "generators",
	// "scenes": [{"scene": "Scene\<name>.scn", "appearance": "Appearance\<name>.app" ("" for none),
	// "position": Vector3 (the minimum corner), "rotation": Quaternion, "centre", "half_extent": the scene's bounds (local),
	// "collision": "PhysMesh\<name>.phm" ("" for none)}],
	// "markers": [{"type", "group", "handle", "actor": "Actor\<name>.acr" (actor markers; "" otherwise),
	// "light": "Light\<name>.lit" (light markers only),
	// "position": Vector3, "rotation": Quaternion, "scale", "conditional", "tags" {tag: value}, a portal's
	// "dest_world", "dest_area", "entrance", "dest_entrance", "quest_range" when tagged, "scene" (index, -1 for the
	// world's own sets)}], "missing_scenes", "missing_sets", "unread"}; {} with get_error() set.
	Dictionary world_info(const String &name, const Array &placed = Array(), const Dictionary &labels = Dictionary());
	static Array run_label_rules(const Array &rules, const Array &potential, const PackedVector2Array &places,
			const Dictionary &game);
	Dictionary marker_set_info(const String &name);
	// A .lit (d3sno's LightDefinition rows): {"type" (0 directional, 1 point, 2 spot, 3 cylindrical,
	// 4 point linear), "flags", "ignore_flags", "projected_texture" ("" for none), "duration" (ticks),
	// "priority", "max_player_distance", "states": [state A, state B], each {path name: {"count",
	// "loop": Vector2, "distribution", "function", "at_zero", "at_one", "nodes": [{"min", "max",
	// "time"}]}} with min and max as Color in the colour paths (the stored bytes as RGBA), else float;
	// path names as d3::LIGHT_PATH_NAMES}; {} with get_error() set.
	Dictionary light_info(const String &name);
	Dictionary string_list(const String &name);
	Dictionary particle_info(const String &name);
	// A power (.pow, d3sno's parse_power): {"handle", "scripted", "uses_secondary_resource",
	// "formula_count" (live script slots), "power_bits", "quest", "maps": {"General": [{"type", "tag",
	// "value" (int or float; a formula's text), "code" (bool: compiled code stored)}], ...} (Effect,
	// General, PvpGeneral, Contact0-3, PvpContact0-3; a map sharing an earlier one's block lists its
	// records too), "shares": {map name: the earlier map's name}}; {} with get_error() set.
	Dictionary power_info(const String &name);
	// The value of a power's tag (General, else Contact0), formulas run by d3sno's evaluator. values:
	// identifier class (int) or "class,a,b,c" (String) -> number, and "skill:HANDLE" -> the skill level
	// a nested run of that power sees; random_mode "" (draws from seed), "maximum", "minimum",
	// "draw_maximum", "draw_minimum". {"value", "warnings": PackedStringArray}; {} with get_error() set.
	Dictionary power_evaluate(const String &name, int64_t tag, const Dictionary &values, const String &random_mode,
			int64_t seed);
	String power_disassemble(const String &name, int64_t tag);
	// Runs formula code alone (an affix attribute's): {"value", "warnings"}; values and random_mode as
	// power_evaluate's (class 2 the item level).
	// Column `column` of row `row` of the power formula tables (PowerFormulaTables.gam); 0 outside them.
	double formula_table(int64_t row, int64_t column) const;
	Dictionary formula_run(const PackedByteArray &code, const Dictionary &values, const String &random_mode,
			int64_t seed);
	// A class's skill kit (.skl, d3sno's parse_skill_kit): {"handle", "traits": [{"power": "Power\<name>.pow",
	// "hidden", "unlock_level"}], "actives": [{"power", "category", "new_category", "unlock_level",
	// "granted", "rune_unlock_levels": [5]}], "power_fallbacks": [power paths]}; {} with get_error() set.
	Dictionary skill_kit_info(const String &name);
	static int64_t hash33(const String &text);
	// A scene's navigation (d3sno's navigation.parse_scene; on ps3 and x360 with its .nav):
	// {"width", "height" (squares, edge included), "square" (2.5, the side in world units),
	// "heights": PackedFloat32Array and "flags": PackedInt32Array per square, row by row (x fastest;
	// square (x, y) covers [x, x+1) * square on x and [y, y+1) * square on y from the scene's
	// position), "cells": PackedFloat32Array (min x y z, max x y z per cell, scene space),
	// "cell_flags": PackedInt32Array, "has_sections" (false: ps3 or x360 without its .nav),
	// "warnings": PackedStringArray}; {} with get_error() set.
	Dictionary scene_navigation(const String &name);
	// A .phm's triangles in use, three vertices each (the stored rows plus the mesh centre, scene
	// space), every mesh of the file; [] with get_error() set (also for a file with no triangles).
	PackedVector3Array collision_triangles(const String &name);
	// A .gam's item tables (d3sno's parse_balance; Switch only): {"type" (the table type word),
	// "item_types": [{"name", "gbid", "parent" (gbid, -1 for none), "flags", "body_slots": [4]}] (type 1),
	// "items": [{"name", "gbid", "actor": "Actor\<name>.acr" ("" for none), "type" (its item type's
	// gbid)}] (type 2)}; other table types give their type word only. {} with get_error() set.
	Dictionary balance_info(const String &name);
	// A monster (.mon): {flags, actor, type, race, idle_radius, combat_radius, modifiers (attribute
	// slots)}; {} when unreadable.
	Dictionary monster_info(const String &name);  // as actor_info
	Dictionary ai_behavior_info(const String &name);  // {states: the 8 slots' AIState paths, "" empty}
	Dictionary ai_state_info(const String &name);  // {decisions: [[entries]]}
	Dictionary treasure_class_info(const String &name);
	Dictionary condition_info(const String &name);
	// A sound (.snd): {"permutations": [{"bank": "SoundBank\<name>.sbk", "sample_hash", "weight"}]}.
	Dictionary sound_info(const String &name);
	// One sample of a bank by its hash: {"format": "pcm" (16-bit, interleaved) or "ogg" (the Ogg
	// file's bytes), "data", "rate", "channels", "loop_start", "loop_end" (-1 without a loop)};
	// {} with get_error() set when the bank has no such row or its file is not readable.
	Dictionary sound_sample(const String &bank, int64_t sample_hash);
	// A .mus: {flags, volume_db, delay_min, delay_delta (seconds), "entries": [{bank, sample_hash,
	// volume_db, start_min, start_delta, end, loop_count, loop_start, loop_end, fade_in_time,
	// fade_out_time}], "random": [{sound, period_min, period_delta}]}.
	Dictionary music_info(const String &name);
	// An .ams: {background, "random": [{sound, radius_min, radius_delta, period_min, period_delta}],
	// fixed, interval_offset, interval_length} (sounds as "Sound\<name>.snd", times in seconds).
	Dictionary ambient_info(const String &name);
	Dictionary reverb_info(const String &name);
	// A conversation (.cnv): {kind, icon (over its NPC), "npcs": [5 actor paths, primary first], "nodes": [{kind, uid,
	// speaker, listener, anim_tag, gender, class, "times": [i32 words], "true", "false", "children"}]}.
	Dictionary conversation_info(const String &name);
	Dictionary conversation_script(const String &name);
	Dictionary recipe_info(const String &name);
	// The conversations an actor takes part in (an index over every .cnv, built on first use):
	// [{"name": "Conversation\<name>.cnv", "kind", "role" (0 primary NPC, 1..4 alternate)}].
	Array conversations_with(const String &actor);
	// The index conversations_with reads (every conversation's head: thousands of files, seconds),
	// built now: on a D3Game of its own, on a thread, before the game needs it.
	void build_conversation_index();
	// Takes the index another D3Game on the same folder built (build_conversation_index), so this
	// one need not read the conversations again; false when that one has none or is on another build.
	bool adopt_conversation_index(const Ref<D3Game> &other);
	// A quest (.qst): {type, uid, act, level_area (a bounty's, path), "unassigned": [sets],
	// "unassigned_failures": [failure sets], "steps": [{name, uid, flags (bit 0 resumable, 1 save partial
	// completion, 6 selectable), "sets": [{next_step,
	// "objectives": [{uid, kind, param_1, param_2, "targets": [paths], item (row id +0x20: a GBID),
	// row_2, text_1, text_2, hidden}]}], "bonus_sets": [sets, next_step -1], "failures": [[{kind,
	// param_1, param_2, target (path), text_1}]]}], "completion_steps": [uids]}.
	// A target is its file path ("Actor\\X.acr"), "" when none. kind: d3sno's objective kinds (0 Had
	// Conversation, 2 Kill Monster, 3 Interact With Actor, 4 Enter Level Area, 6 Enter World, 7 Enter
	// Trigger, 8 Complete Quest, 12 Game Flag Set, 13 Event Received, ...).
	PackedByteArray file_bytes(const String &name);  // a game file's bytes as stored (dev and tests)
	Dictionary quest_info(const String &name);
	// An act (.act): {"quests": [quest paths in story order], "start_world", "start_entrance",
	// "start_area"} (ActDefinition: arQuests pair at record +12, 4-byte entries; tStartLocDefault at
	// record +4032).
	Dictionary act_info(const String &name);
	// A script (.scr): {"messages": [{event, unique_id, handler, flags, count, "filters": [{kind, value, second, text}]}],
	// "chunk": function} with function = {upvalues, params, vararg, max_stack, "code" (instruction
	// words), "constants" (null, bool, float or String), "protos": [functions]}; {} when unreadable.
	Dictionary script_info(const String &name);
	// A power's Lua chunk: {"chunk": the parsed function as script_info's} ({} when it has none).
	Dictionary power_script_info(const String &name);
	Dictionary conductor_info(const String &name);  // phases, their sequences' messages, the chunk
	// A quest range (.qsr): [{start_quest, start_step, end_quest, end_step}], quests as paths.
	Array quest_range_info(const String &name);
	// A conversation list (.cnl): [{conversation, requirement, flags, label, player_flag, quest_current,
	// quest_current_step, quest_assigned, quest_active, quest_complete, quest_range, crafter, item (a
	// GBID), "level_areas": [paths], special_event, class_flags}], files as paths.
	Array conversation_list_info(const String &name);
	// d3sno's gbid: the game balance id of a name (case-insensitive hash, signed; -1 for "").
	static int64_t gbid(const String &name);

	// ---- console save files (account.dat, profile.dat, heroes/<16 hex>.dat; d3/save.h) ----
	// None of these needs open(). Each file is a protobuf record behind an XOR stream; "stored" bytes
	// are the file's, "plain" bytes the protobuf. Errors: the result is empty and get_error() is set.
	//
	// The XOR stream alone: stored -> plain and plain -> stored.
	static bool box_in_view(const PackedVector3Array &corners, const Transform3D &to_view, float tan_x, float tan_y, float near, float far);
	static bool any_in_view(const PackedVector3Array &points, const Transform3D &to_view, float tan_x, float tan_y, float near, float far);
	static PackedByteArray save_decode(const PackedByteArray &stored);
	static PackedByteArray save_encode(const PackedByteArray &plain);
	// A hero file read (stored bytes; plain with obscured = false):
	// {"record": the tree, "summary": {...}, "missing_required": PackedStringArray (paths such as
	// "digest.level" of required fields the file left out; they are in "record" with their defaults)}.
	// The tree: one key per field present, named as in the spec ("digest", "saved_attributes", ...);
	// a message is a Dictionary, a repeated field an Array, integers int (uint64 as the same 64 bits,
	// sint as signed, sfixed32 as signed), bool, float, string String (UTF-8), bytes PackedByteArray;
	// fields the spec leaves unnamed: "_unknown": [{"field", "wire", "value": int (wire 0, 1, 5) or
	// PackedByteArray (wire 2)}] in the message holding them.
	// Hero summary: {"has_digest", "version", "id" (hero_id.id_low), "id_high", "name", "class_gbid",
	// "level" (digest), "attribute_level" (the Level attribute, -1 when absent), "flags", "hardcore",
	// "female", "deceased", "seasonal" (season_created != 0), "season", "last_played_act",
	// "highest_unlocked_act", "time_played", "is_new" (no saved_data), "file_name" ("<16 hex>.dat",
	// "" without a digest)}; {} when the bytes are not a protobuf record.
	Dictionary hero_save_info(const PackedByteArray &bytes, bool obscured = true);
	// account.dat, same shape; summary {"version", "last_played_hero_id", "flags", "season_id",
	// "partitions": [partition ids], "version_required" (-1 when absent), "needs_upgrade" (version < 115
	// or version_required != 265: the spec's older-release saves, to be kept read-only)}.
	Dictionary account_save_info(const PackedByteArray &bytes, bool obscured = true);
	// profile.dat, same shape; summary {"paragon_level", "paragon_level_hardcore", "heroes" (count),
	// "fallen_heroes" (count)}. fallen_heroes entries are kept as PackedByteArray (not described).
	Dictionary profile_save_info(const PackedByteArray &bytes, bool obscured = true);
	// A record tree (as "record" above, edited or built) back to file bytes (stored; plain with
	// obscured = false). Fields in ascending number order, required fields always written (missing ones
	// with their defaults), unknown fields as they were; a file the game wrote comes back byte for byte.
	// An unknown key or a value of the wrong type is an error.
	PackedByteArray hero_save_bytes(const Dictionary &record, bool obscured = true);
	PackedByteArray account_save_bytes(const Dictionary &record, bool obscured = true);
	PackedByteArray profile_save_bytes(const Dictionary &record, bool obscured = true);
	// A new level-1 hero (spec 12), stored bytes. hero: {"name" (required), "class_gbid" (required),
	// "flags" (player_flags, default 0), "create_time" (Unix time, default now), "season_created"
	// (default 0, left out), "version" (default 905), "hero_id" (default: FNV-1a 64 of the name's
	// UTF-8, plus 1 while it is 0 or its low 32 bits match one of "existing_ids": Array of ints)}.
	// The file name is hero_save_file_name(id); saved_data, quests and items are left out.
	PackedByteArray hero_save_new(const Dictionary &hero);
	// A default account (spec 12), stored bytes: version 116, digest {116, last_played_hero_id {0, id},
	// zero banner, flags 0}, partition 0 with empty attributes, console_data.version_required 265.
	PackedByteArray account_save_new(int64_t last_played_hero_id = 0);
	static String hero_save_file_name(int64_t hero_id);  // "<16 lowercase hex>.dat"
	// A saved attribute key (spec 7.2): saved_id | parameter << 12 as int32; -1 = no parameter
	// (Level: save_attribute_key(80) == -4016).
	static int64_t save_attribute_key(int64_t saved_id, int64_t parameter = -1);
	// Bit-packed id lists (spec 7.3), by asset-list index: the set indices of a stored bitfield, and
	// the stored form of indices: {"bitfield": PackedByteArray, "bitfield_leading_null_bytes",
	// "use_bitfield" (bool: the bitfield is smaller than 4 bytes per id, else write the plain list)}.
	static PackedInt32Array save_bits_unpack(const PackedByteArray &bitfield, int64_t leading_null_bytes = 0);
	static Dictionary save_bits_pack(const PackedInt32Array &indices);

	// The CoreTOC index (read on first use): the name of a SNO by (group, handle), "" when the index
	// has none; the handle of a name (case folded), -1 when none.
	String sno_name(int group, int handle) const;
	int64_t sno_handle(int group, const String &name) const;
	// The SNO group of the files a pattern names (e.g. "Worlds\\*.wrl", "Quest\\*.qst", "Power\\*.pow"):
	// the group whose index holds the most of their base names; -1 when the index holds none or two
	// groups hold as many. Use it
	// with sno_handle / sno_name to turn a file path into its handle and back. Kept per pattern.
	int64_t sno_group(const String &pattern);
	Dictionary material_pass(const String &shader_map);  // shader_pass by the map's name (appearance_info's "shader")
	static Ref<Image> white_alpha(const Ref<Image> &coverage);  // white with an 8-bit image's values as its alpha
	int index_size() const;
	Array index_unread() const;  // [{"index": ..., "message": ...}]

protected:
	static void _bind_methods();

private:
	bool read_appearance(const String &name, d3::Appearance &app);
	bool read_bytes(const std::string &name, std::vector<uint8_t> &out);
	bool read_ani(const String &name, d3::AniFile &ani);
	Dictionary effect_item(const d3::EffectItem &it) const;
	std::string path_of(uint32_t group, const char *folder, const char *ext, int32_t handle) const;
	Array texture_blocks(const std::vector<d3::ParticleTexture> &list);
	Dictionary shader_pass(int32_t shader_map);  // a shader map's drawn pass (clean-room description)
	std::string group_path(int32_t group, int32_t handle) const;  // by d3sno's group table
	const d3::Power *power_by_handle(int32_t handle);  // read once and kept, for class 22 reads
	const d3::Power *power_named(const String &name);

	std::vector<float> formula_tables_;  // PowerFormulaTables.gam's rows, FORMULA_TABLE_COLUMNS each (read by open)
	std::map<std::string, std::vector<uint32_t>> banks_;
	std::map<std::string, int64_t> sno_groups_;  // sno_group by lowered pattern
	bool conversation_index_ready_ = false;
	void ensure_conversation_index();
	std::map<int32_t, std::vector<std::string>> conversation_unlockers_;  // conversation -> those unlocking it
	std::map<int32_t, std::vector<std::pair<std::string, std::pair<int32_t, int32_t>>>> conversations_by_actor_;  // .sbk path -> sample hashes by row
	std::map<int32_t, std::unique_ptr<d3::MaterialLook>> masters_;  // scene materials by handle; null: unreadable
	std::map<int32_t, std::unique_ptr<d3::Power>> powers_;  // by handle; null: unreadable
	Dictionary read_actor_info(const String &name);
	Dictionary read_monster_info(const String &name);
	std::map<std::string, Dictionary> actor_infos_, monster_infos_;  // by name, at most INFOS_KEPT each

	bool actors_read_ = false;
	std::map<std::string, std::vector<std::string>> actors_by_app_;  // lowered .app path -> actor paths

	// shared by the D3Games open on the same folder (open): its archives' tables are read once and
	// held once (about 150 MB a copy); its reads are safe from several threads
	std::shared_ptr<d3::GameFolder> folder_;
	String error_;
};

}  // namespace godot
