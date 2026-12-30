## The player's banner: its shapes, patterns, sigils, accents, dyes and placements from the globals
## (GlobalDefinition's tBannerParams), which of them are open (the first ones of each kind, the rest by the
## achievements that give them), what the account chose, and the cloth drawn so (Player_Banner.app on its base and
## pole; banner.gdshader).
## Ours: the banner a new account starts with; the other three players' banners are not shown (one player).
extends RefCounted

const UiDialogLib := preload("res://viewer/ui_dialog.gd")
const SHADER := preload("res://viewer/banner.gdshader")
const FILE := "Globals\\globals.glo"
const HEAD := 16  # the file's own header
const CLOTH := "Appearance\\Player_Banner.app"
const GROUP := &"banner_cloth"
# kind -> [where its rows are held, where the number open from the start, its names]
const TEXTURES := {"shape": [160, 168, "BannerShapes"], "pattern": [184, 192, "BannerPatterns"], "sigil": [208, 232, "BannerSigils"],
		"variant": [224, 232, "BannerSigils"], "accent": [248, 256, "BannerAccents"]}
const TEXTURE_ROW := 16
const COLOURS := [272, 84]
const PLACES := [288, 68]
const BASES := 304
const POLES := 336
const EPICS := [368, 148]
const FIRST := {"shape": 0, "pattern": 1, "sigil": 0, "variant": 0, "accent": 0, "place": 0,
		"shape_dye": 5, "pattern_dye": 8, "sigil_dye": 0}
const DYES := {"shape_dye": "shape", "pattern_dye": "pattern", "sigil_dye": "sigil"}
const G_ACTOR := 1
const G_TEXTURE := 44

var main: Node = null
var parts := {}          # kind (a dye: "dye", a placement: "place") -> [{"icon", "name", ...}]
var open_from := {}      # kind -> how many are open from the start
var stands: Array = []   # the actors of the base and the pole
var epics := {}          # a shape's texture (small letters) -> its own [base, pole]
var by_texture := {}     # texture (small letters) -> [kind, which]
var gives := {}          # texture (small letters) -> the achievements that give it
var material: ShaderMaterial = null
var tried := false
var read_from: Object = null


func read(g: Object) -> bool:
	if not is_same(g, read_from):  # another game folder's
		read_from = g
		tried = false
		for d: Dictionary in [parts, open_from, epics, by_texture, gives]:
			d.clear()
		stands.clear()
	if tried or g == null or not bool(g.call("has", FILE)):
		return not parts.is_empty()
	tried = true
	var b: PackedByteArray = (g.call("read", FILE) as PackedByteArray).slice(HEAD)
	if b.size() < 400:
		return false
	for kind: String in TEXTURES:
		var of: Array = TEXTURES[kind]
		open_from[kind] = b.decode_s32(of[1])
		var list: Array = []
		for at: int in _rows(b, of[0], TEXTURE_ROW):
			var texture := String(g.call("sno_name", G_TEXTURE, b.decode_s32(at))).get_file().get_basename()
			by_texture[texture.to_lower()] = [kind, list.size()]
			list.append({"texture": texture, "icon": b.decode_u32(at + 4), "name": _named(g, of[2], b.decode_u32(at + 8))})
		parts[kind] = list
	parts["dye"] = _rows(b, COLOURS[0], COLOURS[1]).map(func(at: int) -> Dictionary:
		return {"light": _colour(b, at), "dark": _colour(b, at + 4), "icon": b.decode_u32(at + 72),
				"name": UiDialogLib.text_of_key("BannerColors:" + b.slice(at + 8, at + 72).get_string_from_ascii())})
	parts["place"] = _rows(b, PLACES[0], PLACES[1]).map(func(at: int) -> Dictionary:
		var name := b.slice(at, at + 64).get_string_from_ascii()
		return {"look": int(g.call("hash33", name.to_lower())), "icon": b.decode_u32(at + 64),
				"name": UiDialogLib.text_of_key("BannerSigilPlacements:" + name)})
	for of: int in [BASES, POLES]:
		var first := _rows(b, of, 4)
		stands.append(_actor(g, b.decode_s32(first[0])) if not first.is_empty() else "")
	for at: int in _rows(b, EPICS[0], EPICS[1]):
		var shape := String(g.call("sno_name", G_TEXTURE, b.decode_s32(at))).get_file().get_basename()
		epics[shape.to_lower()] = [_actor(g, b.decode_s32(at + 4)), _actor(g, b.decode_s32(at + 8))]
	if parts.values().any(func(list: Array) -> bool: return list.is_empty()):  # not the layout known
		parts.clear()
	return not parts.is_empty()


static func _rows(b: PackedByteArray, held: int, size: int) -> Array:
	var from := b.decode_s32(held)
	var long := b.decode_s32(held + 4)
	return range(from, from + long, size) if from > 0 and long > 0 and from + long <= b.size() else []


static func _colour(b: PackedByteArray, at: int) -> Color:
	return Color8(b[at], b[at + 1], b[at + 2])


static func _actor(g: Object, sno: int) -> String:
	var name := String(g.call("sno_name", G_ACTOR, sno))
	return "" if name.is_empty() else "Actor" + char(92) + name.get_file().get_basename() + ".acr"


static func _named(g: Object, list: String, key: int) -> String:
	return String((g.call("string_list", "StringList" + char(92) + list + ".stl|" + UiDialogLib.locale) as Dictionary).get(key, ""))


## A word of the banner's window, by its label's number.
func word(label: int) -> String:
	return _named(main.call("_native_game"), "Bnet_BannerCustomization", label)


# --- what is chosen and what may be ---

func chosen() -> Dictionary:
	var c: Dictionary = main.stash_panel.call("partition", false)["crafters"] if main.get("stash_panel") != null and main.get("loot") != null else {}
	if not c.get("banner") is Dictionary:
		c["banner"] = FIRST.duplicate()
	var own: Dictionary = c["banner"]
	for k: String in FIRST:
		var top := (parts[rows_of(k)] as Array).size() - 1 if k != "variant" else 1
		own[k] = clampi(int(own.get(k, FIRST[k])), 0, maxi(top, 0))
	return own


## The rows a choice is made from.
static func rows_of(kind: String) -> String:
	return "dye" if DYES.has(kind) else kind


## The achievements that give a part.
func givers(kind: String, i: int) -> Array:
	if gives.is_empty() and main.get("achievements") != null and main.achievements.is_read:
		for id: int in main.achievements.feats:
			var rewards: Dictionary = main.achievements.feats[id]["rewards"]
			for k: String in rewards:
				if k.begins_with("Reward Banner"):
					var name := String(rewards[k]).to_lower()
					if not gives.has(name):
						gives[name] = []
					(gives[name] as Array).append(id)
	return gives.get(String((parts[rows_of(kind)][i] as Dictionary).get("texture", "")).to_lower(), [])


func is_open(kind: String, i: int) -> bool:
	return not open_from.has(kind) or i < int(open_from[kind]) or givers(kind, i).any(main.achievements.earned)


func choose(kind: String, i: int) -> void:
	if not is_open(kind, i):
		return
	var own := chosen()
	if kind == "sigil" and int(own["sigil"]) == i:  # chosen again: its other form
		own["variant"] = 1 - int(own["variant"])
	elif kind == "sigil":
		own["variant"] = 0
	own[kind] = i
	main.stash_panel.call("save_stash")
	paint()
	for n: Node in main.get_tree().get_nodes_in_group(GROUP):
		_lay(n as Node3D)
	for key: String in main.world_pieces.keys():  # and what later ones are copied from
		var kept: Variant = main.world_pieces[key]
		if is_instance_valid(kept) and (kept as Node).is_in_group(GROUP):
			_lay(kept as Node3D)
			main.world_packs.erase(key)


## The picture of a part an achievement gives.
func picture_of(texture: String) -> Texture2D:
	var at: Array = by_texture.get(texture.to_lower(), [])
	return UiDialogLib.frame_of(int(parts[at[0]][at[1]]["icon"])) if not at.is_empty() else null


# --- the cloth ---

func paint() -> void:
	if material == null:
		material = ShaderMaterial.new()
		material.shader = SHADER
	var own := chosen()
	var g: Object = main.call("_native_game")
	for k: String in ["shape", "pattern", "sigil", "accent"]:
		var from := "variant" if k == "sigil" and int(own["variant"]) == 1 else k
		var i := int(own[k])
		if i < (parts[from] as Array).size():
			material.set_shader_parameter(k, main.call("_cached_texture", g, "Textures" + char(92) + String(parts[from][i]["texture"]) + ".tex"))
	for k: String in DYES:
		var dye: Dictionary = parts["dye"][int(own[k])]
		material.set_shader_parameter(String(DYES[k]) + "_light", dye["light"])
		material.set_shader_parameter(String(DYES[k]) + "_dark", dye["dark"])


## A piece made of the banner's cloth (`actor`: whose), dressed: its material, its base and pole.
func dress(piece: Node3D, actor: String) -> void:
	if not read(main.call("_native_game")):
		return
	paint()
	piece.set_meta("banner_shown", not [2, 3, 4, 5, 6, 7, 8].any(func(n: int) -> bool: return actor.contains("Player_%d" % n)))
	piece.add_to_group(GROUP, true)
	for mi: MeshInstance3D in piece.find_children("subobject_*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			mi.set_surface_override_material(s, material)
	_lay(piece)


## The mesh of the placement chosen shown (each lays the sigils out by its own second UV), the shape's stand under it.
func _lay(piece: Node3D) -> void:
	var g: Object = main.call("_native_game")
	var own := chosen()
	var shown := bool(piece.get_meta("banner_shown", true))
	var info: Dictionary = g.call("appearance_info", CLOTH)
	var look := (info.get("looks", []) as Array).find(int(parts["place"][int(own["place"])]["look"]))
	for part: Dictionary in info.get("parts", []):
		for mi: Node in piece.find_children(String(part["node"]), "MeshInstance3D", true, false):
			(mi as MeshInstance3D).visible = shown and look >= 0 and int(part["drawn"][look]) != 0
	var old := piece.get_node_or_null("Stand")
	if old != null:
		piece.remove_child(old)
		old.queue_free()
	if not shown:
		return
	var stand := Node3D.new()
	stand.name = "Stand"
	piece.add_child(stand)
	for actor: String in epics.get(String(parts["shape"][int(own["shape"])]["texture"]).to_lower(), stands):
		if actor.is_empty() or not bool(g.call("has", actor)):
			continue
		var of: Dictionary = g.call("actor_info", actor)
		var made: Node3D = main.call("_world_piece", g, String(of.get("appearance", "")), of.get("looks", []), actor)
		if made != null:
			stand.add_child(made)
