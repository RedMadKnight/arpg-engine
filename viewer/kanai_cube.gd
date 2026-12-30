## Kanai's Cube: found on its altar in the Ruins of Sescheron (p4_Ruins_Frost_KanaiCube_Altar), then
## used at its stand in each act's camp (KanaiCube_Stand). Both what it holds and whether it was found
## are the account's (normal and hardcore apart), kept in user://cube.json beside the heroes folder
## (ours: the game keeps them on its servers); the three powers worn are the hero's (side key
## "cube_slots").
## Its recipes are the game's TransmuteRecipes.gam (action, ingredients [kind, value, quantity],
## page, hidden). The ingredient kinds: 0 any item, 1 an item by gbid, 2 a legendary, 3 a legendary
## with a power, 4 a rare that can be equipped, 5 a set item, 6 an upgraded Gem of Ease, 7 anything
## equippable, 8 a normal, magic or rare item, 9 a gem, 10 a basic crafting material, 11 an act
## bounty reagent, 12 a gem-conversion reagent, 13 an upgraded legendary gem, 14 an ancient item, 15
## a max-rank standard gem, 16 a Blackrock page. The actions: 1 reforge a legendary (not a crafted
## one) at its own level; 2 a rare of level requirement 70 or more into a legendary of its type (else
## its parent's), item level 70, at the crafter's ancient chance; 3 a set item (not crafted, of a set
## of 3 or more) into another piece of it at its level, never ancient; 5-7 an item of another
## quality's material into its own material, as many as the recipe's material; 8 a gem into another
## kind; 9 a legendary below the hero's level rerolled at it; 13 augment an ancient item with a
## legendary gem's rank (at least 30 weapon or off-hand, 40 jewellery, 50 armour: 5 per rank). The
## engine has no Greed's realm: that recipe says so. A power taken out (Extract Legendary Power) is
## kept and can be worn in its slot; it runs as the worn items' powers do (main.gd passive_list).
extends PanelContainer

const HeroesLib := preload("res://viewer/heroes.gd")
const LegendaryGemsLib := preload("res://viewer/legendary_gems.gd")
const FILE := "cube.json"
const ITEM_POWER_PASSIVE := 1288
const ALTAR := "p4_Ruins_Frost_KanaiCube_Altar"
const STANDS := ["KanaiCube_Stand", "KanaiCube_Stand_NOCUBE"]
const COW_WORLD := "Worlds\\p2_TotallyNotACowLevel.wrl"
const GEM_OF_EASE := "Unique_Gem_003_x1"
const GEM_OF_EASE_RANK := 25
const CUBE_EVENTS := {0: 524, 1: 530, 2: 525, 3: 526}  # the achievements' events (achievements.gd EXTRACTED ...)
const GEM_KINDS := ["Amethyst", "Emerald", "Ruby", "Topaz", "Diamond"]
## The salvage materials by an item's quality (0 normal, 1 magic, 2 rare; CurrencyConversions.gam).
const MATERIALS := [-363607620, -1585802162, -605947593]
const SLOTS := ["weapon", "armor", "jewelry"]
## The recipes' titles: the English ones of KanaisRecipes.stl by action (its keys are not the rows'
## names, so the title is found by its English words and shown in the chosen language).
const ACTION_TITLES := {0: "Extract Legendary Power", 1: "Reforge Legendary", 2: "Upgrade Rare Item",
		3: "Convert Set Item", 4: "Remove Level Requirement", 5: "Convert Crafting Materials",
		6: "Convert Crafting Materials", 7: "Convert Crafting Materials", 8: "Convert Gems",
		10: "Open Portal to Greed Realm", 11: "Open Portal to Not A Cow Level", 13: "Augment Ancient Item"}
## Augment Ancient Item (commonly described): an ancient legendary, a legendary gem and three Flawless
## Royal gems (AUGMENT_GEM_LEVEL) of one kind; the item gains AUGMENT_PER_RANK of the kind's attribute
## per rank of the gem, which is used up. The kinds' attributes (loot.gd AUGMENT_STATS order).
const AUGMENT_PER_RANK := 5
const AUGMENT_GEM_LEVEL := 70
const AUGMENT_RANK_WEAPON := 30     # the legendary gem's least rank: a weapon or off-hand ...
const AUGMENT_RANK_JEWELRY := 40    # ... jewellery ...
const AUGMENT_RANK_ARMOR := 50      # ... armour
const UPGRADE_RARE_LEVEL := 70      # Upgrade Rare Item: the rare's least level requirement, the item level made
const SET_LEAST_PIECES := 3
const AUGMENT_KINDS := {"Ruby": 0, "Emerald": 1, "Topaz": 2, "Amethyst": 3}
## Our Polish names of the recipes, when the game's list has none.
const ACTION_NAMES := {0: "Wyzwolenie mocy legendarnej", 1: "Przekucie legendarnego przedmiotu",
		2: "Ulepszenie rzadkiego przedmiotu", 3: "Przemiana przedmiotu z zestawu",
		4: "Usunięcie wymaganego poziomu", 5: "Przemiana materiałów (zwykłe)",
		6: "Przemiana materiałów (magiczne)", 7: "Przemiana materiałów (rzadkie)", 8: "Przemiana klejnotów",
		9: "Ulepszenie legendarnego przedmiotu do poziomu bohatera",
		10: "Portal do skarbca Chciwości", 11: "Portal na poziom krów", 13: "Wzmocnienie prastarego przedmiotu",
		14: "Księga Blackrock"}

var main: Node = null
var data := {}            # "normal" / "hardcore" -> {owned: bool, powers: [item gbid]}
var file_override := ""
var recipes: Array = []   # the game's rows
var box: VBoxContainer
var picked := {}          # recipe index -> the carried item chosen for its main ingredient
var picked_more := {}     # recipe index -> {ingredient kind: the carried item chosen} (its other kinds)
var note: Label
var window: Control = null  # the game's own windows (cube_window.gd), null: the plain list below
const CubeWindow := preload("res://viewer/cube_window.gd")


# --- the account's cube ---

func _path() -> String:
	return file_override if not file_override.is_empty() else HeroesLib.dir.get_base_dir().path_join(FILE)


func load_file() -> void:
	data = {}
	if FileAccess.file_exists(_path()):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(_path()))
		if parsed is Dictionary:
			for key: String in ["normal", "hardcore"]:
				var a: Variant = (parsed as Dictionary).get(key)
				if a is Dictionary:
					data[key] = {"owned": bool(a.get("owned", false)),
							"powers": (a.get("powers", []) as Array).map(func(x: Variant) -> int: return int(x))}


func save_file() -> void:
	var f := FileAccess.open(_path(), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data, "\t"))


func account(hardcore: bool) -> Dictionary:
	var key := "hardcore" if hardcore else "normal"
	if not data.has(key):
		data[key] = {"owned": false, "powers": []}
	return data[key]


func owned(hardcore: bool) -> bool:
	return bool(account(hardcore)["owned"])


func give(hardcore: bool) -> bool:
	if owned(hardcore):
		return false
	account(hardcore)["owned"] = true
	save_file()
	main.call("achieve", 302, 3)
	return true


static func is_altar(actor: String) -> bool:
	return actor.get_file().get_basename() == ALTAR


static func is_stand(actor: String) -> bool:
	return actor.get_file().get_basename() in STANDS


## The cube slot a legendary's power goes in: "weapon", "jewelry", else "armor" (by its type's names).
static func slot_of(type_names: Array) -> String:
	if type_names.any(func(n: String) -> bool: return n in ["Ring", "Amulet", "Jewelry"]):
		return "jewelry"
	if type_names.any(func(n: String) -> bool: return n in ["Weapon", "GenericOneHandWeapon", "GenericTwoHandWeapon"]):
		return "weapon"
	return "armor"


## A legendary's power (Item_Power_Passive in its own attributes): the power's handle, -1 when none.
static func power_of(row: Dictionary) -> int:
	for a: Dictionary in row.get("attributes", []):
		if int(a.get("attribute", -1)) == ITEM_POWER_PASSIVE:
			return int(a.get("param", -1))
	return -1


## The gem of `kind` at the same quality as `name` (Ruby_14 -> Amethyst_14, x1_Ruby_03 ->
## x1_Amethyst_03); "" when `name` is no gem.
static func gem_as(name: String, kind: String) -> String:
	for k: String in GEM_KINDS:
		for prefix: String in ["x1_", ""]:
			if name.begins_with(prefix + k + "_"):
				return prefix + kind + name.substr((prefix + k).length())
	return ""


static func gem_kind(name: String) -> String:
	for k: String in GEM_KINDS:
		if name.begins_with(k + "_") or name.begins_with("x1_" + k + "_"):
			return k
	return ""


# --- the window ---

func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	offset_left = -330
	offset_right = 330
	offset_top = -260
	custom_minimum_size = Vector2(660, 0)
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.05, 0.05, 0.07, 0.96)
	s.border_color = Color(0.35, 0.55, 0.75)
	s.set_border_width_all(2)
	s.set_content_margin_all(14)
	add_theme_stylebox_override("panel", s)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(640, 520)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	box = VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)


func open_cube() -> void:
	if recipes.is_empty():
		var g: Object = main.call("_native_game")
		if g != null:
			recipes = (g.call("balance_info", "GameBalance" + char(92) + "TransmuteRecipes.gam") as Dictionary).get("transmute", [])
	visible = true
	if window == null:
		window = CubeWindow.make(self)
		if window != null:
			add_theme_stylebox_override("panel", StyleBoxEmpty.new())
			custom_minimum_size = Vector2.ZERO
			set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			mouse_filter = Control.MOUSE_FILTER_IGNORE
			(box.get_parent() as Control).visible = false
			add_child(window)
	if window != null:
		window.said = ""
		window.shown_slot = -1
	refresh()


func close() -> void:
	visible = false


func _hardcore() -> bool:
	return bool((main.get("current_hero") as Dictionary).get("hardcore", false))


## A recipe's title in the chosen language (KanaisRecipes.stl), else ours.
func _recipe_title(action: int) -> String:
	var ours := String(ACTION_NAMES.get(action, "?"))
	var t := title_in_language(ACTION_TITLES[action]) if ACTION_TITLES.has(action) else ""
	return t if not t.is_empty() else ours


## A text of KanaisRecipes.stl by its English words, in the chosen language; "" when the list has none.
func title_in_language(english: String) -> String:
	var g: Object = main.call("_native_game")
	var base := "StringList" + char(92) + "KanaisRecipes.stl|"
	if g == null or not g.call("has", base + "enUS"):
		return ""
	var en: Dictionary = g.call("string_list", base + "enUS")
	var want := String(main.get("name_locale"))
	var here: Dictionary = g.call("string_list", base + want) if g.call("has", base + want) else en
	for k: Variant in en:
		if String(en[k]) == english:
			return String(here.get(k, en[k]))
	return ""


func _cube_word(i: int, fallback: String) -> String:
	var g: Object = main.call("_native_game")
	if g == null:
		return fallback
	var list := "StringList" + char(92) + "Console_Kanais_Cube.stl|" + String(main.get("name_locale"))
	if not g.call("has", list):
		return fallback
	var texts: Array = (g.call("string_list", list) as Dictionary).values()
	return String(texts[i]) if i < texts.size() else fallback


func refresh() -> void:
	if not visible:
		return
	if window != null:
		window.refresh()
		return
	for c in box.get_children():
		c.queue_free()
	var head := HBoxContainer.new()
	var title := Label.new()
	title.text = _cube_word(0, "Kanai's Cube")
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.6, 0.8, 1.0))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var shut := Button.new()
	shut.text = "X"
	shut.pressed.connect(close)
	head.add_child(shut)
	box.add_child(head)
	_powers_rows()
	box.add_child(HSeparator.new())
	var formulas := Label.new()
	formulas.text = _cube_word(2, "Recipes")
	formulas.add_theme_color_override("font_color", Color(0.94, 0.78, 0.48))
	box.add_child(formulas)
	for i in recipes.size():
		var r: Dictionary = recipes[i]
		if bool(r["hidden"]) and int(r["action"]) != 11:
			continue  # the Greed and ledger recipes: the engine has nothing behind them
		_recipe_row(i, r)
	note = Label.new()
	note.add_theme_color_override("font_color", Color(0.5, 0.9, 0.5))
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(note)


## The three slots of powers taken out: each a list of the account's powers of its kind.
func _powers_rows() -> void:
	var acc := account(_hardcore())
	var hero: Dictionary = main.get("current_hero")
	var worn: Array = hero.get("cube_slots", [-1, -1, -1])
	var by: Dictionary = main.get("loot").get("by_gbid")
	for k in SLOTS.size():
		var line := HBoxContainer.new()
		var label := Label.new()
		label.text = _cube_word(9 + k, SLOTS[k])
		label.custom_minimum_size.x = 110
		line.add_child(label)
		var pick := OptionButton.new()
		pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pick.add_item("-", -1)
		var mine: Array = (acc["powers"] as Array).filter(func(gb: int) -> bool:
			return by.has(gb) and slot_of(_type_names(by[gb])) == SLOTS[k])
		for gb: int in mine:
			pick.add_item(String(main.call("_item_name", by[gb])), gb)
			pick.set_item_tooltip(pick.item_count - 1, String(main.call("power_text", by[gb], true)))
		pick.selected = maxi(0, pick.get_item_index(int(worn[k])) if worn.size() > k and int(worn[k]) != -1 else 0)
		var slot := k
		pick.item_selected.connect(func(at: int) -> void:
			var now: Array = (hero.get("cube_slots", [-1, -1, -1]) as Array).duplicate()
			now[slot] = pick.get_item_id(at)
			hero["cube_slots"] = now
			main.call("_save_hero")
			main.call("_hero_progress", main.call("_native_game"), false))  # the powers applied again (185)
		line.add_child(pick)
		box.add_child(line)


func _type_names(row: Dictionary) -> Array:
	var loot: Object = main.get("loot")
	var types: Dictionary = loot.get("item_types")
	return (loot.call("type_chain", int(row.get("type", -1))) as Array).map(func(t: int) -> String: return String(types[t]["name"]))


func _recipe_row(i: int, r: Dictionary) -> void:
	var panel := VBoxContainer.new()
	var name := Label.new()
	name.text = _recipe_title(int(r["action"]))
	name.add_theme_color_override("font_color", Color(0.6, 0.8, 1.0))
	panel.add_child(name)
	var parts: Array = []
	var main_kind := -1
	var more_kinds: Array = []
	for ing: PackedInt32Array in r["ingredients"]:
		if ing[0] == 1:
			parts.append("%s %d/%d" % [String(main.call("_item_name", main.get("loot").get("by_gbid").get(ing[1], {"name": str(ing[1])}))),
					count(ing[1]), ing[2]])
		elif main_kind == -1:
			main_kind = ing[0]
		elif ing[0] == 13:  # the legendary gem put in (Augment Ancient Item): chosen too
			more_kinds.append(ing[0])
	var line := Label.new()
	line.text = ", ".join(parts)
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(line)
	var row := HBoxContainer.new()
	if main_kind != -1:
		var pick := OptionButton.new()
		pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var fits := candidates(main_kind)
		pick.add_item("-")
		for it: Dictionary in fits:
			pick.add_item(String(main.call("_item_name", it)))
		pick.item_selected.connect(func(at: int) -> void: picked[i] = fits[at - 1] if at > 0 else {})
		row.add_child(pick)
	for kind: int in more_kinds:
		var more := OptionButton.new()
		more.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var others := candidates(kind)
		more.add_item("-")
		for it: Dictionary in others:
			more.add_item(String(main.call("_item_name", it)))
		more.item_selected.connect(func(at: int) -> void:
			var chosen: Dictionary = picked_more.get(i, {})
			chosen[kind] = others[at - 1] if at > 0 else {}
			picked_more[i] = chosen)
		row.add_child(more)
	var go := Button.new()
	go.text = _cube_word(5, "Transmute")
	go.pressed.connect(func() -> void:
		note.text = transmute(r, picked.get(i, {}), picked_more.get(i, {}))
		refresh_later())
	row.add_child(go)
	panel.add_child(row)
	box.add_child(panel)


func refresh_later() -> void:
	var said := note.text
	refresh()
	note.text = said


# --- the hero's things ---

func _carried_items() -> Array:
	return (main.get("carried") as Array).map(func(e: Dictionary) -> Dictionary: return e["item"])


func count(gbid: int) -> int:
	var n := 0
	for e: Dictionary in main.get("carried"):
		if int(e["item"].get("gbid", -1)) == gbid:
			n += int(e.get("count", 1))
	return n


func _take(gbid: int, quantity: int) -> void:
	for i in quantity:
		for e: Dictionary in main.get("carried"):
			if int(e["item"].get("gbid", -1)) == gbid:
				main.call("_take_from_bag", e["item"], false)
				break


## The carried items that may be a recipe's main ingredient of `kind`.
func candidates(kind: int) -> Array:
	var loot: Object = main.get("loot")
	return _carried_items().filter(func(it: Dictionary) -> bool:
		var legendary: bool = loot.call("is_legendary", it) and not LegendaryGemsLib.is_legendary_gem(it)
		match kind:
			2: return legendary and not it.has("unidentified")
			3: return legendary and loot.call("wearable", it) and power_of(it) != -1 and not it.has("unidentified")
			4: return int(it.get("quality", 0)) == 2 and loot.call("wearable", it)
			5: return int(it.get("set", -1)) not in [-1, 0]
			7: return loot.call("wearable", it) and int(it.get("required_level", 0)) > 0 and int(it.get("no_level", 0)) == 0
			8: return loot.call("wearable", it) and int(it.get("quality", 0)) <= 2 and not legendary
			9: return not gem_kind(String(it.get("name", ""))).is_empty()
			13: return LegendaryGemsLib.is_legendary_gem(it)
			14: return legendary and int(it.get("ancient", 0)) > 0
		return false)


func _has_materials(r: Dictionary) -> bool:
	for ing: PackedInt32Array in r["ingredients"]:
		if ing[0] == 1 and count(ing[1]) < ing[2]:
			return false
	return true


func _pay(r: Dictionary) -> void:
	for ing: PackedInt32Array in r["ingredients"]:
		if ing[0] == 1:
			_take(ing[1], ing[2])


## An item's level for the cube: its legendary level override when set, else its own.
static func item_level_of(item: Dictionary) -> int:
	return int(item["item_level"]) if int(item.get("item_level", 0)) > 0 else maxi(1, int(item.get("level", 1)))


## The quantity of a recipe's ingredient of `kind` (with a value among `values`, when given), 0 when none.
static func ingredient_quantity(r: Dictionary, kind: int, values: Array = []) -> int:
	for ing: PackedInt32Array in r.get("ingredients", []):
		if ing[0] == kind and (values.is_empty() or values.has(ing[1])):
			return ing[2]
	return 0


## Runs a recipe on the item chosen (when it needs one; `more`: the other ingredients chosen, by
## kind): what came of it, as a line to show.
func transmute(r: Dictionary, item: Dictionary, more := {}) -> String:
	var action := int(r["action"])
	var loot: Object = main.get("loot")
	var level := int(main.get("hero_level"))
	if action in [10, 14]:
		return "%s: %s" % [_recipe_title(action), "silnik nie ma jeszcze tego, czego ta formuła potrzebuje"]
	if not _has_materials(r):
		return String(main.call("_word", "Missing materials"))
	var needs_item := (r["ingredients"] as Array).any(func(i: PackedInt32Array) -> bool: return i[0] != 1)
	if needs_item and (item.is_empty() or not _carried_items().has(item)):
		return _cube_word(13, "Choose an item")
	var made: Dictionary = {}
	match action:
		0:  # the power kept for the account, the item gone
			var acc := account(_hardcore())
			if (acc["powers"] as Array).has(int(item["gbid"])):
				return "%s: %s" % [String(main.call("_item_name", item)), "ta moc jest już w Kostce"]
			acc["powers"].append(int(item["gbid"]))
			save_file()
		1:  # the same legendary rolled anew at its own level (not a crafted one)
			if int(item.get("crafted", 0)) > 0:
				return "%s: %s" % [String(main.call("_item_name", item)), "przedmiotu wykutego nie można przekuć"]  # ours
			made = _roll(func(row: Dictionary) -> bool: return int(row["gbid"]) == int(item["gbid"]), item_level_of(item))
		2:  # a legendary of the rare's type (else of its parent's), item level 70, the crafter's ancient chance
			if int(item.get("required_level", 0)) < UPGRADE_RARE_LEVEL:
				return "%s: %s %d+" % [String(main.call("_item_name", item)), String(main.call("_word", "Level")), UPGRADE_RARE_LEVEL]
			var parent := int(((loot.get("item_types") as Dictionary).get(int(item.get("type", -1)), {}) as Dictionary).get("parent", -1))
			made = _roll(func(row: Dictionary) -> bool: return int(row.get("type", -2)) == int(item.get("type", -1)),
					UPGRADE_RARE_LEVEL, "crafted")
			if made.is_empty():
				made = _roll(func(row: Dictionary) -> bool: return int(row.get("type", -2)) == parent, UPGRADE_RARE_LEVEL, "crafted")
		3:  # another piece of the same set (not crafted, of a set of 3 or more), at its level, never ancient
			var pieces: Array = (loot.get("items") as Array).filter(func(row: Dictionary) -> bool:
				return int(row.get("set", -1)) == int(item["set"]))
			if int(item.get("crafted", 0)) > 0 or pieces.size() < SET_LEAST_PIECES:
				return "%s: %s" % [String(main.call("_item_name", item)), "tego przedmiotu nie można przemienić"]  # ours
			made = _roll(func(row: Dictionary) -> bool:
				return int(row.get("set", -1)) == int(item["set"]) and int(row["gbid"]) != int(item["gbid"]),
					item_level_of(item), "never")
			if made.is_empty():
				return "%s: %s" % [String(main.call("_item_name", item)), "brak innych części zestawu"]
		9:  # a legendary (not crafted) below the hero's level rerolled at the hero's level
			if int(item.get("crafted", 0)) > 0 or item_level_of(item) >= level:
				return "%s: %s" % [String(main.call("_item_name", item)), "tego przedmiotu nie można ulepszyć"]  # ours
			made = _roll(func(row: Dictionary) -> bool: return int(row["gbid"]) == int(item["gbid"]), level)
		4:  # the Gem of Ease is used up
			var ease := _gem_of_ease_rank()
			if ease < GEM_OF_EASE_RANK:
				return "%s %d+" % ["Klejnot Łatwości, ranga", GEM_OF_EASE_RANK]
			made = item.duplicate()
			made["no_level"] = 1  # main.gd ITEM_STATE_KEYS
			for it: Dictionary in _carried_items():
				if String(it.get("name", "")) == GEM_OF_EASE:
					main.call("_take_from_bag", it, false)
					break
		5, 6, 7:  # the item's material (by its quality), as many as the recipe's other material
			var q := clampi(int(item.get("quality", 0)), 0, 2)
			if ingredient_quantity(r, 1, [MATERIALS[q]]) + ingredient_quantity(r, 10, [MATERIALS[q]]) > 0:
				return "%s: %s" % [String(main.call("_item_name", item)), "potrzebny przedmiot innej jakości"]  # ours
			made = loot.get("by_gbid").get(MATERIALS[q], {})
			if made.is_empty():
				return "?"
		8:
			var gems: Array = _carried_items().filter(func(it: Dictionary) -> bool: return it["name"] == item["name"])
			if count(int(item["gbid"])) < 9:
				return "%s 9" % String(main.call("_item_name", item))
			var other := ""
			for it: Dictionary in _carried_items():
				var k := gem_kind(String(it.get("name", "")))
				if not k.is_empty() and k != gem_kind(String(item["name"])):
					other = k
					break
			if other.is_empty() or gems.is_empty():
				return "Potrzebny klejnot innego rodzaju (wskazuje, w jaki zmienić)"
			var name := gem_as(String(item["name"]), other)
			made = {}
			for row: Dictionary in loot.get("items"):
				if String(row["name"]) == name:
					made = row
					break
			if made.is_empty():
				return "?"
		13:
			return _augment(item, more.get(13, {}), r)
		11:
			_pay(r)
			main.call("_travel_world", COW_WORLD, Callable())
			close()
			return "Portal"
	_pay(r)
	if CUBE_EVENTS.has(action):
		main.call("achieve", CUBE_EVENTS[action], int(item.get("gbid", -1)), {"item": item if made.is_empty() else made})
	if action == 8:  # as many gems as the recipe's gem ingredient (9 when it names none, ours)
		var gems_used := ingredient_quantity(r, 9) if ingredient_quantity(r, 9) > 0 else 9
		_take(int(item["gbid"]), gems_used)
		for n in gems_used:
			main.call("add_carried", made)
	elif action in [5, 6, 7]:
		var stack := 0
		for m: int in MATERIALS:
			stack = maxi(stack, ingredient_quantity(r, 1, [m]) + ingredient_quantity(r, 10, [m]))
		main.call("_take_from_bag", item, true)
		main.call("add_carried", made, stack if stack > 0 else 100)
	elif action != 0 and not made.is_empty():
		main.call("_take_from_bag", item, true)
		main.call("add_carried", made)
	else:
		main.call("_take_from_bag", item, true)
	main.call("_save_hero")
	return "%s: %s" % [_recipe_title(action),
			String(main.call("_item_name", made)) if not made.is_empty() else String(main.call("_item_name", item))]


## Augment Ancient Item: the legendary gem chosen (`chosen`; none chosen: the highest rank carried,
## ours) and the recipe's standard gems of the kind most carried (Flawless Royal or better, ours:
## which, as the window picks only the item) go; the item gains the kind's attribute, 5 per rank of
## the gem, replacing an earlier augment. The gem's rank must be at least 30 for a weapon or off-hand,
## 40 for jewellery, 50 for armour; else nothing is used.
func _augment(item: Dictionary, chosen: Dictionary = {}, r: Dictionary = {}) -> String:
	var title := _recipe_title(13)
	var ranks: Dictionary = main.get("current_hero").get("gem_ranks", {})
	var gem: Dictionary = chosen if not chosen.is_empty() and _carried_items().has(chosen) else {}
	if gem.is_empty():
		for it: Dictionary in _carried_items():
			if LegendaryGemsLib.is_legendary_gem(it) and (gem.is_empty()
					or int(ranks.get(String(it["name"]), 0)) > int(ranks.get(String(gem["name"]), 0))):
				gem = it
	if gem.is_empty():
		return "%s: %s" % [title, "potrzebny klejnot legendarny"]  # ours
	var gem_rank := int(ranks.get(String(gem["name"]), 0))
	var least := AUGMENT_RANK_ARMOR
	if bool(main.call("_is_jewelry", item)):
		least = AUGMENT_RANK_JEWELRY
	elif (main.call("_slots_for", item) as Array).any(func(sl: int) -> bool: return sl == 3 or sl == 4):
		least = AUGMENT_RANK_WEAPON
	if gem_rank < least:
		return "%s: %s %d / %d" % [title, "ranga klejnotu za niska", gem_rank, least]  # ours: the game's "jewel rank too low"
	var royal_count := ingredient_quantity(r, 15) if ingredient_quantity(r, 15) > 0 else 3
	var royal := {}  # the Flawless Royal gem most carried, three or more
	for it: Dictionary in _carried_items():
		var k := gem_kind(String(it.get("name", "")))
		if AUGMENT_KINDS.has(k) and int(it.get("level", 0)) >= AUGMENT_GEM_LEVEL and count(int(it["gbid"])) >= royal_count \
				and (royal.is_empty() or count(int(it["gbid"])) > count(int(royal["gbid"]))):
			royal = it
	var kind := gem_kind(String(royal.get("name", "")))
	if royal.is_empty():
		return "%s: %s" % [title, "potrzebne 3 bezbłędne królewskie klejnoty jednego rodzaju (rubin, szmaragd, topaz, ametyst)"]  # ours
	var made := item.duplicate()
	made["augment"] = AUGMENT_PER_RANK * gem_rank
	made["augment_stat"] = int(AUGMENT_KINDS[kind])
	_take(int(royal["gbid"]), royal_count)
	main.call("_take_from_bag", gem, false)
	main.call("replace_item", item, made)
	main.call("_save_hero")
	return "%s: %s +%d" % [title, String(main.call("_item_name", made)), int(made["augment"])]


## A legendary rolled at `at_level` (0: the hero's) among the rows `only` lets through (by their
## legendary drop weight, else any); `ancient`: "" the drops' ancient chance, "crafted" the crafter's,
## "never" none.
func _roll(only: Callable, at_level := 0, ancient := "") -> Dictionary:
	var loot: Object = main.get("loot")
	var level := at_level if at_level > 0 else int(main.get("hero_level"))
	var rows: Array = (loot.get("items") as Array).filter(func(row: Dictionary) -> bool:
		return bool(loot.call("is_legendary", row)) and bool(loot.call("wearable", row)) and only.call(row))
	if rows.is_empty():
		return {}
	var total := 0
	for row: Dictionary in rows:
		total += maxi(int(row.get("legendary_weight", 0)), 0)
	var pick: Dictionary = rows.pick_random()
	if total > 0:
		var left := randi() % total
		for row: Dictionary in rows:
			left -= maxi(int(row.get("legendary_weight", 0)), 0)
			if left < 0:
				pick = row
				break
	var kept: float = loot.get("rift_ancient_chance")
	if ancient == "never":
		loot.set("rift_ancient_chance", 0.0)
	var made: Dictionary = loot.call("rolled_legendary", pick, level, ancient == "crafted")
	loot.set("rift_ancient_chance", kept)
	return made


func _gem_of_ease_rank() -> int:
	for it: Dictionary in _carried_items():
		if String(it.get("name", "")) == GEM_OF_EASE:
			return int((main.get("current_hero").get("gem_ranks", {}) as Dictionary).get(GEM_OF_EASE, 0))
	return -1
