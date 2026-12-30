## An artisan's window: opened by clicking the blacksmith, the jeweler or the mystic (or their
## stations, the PT_<artisan>_*Shortcut actors) in any town. It stands at the left like a shop, with
## the inventory open at the right, a tab for each service and the artisan's level:
##  - the blacksmith: Crafting (the recipes of RecipesBlacksmith.gam), Salvage, Train;
##  - the jeweler: Crafting (the gem combines of RecipesJeweler.gam), Remove Gem, Train;
##  - the mystic: Enchant, Train.
## A recipe (RecipeEntry: crafter, level, gold cost, ingredients) makes the item its .rcp names
## (tSpecificItem: the item, its fixed affixes, random affixes added): rolled at the item's Crafter
## Required Level (else its item level); a legendary as a crafted one (the crafter's ancient chance from
## crafted level 70, its fixed affixes upranked), others with the fixed and random affixes split into
## major and minor as loot does; flagged crafted, its look unlocked, into the backpack or on the ground.
## The levels, learned recipes and looks are the account's per game mode (main.gd account_crafters).
## Reagents are counted and taken from the backpack and the stash together. The artisan's level starts at 1;
## each Train row (level 0, "<artisan>_Train_LevelN", its cost) raises it by one; a recipe is offered
## from its level on; those flagged 1 only once the hero has learned them from a plan or design (an
## item whose RecipeToGrant names them, used from the backpack; our reading of the flags: 2 taught by
## training, 0 known from the start, 1 learned from a plan). The blacksmith also repairs (main.gd
## repair_cost: the item's buy price, the share lost, the globals' repair scalars); the mystic also
## transmogrifies (an item shows another look the hero has unlocked, of the same kind, from the
## look's TransmogUnlockCrafterLevel on, for the item's TransmogCost; "Default" puts its own back).
## Salvage (salvage): the item's own salvage treasure class for its quality (a legendary's: its
## normal one), else the ItemSalvageLevels row of its level requirement; rolled once per stack unit,
## an ancient's AncientSalvageMultiplier times; the gems in it back to the backpack. Refused: items
## without the CanSalvage flag, bought from a vendor, quest items. Salvage all (normal, magic or rare)
## skips legendaries, transmogrified items and items with gems in them.
## Enchanting (enchant): an identified rare or legendary item (not a gem) replaces one of its affixes
## not inherent to it (always the same one, once chosen) by one of two rolled for it, or keeps it. The
## two come from the affixes of the same group (major or minor) as the one replaced, none of the
## families of the item's other affixes; the one replaced may come back; the second differs in
## family from the first. It costs the item's EnchantAffixCost (X1 for a level requirement above 60)
## x the Experience table's GoldCostLevelScalar at the item's level x the use count's multiplier
## (x1_EnchantItemAffixUseCountCostScalars at uses + 1, interpolated) x the globals'
## EnchantCraftedItemCostScalar for a crafted item, and its enchant ingredients (X1 above 60), paid
## when the offers are made. The levels and use counts are the hero's (saved).
##
## The artisan steps up to the counter when the window opens (Selling Idle Intro, then Selling Idle
## held), works when a service is done (the blacksmith's hammer, the others' Use emote) and steps back
## when it closes (Selling Idle Outro); each service has the game's own UI sound.
##
## With the game open the window is the game's own, at full size where the game puts it: the vendor
## frame (Shop.ui: the artisan's name and level for its title, our services on its tabs, the gold)
## with each service's page in it, as the game has them: Crafting.ui (the recipes in its list; the
## one picked shows its item, its ingredients and the Craft button), Salvage.ui (its button salvages
## every normal item carried; the items one by one in its list), the frame's repair page, Enchant.ui,
## Transmogrify.ui and VendorTraining.ui. The jeweler's Remove Gem has no page of its own: the
## Crafting page's list holds it. Without the game, a plain window of ours.
extends PanelContainer

const WindowArt := preload("res://viewer/window_art.gd")
const TOO_FAR := 30.0
const CRAFTERS := {0: "Blacksmith", 1: "Jeweler", 2: "Mystic"}
const BALANCE := {0: "RecipesBlacksmith", 1: "RecipesJeweler", 2: "RecipesMystic"}
const TABS := {0: ["Crafting", "Salvage", "Repair", "Train"], 1: ["Crafting", "Remove Gem", "Train"],
		2: ["Enchant", "Transmogrify", "Dye", "Pets", "Train"]}
const START_LEVEL := 1
const SALVAGE_LEVELS := "GameBalance\\ItemSalvageLevels.gam"
const FLAG_CAN_SALVAGE := 1 << 18      # ItemDefinition flags (d3sno order: CanSalvage)
const ANCIENT_SALVAGE_MULTIPLIER := 3  # the globals' built-in default (server block 0x354, not read)
const ENCHANT_SCALARS := "GameBalance\\x1_EnchantItemAffixUseCountCostScalars.gam"
const EXPERIENCE_TABLE := "GameBalance\\ExperienceTable.gam"
const GOLD_COST_LEVEL_AT := 0x1D0  # ExperienceLevel GoldCostLevelScalar (d3sno), rows as loot.gd reads them
const ENCHANT_X1_ABOVE := 60       # a level requirement above this: the X1 cost and ingredients
const LootLib := preload("res://viewer/loot.gd")
const AchievementsLib := preload("res://viewer/achievements.gd")
const SOUND_TAB := "UI_Panel_Crafting_TabMenu"
const SOUND_CRAFT := "UI_Panel_Crafting_CraftItem"
const SOUND_DONE := {0: "UI_Panel_Crafting_ItemComplete", 1: "UI_Panel_Crafting_ItemComplete", 2: "UI_Panel_Crafter_Mystic_ItemComplete"}
const SOUND_TRAIN := "UI_Panel_Crafting_Train"
const SOUND_SALVAGE := "UI_Salvage"
const SOUND_REMOVE_GEM := "UI_Panel_Crafter_Jeweler_Button_RemoveGem"
const SOUND_ENCHANT := "X1_UI_Panel_Mystic_Enchant"
const SOUND_HAMMER := "Object_A1_Blacksmith_Hammer"
const SOUND_REPAIR := "UI_Panel_Crafting_Repair"
const SOUND_REPAIR_ALL := "UI_Repair_All"
const SOUND_TRANSMOG := "X1_UI_Panel_Mystic_Transmog"

var main: Node = null
var artisan: Node3D = null
var crafter := -1
var tab := 0
var recipes := {}         # crafter -> [RecipeEntry rows]
var salvage_rows: Array = []
var enchant_scalars: Array = []
var gold_cost_scalars := PackedFloat32Array()  # by level from 1: GoldCostLevelScalar
var enchanting: Dictionary = {}  # the item picked to enchant
var offers: Array = []           # [old affix, new, new] while choosing
var title: Label
var tabs_row: BoxContainer
var art := {}  # the window's parts (window_art.gd build)
var dressed := false
var scale_now := 1.0
var list: VBoxContainer
var gold_label: Label
var note: Label
var close_button: Button
var frame_dialog: Control = null  # the game's vendor frame (Shop.ui)
var pages := {}                   # page -> its game dialog (Crafting, Salvage, Enchant, ...)
var list_scroll: ScrollContainer  # our list, in the page's list place
var game_tabs: Array = []
var picked: Array = []            # the recipe picked on the Crafting page: [RecipeEntry row, .rcp info]
var page_shift := Vector2.ZERO    # how far Enchant.ui's root was moved (on screen), our list with it
var list_home := Vector2.ZERO     # where our list was placed on its page, before that shift
const UiDialogLib := preload("res://viewer/ui_dialog.gd")
const ICON_CELL := Vector2(40, 76)  # an item's cell in the lists of the game's pages
const PAGE_OF := {"Crafting": "Crafting", "Remove Gem": "Crafting", "Salvage": "Salvage", "Train": "VendorTraining",
		"Enchant": "Enchant", "Transmogrify": "Transmogrify", "Dye": "DyeItem", "Pets": "VanityPets", "Repair": ""}
const PAGE_SKIP := {
	"Crafting": ["sort_label", "sorting_dropdown", "scrollbar", "countdecrease_button", "countincrease_button",
			"unnamed26", "count_edit", "click_eater"],
	"Salvage": ["salvage_all_wrapper", "results_title", "results_wrapper"],
	"Enchant": ["flash_item", "flash_text", "display_affixes_button", "click_eater", "intro", "select_replacement_affix_text",
			"already_enchanted_text"],
	"Transmogrify": ["template_transmogentryflash", "flash_item", "flash_text", "filter_label", "filter", "intro", "scrollbar",
			"click_eater", "preview"],
	"VendorTraining": [],
	"DyeItem": ["template_dyeentrybutton", "template_dyeflash", "flash_item", "flash_text", "click_eater", "preview"],
	"VanityPets": ["vanitypet_listitemtemplate", "vanitypet_listitemhighlight"],
}
const FRAME_SKIP := ["template_tab", "pvp_vendor_dialog", "click_proxy_region", "tabs", "item 0 0", "item 1 0",
		"item 0 1", "item 1 1", "item 0 2", "item 1 2", "item 0 3", "item 1 3", "item 0 4", "item 1 4", "item 0 5",
		"item 1 5", "repairindividual", "repairequipped", "repairall"]  # the repair buttons: placed past the
		# window in the file (960 x 720); our rows repair
## Where our list stands on each service's page (the game's canvas): its list's place.
const LIST_AT := {"Crafting": Rect2(45, 149, 262, 235), "Remove Gem": Rect2(45, 149, 262, 380),
		"Salvage": Rect2(45, 270, 262, 265), "Repair": Rect2(45, 230, 262, 300), "Train": Rect2(45, 423, 262, 108),
		"Enchant": Rect2(40, 248, 272, 176), "Transmogrify": Rect2(40, 270, 257, 209),
		"Dye": Rect2(43, 260, 270, 236), "Pets": Rect2(32, 304, 289, 223)}


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	offset_right = 380
	offset_top = 40
	offset_bottom = -150
	art = WindowArt.build(self, WindowArt.ARTISAN)
	var box: VBoxContainer = art["box"]
	title = art["title"]
	tabs_row = art["tabs"]
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	list = VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	note = Label.new()
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_size_override("font_size", 13)
	box.add_child(note)
	gold_label = Label.new()
	gold_label.add_theme_color_override("font_color", Color(0.95, 0.85, 0.4))
	box.add_child(gold_label)
	close_button = Button.new()
	close_button.pressed.connect(close_artisan)
	box.add_child(close_button)
	get_viewport().size_changed.connect(_fit)


## The game's artisan window (the blacksmith's frame with the services down its left side).
func dress(g: Object) -> void:
	dressed = WindowArt.dress(self, g, WindowArt.ARTISAN)
	_fit()


func _fit() -> void:
	if dressed:
		scale_now = WindowArt.fit(self, WindowArt.ARTISAN)


## The artisan's own panel under the text (the jeweler's, the mystic's; the blacksmith's iron plate
## is the frame's), the text below its picture.
func _dress_inside() -> void:
	var inside: TextureRect = art["inside"]
	var box: Control = art["box"]
	var spec: Array = WindowArt.ARTISAN_INSIDE.get(crafter, [])
	inside.texture = WindowArt.frame(_g(), spec[0], spec[1]) if dressed and not spec.is_empty() else null
	var r: Rect2 = (WindowArt.ARTISAN["content"] as Rect2).grow(-10)
	if inside.texture != null:  # the text starts below the picture
		r = Rect2(r.position + Vector2(0, r.size.y * float(spec[2])), r.size - Vector2(0, r.size.y * float(spec[2])))
	WindowArt.place(box, r, WindowArt.ARTISAN["size"])

## Which artisan an actor is (0 blacksmith, 1 jeweler, 2 mystic), -1 for none: the PT_<artisan>
## actors and their stations (ours: by the actor's name, the same in every town).
static func crafter_of(actor: String) -> int:
	var stem := actor.get_file().get_basename().to_lower()
	for c: int in CRAFTERS:
		if stem.begins_with("pt_" + String(CRAFTERS[c]).to_lower()):
			return c
	return -1


func _word(english: String) -> String:
	var words: RefCounted = main.get("words") if main != null else null
	return String(words.call("text", english)) if words != null else english


func _sound(name: String) -> void:
	main.call("_ui_sound", "Sound" + char(92) + name + ".snd")


func _g() -> Object:
	return main.call("_native_game")


func _loot() -> Object:
	return main.get("loot")


func open_artisan(who: Node3D, kind: int, name: String) -> void:
	artisan = who
	crafter = kind
	tab = 0
	picked = []
	_use_dialog()
	enchanting = {}
	offers = []
	transmogging = {}
	title.text = name
	close_button.text = _word("Close")
	note.text = ""
	_dress_inside()
	visible = true
	main.call("serve", who, "open")
	refresh()


func close_artisan() -> void:
	if not visible:
		return
	visible = false
	if artisan != null and is_instance_valid(artisan):
		main.call("serve", artisan, "close")
	artisan = null


func _process(_delta: float) -> void:
	if not visible or main == null:
		return
	var hero: Node3D = main.get("walker")
	if artisan == null or not is_instance_valid(artisan) or hero == null or not is_instance_valid(hero) \
			or hero.position.distance_to(artisan.position) > TOO_FAR:
		close_artisan()


# --- the hero's artisans ---

func level() -> int:
	return level_of(crafter)


func level_of(kind: int) -> int:
	var levels: Dictionary = (main.call("account_crafters") as Dictionary).get("levels", {})
	return maxi(int(levels.get(str(kind), START_LEVEL)), START_LEVEL)


func _set_level(n: int) -> void:
	var levels: Dictionary = (main.call("account_crafters") as Dictionary).get("levels", {})
	levels[str(crafter)] = n
	var hero: Dictionary = main.get("current_hero")  # the hero's copy too (its earlier form)
	var own: Dictionary = hero.get("artisans", {})
	own[str(crafter)] = n
	hero["artisans"] = own
	_save_stash()
	main.call("show_workshops")


func _stash() -> Object:
	return main.get("stash_panel")


func _save_stash() -> void:
	if _stash() != null:
		_stash().call("save_stash")


func _recipes() -> Array:
	if not recipes.has(crafter):
		var rows: Array = _g().call("balance_info", "GameBalance" + char(92) + BALANCE[crafter] + ".gam").get("recipes", [])
		recipes[crafter] = rows.filter(func(r: Dictionary) -> bool: return int(r["crafter"]) == crafter)
	return recipes[crafter]


## Whose recipe one is (its gbid), -1 for none's.
var _whose := {}
func recipe_crafter(gbid: int) -> int:
	if _whose.is_empty() and _g() != null:
		for kind: int in BALANCE:
			for r: Dictionary in _g().call("balance_info", "GameBalance" + char(92) + BALANCE[kind] + ".gam").get("recipes", []):
				_whose[int(r["gbid"])] = int(r["crafter"])
	return int(_whose.get(gbid, -1))


## The Train rows in order: the cost of going from level N to N+1 is the row "..._Train_LevelN".
func _train_cost(from_level: int) -> int:
	var r := _train_row(from_level)
	return int(r["cost"]) if not r.is_empty() else -1


func _train_row(from_level: int) -> Dictionary:
	for r: Dictionary in _recipes():
		if int(r["level"]) == 0 and String(r["name"]).to_lower().ends_with("_train_level%d" % from_level):
			return r
	return {}


func _offered_recipes() -> Array:
	var by: Dictionary = _loot().get("by_gbid")
	var out: Array = []
	for r: Dictionary in _recipes():
		if int(r["level"]) < 1 or int(r["level"]) > level() \
				or (int(r["flags"]) == 1 and not ((main.call("account_crafters") as Dictionary).get("recipes", []) as Array).has(int(r["gbid"]))) \
				or String(r["recipe"]).is_empty():
			continue
		var info: Dictionary = _g().call("recipe_info", r["recipe"])
		if not by.has(int(info.get("item", -1))):
			continue
		if (r["ingredients"] as Array).any(func(p: Array) -> bool: return not by.has(int(p[0]))):
			continue
		out.append([r, info])
	out.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]["level"]) < int(b[0]["level"]))
	return out


# --- what the hero has ---

## The stash entries of the hero's game mode (its partition's tabs).
func _stash_entries() -> Array:
	var out: Array = []
	if _stash() == null:
		return out
	var part: Dictionary = _stash().call("partition", bool((main.get("current_hero") as Dictionary).get("hardcore", false)))
	for t: Array in part.get("tabs", []):
		out.append_array(t)
	return out


## How many of an item the hero has: the backpack's and the stash's.
func _count(gbid: int) -> int:
	var n := 0
	for e: Dictionary in main.get("carried") + _stash_entries():
		if int(e["item"].get("gbid", -1)) == gbid:
			n += int(e.get("count", 1))
	return n


## Takes `quantity` of an item: from the backpack's stacks first, then the stash's.
func _take(gbid: int, quantity: int) -> void:
	var left := quantity
	while left > 0:
		var found := false
		for e: Dictionary in main.get("carried"):
			if int(e["item"].get("gbid", -1)) == gbid:
				main.call("_take_from_bag", e["item"], false)
				left -= 1
				found = true
				break
		if found:
			continue
		var part: Dictionary = _stash().call("partition", bool((main.get("current_hero") as Dictionary).get("hardcore", false))) \
				if _stash() != null else {}
		for t: Array in part.get("tabs", []):
			for e: Dictionary in t:
				if not found and int(e["item"].get("gbid", -1)) == gbid:
					if int(e.get("count", 1)) > 1:
						e["count"] = int(e["count"]) - 1
					else:
						t.erase(e)
					left -= 1
					found = true
					break
		if not found:
			break
	if left < quantity and _stash() != null:
		_save_stash()


func _has_all(ingredients: Array) -> bool:
	return ingredients.all(func(p: Array) -> bool: return _count(int(p[0])) >= int(p[1]))


func _ingredients_text(ingredients: Array) -> String:
	var by: Dictionary = _loot().get("by_gbid")
	var parts := ingredients.map(func(p: Array) -> String:
		return "%s %d/%d" % [String(main.call("_item_name", by.get(int(p[0]), {}))), _count(int(p[0])), int(p[1])])
	return ", ".join(parts)


func _pay(cost: int, ingredients: Array) -> bool:
	if int(main.get("gold")) < cost:
		note.text = _word("Not enough gold.")
		main.call("warn", main.get("WARN_GOLD"))
		return false
	if not _has_all(ingredients):
		note.text = _word("Missing materials")
		return false
	main.set("gold", int(main.get("gold")) - cost)
	for p: Array in ingredients:
		_take(int(p[0]), int(p[1]))
	return true


## The artisan works (its animation and the service's sounds); the done sound when it has finished.
func _work(sound: String) -> void:
	_sound(sound)
	var length := float(main.call("serve", artisan, "work"))
	if crafter == 0:
		main.get("sfx").call("play_at", "Sound" + char(92) + SOUND_HAMMER + ".snd", artisan.global_position)
	get_tree().create_timer(maxf(length, 0.3)).timeout.connect(func() -> void:
		_sound(SOUND_DONE.get(crafter, SOUND_DONE[0])))
	main.call("artisan_done")


# --- the window ---

func refresh() -> void:
	if not visible:
		return
	if frame_dialog != null:
		_refresh_dialog()
		return
	for c in tabs_row.get_children():
		c.queue_free()
	var names: Array = TABS[crafter]
	var g: Object = _g() if dressed else null
	for i in names.size():
		var icon := "Gems" if crafter == 1 and String(names[i]) == "Crafting" else String(names[i])
		var b := WindowArt.tab_button(g, icon, _word(String(names[i])), i == tab, 130.0 * 0.95 * scale_now)
		b.pressed.connect(func() -> void:
			tab = i
			enchanting = {}
			offers = []
			transmogging = {}
			_sound(SOUND_TAB)
			refresh())
		tabs_row.add_child(b)
	for c in list.get_children():
		c.queue_free()
	var lvl := Label.new()
	lvl.text = "%s %d" % [_word("Level"), level()]
	list.add_child(lvl)
	match String(names[tab]):
		"Crafting": _show_recipes()
		"Salvage": _show_salvage()
		"Train": _show_train()
		"Remove Gem": _show_gems()
		"Enchant": _show_enchant()
		"Repair": _show_repair()
		"Transmogrify": _show_transmog()
	gold_label.text = "%s: %d" % [_word("Gold"), int(main.get("gold"))]


## The game's vendor frame and the services' pages in place of our window, once the game is open.
func _use_dialog() -> bool:
	if frame_dialog != null:
		return true
	if UiDialogLib.game == null:
		return false
	frame_dialog = UiDialogLib.build("Shop", "", FRAME_SKIP)
	if frame_dialog == null:
		return false
	for c in get_children():
		if c is CanvasItem:
			(c as CanvasItem).visible = false
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(frame_dialog)
	(frame_dialog.node("panel") as Control).mouse_filter = Control.MOUSE_FILTER_STOP
	frame_dialog.on("button_exit", close_artisan)
	frame_dialog.show_node("shop_item_region", false)
	frame_dialog.show_node("repair_dialog", false)
	for i in 5:
		frame_dialog.show_node("tab_%d" % i, false)
	for page: String in PAGE_SKIP:
		var d: Control = UiDialogLib.build(page, "", PAGE_SKIP[page])
		if d == null:
			continue
		d.mouse_filter = Control.MOUSE_FILTER_IGNORE
		d.visible = false
		add_child(d)
		pages[page] = d
	if pages.has("Crafting"):
		pages["Crafting"].on("craft_button", func() -> void:
			if not picked.is_empty() and craft(picked[0], picked[1]):
				refresh())
	if pages.has("Salvage"):
		pages["Salvage"].on("salvage_button", salvage_normal)
	if pages.has("Enchant"):
		pages["Enchant"].show_node("enchant_button", false)  # ours: the list's rows do it
		pages["Enchant"].show_node("required_materials", false)
		pages["Enchant"].show_node("required_materials_text", false)
	if pages.has("DyeItem"):
		pages["DyeItem"].on("dye_button", func() -> void:
			if not dye_picked.is_empty():
				dye(transmogging, dye_picked))
		pages["DyeItem"].on("dye_remove_button", func() -> void: dye(transmogging, {}))
	if pages.has("VanityPets"):
		var home: Control = pages["VanityPets"].root_box  # it names no side: with the frame, at the left
		home.set_meta("anchor", "left")
		pages["VanityPets"].call("_layout")
		pages["VanityPets"].on("vanitypet_summonbutton", func() -> void:
			var row: Dictionary = (_loot().get("by_gbid") as Dictionary).get(pet_picked, {})
			var kind := String(main.call("cosmetic_kind", row))
			if not kind.is_empty():
				main.call("wear_cosmetic", row, int((main.get("current_hero") as Dictionary).get(kind, -1)) != pet_picked)
			elif not row.is_empty():
				main.call("call_pet", -1 if int((main.get("current_hero") as Dictionary).get("pet", -1)) == pet_picked else pet_picked)
			refresh())
	if pages.has("Transmogrify"):
		pages["Transmogrify"].show_node("transmog_button", false)  # ours: the list's rows do it
	list_scroll = ScrollContainer.new()
	list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list.get_parent().remove_child(list)
	list_scroll.add_child(list)
	add_child(list_scroll)
	return true


func _refresh_dialog() -> void:
	var names: Array = TABS[crafter]
	var service := String(names[tab])
	frame_dialog.set_text("shop_title", "%s  -  %s %d" % [title.text, _word("Level"), level()])
	frame_dialog.set_text("gold_text", str(int(main.get("gold"))))
	for b: Node in game_tabs:
		b.queue_free()
	game_tabs.clear()
	var g: Object = _g()
	for i in mini(names.size(), 5):
		var r: Rect2 = frame_dialog.call("canvas_rect", "tab_%d" % i)
		var icon := "Gems" if crafter == 1 and String(names[i]) == "Crafting" else String(names[i])
		var b := WindowArt.tab_button(g, icon, _word(String(names[i])), i == tab, r.size.y)
		b.tooltip_text = _word(String(names[i]))
		b.pressed.connect(func() -> void:
			tab = i
			enchanting = {}
			offers = []
			transmogging = {}
			picked = []
			_sound(SOUND_TAB)
			refresh())
		frame_dialog.place(b, r)
		game_tabs.append(b)
	var page := String(PAGE_OF.get(service, ""))
	for p: String in pages:
		(pages[p] as Control).visible = p == page
	frame_dialog.show_node("repair_dialog", service == "Repair")
	var shown: Control = pages.get(page, frame_dialog)
	if shown.node("item_button") != null:
		_icon_in(shown.node("item_button"), null)
	for c in list.get_children():
		c.queue_free()
	match service:
		"Crafting": _show_recipes()
		"Salvage": _show_salvage()
		"Train": _dress_train(shown)
		"Dye": _show_dyes()
		"Pets": _show_pets()
		"Remove Gem": _show_gems()
		"Enchant": _show_enchant()
		"Repair": _show_repair()
		"Transmogrify": _show_transmog()
	if service != "Dye":
		_clear_dyes()
	list_scroll.visible = service != "Dye" or transmogging.is_empty()
	if page == "Crafting":
		var on_recipes := service == "Crafting"
		for n: String in ["recipe_item_name", "required_materials", "result_icon", "craft_button",
				"ingredient_0", "ingredient_1", "ingredient_2", "ingredient_3", "ingredient_4", "ingredient_5"]:
			shown.show_node(n, on_recipes)
		if on_recipes:
			_dress_recipe(shown)
	# our list in the page's list place (the page's canvas, as its dialog scales it)
	var at: Rect2 = LIST_AT.get(service, Rect2(45, 149, 262, 380))
	if list_scroll.get_parent() != null:
		list_scroll.get_parent().remove_child(list_scroll)
	shown.place(list_scroll, at)
	list_home = list_scroll.position
	list.custom_minimum_size.x = at.size.x - 12.0
	if page == "Enchant":
		_align_page.call_deferred(shown)
	if not note.text.is_empty():
		var said := Label.new()
		said.text = note.text
		said.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		said.add_theme_font_size_override("font_size", 11)
		list.add_child(said)


## The Crafting page's lower part for the recipe picked: its item, its ingredients (icon and count
## held / needed) and the Craft button (dimmed when it cannot be made).
func _dress_recipe(d: Control) -> void:
	var inv: Object = main.get("inventory_panel")
	var by: Dictionary = _loot().get("by_gbid")
	if picked.is_empty():
		for n: String in ["recipe_item_name", "required_materials", "result_icon", "craft_button"]:
			d.show_node(n, false)
		for i in 6:
			d.show_node("ingredient_%d" % i, false)
		return
	var r: Dictionary = picked[0]
	var made: Dictionary = by.get(int(picked[1]["item"]), {})
	d.set_text("recipe_item_name", String(main.call("_item_name", made)) + "  (%d %s)" % [int(r["cost"]), _word("Gold")])
	_icon_in(d.node("result_icon"), inv.call("icon", made) if not made.is_empty() else null)
	var ings: Array = r["ingredients"]
	for i in 6:
		var on := i < ings.size()
		d.show_node("ingredient_%d" % i, on)
		if not on:
			continue
		var ing: Array = ings[i]  # [gbid, quantity]
		var it: Dictionary = by.get(int(ing[0]), {})
		_icon_in(d.node("ingredient_%d.icon" % i) if d.node("ingredient_%d.icon" % i) != null else d.node("ingredient_%d" % i),
				inv.call("icon", it) if not it.is_empty() else null)
		d.set_text("ingredient_%d.text" % i, "%d/%d" % [_count(int(ing[0])), int(ing[1])])
	var can: bool = int(main.get("gold")) >= int(r["cost"]) and _has_all(ings)
	d.show_node("craft_button", true)
	var b := d.node("craft_button") as BaseButton
	if b != null:
		b.disabled = not can
		b.modulate = Color(1, 1, 1, 1.0 if can else 0.45)


## Enchant.ui's root is anchored otherwise than the other pages (it stands to the right of the
## frame): moved so that its panel lies where theirs does (the Salvage page's, ours).
func _align_page(d: Control) -> void:
	var ref: Control = (pages.get("Salvage", null) as Control)
	var root: Control = d.call("node", "layoutroot")
	if not d.visible or ref == null or root == null or ref.node("panel") == null or d.node("panel") == null:
		return
	var off: Vector2 = (d.node("panel") as Control).global_position - (ref.node("panel") as Control).global_position
	if off.length() > 0.5:
		root.global_position -= off
		page_shift += off
	list_scroll.position = list_home
	list_scroll.global_position -= page_shift


## The item being enchanted or transmogrified, in its page's item slot (the slot empties when the
## page is left: every refresh of the list's first level clears it).
func _show_chosen(item: Dictionary) -> void:
	var names: Array = TABS[crafter]
	var d: Control = pages.get(String(PAGE_OF.get(String(names[tab]), "")), null)
	if d != null:
		_icon_in(d.node("item_button"), (main.get("inventory_panel") as Object).call("icon", item))
		(d.node("item_button") as Control).tooltip_text = String(main.call("item_text", item))


## An image (ours, a child) in a page's place for one: the item's or an ingredient's.
func _icon_in(place: Control, tex: Texture2D) -> void:
	if place == null:
		return
	var pic := place.get_node_or_null("Pic") as TextureRect
	if pic == null:
		pic = TextureRect.new()
		pic.name = "Pic"
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		place.add_child(pic)
	pic.texture = tex


## The training page: the artisan, its level, what the next level costs (our Train row below).
func _dress_train(d: Control) -> void:
	d.set_text("vendor", title.text)
	d.set_text("level", "%s %d" % [_word("Level"), level()])
	d.set_text("rank", "")
	d.set_text("master_desc", "")
	d.show_node("next_rank_wrapper", false)
	_show_train()


## The Salvage page's button: every normal (white) wearable item carried, salvaged.
func salvage_normal() -> void:
	salvage_all(0)


## Salvage all of a quality (0 normal, 1 magic, 2 rare; never legendaries): every carried item of it
## that can be salvaged, not transmogrified and with no gem in it.
func salvage_all(quality: int) -> void:
	var done := 0
	for item: Dictionary in _carried_items(func(it: Dictionary) -> bool:
			return int(it.get("quality", 0)) == quality and quality < 3 and salvage_refusal(it).is_empty() \
					and not it.has("look") and (it.get("gems", []) as Array).is_empty()):
		if salvage(item, false):
			done += 1
	note.text = "%s: %d" % [_word("Salvage"), done]
	if done > 0:
		_work(SOUND_SALVAGE)
	refresh()


## An item in the list: on the game's pages its image in a grid (its name and the rest in the
## tooltip, as the game's windows have it), in our window a text row.
func _item_row(item: Dictionary, tip: String, enabled: bool, act: Callable, chosen := false) -> void:
	var text := String(main.call("_item_name", item))
	if frame_dialog == null:
		_row(text + ("  " + tip.replace("\n", "  ") if not tip.is_empty() else ""), tip, enabled, act)
		return
	var grid: GridContainer = null
	if list.get_child_count() > 0 and list.get_child(list.get_child_count() - 1) is GridContainer \
			and not list.get_child(list.get_child_count() - 1).is_queued_for_deletion():
		grid = list.get_child(list.get_child_count() - 1)
	if grid == null:
		grid = GridContainer.new()
		grid.columns = maxi(1, int((list.custom_minimum_size.x if list.custom_minimum_size.x > 0 else 250.0) / ICON_CELL.x))
		grid.add_theme_constant_override("h_separation", 2)
		grid.add_theme_constant_override("v_separation", 2)
		list.add_child(grid)
	var b := Button.new()  # a dark slot, its border lit when chosen, the item's image in it
	b.custom_minimum_size = ICON_CELL
	for state: String in ["normal", "hover", "pressed", "disabled", "focus"]:
		var box := StyleBoxFlat.new()
		box.bg_color = Color(0.05, 0.04, 0.03, 0.85) if state != "focus" else Color(0, 0, 0, 0)
		box.set_border_width_all(1)
		box.border_color = Color(0.95, 0.8, 0.45) if chosen or state == "hover" else Color(0.35, 0.28, 0.18)
		b.add_theme_stylebox_override(state, box)
	var pic := TextureRect.new()
	pic.texture = (main.get("inventory_panel") as Object).call("icon", item)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pic.offset_left = 2
	pic.offset_top = 2
	pic.offset_right = -2
	pic.offset_bottom = -2
	b.add_child(pic)
	var full := String(main.call("item_text", item)) if item.has("gbid") or item.has("name") else text
	b.tooltip_text = full + ("\n" + tip if not tip.is_empty() else "")
	b.disabled = not enabled
	if not enabled:
		b.modulate = Color(1, 1, 1, 0.45)
	b.pressed.connect(act)
	grid.add_child(b)


func _row(text: String, tip: String, enabled: bool, act: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.clip_text = true
	b.disabled = not enabled
	b.pressed.connect(act)
	list.add_child(b)


func _show_recipes() -> void:
	var by: Dictionary = _loot().get("by_gbid")
	var gold := int(main.get("gold"))
	var offered: Array = _offered_recipes()
	if frame_dialog != null and picked.is_empty() and not offered.is_empty():
		picked = offered[0]  # the game's page opens on its first recipe
	for pair: Array in offered:
		var r: Dictionary = pair[0]
		var made: Dictionary = by[int(pair[1]["item"])]
		var ok: bool = gold >= int(r["cost"]) and _has_all(r["ingredients"])
		if frame_dialog != null:  # the game's page: an item picks the recipe, its Craft button makes it
			_item_row(made, "%d %s\n%s %d\n%s" % [int(r["cost"]), _word("Gold"), _word("Level"), int(r["level"]),
					_ingredients_text(r["ingredients"])], true, func() -> void:
						picked = pair
						refresh(), not picked.is_empty() and picked[0] == r)
			continue
		_row("%s  (%d %s)" % [String(main.call("_item_name", made)), int(r["cost"]), _word("Gold")],
				"%s %d\n%s" % [_word("Level"), int(r["level"]), _ingredients_text(r["ingredients"])], ok,
				func() -> void: craft(r, pair[1]))


## Makes a recipe's item at its crafted level (Crafter Required Level, else its item level): a
## legendary rolled as a crafted one (its own families and random affixes, ancient at the crafter's
## chance from level 70) with the recipe's fixed affixes added, upranked; another item with the fixed
## affixes and the random ones (the recipe's count + 0..delta), the total split into major and minor
## as loot does, the fixed ones counted against it. Flagged crafted, its look unlocked; into the
## backpack, else on the ground at the hero.
func craft(r: Dictionary, info: Dictionary) -> bool:
	var loot := _loot()
	var row: Dictionary = (loot.get("by_gbid") as Dictionary).get(int(info.get("item", -1)), {})
	if row.is_empty():
		return false
	var by_affix: Dictionary = loot.get("affix_by_gbid")
	var fixed: Array = Array(info.get("affixes", [])).filter(func(a: int) -> bool: return by_affix.has(a))
	var crafted_level := int(row["crafter_level"]) if int(row.get("crafter_level", 0)) > 0 else maxi(1, int(row.get("level", 1)))
	var extra := int(info.get("random_affixes", 0)) + (randi() % (int(info.get("random_affixes_delta", 0)) + 1))
	var item: Dictionary = {}
	if LootLib.is_legendary(row) and loot.call("wearable", row):
		var rolled: Dictionary = loot.call("rolled_legendary", row, crafted_level, true)
		var ancient := int(rolled.get("ancient", 0))
		var gbids: Array = (rolled.get("affixes", []) as Array).duplicate()
		var taken := {}
		for a: Variant in gbids:
			LootLib._take_families(by_affix.get(int(a), {}), taken)
		for a: int in fixed:
			if LootLib._fits(by_affix[a], taken) and not loot.call("_excluded", by_affix[a], gbids):
				gbids.append(int(loot.call("uprank", a, ancient)))
				LootLib._take_families(by_affix[a], taken)
		item = loot.call("restore", row, gbids, int(rolled.get("seed", randi() & 0x7FFFFFFF)), ancient,
				int(rolled.get("item_level", 0)))
	else:
		var families := {}
		var majors := 0
		var minors := 0
		for a: int in fixed:
			LootLib._take_families(by_affix[a], families)
			if int(by_affix[a].get("group", -1)) == LootLib.GROUP_MAJOR:
				majors += 1
			elif int(by_affix[a].get("group", -1)) == LootLib.GROUP_MINOR:
				minors += 1
		var affixes: Array = fixed.duplicate()
		if loot.call("wearable", row) and extra > 0:
			var split: Array = LootLib.affix_split(clampi(fixed.size() + extra, 1, LootLib.MAX_AFFIXES))
			var want_major := maxi(int(split[0]) - majors, 0)
			var want_minor := maxi(int(split[1]) - minors, 0)
			var rest := maxi(extra - want_major - want_minor, 0)
			affixes.append_array(loot.call("_draw_affixes", row, LootLib.QUALITY_RARE_4, mini(want_major, extra),
					mini(want_minor, maxi(extra - want_major, 0)), rest, crafted_level, families, extra, -2, fixed))
		item = loot.call("restore", row, affixes, randi() & 0x7FFFFFFF)
	if not _pay(int(r["cost"]), r["ingredients"]):
		return false
	item = item.duplicate()
	item["crafted"] = 1
	loot.call("vary", item)  # a crafted weapon's damage is not varied
	item.erase("unidentified")
	main.call("unlock_look", item)
	if not main.call("add_carried", item):
		main.call("drop_item", item)
	note.text = "%s: %s" % [_word("Crafting"), String(main.call("_item_name", item))]
	_work(SOUND_CRAFT)
	main.call("achieve", AchievementsLib.CRAFT, int(item.get("gbid", -1)), {"item": item, "crafter": crafter, "by_hero": true})
	refresh()
	return true


func _show_train() -> void:
	var cost := _train_cost(level())
	if cost < 0:
		var top := Label.new()
		top.text = _word("Max Level")
		list.add_child(top)
		return
	var ings: Array = _train_row(level()).get("ingredients", [])
	_row("%s %d  (%d %s%s)" % [_word("Train"), level() + 1, cost, _word("Gold"),
			"; " + _ingredients_text(ings) if not ings.is_empty() else ""], "",
			int(main.get("gold")) >= cost and _has_all(ings), func() -> void: train())


## Raises the artisan a level: the training row's gold and ingredients, as a recipe's.
func train() -> bool:
	var cost := _train_cost(level())
	if cost < 0 or not _pay(cost, _train_row(level()).get("ingredients", [])):
		return false
	_set_level(level() + 1)
	note.text = "%s %d" % [_word("Level"), level()]
	_work(SOUND_TRAIN)
	main.call("achieve", AchievementsLib.CRAFTER_LEVEL, level(), {"crafter": crafter})
	refresh()
	return true


# --- the blacksmith's salvage ---

func _salvage_rows() -> Array:
	if salvage_rows.is_empty():
		salvage_rows = _g().call("balance_info", SALVAGE_LEVELS).get("salvage", [])
	return salvage_rows


func _carried_items(filter: Callable) -> Array:
	var out: Array = []
	for e: Dictionary in main.get("carried"):
		if filter.call(e["item"]):
			out.append(e["item"])
	return out


func _show_salvage() -> void:
	var loot := _loot()
	for q: int in [0, 1, 2]:  # salvage all of a quality (ours: rows for the game's three buttons)
		_row("%s: %s" % [_word("Salvage"), _word(["Normal", "Magic", "Rare"][q])], "", true, func() -> void: salvage_all(q))
	for item: Dictionary in _carried_items(func(it: Dictionary) -> bool:
			return loot.call("wearable", it) and not loot.call("is_quest", it)):
		var why := salvage_refusal(item)
		_item_row(item, _word(why), why.is_empty(), func() -> void: salvage(item))


## The treasure class an item salvages into: its own field for its quality (a legendary or set item:
## its normal one), else its level requirement's ItemSalvageLevels row's column for the quality
## (normal, magic, rare, legendary); "" for none.
func salvage_treasure(item: Dictionary) -> String:
	var q := clampi(int(item.get("quality", 0)), 0, 3)
	var own: Array = item.get("salvage", [])
	var field := 0 if q == 3 else q
	if field < own.size() and not String(own[field]).is_empty():
		return String(own[field])
	var rows := _salvage_rows()
	if rows.is_empty():
		return ""
	var row: Array = rows[clampi(maxi(1, int(item.get("required_level", 1))) - 1, 0, rows.size() - 1)]
	return String(row[q]) if q < row.size() else ""


## Why an item cannot be salvaged ("" when it can).
func salvage_refusal(item: Dictionary) -> String:
	if int(item.get("flags", 0)) & FLAG_CAN_SALVAGE == 0 or _loot().call("is_quest", item):
		return "That item cannot be salvaged."
	if int(item.get("vendor_bought", 0)) > 0:
		return "Items purchased from vendors cannot be salvaged."
	if salvage_treasure(item).is_empty():
		return "That item cannot be salvaged."
	return ""


## Breaks a carried item (its whole place) into materials: its treasure class (salvage_treasure)
## rolled once per stack unit (x AncientSalvageMultiplier for an ancient; a primal once), the results
## identified, into the backpack or on the ground; the gems in it back to the backpack first.
func salvage(item: Dictionary, show := true) -> bool:
	var why := salvage_refusal(item)
	if not why.is_empty():
		note.text = _word(why)
		return false
	var tc := salvage_treasure(item)
	var count := 1
	count = maxi(1, int((main.call("carried_entry", item) as Dictionary).get("count", 1)))
	var rolls := count
	if int(item.get("ancient", 0)) == 1:
		rolls *= ANCIENT_SALVAGE_MULTIPLIER
	elif int(item.get("ancient", 0)) == 2:
		rolls = 1  # the game's own primal treasure class (global SNO 2015) is not read: its normal one, once
	main.call("_take_from_bag", item, true)
	main.call("achieve", AchievementsLib.SALVAGE, int(item.get("gbid", -1)), {"item": item})
	var by: Dictionary = _loot().get("by_gbid")
	for gem: Variant in item.get("gems", []):  # the gems come back
		var gem_row: Dictionary = by.get(int(gem), {})
		if not gem_row.is_empty() and not main.call("add_carried", gem_row):
			main.call("drop_carried", gem_row, 1)
	var got := {}
	for i in rolls:
		for d: Dictionary in _loot().call("roll", tc, int(main.get("hero_level"))):
			if d.has("item"):
				var made: Dictionary = d["item"]
				if made.has("unidentified"):
					made = made.duplicate()
					made.erase("unidentified")
				var many := int(d.get("count", 1))
				main.call("achieve", AchievementsLib.MATERIAL, int(made.get("gbid", -1)), {"item": made}, many)
				if not main.call("add_carried", made, many):
					main.call("drop_carried", made, many)
				var name := String(main.call("_item_name", made))
				got[name] = int(got.get(name, 0)) + many
	note.text = "%s: %s" % [_word("Salvage"), ", ".join(got.keys().map(func(n: String) -> String: return "%s x%d" % [n, int(got[n])]))]
	if show:
		_work(SOUND_SALVAGE)
		refresh()
	return true


# --- the blacksmith's repairs ---

## The items that can be repaired (main.gd repairable: their shown durability below its maximum).
func _worn_items() -> Array:
	var out: Array = (main.get("equipped") as Dictionary).values()
	out = out.filter(func(it: Dictionary) -> bool: return bool(main.call("repairable", it)))
	for it: Dictionary in _carried_items(func(x: Dictionary) -> bool: return bool(main.call("repairable", x))):
		out.append(it)
	return out


func _show_repair() -> void:
	var items := _worn_items()
	var total := 0
	for it: Dictionary in items:
		total += int(main.call("repair_cost", it))
	_row("%s  (%d %s)" % [_word("Repair All"), total, _word("Gold")], "", not items.is_empty() and int(main.get("gold")) >= total,
			func() -> void: repair_all())
	for it: Dictionary in items:
		var cost := int(main.call("repair_cost", it))
		var shown: Vector2i = main.call("durability_shown", it)
		_item_row(it, "%d/%d  (%d %s)" % [shown.x, shown.y, cost, _word("Gold")], int(main.get("gold")) >= cost, func() -> void: repair(it))


func repair(item: Dictionary, sound := SOUND_REPAIR) -> bool:
	var cost := int(main.call("repair_cost", item))
	if cost <= 0 or not _pay(cost, []):
		return false
	var made := item.duplicate()
	made.erase("worn")
	main.call("replace_item", item, made)
	main.call("achieve", AchievementsLib.REPAIR, int(made.get("gbid", -1)), {"item": made})
	note.text = "%s: %s" % [_word("Repair"), String(main.call("_item_name", made))]
	_work(sound)
	refresh()
	return true


func repair_all() -> bool:
	var items := _worn_items()
	var total := 0
	for it: Dictionary in items:
		total += int(main.call("repair_cost", it))
	if items.is_empty() or int(main.get("gold")) < total:
		note.text = _word("Not enough gold.")
		main.call("warn", main.get("WARN_GOLD"))
		return false
	for it: Dictionary in items:
		var cost := int(main.call("repair_cost", it))
		main.set("gold", int(main.get("gold")) - cost)
		var made := it.duplicate()
		made.erase("worn")
		main.call("replace_item", it, made)
	main.call("achieve", AchievementsLib.REPAIR, -1, {}, items.size())
	note.text = "%s: %d" % [_word("Repair All"), total]
	_work(SOUND_REPAIR_ALL)
	refresh()
	return true


# --- the mystic's transmogrification ---

var transmogging: Dictionary = {}


func _show_transmog() -> void:
	if transmogging.is_empty():
		for slot: int in (main.get("equipped") as Dictionary):
			var it: Dictionary = main.get("equipped")[slot]
			if int(it.get("flags", 0)) & int(main.get("FLAG_CANNOT_TRANSMOG")):
				continue
			_item_row(it, "", true, func() -> void:
				transmogging = it
				refresh())
		return
	var item := transmogging
	var cost := int(item.get("transmog_cost", 0))
	var head := Label.new()
	head.text = "%s  (%d %s)" % [String(main.call("_item_name", item)), cost, _word("Gold")]
	list.add_child(head)
	_row(_word("Default"), "", item.has("look"), func() -> void: transmogrify(item, -1))
	_show_chosen(item)
	for row: Dictionary in looks_for(item):
		_item_row(row, "", int(main.get("gold")) >= cost, func() -> void:
			transmogrify(item, int(row["gbid"])))


## The unlocked looks an item may take: items of the same kind (a slot in common), from their
## TransmogUnlockCrafterLevel on, not the item's own.
func looks_for(item: Dictionary) -> Array:
	var by: Dictionary = _loot().get("by_gbid")
	var slots: Array = main.call("_slots_for", item)
	var out: Array = []
	for gbid: Variant in (main.call("account_crafters") as Dictionary).get("looks", []):
		var row: Dictionary = by.get(int(gbid), {})
		if row.is_empty() or int(row["gbid"]) == int(item.get("gbid", -1)) or int(row.get("transmog_level", 0)) > level():
			continue
		if (main.call("_slots_for", row) as Array).any(func(s: int) -> bool: return slots.has(s)):
			out.append(row)
	return out


## Gives a worn item another look (gbid), or its own back (-1, free).
func transmogrify(item: Dictionary, gbid: int) -> bool:
	var cost := 0 if gbid < 0 else int(item.get("transmog_cost", 0))
	if not _pay(cost, []):
		return false
	var made := item.duplicate()
	if gbid < 0:
		made.erase("look")
	else:
		made["look"] = gbid
	main.call("replace_item", item, made)
	main.call("_equipment_changed")  # the hero dressed again in the looks
	transmogging = made
	if gbid >= 0:
		main.call("achieve", AchievementsLib.TRANSMOG, int(made.get("gbid", -1)), {"item": made})
		main.achievements.looked()
	note.text = "%s: %s" % [_word("Transmogrify"), String(main.call("_item_name", main.call("look_of", made)))]
	_sound(SOUND_TRANSMOG)
	main.call("serve", artisan, "work")
	main.call("artisan_done")
	refresh()
	return true


# --- the mystic's dyes (DyeItem.ui) ---

## A dye is an item row of the type Dye: its Dye_Type (attribute 403) says which, its price is what the mystic takes
## and its item level what the hero needs (ours: that reading of the level). Dye_Remover is the small button; the two
## of the collector's edition cost 1 gold there. The vanishing dye hides the piece (lit_materials.gd DYE_VANISHING).
const DYE_TYPE := 403
const DYED_SLOTS := [1, 2, 5, 7, 8, 9]  # head, chest, gloves, boots, shoulders, legs
const DYE_COLUMNS := 6
const DYE_STEP := Vector2(45, 66)       # on the page's shelves
const DYE_CELL := Vector2(45, 44)
var dye_picked: Dictionary = {}
var dye_cells: Array = []


## The dye an item row is (its Dye_Type), 0 for none.
static func dye_type(row: Dictionary) -> int:
	for a: Dictionary in row.get("attributes", []):
		var code: Array = a.get("code", [])
		if int(a["attribute"]) == DYE_TYPE and code.size() >= 8:
			return int(PackedByteArray([int(code[4]), int(code[5]), int(code[6]), int(code[7])]).decode_float(0))
	return 0


func dyes() -> Array:
	var out: Array = (_loot().get("by_gbid") as Dictionary).values().filter(func(r: Dictionary) -> bool: return dye_type(r) > 0)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return [int(a["level"]), String(a["name"])] < [int(b["level"]), String(b["name"])])
	return out


func _clear_dyes() -> void:
	for c: Control in dye_cells:
		if is_instance_valid(c):
			c.queue_free()
	dye_cells.clear()


func _show_dyes() -> void:
	_clear_dyes()
	var page: Control = pages.get("DyeItem")
	if page == null:
		return
	if page != null:
		page.show_node("intro", false)
		page.show_node("dye_button", not transmogging.is_empty())
		page.show_node("dye_remove_button", transmogging.has("dye"))
	if transmogging.is_empty():
		dye_picked = {}
		for slot: int in DYED_SLOTS:
			if (main.get("equipped") as Dictionary).has(slot):
				var it: Dictionary = main.get("equipped")[slot]
				_item_row(it, "", true, func() -> void:
					transmogging = it
					refresh())
		return
	_show_chosen(transmogging)
	var inv: Object = main.get("inventory_panel")
	if page != null:  # the small button's picture: the dye remover's
		var remover: Dictionary = (_loot().get("by_name") as Dictionary).get("Dye_Remover", {})
		_icon_in(page.node("dye_remove_button"), inv.call("icon", remover) if not remover.is_empty() else null)
		(page.node("dye_remove_button") as Control).tooltip_text = String(main.call("_item_name", remover))
	var all := dyes()
	for i in all.size():
		var row: Dictionary = all[i]
		var open := int(row["level"]) <= int(main.get("hero_level"))
		var b := TextureButton.new()
		b.texture_normal = inv.call("icon", row)
		b.ignore_texture_size = true
		b.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
		b.tooltip_text = "%s\n%d %s%s" % [String(main.call("_item_name", row)), int(row["cost"]), _word("Gold"),
				"" if open else "\n" + String(main.call("_word_filled", "Required Level {c_white}{s1}{/c}", [int(row["level"])]))]
		b.pressed.connect(func() -> void:
			if open:
				dye_picked = row
				refresh())
		for over: Array in [["UI:Artisan_Mystic_Dye_Glow", dye_picked == row, Rect2(-15, -14, 79, 79), true],
				["UI:Artisan_Button_Tint", not open or int(main.get("gold")) < int(row["cost"]), Rect2(Vector2.ZERO, DYE_CELL), false],
				["UI:Artisan_Button_LockGray", not open, Rect2(Vector2.ZERO, DYE_CELL), false],
				["UI:SkillsPane_SkillCheck", int(transmogging.get("dye", 0)) == dye_type(row), Rect2(22, 29, 19, 19), false]]:
			if not over[1]:
				continue
			var t := TextureRect.new()
			t.texture = UiDialogLib.frame(over[0])
			t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			t.mouse_filter = Control.MOUSE_FILTER_IGNORE
			t.show_behind_parent = over[3]
			b.add_child(t)
			var r: Rect2 = over[2]
			t.anchor_left = r.position.x / DYE_CELL.x
			t.anchor_top = r.position.y / DYE_CELL.y
			t.anchor_right = r.end.x / DYE_CELL.x
			t.anchor_bottom = r.end.y / DYE_CELL.y
			t.offset_left = 0
			t.offset_top = 0
			t.offset_right = 0
			t.offset_bottom = 0
		var at: Rect2 = page.canvas_rect("container") if page != null else LIST_AT["Dye"]
		page.place(b, Rect2(at.position + Vector2(i % DYE_COLUMNS, i / DYE_COLUMNS) * DYE_STEP, DYE_CELL))
		dye_cells.append(b)


## Colours a worn piece with a dye's row, or takes its dye off ({}: free).
func dye(item: Dictionary, row: Dictionary) -> bool:
	if not (main.get("equipped") as Dictionary).values().any(func(o: Dictionary) -> bool: return is_same(o, item)):
		transmogging = {}  # taken off meanwhile
		refresh()
		return false
	if int(item.get("dye", 0)) == dye_type(row) or not _pay(int(row.get("cost", 0)), []):
		return false
	var made := item.duplicate()
	if row.is_empty():
		made.erase("dye")
	else:
		made["dye"] = dye_type(row)
	main.call("replace_item", item, made)
	main.call("_equipment_changed")
	transmogging = made
	if made.has("dye"):
		main.call("achieve", AchievementsLib.DYE, int(row.get("gbid", -1)), {"item": made})
		main.achievements.dyed()
	_sound(SOUND_TRANSMOG)
	main.call("serve", artisan, "work")
	main.call("artisan_done")
	refresh()
	return true


# --- the pets that only follow (VanityPets.ui) ---

var pet_picked := -1  # the item (gbid) of the pet chosen in the list


func _show_pets() -> void:
	var by: Dictionary = _loot().get("by_gbid")
	var page: Control = pages.get("VanityPets")
	var account: Dictionary = main.call("account_crafters")
	var known: Array = (account.get("pets", []) as Array) + (account.get("cosmetics", []) as Array)
	var hero: Dictionary = main.get("current_hero")
	var kind := String(main.call("cosmetic_kind", by.get(pet_picked, {})))
	var out := int(hero.get("pet" if kind.is_empty() else kind, -1))
	if pet_picked == -1:
		pet_picked = out
	for gbid: Variant in known:
		if by.has(int(gbid)):
			_item_row(by[int(gbid)], "", true, func() -> void:
				pet_picked = int(gbid)
				refresh(), int(gbid) == pet_picked)
	if known.is_empty():
		var l := Label.new()
		l.text = "Nie masz jeszcze żadnych zwierzaków ani ozdób."  # ours
		list.add_child(l)
	if page != null:
		page.show_node("vanitypet_summonbutton", by.has(pet_picked))
		page.set_text("vanitypet_summonbutton", ("Odeślij" if out == pet_picked else "Przywołaj") if kind.is_empty()
				else "Zdejmij" if out == pet_picked else "Załóż")  # ours: the file's text is missing
		_icon_in(page.node("vanitypet_3dmodel"), (main.get("inventory_panel") as Object).call("icon", by[pet_picked]) if by.has(pet_picked) else null)


# --- the jeweler's gems ---

func _socketed() -> Array:
	var out: Array = []
	for it: Dictionary in (main.get("equipped") as Dictionary).values():
		if not (it.get("gems", []) as Array).is_empty():
			out.append(it)
	for it: Dictionary in _carried_items(func(x: Dictionary) -> bool: return not (x.get("gems", []) as Array).is_empty()):
		out.append(it)
	return out


func _show_gems() -> void:
	var by: Dictionary = _loot().get("by_gbid")
	for item: Dictionary in _socketed():
		var names: Array = []
		for g: Variant in item["gems"]:
			names.append(String(main.call("_item_name", by.get(int(g), {}))))
		_item_row(item, ", ".join(names), true, func() -> void: remove_gems(item))


## The jeweler's remove action works on an item: every socketed gem comes out in one go (each socket
## in turn), for 0 gold (the removal cost is always zero on this build). Each gem goes to the backpack
## (onto its stack when there is one); with no room it falls on the ground at the hero instead of the
## action failing. A legendary gem keeps its rank (the ranks are the hero's, by gem name). Then the
## item is replaced by its gemless copy (worn: the hero's stats are refreshed).
func remove_gems(item: Dictionary) -> bool:
	var gems: Array = item.get("gems", [])
	if gems.is_empty():
		return false
	var by: Dictionary = _loot().get("by_gbid")
	var names: Array = []
	for g: Variant in gems:
		var gem: Dictionary = by.get(int(g), {})
		if gem.is_empty():
			continue  # an unknown gbid: lost with the socket (ours)
		names.append(String(main.call("_item_name", gem)))
		main.call("achieve", AchievementsLib.UNSOCKET, AchievementsLib.gem_kind_of(gem), {"item": gem})
		if not main.call("add_carried", gem):
			main.call("drop_item", gem)  # no room: on the ground beside the hero
	var made := item.duplicate()
	made["gems"] = []
	main.call("replace_item", item, made)
	note.text = "%s: %s" % [_word("Remove Gem"), ", ".join(names)]
	_work(SOUND_REMOVE_GEM)
	refresh()
	return true


# --- the mystic's enchanting ---

func _enchant_scalar(uses: int) -> float:
	if enchant_scalars.is_empty():
		enchant_scalars = _g().call("balance_info", ENCHANT_SCALARS).get("enchant_scalars", [])
	return use_count_scalar(enchant_scalars, uses)


## The use-count table's multiplier at `uses`: the first row whose use count is above it; the first
## row's own, else interpolated from the row before; past the last row, the last's.
static func use_count_scalar(rows: Array, uses: int) -> float:
	if rows.is_empty():
		return 1.0
	for k in rows.size():
		if int(rows[k][0]) > uses:
			if k == 0:
				return float(rows[0][1])
			var a: Array = rows[k - 1]
			var b: Array = rows[k]
			var t := float(uses - int(a[0])) / float(maxi(int(b[0]) - int(a[0]), 1))
			return lerpf(float(a[1]), float(b[1]), t)
	return float(rows[rows.size() - 1][1])


## The Experience table's GoldCostLevelScalar at `level` (1 when not read).
func _gold_cost_scalar(lvl: int) -> float:
	if gold_cost_scalars.is_empty() and _g() != null and _g().call("has", EXPERIENCE_TABLE):
		var b: PackedByteArray = _g().call("read", EXPERIENCE_TABLE)
		if b.size() >= LootLib.EXPERIENCE_SLOT + 8 and b.decode_u32(0) == 0xDEADBEEF:
			var at := b.decode_u32(LootLib.EXPERIENCE_SLOT) + 0x10
			var length := b.decode_u32(LootLib.EXPERIENCE_SLOT + 4)
			if length > 0 and length % LootLib.EXPERIENCE_ROW == 0 and at + length <= b.size():
				for k in length / LootLib.EXPERIENCE_ROW:
					gold_cost_scalars.append(b.decode_float(at + k * LootLib.EXPERIENCE_ROW + GOLD_COST_LEVEL_AT))
	if gold_cost_scalars.is_empty():
		return 1.0
	return gold_cost_scalars[clampi(lvl, 1, gold_cost_scalars.size()) - 1]


## An item's level for enchanting: its legendary level override when set, else its own.
static func _enchant_level(item: Dictionary) -> int:
	return int(item["item_level"]) if int(item.get("item_level", 0)) > 0 else maxi(1, int(item.get("level", 1)))


func enchant_cost(item: Dictionary) -> int:
	var base := int(item.get("enchant_cost", 0))
	if int(item.get("required_level", 0)) > ENCHANT_X1_ABOVE and int(item.get("enchant_cost_x1", 0)) > 0:
		base = int(item["enchant_cost_x1"])
	var cost := float(base) * _gold_cost_scalar(_enchant_level(item)) * _enchant_scalar(int(item.get("enchants", 0)) + 1)
	if int(item.get("crafted", 0)) > 0:
		cost *= float(main.call("global_value", "enchant_crafted_cost_scalar", 1.0))
	return floori(cost)


func _enchant_ingredients(item: Dictionary) -> Array:
	if int(item.get("required_level", 0)) > ENCHANT_X1_ABOVE:
		var x1: Array = item.get("enchant_ingredients_x1", [])
		if not x1.is_empty():
			return x1
	return item.get("enchant_ingredients", [])


func _affix_text(row: Dictionary, gbid: int, seed_value: int) -> String:
	var one: Dictionary = _loot().call("restore", row, [gbid], seed_value)
	var words: Dictionary = main.get("STAT_WORDS")
	var parts: Array = []
	for k: String in (one.get("stats", {}) as Dictionary):
		var v: float = float(one["stats"][k])
		parts.append(("+%d%% " % roundi(v * 100.0) if absf(v) < 1.0 and v != 0.0 else "+%d " % roundi(v)) + _word(words.get(k, k)))
	return ", ".join(parts) if not parts.is_empty() else String(_loot().get("affix_by_gbid").get(gbid, {}).get("name", str(gbid)))


## The items that can be enchanted: identified, not a gem, rare or legendary, with an affix that is
## not inherent to it (worn ones first).
func _enchantable() -> Array:
	var out: Array = []
	for it: Dictionary in (main.get("equipped") as Dictionary).values():
		if can_enchant(it):
			out.append(it)
	for it: Dictionary in _carried_items(func(x: Dictionary) -> bool: return can_enchant(x)):
		out.append(it)
	return out


func can_enchant(item: Dictionary) -> bool:
	if int(item.get("unidentified", 0)) > 0 or int(item.get("quality", 0)) < 2 or bool(_loot().call("is_gem", item)):
		return false
	var affixes: Array = item.get("affixes", [])
	for i in affixes.size():
		if not _inherent(item, int(affixes[i])):
			return true
	return false


## Whether an affix comes with the item itself: its type's inherent affixes and family, a
## legendary's own families.
func _inherent(item: Dictionary, gbid: int) -> bool:
	var loot := _loot()
	var a: Dictionary = (loot.get("affix_by_gbid") as Dictionary).get(gbid, {})
	var t: Dictionary = (loot.get("item_types") as Dictionary).get(int(item.get("type", -1)), {})
	if Array(t.get("inherent_affixes", PackedInt32Array())).has(gbid):
		return true
	var fam := int(a.get("family", -1))
	if fam != -1 and fam != 0 and (fam == int(t.get("inherent_family", -1))
			or (LootLib.is_legendary(item) and Array(item.get("legendary_families", [])).has(fam))):
		return true
	if LootLib.is_legendary(item):  # one its own turned into (loot.gd _converted)
		for own: Variant in item.get("legendary_families", []):
			for of: Variant in (loot.get("by_family") as Dictionary).get(int(own), []):
				var from := int(of["gbid"]) if of is Dictionary else int(of)
				var to := int(loot.call("_converted", from, item))
				if to != from and (to == gbid or int(loot.call("uprank", to, int(item.get("ancient", 0)))) == gbid):
					return true
	return false


func _show_enchant() -> void:
	if enchanting.is_empty():
		for item: Dictionary in _enchantable():
			_item_row(item, "", true, func() -> void:
				enchanting = item
				refresh())
		return
	var item := enchanting
	_show_chosen(item)
	var row: Dictionary = (_loot().get("by_gbid") as Dictionary).get(int(item.get("gbid", -1)), item)
	var head := Label.new()
	head.text = "%s  (%d %s; %s)" % [String(main.call("_item_name", item)), enchant_cost(item), _word("Gold"),
			_ingredients_text(_enchant_ingredients(item))]
	head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	list.add_child(head)
	if not offers.is_empty():  # choosing: the old affix or one of the two rolled
		for k in offers.size():
			var a := int(offers[k])
			_row(("= " if k == 0 else "+ ") + _affix_text(row, a, int(item.get("seed", 0))), "", true,
					func() -> void: choose_enchant(a))
		return
	var affixes: Array = item.get("affixes", [])
	var locked := int(item.get("enchanted_slot", -1))
	var need := int(_loot().call("enchant_level_needed", int(row.get("type", -1))))
	if level() < need:  # (too low a Mystic for this kind of item)
		var low := Label.new()
		low.text = "%s: %s %d" % [_word("Mystic"), _word("Level"), need]
		list.add_child(low)
	var ok: bool = level() >= need and int(main.get("gold")) >= enchant_cost(item) and _has_all(_enchant_ingredients(item))
	for i in affixes.size():
		if (locked >= 0 and i != locked) or _inherent(item, int(affixes[i])):
			continue
		_row(_affix_text(row, int(affixes[i]), int(item.get("seed", 0))), "", ok, func() -> void: enchant(item, i))


## Pays for enchanting affix i of an item and rolls two others for its place: of the replaced affix's
## group (major or minor), none of the families of the item's other affixes (the replaced one may
## come back), at its enchant level and quality, a legendary's upranked (a roll on the replaced one's
## uprank turned back into it); the second of another family than the first (else from the whole pool).
func enchant(item: Dictionary, i: int) -> bool:
	var loot := _loot()
	var affixes: Array = item.get("affixes", [])
	var by_affix: Dictionary = loot.get("affix_by_gbid")
	if not can_enchant(item) or i >= affixes.size() or _inherent(item, int(affixes[i])):
		note.text = _word("That item cannot be enchanted.")
		return false
	if level() < int(loot.call("enchant_level_needed", int(item.get("type", -1)))):
		return false
	var old := int(affixes[i])
	var families := {}
	var others: Array = []
	for j in affixes.size():
		if j != i:
			others.append(int(affixes[j]))
			LootLib._take_families(by_affix.get(int(affixes[j]), {}), families)
	var row: Dictionary = (loot.get("by_gbid") as Dictionary).get(int(item.get("gbid", -1)), item)
	var legendary := LootLib.is_legendary(row)
	var quality: int = LootLib.QUALITY_LEGENDARY if legendary else LootLib.QUALITY_RARE_4
	var group := int(by_affix.get(old, {}).get("group", -1))
	var majors := 1 if group == LootLib.GROUP_MAJOR else 0
	var minors := 1 if group == LootLib.GROUP_MINOR else 0
	var randoms := 1 if majors + minors == 0 else 0
	var at_level := _enchant_level(item)
	var rolled: Array = []
	var first_families := families.duplicate()
	var first: Array = loot.call("_draw_affixes", row, quality, majors, minors, randoms, at_level, first_families, 1, -2, others, true)
	if not first.is_empty():
		var second: Array = loot.call("_draw_affixes", row, quality, majors, minors, randoms, at_level, first_families.duplicate(), 1, -2, others, true)
		if second.is_empty():  # no affix of another family: the whole pool, the first left out
			second = loot.call("_draw_affixes", row, quality, majors, minors, randoms, at_level, families.duplicate(), 1, -2, others, true)
			second = second.filter(func(x: int) -> bool: return x != int(first[0]))
		rolled = first + second
	if legendary:
		var up := int(by_affix.get(old, {}).get("uprank", -1))
		rolled = rolled.map(func(x: int) -> int:
			var made := int(loot.call("uprank", x, int(item.get("ancient", 0))))
			return old if made == up or x == up else made)
	if rolled.is_empty():
		note.text = _word("That item cannot be enchanted.")
		return false
	if not _pay(enchant_cost(item), _enchant_ingredients(item)):
		return false
	var made := item.duplicate()
	made["enchanted_slot"] = i
	made["enchants"] = int(item.get("enchants", 0)) + 1
	main.call("replace_item", item, made)
	enchanting = made
	offers = [int(affixes[i])] + rolled
	_sound(SOUND_ENCHANT)
	main.call("serve", artisan, "work")
	refresh()
	return true


func choose_enchant(gbid: int) -> void:
	var item := enchanting
	var affixes: Array = (item.get("affixes", []) as Array).duplicate()
	affixes[int(item["enchanted_slot"])] = gbid
	var row: Dictionary = (_loot().get("by_gbid") as Dictionary).get(int(item.get("gbid", -1)), item)
	var made: Dictionary = _loot().call("restore", row, affixes, int(item.get("seed", 0)), int(item.get("ancient", 0)),
			int(item.get("item_level", 0)))
	for k: String in ["gems", "enchanted_slot", "enchants", "augment", "augment_stat", "worn", "look", "no_level", "crafted"]:
		if item.has(k):
			made[k] = item[k]
	if made.has("crafted"):
		_loot().call("vary", made)
	if int(item.get("quality", 0)) == 2 and main.get("names_from_affixes") != null:  # it keeps its name
		made.merge(main.names_from_affixes.rare_parts(item), true)
	main.call("replace_item", item, made)
	enchanting = made
	offers = []
	main.call("achieve", AchievementsLib.ENCHANT, int(made.get("gbid", -1)), {"item": made})
	if (main.get("equipped") as Dictionary).values().any(func(o: Dictionary) -> bool: return is_same(o, made)):
		main.achievements.worn_changed({})
	note.text = "%s: %s" % [_word("Enchant"), _affix_text(row, gbid, int(made.get("seed", 0)))]
	_sound(SOUND_DONE[2])
	main.call("artisan_done")
	refresh()
