extends SceneTree
## Headless tests on the synthetic export in tests/fixture/export.
##
##   godot --headless --path . --script res://tests/run_tests.gd
##
## Exit code 0 when every check passes.

var failures := 0
var checks := 0


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL: ", what)


func _initialize() -> void:
	_run.call_deferred()


## Playlists, ducking, reverb, audio volumes and the ambient spots.
class NameBook:
	extends RefCounted
	var affix_by_gbid := {7: {"rare_prefix": 3, "rare_suffix": 4}, 8: {"rare_prefix": -1, "rare_suffix": -1}}
	const TEXTS := {"KindA": {1: "[ms]mag"}, "KindB": {1: "[fs]Gwiazda"}, "LentA": {1: "[ms]ognisty[fs]ognista"}, "LentB": {1: "Ognia"}}
	func has(file: String) -> bool: return file.ends_with("|xx")
	func sno_name(_group: int, handle: int) -> String: return ["", "KindA", "KindB", "LentA", "LentB"][handle]
	func string_list(file: String) -> Dictionary: return TEXTS.get(file.get_slice("\\", 1).get_slice(".stl", 0), {})


## The grass of a sampling grid, and what lies over a creature's skin.
func _overlay_checks() -> void:
	var C := preload("res://viewer/clutter.gd")
	var full := 15 | (0xFFFFFF << 8)
	var samples := PackedInt32Array()
	for i in 9:  # 3 x 3 samples: kind 7 at half height, the last column bare
		samples.append_array([0, 7 << 8 | 127, 0 if i % 3 == 2 else full])
	var random := RandomNumberGenerator.new()
	random.seed = 4
	var by: Dictionary = C.plants({"nx": 3, "ny": 3, "samples": samples, "base": Vector2(10, 20)}, 0.0, 255.0, random)
	var fine: bool = by.keys() == [7] and (by[7] as Array).size() > 0
	for p: Array in by.get(7, []):
		fine = fine and p[0].x >= 10.0 and p[0].x <= 15.0 and p[0].y >= 20.0 and p[0].y <= 35.0 and is_equal_approx(p[0].z, 127.0) and is_equal_approx(p[1], 1.0)
	check(fine, "plants only in cells whose four corners have some, at the samples' height")
	check(is_equal_approx(C.brightness(127 << 8), C.SHADE) and C.brightness(0) == 0.0, "a plant out of the sun is darker")
	var lit: String = C.lit_code(preload("res://viewer/particle.gdshader").code)
	check(not lit.contains("unshaded") and not lit.contains("fog_disabled") and lit.contains("VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)"), "the grass takes the scene's light and fog")
	var O := preload("res://viewer/skin_overlays.gd")
	var mi := MeshInstance3D.new()
	mi.mesh = BoxMesh.new()
	var clear_skin := StandardMaterial3D.new()
	clear_skin.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
	mi.set_surface_override_material(0, clear_skin)
	var skin := ShaderMaterial.new()
	skin.shader = O.SHADER
	skin.render_priority = O.OVER_SKIN
	var flash := StandardMaterial3D.new()
	mi.set_meta("skin", skin)
	O.put(mi, flash)
	check(mi.material_overlay != skin and mi.material_overlay.next_pass == flash and flash.render_priority > mi.material_overlay.render_priority, "a flash lies over the frost, the frost over a see-through skin")
	O.put(mi, null)
	check(mi.material_overlay == skin and O.over(mi) == null, "the frost stays when the flash goes")
	O.pairs.clear()
	mi.free()


func _power_rule_checks() -> void:
	var R := preload("res://viewer/power_rules.gd")
	var S := preload("res://viewer/skills.gd")
	var was := S.runes
	var kept := R.kept
	S.runes = {"p": 1}
	R.kept = {["p", R.DEATH_CHANCE, 1]: 0.5, ["p", R.DEATH_TYPE, 1]: 5.0, ["p", R.DEATH_RUNES + 3, 1]: -1.0,
			["q", R.DEATH_CHANCE, -1]: 1.0, ["q", R.DEATH_TYPE, -1]: -1.0,
			["p", S.TAG_PROC_COEFFICIENT, 1]: 0.5, ["p", R.RUNE_PROC + 2, 1]: 0.5, ["p", R.COMBO_PROC + 2, 1]: 0.4}
	check(R.special_death(self, "p", 0.4) == 0x12070 and R.special_death(self, "p", 0.6) == -1 and R.special_death(self, "q", 0.0) == -1 and R.special_death(self, "", 0.0) == -1, "a power's own death comes at its chance, none without a kind")
	R.kept.merge({["p", R.DEATH_RUNES + 3, 1]: 1.0, ["p", R.DEATH_RUNES + 2, 1]: 1.0}, true)
	check(R.special_death(self, "p", 0.9) == 0x12050, "a rune's own death in place of the power's")
	check(is_equal_approx(R.proc(self, "p"), 0.25) and is_equal_approx(R.proc(self, "p", 2), 0.1), "the on-hit share: the power's, its rune's, its combo stage's")
	S.runes = was
	R.kept = kept


class NoGame:  # a game folder with nothing in it
	func has(_path: String) -> bool:
		return false

	func list(_pattern: String) -> Array:
		return []


## An item's own damage and armour: a legendary's from the ordinary item of its level, each copy rolled from its
## seed within the row's variances, a crafted weapon not varied, a primal's armour whole.
func _item_roll_checks() -> void:
	var l: Object = load("res://viewer/loot.gd").new(NoGame.new())
	var sword := {"gbid": 1, "type": 7, "flags": 0, "level": 20, "required_level": 20, "damage_min": 10.0, "damage_delta": 5.0,
			"attacks_per_second": 1.2, "armor": 0.0, "armor_delta": 0.0, "damage_min_variance": 4.0, "damage_delta_variance": 3.0}
	var better := sword.merged({"gbid": 2, "level": 60, "required_level": 58, "damage_min": 100.0}, true)
	var legend := sword.merged({"gbid": 3, "flags": 1, "level": 20, "damage_min": 0.0, "damage_delta": 0.0, "damage_min_variance": 0.0,
			"damage_delta_variance": 0.0}, true)
	var coat := sword.merged({"gbid": 4, "type": 8, "damage_min": 0.0, "armor": 30.0, "armor_delta": 6.0}, true)
	l.items = [sword, better, legend, coat]
	l.by_gbid = {1: sword, 2: better, 3: legend, 4: coat}
	l._take_base(legend, sword)
	var seen := {}
	var inside := true
	for s in range(1, 60):
		var it := sword.merged({"seed": s})
		l.vary(it)
		seen[it["damage_min"]] = true
		inside = inside and it["damage_min"] >= 10.0 and it["damage_min"] <= 14.0 and it["damage_delta"] >= 5.0 and it["damage_delta"] <= 8.0
	var again := sword.merged({"seed": 5})
	l.vary(again)
	var once: float = again["damage_min"]
	l.vary(again)
	var made := sword.merged({"seed": 5, "crafted": 1})
	l.vary(made)
	var high := legend.merged({"seed": 5, "item_level": 70})
	l.vary(high)
	var low := legend.merged({"seed": 5, "item_level": 30})
	l.vary(low)
	var primal := coat.merged({"seed": 5, "ancient": 2})
	l.vary(primal)
	check(inside and seen.size() == 5 and again["damage_min"] == once and made["damage_min"] == 10.0 and high["damage_min"] == 100.0
			and low["damage_min"] == 10.0 and primal["armor"] == 36.0,
			"an item's own damage and armour: " + str([seen.size(), once, made["damage_min"], high["damage_min"], low["damage_min"], primal["armor"]]))


## Ropes (viewer/ropes.gd): which leave the straight line, how many knots, the points drawn.
func _rope_checks() -> void:
	var ropes: GDScript = load("res://viewer/ropes.gd")
	var still := [Vector3.ZERO, Vector3.ZERO, 0.0]
	check(not ropes.moves_off({"physics": "", "wave_x": [[0.0, 0.0, 0.0]], "jitter": [still]})
			and ropes.moves_off({"physics": "", "jitter": [still, [Vector3.ZERO, Vector3(1, 1, 0), 0.5]]})
			and ropes.moves_off({"physics": "Physics/a.phy"}) and ropes.moves_off({"wave_y": [[0.0, 2.0, 0.0]]}),
			"a rope leaves the line by jitter, a wave or its physics file")
	check(ropes.knots_of({"width": 5, "flags": 0}, 30.0) == 5 and ropes.knots_of({"width": 2, "flags": 32, "knots_per_foot": 0.3}, 30.0) == 9
			and ropes.knots_of({"width": 90}, 1.0) == 16 and ropes.knots_of({"width": 3, "flags": 32, "knots_per_foot": 1.0}, 0.5) == 2,
			"a rope's knots: its own number, or by its length; 2 to 16")
	var bend: PackedVector3Array = ropes.drawn_points(PackedVector3Array([Vector3.ZERO, Vector3(5, 3, 0), Vector3(10, 0, 0)]))
	var highest := 0.0
	for p in bend:
		highest = maxf(highest, p.y)
	check(bend.size() == 12 and bend[0].is_zero_approx() and bend[11].is_equal_approx(Vector3(10, 0, 0)) and highest > 2.8
			and ropes.drawn_points(PackedVector3Array([Vector3.ZERO, Vector3(16, 0, 0)])).size() == 17,
			"a bent rope is drawn smoothly through its knots, from end to end")
	check(is_equal_approx(ropes._at([[2.0, 4.0, 0.0], [6.0, 6.0, 1.0]], 0.5, 0.0, 1.0), 5.0)
			and (ropes._at([[Vector3.ZERO, Vector3(2, 0, 0), 0.0]], 0.3, Vector3.ZERO, 0.5) as Vector3).is_equal_approx(Vector3(1, 0, 0)),
			"a rope's curves drawn between min and max, numbers and vectors")


## Trails (viewer/trails.gd section): a ribbon, two crossed, a tube.
func _trail_checks() -> void:
	var trails: GDScript = load("res://viewer/trails.gd")
	var pairs := [[Vector3(0, 0, 0), Vector3(0, 0, 2)], [Vector3(5, 0, 0), Vector3(5, 0, 2)]]
	var line: Array = trails.section(pairs, 0, 0)
	var cross: Array = trails.section(pairs, 1, 0)
	var tube: Array = trails.section(pairs, 2, 8)
	var round_ok := true
	for strip: Array in tube:
		round_ok = round_ok and is_equal_approx((strip[0][0] as Vector3).distance_to(Vector3(0, 0, 1)), 1.0) and is_zero_approx((strip[0][0] as Vector3).x)
	check(line.size() == 1 and line[0][0][0] == Vector3.ZERO and line[0][1][1] == Vector3(5, 0, 2) and cross.size() == 2
			and is_equal_approx(absf((cross[1][0][0] as Vector3).y), 1.0) and is_equal_approx((cross[1][0][0] as Vector3).z, 1.0)
			and tube.size() == 8 and round_ok and tube[0][0][0].is_equal_approx(Vector3(0, 0, 2)) and tube[7][3] == 0.0,
			"a trail's section: a ribbon, two crossed, a tube of its segments")


func _item_table_checks() -> void:
	var l: Object = load("res://viewer/loot.gd").new(NoGame.new())
	l.item_types = {1: {"gbid": 1, "parent": -1, "enchant_level": 2}, 2: {"gbid": 2, "parent": 1, "enchant_level": 0},
			3: {"gbid": 3, "parent": 2, "enchant_level": 7}, 4: {"gbid": 4, "parent": -1}}
	check(l.enchant_level_needed(2) == 2 and l.enchant_level_needed(3) == 2 and l.enchant_level_needed(4) == 0,
			"the Mystic's level by the highest type naming one")
	var w := PackedInt32Array()
	w.resize(220)
	w[4] = 7
	w[114] = 9
	l.drop_weights = {"axe": w}
	var axe := {"name": "Axe"}
	var fallen := [l.drop_weight(axe, 5), l.drop_weight(axe, 6), l.drop_weight(axe, 200)]
	l.for_vendor = true
	check(fallen == [7, 0, 0] and l.drop_weight(axe, 5) == 9 and l.drop_weight(axe, 6) == 0, "a vendor's own weights")


func _streak_checks() -> void:
	var K := preload("res://viewer/streaks.gd")
	check(K.tier_of(9) == -1 and K.tier_of(10) == 0 and K.tier_of(74) == 4 and K.tier_of(5000) == 9, "a streak's tier by its count")
	check(K.pays(1000.0, 1.5) == 500 and K.pays(1000.0, 1.0) == 0 and K.pays(1000.0, 0.4) == 0 and K.pays(333.0, 1.25) == 83, "a broken streak pays its pool times its multiplier less one")
	check(K.fuse_left(5.0, 4.0, 8.0, 2.0) == 1.0 and is_equal_approx(K.fuse_left(9.0, 4.0, 8.0, 2.0), 0.5) and K.fuse_left(20.0, 4.0, 8.0, 2.0) == 0.0, "the fuse is full in the starting time, then burns down")
	check(K.trap_seconds(0.0, 1, 30.0, 10.0, 120.0) == 30.0 and K.trap_seconds(0.0, 3, 30.0, 10.0, 120.0) == 50.0 and K.trap_seconds(25.0, 2, 30.0, 10.0, 120.0) == 45.0 and K.trap_seconds(115.0, 3, 30.0, 10.0, 120.0) == 120.0, "a trap's kills lengthen their power, between its ends")
	check(K.filled("{s1} |4ofiara:ofiary:ofiar;!", "3", 3) == "3 ofiary!" and K.filled("{s1} |4ofiara:ofiary:ofiar;!", "12", 12) == "12 ofiar!" and K.filled("{s1} |4victim:victims;!", "1", 1) == "1 victim!", "a number's plural")
	check(K.clock(75.4) == "1:15", "seconds as minutes and seconds")


func _item_name_checks() -> void:
	var N := preload("res://viewer/item_names.gd")
	check(N.form("[ms]ognisty[fs]ognista[p]ogniste", "fs") == "ognista" and N.form("[ms]ognisty[fs]ognista", "ns") == "ognisty" and N.form("of Fire", "fs") == "of Fire", "a word takes the gender of the noun it goes with")
	var book := NameBook.new()
	var names := N.new(book, book, "xx", "enUS")
	var it := {"quality": 2, "gbid": 5, "seed": 12, "affixes": [8, 7], "rare_prefix": 1, "rare_suffix": 2}
	var said := names.name_of(it, "[fs]lampa")
	check(said in ["Mag Ognia", "Ognista Gwiazda"] and names.name_of(it, "[fs]lampa") == said, "a rare item has one two-word name of its own")
	it.merge({"rare_first": 0, "rare_list": 3, "rare_affix": 0, "rare_item": 0})
	check(names.name_of(it, "") == "Ognista Gwiazda", "a kept name: the affix's word first")
	it["rare_first"] = 1
	it["rare_list"] = 4
	check(names.name_of(it, "") == "Mag Ognia", "or the item's")
	it["unidentified"] = 1
	check(names.name_of(it, "") == "", "an unidentified one shows its base name")


func _buff_bar_checks() -> void:
	var B := preload("res://viewer/buff_bar.gd")
	check(B.tag_of(B.ICON, 0) == 0x42100 and B.tag_of(B.ICON, 9) == 0x42109 and B.tag_of(B.ICON, 10) == 0x42110 and B.tag_of(B.ICON, 31) == 0x42131, "a buff's tags count in decimal")
	var bar := B.new()
	bar.locale = "xx"
	var how := {"icon": ImageTexture.new(), "image": 5, "harmful": false, "timed": true, "button": true, "button_time": true, "text": "a"}
	bar.looks = {"p|0": how, "p|1": how, "q|0": how.merged({"harmful": true, "timed": false, "button": false, "button_time": false}, true), "r|0": how.merged({"icon": null}, true)}
	var out := bar.shown(null, [{"power": "q", "n": 0, "from": 0.0, "until": 9.0, "count": 1}, {"power": "p", "n": 0, "from": 0.0, "until": 10.0, "count": 1},
			{"power": "p", "n": 1, "from": 0.0, "until": 20.0, "count": 3}, {"power": "r", "n": 0, "from": 0.0, "until": INF, "count": 1}], 5.0, "xx", "xx")
	var frame: Array = out["frame"]
	check(frame.size() == 2 and frame[0]["left"] == 15.0 and frame[0]["count"] == 3, "one icon for a power's buffs of one image: the longest time, the most instances")
	check(frame[1]["harmful"] and frame[1]["left"] == -1.0, "the harmful last, no time where it is not to be shown")
	check(is_equal_approx(out["buttons"]["p"]["share"], 0.75) and out["buttons"]["r"]["share"] == 0.0 and not out["buttons"].has("q"), "the skill button's bar and glow")
	bar.looks["p|2"] = how.merged({"into": 0, "image": 6, "text": "b"}, true)
	var both: Array = [{"power": "p", "n": 2, "from": 0.0, "until": 9.0, "count": 1}, {"power": "p", "n": 0, "from": 0.0, "until": 9.0, "count": 1}]
	var joined: Array = bar.shown(null, both, 5.0, "xx", "xx")["frame"]
	check(joined.size() == 1 and joined[0]["text"] == "a\nb" and bar.shown(null, [both[0]], 5.0, "xx", "xx")["frame"].size() == 1, "a buff that merges its tooltip has no icon beside the one it merges into")
	var M := preload("res://viewer/text_marks.gd")
	var spoken := M.locale
	M.locale = "plPL"
	check(M.resolve("|5trafiony:trafiona; 3 |4raz:razy:razy;", false) == "trafiony 3 razy" and M.resolve("|5On:Ona;", true) == "Ona", "a text's marks: the hero's form, the number's form")
	check(M.resolve("[color=#112233]22[/color] |4potwor:potwory:potworow;") == "22 potwory" .replace("22", "[color=#112233]22[/color]") and M.resolve("1,5 |4a:b:c;") == "1,5 b" and M.resolve("x |4a:b;") == "x b", "colours are no numbers; parts; none")
	check(M.form_of(21, 3, "ruRU") == 0 and M.form_of(21, 3, "plPL") == 2 and M.form_of(12, 3, "plPL") == 2 and M.form_of(0, 2, "frFR") == 0, "forms by language")
	M.cases = M.read_cases("Маг\t7\tмагов\r\n")
	M.cases_of = "plPL"
	check(M.resolve("(|3-7(Маг)) |3-1(Лук)") == "(магов) Лук", "a word's case by the table")
	M.cases_of = ""
	M.locale = spoken
	var T := preload("res://viewer/anim_tree.gd")
	var turns := [[-225.0, {"tag": 5, "speed": 1.0}], [112.5, {"tag": 4, "speed": 0.5}], [225.0, {"tag": 4, "speed": 1.0}]]
	check(T.turn_at(turns, 20.0).is_empty() and is_equal_approx(T.turn_at(turns, 168.75)["speed"], 0.75) and T.turn_at(turns, -900.0)["tag"] == 5, "a turn's steps by its speed")


func _light_curve_checks() -> void:
	var L := preload("res://viewer/light_curves.gd")
	check(is_equal_approx(L.time_at(1.25, true, 0.0, 1.0), 0.25) and is_equal_approx(L.time_at(1.0, true, 0.2, 0.8), 0.4), "a lasting light's curve wraps between its loop points")
	check(L.time_at(1.25, false, 0.0, 1.0) == 1.0 and L.time_at(3.0, true, 0.0, 0.0) == 1.0, "a passing one, or one with no loop, holds its end")
	var node := func(t: float, v: float) -> Dictionary: return {"time": t, "min": v, "max": v}
	var info := {"flags": 0, "duration": 60, "states": [{"intensity": {"loop": Vector2(0, 1), "nodes": [node.call(0.0, 0.0), node.call(0.5, 2.0), node.call(1.0, 0.0)]},
			"radius": {"nodes": [node.call(0.0, 6.0)]}}]}
	check(L.moves(info["states"][0]) and not L.moves({"radius": info["states"][0]["radius"]}), "a light moves when a path has more than one node")
	var set := L.new()
	var light := OmniLight3D.new()
	light.set_meta("reach_scale", 1.5)
	set.add(light, info)
	check(light.light_energy == 0.0 and is_equal_approx(light.omni_range, L.range_of(0.0, 6.0) * 1.5) and set.entries.size() == 1, "a flash starts at its curve's start, its radius times the marker's scalar")
	set.entries[0].age = 0.5
	set._show(set.entries[0])
	check(is_equal_approx(light.light_energy, 2.0), "and is full at the middle")
	set.add(light, info)
	check(set.entries.size() == 1, "a light set again is driven once")
	set.drop(light)
	check(set.entries.is_empty(), "and let go")
	var half := L.range_of(10.0, 30.0)
	check(is_equal_approx(pow(1.0 - pow(20.0 / half, 4.0), 2.0), 0.5) or absf(pow(1.0 - pow(20.0 / half, 4.0), 2.0) - 0.5) < 0.01,
			"a light is at half midway from its inner to its outer radius")
	var still := func(v: Variant) -> Dictionary: return {"nodes": [{"time": 0.0, "min": v, "max": v}]}
	set.add(light, {"flags": 1, "duration": 60, "ignore_flags": 16, "states": [{"color": still.call(Color(1, 0, 0)), "intensity": still.call(2.0),
			"ambient_color": still.call(Color(0, 0, 1)), "ambient_intensity": still.call(1.0)}]})
	check(is_equal_approx(light.light_energy, 2.0) and light.light_color.srgb_to_linear().is_equal_approx(Color(1, 0, 0.5)), "a light's ambient part is added to it")
	check(light.light_cull_mask & L.LAYER_CHARACTER and not (light.light_cull_mask & (L.LAYER_SCENE | L.LAYER_SCENERY)), "one that ignores scenery falls on characters only")
	check(L.layers_of(1) & L.LAYER_SCENE and not (L.layers_of(1) & L.LAYER_CHARACTER) and L.layers_of(0) & 7 == 7, "one that ignores characters falls on scenery, a plain one on all")
	light.free()
	set.free()


func _world_sound_checks() -> void:
	var A := preload("res://viewer/audio.gd")
	var E := preload("res://viewer/emitters.gd")
	var M := preload("res://viewer/main.gd")
	check(A.next_entry(1, 3, -1) == 0 and A.next_entry(1, 3, 0) == 1 and A.next_entry(1, 3, 2) == 0, "a playlist that does not shuffle goes in order")
	var twice := false
	for i in 40:
		twice = twice or A.next_entry(3, 3, 1) == 1
	check(not twice, "a shuffled playlist does not play an entry twice running")
	check(A.loops({"flags": 1}) and not A.loops({"flags": 4}) and A.loops({}), "music flag 0: it loops")
	check(is_equal_approx(A.duck_toward(0.0, -10.0, 0.5), -6.0) and is_equal_approx(A.duck_toward(-9.0, -10.0, 0.5), -10.0), "ducking goes down 12 dB a second, no further than the deepest")
	check(is_equal_approx(A.duck_toward(-10.0, 0.0, 1.0), -1.0) and A.duck_toward(-1.0, 0.0, 1.0) == 0.0, "and back at 9")
	var high: AudioEffect = A.dsp_effect(5, PackedFloat32Array([90.0, 1.0, 0, 0, 0, 0, 0, 0]), PackedFloat32Array([0, 0, 0, 0, 0, 0, 0, 0]))
	check(high is AudioEffectHighPassFilter and is_equal_approx((high as AudioEffectFilter).cutoff_hz, 90.0)
			and A.dsp_effect(9, PackedFloat32Array(), PackedFloat32Array()) == null, "a sound's effect by its record's type")
	check(A.bus_for({"type": 0, "flags": 0}) == "EffectsDucked" and A.bus_for({"type": 0, "duck": -6.0}) == "Effects"
			and A.bus_for({"type": 3}) == "Ambience" and A.bus_for({"type": 2, "flags": 1 << 11}) == "Voice", "a sound's bus by its type and ducking")
	var cave := A.reverb_values({"room": 0.0, "reverb": -12.0, "decay_time": 5.29, "decay_hf_ratio": 0.7})
	var room := A.reverb_values({"room": -7.0, "reverb": -7.0, "decay_time": 0.7, "decay_hf_ratio": 1.3})
	check(cave["room_size"] > room["room_size"] and cave["wet"] > room["wet"] and room["damping"] == 0.0, "a cave echoes longer and louder than a small room")
	check(A.fixed_first({"fixed": "", "interval_offset": 2.0}) == -1.0 and A.fixed_first({"fixed": "a.snd", "interval_offset": 2.0}) == 2.0, "the fixed-interval sound starts at its offset")
	var far := A.around(Vector3(1, 2, 3), {"radius_min": 5.0, "radius_delta": 0.0})
	check(is_equal_approx(far.distance_to(Vector3(1, 2, 3)), 5.0), "a random sound comes from its radius")
	check(is_equal_approx(A.doppler_pitch(1.0, 0.0), 1.0) and A.doppler_pitch(1.0, 100.0) > 1.0 and A.doppler_pitch(1.0, -100.0) < 1.0
			and A.doppler_pitch(2.0, 100.0) > A.doppler_pitch(1.0, 100.0) and A.doppler_pitch(0.0, 100.0) == 1.0, "a sound that comes nearer is higher")
	check(E.standing({"events": [{"message": 1000, "trigger": 0, "attach": 3, "file": "c.snd", "hardpoint": 0}]}) == [["c.snd", 0]], "and its sounds from the start")
	check(E.standing({"events": [{"message": 1000, "trigger": 25, "attach": 5, "file": "a.ams", "hardpoint": 7},
			{"message": 22, "trigger": 0, "attach": 5, "file": "b.ams", "hardpoint": 7}]}) == [["a.ams", 7]], "an actor's ambient sounds from the start")
	var spot := E.Spot.new()
	root.add_child(spot)
	spot.half = 10.0
	check(spot.nearest(Vector3(4, 3, 0)).is_equal_approx(Vector3(4, 0, 0)) and spot.nearest(Vector3(40, 3, 0)).is_equal_approx(Vector3(10, 0, 0)), "a capsule's nearest point")
	spot.free()
	var ball := {"at": Vector3.ZERO, "turn": Basis.IDENTITY, "radius": 5.0, "half": Vector3.ONE}
	var box := {"at": Vector3.ZERO, "turn": Basis(Vector3(0, 0, 1), PI / 2.0), "radius": 0.0, "half": Vector3(10, 2, 5)}
	check(M._in_sound_zone(ball, Vector3(3, 3, 0)) and not M._in_sound_zone(ball, Vector3(4, 4, 0)), "a sphere of sound")
	check(M._in_sound_zone(box, Vector3(0, 9, 0)) and not M._in_sound_zone(box, Vector3(9, 0, 0)), "a turned box of sound")


func _run() -> void:
	var dir := ProjectSettings.globalize_path("res://tests/fixture/export")
	var index := ExportIndex.new()
	check(index.open(dir), "the fixture manifest opens")
	check(index.up_axis() == "+z", "the stored up axis is +z")
	check(index.entries("acr").size() == 1, "one actor")
	check(index.name_of("app", 9001) == "TA_Box", "names come from the manifest")
	check(not ExportIndex.new().open(dir + "/missing"), "a folder without a manifest is refused")
	check(ExportIndex.link({"group": "ani", "handle": 7}) == ["ani", 7], "a link reads as [group, handle]")
	check(index.path_of("app", 9001).ends_with("meshes/9001.glb"), "a handle with a mesh and a JSON: path_of gives the mesh")
	var app_json: Variant = index.read_json("app", 9001)
	check(app_json is Dictionary and app_json["looks"].size() == 2, "read_json gives the appearance JSON")
	_outfit_checks()
	_world_sound_checks()
	_light_curve_checks()
	_item_name_checks()
	_overlay_checks()
	_power_rule_checks()
	_streak_checks()
	_item_roll_checks()
	_item_table_checks()
	_rope_checks()
	_trail_checks()
	_buff_bar_checks()
	_game_catalog_checks()
	_attachment_checks()
	_left_scene_checks()
	_event_checks()
	_step_over_checks()
	_escort_checks()
	_render_thread_checks()
	_spoke_end_checks()
	_near_target_checks()
	_flight_checks()
	_blocking_checks()
	_reparent_checks()
	_let_go_checks()
	_start_order_checks()
	_native_hardpoint_checks()
	_lua_checks()
	_smooth_path_checks()
	_buff_stack_checks()
	_monster_power_checks()
	_pad_checks()
	check(ExportIndex.link(null).is_empty(), "a null link is empty")
	check(ExportIndex.missing_data(index.read_json("acr", 9101), app_json) == "", "the fixture export has every field the viewer uses")
	check(ExportIndex.missing_data({"looks": []}, null).contains("0.29"), "no appearance JSON: older than 0.29")
	check(ExportIndex.missing_data({}, {"looks": [], "hardpoints": []}).contains("0.29"), "an actor without looks: older than 0.29")
	check(ExportIndex.missing_data({"looks": []}, {"looks": []}).contains("0.30"), "no hardpoints: older than 0.30")

	var glb := ExportIndex.read_glb_json(index.path_of("ani", 9003))
	check(int(glb.get("extras", {}).get("d3sno_export", {}).get("appearance", -1)) == 9001,
			"the JSON chunk of an animation file names its appearance")

	# the anim set of the actor, with tag names and the animation that is not exported
	var catalog := AnimCatalog.new(index)
	check(catalog.has_anim_sets(), "the fixture has anim sets")
	var actor: Dictionary = index.read_json("acr", 9101)
	var items := catalog.for_actor(actor)
	check(items.size() == 3, "three animation records with a link (got %d)" % items.size())
	if items.size() == 3:
		check(items[0]["tag"] == "Idle" and items[0]["exported"], "the first record is Idle and exported")
		check(items[1]["tag"] == "tag 2" and not items[1]["exported"], "an unnamed tag and a missing file")
		check(items[2]["map"] == "weapon 1", "a weapon map record keeps its index")
	var by_skeleton := catalog.for_appearance(9001)
	check(by_skeleton.size() == 1 and by_skeleton[0]["handle"] == 9003, "animations by skeleton")

	# the mesh, its skeleton and its texture
	var root := Node3D.new()
	get_root().add_child(root)
	var axes := ModelLoader.up_axis_root("+z")
	root.add_child(axes)
	check((axes.basis * Vector3(0, 0, 1)).is_equal_approx(Vector3(0, 1, 0)), "stored +z becomes +y")
	var model := ModelLoader.load_glb(index.path_of("app", 9001))
	check(model != null, "the mesh loads")
	if model == null:
		_finish()
		return
	axes.add_child(model)
	var skeleton := ModelLoader.find_first(model, "Skeleton3D") as Skeleton3D
	check(skeleton != null and skeleton.get_bone_count() == 2, "a skeleton of two bones")
	var mesh_instance := ModelLoader.find_first(model, "MeshInstance3D") as MeshInstance3D
	check(mesh_instance != null, "a mesh instance")
	if mesh_instance != null:
		var material := mesh_instance.mesh.surface_get_material(0) as BaseMaterial3D
		check(material != null and material.albedo_texture != null, "the material has its texture")
		var box := mesh_instance.global_transform * mesh_instance.get_aabb()
		check(is_equal_approx(box.size.y, 2.0), "the box stands 2 units tall on +y (got %s)" % box.size)
	if skeleton == null:
		_finish()
		return

	# the animation bound to the mesh skeleton by joint name
	var bound := ModelLoader.bind_animations(index.path_of("ani", 9003), model, skeleton)
	check(bound["animations"].size() == 1, "one animation")
	check(bound["bound"] == 1, "one track bound (got %d)" % bound["bound"])
	check(bound["unbound"] == ["TA_Extra"], "the extra joint is reported (got %s)" % [bound["unbound"]])
	var anim: Animation = bound["animations"].values()[0] if bound["animations"].size() > 0 else null
	if anim != null:
		check(is_equal_approx(anim.length, 1.0), "the animation lasts one second")
		var library := AnimationLibrary.new()
		library.add_animation("bend", anim)
		var player := AnimationPlayer.new()
		model.add_child(player)
		player.root_node = player.get_path_to(model)
		player.add_animation_library("", library)
		player.play("bend")
		player.seek(0.5, true)  # the end of a looping animation wraps to 0
		var top := skeleton.find_bone("Bip01 Top")
		var q := skeleton.get_bone_pose_rotation(top)
		var want := Quaternion(Vector3.RIGHT, PI / 4.0)
		check(q.is_equal_approx(want) or q.is_equal_approx(-want), "the top bone turns 45 degrees at half time (got %s)" % q)
	_dungeon()
	_open_world()
	_burst()
	_finish()


## A burst of actor particles (actor_particles.gd): a system count of 2 at the start and no spawn rate
## gives two copies, born together, gone after one particle life (0.3 s), grown by the scale curve.
func _burst() -> void:
	var AP := preload("res://viewer/actor_particles.gd")
	var holder: Node3D = AP.new()
	var curve := func(nodes: Array, particle := false) -> Dictionary:
		return {"particle": particle, "loop": Vector2(0, 1), "nodes": nodes}
	var copies: int = holder.read({"system_count": curve.call([[0.0, 2.0, 2.0], [0.06, 0.0, 0.0]]),
			"particle_duration": curve.call([[0.0, 0.3, 0.3]]),
			"particle_scale": curve.call([[0.0, 1.0, 1.0], [1.0, 3.0, 3.0]], true)})
	for k in copies:
		holder.add_child(Node3D.new())
	root.add_child(holder)
	holder._process(0.15)
	var mid := (holder.get_child(0) as Node3D).scale.x
	holder._process(0.2)
	var gone := not (holder.get_child(0) as Node3D).visible and not (holder.get_child(1) as Node3D).visible
	check(copies == 2 and mid > 1.5 and mid < 2.5 and gone,
			"a burst of actor particles: 2 copies, grown halfway (%.2f), gone after their life" % mid)
	holder.queue_free()
	# out of the camera's view they wait from one look to the next, and lose no time by it
	var PS := preload("res://viewer/particle_system.gd")
	var was := [PS.view, PS.seen_from, PS.sleepers, PS.clock, PS.sleeper_next, PS.centre]
	PS.view = [Plane(Vector3.RIGHT, 100.0)]
	PS.seen_from = root
	PS.sleepers = []
	PS.sleeper_next = 0
	PS.centre = Vector3.ZERO
	check(PS.cards_reach(PackedFloat32Array([2, 0, 0, 3, 0, 2, 0, 4, 0, 0, 2, 0, 9, 9, 9, 9, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 1, 9, 9, 9, 9]), 2, 1) == 7.0,
			"how far a patch's cards reach")
	check(PS.out_of_view(Vector3(111, 0, 0), 10.0) and not PS.out_of_view(Vector3(109, 0, 0), 10.0), "out of view with all it reaches")
	var drift: Node3D = AP.new()
	drift.read({"particle_duration": curve.call([[0.0, 100.0, 100.0]]), "system_spawn_rate": curve.call([[0.0, 0.01, 0.01]]),
			"motion_cartesian_vel": curve.call([[0.0, Vector3(1, 0, 0), Vector3(1, 0, 0)]])})
	drift.add_child(Node3D.new())
	root.add_child(drift)
	drift.position = Vector3(50, 0, 0)
	drift._process(0.1)
	check(drift.is_processing() and PS.sleepers.is_empty(), "one in view runs each frame")
	drift.position = Vector3(118, 0, 0)
	PS.clock += 0.1
	drift._process(0.1)
	var waits: bool = drift.aside and not drift.is_processing() and PS.sleepers.size() == 1
	var x := (drift.get_child(0) as Node3D).position.length()
	PS.wake_waiting(0.2)
	drift._process(0.05)
	check(waits and is_equal_approx(drift.time, 0.4) and is_equal_approx((drift.get_child(0) as Node3D).position.length() - x, 0.2),
			"one out of view waits, then makes up for it (%s, %.2f, %.2f)" % [waits, drift.time, (drift.get_child(0) as Node3D).position.length() - x])
	drift.free()
	PS.view = was[0]
	PS.seen_from = was[1]
	PS.sleepers = was[2]
	PS.clock = was[3]
	PS.sleeper_next = was[4]
	PS.centre = was[5]
	_heard_around()


## The ambient spots (emitters.gd): some looked at each frame, a sound just put on weighed at once.
func _heard_around() -> void:
	var em: Node = preload("res://viewer/emitters.gd").new()
	var ears := Ears.new()
	em.audio = ears
	em.main = ears
	ears.walker = Node3D.new()
	ears.add_child(ears.walker)
	var on_it := Node3D.new()
	root.add_child(on_it)
	for i in 8:
		var s: Node3D = em.add("a%d.ams" % i, on_it)
		s.info = {"background": "b"}
		s.known = true
	em.round_heard = []
	var near: Array = []
	for _i in 4:
		em._look_at_some(Vector3(5, 0, 0), em.LOOK_EVERY / 4.0)
		near.append(em.near_last.size())
	check(near == [0, 0, 0, 8] and em.heard_last.size() == 8, "the spots looked at some each frame, heard once all were (%s, %d)" % [near, em.heard_last.size()])
	em.spots[3].free()
	em.add_sound("hum.snd", on_it)
	em._look_at_some(Vector3(5, 0, 0), 0.001)
	check(em.heard_last.size() == 8 and em.heard_last[-1][1].file == "hum.snd", "a sound put on is heard at once, one gone no more (%d)" % em.heard_last.size())
	em._look_at_some(Vector3(5, 0, 0), em.LOOK_EVERY * 2.0)
	em._look_at_some(Vector3(5, 0, 0), em.LOOK_EVERY / 2.0)
	var amid: Node3D = em.add_sound("amid.snd", on_it)
	em._look_at_some(Vector3(5, 0, 0), 0.001)
	var at_once: bool = em.heard_last.any(func(h: Array) -> bool: return is_same(h[1], amid))
	em._look_at_some(Vector3(5, 0, 0), em.LOOK_EVERY * 2.0)
	check(at_once and em.look_next < 0 and em.heard_last.any(func(h: Array) -> bool: return is_same(h[1], amid)),
			"and still is as the round it came in the midst of ends")
	amid.free()
	em._look_at_some(Vector3(5, 0, 0), em.LOOK_EVERY * 2.0)
	check(em.spots.size() == 8 and em.near_last.size() == 8, "and is off the list (%d)" % em.spots.size())
	on_it.free()
	em.free()
	ears.free()


class Ears extends Node:
	var fetch := Callable()
	var walker: Node3D = null
	func sound_rules(_s: String) -> Dictionary:
		return {"falloff_type": 0}
	func background_pick(_s: String) -> Dictionary:
		return {}


## An open world (dungeon.gd _run_open) on a made-up set: ground tiles (all exits, no edge tags),
## border tiles with the perimeter's edge type 2 on the sides along the border (straight ones, outer
## corners, elbows), a filler, and an entrance (set 200) and an exit (set 300) that fit straight
## borders. Every laid cell gets a tile whose exits and edges fit its neighbours.
func _open_world() -> void:
	const EN := 0xf000e
	const ES := 0xf000f
	const EE := 0xf0010
	const EW := 0xf0011
	var edge := {1: EN, 2: ES, 4: EE, 8: EW}
	var tiles: Array = [{"exits": 0, "tile_set": 401, "handle": 1, "weight": 100},
			{"exits": 15, "tile_set": 100, "handle": 2, "weight": 100, "tags": {}}]
	var shapes := [[11, 3], [7, 3], [14, 12], [13, 12],  # straight: N S W (edges N S) ...
			[10, 10], [9, 9], [6, 6], [5, 5],               # outer corners
			[15, 10], [15, 9], [15, 6], [15, 5]]             # elbows
	for k in shapes.size():
		var tags := {}
		for d: int in [1, 2, 4, 8]:
			if int(shapes[k][1]) & d:
				tags[edge[d]] = 2
		tiles.append({"exits": shapes[k][0], "tile_set": 100, "handle": 10 + k, "weight": 100, "tags": tags})
	for x in [11, 7, 14, 13]:
		tiles.append({"exits": x, "tile_set": 200, "handle": 100 + x, "custom": 0, "weight": 100, "tags": {}})
		tiles.append({"exits": x, "tile_set": 300, "handle": 200 + x, "custom": 0, "weight": 100, "tags": {}})
	var commands := [
		{"name": "Group", "kind": 9, "parent": -1, "tags": {0xd000f: 77}},
		{"name": "Neck", "kind": 18, "parent": 0, "tags": {0xf8022: 2, 0xf8024: 2}},
		{"name": "Fields A", "kind": 16, "parent": 1, "tags": {0xf8000: 6, 0xf9310: 0.6, 0xf9500: 0}},
		{"name": "Fields B", "kind": 16, "parent": 1, "tags": {0xf8000: 5, 0xf9310: 0.6, 0xf9500: 1}},
		{"name": "Perimeter", "kind": 15, "parent": 0, "tags": {0xf9130: 2}},
		{"name": "Ways", "kind": 19, "parent": 4, "tags": {0xf8012: 200, 0xf8014: 300, 0xf9600: 0, 0xf9601: 1}}]
	var gen := {"tiles": tiles, "tags": {0xd0002: 120, 0xd0003: 120}, "commands": commands}
	# ways of the weight 0 among others: none is laid, and no layout fails for them (the oasis rift's)
	var light: Array = tiles.map(func(t: Dictionary) -> Dictionary:
		return t.merged({"weight": 0}, true) if int(t["handle"]) in [111, 107, 211, 207] else t)
	var light_ok := true
	for s in range(1, 9):
		var got := Dungeon.generate({"tiles": light, "tags": gen["tags"], "commands": commands}, s)
		light_ok = light_ok and (got["failed"] as Array).is_empty() and not (got["placed"] as Array).any(func(e: Dictionary) -> bool:
			return int(e.get("handle", 0)) in [111, 107, 211, 207])
	check(light_ok, "a way in or out of the weight 0 is never laid while others weigh more")
	var made := Dungeon.generate(gen, 11)
	check((made["failed"] as Array).is_empty(), "an open world is laid with every command (failed %s)" % [made["failed"]])
	var placed: Array = made["placed"]
	var kinds := {}
	for e: Dictionary in placed:
		kinds[int(e.get("kind", -1))] = int(kinds.get(int(e.get("kind", -1)), 0)) + 1
	check(int(kinds.get(Dungeon.KIND_ENTRANCE, 0)) == 1 and int(kinds.get(Dungeon.KIND_EXIT, 0)) == 1,
			"an open world has one way in and one way out (%s)" % kinds)
	var by_cell := {}
	for e: Dictionary in placed:
		if not e.has("filler"):
			by_cell[e["cell"]] = e
	var tile_of := {}
	for t: Dictionary in tiles:
		tile_of[int(t["handle"])] = t
	var mismatched := 0
	for at: Vector2i in by_cell:
		var t: Dictionary = tile_of[int(by_cell[at]["handle"])]
		for d: int in [1, 2, 4, 8]:
			var open := by_cell.has(at + Dungeon.STEP[d])
			if open != bool(int(t["exits"]) & d):
				mismatched += 1
	check(by_cell.size() > 30 and mismatched == 0,
			"every open-world cell's exits face its laid neighbours (%d cells, %d wrong)" % [by_cell.size(), mismatched])
	# a neck of its own set: one tile of 2 x 2 cells, a field at each end, no other tile over its cells;
	# a scene of 2 x 2 cells and an exit room (one scene, three cells it covers) as well
	for way in 2:
		var neck := {0xf0300: way, 0xf0102: 2, 0xf0103: 2}
		neck.merge({EE: 2, EW: 2} if way == 0 else {EN: 2, ES: 2})
		tiles.append({"exits": 15, "tile_set": 101, "handle": 300 + way, "weight": 100, "tags": neck})
	tiles.append({"exits": 15, "tile_set": 103, "handle": 310, "weight": 100, "tags": {0xf0102: 2, 0xf0103: 2}})
	var covered := func(x: int) -> Dictionary: return {"enabled": 1, "exits": x, "scene": "", "handle": -1}
	tiles.append({"exits": 0xffffff, "tile_set": 301, "handle": -1, "weight": 100, "custom": 2, "size": Vector2i(2, 2), "tags": {},
			"cells": [{"enabled": 1, "exits": 15, "scene": "Scene\\exit_room.scn", "handle": 320}, covered.call(15), covered.call(10), covered.call(9)]})
	gen["commands"][1]["tags"][0xf8005] = 101
	gen["commands"][2]["tags"][0xf8000] = 7
	gen["commands"][3]["tags"].merge({0xf8000: 8, 0xd000f: 78}, true)
	gen["commands"][5]["tags"][0xf8014] = 301
	(gen["commands"] as Array).append({"name": "Big", "kind": 20, "parent": 0, "tags": {0xf8005: 103}})
	var wrong := []
	for s in 8:
		var laid := Dungeon.generate(gen, 40 + s)
		if not (laid["failed"] as Array).is_empty():
			wrong.append(laid["failed"])
			continue
		var over := {}
		var found := {}
		var areas := {}
		for e: Dictionary in laid["placed"]:
			var h := int(e["handle"])
			var size := 2 if h >= 300 else 1
			if h >= 300:
				found[h if h < 300 or h > 301 else 300] = e
			areas[int(e["area"])] = true
			for x in size:
				for y in size:
					var m: Vector2i = (e["cell"] as Vector2i) + Vector2i(x, y)
					if over.has(m):
						wrong.append("two tiles at %s" % m)
					over[m] = h
		if not found.has_all([300, 310, 320]) or not areas.has_all([77, 78]):
			wrong.append([found.keys(), areas.keys()])
			continue
		var at: Vector2i = found[300]["cell"]
		var along: Array = [Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(2, 0), Vector2i(2, 1)]
		if int(found[300]["handle"]) == 301:
			along = along.map(func(v: Vector2i) -> Vector2i: return Vector2i(v.y, v.x))
		if not along.all(func(v: Vector2i) -> bool: return over.has(at + v) and int(over[at + v]) != 1):
			wrong.append("nothing before the neck's end")
	check(wrong.is_empty(), "a chokepoint is one tile between two fields, a scene of several cells stands alone on them (%s)" % [wrong])
	# rooms on open ground: each a cell of its own set, none taken by a substitute
	tiles.append({"exits": 15, "tile_set": 102, "handle": 330, "weight": 100, "tags": {}})
	tiles.append({"exits": 15, "tile_set": 104, "handle": 340, "weight": 100, "custom": 0, "tags": {}})
	gen["commands"] = [
		{"name": "Group", "kind": 9, "parent": -1, "tags": {0xd000f: 77}},
		{"name": "Rooms", "kind": 0, "parent": 0, "tags": {0xf8000: 2, 0xf8005: 102, 0xf801a: 15}},
		{"name": "Fields", "kind": 16, "parent": 0, "tags": {0xf8000: 7, 0xf9310: 0.6}},
		{"name": "Perimeter", "kind": 15, "parent": 0, "tags": {0xf9130: 2}},
		{"name": "Other", "kind": 20, "parent": 2, "tags": {0xf8005: 104}}]
	var off := []
	for s in 8:
		var laid := Dungeon.generate(gen, 70 + s)
		var rooms: Array = (laid["placed"] as Array).filter(func(e: Dictionary) -> bool: return int(e["handle"]) == 330)
		var others: Array = (laid["placed"] as Array).filter(func(e: Dictionary) -> bool: return int(e["handle"]) == 340)
		if not (laid["failed"] as Array).is_empty() or rooms.size() != 2 or others.size() != 1 or (laid["placed"] as Array).size() < 30:
			off.append([laid["failed"], rooms.size(), others.size()])
	gen["commands"].append({"name": "Late", "kind": 9, "parent": 0, "tags": {0xd000f: 79}})
	check(not (Dungeon.generate(gen, 70)["placed"] as Array).any(func(e: Dictionary) -> bool: return int(e["area"]) != 77),
			"a later group's level area does not spread over the open world")
	check(off.is_empty(), "an open world's Add Rooms lays its rooms on the ground (%s)" % [off])
	tiles.append({"exits": 15, "tile_set": 104, "handle": 341, "weight": 1, "custom": 0, "tags": {}})
	check(range(8).all(func(s: int) -> bool: return (Dungeon.generate(gen, 70 + s, Dungeon.ATTEMPTS, 341)["placed"] as Array).any(
			func(e: Dictionary) -> bool: return int(e["handle"]) == 341)),
			"the scene an open bounty needs comes first of those put in another's place too")
	tiles.append({"exits": 15, "tile_set": 104, "handle": 342, "weight": 1, "custom": 0, "tags": {0xf0102: 2, 0xf0103: 2}})
	check(range(8).all(func(s: int) -> bool: return (Dungeon.generate(gen, 70 + s, Dungeon.ATTEMPTS, 342)["placed"] as Array).any(
			func(e: Dictionary) -> bool: return int(e["handle"]) == 342)),
			"and one of several cells, whose place is not the others'")
	tiles.append({"exits": 15, "tile_set": 104, "handle": 343, "weight": 1, "custom": 0, "tags": {}})
	tiles.append({"exits": 15, "tile_set": 105, "handle": 343, "weight": 1, "custom": 0, "tags": {}})
	check(range(8).all(func(s: int) -> bool: return (Dungeon.generate(gen, 70 + s, Dungeon.ATTEMPTS, 343)["placed"] as Array).any(
			func(e: Dictionary) -> bool: return int(e["handle"]) == 343)),
			"and one listed in two tile sets, laid from the first")


## Our layout of a generated world (dungeon.gd) on a made-up generator: an entrance tile (set 200, one
## exit S), a hub and a spoke of plain tiles (set 100, every combination of exits; their Border N and S
## tags ask for the filler's set), a dead-end room (set 101) and an exit (set 300), plus a filler tile
## (set 401, no exits).
func _dungeon() -> void:
	var tiles: Array = [{"exits": 0, "tile_set": 401, "handle": 1, "weight": 100}]
	for x in range(1, 16):
		tiles.append({"exits": x, "tile_set": 100, "handle": 100 + x, "weight": 100, "tags": {0xf0001: 401, 0xf0005: 401}})
	for x in [1, 2, 4, 8]:
		tiles.append({"exits": x, "tile_set": 101, "handle": 200 + x, "weight": 100})
		tiles.append({"exits": x, "tile_set": 300, "handle": 300 + x, "weight": 100})
	tiles.append({"exits": 2, "tile_set": 200, "handle": 400, "weight": 100})
	var gen := {"tiles": tiles, "tags": {0xd0002: 240, 0xd0003: 240}, "commands": [
		{"name": "Group", "kind": 9, "parent": -1, "tags": {0xd000f: 77}},
		{"name": "Entrance", "kind": 1, "parent": 0, "tags": {0xf8005: 200, 0xf8006: 2}},
		{"name": "Hub", "kind": 3, "parent": 0, "tags": {0xf8007: 2}},
		{"name": "Spoke", "kind": 4, "parent": 0, "tags": {}},
		{"name": "Room", "kind": 0, "parent": 2, "tags": {0xf8005: 101}},
		{"name": "Off", "kind": 0, "parent": 2, "tags": {0xf8005: 101, 0xf8021: 0}},
		{"name": "Exit", "kind": 2, "parent": 3, "tags": {0xf8005: 300, 0xd0010: 9001, 0xd0053: 172}}]}
	var made := Dungeon.generate(gen, 5)
	check((made["failed"] as Array).is_empty(), "the dungeon is laid out with every command (failed %s)" % [made["failed"]])
	var leading := (made["placed"] as Array).filter(func(e: Dictionary) -> bool: return e.has("leads"))
	check(leading.size() == 1 and leading[0]["leads"] == {3: [9001, 172, -1]} and int(leading[0]["kind"]) == Dungeon.KIND_EXIT,
			"the exit's tile alone bears the world its command leads to (%s)" % [leading])
	var grouped := [{"kind": Dungeon.KIND_GROUP, "parent": -1, "tags": {0xd0010: 9002, 0xd0053: 172, 0xd0020: 9003}},
			{"kind": Dungeon.KIND_ROOMS, "parent": 0, "tags": {0xd0010: 9004}}]
	check(Dungeon.leads_of(grouped, 1) == {3: [9004, -1, -1], 2: [9003, -1, -1]}
			and Dungeon.leads_of_groups(grouped) == {2: [9003, -1, -1], 3: [9002, 172, -1]},
			"a command's own way goes before its group's")
	check(Dungeon.leads_of_groups(grouped + [{"kind": Dungeon.KIND_GROUP, "parent": -1, "tags": {0xd0010: 9005, 0xd0020: 9003}}]) \
			== {2: [9003, -1, -1]}, "groups that name different worlds lead a plain room to none")
	var by_cell := {}
	var handles := {}
	for p: Dictionary in made["placed"]:
		check(not by_cell.has(p["cell"]), "one tile per cell")
		by_cell[p["cell"]] = p
		handles[int(p["handle"])] = int(handles.get(int(p["handle"]), 0)) + 1
		check(int(p["area"]) == 77 and is_equal_approx(p["position"].x, p["cell"].x * 240.0),
				"a tile stands at its cell, in the group's level area")
	check(handles.get(400, 0) == 1 and by_cell.has(Vector2i.ZERO) and int(by_cell[Vector2i.ZERO]["handle"]) == 400,
			"one entrance, at the origin")
	var exits := 0
	var rooms := 0
	for h: int in handles:
		exits += handles[h] if h > 300 and h < 400 else 0
		rooms += handles[h] if h > 200 and h < 300 else 0
	check(exits == 1 and rooms == 1, "one exit and one room; the disabled command adds none (%d, %d)" % [exits, rooms])
	# every exit of a tile meets an exit of the tile beyond it, and every tile is reached from the entrance
	var exit_of := {}
	for p: Dictionary in made["placed"]:
		for t: Dictionary in tiles:
			if int(t["handle"]) == int(p["handle"]):
				exit_of[p["cell"]] = int(t["exits"])
	var step := {1: Vector2i(-1, 0), 2: Vector2i(1, 0), 4: Vector2i(0, 1), 8: Vector2i(0, -1)}
	var back := {1: 2, 2: 1, 4: 8, 8: 4}
	var matched := true
	for c: Vector2i in exit_of:
		for d: int in step:
			if exit_of[c] & d and not (int(exit_of.get(c + step[d], 0)) & int(back[d])):
				matched = false
	check(matched, "every exit leads into a matching exit")
	var seen := {Vector2i.ZERO: true}
	var queue: Array = [Vector2i.ZERO]
	while not queue.is_empty():
		var c: Vector2i = queue.pop_front()
		for d: int in step:
			if exit_of[c] & d and not seen.has(c + step[d]):
				seen[c + step[d]] = true
				queue.append(c + step[d])
	var walkable := exit_of.keys().filter(func(c: Vector2i) -> bool: return int(exit_of[c]) != 0)
	check(seen.size() == walkable.size(), "every tile is reached from the entrance (%d of %d)" % [seen.size(), walkable.size()])
	check(walkable.size() < made["placed"].size(), "border tiles stand where the placed scenes' Border tags ask")
	var again := Dungeon.generate(gen, 5)
	check(str(again["placed"]) == str(made["placed"]), "the same seed gives the same layout")
	var chosen_group := Dungeon.new()
	chosen_group.made = {0: [], 2: []}
	var either := [{"kind": 10, "parent": -1, "tags": {}}, {"kind": 9, "parent": 0, "tags": {0xd000f: 77}},
			{"kind": 9, "parent": 0, "tags": {0xd000f: 78}}]
	check(chosen_group._base_area(either) == 78, "the base level area is of a group that was laid, not of one a select left out")
	chosen_group.area = 78
	chosen_group.cells = {Vector2i.ZERO: {"links": 2}, Vector2i(1, 0): {"links": 3}, Vector2i(2, 0): {"links": 1}, Vector2i(1, -1): {"links": 0}}
	chosen_group.areas = {Vector2i.ZERO: 80, Vector2i(1, -1): 81}
	chosen_group._spread_areas()
	check(chosen_group.areas[Vector2i(1, 0)] == 80 and chosen_group.areas[Vector2i(2, 0)] == 80,
			"tiles no command laid take the level area of the tile they are joined to")
	# a group within a group: its commands' tiles in its area, the others' in the outer one's, even after it
	var nested: Dictionary = gen.duplicate(true)
	nested["commands"].insert(3, {"name": "Inner", "kind": 9, "parent": 2, "tags": {0xd000f: 78}})
	for k in range(4, 8):
		var c: Dictionary = nested["commands"][k]
		c["parent"] = {"Spoke": 0, "Room": 3, "Off": 3, "Exit": 4}[c["name"]]
	var halves := Dungeon.generate(nested, 5)
	var inner := (halves["placed"] as Array).filter(func(e: Dictionary) -> bool: return int(e["area"]) == 78)
	check(inner.any(func(e: Dictionary) -> bool: return int(e["handle"]) > 200 and int(e["handle"]) < 300)
			and not inner.any(func(e: Dictionary) -> bool: return int(e["handle"]) >= 300)
			and (halves["placed"] as Array).any(func(e: Dictionary) -> bool: return int(e["area"]) == 77),
			"a room lies in its own group's level area, the rest in the outer's (%s)" % [halves["failed"]])




## Hardpoints of a mesh read directly, named by their hash (Attachments.native_json).
## lua_vm.gd on a hand-built function: (a, b) -> Host(a + b), where Host answers at once or suspends.
## Straight walking: an open floor gives one straight line (a point per square on it), a wall
## across it is walked round without its corner being cut, a step too high is not walked over.
## Adventure Mode's bounties: the turn-in quest, the tracker's list, the waypoints' marks.
func _bounty_checks(QS: GDScript, obj: Callable) -> void:
	var qb = QS.new()  # Adventure Mode's turn-in quest: five bounties done, then a talk with Tyrael
	var turnin := "Quest\\Turnin.qst"
	var five := ["Q1", "Q2", "Q3", "Q4", "Q5"]
	var sent: Dictionary = obj.call(13, 7, "")
	sent["text_1"] = "A2BountyTurnin"
	sent["param_2"] = 5
	qb.infos[turnin] = {"type": 2, "unassigned": [{"next_step": 1, "objectives": [sent]}],
			"steps": [{"uid": 1, "name": "Talk", "flags": 0, "sets": [{"next_step": 3, "objectives": [obj.call(0, 8, "Tyrael")]}]}]}
	for b: String in five:
		qb.infos[b] = {"type": 5, "unassigned": [], "steps": [], "level_area": "LevelArea\\%s.lvl" % b, "bounty_kind": 1 if b == "Q2" else 0}
	var BL := load("res://viewer/bounties.gd")
	var counter: Node = BL.new()
	counter.quests = qb
	counter.turnins = BL.find_turnins(qb, [turnin, "Q1"])
	check(counter.turnins == {1: {"quest": turnin, "event": "A2BountyTurnin", "count": 5}}, "the act a turn-in quest is for, by its event")
	qb.use_bounties(five + [turnin])
	var states := []
	for b: String in five:
		qb.state[b] = -3
		counter.count(1, five)
		states.append(counter.turnin_state(1))
		if b == "Q3":  # a new world: a waiting quest's counters are told again
			qb.progress.clear()
			counter.recount({1: five})
	check(states == [0, 0, 0, 0, 1], "the turn-in quest starts with the act's last bounty (%s)" % [states])
	var shown: Array = counter.overview(1, {1: five}, func(q: String, l: String) -> String: return q.get_file() + l, "Bounties")
	check(shown[0] == "Bounties (5/5)" and shown[1].size() == 6 and shown[1][0] == ["Turnin.qstStep1Splash", false] and shown[1][1][1],
			"the tracker's list: the reward waiting, then the bounties done")
	check(counter.marks({1: five}, func(q: String, _l: String) -> String: return q)["levelarea\\q2.lvl"] == {"name": "Q2", "done": true, "boss": true},
			"a bounty marks its level area's waypoint")
	qb.happened("conversation", "Tyrael")
	check(counter.turnin_state(1) == 2, "the talk with Tyrael ends it")
	counter.free()
	var OL := load("res://viewer/objectives.gd")
	var hunt := func(uid: int, kind: int, target: String, text: String, flags: int) -> Dictionary:
		var o: Dictionary = obj.call(kind, uid, target)
		o["text_1"] = text
		o["flags"] = flags
		return o
	var qm = QS.new()
	qm.infos["M"] = {"type": 2, "unassigned": [], "steps": [{"uid": 1, "name": "Hunt", "flags": 0, "bonus_sets": [
			{"objectives": [hunt.call(6, 2, "Extra", "", 2)]}],
			"sets": [{"next_step": 3, "objectives": [hunt.call(1, 2, "Boss", "", 18), hunt.call(2, 3, "Lever", "", 18),
			hunt.call(3, 2, "Other", "", 16), hunt.call(4, 14, "", "Wave", 2), hunt.call(5, 18, "W", "", 18)]}]}]}
	qm.state["M"] = 1
	var pointed: Dictionary = OL.sought(OL.waited(qm), "w")
	check(pointed["actors"].keys() == ["boss", "extra"] and pointed["gizmos"].keys() == ["lever"] and pointed["clear"] and pointed["last"] \
			and pointed["groups"].keys() == [load("res://viewer/scripting.gd").hash33_ci("wave")],
			"what an objective flagged to be marked is about (%s)" % [pointed])
	qm.happened("actor", "Lever")
	qm.happened("monster", "Extra")
	pointed = OL.sought(OL.waited(qm), "elsewhere")
	check(pointed["gizmos"].is_empty() and pointed["actors"].size() == 1 and not pointed["clear"], "... not once it is met, a world only while in it")
	var QT := load("res://viewer/quest_tracker.gd")
	check(QT.counted("Freed: {Done} / {NEEDED} ({left})", 3, 5) == "Freed: 3 / 5 (2)" and QT.counted("No {c_red}mark{/c}", 1, 2) == "No {c_red}mark{/c}",
			"a quest text's own counters are filled in")


## A quest's meter: shown on the steps flagged for it once a script has set it, gone with the quest.
func _meter_checks(QS: GDScript, obj: Callable) -> void:
	var q: Object = QS.new()
	var steps := []
	for uid: int in [4, 5, 6]:  # the last without the flag
		steps.append({"uid": uid, "name": str(uid), "flags": 0 if uid == 6 else 16, "sets": [
				{"next_step": uid + 1, "objectives": [obj.call(4, uid, "Go%d" % uid)]}]})
	q.infos["Quest\\M.qst"] = {"type": 2, "unassigned": [{"next_step": 4, "objectives": [obj.call(4, 1, "Hall")]}], "steps": steps}
	q.side = ["Quest\\M.qst"]
	q.world = "W"
	q.set_meter("Quest\\M.qst", 0.5)  # not under way: nothing
	q.happened("area", "Hall")
	var seen := [q.meter("Quest\\M.qst")]
	q.set_meter("Quest\\m.qst", 0.25)
	seen.append_array([q.meter("Quest\\M.qst"), q.metered_side()])
	q.happened("area", "Go4")
	seen.append(q.meter("Quest\\M.qst"))
	q.set_meter("Quest\\M.qst", func() -> float: return 7.0)
	seen.append(q.meter("Quest\\M.qst"))
	q.happened("area", "Go5")
	seen.append(q.meter("Quest\\M.qst"))
	q.happened("area", "Go6")
	seen.append(q.meters.size())
	check(seen == [-1.0, 0.25, "Quest\\M.qst", 0.25, 1.0, -1.0, 0], "a quest's meter shows on its flagged steps, once set (%s)" % [seen])


## The keyed sounds of an animation posed from outside (a gate's), each as its time is passed.
## What the pressure plates and the quest scripts' small calls work out by themselves.
func _leftover_call_checks() -> void:
	var GatesLib: GDScript = load("res://viewer/gates.gd")
	var changes: Array = GatesLib.plate_changes({1: [1.0, true], 2: [5.0, false]}, {2: 5.0, 3: 6.0})
	check(changes == [[3], [1]], "a pressure plate tells who came onto it from who left it")
	var More: GDScript = load("res://viewer/hydra_more.gd")
	check(More.weapon_class_of("WEAPONCLASS_1HSWING") == 1 and More.weapon_class_of("WEAPONCLASS_ON_HORSE") == 27
			and More.weapon_class_of(0.0) == 0 and More.weapon_class_of("WEAPONCLASS_NONE") == -1, "weapon classes by their constants")
	check(More.SPECIAL_EVENT_FLAGS.size() == 8 and More.SPECIAL_EVENT_FLAGS.find("SPECIAL_EVENT_FLAG_P1_CRAZED_HERMIT") == 7,
			"the event flags saved with the hero in their order")
	var actor := Node3D.new()
	var name: String = More.attribute_name("ATTRIBUTE_DOES_NO_DAMAGE")
	check(More.set_attribute(root, actor, name, 1.0) and actor.get_meta("does_no_damage") == true
			and More.set_attribute(root, actor, name, 0.0) and actor.get_meta("does_no_damage") == false
			and not More.set_attribute(root, actor, "level", 1.0), "an attribute a script sets is kept on the actor and taken back")
	actor.free()
	var MainLib: GDScript = load("res://viewer/main.gd")
	var info := {"animations": [{"tag": 0x11000, "map": "default", "name": "own"}, {"tag": 0x11000, "map": "weapon1", "name": "sword"}]}
	check(MainLib.class_animation(info, [0x11070, 0x11000], 1) == "sword" and MainLib.class_animation(info, [0x11000], 2) == "",
			"a weapon class's animation comes from its set alone")


func _keys_passed_checks() -> void:
	var sfx: Node = load("res://viewer/sfx.gd").new()
	var heard := []
	sfx.look_at_key = func(_piece: Node3D, e: Array) -> void: heard.append(e[1])
	var anim := Animation.new()
	anim.set_meta("looks", [[0.0, "lift", 0, 0, 1.0, 0.0, 0.0], [9.3, "stop", 0, 0, 1.0, 0.0, 0.0]])
	var gate := Node3D.new()
	for way: Array in [[-0.001, 0.0], [0.0, 5.0], [5.0, 10.0]]:
		sfx.keys_passed(gate, anim, way[0], way[1])
	check(heard == ["lift", "stop"], "a gate's keyed events come once each on its way (%s)" % [heard])
	gate.free()
	sfx.free()


## An act with a start and one start override, for quests.gd.
class ActGame extends RefCounted:
	var over := "R"
	func act_info(_act: String) -> Dictionary:
		return {"start_world": "Town", "start_entrance": 7, "start_overrides": [{"world": "Hub", "entrance": 9, "quest_range": over}]}


## Which powers take life by themselves (skills.gd deals_damage), and what the monsters' powers call
## (hydra_monsters.gd): a curved projectile's way, whose summons are near, an actor held by another.
class MonsterPowerMain extends Node:
	var wanderers := []
	var walker: Node3D = null
	func _size(_p: Node3D) -> float: return 1.0


class MonsterPowerHost extends RefCounted:
	var attached := {}


func _monster_power_checks() -> void:
	var SK := preload("res://viewer/skills.gd")
	var HM := preload("res://viewer/hydra_monsters.gd")
	var with := func(tag: int, value: Variant, scripted := false) -> bool:
		SK.damaging.erase("TA_x")
		SK.infos["TA_x"] = {"maps": {"Contact0": [{"tag": 0x50020, "value": 4096}, {"tag": tag, "value": value}]}, "scripted": scripted}
		return SK.deals_damage(null, "TA_x")
	var struck := [with.call(0x50870, "1"), with.call(0x50980, "mDamageMin#Lightning"), with.call(0x50c00, 0.5), with.call(0x503b0, 1, true)]
	var spared := [with.call(0x50870, "0"), with.call(0x50930, "5"), with.call(0x503b0, 1), with.call(0x50980, 0.0)]
	SK.damaging.erase("TA_x")
	SK.infos.erase("TA_x")
	check(struck == [true, true, true, true] and spared == [false, false, false, false],
			"a power's damage: a scalar, an element's or a script's; not a resistance, a zero or none: %s %s" % [struck, spared])
	var dealt := func(maps: Dictionary, contact := 0, scripted := false) -> Dictionary:
		SK.infos["TA_x"] = {"maps": maps, "scripted": scripted}
		var d: Dictionary = SK.payload_damage(null, "TA_x", {}, contact)
		SK.infos.erase("TA_x")
		return d
	var quarter := [{"tag": 0x50870, "value": "0.25"}, {"tag": 0x50A00, "value": "30"}, {"tag": 0x50A10, "value": "4"}]
	var none := [{"tag": 0x50870, "value": "0"}, {"tag": 0x50940, "value": "0"}]
	check(dealt.call({"Contact0": quarter}) == {"scalar": 0.25, "parts": {"poison": [30.0, 4.0]}}
			and dealt.call({"Contact0": []}) == {"scalar": 1.0, "parts": {}}
			and dealt.call({"Contact0": none}) == {"scalar": 0.0, "parts": {}}
			and dealt.call({"Contact0": none, "Contact1": quarter})["scalar"] == 0.25
			and dealt.call({"Contact0": quarter, "Contact1": [{"tag": 0x50870, "value": "2"}]}, 1) == {"scalar": 2.0, "parts": {}}
			and dealt.call({"Contact0": none}, 0, true)["scalar"] == 1.0, "what a payload makes of its owner's damage")
	var read: Dictionary = SK.damage_values("TA_x", {"physical": [8.0, 3.0], "fire": [2.0, 1.0], "level": 12.0, "life": 90.0})
	check(read[6] == 8.0 and read[7] == 3.0 and read[8] == 2.0 and read[3] == 12.0 and read[101] == 90.0 and read[111] == 8.0
			and read[112] == 3.0, "the monster levels table's numbers a monster power's formulas read")
	var bend: float = PI * 0.5 * 4.0 / 2.0  # ticks of a quarter circle of radius 4 at speed 2
	check(HM.curve_at(2.0, 4.0, 0.0) == Vector2.ZERO and HM.curve_at(2.0, -4.0, bend).is_equal_approx(Vector2(4, -4))
			and HM.curve_at(2.0, 4.0, bend + 3.0).is_equal_approx(Vector2(10, 4))
			and HM.curve_at(2.0, 4.0, bend * 0.5).is_equal_approx(Vector2(4.0 * (1.0 - sqrt(0.5)), 4.0 * sqrt(0.5))),
			"a curved projectile: a quarter circle to its side, then straight on")
	var main := MonsterPowerMain.new()
	var bodies: Array[Node3D] = []
	for at: Vector3 in [Vector3.ZERO, Vector3(10, 0, 0), Vector3(60.5, 0, 0), Vector3(70, 0, 0), Vector3(5, 0, 0), Vector3(3, 0, 0)]:
		var p := Node3D.new()
		p.position = at
		if not bodies.is_empty():
			p.set_meta("summoner", bodies[0])
		bodies.append(p)
		main.wanderers.append({"piece": p})
	bodies[4].set_meta("dead", true)
	bodies[5].set_meta("summoner", bodies[1])
	check(HM.summons_of(main, bodies[0], 60.0) == [bodies[1], bodies[2]] and HM.summons_of(main, null, 60.0).is_empty(),
			"an actor's summons near it: the living ones it made itself, their bodies counted")
	var host := MonsterPowerHost.new()
	bodies[1].set_meta("ai_off", true)
	bodies[1].set_meta("ai_off_before", false)
	host.attached = {bodies[1]: bodies[3]}
	HM.step(host)
	var carried := bodies[1].position.is_equal_approx(Vector3(72, 0, 0))
	bodies[3].set_meta("dead", true)
	HM.step(host)
	check(carried and host.attached.is_empty() and not bool(bodies[1].get_meta("ai_off")),
			"an actor held by another stands before it, let go when the carrier dies")
	for p: Node3D in bodies:
		p.free()
	main.free()


## The eight stack rules of a power's buffs (skills.gd stack_buff).
## The script powers with their buffs' events written down, not run.
class HeardBuffs extends "res://viewer/power_scripts.gd":
	var told := []
	func _buff_event(_rec: Dictionary, name: String, args: Array) -> void:
		told.append([name, args.slice(0, 2), applied.is_empty()])
	func _alive(_holder: Variant) -> bool:
		return true
	func _piece(_holder: Variant) -> Node3D:
		return null


## Who comes first in a blow's events: the one that struck, then the one hit.
func _blow_event_checks() -> void:
	var s := HeardBuffs.new()
	var there := OnlyHero.new()
	s.main = there
	var foe := Node3D.new()
	var id: float = s._id(foe)
	s.live = {"a": [{"holder": id, "events": {"OnGetHitEffect": []}}], "b": [{"holder": s.HERO, "events": {"OnGetHitEffect": [], "OnHitEffect": []}}]}
	s.dealt(foe, 5.0, "", false, "")
	check(s.told == [["OnHitEffect", [s.HERO, id], false], ["OnGetHitEffect", [s.HERO, id], false]], "the hero strikes a foe (%s)" % [s.told])
	s.told.clear()
	s.hero_hit(5.0, foe, "fire")
	check(s.told == [["OnGetHitEffect", [id, s.HERO], false]] and s.applied.is_empty(), "a foe strikes the hero (%s)" % [s.told])
	# the cast paid for keeps its number and the bonus a buff gives it; a cast that is over is forgotten
	s.told.clear()
	s.live.clear()
	s.files = {"Power\\C.pow": {"ok": true, "handle": 7}, "Power\\A.pow": {"ok": true, "handle": 8}}
	var first: Dictionary = s._instance("Power\\A.pow", s.HERO, -1.0, Vector3.ZERO)
	var id_paid: int = s._paid_instance("Power\\C.pow")
	var other: Dictionary = s._instance("Power\\A.pow", s.HERO, -1.0, Vector3.ZERO)
	s.paid["Power\\C.pow"][1] = 0.5
	var made: Dictionary = s._instance("Power\\C.pow", s.HERO, -1.0, Vector3.ZERO)
	first["ended"] = true
	s._drop_instances()
	check(int(made["id"]) == id_paid and int(other["id"]) != id_paid and float(made.get("damage_bonus", 0.0)) == 0.5
			and s.paid.is_empty() and not s.instances.has(int(first["id"])) and s.instances.has(id_paid),
			"a cast paid for: its number, its bonus (%s)" % [s.instances.keys()])
	s.current = made
	check(s.dealing(foe, 10.0, "", false, "Power\\C.pow") == 15.0 and s.dealing(foe, 10.0, "", false, "Power\\A.pow") == 10.0
			and s._paid_instance("Power\\C.pow") == id_paid, "the bonus of the cast that strikes, no other's")
	s.current = {}
	check(s._paid_instance("Power\\C.pow", false) == 0 and s.paid.is_empty(), "a tick with no cast under way keeps no number")
	s.instances.clear()
	# what the buffs give is kept between askings: a buff put on, one more, and both taken off are seen
	s.live.clear()
	var inst: Dictionary = {"id": 1, "power": "Power\\A.pow", "owner": s.HERO, "templates": {}}
	var t: Dictionary = s._template(inst, 0)
	t["rule"] = 1
	t["max"] = 2
	t["attrs"] = [[77, -1, 2.0]]
	var sums := [s.hero_attribute(77, -1, 9.0)]
	for i in 2:
		s._apply_buff(inst, 0, s.HERO)
		sums.append(s.hero_attribute(77, -1, 9.0))
	s._apply_buff(inst, 0, id)
	sums.append(s.hero_attribute(77, -1, 9.0))
	for key: String in s.live.keys():
		for r: Dictionary in (s.live[key] as Array).duplicate():
			s._remove_record(r, 0, false)
	sums.append(s.hero_attribute(77, -1, 9.0))
	check(sums == [9.0, 2.0, 4.0, 4.0, 9.0], "the buffs' attributes summed as they come and go (%s)" % [sums])
	foe.free()
	there.free()
	s.free()


func _buff_stack_checks() -> void:
	_blow_event_checks()
	var SK := preload("res://viewer/skills.gd")
	var a := {"source": 1, "level": 1, "until": 10.0}
	var list: Array = []
	check(SK.stack_buff(list, a.duplicate(), SK.BUFF_STACK_ALWAYS, 2) and SK.stack_buff(list, a.duplicate(), SK.BUFF_STACK_ALWAYS, 2)
			and SK.stack_buff(list, {"source": 2, "level": 1, "until": 20.0}, SK.BUFF_STACK_ALWAYS, 2) and list.size() == 2
			and float(list[0]["until"]) == 20.0 and not SK.stack_buff(list, {"source": 2, "level": 0, "until": 30.0}, SK.BUFF_STACK_ALWAYS, 2),
			"Always: another one below the max, at the max the first replaced unless of a lower level")
	list = [a.duplicate(), a.duplicate()]
	check(SK.stack_buff(list, {"source": 2, "level": 1, "until": 5.0}, SK.BUFF_STACK_ONE_PER_SOURCE, 2) and list.size() == 3
			and SK.stack_buff(list, {"source": 1, "level": 1, "until": 7.0}, SK.BUFF_STACK_ONE_PER_SOURCE, 2) and list.size() == 3
			and float(list[0]["until"]) == 7.0, "One per source: counted per caster")
	list = [a.duplicate()]
	check(SK.stack_buff(list, {"source": 1, "level": 1, "until": 15.0}, SK.BUFF_STACK_REFRESH, 2) and list.size() == 2
			and float(list[0]["until"]) == 15.0 and SK.stack_buff(list, {"source": 1, "level": 1, "until": 18.0}, SK.BUFF_STACK_REFRESH, 2)
			and list.size() == 2 and float(list[0]["until"]) == 18.0 and float(list[1]["until"]) == 18.0,
			"Refresh: every instance refreshed, none added at the max")
	list = [a.duplicate(), {"source": 2, "level": 1, "until": 3.0}]
	check(SK.stack_buff(list, {"source": 2, "level": 1, "until": 12.0}, SK.BUFF_STACK_ONE_PER_SOURCE_REFRESH, 1)
			and list.size() == 2 and float(list[0]["until"]) == 10.0 and float(list[1]["until"]) == 12.0,
			"One per source + refresh: the caster's own refreshed")
	list = [a.duplicate()]
	check(not SK.stack_buff(list, {"source": 1, "level": 0, "until": 50.0}, SK.BUFF_STACK_NEVER, 1)
			and SK.stack_buff(list, {"source": 1, "level": 2, "until": 5.0}, SK.BUFF_STACK_NEVER, 1) and list.size() == 1
			and int(list[0]["level"]) == 2, "Never stack: replaced, a lower level refused")
	list = [a.duplicate()]
	check(not SK.stack_buff(list, {"source": 2, "level": 1, "until": 9.0}, SK.BUFF_STACK_LONGEST, 1)
			and SK.stack_buff(list, {"source": 2, "level": 1, "until": 11.0}, SK.BUFF_STACK_LONGEST, 1) and list.size() == 1
			and int(list[0]["source"]) == 2, "Longest: refused when it ends sooner")
	list = [a.duplicate()]
	check(SK.stack_buff(list, {"source": 1, "level": 1, "until": 4.0}, SK.BUFF_STACK_EXTEND, 1) and list.size() == 1
			and float(list[0]["until"]) == 4.0 and not SK.stack_buff(list, {"source": 2, "level": 1, "until": 3.0}, SK.BUFF_STACK_EXTEND, 1),
			"Extend: the caster's duration set anew, another caster's as Longest")
	list = [a.duplicate()]
	check(not SK.stack_buff(list, a.duplicate(), SK.BUFF_STACK_EXISTING, 5) and list.size() == 1, "Existing: refused when one is there")
	# an animation file's permutation for a play (main.gd permutation_pick, braki2 108)
	var M := load("res://viewer/main.gd")
	check(M.permutation_pick([0, 0], 0.9) == 0 and M.permutation_pick([], 0.5) == 0,
			"permutations without weights: permutation 0")
	check(M.permutation_pick([1, 3], 0.2) == 0 and M.permutation_pick([1, 3], 0.3) == 1
			and M.permutation_pick([0, 5], 0.0) == 1, "permutations picked by weight")


## The gamepad (main.gd, braki2 193-196): the pad's kind by Godot's vendor / product ids or its name,
## the buttons' logical names and the default scheme's actions.
func _pad_checks() -> void:
	var M := load("res://viewer/main.gd")
	check(M.pad_kind({"vendor_id": "1356", "product_id": "3302"}, "DualSense Wireless Controller") == "ps5"
			and M.pad_kind({"vendor_id": "1356", "product_id": "3570"}, "") == "ps5"
			and M.pad_kind({"vendor_id": "1356", "product_id": "1476"}, "") == "ps4"
			and M.pad_kind({"vendor_id": "0x054c", "product_id": "0x09cc"}, "") == "ps4"
			and M.pad_kind({}, "PS5 Controller") == "ps5" and M.pad_kind({}, "Sony DualShock 4") == "ps4"
			and M.pad_kind({"vendor_id": "1118", "product_id": "736"}, "Xbox Controller") == "",
			"pad: DualSense 054C:0CE6 / 0DF2, DualShock 4 05C4 / 09CC, else by name")
	check(M.pad_logical(JOY_BUTTON_A) == "button1" and M.pad_logical(JOY_BUTTON_B) == "button2"
			and M.pad_logical(JOY_BUTTON_X) == "button3" and M.pad_logical(JOY_BUTTON_Y) == "button4"
			and M.pad_logical(JOY_BUTTON_TOUCHPAD) == "back" and M.pad_logical(JOY_BUTTON_START) == "start"
			and M.pad_logical(JOY_BUTTON_RIGHT_STICK) == "r3" and M.pad_logical(JOY_BUTTON_GUIDE) == "",
			"pad: Cross, Circle, Square, Triangle are button1..4, the touchpad's click back, Options start")
	check(M.pad_action("button1") == "attack" and M.pad_action("button3") == "slot1" and M.pad_action("button4") == "slot2"
			and M.pad_action("button2") == "slot3" and M.pad_action("l2") == "slot4" and M.pad_action("r2") == "slot0"
			and M.pad_action("r1") == "potion" and M.pad_action("l1") == "lock" and M.pad_action("right") == "portal"
			and M.pad_action("up") == "fast_equip" and M.pad_action("down") == "map" and M.pad_action("left") == "emotes"
			and M.pad_action("r3") == "beam", "pad: the default scheme (skills on Cross Square Triangle Circle L2 R2)")
	check(M.pad_stick_band(Vector2(0.2, 0.2), 0.3) == Vector2i.ZERO and M.pad_stick_band(Vector2(0.5, -0.2), 0.3) == Vector2i(1, 0)
			and M.pad_stick_band(Vector2(-0.1, -0.9), 0.3) == Vector2i(0, -1) and M.pad_stick_band(Vector2(-0.6, 0.4), 0.3) == Vector2i(-1, 0),
			"pad menus: a radial dead zone of 0.3, then four bands by the larger axis")
	var spots := [Vector2(100, 0), Vector2(50, 40), Vector2(0, 100), Vector2(-80, 0)]
	check(M.pad_nav_pick(Vector2.ZERO, Vector2(1, 0), spots) == 0 and M.pad_nav_pick(Vector2.ZERO, Vector2(0, 1), spots) == 2
			and M.pad_nav_pick(Vector2.ZERO, Vector2(-1, 0), spots) == 3 and M.pad_nav_pick(Vector2.ZERO, Vector2(0, -1), spots) == -1,
			"pad menus: the next control that way, its distance along plus twice across")
	check(M.pad_stick_zone(0.2, 0.25, 0.52) == 0 and M.pad_stick_zone(0.3, 0.25, 0.52) == 1 and M.pad_stick_zone(0.6, 0.25, 0.52) == 2
			and M.pad_stick_zone(0.6, 0.7, 0.52) == 0, "pad stick: rest below the dead zone (the rebound one too), turning to 0.52, then walking")
	check(is_equal_approx(M.gait_pace(18.0, 12.0), 1.5) and is_equal_approx(M.gait_pace(6.0, 12.0), 0.5) and M.gait_pace(9.0, 0.0) == 1.0
			and M.gait_pace(900.0, 1.0) == 4.0, "steps as fast as the actor goes, those of no speed of their own as they are")
	var talker: Node = load("res://viewer/talk.gd").new()
	talker.is_actor = func(actor: String) -> bool: return actor == "Actor\\Cain.acr"
	var far_one: Node3D = talker._stand_in("Actor\\Cain.acr")
	check(far_one != null and far_one.get_meta("actor") == "Actor\\Cain.acr" and talker._stand_in("Actor\\Cain.acr") == far_one
			and talker._stand_in("Actor\\None.acr") == null, "a speaker who is not here is known by its actor")
	talker.portrait_of = func(who: Node3D) -> Texture2D: return PlaceholderTexture2D.new() if who == far_one else null
	var picture: TextureRect = talker._picture()
	talker._show_portrait(picture, far_one)
	var seen_one := picture.visible and picture.texture != null
	talker._show_portrait(picture, null)
	check(seen_one and not picture.visible, "its portrait, and none for one who has none")
	picture.free()
	var variant := func(cl: int, ge: int) -> Dictionary: return {"kind": 5, "class": cl, "gender": ge, "times": []}
	var said := func(uid: int, speaker: int, kids: Array) -> Dictionary: return {"kind": 3, "uid": uid, "speaker": speaker, "children": kids}
	var tree := [said.call(1, 0, [variant.call(4, 1), variant.call(-1, -1)]), said.call(2, 0, [variant.call(5, -1)]), said.call(3, 0, [variant.call(-1, 0)]),
			{"kind": 6, "speaker": 6, "true": [said.call(4, 6, [variant.call(-1, -1)])], "false": []},
			{"kind": 6, "speaker": 7, "true": [said.call(5, 7, [variant.call(-1, -1)])], "false": []}]
	talker.hero_name = "Actor\\Monk_Female.acr"
	var hired_one := Node3D.new()
	hired_one.set_meta("actor", "Actor\\Hireling_Scoundrel.acr")
	talker.follower = func() -> Node3D: return hired_one
	var uids: Array = talker._lines(tree, ["", "", "", "", ""]).map(func(l: Dictionary) -> int: return l["uid"])
	check(uids == [1, 5], "of a conversation the hero's own class and gender's lines and the follower's who is here")
	check(talker._voice_names({"uid": 2, "speaker": 0}, []) == ["002monkf"] and talker._voice_names({"uid": 5, "speaker": 7}, [])[3] == "005hireling_scoundrel"
			and talker._voice_names({"uid": 4, "speaker": 1}, ["Actor\\Cain.acr"]) == ["004cainmonkf", "004cainmonk", "004cainf", "004cain"], "a line's voice by name")
	hired_one.free()
	talker.free()
	check(is_equal_approx(M.pad_move_speed(0.52, 0.52, 0.2, 0.9), 0.2) and is_equal_approx(M.pad_move_speed(0.71, 0.52, 0.2, 0.9), 0.6)
			and is_equal_approx(M.pad_move_speed(0.9, 0.52, 0.2, 0.9), 1.0) and is_equal_approx(M.pad_move_speed(1.0, 0.52, 0.2, 0.9), 1.0),
			"pad stick: 20 % of the speed at 0.52 rising linearly to the full speed at 0.9")
	check(is_equal_approx(M.pad_turn_step(PI / 4.0, 0.1, 225.0, 900.0, 90.0), deg_to_rad(22.5))
			and is_equal_approx(M.pad_turn_step(-PI, 0.1, 225.0, 900.0, 90.0), -deg_to_rad(90.0))
			and is_equal_approx(M.pad_turn_step(0.01, 0.1, 225.0, 900.0, 90.0), 0.01),
			"pad stick: the turn at 225 degrees a second, 900 beyond a 90-degree turn")
	var vib := PackedByteArray()
	vib.resize(0x10 + 160 + 24)
	vib.encode_u32(0, 0xDEADBEEF)
	vib.encode_u32(0x10 + 0x0c, 2)
	vib.encode_s32(0x10 + 0x10, 7)
	vib.encode_float(0x10 + 0x18, 20.0)
	vib.encode_float(0x10 + 0x1c, 40.0)
	vib.encode_float(0x10 + 0x20, 1.0)
	vib.encode_s32(0x10 + 0x50, 160)  # the intensity curve's two nodes at record 160
	vib.encode_s32(0x10 + 0x54, 24)
	vib.encode_float(0x10 + 160, 1.0)
	vib.encode_float(0x10 + 164, 1.0)
	vib.encode_float(0x10 + 168, 0.0)
	vib.encode_float(0x10 + 172, 0.2)
	vib.encode_float(0x10 + 176, 0.4)
	vib.encode_float(0x10 + 180, 1.0)
	var vr: Dictionary = M.vibration_read(vib)
	check(int(vr.get("flags", 0)) == 2 and int(vr.get("ticks", 0)) == 7 and float(vr.get("max_range", 0.0)) == 40.0
			and (vr.get("curve", []) as Array).size() == 2 and is_equal_approx(float(vr["curve"][1][1]), 0.3)
			and (vr.get("outro_curve", []) as Array).is_empty(), "vibration: a VibrationDefinition's fields and its curve's nodes")
	check(is_equal_approx(M.vibration_value([[0.0, 1.0], [1.0, 0.0]], 0.25), 0.75) and M.vibration_value([], 0.5) == 0.0
			and is_equal_approx(M.vibration_value([[0.5, 0.4]], 0.9), 0.4), "vibration: the curve linear between its nodes")
	check(M.vibration_falloff(10.0, 20.0, 40.0) == 1.0 and is_equal_approx(M.vibration_falloff(30.0, 20.0, 40.0), 0.5)
			and M.vibration_falloff(50.0, 20.0, 40.0) == 0.0, "vibration: full within the min range, none beyond the max")
	var HUD := load("res://viewer/hud.gd")
	var ps5: Dictionary = HUD.pad_glyph_set(M.pad_kind({"vendor_id": "1356", "product_id": "3302"}, ""))
	var ps4: Dictionary = HUD.pad_glyph_set(M.pad_kind({"vendor_id": "1356", "product_id": "2508"}, ""))
	check(String(ps5["share"]) == "Create" and String(ps4["share"]) == "Share" and String(ps5["back"]) == "Touchpad"
			and String(ps4["start"]) == "Options" and String(ps4["button2"]) == "Circle"
			and HUD.pad_glyph_name("button3_label", "ps4") == "Square" and HUD.pad_glyph_name("r2", "ps5") == "R2",
			"pad glyphs: the set by the pad's ids (Create on a DualSense, Share on a DualShock 4), touchpad for back")
	check(M.pad_slot_button(0) == "r2" and M.pad_slot_button(1) == "button3" and M.pad_slot_button(4) == "l2"
			and M.pad_slot_button(5) == "", "pad glyphs: the bar's slots on R2, Square .. L2")
	var JR := load("res://viewer/journal.gd")
	check(JR.plain("Press {icon:button2} or {icon:r1,1.2}", ps4) == "Press [Circle] or [R1]"
			and JR.plain("Press {icon:button2}") == "Press [RMB]", "pad glyphs: a tip's icons by the pad's names, the keys' without it")
	var ahead := Vector2(1, 0)
	check(M.evade_kind(ahead, Vector2(1, 0), 45.0) == M.EVADE_PLAIN and M.evade_kind(ahead, Vector2(-1, 0), 45.0) == M.EVADE_BACK
			and M.evade_kind(ahead, Vector2(0, 1), 45.0) == M.EVADE_LEFT and M.evade_kind(ahead, Vector2(0, -1), 45.0) == M.EVADE_RIGHT
			and M.evade_kind(ahead, Vector2.from_angle(deg_to_rad(120.0)), 45.0) == M.EVADE_LEFT
			and M.evade_kind(ahead, Vector2.from_angle(deg_to_rad(30.0)), 45.0) == M.EVADE_PLAIN,
			"evade: Back only beyond 135 degrees from the facing, Left / Right to the sides, else Evade")
	check(M.evade_facing(M.EVADE_BACK, Vector2(0, 1)).is_equal_approx(Vector2(0, -1))
			and M.evade_facing(M.EVADE_LEFT, Vector2(0, 1)).is_equal_approx(Vector2(1, 0))
			and M.evade_facing(M.EVADE_RIGHT, Vector2(0, -1)).is_equal_approx(Vector2(1, 0)),
			"evade: the hero faces so that the animation goes toward the point")


func _smooth_path_checks() -> void:
	var w := 12
	var flags := PackedInt32Array()
	var zs := PackedFloat32Array()
	for y in w:
		for x in w:
			flags.append(0 if x == 6 and y < 9 else 1)  # a wall from the bottom up to row 8
			zs.append(0.0)
	var map := WalkMap.new()
	map.build([[Transform3D.IDENTITY, {"width": w, "height": w, "square": 2.5, "flags": flags, "heights": zs}]])
	var open := map.find_path(map.centre_of(Vector2i(1, 10)), map.centre_of(Vector2i(10, 11)))
	var straight := true
	for p: Vector3 in open:
		var t := (p.x - open[0].x) / (open[open.size() - 1].x - open[0].x)
		straight = straight and absf(open[0].y + t * (open[open.size() - 1].y - open[0].y) - p.y) < 0.01
	check(open.size() == 11 and straight, "open floor: one straight line, a point a square (%d)" % open.size())
	var round := map.find_path(map.centre_of(Vector2i(2, 2)), map.centre_of(Vector2i(10, 2)))
	var through := false
	for i in range(1, round.size()):
		through = through or not map.line_clear(round[i - 1], round[i])
	check(round.size() > 2 and not through and round.size() < 40, "round the wall, no corner cut (%d points)" % round.size())
	var shut := PackedInt32Array()
	for y in w:
		for x in w:  # a wall in column 6 all along, a passage through it at row 6 filled by a thing at (6, 6)
			shut.append(0 if x == 6 and y not in [6, 11] or x > 6 and y == 9 and x < 11 or x == 10 and y < 9 else 1)
	var map4 := WalkMap.new()
	map4.build([[Transform3D.IDENTITY, {"width": w, "height": w, "square": 2.5, "flags": shut, "heights": zs}]])
	map4.set_blocked([Vector2i(6, 6)], true)
	var thing := map4.centre_of(Vector2i(6, 6))
	var beside := func(p: Vector3) -> bool: return Vector2(p.x - thing.x, p.y - thing.y).length() < 4.0
	var there := map4.find_path_to(map4.centre_of(Vector2i(1, 1)), thing, beside)
	check(map4.cell_of(there[there.size() - 1]) == Vector2i(5, 6), "a thing in a passage is got at from this side")
	var other := map4.find_path_to(map4.centre_of(Vector2i(11, 1)), thing, beside)
	check(map4.cell_of(other[other.size() - 1]) == Vector2i(5, 6), "... all the way round when the other side is shut off (%s)" % [other[other.size() - 1]])
	zs[11 * w + 5] = 5.0  # a step up on the top row
	var map2 := WalkMap.new()
	map2.build([[Transform3D.IDENTITY, {"width": w, "height": w, "square": 2.5, "flags": flags, "heights": zs}]])
	check(not map2.line_clear(map2.centre_of(Vector2i(1, 11)), map2.centre_of(Vector2i(10, 11))), "a step too high is no straight way")
	var flags3 := PackedInt32Array()
	for y in w:
		for x in w:  # a wall (no flag) in column 6, a pit missiles cross (ALLOW_PROJECTILE only) in column 3
			flags3.append(0 if x == 6 and y < 9 else (1 << 10 if x == 3 and y < 9 else 1 | 1 << 10))
	var map3 := WalkMap.new()
	map3.build([[Transform3D.IDENTITY, {"width": w, "height": w, "square": 2.5, "flags": flags3, "heights": zs}]])
	var to_wall: float = map3.missile_reach(map3.centre_of(Vector2i(1, 2)), map3.centre_of(Vector2i(10, 2)))
	var open_way: float = map3.missile_reach(map3.centre_of(Vector2i(7, 2)), map3.centre_of(Vector2i(10, 2)))
	var screen: Array[Vector2i] = [Vector2i(9, 2)]
	map3.set_screen(screen, true)
	var at_screen: float = map3.missile_reach(map3.centre_of(Vector2i(7, 2)), map3.centre_of(Vector2i(10, 2)))
	check(at_screen < open_way and map3.is_open(Vector2i(9, 2)) and is_equal_approx(open_way,
			map3.missile_reach(map3.centre_of(Vector2i(7, 2)), map3.centre_of(Vector2i(10, 2)), false)),
			"what stops missiles alone is walked and seen through: %f of %f" % [at_screen, open_way])
	map3.set_screen(screen, false)
	check(to_wall > 9.9 and to_wall < 11.3 and is_equal_approx(open_way, 7.5) and not map3.heights.has(Vector2i(3, 2)),
			"a missile crosses a pit and stops at a wall (%.2f, %.2f)" % [to_wall, open_way])
	var LootS := preload("res://viewer/loot.gd")
	check(LootS.stat_name({"attribute": 93, "param": 1}) == "resist_fire" and LootS.stat_name({"attribute": 93, "param": 3}) == "resist_cold"
			and LootS.stat_name({"attribute": 96, "param": -1}) == "resist_all" and LootS.stat_name({"attribute": 93, "param": 9}) == ""
			and LootS.stat_name({"attribute": 1204, "param": -1}) == "dexterity",
			"resistance affixes: attribute 93 by its damage type, 96 for all")
	var cloak := 1 << 11  # a Demon Hunter's only; a helm: every class
	var helm := (1 << 8) | (1 << 9) | (1 << 10) | (1 << 11) | (1 << 13) | (1 << 17) | (1 << 20)
	check(not LootS.class_allows([cloak, helm], "Monk") and LootS.class_allows([cloak, helm], "Demon Hunter")
			and LootS.class_allows([0, helm], "Monk") and LootS.class_allows([0, 0], "Monk") and LootS.class_allows([cloak], ""),
			"an item type's nearest class flags decide who may wear it")
	var Dun := preload("res://viewer/dungeon.gd")
	var fl := PackedInt32Array()
	fl.resize(16 * 16)
	for y in 16:
		for x in 16:
			fl[y * 16 + x] = 1 if (y >= 6 and y <= 9) or (y <= 2 and x >= 5 and x <= 10) else 0  # a N-S hall, a floor to W
	var nav := {"width": 16, "height": 16, "flags": fl}
	check(Dun.loose_sides(nav, Dun.N | Dun.S) == Dun.W and Dun.loose_sides(nav, Dun.N | Dun.S | Dun.W) == 0,
			"a tile's floor reaching a side with no exit is a loose side")
	var cust := {"custom": 1, "size": Vector2i(2, 2), "cells": [
			{"enabled": 1, "scene": "a", "handle": 1}, {"enabled": 1, "scene": "b", "handle": 2},
			{"enabled": 0, "scene": "", "handle": -1}, {"enabled": 1, "scene": "d", "handle": 4}]}
	var laid: Array = Dun.new()._entries(cust, Vector2i(1, 0), 720.0, 720.0, 0, -1)
	check(laid.size() == 3 and laid[1]["position"] == Vector3(720 + 360, 0, 0) and laid[2]["position"] == Vector3(720 + 360, 360, 0)
			and laid[2]["scene"] == "d" and Dun._fits_one({"custom": 2, "size": Vector2i(1, 1)})
			and not Dun._fits_one({"custom": 2, "size": Vector2i(2, 1)}),
			"a custom tile lays out its enabled cells (i % width, i / width); a larger custom room is not picked")
	var stitched := Dun.new()
	stitched.gen = {"tags": {0xd0029: 240, 0xd0030: 240}}
	var fort: Array = stitched._entries({"custom": 1, "size": Vector2i(1, 3), "cells": [{"enabled": 1, "scene": "a"},
			{"enabled": 1, "scene": "b"}, {"enabled": 1, "scene": "c"}]}, Vector2i.ZERO, 600.0, 600.0, 0, -1)
	var nook: Array = stitched._entries(cust.merged({"anchor": Vector2i(1, 1)}), Vector2i(1, 0), 240.0, 240.0, 0, -1)
	check(fort.size() == 3 and fort[2]["position"] == Vector3(0, 480, 0)
			and nook.size() == 1 and nook[0]["scene"] == "d" and nook[0]["position"] == Vector3(240, 0, 0),
			"a custom tile's cells are as large as the stitch size; in a cell no larger only its anchor's is laid")
	var lone := {"tags": {0xd0002: 120, 0xd0003: 120}, "commands": [{"name": "Group", "kind": 9, "parent": -1, "tags": {0xd0019: 77}},
			{"name": "Tile", "kind": 13, "parent": 0, "tags": {0xf8005: 700}}], "tiles": [
			{"exits": 0xffffff, "tile_set": 700, "handle": -1, "weight": 100, "custom": 2, "size": Vector2i(2, 2), "tags": {}, "cells": [
				{"enabled": 1, "scene": "a", "handle": 1, "exits": 4, "tile_set": 100}, {"enabled": 1, "scene": "", "handle": -1, "exits": 15, "tile_set": 600},
				{"enabled": 0, "scene": "", "handle": -1, "exits": 0, "tile_set": 100}, {"enabled": 1, "scene": "", "handle": -1, "exits": 12, "tile_set": 101}]},
			{"exits": 12, "tile_set": 101, "handle": 5, "scene": "e", "weight": 100, "custom": 0, "tags": {}}]}
	var alone: Dictionary = Dun.generate(lone, 3)
	var at_of := {}
	for e: Dictionary in alone["placed"]:
		at_of[int(e["handle"])] = [e["position"], e.get("weather", 0)]
	check(alone["failed"].is_empty() and at_of == {1: [Vector3.ZERO, 77], 5: [Vector3(120, 120, 0), 77]},
			"a layout of one custom tile alone is laid: its own scenes, those of its cells' sets, nothing for a set without tiles")
	var no_anchor: Dictionary = cust.merged({"anchor": Vector2i(1, 1)}).duplicate(true)
	no_anchor["cells"][3]["enabled"] = 0
	check(not stitched._entries(no_anchor, Vector2i(1, 0), 240.0, 240.0, 0, -1).is_empty(), "an anchor cell that is off leaves no hole")
	var MainLib: GDScript = load("res://viewer/main.gd")
	check(MainLib._adventure_only({"actor": "Actor\\Tyrael_Heaven.acr", "label": 7, "quest_range": "QuestRange\\x1_OpenWorld.qsr"})
			and not MainLib._adventure_only({"actor": "Actor\\Tyrael_Act3.acr", "label": 7, "quest_range": "QuestRange\\TyraelHub.qsr"})
			and not MainLib._adventure_only({"actor": "Actor\\Guard.acr", "label": 7}),
			"the story leaves out what the Adventure Mode's quest holds, not all that share its label")
	var ScriptingLib: GDScript = load("res://viewer/scripting.gd")
	var in_it := []
	var of_inn := {"filters": [{"kind": 8, "value": 1}, {"kind": 26, "value": 182875}]}
	check(ScriptingLib.names_world(of_inn, 182875) and not ScriptingLib.names_world(of_inn, 5)
			and ScriptingLib.names_world({"filters": [{"kind": 8, "value": 1}]}, 5), "a coming into the world a message names, or any")
	var seen := [ScriptingLib.changed_in(in_it, [5.0, 6.0], false), ScriptingLib.changed_in(in_it, [5.0, 6.0], false),
			ScriptingLib.changed_in(in_it, [5.0, 6.0], false), ScriptingLib.changed_in(in_it, [6.0], true)]
	check(seen == [5.0, 6.0, null, 5.0] and in_it == [6.0], "each one entering a trigger is told of once, and leaving it")
	var GatesLib: GDScript = load("res://viewer/gates.gd")
	var lift := {0x39000: 3600, 0x39001: 1800}
	check(is_equal_approx(GatesLib.stepped(0.25, GatesLib.speed_of(lift, 0x39000), 30.0), 0.75)
			and is_equal_approx(GatesLib.stepped(0.25, -GatesLib.speed_of(lift, 0x39001), 30.0), 0.0)
			and GatesLib.stepped(0.0, GatesLib.speed_of({}, 0x39000), 0.01) == 1.0,
			"a gate goes evenly in its Opening and Closing Time, at once without one")
	var tree := [{"parent": -1}, {"parent": 0}, {"parent": 0}, {"parent": 1}, {"parent": 3}]
	check(Dun.tree_order(tree) == [0, 1, 3, 4, 2],
			"generator commands run depth first: the entrance's children before its sibling")
	var room := {"custom": 1, "size": Vector2i(2, 3), "cells": [
			{"enabled": 1, "exits": 2, "scene": "a_Filler.scn"}, {"enabled": 1, "exits": 0, "scene": "b.scn"},
			{"enabled": 1, "exits": 1, "scene": "c_N.scn"}, {"enabled": 1, "exits": 0, "scene": "d.scn"},
			{"enabled": 1, "exits": 0, "scene": "e.scn"}, {"enabled": 1, "exits": 0, "scene": "f.scn"}]}
	check(Dun._outer_exits(room) == 1, "a custom-1 tile opens where an edge cell (not a filler) opens outward")
	var pick := Dun.new()
	pick.gen = {"commands": [{"kind": 10, "parent": -1, "tags": {}},
			{"kind": 1, "parent": 0, "tags": {}}, {"kind": 1, "parent": 0, "tags": {}}]}
	pick.rng.seed = 3
	pick._run()
	check(pick.made.has(1) != pick.made.has(2), "a select keeps one of its children")
	var Boss := preload("res://viewer/boss_encounters.gd")
	check(Boss.key_of("Actor\\Boss_Portal_Butcher.acr") == Boss.key_of("BossEncounter\\Butcher.bos")
			and Boss.key_of("Boss_Portal_Butcher") == "butcher", "a boss portal's name gives its encounter's")
	check(Boss.key_of("x1_Fortress_Malthael_Boss_Portal") == Boss.key_of("x1_fortress_MalthaelFight")
			and Boss.key_of("x1_Urzael_Bossportal") == Boss.key_of("x1_Urzael"), "Malthael's and Urzael's portals")
	var bos := PackedByteArray()
	bos.resize(120)
	bos.fill(0xff)
	bos.encode_s32(72, 191)
	bos.encode_s32(48, 1)
	bos.encode_s32(52, 0)
	bos.encode_float(76, 3.0)
	var read := Boss.parse(null, "BossEncounter\\Butcher.bos", bos)
	check(read["name"] == "Butcher" and read["entrance"] == 191 and (read["worlds"] as Array).is_empty()
			and Boss.parse(null, "x.bos", PackedByteArray([1, 2])).is_empty(),
			"a .bos: the entrance at 72, unset references (-1) left out, a short file not read")
	check(read["reset_on_fail"] and not read["portal_before_range"] and read["cleanup"] and is_equal_approx(read["fade"], 3.0)
			and read["reset"] == "" and read["complete"] == "" and read["start"] == "",
			"a .bos: its flags from 48, the fade-in at 76, the Reset, Complete and Start scripts (none here)")
	var Brains := preload("res://viewer/brains.gd")
	check(Brains.kind_of("Power\\SkeletonKing_Laugh.pow") == "idle" and Brains.kind_of("Power\\TriuneSummoner_Shield.pow") == "idle"
			and Brains.kind_of("Power\\Maghda_Projectile.pow") == "ranged" and Brains.kind_of("Power\\SkeletonKing_Cleave.pow") == "attack"
			and Brains.kind_of("Power\\Maghda_Summon_Beserker.pow") == "summon" and Brains.kind_of("Power\\AI_Strafe.pow") == "idle",
			"a monster power's kind: a laugh or shield no blow, a projectile a shot, a cleave a blow, a summoning")
	_brain_condition_checks()
	_level_area_checks()


## The special state (34 / 36) and the walk in range (28 / 29) of a brain's conditions.
func _brain_condition_checks() -> void:
	var brain: RefCounted = load("res://viewer/brains.gd").new(NoGame.new())
	var piece := Node3D.new()
	var t := {"there": true, "distance": 12.0, "piece": piece}
	var seen := {"target": func(_kind: int) -> Dictionary: return t}
	var holds := func(kind: int, from := 0.0, to := 0.0) -> bool:
		return brain._holds({"power": "", "conditions": [{"kind": kind, "target": 0, "power": "", "params": PackedFloat32Array([from, to, 0, 0])}]}, seen, {}, 0.0)
	check(holds.call(36) and not holds.call(34), "in no special state")
	piece.set_meta("spell", {"shield": 1.0})
	check(holds.call(34) and not holds.call(36), "a shield is its special state")
	check(holds.call(28, 0.0, 20.0) and not holds.call(29, 0.0, 20.0) and not holds.call(28, 0.0, 10.0), "a walk in range")
	t = {"there": false}
	seen["target"] = func(_kind: int) -> Dictionary: return t
	check(holds.call(36) and holds.call(29, 0.0, 20.0) and not holds.call(34) and not holds.call(28, 0.0, 20.0), "of one not there")
	piece.free()


## A synthetic level area (.lvl): its gizmo spawns and its populations at the stage 42 places, then the
## population's group picks; a timed event's ticks; a spawn condition's act range and flags.
func _level_area_checks() -> void:
	var LA := preload("res://viewer/level_areas.gd")
	var bounty := {"steps": [{"sets": [{"objectives": [{"targets": ["LevelArea\\Bones_Level01.lvl", ""]},
			{"targets": ["Worlds\\Bones_Level02.wrl", ""]}, {"targets": ["Actor\\Sewers.acr"]}]}]}]}
	check(LA.goals_of({"bounty_world": "Worlds\\Zone.wrl", "bounty_actor_area": "LevelArea\\Sewers.lvl"}) == ["zone", "sewers"], "a bounty's own data name where it leads")
	var camp := {"bounty_adventure": 7, "bounty_adventure_world": "Worlds\\Bog.wrl", "bounty_adventure_area": "LevelArea\\Fen.lvl", "bounty_encounter": 9}
	check(LA.goals_of(camp, "Worlds\\Bog.wrl") == [LA.goal_key(LA.GROUP_ADVENTURE, 7, "fen"), LA.goal_key(LA.GROUP_ENCOUNTER, 9)]
			and LA.goals_of(camp, "Worlds\\Zone.wrl") == [LA.goal_key(LA.GROUP_ENCOUNTER, 9)], "a bounty's required adventure is asked for in its own world")
	check(LA.goals_of(bounty) == ["bones_level01", "bones_level02"], "a bounty leads to the worlds and areas its steps name (%s)" % [LA.goals_of(bounty)])
	var doors := [{"group": LA.GROUP_ADVENTURE, "handle": 1}, {"group": LA.GROUP_ADVENTURE, "handle": 2}, {"group": LA.GROUP_ACTOR, "handle": 2},
			{"group": LA.GROUP_ADVENTURE, "handle": 3, "weight": 0.0}]
	var lot := RandomNumberGenerator.new()
	doors[1]["weight"] = 1.0
	var to := func(_group: int, h: int) -> Array: return ["sewers"] if h == 1 else ["bones_level01"]
	check(LA.to_goals(lot, doors, LA.goals_of(bounty), to) == [doors[1]] and LA.to_goals(lot, doors, [], to).is_empty(),
			"... and the way into one is picked first of the side dungeons a place may have")
	var guards := [{"group": LA.GROUP_ENCOUNTER, "handle": 1, "weight": 1.0}, {"group": LA.GROUP_ENCOUNTER, "handle": 2, "weight": 1.0}]
	check(LA.to_goals(lot, guards, LA.goals_of(bounty), to) == [guards[1]], "... as is the encounter whose monster opens it")
	var b := PackedByteArray()
	b.resize(1276)
	b.encode_u32(0, 0xDEADBEEF)
	var top := 16
	b.encode_s32(top + 0x10, 42)                  # the parent level area
	b.encode_s32(top + 0x20, 40)                  # the server data: offset, size
	b.encode_s32(top + 0x24, LA.SERVER_SIZE)
	var sv := 16 + 40
	b.encode_s32(sv + 8 + 16 * 3 + 8, 904)        # gizmo location 3: one entry
	b.encode_s32(sv + 8 + 16 * 3 + 12, LA.ENTRY_SIZE)
	var e := 16 + 904
	b.encode_s32(e, 1)
	b.encode_s32(e + 4, 2)
	b.encode_s32(e + 8, -1)
	b.encode_float(e + 0x10, 0.5)
	b.encode_s32(e + 0x20, 944)                   # its choice
	b.encode_s32(e + 0x24, LA.CHOICE_SIZE)
	b.encode_s32(16 + 944, LA.GROUP_ACTOR)
	b.encode_s32(16 + 944 + 4, 77)
	b.encode_float(16 + 944 + 0x0C, 2.0)
	b.encode_s32(sv + 0x358, 964)                 # one population
	b.encode_s32(sv + 0x35C, LA.POPULATION_SIZE)
	var p := 16 + 964
	for k in 8:
		b[p + k] = "Level 01".unicode_at(k)
	b.encode_s32(p + 0x40, 100)
	for t in 4:
		b.encode_s32(p + 0x4C + 4 * t, [-1, 1, 0, 1][t])
		b.encode_s32(p + 0x5C + 4 * t, [-1, 1, 0, 1][t])
	b.encode_s32(p + 0x78, 1116)                  # two groups
	b.encode_s32(p + 0x7C, 2 * LA.GROUP_SIZE)
	var g0 := 16 + 1116
	b.encode_s32(g0, LA.DISTRIBUTION_EXACT)
	b.encode_float(g0 + 8, 1.0)
	b.encode_s32(g0 + 0x0C, 2)
	b.encode_s32(g0 + 0x28, 10)
	b.encode_s32(g0 + 0x20, 1228)                 # its monster
	b.encode_s32(g0 + 0x24, LA.ITEM_SIZE)
	b.encode_s32(g0 + LA.GROUP_SIZE + 0x2C, 1)    # the second: type 1 (champions)
	var it := 16 + 1228
	b.encode_s32(it, LA.GROUP_ACTOR)
	b.encode_s32(it + 4, 5)
	b.encode_s32(it + 8, LA.RARITY_CHAMPION)
	b.encode_s32(it + 0x0C, 3)
	b.encode_s32(it + 0x10, 4)
	var v := LA.parse(b)
	check(int(v["parent"]) == 42 and (v["gizmos"] as Dictionary).keys() == [3], "a .lvl: its parent and one gizmo location")
	var entry: Dictionary = v["gizmos"][3][0]
	check(int(entry["min"]) == 1 and int(entry["max"]) == 2 and is_equal_approx(float(entry["no_spawn"]), 0.5)
			and int(entry["choices"][0]["handle"]) == 77 and is_equal_approx(float(entry["choices"][0]["weight"]), 2.0),
			"a gizmo entry: its counts, no-spawn chance and weighted choice")
	var pop: Dictionary = v["populations"][0]
	var group: Dictionary = pop["groups"][0]
	check(pop["name"] == "Level 01" and int(pop["weight"]) == 100 and (pop["groups"] as Array).size() == 2
			and int(group["exact"]) == 2 and int(group["team"]) == 10 and int(group["items"][0]["rarity"]) == LA.RARITY_CHAMPION
			and int(group["items"][0]["max"]) == 4, "a population: its groups and their monsters")
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	check(LA.pick_groups(rng, pop).size() == 2, "pick counts: all of type 0 (-1), one of type 1")
	var uniques := {"picks": [-1, 0, 0, 0], "most": [-1, 0, 0, 1], "groups": range(20).map(func(n: int) -> Dictionary: return {"type": 3, "n": n})}
	var held := true
	for i in 30:
		var got := LA.pick_groups(rng, uniques, func(gr: Dictionary) -> bool: return int(gr["n"]) == 13)
		held = held and got.size() == 1 and int(got[0]["n"]) == 13
	check(held and (uniques["groups"] as Array).size() == 20, "an open bounty's unique is always among the one a level area picks")
	check(LA.parse(PackedByteArray([1, 2, 3])).is_empty() and LA.weighted(rng, []).is_empty(), "a short file is not read")
	var tme := PackedByteArray()
	tme.resize(32)
	tme.encode_s32(16 + 0x0C, 10800)
	check(is_equal_approx(LA.timed_seconds(tme), 180.0), "a timed event: 10800 ticks are 180 s")
	var CN := preload("res://viewer/conditions.gd")
	var none := func() -> PackedByteArray:  # a condition that sets no test (its unset bounds are -1)
		var c := PackedByteArray()
		c.resize(16 + CN.SIZE)
		for at: int in [0x44, 0x4C, 0x54, 0x88, 0xD4, 0xD8, 0xDC, 0xE0, 0xE8, 0xEC, 0x108]:
			c.encode_s32(16 + at, -1)
		return c
	var set_at := func(values: Dictionary) -> Dictionary:
		var c: PackedByteArray = none.call()
		for at: int in values:
			if values[at] is String:
				for k in (values[at] as String).length():
					c[16 + at + k] = (values[at] as String).unicode_at(k)
			else:
				c.encode_s32(16 + at, values[at])
		return CN.read(c, func(group: int, handle: int) -> String: return "n%d_%d" % [group, handle])
	check(CN.holds(set_at.call({}), {}) and not CN.holds(CN.read(PackedByteArray([1]), Callable()), {}), "a condition with no test holds, an unread one not")
	var c: Dictionary = set_at.call({0xE8: 0, 0xEC: 400, 0x1A8: "Flag"})
	var flagged := func(n: String) -> bool: return n == "Flag"
	check(CN.holds(c, {"act": 400, "flag": flagged}) and not CN.holds(c, {"act": 3000, "flag": flagged}) and not CN.holds(c, {"act": 0}),
			"a condition's act range and game flag, both")
	c = set_at.call({0xCC: 7, 0xD0: 73, 0x18: 1})
	check(CN.holds(c, {"lootee_level": 7, "class": 1}) and not CN.holds(c, {"lootee_level": 6, "class": 1}) and not CN.holds(c, {"lootee_level": 9, "class": 0}),
			"... the lootee's level and the hero's class")
	c = set_at.call({0xD4: 4, 0xD8: 100})
	check(CN.holds(c, {"difficulty": 4}) and not CN.holds(c, {"difficulty": 3}) and not CN.holds(c, {}), "... a least difficulty")
	c = set_at.call({0x14C: 1, 0x150: 1})
	check(CN.holds(c, {"lootee_rank": "rare"}) and not CN.holds(c, {"lootee_rank": ""}) and not CN.holds(c, {}), "... the ranks it is for")
	c = set_at.call({0xDC: 10, 0xE0: 1000})
	check(CN.holds(c, {"tier": 10}) and not CN.holds(c, {"tier": 9}) and not CN.holds(c, {}), "... a greater rift's tier")
	c = set_at.call({0x328: "Told"})
	check(CN.holds(c, {"player_flag": func(n: String) -> bool: return n == "Told"}) and not CN.holds(c, {"flag": func(_n: String) -> bool: return true}),
			"... a player's flag is not the game's")
	c = set_at.call({0x58: 77, 0x5C: -2, 0x60: -1, 0x64: -1, 0x40: 5, 0x44: 0})
	var asked: Array = []
	check(CN.holds(c, {"quest": func(q: Dictionary) -> bool: asked.append(q); return true, "lore": func(n: String) -> bool: return n != "n59_5"})
			and asked == [{"quest": "Quest\\n31_77.qst", "step": -2, "completed": -1, "assigned": -1}], "... a quest's standing and a lore page not read")
	check(not CN.holds(set_at.call({0x15C: 1}), {}) and not CN.holds(set_at.call({0x34: 1}), {"story": true}), "... no online test holds, nor Adventure Mode in the story")
	var GL := preload("res://viewer/globals.gd")
	var glo := PackedByteArray()
	glo.resize(16 + 1016 + GL.SERVER_SIZE)
	glo.encode_u32(0, 0xDEADBEEF)
	glo.encode_float(16 + 56, 0.06)
	glo.encode_float(16 + 496, 0.6)
	glo.encode_s32(16 + GL.SERVER_PAIR, 1016)
	glo.encode_s32(16 + GL.SERVER_PAIR + 4, GL.SERVER_SIZE)
	var sd := 16 + 1016
	glo.encode_float(sd + 608, 0.01)
	glo.encode_float(sd + 32 + 32, 2.0)
	glo.encode_float(sd + 512 + 4 * 4, 1.15)
	var gv := GL.read(glo)
	check(is_equal_approx(float(gv["sell_price_percent"]), 0.06) and is_equal_approx(float(gv["health_potion_heal_percent"]), 0.6)
			and is_equal_approx(float(gv["base_globe_drop_chance"]), 0.01)
			and is_equal_approx(float(gv["difficulty_params"][0]["elite_hp"]), 2.0)
			and is_equal_approx(float(GL.by_difficulty(gv["legendary_multipliers"], 4, 1.0)), 1.15)
			and is_equal_approx(float(GL.by_difficulty(gv["legendary_multipliers"], 40, 1.0)), 0.0),
			"globals: the definition's and the server data's fields, by difficulty (the last for a higher one)")
	var rows: Array = [{"elite_hp": 1.0}, {"elite_hp": 1.1}, {"elite_hp": 1.2}, {"elite_hp": 3.0}, {"elite_hp": 4.0}, {"elite_hp": 5.0}]
	check(is_equal_approx(float(GL.difficulty_params(rows, 2).get("elite_hp", 0.0)), 1.2)
			and is_equal_approx(float(GL.difficulty_params(rows, 4).get("elite_hp", 0.0)), 3.0)
			and is_equal_approx(float(GL.difficulty_params(rows, 19).get("elite_hp", 0.0)), 3.0)
			and is_equal_approx(float(GL.difficulty_params(rows, 0, true).get("elite_hp", 0.0)), 3.0)
			and GL.difficulty_params([], 4).is_empty(),
			"globals: the tuning row is the handicap's up to Master, row 3 above it and in a greater rift")
	check(GL.read(PackedByteArray([1, 2])).is_empty(), "globals: a short file is not read")
	var QS := load("res://viewer/quests.gd")
	var qs = QS.new()
	var obj := func(kind: int, uid: int, target: String, need := 1) -> Dictionary:
		return {"kind": kind, "uid": uid, "targets": [target, ""], "param_1": 0, "param_2": need, "text_1": "", "text_2": "", "hidden": false}
	qs.infos["Quest\\B.qst"] = {"type": 5, "unassigned": [{"next_step": 4, "objectives": [obj.call(4, 1, "Area")]}],
			"steps": [{"uid": 4, "name": "Bounty", "sets": [{"next_step": 3, "objectives": [obj.call(17, 2, "Area", 100), obj.call(2, 3, "Boss")]}]}]}
	qs.infos["Quest\\C.qst"] = {"type": 5, "unassigned": [{"next_step": 4, "objectives": [obj.call(4, 1, "Den")]}],
			"steps": [{"uid": 4, "name": "Bounty", "sets": [{"next_step": 3, "objectives": [obj.call(4, 2, "Den2"), obj.call(18, 3, "W")]}]}]}
	var qside = QS.new()
	qside.infos["Quest\\S.qst"] = {"type": 2, "unassigned": [{"next_step": 4, "objectives": [obj.call(4, 1, "Hall")]}],
			"steps": [{"uid": 4, "name": "Fight", "sets": [{"next_step": 3, "objectives": [obj.call(2, 2, "Boss")]}]}]}
	qside.side = ["Quest\\S.qst"]
	qside.world = "Worlds\\Cathedral.wrl"
	qside.happened("area", "Hall")
	var shown_there := String(qside.current_side())
	qside.world = "Worlds\\Town.wrl"
	check(shown_there == "Quest\\S.qst" and String(qside.current_side()) == "",
			"a side quest under way shows in the world it began in, not elsewhere (%s)" % shown_there)
	var husband = QS.new()  # killed before the step that waits for it: passed in a while, not with another alive
	husband.infos["Quest\\H.qst"] = {"type": 2, "unassigned": [{"next_step": 1, "objectives": [obj.call(4, 1, "Crypt")]}],
			"steps": [{"uid": 1, "name": "Bowls", "sets": [{"next_step": 2, "objectives": [obj.call(3, 2, "Bowl")]}]},
			{"uid": 2, "name": "Kill", "sets": [{"next_step": 3, "objectives": [obj.call(2, 3, "Ghost")]}]},
			{"uid": 3, "name": "Again", "sets": [{"next_step": 9, "objectives": [obj.call(2, 4, "Ghost")]}]}]}
	husband.side = ["Quest\\H.qst"]
	husband.world = "Worlds\\Crypt.wrl"
	husband.happened("area", "Crypt")
	husband.happened("monster", "Ghost")
	husband.happened("actor", "Bowl")
	var steps_seen := [husband.state["Quest\\H.qst"]]
	var later: int = Time.get_ticks_msec() + QS.SLAIN_WAIT + 100
	husband.pass_slain(Time.get_ticks_msec(), func(_a: String) -> bool: return false)
	husband.pass_slain(later, func(_a: String) -> bool: return true)
	husband.world = "Worlds\\Town.wrl"
	husband.pass_slain(later, func(_a: String) -> bool: return false)
	husband.world = "Worlds\\Crypt.wrl"
	steps_seen.append(husband.state["Quest\\H.qst"])
	husband.pass_slain(later, func(_a: String) -> bool: return false)
	steps_seen.append(husband.state["Quest\\H.qst"])
	husband.pass_slain(later + 60000, func(_a: String) -> bool: return false)
	steps_seen.append(husband.state["Quest\\H.qst"])
	check(steps_seen == [2, 2, 3, 3], "a monster slain before its step passes that step, once (%s)" % [steps_seen])
	husband.infos["Quest\\H.qst"]["type"] = QS.BOUNTY_TYPE  # a bounty taken in town: its queen dies in the cove
	husband.state["Quest\\H.qst"] = 1
	husband.side_world["Quest\\H.qst"] = "Worlds\\Town.wrl"
	husband.happened("monster", "Ghost")
	husband.happened("actor", "Bowl")
	husband.pass_slain(later, func(_a: String) -> bool: return false)
	check(husband.state["Quest\\H.qst"] == 3, "... a bounty's too")
	var pack: Dictionary = obj.call(11, 2, "")
	pack["text_1"] = "Pack"
	var again: Dictionary = pack.duplicate(true)
	again["uid"] = 3
	var ambush = QS.new()  # two steps that wait for one group: its one death passes both, the second in a while
	ambush.infos["Quest\\G.qst"] = {"type": 2, "unassigned": [{"next_step": 1, "objectives": [obj.call(4, 1, "Bridge")]}],
			"steps": [{"uid": 1, "name": "Ambush", "sets": [{"next_step": 2, "objectives": [pack]}]},
			{"uid": 2, "name": "Brutes", "sets": [{"next_step": 9, "objectives": [again]}]},
			{"uid": 9, "name": "Talk", "sets": [{"next_step": 10, "objectives": [obj.call(3, 4, "Angel")]}]}]}
	ambush.side = ["Quest\\G.qst"]
	ambush.happened("area", "Bridge")
	ambush.happened("group", "Pack")
	var went := [ambush.state["Quest\\G.qst"]]
	ambush.pass_dead_groups(Time.get_ticks_msec(), func(_a: String) -> bool: return true)
	ambush.pass_dead_groups(later, func(_a: String) -> bool: return false)
	went.append(ambush.state["Quest\\G.qst"])
	ambush.pass_dead_groups(later, func(_a: String) -> bool: return true)
	went.append(ambush.state["Quest\\G.qst"])
	check(went == [2, 2, 9], "a group killed before its step passes that step (%s)" % [went])
	var lone = QS.new()
	lone.infos["Quest\\G.qst"] = {"type": 2, "unassigned": [{"next_step": 2, "objectives": [obj.call(4, 1, "Bridge")]}],
			"steps": [{"uid": 2, "name": "Brutes", "sets": [{"next_step": 9, "objectives": [again]}]}]}
	lone.side = ["Quest\\G.qst"]
	lone.happened("area", "Bridge")
	lone.pass_dead_groups(later, func(_a: String) -> bool: return true)
	check(lone.state["Quest\\G.qst"] == 2, "... not one no other step waits for: a wave may be to come")
	var EG := load("res://viewer/effect_groups.gd")
	check(EG.class_order("Actor\\X1_Crusader_Female.acr") == 5 and EG.class_order("Actor\\p6_Necro_Male.acr") == 6
			and EG.class_order("Actor\\Zombie_A.acr") == -1, "an effect group's class order")
	_meter_checks(QS, obj)
	_keys_passed_checks()
	_leftover_call_checks()
	for laid_now: Array in [[], ["Quest\\T_Adventure.qst"], ["Quest\\T.qst"]]:
		var qt = QS.new()
		for twin: String in ["Quest\\T.qst", "Quest\\T_Adventure.qst"]:
			qt.infos[twin] = qside.infos["Quest\\S.qst"]
			qt.side.append(twin)
		for there: String in laid_now:
			qt.laid[there.to_lower()] = true
		qt.area = "Hall"
		qt.happened("area", "Hall")
		qt.happened("area", "Hall")
		check(qt.state.keys() == (qt.side if laid_now.is_empty() else laid_now),
				"of two side quests with one start, the one laid in this world (%s)" % [qt.state])
	var qw = QS.new()
	qw.g = ActGame.new()
	qw.story = ["A", "B", "C"]
	qw.act_of = {"A": 0, "B": 0, "C": 1}
	for q: String in ["A", "B", "C"]:
		qw.infos[q] = {"type": 0, "unassigned": [{"next_step": 4, "objectives": [obj.call(4, 1, "Area")]}], "steps": [
				{"uid": 4, "name": "One", "flags": 0, "sets": [{"next_step": 5, "objectives": [obj.call(4, 2, "Area")]}]},
				{"uid": 5, "name": "Two", "flags": 1, "sets": [{"next_step": 3, "objectives": [obj.call(4, 3, "Area")]}]}]}
	qw.ranges = {"R": []}
	var waits := func(list: Array) -> Dictionary: return qw.start_while_waiting(list, [])
	check(waits.call([{"quest": "A", "step": -3}, {"quest": "B", "step": -1}]) == {"world": "Town", "entrance": 7}
			and waits.call([{"quest": 12, "step": 4}, {"quest": "B", "step": 4}]) == {"world": "Town", "entrance": 7}
			and waits.call([{"quest": "B", "step": 5}]) == {} and waits.call([{"quest": "B", "step": -3}]) == {}
			and waits.call([{"quest": "A", "step": -1}]) == {} and waits.call([{"quest": "C", "step": -1}]) == {}
			and waits.call([]) == {} and qw.state.is_empty(),
			"a game begins in the act's town while its next quest waits, or falls back to waiting; not at an act's first")
	qw.g.over = ""  # an override that holds always
	check(waits.call([{"quest": "B", "step": -1}]) == {"world": "Hub", "entrance": 9}, "... at the start override that holds")
	_bounty_checks(QS, obj)
	var ow: RefCounted = QS.new()
	ow.story = ["A", "B", "C"]
	ow.act_of = {"A": 0, "B": 0, "C": 1}
	ow._orders = {"A": [1, 2], "B": [1, 2], "C": [1, 2], "Bounty": [1, 2]}
	var part := func(from: String, at: int, to: String, end: int) -> Array:
		return [{"start_quest": from, "start_step": at, "end_quest": to, "end_step": end}]
	ow.ranges = {"open": part.call("B", 2, "", -1), "act": part.call("A", 2, "B", -3), "quest": part.call("A", 1, "A", -3),
			"begin": part.call("", -1, "A", 2), "none": part.call("A", 1, "B", -2)}
	var holds := func() -> Array: return ow.ranges.keys().filter(func(r: String) -> bool: return ow.range_active(r))
	check(holds.call() == ["begin"], "the campaign's beginning: only the range from the start holds")
	ow.open_world = true
	check(holds.call() == ["open", "act"] and ow.range_past("begin") and ow.range_past("quest") and not ow.range_past("act"),
			"Adventure Mode: a campaign range holds with no end or to its act's last quest done, else it is over")
	var any := {"step": -2, "completed": -1, "assigned": -1}
	ow.side = ["Bounty"]
	check(ow.condition_met("Bounty", any) and not ow.condition_met("Other", any)
			and ow.condition_met("Other", {"step": -2, "completed": -1, "assigned": 0})
			and not ow.condition_met("Bounty", {"step": 2, "completed": -1, "assigned": -1}),
			"a condition's quest: a bounty of the game meets it, one the game does not have only as not assigned")
	qs.use_bounties(["Quest\\B.qst", "Quest\\C.qst"])
	qs.happened("area", "Area")
	qs.happened("monster_in_area", "Area")
	var mid := int(qs.state.get("Quest\\B.qst", -9))
	qs.happened("monster", "Boss")
	qs.happened("area", "Den")
	qs.happened("world_cleared", "W")
	var dfn := PackedByteArray()
	dfn.resize(16 + 0x24 + 72 + 16 + 80)
	dfn.encode_s32(16 + 0x18, 0x24)  # one level table right after the record
	dfn.encode_s32(16 + 0x1C, 72)
	var lt := 16 + 0x24
	dfn.encode_s32(lt, 77)
	dfn.encode_float(lt + 4, 50.0)
	dfn.encode_s32(lt + 0x10, 0x24 + 72)
	dfn.encode_s32(lt + 0x14, 16)
	dfn.encode_s32(lt + 0x20, 0x24 + 72 + 16)
	dfn.encode_s32(lt + 0x24, 80)
	dfn.encode_float(lt + 0x28, 3.0)
	dfn.encode_s32(lt + 0x34, 99)
	dfn.encode_s32(lt + 72, 78)
	dfn.encode_float(lt + 72 + 4, 100.0)
	var pop_at := lt + 72 + 16
	dfn.encode_s32(pop_at, 55)
	dfn.encode_u8(pop_at + 4, 0x46)  # "F"
	dfn.encode_float(pop_at + 0x44, 75.0)
	var RF := load("res://viewer/rifts.gd")
	var rt: Array = RF.read(dfn)
	check(rt.size() == 1 and int(rt[0]["world"]) == 77 and float(rt[0]["density"]) == 3.0 and int(rt[0]["boss_encounter"]) == 99
			and int(rt[0]["transitions"][0]["world"]) == 78 and String(rt[0]["populations"][0]["name"]) == "F"
			and float(rt[0]["populations"][0]["weight"]) == 75.0, "rifts: a dungeon finder's level table, its way on and population")
	var tiered_in := [{"world": 1, "not_tiered": false, "transitions": [{"world": 2, "not_tiered": true}, {"world": 3, "not_tiered": false}],
			"populations": [{"name": "A", "not_tiered": false}, {"name": "B", "not_tiered": true}]},
			{"world": 4, "not_tiered": true, "transitions": [], "populations": []}]
	var tiered_out: Array = RF.tiered(tiered_in)
	check(tiered_out.size() == 1 and (tiered_out[0]["transitions"] as Array).size() == 1 and int(tiered_out[0]["transitions"][0]["world"]) == 3
			and (tiered_out[0]["populations"] as Array).size() == 1 and (tiered_in[0]["transitions"] as Array).size() == 2,
			"rifts: a greater rift leaves out the tables, ways and populations out of tiered rifts")
	check(is_equal_approx(RF.target(650.0), 650.0) and is_equal_approx(RF.target(0.0), 1.0),
			"rifts: the progress needed is the globals' percent to complete, in summed Experience modifiers")
	var MAINS := load("res://viewer/main.gd")
	check(MAINS.is_mystery_kind("MysteryWeapon1H", ["Sword", "GenericSwingWeapon", "Swing", "Melee", "Weapon"])
			and MAINS.is_mystery_kind("MysteryWeapon2H", ["Bow", "GenericBowWeapon", "BowClass", "Ranged", "Weapon"])
			and not MAINS.is_mystery_kind("MysteryWeapon2H", ["Sword", "Swing", "Weapon"])
			and MAINS.is_mystery_kind("Legs", ["Legs_Wizard", "Legs", "Armor"]) and not MAINS.is_mystery_kind("Helm", ["Legs", "Armor"]),
			"Kadala: a mystery item's kind by the type chain, weapons by their hands")
	var LT := load("res://viewer/loot.gd")
	var pile := [{"item": {"gbid": 5, "max_stack": 10}, "count": 7}]
	check(LT._stacks(pile, {"gbid": 5, "max_stack": 10}, 3) and pile[0]["count"] == 10, "a drop goes onto an earlier one of its kind")
	pile[0]["count"] = 9
	check(not LT._stacks(pile, {"gbid": 5, "max_stack": 10}, 3) and pile[0]["count"] == 10 and not LT._stacks(pile, {"gbid": 6, "max_stack": 10}, 1),
			"no further than its stack, and only of its kind")
	var PG := load("res://viewer/paragon.gd")
	check(PG.points_in(0, 0) == 0 and PG.points_in(1, 0) == 1 and PG.points_in(1, 1) == 0 and PG.points_in(5, 0) == 2
			and PG.points_in(5, 1) == 1 and PG.points_in(8, 3) == 2 and PG.points_in(7, 3) == 1,
			"paragon: each level's point goes to the next category in turn, core first")
	check(PG.class_of("Barbarian_Male") == 1 and PG.class_of("p6_Necro_Female") == 6 and PG.class_of("WitchDoctor_Male") == 3
			and PG.class_of("Demonhunter_Female") == 0 and PG.class_of("Tyrael") == -1, "paragon: the class by the hero's actor")
	var pg = PG.new()
	pg.bonuses = [{"name": "Str", "category": 0, "index": 1, "class": 1, "max": 100000, "stat": "strength", "per_point": 5.0},
			{"name": "Dex", "category": 0, "index": 1, "class": 0, "max": 100000, "stat": "dexterity", "per_point": 5.0},
			{"name": "AS", "category": 1, "index": 1, "class": -1, "max": 2, "stat": "attack_speed", "per_point": 0.002}]
	pg.xp_table = PackedInt64Array([10, 20, 30, 40, 50, 60])
	check(pg.gain(false, 35) == 2 and pg.level(false) == 2 and int(pg.account(false)["xp"]) == 5 and pg.level(true) == 0,
			"paragon: experience past the table's rows gives levels, hardcore apart")
	pg.gain(false, 115)  # to level 5: 3 more levels (30 + 40 + 50)
	check(pg.level(false) == 5 and pg.choices(1).size() == 2 and pg.spend(false, "Dex", 1) == 0 and pg.spend(false, "Str", 1, 9) == 2
			and pg.spend(false, "AS", 1, 5) == 1 and is_equal_approx(float(pg.stats(false, 1)["strength"]), 10.0)
			and is_equal_approx(float(pg.stats(false, 1)["attack_speed"]), 0.002),
			"paragon: points spent up to the category's free points and the bonus's most, the class's bonuses only")
	pg.reset(false, 0)
	check(pg.spent(false, "Str") == 0 and pg.spent(false, "AS") == 1 and pg.free_points(false, 0, 1) == 2,
			"paragon: a category's reset gives its points back")
	var SB := load("res://viewer/set_bonuses.gd")
	var sb = SB.new()
	sb.by_set = {7: [{"required": 2, "stats": {"vitality": 100.0}, "powers": []},
			{"required": 4, "stats": {}, "powers": [[55, 1.0]]}]}
	var two: Dictionary = sb.earned([{"set": 7}, {"set": 7}, {"set": 9}, {"gbid": 1}])
	var four: Dictionary = sb.earned([{"set": 7}, {"set": 7}, {"set": 7}, {"set": 7}])
	check(SB.count_sets([{"set": 7}, {"set": 7}, {"set": -1}]) == {7: 2} and is_equal_approx(float(two["stats"]["vitality"]), 100.0)
			and (two["powers"] as Array).is_empty() and four["powers"] == [[55, 1.0]] and (four["active"] as Array).size() == 2,
			"set bonuses: a set's bonuses by the pieces worn together")
	check(SB.stat_name({"attribute": 1206, "param": -1}) == "vitality" and SB.stat_name({"attribute": 1129, "param": -1}) == "elite_damage"
			and SB.stat_name({"attribute": 9999, "param": -1}) == "", "set bonuses: their attributes' stat names")
	var KC := load("res://viewer/kanai_cube.gd")
	check(KC.gem_as("Ruby_14", "Amethyst") == "Amethyst_14" and KC.gem_as("x1_Topaz_03", "Diamond") == "x1_Diamond_03"
			and KC.gem_as("Unique_Gem_003_x1", "Ruby") == "" and KC.gem_kind("x1_Emerald_10") == "Emerald",
			"Kanai's Cube: a gem of another kind at the same quality")
	check(KC.slot_of(["Ring", "Jewelry"]) == "jewelry" and KC.slot_of(["Sword", "GenericOneHandWeapon", "Weapon"]) == "weapon"
			and KC.slot_of(["Helm", "Armor"]) == "armor" and KC.power_of({"attributes": [{"attribute": 1288, "param": 42}]}) == 42
			and KC.power_of({"attributes": []}) == -1 and KC.is_altar("Actor\\p4_Ruins_Frost_KanaiCube_Altar.acr")
			and KC.is_stand("Actor\\KanaiCube_Stand.acr") and not KC.is_altar("Actor\\p4_Ruins_Frost_KanaiCube_Altar_Shield.acr"),
			"Kanai's Cube: a power's slot, a legendary's power, its altar and stand")
	var cube_recipe := {"ingredients": [PackedInt32Array([8, -1, 1]), PackedInt32Array([1, 77, 50]), PackedInt32Array([9, -1, 3])]}
	check(KC.ingredient_quantity(cube_recipe, 1, [77]) == 50 and KC.ingredient_quantity(cube_recipe, 1, [78]) == 0
			and KC.ingredient_quantity(cube_recipe, 9) == 3 and KC.item_level_of({"level": 61, "item_level": 70}) == 70
			and KC.item_level_of({"level": 61}) == 61, "Kanai's Cube: a recipe's ingredient quantity, an item's level for it")
	var GT := load("res://viewer/game_text.gd")
	check(GT.forms("[ms]starożytny legendarny[fs]starożytna legendarna[ah]Starożytne legendarne") == "Starożytne legendarne"
			and GT.forms("[ms]pierwotny[fs]pierwotna") == "pierwotny" and GT.forms("plain") == "plain",
			"game words: the heading form of a word by gender, else its first")
	var LPL := load("res://viewer/legendary_powers.gd")
	check(LPL.fill("{c_magic}[{VALUE1} * 100]%{/c_magic} chance to cast a fireball.", 0.35) == "35% chance to cast a fireball."
			and LPL.fill("Reduce damage by [{VALUE1}] seconds.", 2.5) == "Reduce damage by 2.5 seconds.",
			"legendary powers: a description's value filled in, colours out")
	var lp = LPL.new()
	var dmg: Array = lp.read_effects("Increase the damage of Weapon Throw and Ancient Spear by 60%.")
	var cd: Array = lp.read_effects("Reduces the cooldown of Teleport by 2 seconds.")
	var proc: Array = lp.read_effects("45% chance when attacking to explode with demonic fury for 1800-2000% weapon damage as Fire.")
	check(dmg.size() == 2 and dmg[0]["skill"] == "weapon throw" and dmg[1]["skill"] == "ancient spear"
			and is_equal_approx(float(dmg[0]["amount"]), 0.6) and cd[0]["kind"] == "skill_cooldown_seconds" and float(cd[0]["amount"]) == 2.0
			and proc[0]["kind"] == "proc" and is_equal_approx(float(proc[0]["amount"]), 0.45) and float(proc[0]["share"]) == 19.0
			and proc[0]["element"] == "fire",
			"legendary powers: skill damage, a cooldown, a proc read from the words")
	check(lp.read_effects("Dashing Strike increases the damage of Dashing Strike by 82% for 1 second.").is_empty()
			and lp.read_effects("25% chance to drag enemies to you when attacking.").is_empty(),
			"legendary powers: a passing effect and a harmless proc are not read")
	var tot: Dictionary = lp.total([[-1, 0.0]])
	check(LPL.for_skill({"skill_damage": {"bash": 0.5}}, "skill_damage", "Bash") == 0.5 and tot.get("procs") == [],
			"legendary powers: a skill's share by its name")
	var DC := load("res://viewer/dev_console.gd")
	check(DC.words('spawn "Actor\\A B.acr" 3') == ["spawn", "Actor\\A B.acr", "3"] and DC.words("  kill   all ") == ["kill", "all"],
			"dev console: a line in words, quoted ones kept together")
	check(DC.matches("Skeleton_A", "skel") and DC.matches("Skeleton_A", "*_a") and not DC.matches("Zombie", "skel")
			and DC.complete("spa") == "spawn " and DC.complete("s") == "s" and DC.complete("q") == "quest " and DC.complete("quest x") == "quest x",
			"dev console: names by part or wildcard; a command's name completed when only one begins so")
	check(load("res://viewer/main.gd").plain_text("A set ({icon:Marker_Set}) is {c_green}green{/c}.") == "A set is green.",
			"a tip's marks left out")
	var STASH := load("res://viewer/stash.gd")
	check(STASH.slots_after(20) == 40 and STASH.slots_after(300) == 320 and STASH.slots_after(320) == 350
			and STASH.purchase_cost(20) == STASH.SLOTS_COST and STASH.purchase_cost(60) == STASH.TAB_COSTS[0]
			and STASH.purchase_cost(99) == STASH.TAB_COSTS[0] and STASH.purchase_cost(100) == STASH.TAB_COSTS[1]
			and STASH.purchase_cost(340) == STASH.TAB_COSTS[4], "stash: 20 cells a purchase up to 350, the price by the cells owned")
	var ART := load("res://viewer/artisan.gd")
	check(is_equal_approx(ART.use_count_scalar([[1, 1.0], [3, 2.0], [5, 4.0]], 0), 1.0)
			and is_equal_approx(ART.use_count_scalar([[1, 1.0], [3, 2.0], [5, 4.0]], 2), 1.5)
			and is_equal_approx(ART.use_count_scalar([[1, 1.0], [3, 2.0], [5, 4.0]], 4), 3.0)
			and is_equal_approx(ART.use_count_scalar([[1, 1.0], [3, 2.0], [5, 4.0]], 9), 4.0)
			and is_equal_approx(ART.use_count_scalar([], 3), 1.0), "enchanting: the use-count multiplier interpolated between rows")
	var LGEM := load("res://viewer/legendary_gems.gd")
	check(is_equal_approx(LGEM.value_at(500.0, 50.0, 20), 1500.0) and is_equal_approx(LGEM.value_at(0.8, 0.01, -3), 0.8),
			"legendary gems: the value is the own value plus the rank times the upgrade's")
	check(is_equal_approx(LGEM.upgrade_chance(60, 60), 0.6) and is_equal_approx(LGEM.upgrade_chance(60, 61), 0.3)
			and is_equal_approx(LGEM.upgrade_chance(60, 65), 0.02) and is_equal_approx(LGEM.upgrade_chance(60, 70), 0.01)
			and LGEM.upgrade_chance(60, 76) == 0.0 and is_equal_approx(LGEM.upgrade_chance(60, 54), 0.6)
			and is_equal_approx(LGEM.upgrade_chance(60, 53), 0.7) and is_equal_approx(LGEM.upgrade_chance(60, 50), 1.0)
			and LGEM.upgrade_chance(150, 150) == 0.0 and LGEM.upgrade_tries(3, false, 0) == Vector2i(3, 1)
			and LGEM.upgrade_tries(3, true, 2) == Vector2i(3, 1)
			and LGEM.can_rise(49, 50) and not LGEM.can_rise(50, 50)
			and LGEM.can_rise(500, -1), "legendary gems: the game's upgrade tables, the bonus tries, the highest rank")
	check(LGEM.fill("Gain {c_magic}[{VALUE1}*100|1|]%{/c} for [{VALUE1}] s, +{VALUE1}.", 0.25) == "Gain 25.0% for 0.25 s, +0.25."
			and LGEM.fill("[({VALUE1}*5)|2|]%", 1.1) == "5.50%" and LGEM.fill("[{VALUE1}*100]%", 0.3) == "30%", "legendary gems: a description's value filled in")
	check(LGEM.is_legendary_gem({"name": "Unique_Gem_001_x1", "jewel_upgrade": {"attribute": 1288}})
			and not LGEM.is_legendary_gem({"name": "Ruby_01", "jewel_upgrade": {"attribute": -1}})
			and LGEM.number({"name": "Unique_Gem_014_x1"}) == "014", "legendary gems: known by name and upgrade attribute")
	check(LGEM.stacked(3, 10.0, 5.0, 15) == 4 and LGEM.stacked(15, 10.0, 5.0, 15) == 15 and LGEM.stacked(9, 4.0, 5.0, 15) == 1,
			"legendary gems: a stack more while the effect lasts, up to the most, else one again")
	check(mid == 4 and qs.is_complete("Quest\\B.qst") and qs.is_complete("Quest\\C.qst"),
			"a bounty starts in its area and ends with its unique (the area's kill count only counts) or its world cleared")
	var advb := PackedByteArray()
	advb.resize(16 + 36)
	advb.encode_u32(0, 0xDEADBEEF)
	advb.encode_float(16 + 0x10, 40.0)
	advb.encode_float(16 + 0x18, 3.0 * PI / 2.0)
	advb.encode_float(16 + 0x1C, PI / 2.0)
	advb.encode_s32(16 + 0x20, 777)
	var adv := LA.adventure(advb)
	var arng := RandomNumberGenerator.new()
	arng.seed = 5
	var turns := {}
	for i in 40:
		turns[snappedf(LA.adventure_turn(arng, adv), 0.001)] = true
	check(int(adv["marker_set"]) == 777 and is_equal_approx(float(adv["no_spawn_radius"]), 40.0) and turns.size() == 4,
			"an adventure: its marker set, no-spawn radius and turns in steps (0 to 270 by 90)")
	var placed := LA.adventure_place({"position": Vector3(10, 0, 1)}, Vector3(100, 50, 0), Quaternion.IDENTITY, PI / 2.0)
	check((placed["position"] as Vector3).is_equal_approx(Vector3(100, 60, 1)) and LA.adventure(PackedByteArray([1])).is_empty(),
			"an adventure's marker: moved to the location and turned about the vertical axis")


func _lua_checks() -> void:
	var Lua := preload("res://viewer/lua_vm.gd")
	var spent := Lua.new()  # a machine let go: what held itself is gone, what it shared with others stays
	var shared := Lua.LuaTable.new()
	shared.set_value("kept", 1.0)
	spent.globals.set_value("Hydra", shared)
	var ring := Lua.LuaTable.new()
	ring.set_value("self", ring)
	spent.globals.set_value("ring", ring)
	var held: WeakRef = weakref(ring)
	ring = null
	spent.release([shared])
	check(held.get_ref() == null and shared.get_value("kept") == 1.0, "a released script machine leaves nothing behind")
	var abc := func(op: int, a: int, b: int, c: int) -> int: return op | a << 6 | c << 14 | b << 23
	var abx := func(op: int, a: int, bx: int) -> int: return op | a << 6 | bx << 14
	var code := PackedInt64Array([abc.call(Lua.ADD, 2, 0, 1), abx.call(Lua.GETGLOBAL, 3, 0), abc.call(Lua.MOVE, 4, 2, 0),
			abc.call(Lua.CALL, 3, 2, 2), abc.call(Lua.RETURN, 3, 2, 0)])
	var fn := {"upvalues": 0, "params": 2, "vararg": 0, "max_stack": 6, "code": code, "constants": ["Host"], "protos": []}
	var vm := Lua.new()
	vm.globals.set_value("Host", func(a: Array) -> Array: return [float(a[0]) * 10.0])
	var th = vm.start(vm.load_chunk(fn), [1.0, 2.0])
	vm.resume(th)
	check(th.done and th.failed == "" and th.results == [30.0], "Lua: an addition and a host call give 30: %s %s" % [th.results, th.failed])
	var old_style := {"upvalues": 0, "params": 1, "vararg": 7, "max_stack": 4, "constants": [], "protos": [],
			"code": PackedInt64Array([abc.call(Lua.LEN, 2, 1, 0), abc.call(Lua.RETURN, 2, 2, 0)])}
	var counted := vm.start(vm.load_chunk(old_style), [1.0, 5.0, 6.0], "arg")
	vm.resume(counted)
	check(counted.failed == "" and counted.results == [2.0], "Lua: a function's further arguments are its table arg: %s %s" % [counted.results, counted.failed])
	# r0 = r0[1], returned (a constant operand: 256 and its number)
	var field := {"upvalues": 0, "params": 1, "vararg": 0, "max_stack": 3, "constants": [1.0], "protos": [],
			"code": PackedInt64Array([abc.call(Lua.GETTABLE, 0, 0, 256), abc.call(Lua.RETURN, 0, 2, 0)])}
	var got = vm.start(vm.load_chunk(field), [Lua.LuaTable.new()])
	vm.resume(got)
	check(got.done and got.failed == "" and got.results == [null], "Lua: a field a table has not, read into the table's own register, is nil: %s" % got.failed)
	got = vm.start(vm.load_chunk(field), [null])
	vm.resume(got)
	check(got.failed.contains("index a nil"), "Lua: a field of nil is an error")
	vm.globals.set_value("Host", func(_a: Array) -> Variant: return Lua.Suspend.new("wait", 1.0))
	th = vm.start(vm.load_chunk(fn), [1.0, 2.0])
	vm.resume(th)
	check(not th.done and th.suspended != null and is_equal_approx(th.suspended.seconds, 1.0), "Lua: a host call suspends the thread")
	vm.resume(th, [7.0])
	check(th.done and th.results == [7.0], "Lua: resumed, the host's answer is the result: %s" % [th.results])
	check(Lua.to_text(3.0) == "3" and Lua.to_text(2.5) == "2.5" and not Lua.truthy(false) and Lua.truthy(0.0),
			"Lua: numbers print as Lua's, false and nil are the only false values")


func _native_hardpoint_checks() -> void:
	var info := {"hardpoints": [
		{"index": 0, "hash": Outfit.name_hash("hp_helm"), "flag": 0, "bone": 3,
			"rotation": Quaternion(0, 0, 0, 1), "position": Vector3(0, 0, 2)},
		{"index": 1, "hash": 0x1234, "flag": 1, "bone": -1, "rotation": Quaternion(0, 0, 0, 1), "position": Vector3.ZERO}]}
	var a := Attachments.new()
	a.setup(Attachments.native_json(info))
	check(a.find("hp_helm").get("bone") == 3, "a slot hardpoint read directly is found by name")
	check(a.offered().size() == 1 and a.offered()[0][0] == "hp_helm", "only named slots are offered")
	check(Attachments.transform_of(a.find("hp_helm")).origin == Vector3(0, 0, 2), "its transform is kept")
	check(a.hardpoints[1]["name"] == null, "a hash of no slot name has no name")


## A generated world's starts: the entrance tile's comes before a dead end's of the same number.
func _start_order_checks() -> void:
	const Main := preload("res://viewer/main.gd")
	var starts := [{"dest_entrance": 172, "scene": 0}, {"dest_entrance": 171, "scene": 2}, {"dest_entrance": 172, "scene": 1}]
	var order := Main.starts_in_order(starts, [{"kind": 0}, {"kind": 1}, {"kind": 2}]).map(
			func(m: Dictionary) -> int: return int(m["scene"]))
	check(order == [1, 2, 0], "the entrance's start first, then the exit's: " + str(order))
	check(Main.starts_in_order(starts, []) == starts, "a world not generated keeps its starts' order")
	var stems := PackedStringArray(["Act1", "Act2", "ClientCommon", "Common", "enUS_Act2", "enUS_Act2Cutscene", "enUS_Common",
			"plPL_Act2", "plPL_Common", "deDE_Common"])
	check(Array(Main.archives_to_warm(stems, 1, "plPL")) == ["ClientCommon", "Common", "enUS_Common", "plPL_Common", "Act2",
			"enUS_Act2", "plPL_Act2"] and Main.archives_to_warm(stems, -1, "enUS").size() == 3,
			"the archives read ahead: the common ones, then the act's, no cutscenes nor other languages")
	var ways := [{"worlds": ["B"], "n": 0}, {"worlds": ["A"], "last_world": "A", "n": 1}, {"worlds": ["C", "A"], "last_world": "C", "n": 2}]
	check(Main.way_back_to(ways, "A").get("n") == 2 and Main.way_back_to(ways, "D").is_empty(),
			"back to the way that names the world the hero came from")
	check(Main._of_other_mode({0x80805: 1}, true) and not Main._of_other_mode({0x80805: 1}, false)
			and Main._of_other_mode({0x806: 1}, false) and not Main._of_other_mode({0x806: 1}, true)
			and not Main._of_other_mode({0x80805: 0}, true),
			"what Adventure Mode or the story leaves out, by the marker's own tag")


## The textures kept from earlier worlds: what nobody else holds goes, what is in use stays (main.gd).
func _let_go_checks() -> void:
	const Main := preload("res://viewer/main.gd")
	var table := {"none": null, "unread": []}
	var user := ShaderMaterial.new()
	_let_go_fill(table, user)
	for key: String in table.keys():
		Main._let_texture_go(table, key)
	check(not table.has("alone") and not table.has("listed"), "textures nobody holds are let go")
	check(table.get("used") is Texture2D and table.has("none") and table.has("unread") and table.has("used_list")
			and table["used_list"][0] is Texture2D and table["used_list"].slice(1) == [[2], "name"],
			"textures in use stay as they were kept: " + str(table))


func _let_go_fill(table: Dictionary, user: ShaderMaterial) -> void:
	for key: String in ["alone", "listed", "used", "used_list"]:
		var texture := ImageTexture.create_from_image(Image.create(4, 4, false, Image.FORMAT_RGBA8))
		table[key] = [texture, [2], "name"] if key.contains("list") else texture
		if key.contains("used"):
			user.set_shader_parameter(key, texture)


## Tracks made for a farther parent (ModelLoader.reparent_tracks) on a hand-made skeleton:
## spine <- head <- hair (skinned) and head <- mount (not skinned).
func _reparent_checks() -> void:
	var sk := Skeleton3D.new()
	for spec in [["spine", -1, Vector3(0, 0, 1)], ["head", 0, Vector3(0, 0, 1)],
			["hair", 1, Vector3(-0.5, 0, 0.1)], ["mount", 1, Vector3(0.2, 0, 0)]]:
		var b := sk.add_bone(spec[0])
		sk.set_bone_parent(b, spec[1])
		sk.set_bone_rest(b, Transform3D(Basis.IDENTITY, spec[2]))
	var turn := Quaternion(Vector3(0, 0, 1), PI / 2.0)
	var anim := Animation.new()
	anim.length = 1.0
	var tracks := {}
	for spec in [["head", Animation.TYPE_ROTATION_3D, turn],
			["hair", Animation.TYPE_POSITION_3D, Vector3(-0.5, 0, 1.1)],  # the rest offset from the spine
			["mount", Animation.TYPE_POSITION_3D, Vector3(0.2, 0, 1.0)]]:
		var t := anim.add_track(spec[1])
		anim.track_set_path(t, NodePath(".:" + spec[0]))
		for time in [0.0, 1.0]:
			anim.track_insert_key(t, time, spec[2])
		tracks[spec[0]] = t
	var changed := ModelLoader.reparent_tracks(anim, sk, {2: true})
	check(changed == ["hair"], "only the skinned bone keyed from a farther parent is re-parented (got %s)" % [changed])
	var pos: Vector3 = anim.track_get_key_value(tracks["hair"], 1)
	check(pos.is_equal_approx(Vector3(0, 0.5, 0.1)), "its translation is taken back through the turned head (got %s)" % pos)
	var rot := -1
	for t in anim.get_track_count():
		if anim.track_get_path(t) == NodePath(".:hair") and anim.track_get_type(t) == Animation.TYPE_ROTATION_3D:
			rot = t
	check(rot >= 0 and (anim.track_get_key_value(rot, 0) as Quaternion).is_equal_approx(turn.inverse()),
			"it gets a rotation track undoing the head's turn")
	check((anim.track_get_key_value(tracks["mount"], 0) as Vector3) == Vector3(0.2, 0, 1.0), "the mount keeps its keys")
	sk.free()


## Outfit rules on hand-made nodes (the fixture mesh has one part, so the rules are tested here).
func _outfit_checks() -> void:
	var part := func(slot: int, component: int, hair := -1, material := 1) -> Dictionary:
		var p := {"slot": slot, "component": component, "is_slot": slot > 0, "hair": hair >= 0,
				"hair_style": maxi(hair, 0), "material_hash": material}
		return {"name": "p", "extras": {"d3sno_part": p}}
	var nodes := [part.call(0, 0, -1, 9), part.call(2, 0), part.call(2, 5), part.call(9, 3), part.call(9, 1),
			part.call(0, 0, 0), part.call(0, 0, 1)]
	var looks := {"looks": [{"index": 0, "hash": 97}, {"index": 1, "hash": 98}],
			"materials": [{"hash": 9, "looks": [{"visible": false, "textures": []},
					{"visible": true, "textures": [{"type": 1, "texture": {"group": "tex", "handle": 5}}]}]}]}
	var o := Outfit.new()
	o.setup(nodes, looks)
	check(o.slots == {2: [0, 5], 9: [1, 3]}, "slots and their components (got %s)" % o.slots)
	check(o.hair_styles == [0, 1], "hair styles")
	var drawn := func() -> Array:
		var out: Array = []
		for i in o.parts.size():
			if o.is_drawn(i):
				out.append(i)
		return out
	check(drawn.call() == [1, 4, 5], "default: naked where there is one, else the lowest component; hair 0; look 0 hides part 0 (got %s)" % [drawn.call()])
	o.slot_choice[2] = 5
	o.hair_choice = 1
	o.look_choice = 1
	check(drawn.call() == [0, 2, 4, 6], "chosen components, hair and look (got %s)" % [drawn.call()])
	check(o.diffuse(0) == ["tex", 5], "the look's diffuse texture")
	check(o.look_index(98) == 1 and o.look_index(1) == -1, "look by hash")
	check(Outfit.name_hash("A") == 97 and Outfit.look_name(98) == "B", "look names by hash")
	o.look_choice = 0
	o.wear(2, 8, Outfit.stored_look(66))
	o.wear(9, 3, 12345)
	check(o.slot_choice == {2: 0, 9: 3} and o.slot_look == {2: 1, 9: 0} and Outfit.stored_look(65) == 97
			and Outfit.stored_look(-2104614629) == 180927803, "a worn item's component and look in its slot (got %s, %s)" % [o.slot_choice, o.slot_look])
	var MainGd := load("res://viewer/main.gd")
	check(MainGd.worn_index("X1_Crusader_Male") == 10 and MainGd.worn_index("p6_Necro_Female") == 13 and MainGd.worn_index("Monk_Male") == 6
			and MainGd.worn_index("Zombie") == -1, "a hero's place among the worn models' tags")
	var old := Outfit.new()
	old.setup([{"name": "x"}], null)
	check(not old.has_choices() and old.is_drawn(0), "an older export: no choices, every part drawn")


## The game list and the export command, on made-up d3sno output.
func _game_catalog_checks() -> void:
	var listed := "0002399EE73D2F50        665   1 Actor\\TA_Monster_A.acr\n000CAA09F6BA9445  473   1 Actor\\TA_Hero.acr\nnot a file line\n00AA  12   1 Actor\\TA Gate (Prison).acr\n"
	check(GameCatalog.parse_list(listed) == ["TA_Monster_A", "TA_Hero", "TA Gate (Prison)"], "actor names from d3sno list, spaces kept (got %s)" % [GameCatalog.parse_list(listed)])
	var printed := '{"selected": ["acr:TA_Hero"], "files": [{"group": "app", "handle": 3, "path": "meshes/3.glb", "state": "kept"}, {"group": "acr", "handle": 7, "path": "data/acr/7.json", "state": "written"}], "unresolved": 0, "skipped": 0}'
	var result := GameCatalog.parse_export(printed)
	check(GameCatalog.exported_actor(result) == 7, "the exported actor's handle")
	check(GameCatalog.parse_export("summary line\n" + printed).size() == 4, "the JSON after other lines")
	check(GameCatalog.parse_export("no json here").is_empty(), "no JSON: empty result")
	var g := GameCatalog.new()
	g.d3sno_dir = "D"
	g.game_dir = "G"
	var cmd := g.command(g.export_args("TA_Hero", "OUT"))
	check(cmd[0] == "python" and cmd[1][0] == "-I" and cmd[1][4] == "D", "Python in isolated mode with d3sno's folder")
	check(cmd[1].slice(5) == ["export", "G", "--build", "switch", "--out", "OUT", "--select", "acr:TA_Hero", "--json"], "the export arguments (got %s)" % [cmd[1].slice(5)])
	g.add_names(["b", "A", "c"])
	g.add_names(["b", "d"])
	check(g.actors == ["A", "b", "c", "d"], "names sorted, without repeats (got %s)" % [g.actors])


## Hardpoint placement on a hand-made skeleton.
func _attachment_checks() -> void:
	var skel := Skeleton3D.new()
	skel.add_bone("bone_0_0000AAAA")
	skel.add_bone("bone_1_0000BBBB")
	skel.set_bone_parent(1, 0)
	skel.set_bone_rest(0, Transform3D(Basis(), Vector3(0, 0, 1)))
	skel.set_bone_rest(1, Transform3D(Basis(Vector3.UP, PI / 2), Vector3(0, 0, 4)))
	var a := Attachments.new()
	a.setup({"hardpoints": [
		{"name": "default", "bone": -1, "rotation": [0, 0, 0, 1], "position": [0, 0, 0]},
		{"name": "hp_helm", "bone": 1, "rotation": [0, 0, 0, 1], "position": [1, 0, 5]}]})
	check(a.offered() == [["hp_helm", "Helm"]], "offered slots: only the ones the appearance has")
	check(Attachments.bone_of(skel, 1) == 1 and Attachments.bone_of(skel, 7) == -1, "bones found by their stored index")
	var off := Attachments.offset(skel, a.find("hp_helm"))
	var back := skel.get_bone_global_rest(1) * off
	check(back.is_equal_approx(Attachments.transform_of(a.find("hp_helm"))), "bone rest x offset gives the hardpoint (bind pose)")
	check(Attachments.offset(skel, a.find("default")).is_equal_approx(Transform3D()), "a hardpoint without a bone is used as it is")
	skel.free()


## A main for the companions between worlds: whoever is put out is a bare node, any world may be entered.
class AnyRange:
	func range_active(_range: String) -> bool:
		return true

	func open() -> Array:
		return []


class Screens extends Control:
	signal leaving
	var start := Control.new()
	var loading := false

	func is_loading() -> bool:
		return loading

	func _init() -> void:
		start.visible = false


class KeptSettings extends Node:
	var kept := {"render_thread": true}

	func _setting(key: String, default: Variant = null) -> Variant:
		return kept.get(key, default)

	func _set_setting(key: String, value: Variant) -> void:
		kept[key] = value


class NoEvents extends AnyRange:
	func events_in(_world: String) -> Array:
		return []


class WorldsApart extends Node3D:
	func boss_encounter_running() -> bool:
		return false

	var walker := Node3D.new()

	func spawn_monster(_actor: String, _at: Vector3, _alive: bool) -> Node3D:
		return Node3D.new()

	var read: Array[String] = []

	func actor_info(actor: String) -> Dictionary:
		read.append(actor)
		return {"tags": {0x10c10: 1}} if actor == "Leah" else {}

	func _foe(piece: Node3D) -> bool:
		return piece.has_meta("foe")

	func hired(_actor: String) -> bool:
		return false

	var follower_piece: Node3D = null

	func has(_path: String) -> bool:
		return false

	var used_things := {}
	var current_hero := {"world": "W"}


func _spoke_end_checks() -> void:
	# a spoke of its own set, whose tiles to end it hold the way on: whole and ending in one, every time
	var tiles := []
	for x in range(1, 16):
		tiles.append({"exits": x, "tile_set": 100, "handle": x, "weight": 100, "scene": "m%d" % x, "tags": {}})
	for x: int in [2, 4, 3, 12, 5, 9, 6, 10]:
		tiles.append({"exits": x, "tile_set": 101, "handle": 100 + x, "weight": 100, "scene": "s%d" % x, "tags": {}})
	var gen := {"tags": {0xd0042: 1}, "tiles": tiles, "commands": [
			{"name": "Rooms", "kind": Dungeon.KIND_ROOMS, "parent": -1, "tags": {0xf8000: 7, 0xf8006: 15}},
			{"name": "Spoke", "kind": Dungeon.KIND_SPOKE, "parent": 0,
			"tags": {0xf8000: 4, 0xf8005: 101, 0xf8001: 100, 0xf8002: 0, 0xf8003: 0, 0xf8004: 100}}]}
	var lost := 0
	for s in 60:
		var laid := Dungeon.generate(gen, 1 + s * 31)
		var own: Array = (laid["placed"] as Array).filter(func(p: Dictionary) -> bool: return int(p["handle"]) > 100)
		if own.filter(func(p: Dictionary) -> bool: return int(p["handle"]) in [102, 104]).size() != 1:
			lost += 1
	check(lost == 0, "a spoke ends in a tile of its set, or the layout is laid again (%d of 60 lost)" % lost)



## A leap's flight (main.gd flight_of): it ends at the height it lands on, its top the file's height and a unit;
## the buff bar's kinds (buff_bar.gd _kind).
func _flight_checks() -> void:
	var main: GDScript = load("res://viewer/main.gd")
	for rise: float in [0.0, 6.0, -8.0]:
		var flight: Array = main.flight_of(10.0, -0.02, rise, false)
		check(absf(float(main.flight_height(flight, 0.0))) < 0.01 and absf(float(main.flight_height(flight, 1.0)) - rise) < 0.01,
				"a flight ends %.0f over its start" % rise)
		var top := 0.0
		for i in 101:
			top = maxf(top, float(main.flight_height(flight, i / 100.0)))
		check(absf(top - 11.0) < 0.05, "its top is the file's height and a unit")
	check((main.flight_of(10.0, 0.0, 0.0, false) as Array).is_empty(), "no gravity: no such flight")
	var bar: GDScript = load("res://viewer/buff_bar.gd")
	check(bar._kind("Power\\Barbarian_WarCry.pow", false) == 1 and bar._kind("Power\\Debuff_Slowed.pow", true) == 2
			and bar._kind("Power\\g_LevelUp.pow", false) == 3, "a buff's kind on the bar")


## A blow's possible targets by place (main.gd blow_targets_near): all that the whole list has within its reach,
## also one that ran since the cells were sorted, a thing that breaks and a big one's edge; not the far ones.
func _near_target_checks() -> void:
	var main: Node = (load("res://viewer/main.gd") as GDScript).new()
	var space := Node3D.new()
	var hero := Node3D.new()
	space.add_child(hero)
	main.walker = hero
	main.breakable_cache = {"Pot": [true], "Rock": [false]}
	main.actor_radius_cache = {"Foe": 2.0, "Huge": 50.0, "Pot": 1.0, "Rock": 1.0}
	var put := func(actor: String, x: float, creature: bool) -> Node3D:
		var p := Node3D.new()
		p.position = Vector3(x, 0, 0)
		p.set_meta("actor", actor)
		if creature:
			p.set_meta("creature", true)
		space.add_child(p)
		main.world_actors.append(p)
		return p
	var near: Node3D = put.call("Foe", 8.0, true)
	var far: Node3D = put.call("Foe", 400.0, true)
	var ran: Node3D = put.call("Foe", 500.0, true)
	var huge: Node3D = put.call("Huge", -110.0, true)
	var pot: Node3D = put.call("Pot", -6.0, false)
	var rock: Node3D = put.call("Rock", 5.0, false)
	main.awake_wanderers = [{"piece": ran}]
	main.blow_targets_near(true, Vector3.ZERO, 10.0)
	ran.position = Vector3(3, 0, 0)
	var got: Array = main.blow_targets_near(true, Vector3.ZERO, 10.0)
	check([near, ran, huge, pot].all(func(p: Node3D) -> bool: return got.has(p)) and not got.has(far) and not got.has(rock),
			"a blow's targets by place are all that are near, moved or big")
	var folk: Array = main.blow_targets_near(false, Vector3.ZERO, 10.0)
	check(not folk.has(pot) and folk.has(near), "without things that break when it takes none")
	check((main.blow_targets_near(true, Vector3.ZERO, 1.0e7) as Array).has(far), "a reach over all the world takes all of it")
	main.warp_beside(far, Vector3(2, 0, 0))
	check((main.blow_targets_near(true, Vector3.ZERO, 10.0) as Array).has(far), "one warped there is found at once")
	var still := AnimationPlayer.new()
	far.add_child(still)
	var rows: Array = [{"piece": far, "player": still}]
	main.awake_wanderers = rows
	var idle_busy: bool = (main._busy_players() as Dictionary).has(still)
	rows[0]["hunting"] = true
	check(not idle_busy and (main._busy_players() as Dictionary).has(still), "a foe after the hero moves out of view too")
	rows[0]["hunting"] = false
	far.set_meta("go_to", Vector3.ZERO)
	check((main._busy_players() as Dictionary).has(still), "and one a script sends somewhere")
	far.remove_meta("go_to")
	still.free()
	main.wanderers = [{"n": 0}, {"n": 1}, {"n": 2}]
	main._sync_awake()
	main.wanderers.remove_at(1)
	main.wanderers.append({"n": 3})
	main.wanderers.append({"n": 4})
	main._sync_awake()
	check(main.awake_wanderers.map(func(w: Dictionary) -> int: return w["n"]) == [0, 2, 3, 4],
			"one dies as two come: both of them are stepped, the dead one is not")
	# the rows by their pieces, whatever is added, taken out or changed behind their back
	var herd: Array = []
	for i in 6:
		herd.append(Node3D.new())
	main.wanderers = []
	for i in 5:
		main.wanderers.append({"piece": herd[i], "n": i, "asleep": i == 1})
	main._sync_awake()
	check(main.row_of(herd[3])["n"] == 3 and main.row_of(herd[5]).is_empty(), "a wanderer's row by its piece")
	main._take_row(herd[0])
	main._take_row(herd[3])
	main.wanderers.append({"piece": herd[5], "n": 5})
	main._take_row(herd[4])
	main._take_row(herd[4])
	var ns := func(list: Array) -> Array: return list.map(func(w: Dictionary) -> int: return w["n"])
	check(ns.call(main.wanderers) == [1, 2, 5] and main.row_of(herd[5])["n"] == 5 and main.row_of(herd[3]).is_empty(),
			"rows taken out, in order (%s)" % [ns.call(main.wanderers)])
	main._sync_awake()
	check(ns.call(main.awake_wanderers) == [2, 5], "and off those awake (%s)" % [ns.call(main.awake_wanderers)])
	main.wanderers.remove_at(0)
	check(main.row_of(herd[1]).is_empty() and main.row_of(herd[2])["n"] == 2, "one taken out otherwise is off too")
	main.folk = herd.duplicate()
	herd[2].position = Vector3(main.MARK_REACH * 3.0, 0, 0)
	main.folk_near = []
	main.folk_next = -1
	var was_walker: Variant = main.walker
	var stood := Node3D.new()
	main.walker = stood
	for _i in 8:
		main._look_for_folk(main.MARK_EVERY / 6.0)
	main.folk_next = 2
	main._look_for_folk(0.0001)
	check(main.folk_near.size() == 5 and not main.folk_near.has(herd[2]), "the folk near looked for some each frame (%d)" % main.folk_near.size())
	main.walker = was_walker
	stood.free()
	# who is saved: the hero being played, not one left at the start screen; what happens in play saves in a moment
	var was_hero: Dictionary = main.current_hero
	var was_menus: Variant = main.menus
	var screens := Screens.new()
	main.menus = screens
	main.current_hero = {}
	var played := [main._played()]
	main.current_hero = {"id": "x"}
	played.append(main._played())
	var left := [0]
	screens.leaving.connect(func() -> void: left[0] += 1)
	main._notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	screens.loading = true
	main._notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	screens.start.visible = true
	played.append(main._played())
	main._notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	check(played == [false, true, false] and left[0] == 1, "a hero is saved while played, and as the window closes (%s %s)" % [played, left])
	main.current_hero = {"id": "x", "removed": true}
	main._save_hero()
	check(main.current_hero.size() == 2, "nor is one deleted ever again")
	var clad := Node3D.new()
	var part := MeshInstance3D.new()
	part.mesh = BoxMesh.new()
	part.set_surface_override_material(0, StandardMaterial3D.new())
	clad.add_child(part)
	var kept_mat: WeakRef = weakref(part.get_surface_override_material(0))
	main._hold_materials(clad)
	clad.free()
	main._let_materials_go()
	var at_first: bool = kept_mat.get_ref() != null
	main.held_materials[0][0] = 0
	main._let_materials_go()
	check(at_first and kept_mat.get_ref() == null and main.held_materials.is_empty(), "a piece's materials go a few frames after it")
	main.save_clock = 3.0
	main._save_soon()
	var soon: float = main.save_clock
	main.save_clock = main.SAVE_EVERY - 0.1
	main._save_soon()
	check(soon == main.SAVE_EVERY - main.SAVE_LOOK and main.save_clock == main.SAVE_EVERY - 0.1, "a save in a moment, none put off")
	main.save_clock = 0.0
	main.current_hero = was_hero
	main.menus = was_menus
	screens.start.free()
	screens.free()
	main.folk = []
	main.folk_near = []
	for p: Node3D in herd:
		p.free()
	main.wanderers = []
	main._sync_awake()
	var lens: Camera3D = (load("res://viewer/orbit_camera.gd") as GDScript).new()
	lens.observer = {"camera_offset": Vector3(44.45, 44.45, 49.49), "look_at_offset": Vector3(-3, -3, 0), "fov": 0.610865}
	var shown: float = lens.default_reach(16.0 / 9.0)
	lens.distance = 10.0
	check(absf(shown - 116.69) < 0.1 and is_equal_approx(lens.default_reach(16.0 / 9.0), shown),
			"animated as far as the default camera shows, whatever the zoom")
	main.camera = lens
	lens.follow_distance = 80.0
	var ranges: Array = []
	for dynamic: bool in [false, true]:
		main.anim_dynamic = dynamic
		for far_off: float in [40.0, 80.0, 400.0]:
			lens.distance = far_off
			ranges.append(snappedf(main._anim_reach(16.0 / 9.0), 1.0))
	check(ranges == [117.0, 117.0, 117.0, 58.0, 117.0, 150.0], "the animation range fixed, or by the zoom when chosen so")
	main.anim_dynamic = false
	main.camera = null
	lens.free()
	# a monster out of the camera's reach sees as far as its own file says, not as the picture does
	root.add_child(space)
	for kind: Array in [["FarEyes", 120.0], ["NearEyes", 30.0]]:
		var spec: Array = [true, 1.0, kind[1], 135.0, 0, PackedFloat32Array(), 1.0, 5.0, false, 0.0, 0.0, 0.0, 0.0, 10, true, false]
		main.monster_specs[kind[0]] = spec
		main.monster_target_styles[kind[0]] = 0
		main.critter_kinds[kind[0]] = [false]
		var eyes: Node3D = put.call(kind[0], 100.0, true)
		eyes.set_meta("team", 10)
		var row := {"piece": eyes, "look_at": INF}
		var early: bool = main._spots(row, eyes, 0.0, Vector3.ZERO)
		row["look_at"] = -INF
		var sees: bool = main._spots(row, eyes, 0.0, Vector3.ZERO)
		check(not early and sees == (kind[0] == "FarEyes"), "%s: the hero 100 units off seen or not by its own sight" % kind[0])
		spec[2] = 300.0
		eyes.position.x = 200.0
		row = {"piece": eyes}
		check(not main._spots(row, eyes, 0.0, Vector3.ZERO), "%s: nothing out of the active scenes" % kind[0])
		spec[2] = kind[1]
		var idle_player := AnimationPlayer.new()
		eyes.add_child(idle_player)
		row = {"piece": eyes, "asleep": true}
		var awake: Array = []
		for d: float in [125.0, 105.0, 125.0, 155.0]:  # comes near, goes off again
			eyes.position.x = d
			main.anim_reach = 0.0
			main._sleep_or_wake(row, eyes, idle_player, Vector3.ZERO)
			awake.append(not row["asleep"])
		check(awake == ([true, true, true, false] if kind[0] == "FarEyes" else [false, true, true, false]),
				"%s: awake as far off as it sees" % kind[0])
		eyes.position.x = 10.0
		eyes.set_meta("go_to", Vector3.ZERO)
		row = {"piece": eyes}
		check(main._spots(row, eyes, 0.0, Vector3.ZERO) and not row.has("hunting"), "%s: a script's errand first" % kind[0])
	main.brains = (load("res://viewer/brains.gd") as GDScript).new(null)
	main.brains.states["a"] = []
	var lost := {"brain_slots": ["a", "b", "c", "d"], "brain_slot": 3, "seen_at": 0.0}
	main._brain_to_idle(lost, 1.0)
	check(int(lost["brain_slot"]) == 0, "one that lost the hero out of view looks as an idle one again")
	lost = {"brain_slots": ["a", "b", "c", "d", "", "", "", "e"], "brain_slot": 7, "seen_at": 0.0}
	main._leave_square(Vector2i(3, 3), hero)  # no one there
	main.bodies = {Vector2i(1, 1): [hero, near], Vector2i(2, 2): [near]}
	main._leave_square(Vector2i(1, 1), hero)
	main._leave_square(Vector2i(2, 2), near)
	check(main.bodies == {Vector2i(1, 1): [near]}, "a square is forgotten once the last one leaves it")
	main.bodies = {}
	main._brain_to_idle(lost, 1.0)
	check(int(lost["brain_slot"]) == 7, "one in its setup state is not taken out of it by losing the hero")
	root.remove_child(space)
	main.operate = (load("res://viewer/operate.gd") as GDScript).new()
	main.scripting = (load("res://viewer/scripting.gd") as GDScript).new()
	main.walk_path = PackedVector3Array([Vector3(50, 0, 0)])
	main.attack_target = near
	main.evade_kept = near
	main.way_target = {"worlds": []}
	main.warp_beside(hero, Vector3(0, 9, 0))
	check(main.walk_path.is_empty() and main.attack_target == null and main.evade_kept == null
			and main.way_target.is_empty() and hero.position == Vector3(0, 9, 0),
			"a hero warped by a script leaves his order behind")
	main.operate.free()
	main.scripting.free()
	main.walker = null
	space.free()
	main.free()


## The option that Godot reads before any script: its own line in override.cfg, the others left alone.
func _render_thread_checks() -> void:
	var Menus: GDScript = load("res://viewer/menus.gd")
	var path := "user://override_test.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	Menus.keep_render_thread(false, path)
	check(not FileAccess.file_exists(path), "no override is written for the thread as it is")
	Menus.keep_render_thread(true, path)
	check(FileAccess.get_file_as_string(path).contains("[rendering]") \
			and FileAccess.get_file_as_string(path).contains("driver/threads/thread_model=2"), "the drawing thread's line")
	Menus.keep_render_thread(false, path)
	check(not FileAccess.file_exists(path), "an override left empty goes")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("[display]\n\nwindow/size/mode=3\n")
	f.close()
	Menus.keep_render_thread(true, path)
	Menus.keep_render_thread(false, path)
	var left := FileAccess.get_file_as_string(path)
	check(left.contains("window/size/mode=3") and not left.contains("thread_model"), "what else is in it stays (%s)" % left)
	var screens: Control = Menus.new()
	var kept := KeptSettings.new()
	screens.main = kept
	screens.heed_override(path)
	var with_file: bool = kept.kept["render_thread"]
	screens.heed_override("user://no_override.cfg")
	check(with_file and not kept.kept["render_thread"], "the option goes off with the file deleted")
	screens.free()
	kept.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


## An escort too far from the hero to come through the portal waits in the world left, and follows again
## once the hero is back.
func _escort_checks() -> void:
	var s: Node = load("res://viewer/scripting.gd").new()
	var m := WorldsApart.new()
	s.main = m
	s.g = m
	var far := {"marker": var_to_str({"actor": "Actor\\Mystic.acr", "hash": 5, "tags": {0x80801: 1}}), "vars": "{}",
			"global": false, "near": false, "left": false, "at": var_to_str(Vector3(7, 8, 9))}
	var close := far.duplicate()
	close["near"] = true
	var entries := []
	s.world_here = "Worlds\\A.wrl"
	var come: Array = s.companions_arrive(entries, [close], true, "Worlds\\B.wrl")
	check(come.size() == 1 and come[0][3] == null and entries.size() == 1 and entries[0]["came"], "an escort near comes along")
	var quests_were: Variant = s.quests
	s.quests = AnyRange.new()
	s.actors[90.0] = {"piece": null, "marker": {"position": Vector3.ZERO, "tags": {s.TAG_MAX_GENERATED: 1}}, "actor": "", "name": "Spawner", "range": "",
			"alive": true, "deleted": false, "disabled": true, "groups": [], "hosts": []}
	s.spawners.append(90.0)
	s._spawn_ready()
	var early := int(s.spawned_count.get(90.0, 0))
	s._switch(90.0, true)
	s._spawn_ready()
	check(early == 0 and s.spawned_count.get(90.0, 0) == 1, "a disabled spawner puts nothing out till a script enables it")
	var dying: bool = s.actors[90.0].has("ends_at")
	s._spawn_ready()
	check(dying and not s.actors[90.0].has("ends_at") and s.spawned_count[90.0] == 1, "a placed spawner dies with the last it may put out")
	s.running = load("res://viewer/lua_vm.gd").LuaThread.new()
	s.running.set_meta("label", "conductor Scene seq 2")
	s._switch(90.0, true)
	s.running = null
	var kept: bool = s._wave_on(90.0)
	s.conductors_done["Scene"] = "W"
	check(not kept and s._wave_on(90.0), "... and stays enabled for the world built again once its scene is over")
	s.conductors_done.erase("Scene")
	s._switch(90.0, false)
	check(m.used_things.is_empty(), "... till it is disabled")
	s.running = load("res://viewer/lua_vm.gd").LuaThread.new()
	s.running.set_meta("label", "conductor Scene")
	s._switch(90.0, false)
	s.running = null
	var gone: bool = s._wave_gone(90.0)
	s.conductors_done["Scene"] = "W"
	check(not gone and s._wave_gone(90.0) and not s._wave_on(90.0), "... one a finished scene took away stays away")
	s.conductors_done.erase("Scene")
	s.actors.erase(90.0)
	s.spawners.clear()
	s.spawned_count.clear()
	s.quests = quests_were
	var known := [close.merged({"id": 150.0, "run": s.this_run}), close.merged({"id": 150.0, "run": s.this_run + 1})].map(
			func(c: Dictionary) -> Variant: return s.companions_arrive([], [c], true, "Worlds\\B.wrl")[0][0].get("was"))
	check(known == [150.0, null], "... known by its last id, though not by one out of a save (%s)" % [known])
	check(s.companions_arrive([], [close], false, "Worlds\\B.wrl").is_empty() and s.waiting_there.has("Worlds\\A.wrl"),
			"by town portal it stays")
	s.waiting_there.clear()
	check(s.companions_arrive([], [far], true, "Worlds\\B.wrl").is_empty(), "nor one too far")
	s.world_here = "Worlds\\B.wrl"
	come = s.companions_arrive([], [], true, "Worlds\\A.wrl")
	check(come.size() == 1 and come[0][3] == Vector3(7, 8, 9) and s.waiting_there.is_empty(), "it waits there for the hero")
	var here := [come[0][0]]
	far["quest"] = ""
	s.waiting_there = {"Worlds\\A.wrl": [far], "Worlds\\C.wrl": [far]}
	var again: Array = s.companions_arrive(here, [close], true, "Worlds\\A.wrl")
	check(again.size() == 1 and again[0][3] == null and here.size() == 1 and s.waiting_there["Worlds\\C.wrl"].is_empty(),
			"once only: the one who comes along, none waiting elsewhere")
	far["quest"] = "Quest\\Old.qst"
	s.waiting_there = {"Worlds\\A.wrl": [far]}
	check(s.companions_arrive([], [], true, "Worlds\\A.wrl").is_empty(), "nor once the story has gone on")
	far["marker"] = var_to_str({"actor": "Actor\\Mystic.acr", "place_hash": 5, "tags": {}})
	s.companions_arrive([], [far], true, "Worlds\\A.wrl")
	check(s.waiting_there.is_empty(), "nor one a scene put out")
	var of_scene: Dictionary = close.duplicate()
	of_scene["scene"] = "Worlds\\A.wrl|Rescue"
	s.conductors = {"Rescue": {"stopped": false, "home": "Worlds\\A.wrl", "phase": 1}}
	here[0].erase("came")
	var other: Array = s.companions_arrive(here, [of_scene], true, "Worlds\\A.wrl")
	check(other.is_empty() and here.size() == 1 and not here[0].has("came"),
			"one whose scene begins anew stands at their place, as at first")
	s.conductors["Rescue"]["stopped"] = true
	check(s.companions_arrive(here, [of_scene], true, "Worlds\\A.wrl").size() == 1, "one whose scene is over comes along")
	s.conductors = {}
	here[0].erase("came")
	check(s.companions_arrive(here, [of_scene], true, "Worlds\\A.wrl").is_empty(), "nor one whose scene is no longer known")
	s.conductors_done = {"Rescue": "Worlds\\A.wrl"}
	check(s.companions_arrive(here, [of_scene], true, "Worlds\\A.wrl").size() == 1, "but one whose scene has ended does")
	for c: Array in come:
		c[0]["piece"].free()
	entries[0]["piece"].free()
	# who follows the hero: a follower to every world with a place of her own, one told to follow; no beast, whose
	# kind is read once
	s.actors = {}
	m.read.clear()
	for who: Array in [[1.0, "Leah", 5], [2.0, "Hen", 6], [3.0, "Hen", 7], [4.0, "Guard", 0], [5.0, "Leah", 0]]:
		var body := Node3D.new()
		body.set_meta("creature", true)
		if who[1] == "Guard":
			body.set_meta("follow", true)
		s.actors[who[0]] = {"piece": body, "marker": {"hash": who[2], "tags": {}}, "hosts": [], "actor": who[1], "name": who[1],
				"range": "", "deleted": false, "alive": true}
	var had: Variant = s.quests
	s.quests = NoEvents.new()
	var follow := func() -> Array: return s.companions().map(func(c: Dictionary) -> Array: return [c["id"], c["global"], c["left"]])
	var first: Array = follow.call()
	check(first == [[1.0, true, true], [4.0, false, false]] and follow.call() == first, "who follows the hero (%s)" % [first])
	check(s.looked_over() == null, "nobody looked over yet")
	s.look_over(0.5)
	check(s.looked_over() == null, "nor when only some are")
	for _i in 3:
		s.look_over(0.5)
	var over: Variant = s.looked_over()
	check(over is Array and over.size() == 3 and s.companions(over).size() == 2 and s.companions([1.0, 99.0]).size() == 1 and s.looked_over() == null,
			"found some each frame before a save, the same (%s)" % [over])
	check(m.read.count("Hen") == 1 and m.read.count("Leah") == 1, "a kind of actor is read once, not at every save (%s)" % [m.read])
	for id: float in s.actors:
		s.actors[id]["piece"].free()
	s.actors = {}
	s.quests = had
	m.walker.free()
	m.free()
	s.free()


## The quests as the scripts' step messages ask them: whether the step is over.
class StepsAt extends RefCounted:
	var done := false
	var told := []
	var state := {"Quest": 1}

	func info(_quest: String) -> Dictionary:
		return {"steps": [{"sets": [{"objectives": [{"text_1": "Wave"}]}]}]}

	func step_is_done(_quest: String, _step: Variant) -> bool:
		return done

	func range_active(range_path: String) -> bool:
		return range_path.is_empty() or done

	func happened(what: String, name: Variant, _n := 1) -> void:
		told.append([what, name])


## Quest Step Completed is told a script once, as the step is completed, not at each later change.
func _step_over_checks() -> void:
	var s: Node = load("res://viewer/scripting.gd").new()
	var at := StepsAt.new()
	s.quests = at
	var there := WorldsApart.new()
	s.main = there
	var vm: RefCounted = load("res://viewer/lua_vm.gd").new()
	var ran := []
	for h: String in ["Named", "Any"]:
		vm.globals.set_value(h, func(_a: Array) -> Array:
			ran.append(h + ("!" if s.telling_past else ""))
			return [])
	s.vms["Script\\Gate.scr"] = {"vm": vm, "messages": [
		{"event": 29, "handler": "Named", "filters": [{"kind": 15, "value": 0, "text": "Kill"}, {"kind": 7, "value": 0, "text": "Boss"}]},
		{"event": 29, "handler": "Any", "filters": []}]}
	s.actors[1.0] = {"piece": null, "marker": {}, "hosts": ["Script\\Gate.scr"], "actor": "", "name": "Gate"}
	var is_done: Callable = func(msg: Dictionary) -> bool: return (msg["filters"] as Array).is_empty() or at.done
	s._tell_step_over(1.0, {}, {}, is_done)
	check(ran == ["Any!"], "a step not over yet is not told (%s)" % [ran])
	ran.clear()
	at.done = true
	s._tell_step_over(1.0, {"quest\\kill.qst|boss": true}, {}, is_done)
	check(ran == ["Named", "Any"], "a step as it is completed (%s)" % [ran])
	ran.clear()
	s._tell_step_over(1.0, {"quest\\kill.qst|boss": true}, {}, is_done)
	check(ran == ["Any"], "not twice when a handler moved the quest on (%s)" % [ran])
	ran.clear()
	s._tell_step_over(1.0, {"quest\\kill.qst|after": true}, {}, is_done)
	s._tell_step_over(1.0, {}, {}, is_done)
	check(ran == ["Any"], "the step after it does not tell it again (%s)" % [ran])
	ran.clear()
	s.actors[1.0].erase("steps_told")
	s._tell_step_over(1.0, {}, {}, is_done)
	s._tell_step_over(1.0, {}, {}, is_done)
	check(ran == ["Named!", "Any!"], "one come later hears of it once, as past (%s)" % [ran])
	ran.clear()
	s.vms["Script\\Gate.scr"]["messages"] = [{"event": 7, "handler": "Any", "filters": [{"kind": 12, "value": 0, "text": ""}]}]
	s.actors[1.0].merge({"range": "QuestRange\\R.qsr", "deleted": false})
	at.done = false
	s._activate(true)
	check(ran.is_empty(), "one out of its quest range is not activated")
	at.done = true
	s._activate(false)
	s._activate(false)
	check(ran == ["Any"], "it is once its range begins (%s)" % [ran])
	at.done = false
	s._activate(false)
	at.done = true
	s._activate(false)
	check(ran == ["Any", "Any"], "and again when it begins anew (%s)" % [ran])
	# looked at some each frame, everyone once a pass, each told that it is there before it is active
	ran.clear()
	s.vms["Script\\Gate.scr"]["messages"] = [
		{"event": 7, "handler": "Any", "filters": []}, {"event": 4, "handler": "Named", "filters": []}]
	for id: float in [2.0, 3.0, 4.0]:
		s.actors[id] = {"piece": null, "marker": {"position": Vector3.ZERO, "tags": {}}, "hosts": ["Script\\Gate.scr"], "actor": "",
				"name": "Gate", "range": "QuestRange\\R.qsr", "deleted": false}
	s.actors[5.0] = {"piece": null, "marker": {}, "hosts": [], "actor": "", "name": "Reed", "range": "", "deleted": false}
	s.lookers_known = false
	check(s._all_lookers() == [1.0, 2.0, 3.0, 4.0], "only those with scripts or a quest range are looked at (%s)" % [s.lookers.keys()])
	s.actors[1.0].merge({"appeared": true}, true)
	var seen: Array = []
	s.look_hero = s._position(s.PLAYER)
	for _frame in 4:
		s._look_at_some(s.LOOK_PASS / 4.0)
		seen.append(ran.size())
	check(ran == ["Named", "Any", "Named", "Any", "Named", "Any"] and seen == [0, 2, 4, 6],
			"the world's actors looked at a few a frame (%s %s)" % [ran, seen])
	s._look_at_some(s.LOOK_PASS * 5.0)
	check(ran.size() == 6, "and told once (%s)" % [ran])
	for id: float in [2.0, 3.0, 4.0]:
		s.actors[id].merge({"appeared": false, "active": false}, true)
	s.look_hero += Vector3(s.LOOK_JUMP * 2.0, 0, 0)
	s._look_at_some(0.001)
	check(ran.size() == 12, "all at once as the hero is suddenly elsewhere (%d)" % ran.size())
	there.walker.free()
	there.free()
	s.free()


class OnlyHero extends Node:
	var current_hero := {"world": "Worlds\\Tower.wrl"}
	var used_things := {}
	var walker: Node3D = null
	var blow_power := "Power\\Spear.pow"
	var blow_mode := 0
	var blow_blocked := 0.0
	var channel := {}
	func _hero_act() -> int: return 0


## An event's scene begun again as the hero comes back to its world, built anew.
func _left_scene_checks() -> void:
	var s: Node = load("res://viewer/scripting.gd").new()
	var there := OnlyHero.new()
	s.main = there
	var q: Object = load("res://viewer/quests.gd").new()
	s.quests = q
	var event := "Quest\\E.qst"
	var steps := [[1, "Fight"], [2, "Chest"], [3, "Way out"]].map(func(st: Array) -> Dictionary:
		return {"uid": st[0], "name": st[1], "flags": 0, "bonus_sets": [], "fail_sets": [],
				"sets": [{"next_step": int(st[0]) + 1 if int(st[0]) < 3 else -2, "objectives": []}]})
	q.infos[event] = {"type": 2, "unassigned": [{"next_step": 1, "objectives": []}], "steps": steps}
	q.side_world[event] = there.current_hero["world"]
	var waits := {"repeatable": false, "messages": [{"event": 28, "filters": [
			{"kind": 15, "value": 0, "text": "E"}, {"kind": 7, "value": 0, "text": "Fight"}]}]}
	var con := {"id": 9.0, "phase": 3, "stopped": false, "proxy": 9.0, "act": 0, "home": there.current_hero["world"],
			"listen": [], "global": [], "info": {"phases": [{"sequences": []}, {"sequences": [waits]}, {"sequences": []}, {"sequences": []}]}}
	s.conductors["Tower"] = con
	var at := func(step: int) -> int:  # left at this step of the event
		q.state[event] = step
		s._scene_left("Tower")
		return s.back_in("Tower")
	check(at.call(2) == 3, "back to the chest of a fight won: the scene goes on where it was")
	check(at.call(1) == -1, "... the fight not won: from its beginning, it hears of the step")
	at.call(2)
	there.current_hero["world"] = "Worlds\\Town.wrl"
	check(s.back_in("Tower") == -1, "... in another world: not")
	there.current_hero["world"] = "Worlds\\Tower.wrl"
	s._stop_conductor("Tower")
	check(s.conductors_done.has("Tower") and s.back_in("Tower") == 3, "one that ended: its last phase, while the event waits")
	q.state[event] = 3
	check(s.back_in("Tower") == -1, "... not once the event went on")
	q.state[event] = q.DONE
	check(s.back_in("Tower") == -1 and q.events_in(there.current_hero["world"]).is_empty(), "... nor once it is over")
	q.state[event] = 2
	q.failed[event] = true
	check(s.back_in("Tower") == -1, "... nor once it failed")
	q.failed.clear()
	con["info"]["phases"][1]["sequences"].append({"repeatable": false, "messages": [{"event": 40, "filters": []}]})
	check(s.back_in("Tower") == -1, "a phase the hero can begin by coming near is begun again")
	steps[1]["sets"][0]["objectives"] = [{"uid": 1, "kind": 0, "targets": ["Conversation\\Thanks.cnv", ""], "text_1": "", "param_1": 0, "param_2": 0}]
	con["info"]["chunk"] = {"constants": ["Thanks"], "protos": []}
	check(q.talks_awaited(event) == ["Conversation\\Thanks.cnv"] and s.back_in("Tower") == 3, "... but not while the event waits for a talk of the scene's")
	s.left_in["Tower"]["phase"] = 2
	s.conductors_done.erase("Tower")
	check(s.back_in("Tower") == -1, "... in its last phase, or over: else an earlier phase brings who is to talk")
	s.conductors_done["Tower"] = there.current_hero["world"]
	s.left_in["Tower"]["phase"] = 3
	steps[1]["sets"][0]["objectives"] = []
	con["info"]["phases"][1]["sequences"].pop_back()
	check(s._scene_went_on("Tower"), "what it did stands")
	# in the phase it goes on in it is told of the step it finds; one that is over is waited for no more
	q.state[event] = 2
	var ran := []
	var vm: RefCounted = load("res://viewer/lua_vm.gd").new()
	vm.globals.set_value("Now", func(_a: Array) -> Array:
		ran.append("now")
		return [])
	var at_step := func(seq: int, step: String) -> Dictionary:
		return {"handler": "Now", "repeat": false, "seq": seq, "msg": {"event": 28, "filters": [
				{"kind": 15, "value": 0, "text": "E"}, {"kind": 7, "value": 0, "text": step}]}}
	con.merge({"vm": vm, "stopped": false, "moves_on": false, "back": true, "waiting": {0: true, 1: true, 2: true},
			"listen": [at_step.call(0, "Fight"), at_step.call(1, "Chest"), at_step.call(2, "Way out")]}, true)
	s._catch_up("Tower")
	s._catch_up("Tower")
	s._catch_up("Tower")
	check(ran == ["now"] and con["waiting"].keys() == [2], "it hears of the step it finds, once (%s, %s)" % [ran, con["waiting"]])
	ran.clear()
	con.merge({"back": false, "home": "", "waiting": {0: true, 1: true}, "listen": [at_step.call(0, "Fight"), at_step.call(1, "Chest")]}, true)
	s.steps_new["quest\\e.qst"] = true
	s._catch_up("Tower")
	check(ran.is_empty(), "a step about to be told is not told twice")
	s.steps_new.clear()
	s._catch_up("Tower")
	check(ran == ["now"] and con["waiting"].keys() == [0], "a scene begun after the event's step hears of it, not of one over (%s, %s)" % [ran, con["waiting"]])
	con["back"] = true
	con["home"] = there.current_hero["world"]
	q.infos[event]["type"] = 1
	check(s.back_in("Tower") == -1, "a story quest's scene is not taken back")
	# a message that asks for several events runs at the last of them
	ran.clear()
	con.merge({"waiting": {0: true, 1: true}, "listen": [
			{"handler": "Now", "repeat": false, "seq": 0, "msg": {"event": 0, "count": 3, "filters": []}}]}, true)
	for i in 4:
		s._fire_conductor("Tower", 0, [1.0, s.PLAYER], Callable())
		if i == 1:
			check(ran.is_empty() and con["listen"].size() == 1, "two of three killed: the scene waits")
	check(ran == ["now"] and s.heard_counts.is_empty(), "the third: it goes on, once")
	# things used on an earlier visit count from the start
	var cages: Array[Node3D] = []
	for i in 3:
		cages.append(Node3D.new())
		cages[i].position = Vector3(i * 10.0, 0, 0)
		s.actors[50.0 + i] = {"piece": cages[i], "marker": {}, "actor": "", "name": "Cage", "alive": true, "deleted": false}
		if i < 2:
			cages[i].set_meta("opened_before", true)
	s.by_group = {7: [50.0, 51.0, 52.0]}
	ran.clear()
	con.merge({"waiting": {0: true, 1: true}, "listen": [
			{"handler": "Now", "repeat": false, "seq": 0, "msg": {"event": 21, "count": 3, "filters": [{"kind": 17, "value": 7, "text": ""}]}}]}, true)
	s._catch_up("Tower")
	s._catch_up("Tower")
	check(ran.is_empty() and s.heard_counts.values() == [2], "two of three cages open already (%s)" % [s.heard_counts])
	s._fire_conductor("Tower", 21, [52.0, s.PLAYER], Callable())
	check(ran == ["now"], "... the third is the last")
	s.heard_counts["Tower|x|0"] = 1
	s._forget_counts("Tower")
	check(s.heard_counts.is_empty(), "a scene begun again counts anew")
	for cage in cages:
		cage.free()
	# one marked so is heard once by each actor
	s.actors = {1.0: {}, 2.0: {}}
	var once := {"flags": 2}
	check(not s._heard_out(1.0, once) and s._heard_out(1.0, once) and not s._heard_out(2.0, once), "heard once by each")
	check(not s._heard_out(1.0, {"flags": 0}) and not s._heard_out(1.0, {"flags": 0}), "others each time")
	s.forget_scenes()
	check(s.left_in.is_empty(), "another game knows none of it")
	there.free()
	s.free()


## What a script's message hears: its filters over the event's params, in their order; trigger shapes.
func _event_checks() -> void:
	var s: Node = load("res://viewer/scripting.gd").new()
	var turned := Quaternion(Vector3(0, 0, 1), PI / 2)
	s.actors = {
		101.0: {"piece": null, "marker": {"position": Vector3.ZERO, "hash": 11, "links": [[22, 5]], "tags": {0x81005: 1, 0x80004: 10.0, 0x80005: 2.0}, "rotation": turned}, "actor": "", "name": "Box"},
		102.0: {"piece": null, "marker": {"position": Vector3(3, 0, 0), "hash": 22, "links": [], "tags": {0x81005: 0, 0x81000: 7.0}}, "actor": "", "name": "Ball"},
		103.0: {"piece": null, "marker": {"position": Vector3(90, 0, 0), "hash": 33, "links": [], "tags": {}}, "actor": "", "name": "Far"}}
	s.by_group = {77: [102.0]}
	var said := func(filters: Array) -> Dictionary: return {"event": 0, "filters": filters}
	var f := func(kind: int, value := 0, text := "") -> Dictionary: return {"kind": kind, "value": value, "text": text}
	check(s._fits(said.call([f.call(12), f.call(8)]), 101.0, [101.0, s.PLAYER]), "itself, by the hero")
	check(not s._fits(said.call([f.call(12), f.call(8)]), 101.0, [102.0, s.PLAYER]), "another is not itself")
	check(not s._fits(said.call([f.call(12), f.call(8)]), 101.0, [101.0, 102.0]), "an actor is not the hero")
	check(s._fits(said.call([f.call(17, 77)]), 101.0, [102.0]) and not s._fits(said.call([f.call(17, 77)]), 101.0, [103.0]), "of a group")
	check(s._fits(said.call([f.call(20)]), 101.0, [102.0]) and not s._fits(said.call([f.call(20)]), 101.0, [103.0]), "a marker it links to")
	check(s._fits(said.call([f.call(21, 5)]), 101.0, [102.0]) and not s._fits(said.call([f.call(21, 6)]), 101.0, [102.0]), "a link's own group")
	check(s._fits(said.call([f.call(7, 0, "ball")]), 101.0, [102.0]), "a marker's name")
	check(s._in_trigger(101.0, Vector3(1, 9, 0)) and not s._in_trigger(101.0, Vector3(9, 1, 0)), "a box trigger: half its sides, turned")
	check(s._apart(101.0, 102.0) == 3.0 and s._apart(101.0, null) > 1e6 and s._apart(101.0, 555.0) > 1e6, "someone not here is a world away")
	var mark := func(hash: int, scene: int, from: Variant, links := []) -> Dictionary:
		return {"piece": null, "marker": {"position": Vector3.ZERO, "hash": hash, "links": links, "tags": {}, "scene": scene, "placed_at": from},
				"actor": "", "name": "Nest", "deleted": false, "alive": true}
	var nest_at := Vector3(1, 0, 0)
	for of: Array in [[110.0, 1, nest_at, [[78, 5]]], [111.0, 1, nest_at, []], [112.0, 1, Vector3(9, 0, 0), []], [113.0, 2, null, []]]:
		s.actors[of[0]] = mark.call(77 if of[0] == 110.0 else 78, of[1], of[2], of[3])
	check(s._linked(110.0, "") == [111.0] and s._links_to(110.0, 111.0, 5) and not s._links_to(110.0, 112.0, 5) and not s._links_to(110.0, 113.0, 5),
			"a marker's link means the one placed with it, not another of the same hash in its scene")
	s.actors[111.0]["deleted"] = true
	check(s._linked(110.0, "").is_empty(), "... that one deleted: none")
	for id: float in [110.0, 111.0, 112.0, 113.0]:
		s.actors.erase(id)
	s._by_word.clear()
	s._worded = 0
	s.actors[104.0] = {"piece": null, "marker": {"position": Vector3.ZERO, "hash": 44, "links": [], "tags": {}}, "actor": "", "name": "Friend", "away": true}
	check(s._apart(101.0, 104.0) > 1e6 and not s._in_trigger(101.0, s._position(104.0)), "one left in another world too")
	check(s._in_trigger(102.0, Vector3(9, 0, 0)) and not s._in_trigger(102.0, Vector3(11, 0, 0)), "a round trigger")
	check(s._crossed(101.0, Vector3(-9, 1, 0), Vector3(9, 1, 0)) and not s._crossed(101.0, Vector3(-9, 12, 0), Vector3(9, 12, 0))
			and not s._crossed(101.0, Vector3(9, 1, 0), Vector3(14, 1, 0)) and not s._crossed(101.0, Vector3.INF, Vector3(9, 1, 0))
			and s._crossed(102.0, Vector3(3, -20, 0), Vector3(3, 20, 0)) and not s._crossed(102.0, Vector3(12, -20, 0), Vector3(12, 20, 0)),
			"a trigger walked across in one frame")
	s.hero_was = Vector3(-9, 1, 0)
	s.hero_from = Vector3(-9, 1, 0)
	s.hero_placed()
	check(not s._crossed(101.0, s.hero_from, Vector3(9, 1, 0)), "a hero put elsewhere crosses nothing")
	# a scene's handler moves it on: the phase it left hears the same event no more, the new one not yet
	var vm: RefCounted = load("res://viewer/lua_vm.gd").new()
	s.conductors["Scene"] = {"id": 9.0, "vm": vm, "phase": 1, "stopped": false, "proxy": 9.0, "waiting": {}, "moves_on": false,
			"info": {"phases": []}, "global": [], "listen": []}
	var ran := []
	for h: String in ["A", "B", "C"]:
		vm.globals.set_value(h, func(_a: Array) -> Array:
			ran.append(h)
			if h == "A":
				s.conductors["Scene"]["phase"] = 2
				s.conductors["Scene"]["listen"] = [{"msg": {"event": 5, "filters": []}, "handler": "C", "repeat": true, "seq": 0}]
			return [])
	s.conductors["Scene"]["listen"] = ["A", "B"].map(func(h: String) -> Dictionary:
		return {"msg": {"event": 5, "filters": []}, "handler": h, "repeat": true, "seq": 0})
	s._fire_conductor("Scene", 5, [], Callable())
	check(ran == ["A"], "a phase left hears no more (%s)" % [ran])
	# a script that moves its scene on goes on to its wait, then the new phase begins; a second word is not heard
	vm.globals.set_value("Phase_2_Init", func(_a: Array) -> Array:
		ran.append("init")
		return [])
	ran.clear()
	s.conductors["Scene"].merge({"phase": 1, "info": {"phases": [{}, {}, {"sequences": []}, {"sequences": []}],
			"chunk": {"protos": [{"constants": [1.0, "BossEncounterFlagEncounterComplete"]}]}}}, true)
	var mover: Object = vm.start(null, [])
	s.running = mover
	s._leave_phase("Scene", 2)
	s._leave_phase("Scene", 3)
	ran.append("said")
	check(int(s.conductors["Scene"]["phase"]) == 1 and s.conductors["Scene"]["listen"].is_empty(), "a phase left hears no more at once")
	s.running = null
	s._after(vm, mover)
	check(ran == ["said", "init"] and int(s.conductors["Scene"]["phase"]) >= 2, "the new phase begins after the script's part (%s)" % [ran])
	for own: int in [0, 1]:  # the whole scene's sequence goes on after its wait, the phase's own ends there
		var waiter: Object = vm.start(func(_a: Array) -> Variant: return load("res://viewer/lua_vm.gd").Suspend.new("wait", 9.0), [])
		waiter.set_meta("of", ["Scene", own, 0])
		s.conductors["Scene"].merge({"phase": 1, "stopped": false}, true)
		s.running = waiter
		s._leave_phase("Scene", 2)
		s.running = null
		s.threads.clear()
		s._after(vm, waiter)
		check(s.threads.size() == 1 - own and int(s.conductors["Scene"]["phase"]) >= 2, "a sequence of phase %d that moved the scene on (%d wait)" % [own, s.threads.size()])
	s.threads.clear()
	check(s._names(s.conductors["Scene"]["info"]["chunk"], "BossEncounterFlagEncounterComplete"), "a scene that ends its fight itself")
	s.conductors["Scene"].merge({"phase": 2, "stopped": false}, true)
	var here := func(w: String) -> bool: return w == "Arena"
	check(not s.scene_ends_fight(here), "... of another world's fight it is none")
	s.conductors["Scene"]["home"] = "Arena"
	check(s.scene_ends_fight(here), "... while it runs")
	s.conductors["Scene"]["stopped"] = true
	check(not s.scene_ends_fight(here), "... not once it is over")
	s.conductors["Scene"].merge({"stopped": false}, true)
	s.conductors["Scene"]["waiting"] = {1: true}
	check(s._left_of("Scene") == [1], "the sequences a saved scene still waits for")
	check(s._called({"kind": 7, "value": 44, "text": ""}) == [104.0] and s._called({"kind": 7, "value": 0, "text": "FRIEND"}) == [104.0],
			"the actors a trigger names, by hash and by name")
	# two scenes wait for one trigger, walked across once: each hears it once, a phase it begins does not
	var walker := Node3D.new()
	var heard := []
	s.actors[102.0].merge({"deleted": false, "alive": true, "range": ""})
	s.quests = StepsAt.new()
	var waits := func(h: String) -> Dictionary: return {"msg": {"event": s.EV_TRIGGER_ENTERED, "filters": [f.call(7, 0, "ball")]},
			"handler": h, "repeat": true, "seq": 0, "near_next": Time.get_ticks_msec() + 60000, "triggers": [102.0]}
	for h: String in ["D", "E", "F"]:
		vm.globals.set_value(h, func(_a: Array) -> Array:
			heard.append(h)
			if h == "D":
				s.conductors["One"]["phase"] = 2
				s.conductors["One"]["listen"] = [waits.call("F")]
			return [])
	s.conductors.clear()
	for of: Array in [["One", "D"], ["Two", "E"]]:
		s.conductors[of[0]] = {"id": 9.0, "vm": vm, "phase": 1, "stopped": false, "proxy": 9.0, "waiting": {}, "moves_on": false,
				"info": {"phases": []}, "global": [], "listen": [waits.call(of[1])]}
	for y: float in [-14.0, 14.0, 14.0, 14.0, 14.0]:
		walker.position = Vector3(3, y, 0)
		s._conductor_triggers(walker)
	check(heard == ["D", "E"], "one crossing told once to each that waited (%s)" % [heard])
	walker.position = Vector3(3, -14, 0)
	for i in 3:
		s._conductor_triggers(walker)
	check(heard == ["D", "E", "F", "E"], "... the way back to the new phase too (%s)" % [heard])
	for h: String in ["G", "H"]:  # two sequences of one phase wait for the same: both hear it
		vm.globals.set_value(h, func(_a: Array) -> Array:
			heard.append(h)
			return [])
	s.conductors["One"].merge({"waiting": {1: true, 2: true}, "info": {"phases": [{}, {}, {"sequences": []}]}, "listen": [1, 2].map(func(q: int) -> Dictionary:
		return waits.call("G" if q == 1 else "H").merged({"repeat": false, "seq": q}, true))}, true)
	s._fire_conductor("One", s.EV_TRIGGER_ENTERED, [], Callable())
	check(heard.slice(4) == ["G", "H"], "two sequences that wait for one event both begin (%s)" % [heard])
	s.conductors["One"].merge({"waiting": {1: true}, "listen": [1, 1].map(func(q: int) -> Dictionary:
		return waits.call("G").merged({"repeat": false, "seq": q}, true))}, true)
	s._fire_conductor("One", s.EV_TRIGGER_ENTERED, [], Callable())
	check(heard.slice(6) == ["G"], "... one with two messages that fit begins once (%s)" % [heard])
	heard.resize(4)
	var worked: Array = [[57, false, false, true], [1, false, true, true], [57, false, false, false], [0, false, false, true]].map(
			func(kind: Array) -> bool: return load("res://viewer/main.gd")._worked_by_hand(kind))
	check(worked == [true, true, false, false], "a switch or a chest is pointed at with no bones, one worked by scripts is not (%s)" % [worked])
	s.hero_placed()
	walker.position = Vector3(3, 14, 0)
	s._conductor_triggers(walker)
	check(heard.size() == 4, "... a hero put across is not told")
	# a trigger's pulse: told of those in it for as long as they are there, a while apart
	var pulses := []
	vm.globals.set_value("P", func(a: Array) -> Array:
		pulses.append([a[2], a[3].get_value(1.0)])
		return [])
	var beat: Dictionary = waits.call("P")
	beat["msg"]["event"] = s.EV_TRIGGER_PULSE
	s.conductors["One"].merge({"waiting": {}, "listen": [beat]}, true)
	for y: float in [40.0, 0.0, 0.0]:
		walker.position = Vector3(3, y, 0)
		s.hero_placed()
		s._conductor_triggers(walker)
	(beat["pulse_next"] as Dictionary).clear()
	s._conductor_triggers(walker)
	check(pulses == [[102.0, 1.0], [102.0, 1.0]], "a trigger's pulse, again while the hero stands in it (%s)" % [pulses])
	s.conductors["One"]["listen"] = []
	walker.free()
	s.actors[105.0] = {"piece": null, "marker": {"position": Vector3.ZERO, "hash": 44}, "actor": "", "name": "Other"}
	check(s._called({"kind": 7, "value": 44, "text": ""}) == [104.0, 105.0], "and one come later")
	# a cursed chest's wave: its spawners, one with no limit, are its group till a script kills them
	s.quests = StepsAt.new()
	s.actors.clear()
	var wave: int = s.hash33_ci("Wave")
	for id: float in [201.0, 202.0]:
		s.actors[id] = {"piece": null, "marker": {"position": Vector3.ZERO, "tags": {}}, "actor": "", "name": "Spawner", "range": "",
				"alive": true, "deleted": false, "groups": [wave], "hosts": []}
		s.spawners.append(id)
		s.spawned_count[id] = 1
	s.by_group[wave] = [201.0, 202.0]
	s.actors[201.0]["marker"]["tags"] = {s.TAG_MAX_GENERATED: 1}
	check(s._in_group(wave) == [202.0], "a spawner that has put out all it may is no longer in its group (%s)" % [s._in_group(wave)])
	s.actors[201.0]["script_put"] = 1
	s.actors[201.0]["put_out"] = [202.0]
	check(s._in_group(wave) == [201.0, 202.0], "... what a script put out there is not of its count")
	s.actors[201.0]["put_out"] = []
	check(s._in_group(wave) == [202.0], "... but once none of them lives it is gone, as it puts out no other")
	s.actors[201.0].erase("script_put")
	s.actors[201.0]["marker"]["tags"] = {}
	var batch: Dictionary = s._with_own({}, {s.ACTOR_TAG_MAX_GENERATED: 4, s.ACTOR_TAG_QUANTITY_MIN: 4, s.ACTOR_TAG_TIME_MIN: 1200})
	check(s._batch_size(batch, 4, 0, s.NO_LIMIT, 0, 0.0) == 4 and batch[s.TAG_NEXT_SPAWN_MIN] == 1200, "... a batch of four comes together (%s)" % [batch])
	var some := {s.TAG_QUANTITY_MIN: 2, s.TAG_QUANTITY_DELTA: 3}
	check([s._batch_size(some, 9, 0, 9, 0, 0.0), s._batch_size(some, 9, 0, 9, 0, 0.999), s._batch_size(some, 9, 0, 4, 1, 0.999),
			s._batch_size(some, 9, 0, 4, 3, 0.0), s._batch_size(some, 9, 8, 9, 0, 0.0)] == [2, 5, 3, -1, -1],
			"a batch is its least and a part more, cut to the room there is, and none below the least")
	check(s._batch_size({s.TAG_QUANTITY_MIN: 3}, 2, 0, 2, 0, 0.0) == 2 and s._batch_size({s.TAG_SPAWN_RARITY: 1}, 3, 0, 1, 0, 0.0) == 3,
			"... a least it may never have at once is cut, a champion spawner's pack comes whole")
	check(s._room_for_more({s.TAG_QUANTITY_MIN: 2}, 5, 2) and not s._room_for_more({s.TAG_QUANTITY_MIN: 2}, 5, 4)
			and not s._room_for_more({}, 3, 3), "... and one its least would take over its most is done")
	check(s._limitless(s._with_own({s.TAG_MAX_GENERATED: 0}, {s.ACTOR_TAG_TRIGGER_TYPE: 2, s.ACTOR_TAG_MAX_GENERATED: 5}))
			and not s._limitless(s._with_own({}, {})) and not s._limitless(s._with_own({}, {s.ACTOR_TAG_TRIGGER_TYPE: 2, s.ACTOR_TAG_MAX_GENERATED: 5})),
			"a spawner whose marker says 0 has no limit, one nothing can start is none")
	var own_tags: Dictionary = s._with_own({s.TAG_NEXT_SPAWN_MIN: 7}, {s.ACTOR_TAG_MAX_GENERATED: 3, s.ACTOR_TAG_MAX_CONCURRENT: 2})
	check(own_tags[s.TAG_MAX_GENERATED] == 3 and own_tags[s.TAG_MAX_CONCURRENT] == 2 and own_tags[s.TAG_NEXT_SPAWN_MIN] == 7,
			"... its actor's own numbers serve where the marker has none (%s)" % [own_tags])
	check(s._groups_given({"marker": {"tags": {s.TAG_PRIMARY_GROUP: 5, s.TAG_SECONDARY_GROUP: 6}}}) == [5, 6]
			and s._groups_given({"marker": {"tags": {s.TAG_PRIMARY_GROUP: 5, s.TAG_SECONDARY_GROUP: 6}}, "primary_group": 9}) == [9, 6],
			"what a spawner puts out is of the group a script gave the spawner")
	s.next_id = maxf(s.next_id, 210.0)
	check(s._left_behind(205.0) and not s._left_behind(201.0) and not s._left_behind(s.PLAYER) and not s._left_behind(s.next_id),
			"an actor of a world the hero left is known by its id")
	s.came_as = {205.0: 206.0, 206.0: 201.0}
	check(s._now(205.0) == 201.0 and s._now(201.0) == 201.0 and s._now(207.0) == 207.0, "... and a companion who came along by the new one")
	s.came_as.clear()
	s.actors[203.0] = {"piece": null, "marker": {"position": Vector3.ZERO, "tags": {s.TAG_PRIMARY_GROUP: 5, s.TAG_SECONDARY_GROUP: 6}}, "alive": true, "deleted": false, "hosts": [], "range": ""}
	s._join_group(203.0, 5)
	s._join_group(203.0, 6)
	s.actors[204.0] = {"piece": null, "marker": {"position": Vector3.ZERO, "tags": {}}, "alive": true, "deleted": false, "hosts": [], "range": "", "spawned": true}
	s._join_group(204.0, 5)
	s.groups_dead.erase(5)
	for id: float in [206.0, 207.0]:
		s.actors[id] = {"piece": null, "marker": {"position": Vector3.ZERO, "tags": {}}, "alive": true, "deleted": false, "hosts": [], "range": "",
				"spawned": true, "name": "Foe", "hidden": id == 207.0}
		s._join_group(id, 7701)
	s._delete(206.0)
	var early: bool = s.groups_dead.has(7701)
	s._delete(207.0)
	check(not early and s.groups_dead.has(7701), "the last of a group taken away by a script is told as killed, a disabled one too")
	s.actors.erase(206.0)
	s.actors.erase(207.0)
	s.set_group(203.0, s.TAG_PRIMARY_GROUP, 9)
	check(not s.groups_dead.has(5), "a group one is taken out of lives on in the others")
	s.set_group(204.0, s.TAG_PRIMARY_GROUP, 9)
	s.by_group[5].erase(204.0)
	s._join_group(203.0, 5)
	s.actors[203.0]["primary_group"] = 5
	s.actors.erase(204.0)
	s.by_group[9].clear()
	s.set_group(203.0, s.TAG_PRIMARY_GROUP, 9)
	check(s.groups_dead.has(5) and s._still_dead(5), "... and is told killed when the last is taken out")
	s._join_group(203.0, 5)
	check(not s._still_dead(5), "... but not for a scene that looks back once another is in it")
	s.actors[203.0]["groups"].erase(5)
	s.by_group[5].clear()
	s.groups_dead.erase(5)
	check(s.actors[203.0]["groups"] == [6, 9] and s.by_group[5].is_empty() and s.by_group[9] == [203.0], "... which is of the one before no more")
	s.set_group(203.0, s.TAG_PRIMARY_GROUP, 6)
	s.set_group(203.0, s.TAG_SECONDARY_GROUP, 7)
	check(s.actors[203.0]["groups"] == [6, 7], "... but keeps one that is its other group too (%s)" % [s.actors[203.0]["groups"]])
	s.actors.erase(203.0)
	for gh: int in [5, 6, 7, 9]:
		s.by_group.erase(gh)
	s.actors[201.0]["alive"] = false
	s._leaves_groups(s.actors[201.0], Vector3.ZERO, -1.0, true)
	check(s.quests.told.is_empty(), "a spawner killed: the group stands while another lives")
	var left := []
	vm.globals.set_value("Over", func(_a: Array) -> Array:
		left.append(s.quests.told.size())
		return [])
	s.vms["Script\\Chest.scr"] = {"vm": vm, "messages": [
			{"event": s.EV_TIMED_REMAINING, "handler": "Over", "filters": [{"kind": s.FILTER_GAME_TIME, "value": 0, "text": ""}]}]}
	s.actors[202.0]["hosts"] = ["Script\\Chest.scr"]
	s.timed = {"Horde": [90000, 0, 90000, 0]}
	s._timed_tick(89999)
	check(left.is_empty() and s.quests.told.is_empty(), "a timed event: nothing at its end before its time")
	s._timed_tick(90010)
	check(left == [1] and s.quests.told == [["timed", "Horde"]], "... its quest hears of its end before the scripts (%s)" % [left])
	s.quests.told.clear()
	s.actors[202.0]["alive"] = false
	s._leaves_groups(s.actors[202.0], Vector3.ZERO, -1.0, true)
	check(s.quests.told == [["group", "Wave"]], "... and is killed with the last")
	s._leaves_groups(s.actors[202.0], Vector3.ZERO, s.PLAYER, true, false)
	check(s.quests.told.size() == 1, "... a barrel of it broken later does not tell it again")
	# a script that kills a group's last hears of it only once it has run (the Jar of Souls' lock)
	var order := []
	vm.globals.set_value("Kills", func(_a: Array) -> Array:
		s._leaves_groups(s.actors[202.0], Vector3.ZERO, -1.0, true)
		order.append("ran")
		return [])
	vm.globals.set_value("Heard", func(_a: Array) -> Array:
		order.append("heard")
		return [])
	s.vms["Script\\Chest.scr"] = {"vm": vm, "messages": [{"event": s.EV_GROUP_KILLED, "handler": "Heard", "filters": []}]}
	s._run(vm, "Kills", [202.0], "kills")
	check(order == ["ran", "heard"], "a group killed by a script is told once the script has run (%s)" % [order])
	s.free()
	_event_order_checks()
	_shrine_renew_checks()
	_lit_material_checks()


## A used shrine renews by its time, a script's only as the hero comes into a world.
## Which program draws a part, by its shader map's name, slots and colours (viewer/lit_materials.gd).
func _lit_material_checks() -> void:
	const Lit := preload("res://viewer/lit_materials.gd")
	const Main := preload("res://viewer/main.gd")
	var full := {1: "a.tex", 4: "env.tex", 5: "gloss.tex", 6: "glow.tex"}
	for name: String in ["actor_alphatest_gloss_herotint_skin", "actor_gloss_skin", "cloth_alphatest_gloss", "actor_opaque_glow_skin"]:
		check(Lit.lit_body(name, full), "a lit body with gloss or glow: " + name)
	for name: String in ["actor_alphatest_skin", "actor_additive_glow", "actor_transparent_glow_bloom", "actor_elemental_death_skin",
			"prop_opaque_gloss", "scene_opaque_gloss"]:
		check(not Lit.lit_body(name, full), "none of a lit body's gloss: " + name)
	check(not Lit.lit_body("actor_gloss_skin", {1: "a.tex"}), "no gloss map: a plain body")
	var shiny := {"specular": Color(0.4, 0.3, 0.2)}
	check(Lit.lit_scene("scene_opaque_gloss_floor", full, shiny) and Lit.lit_scene("prop_opaque_gloss", full, shiny),
			"a floor and a prop with a specular colour shine")
	check(not Lit.lit_scene("scene_opaque_gloss", full, {}) and not Lit.lit_scene("scene_opaque", full, shiny)
			and not Lit.lit_scene("scene_foliage_transparent_spec", full, shiny), "black specular, no gloss map or see-through: no shine")
	check(Lit.lit_scene("scene_opaque", {1: "a.tex"}, {"emissive": Color(0.2, 0, 0)}), "light of its own needs no gloss")
	check(Lit.two_sided("cloth_alphatest_gloss") and not Lit.two_sided("actor_gloss_skin") and not Lit.two_sided("cloth_alphatest_singlesided"), "a cape is drawn from both sides")
	var programs := {"scene_river": "water", "scene_river_transparentground_gloss_alpha_cesspools": "water", "prop_water_skin": "water",
			"scene_heaven_glow_nolighting_nofog": "water", "scene_heaven_glow_windows": "", "scene_river_scum_wrap": "scum",
			"scene_puddle_vertalpha": "puddle", "scene_transparent_5_layer": "fall", "scene_transparent_5_layer_ground": "fall",
			"scene_transparent": "", "scene_fogplanes_sky": "mist", "scene_interactive_diff_scroll_fogplanes_vertalpha": "mist",
			"scene_opaque_floor": "", "scene_snowstorm": "clouds", "scene_crater_st_smokesheet": "clouds"}
	for name: String in programs:
		check(Main._water_program(name) == programs[name], "the water's program of " + name)
	check(Main._water_program("prop_opaque", "Textures\\WaterTrough_NM_PT.tex") == "water"
			and Main._water_program("prop_opaque", "Textures\\Water_A_diff.tex") == "", "water known by its normal map")
	var half := Main._water_tint({"ambient": Color(0.2, 0.4, 0.0), "diffuse": Color(1, 1, 1)})
	check(half.is_equal_approx(Vector3(0.6, 0.7, 0.5)) and Main._water_tint({}) == Vector3.ONE, "a water's own colour: " + str(half))
	const Curves := preload("res://viewer/light_curves.gd")
	check(is_equal_approx(Curves.specular_of(Color(0.2, 0.5, 0.1), 2.0), 1.0) and Curves.specular_of(Color.WHITE, 0.0) == 0.0
			and Curves.specular_of(null, 1.0) == 0.0, "a light's highlight goes by its own specular colour and intensity")
	var codes := {}
	for made: Shader in Lit.all_shaders():
		codes[made.code] = true
	check(codes.size() == Lit.all_shaders().size(), "each variant of the lit shaders is one of its own")


func _shrine_renew_checks() -> void:
	var s: Node = load("res://viewer/shrines.gd").new()
	var now := float(s._now())
	s.spent = {"past": {"until": now - 1.0, "piece": null}, "soon": {"until": now + 100.0, "piece": null},
			"script": {"until": INF, "piece": null}}
	s._process(0.0)
	check(s.spent.keys() == ["soon", "script"], "a used shrine renews once its time has come (%s)" % [s.spent.keys()])
	s.new_world()
	check(s.spent.keys() == ["soon"], "coming into a world frees only a script's shrine (%s)" % [s.spent.keys()])
	s.new_game()
	check(s.spent.is_empty(), "a new game's shrines are fresh")
	s.free()


## A user event is told to the scripts, then to the quests; who begins to wait for it meanwhile waits on.
func _event_order_checks() -> void:
	var of_quests := GDScript.new()
	of_quests.source_code = "extends RefCounted\nvar told := []\nfunc happened(kind: String, name: String) -> void: told.append(\"quests \" + kind + name)\n"
	of_quests.reload()
	var of_scripts := GDScript.new()
	of_scripts.source_code = "\n".join(["extends \"res://viewer/scripting.gd\"",
			"var sent := []",
			"func tell(_e: int, p: Array, _also := Callable(), _only: Array = []) -> void:",
			"	sent = p",
			"	quests.get(\"told\").append(\"scripts\")",
			"	threads.append({\"wait\": \"event|x\", \"until\": 5})"]) + "\n"
	of_scripts.reload()
	var s: Node = of_scripts.new()
	s.quests = of_quests.new()
	s.threads.append({"wait": "event|x", "until": 5})
	s.user_event("X")
	check(s.quests.told == ["scripts", "quests eventX"], "an event is told to the scripts, then to the quests (%s)" % [s.quests.told])
	check(int(s.threads[0]["until"]) == 0 and int(s.threads[1]["until"]) == 5, "who waited for it goes on, who begins to wait does not")
	s.user_event("X", 1.0, [1.0], 3.0)
	check(s.sent == ["X", 1.0, 3.0], "a user event brings its sender's number to the handlers (%s)" % [s.sent])
	check(s.quests.told.back() == "scripts", "an event sent to one actor is not told to the quests")
	s.free()


## What stands in a passage: a chest never closes it, a prop's mesh takes only the ground it stands on.
func _blocking_checks() -> void:
	var parts := WalkMap.new()  # a big area, one with a waypoint, one with nothing
	for x in 20:
		if x != 10 and x != 14:
			parts.heights[Vector2i(x, 0)] = 0.0
	parts._label_areas()
	var ids := [parts.component[Vector2i(0, 0)], parts.component[Vector2i(12, 0)], parts.component[Vector2i(18, 0)]]
	var got := parts.areas_reached([parts.centre_of(Vector2i(12, 0))], 2)
	check(got.has(ids[0]) and got.has(ids[1]) and not got.has(ids[2]), "monsters stand in every area a hero gets to (%s of %s)" % [got, ids])
	var edge := parts.centre_of(Vector2i(9, 0))
	check(parts.cell_of(parts.beside(edge, Vector3(2.0 * parts.square, 0, 0))) == Vector2i(9, 0)
			and parts.cell_of(parts.beside(edge, Vector3(-3.0 * parts.square, 0, 0))) == Vector2i(6, 0),
			"a pack's member stands on its pack's ground, not across the wall")
	var map := WalkMap.new()
	for x in 20:
		for y in 3:
			map.heights[Vector2i(x, y)] = 0.0
	check(map.cuts([Vector2i(9, 0), Vector2i(9, 1), Vector2i(9, 2)]), "squares across a passage part it")
	var marked := WalkMap.new()
	marked.mark_spawnable([[Transform3D.IDENTITY, {"width": 4, "height": 1, "square": 2.5,
			"flags": PackedInt32Array([1, 1 | 1 << 3, 1 | 2 << 3 | 1 << 6, 3 << 3])}]])
	check(marked.area_slots == {Vector2i(1, 0): 1, Vector2i(2, 0): 2} and marked.spawn_slots == {Vector2i(0, 0): 0, Vector2i(1, 0): 1},
			"a square's level area slot, where no monster may appear too")
	check(not map.cuts([Vector2i(9, 0), Vector2i(9, 1)]), "one free beside them does not")
	check(map.cuts([Vector2i(9, 0), Vector2i(9, 1)], {Vector2i(9, 2): true}), "unless another stands there")
	check(not map.cuts([Vector2i(0, 0), Vector2i(1, 1), Vector2i(0, 2)]), "a pocket at the end is no way")
	var wall := WalkMap.mesh_points(PackedVector3Array([Vector3(0, 0, 0), Vector3(5, 0, 0), Vector3(5, 0, 4)]))
	var under := map.mesh_footprint(Transform3D(Basis.IDENTITY, Vector3(10.5, 3.0, 0)), wall)
	check(under.has(Vector2i(5, 1)) and not under.has(Vector2i(5, 0)) and not under.has(Vector2i(5, 2)), "a mesh's own squares")
	check(map.mesh_footprint(Transform3D(Basis.IDENTITY, Vector3(10.5, 3.0, 8)), wall).is_empty(), "walked under when high")
	var shell := PackedVector3Array([Vector3(8, -1, 0), Vector3(16, -1, 0), Vector3(8, 9, 0),  # its floor
			Vector3(10.5, 3, 0), Vector3(15, 3, 0), Vector3(15, 3, 4)])  # and a wall
	var squares: Array[Vector2i] = []
	for x in range(4, 7):
		for y in 3:
			squares.append(Vector2i(x, y))
	var stands := map.shown_footprint(Transform3D.IDENTITY, shell, squares)
	check(stands.has(Vector2i(5, 1)) and not stands.any(func(k: Vector2i) -> bool: return k.y != 1), "a shell stands with its walls, not its floor")
	var kerb := WalkMap.mesh_points(PackedVector3Array([Vector3(0, 0, 0), Vector3(5, 0, 0), Vector3(5, 0, 1)]))
	var low := Transform3D(Basis.IDENTITY, Vector3(10.5, 3.0, 0))
	check(map.mesh_footprint(low, kerb).is_empty() and not map.mesh_footprint(low, kerb, -6.0).is_empty(), "a low one's own ground")
	var whole := true
	for n in 8:  # a wall blown up eightfold: no square of it missed
		whole = whole and map.mesh_footprint(Transform3D(Basis.IDENTITY.scaled(Vector3(8, 8, 8)), Vector3(1, 3, 0)),
				WalkMap.mesh_points(PackedVector3Array([Vector3(0, 0, 0), Vector3(5, 0, 0), Vector3(5, 0, 4), Vector3(0, 0, 0), Vector3(5, 0, 4), Vector3(0, 0, 4)]), 0.125)).has(Vector2i(n + 1, 1))
	check(whole, "a big one has no holes")
	var MainS := preload("res://viewer/main.gd")
	var led: Dictionary = MainS.led_from(MainS.led_from({}, "Town", "Crypt"), "Crypt", "Deeper")
	led = MainS.led_from(led, "Deeper", "Crypt")
	check(led["Crypt"] == "Town" and led["Deeper"] == "Crypt", "back up from below, the way out still leads out")
	var struck: Dictionary = MainS.payload_blow({"poison": 100.0, "cold": 10.0}, {"scalar": 0.25, "parts": {"poison": [30.0, 4.0]}}, false)
	check(is_equal_approx(struck["poison"], 57.0) and is_equal_approx(struck["cold"], 2.5), "a payload's share of the blow, its own element on top")
	check((MainS.payload_blow({"fire": 9.0}, {"scalar": 0.0, "parts": {}}) as Dictionary).is_empty(), "a scalar of 0 leaves nothing")
	_blend_checks(MainS)


## An animation taken out in the middle of a blend: nothing goes on playing it, and one of another
## library plays on.
func _blend_checks(MainS: GDScript) -> void:
	var player := AnimationPlayer.new()
	root.add_child(player)
	for of: String in ["", "act"]:
		var lib := AnimationLibrary.new()
		for n: String in ["idle", "walk"]:
			var a := Animation.new()
			a.length = 2.0
			a.loop_mode = Animation.LOOP_LINEAR
			lib.add_animation(n, a)
		player.add_animation_library(of, lib)
	player.play(&"walk")
	player.play(&"idle", 0.5)
	MainS._end_blends(player)
	check(not player.is_playing(), "its own library's animation ends before that is taken out")
	player.play(&"act/walk", 0.5, 1.5)
	player.seek(0.75, true)
	MainS._end_blends(player)
	check(player.is_playing() and String(player.current_animation) == "act/walk" and is_equal_approx(player.current_animation_position, 0.75)
			and is_equal_approx(player.get_playing_speed(), 1.5), "another library's plays on where it was, at its speed")
	MainS._end_blends(player, "act")
	check(not player.is_playing(), "unless it is that one's")
	player.free()


func _finish() -> void:
	print("%d checks, %d failed" % [checks, failures])
	quit(1 if failures > 0 else 0)
