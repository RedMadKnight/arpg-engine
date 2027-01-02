## The overlays the game lays over a creature's materials (braki 322): one at a time, also on what it carries.
## Its state, looked at again as it changes, only while it lives: frozen, else chilled, else poisoned; a
## critical hit's blood when it wears no state; an elemental death's char, frost, shock and so on, which stays on
## the body. A state's end fades by the appearance's own times. The textures and their tiling are the
## material's own (texture slots 26 to 38). `material_overlay` holds this and whatever lies over it (the hit
## flash, the pointer's glow, the hero's silhouette: `put`). Ours: the projection taken in the model's space.
## Not done: zombified (Buff_Visual_Effect 27: no power's script gives it); sand and stoned nothing in the game starts.
## Beside them the effects its actor names for a state (_effects): burning, poisoned, frozen, and its rank's own.
extends Node

const SHADER := preload("res://viewer/skin_overlay.gdshader")
const ARCANE := 1
const FIRE := 2
const LIGHTNING := 3
const COLD := 4
const POISON := 5
const PLAGUE := 6
const BLOOD := 9
const STONED := 10
const CHILLED := 11
const FROZEN := 12
const POISONED := 13
const DEATHS := {"arcane": ARCANE, "fire": FIRE, "lightning": LIGHTNING, "cold": COLD, "poison": POISON, "plague": PLAGUE}
const FIRST_SLOT := 25        # a kind's texture slot is this and the kind
const TICKS := 60.0
const OVER_SKIN := 1          # the priority over a see-through skin
const TAG_BURNING := 0x120E7   # the actor's effect groups while such a damage over time runs on it
const TAG_POISONED := 0x12021
const TAG_ICE := 0x121DD      # while it is frozen
const TAG_RARITY := 0x12130   # a champion's, rare's, minion's, unique's or boss's, from its coming to its death
const LOOK_EVERY := 0.1       # seconds between looks at the states (ours)
const SILHOUETTE := preload("res://viewer/silhouette.gdshader")

var main: Node = null
var worn := {}                # piece -> {"kind", "meshes", "until": the fade's end (0: held), "long"}
var watched := {}             # piece -> true: may have a state
var effects := {}             # piece -> {tag: its effect group's handle}
var next_look := 0.0
var times := {}               # actor -> _times
static var skins := {}        # texture, tiling, axis and cut-out -> material
static var pairs := {}        # skin and what lies over it -> material


## What lies over a mesh's skin (null: nothing): its overlay is made again.
static func put(mi: MeshInstance3D, top: Material) -> void:
	mi.set_meta("over", top)
	_wear(mi)


static func over(mi: MeshInstance3D) -> Material:
	return mi.get_meta("over") if mi.has_meta("over") else null


static func _wear(mi: MeshInstance3D) -> void:
	var skin: ShaderMaterial = mi.get_meta("skin") if mi.has_meta("skin") else null
	var top := over(mi)
	if top is ShaderMaterial and (top as ShaderMaterial).shader == SILHOUETTE:  # one per part: its own next pass
		top.next_pass = skin
		mi.material_overlay = top
	elif skin == null or top == null:
		if top != null and _blended(mi):
			_raise(top, OVER_SKIN + 1)
		mi.material_overlay = skin if top == null else top
	else:
		var key := [skin.get_instance_id(), top.get_instance_id()]
		if not pairs.has(key):
			var both: ShaderMaterial = skin.duplicate()
			both.next_pass = top
			if both.render_priority > 0:
				_raise(top, both.render_priority + 1)
			pairs[key] = both
		mi.material_overlay = pairs[key]


## A material and its next passes drawn at `least` and later, each after the one before.
static func _raise(top: Material, least: int) -> void:
	while top != null:
		top.render_priority = maxi(top.render_priority, least)
		least = top.render_priority + 1
		top = top.next_pass


## Whether a mesh's own material is drawn among the see-through ones, where the order of two at one place is
## not kept: what lies over it must then come later by its priority.
static func _blended(mi: MeshInstance3D) -> bool:
	var own: Material = mi.get_surface_override_material(0) if mi.get_surface_override_material_count() > 0 else null
	if own == null and mi.mesh != null and mi.mesh.get_surface_count() > 0:
		own = mi.mesh.surface_get_material(0)
	if own != null and own.has_meta("lit"):
		return bool(own.get_meta("see_through"))
	return own is BaseMaterial3D and (own as BaseMaterial3D).transparency in [BaseMaterial3D.TRANSPARENCY_ALPHA,
			BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS]


## A new world: the materials kept for the old one go.
func clear() -> void:
	for piece: Variant in worn.keys():
		if is_instance_valid(piece):
			_off(piece)
	worn.clear()
	times.clear()
	watched.clear()
	effects.clear()  # (their nodes went with the world)
	skins.clear()
	pairs.clear()


func watch(piece: Node3D) -> void:
	watched[piece] = true
	next_look = 0.0


## An elemental death: stays on the body.
func died(piece: Node3D, kind: String) -> void:
	watched.erase(piece)
	_show(piece, [])
	if DEATHS.has(kind):
		_lay(piece, int(DEATHS[kind]))
	elif worn.has(piece):
		_off(piece)


## A critical hit's blood, unless a state shows: drying from the moment it lands.
func blood(piece: Node3D) -> void:
	if worn.has(piece) and int(worn[piece]["kind"]) != BLOOD or state_of(piece) != 0:
		return
	if not worn.has(piece):
		_lay(piece, BLOOD)
	if worn.has(piece):
		_fade(piece)


## The state shown on a piece now (0: none).
func state_of(piece: Node3D) -> int:
	var now: float = main.call("_now")
	var hero: bool = piece == main.get("walker")
	if hero and bool(main.get("hero_dead")) or not hero and bool(piece.get_meta("dead", false)):
		return 0
	var until := func(of: String) -> bool:
		return (float(main.get("hero_" + of)) if hero else float(piece.get_meta(of, -INF))) > now
	if until.call("frozen_until") and until.call("stunned_until"):  # (a cleansing ends the control itself)
		return FROZEN
	if until.call("chilled_until") and until.call("chill_until"):
		return CHILLED
	var dots: Dictionary = main.get("hero_dots") if hero else piece.get_meta("dots", {})
	for power: Variant in dots:
		for d: Dictionary in dots[power]:
			if String(d["kind"]) == "poison" and float(d["until"]) > now:
				return POISONED
	return 0


## The effect tags of the states a piece is in now.
func _states(piece: Node3D) -> Array:
	var now: float = main.call("_now")
	var hero: bool = piece == main.get("walker")
	if hero and bool(main.get("hero_dead")) or not hero and bool(piece.get_meta("dead", false)):
		return []
	var out := []
	if state_of(piece) == FROZEN:
		out.append(TAG_ICE)
	var dots: Dictionary = main.get("hero_dots") if hero else piece.get_meta("dots", {})
	for power: Variant in dots:
		for d: Dictionary in dots[power]:
			var tag: int = {"fire": TAG_BURNING, "poison": TAG_POISONED}.get(String(d["kind"]), 0)
			if tag != 0 and float(d["until"]) > now and tag not in out:
				out.append(tag)
	if piece.has_meta("rarity"):
		out.append(TAG_RARITY)
	return out


## A monster of a rank came: its actor's effect for that, if it names one.
func ranked(piece: Node3D) -> void:
	if not _group(piece, TAG_RARITY).is_empty():
		piece.set_meta("rarity", true)
		watch(piece)


func _group(piece: Node3D, tag: int) -> String:
	var g: Object = main.call("_native_game")
	var actor := String(piece.get_meta("actor", "")) if piece != main.get("walker") else String(main.get("player_choice"))
	if g == null or actor.is_empty() or not g.call("has", actor):
		return ""
	var handle := int(((g.call("actor_info", actor) as Dictionary).get("sno_tags", {}) as Dictionary).get(tag, -1))
	return String(main.get("effect_groups").call("_group_name", g, handle)) if handle > 0 else ""


## The effects of `tags` on a piece, one of each: those begun put on, those over taken off.
func _show(piece: Node3D, tags: Array) -> void:
	var mine: Dictionary = effects.get(piece, {})
	if mine.is_empty() and tags.is_empty():
		return
	var groups: Object = main.get("effect_groups")
	for tag: int in mine.keys():
		if tag not in tags:
			if int(mine[tag]) > 0:
				groups.call("remove", int(mine[tag]))
			mine.erase(tag)
	for tag: int in tags:
		if not mine.has(tag):
			var group := _group(piece, tag)
			mine[tag] = int(groups.call("play_held", group, piece, piece.position)) if not group.is_empty() else 0
	if mine.is_empty():
		effects.erase(piece)
	else:
		effects[piece] = mine


func _process(_delta: float) -> void:
	if main == null or watched.is_empty() and worn.is_empty():
		return
	var now: float = main.call("_now")
	for piece: Variant in worn.keys():
		if not is_instance_valid(piece):
			worn.erase(piece)
		elif float(worn[piece]["until"]) > 0.0:
			var left := (float(worn[piece]["until"]) - now) / float(worn[piece]["long"])
			if left <= 0.0:
				_off(piece)
			else:
				_share(piece, sqrt(left))  # slow at first, quick at the end
	if now < next_look:
		return
	next_look = now + LOOK_EVERY
	for piece: Variant in watched.keys():
		if not is_instance_valid(piece):
			watched.erase(piece)
			effects.erase(piece)
			continue
		var kind := state_of(piece)
		var states := _states(piece)
		if not piece.has_meta("far") and (piece as Node3D).is_inside_tree():
			_show(piece, states)
		var is_worn: Dictionary = worn.get(piece, {})
		if kind == 0:
			if states.is_empty():
				watched.erase(piece)
			if not is_worn.is_empty() and int(is_worn["kind"]) != BLOOD and float(is_worn["until"]) <= 0.0:
				_fade(piece)
		elif piece.has_meta("far"):
			continue  # its model is not there yet
		elif is_worn.is_empty() or int(is_worn["kind"]) != kind or float(is_worn["until"]) > 0.0:
			_lay(piece, kind)


func _fade(piece: Node3D) -> void:
	var mine: Dictionary = worn[piece]
	var long := float((_times(piece)["fades"] as Dictionary).get(int(mine["kind"]), 0)) / TICKS
	if long <= 0.0:
		_off(piece)
		return
	mine["long"] = long
	mine["until"] = float(main.call("_now")) + long


func _share(piece: Node3D, share: float) -> void:
	for mi: Variant in worn[piece]["meshes"]:
		if is_instance_valid(mi):
			(mi as MeshInstance3D).set_instance_shader_parameter("skin_share", share)


func _off(piece: Node3D) -> void:
	for mi: Variant in (worn[piece] as Dictionary)["meshes"]:
		if is_instance_valid(mi):
			(mi as MeshInstance3D).remove_meta("skin")
			_wear(mi)
	worn.erase(piece)


func _lay(piece: Node3D, kind: int) -> void:
	if worn.has(piece):
		_off(piece)
	var axis := int(_times(piece)["axis"])
	var meshes := []
	for mi: MeshInstance3D in piece.find_children("*", "MeshInstance3D", true, false):
		var skin := _skin(mi, kind, axis) if not mi.has_meta("no_fx") else null
		if skin == null:
			continue
		mi.set_meta("skin", skin)
		mi.set_instance_shader_parameter("skin_share", 1.0)
		_wear(mi)
		meshes.append(mi)
	if not meshes.is_empty() or not piece.has_meta("far"):  # (kept with no mesh too: not tried again and again)
		worn[piece] = {"kind": kind, "meshes": meshes, "until": 0.0, "long": 1.0}


## The overlay of a mesh for a kind, from its material's own slot; null when it has none or is a glow.
func _skin(mi: MeshInstance3D, kind: int, axis: int) -> ShaderMaterial:
	var slots: Dictionary = mi.get_meta("slots") if mi.has_meta("slots") else {}
	var file := String(slots.get(FIRST_SLOT + kind, ""))
	if file.is_empty() or file.to_lower().ends_with("solid_none.tex") or mi.mesh == null \
			or mi.mesh.get_surface_count() == 0:
		return null
	var made: Material = mi.get_surface_override_material(0)
	if made is ShaderMaterial and not made.has_meta("lit") and (made.has_meta("glow") or made.has_meta("fx_layers")):
		return null
	var tiles: Vector2 = (mi.get_meta("tiling") if mi.has_meta("tiling") else {}).get(FIRST_SLOT + kind, Vector2.ONE)
	var cut: Texture2D = null
	if made is BaseMaterial3D and (made as BaseMaterial3D).transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
		cut = (made as BaseMaterial3D).albedo_texture
	elif made != null and made.has_meta("lit") and bool(made.get_meta("see_through")):
		cut = (made as ShaderMaterial).get_shader_parameter("albedo_tex")
	var blended := _blended(mi)
	var key := [file, tiles, axis, cut.get_instance_id() if cut != null else 0, blended]
	if not skins.has(key):
		var texture: Texture2D = main.call("_cached_texture", main.call("_native_game"), file)
		if texture == null:
			return null
		var m := ShaderMaterial.new()
		m.shader = SHADER
		m.set_shader_parameter("skin_tex", texture)
		m.set_shader_parameter("tiles", tiles)
		m.set_shader_parameter("axis", axis)
		m.render_priority = OVER_SKIN if blended else 0
		m.set_shader_parameter("cut", cut != null)
		if cut != null:
			m.set_shader_parameter("cut_tex", cut)
		skins[key] = m
	return skins[key]


## The projection axis and the fade-out ticks of a piece's appearance (appearance_info "overlays").
func _times(piece: Node3D) -> Dictionary:
	var actor := String(piece.get_meta("actor", ""))
	if not times.has(actor):
		times[actor] = _read_times(actor)
	return times[actor]


func _read_times(actor: String) -> Dictionary:
	var fades := {BLOOD: 480, STONED: 30, CHILLED: 30, FROZEN: 30, POISONED: 30}  # what nearly every one has
	var g: Object = main.call("_native_game")
	if g == null:
		return {"axis": 0, "fades": fades}
	var app := String((g.call("actor_info", actor) as Dictionary).get("appearance", "")) if not actor.is_empty() else ""
	var o: PackedInt32Array = g.call("overlay_times", app) if not app.is_empty() else PackedInt32Array()
	if o.size() < 6:
		return {"axis": 0, "fades": fades}
	return {"axis": o[0], "fades": {BLOOD: o[1], STONED: o[2], CHILLED: o[3], FROZEN: o[4], POISONED: o[5]}}
