class_name Outfit
extends RefCounted
## Which parts of an appearance are drawn, and with which look.
##
## An appearance holds every variant of a character at once. d3sno 0.29 and later write, per mesh
## node, `extras.d3sno_part` (body slot, armour component, hair style), and per appearance a JSON
## with its looks and, per material and look, whether the material is drawn and its textures.
##
## The rules (from the export's description of these fields):
## - a part with `is_slot` is drawn only when its `component` is the one chosen for its `slot`;
## - a hair part is drawn only when its `hair_style` is the chosen hair style;
## - any part is drawn only when its material is visible in the chosen look.
## An export without these fields gives no choices, and every part stays drawn.

const SLOT_NAMES := {2: "Torso", 5: "Arms", 7: "Feet", 9: "Legs"}
const COMPONENT_NAMES := {0: "Naked", 1: "Light A", 2: "Light B", 3: "Medium A", 4: "Medium B", 5: "Heavy A", 6: "Heavy B"}
## Hair styles only: the helmet itself is a separate actor the game attaches (not in this mesh),
## so styles 1 and 2 show the hair as it is cut under a helmet (style 1 may be almost nothing).
const HAIR_NAMES := {0: "Full hair", 1: "Under helmet 1", 2: "Under helmet 2"}

var parts: Array = []          # per mesh node, in file order: {name, part (Dictionary or {}), material_hash}
var looks: Array = []          # [{index, hash}]
var materials: Dictionary = {} # material hash -> Array of per-look {visible, textures}
var slots: Dictionary = {}     # slot -> sorted Array of components
var hair_styles: Array = []    # sorted

var slot_choice: Dictionary = {}  # slot -> component
var hair_choice := -1
var look_choice := 0
var slot_look: Dictionary = {}    # slot -> look index, where the worn item has its own (wear)


## `nodes`: the glb JSON's nodes with a mesh, in file order. `app_json`: the appearance JSON, or null.
func setup(nodes: Array, app_json: Variant) -> void:
	parts.clear()
	slots.clear()
	hair_styles.clear()
	for node: Dictionary in nodes:
		var extras: Dictionary = node.get("extras", {}) if node.get("extras") is Dictionary else {}
		var part: Dictionary = extras.get("d3sno_part", {}) if extras.get("d3sno_part") is Dictionary else {}
		parts.append({"name": String(node.get("name", "")), "part": part,
				"material_hash": int(part.get("material_hash", -1))})
		if part.get("is_slot", false):
			var slot := int(part.get("slot", 0))
			if not slots.has(slot):
				slots[slot] = []
			var component := int(part.get("component", 0))
			if not component in slots[slot]:
				slots[slot].append(component)
		if part.get("hair", false):
			var style := int(part.get("hair_style", 0))
			if not style in hair_styles:
				hair_styles.append(style)
	for slot: int in slots:
		slots[slot].sort()
	hair_styles.sort()
	looks = []
	materials = {}
	if app_json is Dictionary:
		looks = app_json.get("looks", [])
		for m: Dictionary in app_json.get("materials", []):
			materials[int(m.get("hash", -1))] = m.get("looks", [])
	reset()


## The game's look with nothing equipped: naked in every slot that has a naked part (else the
## lowest component), the lowest hair style, and the given look (index into `looks`).
func reset(look := 0) -> void:
	slot_choice.clear()
	slot_look.clear()
	for slot: int in slots:
		slot_choice[slot] = 0 if 0 in slots[slot] else slots[slot][0]
	hair_choice = hair_styles[0] if not hair_styles.is_empty() else -1
	look_choice = clampi(look, 0, maxi(looks.size() - 1, 0))


## A body slot dressed in an item's component and look (their hashes as the look table's). A component the model lacks
## (an item made for another class: 4 and 8 are other cuts of 3, a cloak 10) becomes the nearest plain one below;
## a look it lacks, the model's first (ours, both).
func wear(slot: int, component: int, hash: int) -> void:
	if not slots.has(slot):
		return
	var has: Array = slots[slot]
	if not component in has:
		var plain := 3 if component > 5 else component
		var below: Array = has.filter(func(c: int) -> bool: return c <= plain)
		component = below.max() if not below.is_empty() else has[0]
	slot_choice[slot] = component
	var i := look_index(hash)
	slot_look[slot] = i if i >= 0 else look_choice


## The look table's hash of an item's Component Look, which is kept as the hash of the name as written ("A", 65;
## "Unique25"): the lower-case one's. A name is one letter or a word with one capital and seven letters more (ours, by
## the values: every one the items hold but one is then in the heroes' tables).
static func stored_look(value: int) -> int:
	value &= 0xFFFFFFFF
	if value >= 65 and value <= 90:
		return value + 32
	return (value + 2285542432) & 0xFFFFFFFF if value > 255 else value  # 32 x 33^7


## The index of the look with this hash, or -1.
func look_index(hash: int) -> int:
	for look: Dictionary in looks:
		if int(look.get("hash", -1)) == hash:
			return int(look.get("index", -1))
	return -1


func has_choices() -> bool:
	return not slots.is_empty() or not hair_styles.is_empty() or looks.size() > 1


func is_drawn(i: int) -> bool:
	var p: Dictionary = parts[i]
	var part: Dictionary = p["part"]
	if part.get("is_slot", false) and int(part.get("component", 0)) != int(slot_choice.get(int(part.get("slot", 0)), -1)):
		return false
	if part.get("hair", false) and int(part.get("hair_style", 0)) != hair_choice:
		return false
	var per_look: Array = materials.get(p["material_hash"], [])
	var look := int(slot_look.get(int(part.get("slot", 0)), look_choice)) if part.get("is_slot", false) else look_choice
	if look < per_look.size():
		return bool(per_look[look].get("visible", true))
	return true


## The diffuse texture (slot type 1) of part i's material in the chosen look, as [group, handle],
## or [] when the export does not say.
func diffuse(i: int) -> Array:
	var per_look: Array = materials.get(parts[i]["material_hash"], [])
	var part: Dictionary = parts[i]["part"]
	var look := int(slot_look.get(int(part.get("slot", 0)), look_choice)) if part.get("is_slot", false) else look_choice
	if look >= per_look.size():
		return []
	for t: Dictionary in per_look[look].get("textures", []):
		if int(t.get("type", -1)) == 1:
			return ExportIndex.link(t.get("texture"))
	return []


## A readable name of a look: its stored hash is the x33 hash of its lower-case name, so the
## common names (single letters, UniqueNN, a few states) can be named; others show the hash.
static func look_name(hash: int) -> String:
	return _known_looks().get(hash, "look %08X" % hash)


static var _known: Dictionary = {}


static func _known_looks() -> Dictionary:
	if _known.is_empty():
		var names: Array = []
		for c in "abcdefghijklmnopqrstuvwxyz":
			names.append(c)
		for n in range(1, 100):
			names.append("unique%02d" % n)
		names.append_array(["ghost", "wrath", "invisible", "split", "skeleton", "whole", "default"])
		for name: String in names:
			_known[name_hash(name)] = name.capitalize() if name.length() > 1 else name.to_upper()
	return _known


## h = h * 33 + byte, 32 bits, over the lower-case name (the hash the look table stores).
static func name_hash(text: String) -> int:
	var h := 0
	for b in text.to_lower().to_utf8_buffer():
		h = (h * 33 + b) & 0xFFFFFFFF
	return h
