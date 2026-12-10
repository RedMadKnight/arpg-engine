// D3Game: a game folder for GDScript. Opens every .cpk archive below a folder and reads files by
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
#include "d3/power.h"

#include <godot_cpp/classes/image.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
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
	Array unread_archives() const;  // [{"archive": ..., "message": ...}]
	int file_count() const;
	PackedStringArray list(const String &pattern) const;
	bool has(const String &name) const;
	// The file's bytes; empty with get_error() set when it cannot be read.
	PackedByteArray read(const String &name);
	String sha256(const String &name);  // of the bytes read, "" when they cannot be read
	// A .tex decoded to RGBA8 (one level of one face, or one volume slice); null with get_error() set.
	Ref<Image> texture(const String &name, int level = 0, int face = 0, int z = 0);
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
	Dictionary actor_info(const String &name);
	// The actors whose appearance is this .app (names, sorted); every actor is read on the first call.
	PackedStringArray appearance_actors(const String &name);
	// An .ani bound to an .app's skeleton as glTF binary (d3sno's export anims/<handle>.glb layout: the
	// bone nodes, one animation per permutation with data); on ps3 and x360 the companion .can is read.
	// Empty with get_error() set.
	PackedByteArray animation_glb(const String &ani_name, const String &app_name);
	// An .ani's permutations: [{"name", "fps", "keyframes", "has_data"}]; [] with get_error() set.
	Array animation_info(const String &ani_name);
	// A .wrl laid out (d3sno's lay_out_world, every marker set made): {"generated", "generators",
	// "scenes": [{"scene": "Scene\<name>.scn", "appearance": "Appearance\<name>.app" ("" for none),
	// "position": Vector3 (the minimum corner), "rotation": Quaternion, "centre", "half_extent": the scene's bounds (local),
	// "collision": "PhysMesh\<name>.phm" ("" for none)}],
	// "markers": [{"type", "group", "handle", "actor": "Actor\<name>.acr" (actor markers; "" otherwise),
	// "light": "Light\<name>.lit" (light markers only),
	// "position": Vector3, "rotation": Quaternion, "scale", "conditional", "tags" {tag: value}, a portal's
	// "dest_world", "dest_area", "entrance", "dest_entrance", "quest_range" when tagged, "scene" (index, -1 for the
	// world's own sets)}], "missing_scenes", "missing_sets", "unread"}; {} with get_error() set.
	Dictionary world_info(const String &name);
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
	Dictionary monster_info(const String &name);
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
	// A conversation (.cnv): {kind, "npcs": [5 actor paths, primary first], "nodes": [{kind, uid,
	// speaker, listener, anim_tag, gender, class, "times": [i32 words], "true", "false", "children"}]}.
	Dictionary conversation_info(const String &name);
	// The conversations an actor takes part in (an index over every .cnv, built on first use):
	// [{"name": "Conversation\<name>.cnv", "kind", "role" (0 primary NPC, 1..4 alternate)}].
	Array conversations_with(const String &actor);
	// d3sno's gbid: the game balance id of a name (case-insensitive hash, signed; -1 for "").
	static int64_t gbid(const String &name);

	// The CoreTOC index (read on first use): the name of a SNO by (group, handle), "" when the index
	// has none; the handle of a name (case folded), -1 when none.
	String sno_name(int group, int handle) const;
	int64_t sno_handle(int group, const String &name) const;
	int index_size() const;
	Array index_unread() const;  // [{"index": ..., "message": ...}]

protected:
	static void _bind_methods();

private:
	bool read_appearance(const String &name, d3::Appearance &app);
	bool read_bytes(const std::string &name, std::vector<uint8_t> &out);
	bool read_ani(const String &name, d3::AniFile &ani);
	std::string path_of(uint32_t group, const char *folder, const char *ext, int32_t handle) const;
	const d3::Power *power_by_handle(int32_t handle);  // read once and kept, for class 22 reads
	const d3::Power *power_named(const String &name);

	std::map<std::string, std::vector<uint32_t>> banks_;
	bool conversation_index_ready_ = false;
	std::map<int32_t, std::vector<std::pair<std::string, std::pair<int32_t, int32_t>>>> conversations_by_actor_;  // .sbk path -> sample hashes by row
	std::map<int32_t, std::unique_ptr<d3::Power>> powers_;  // by handle; null: unreadable

	bool actors_read_ = false;
	std::map<std::string, std::vector<std::string>> actors_by_app_;  // lowered .app path -> actor paths

	std::unique_ptr<d3::GameFolder> folder_;
	String error_;
};

}  // namespace godot
