## The rifts' windows as the game shows them: the obelisk's choice (TieredRifts_Entry.ui: a Nephalem rift, or a
## greater one of a level, empowered for its row's gold), Urshi's gems (TieredRifts_Upgrade.ui: a gem picked, its
## chance, the try) and the finished greater rift's page (GreaterRifts_VictoryScreen.ui: its level and time, what it
## gave, the hero's best). The rules are main.gd's and legendary_gems.gd's. Ours: that the page's experience and gold are all the hero took in the rift.
extends "res://viewer/game_window.gd"

const LegendaryGemsLib := preload("res://viewer/legendary_gems.gd")
const PALE := Color(0.95, 0.85, 0.65)
const GEM_COLUMNS := 5
const GEM_ROWS := 3
const GEM_CELL := 53.0

var main: Node
var dialog: Control
var greater := false
var level := 1
var empowered := false
var gem := ""                       # the gem picked (its item name)
var gem_page := 0
var trying := false
var result := ""


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func close() -> void:
	visible = false
	trying = false
	_clear()
	if dialog != null and is_instance_valid(dialog):
		dialog.queue_free()
	dialog = null


func _open(name: String, root: String, ground: String, blinkers := false) -> bool:
	close()
	if UiDialogLib.game == null:
		return false
	dialog = UiDialogLib.build(name, "", [], blinkers)
	if dialog == null:
		return false
	add_child(dialog)
	dialog.show_node(root, true)
	var base: Control = dialog.node(ground)
	if base != null:
		base.mouse_filter = Control.MOUSE_FILTER_STOP  # clicks on the window stay off the world
	visible = true
	return true


## A text of a list by its label's hash (its label is not known), in the hero's language, without its marks.
func _by_hash(list: String, h: int) -> String:
	var journal: Object = main.get("journal")
	return String(journal.call("plain", journal.call("text_by", list, h))) if journal != null else ""


func _key(key: String) -> String:
	return UiDialogLib.text_of_key(key)


func _icon(item: Dictionary) -> Texture2D:
	return main.get("inventory_panel").call("icon", item) if not item.is_empty() else null


# --- the obelisk ---

const ENTRY := "rift_dialog_mainPage"
const TEXT_CHOOSE := 2741186410
const TEXT_NEPHALEM := 2781924043
const TEXT_GREATER := 3009159263
const TEXT_EMPOWERED := 499462817

func open_entry() -> bool:
	if not _open("TieredRifts_Entry", ENTRY, "MainBG"):
		return false
	level = _top_level()
	greater = false
	empowered = false
	dialog.show_node("click_eater", false)
	dialog.on("accept_Button", _enter)
	_entry()
	return true


func _top_level() -> int:
	return clampi(int(main.call("rift_unlocked")), 1, maxi((main.get("rift_tiers") as Array).size(), 1))


func _enter() -> void:
	var tier := level if greater else 0
	var more := empowered
	close()
	main.call("_start_rift", tier, more)


func _entry() -> void:
	_clear()
	var keys := int(main.call("keystones"))
	for pair: Array in [["NephalemRiftButton", "Nephalem", false, true], ["GreaterRiftButton", "Greater", true, keys > 0]]:
		var button := dialog.node(pair[0]) as TextureRect
		var on: bool = pair[3]
		if button != null:
			button.texture = UiDialogLib.frame("UI:TieredRiftsButton_%s%s" % [pair[1],
					"Disabled" if not on else "Down" if greater == pair[2] else "Up"])
		var at: Rect2 = dialog.canvas_rect(pair[0])
		_line(dialog, _key("NephalemRift:TieredRift%sTitle" % pair[1]), Rect2(at.position + Vector2(20, 20), Vector2(at.size.x - 40, 30)),
				15, Color.WHITE if on else Color(0.5, 0.5, 0.5))
		if on:
			_press(dialog, at, func() -> void:
				greater = pair[2]
				_entry())
	var need := dialog.node("CurrencyTitle") as Label
	if need != null:
		need.visible = keys <= 0
		need.text = _key("NephalemRift:TieredRiftGreaterRequirement").replace("{s1}", String(main.call("_item_name", {"name": main.get("KEYSTONE")})))
		need.add_theme_font_size_override("font_size", 11)
	for part: String in ["Default", "Nephalem", "Greater"]:
		var ground: Control = dialog.node("DescriptionBG" + part)
		if ground != null:
			ground.visible = part == ("Greater" if greater else "Nephalem")
			ground.modulate.a = 1.0
	dialog.show_node("EmpoweredRiftToggleWrapper", false)
	var says := _by_hash("NephalemRift", TEXT_NEPHALEM if not greater else TEXT_EMPOWERED if empowered else TEXT_GREATER)
	var text := dialog.node("description_text") as Label
	if text != null:
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text.text = says
		text.add_theme_font_size_override("font_size", 11)  # (ours: the file's size is hard to read here)
	if not greater:
		return
	var pick := OptionButton.new()
	for tier in range(_top_level(), 0, -1):  # the highest first
		pick.add_item(String(main.call("rift_word", tier)), tier)
	pick.selected = pick.get_item_index(level)
	pick.item_selected.connect(func(n: int) -> void:
		level = pick.get_item_id(n)
		_entry.call_deferred())
	_put(dialog, pick, dialog.canvas_rect("RiftTierLevelCombo"))
	var cost := int(main.call("empower_cost", level))
	if cost <= 0:
		empowered = false
		return
	var rich := int(main.get("gold")) >= cost
	empowered = empowered and rich
	var box := CheckBox.new()
	box.text = "%s: %s" % [_key("NephalemRift:EmpowerRiftToggle"), _grouped(cost)]
	box.add_theme_font_size_override("font_size", 12)
	box.disabled = not rich
	box.button_pressed = empowered
	box.toggled.connect(func(now: bool) -> void:
		empowered = now
		_entry.call_deferred())
	_put(dialog, box, Rect2(dialog.canvas_rect("EmpoweredRiftToggleWrapper").position + Vector2(24, 0), Vector2(250, 22)))


static func _grouped(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = " " + s.right(3) + out
		s = s.left(s.length() - 3)
	return ("-" if n < 0 else "") + s + out


# --- Urshi ---

func _tries() -> int:
	return int((main.get("rift") as Dictionary).get("gem_tries", 0))


func _tier() -> int:
	return int((main.get("rift") as Dictionary).get("tier", 0))


func open_gems() -> bool:
	if _tries() <= 0 or not _open("TieredRifts_Upgrade", "tieredrifts_upgrade_mainPage", "gemUpgradePane.unnamed26", true):
		return false
	gem = ""
	gem_page = 0
	result = ""
	dialog.on("upgrade_button", _try)
	dialog.show_node("rewardChoicePane", false)
	dialog.show_node("FailureNotification", false)
	var night := ColorRect.new()  # the ground behind the rings (ours: the game has a starry model there)
	night.color = Color(0.02, 0.03, 0.09, 0.97)
	night.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dialog.place(night, dialog.canvas_rect("gemUpgradePane.Starfield"))
	night.get_parent().move_child(night, 0)
	_gems()
	return true


## The hero's gems whose rank can still rise, the highest first.
func _gem_rows() -> Array:
	var had: Dictionary = main.call("_legendary_gems_had")
	var gems: Object = main.get("legendary_gems")
	var out: Array = had.values().filter(func(r: Dictionary) -> bool:
		return LegendaryGemsLib.can_rise(int(gems.call("rank_of", r)), int(r.get("jewel_max_rank", 0))))
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var x := int(gems.call("rank_of", a))
		var y := int(gems.call("rank_of", b))
		return x > y if x != y else String(a["name"]) < String(b["name"]))
	return out


func _gems() -> void:
	_clear()
	var rows := _gem_rows()
	var gems: Object = main.get("legendary_gems")
	var picked: Dictionary = {}
	for r: Dictionary in rows:
		if String(r["name"]) == gem:
			picked = r
	var rank := int(gems.call("rank_of", picked)) if not picked.is_empty() else 0
	dialog.show_node("selectText", picked.is_empty() and result.is_empty())
	dialog.set_text("gemNameText", String(main.call("_item_name", picked)) if not picked.is_empty() else "")
	dialog.set_text("gemLevelText", (_by_hash("Vendor", 3884062508)).replace("{s1}", str(rank)) if not picked.is_empty() else "")
	for n: String in ["gemLevelText", "gemUpgradeChance", "gemStatusText"]:  # (a try's end leaves them faded)
		dialog.node(n).modulate.a = 1.0
	dialog.set_text("gemUpgradeChance", _key("Vendor:JewelUpgradeChance").replace("{s1}",
			"%d%%" % roundi(100.0 * LegendaryGemsLib.upgrade_chance(_tier(), rank))) if not picked.is_empty() else "")
	dialog.set_text("gemStatusText", result)
	dialog.show_node("NoDeathBonusRollMessage", int((main.get("rift") as Dictionary).get("deaths", 0)) <= 0)
	dialog.set_text("NoDeathBonusRollMessage", String(main.call("plain_text", _key("NephalemRift:TieredRiftRewardNoDeathBonus"))))
	dialog.set_text("upgrade_button", "%s (%d)" % [_by_hash("Vendor", 2697392063), _tries()])
	var button := dialog.node("upgrade_button") as TextureButton
	if button != null:
		button.disabled = picked.is_empty() or trying
	if not picked.is_empty():
		_picture(dialog, _icon(picked), dialog.canvas_rect("gemUpgradePane.item_button"))
	var list: Rect2 = dialog.canvas_rect("items_list")
	var pages := maxi(ceili(float(rows.size()) / (GEM_COLUMNS * GEM_ROWS)), 1)
	gem_page = clampi(gem_page, 0, pages - 1)
	for n in GEM_COLUMNS * GEM_ROWS:
		var k := gem_page * GEM_COLUMNS * GEM_ROWS + n
		if k >= rows.size():
			break
		var r: Dictionary = rows[k]
		var cell := Rect2(list.position + Vector2(n % GEM_COLUMNS, n / GEM_COLUMNS) * GEM_CELL, Vector2(47, 47))
		_picture(dialog, UiDialogLib.frame("UI:TieredRifts_listBackground"), Rect2(cell.position + Vector2(5, 5), Vector2(41, 41)))
		if String(r["name"]) == gem:
			_picture(dialog, UiDialogLib.frame("UI:TieredRifts_listHighlight"), Rect2(cell.position + Vector2(5, 5), Vector2(42, 42)))
		_picture(dialog, _icon(r), Rect2(cell.position + Vector2(8, 8), Vector2(34, 34)))
		_line(dialog, str(int(gems.call("rank_of", r))), Rect2(cell.position + Vector2(24, 30), Vector2(20, 14)), 11, Color.WHITE,
				HORIZONTAL_ALIGNMENT_RIGHT)
		_press(dialog, cell, func() -> void:
			if trying:
				return
			gem = String(r["name"])
			result = ""
			_gems()
			dialog.play("OnSelect"), String(main.call("item_text", r)))
	if pages > 1:  # the list scrolls in the game; pages here (ours)
		for turn: int in [-1, 1]:
			var arrow := _press(dialog, Rect2(list.position + Vector2(-16 if turn < 0 else list.size.x - 2, 66), Vector2(18, 30)), func() -> void:
				gem_page = wrapi(gem_page + turn, 0, pages)
				_gems())
			arrow.text = "‹" if turn < 0 else "›"


## A try: the signs light up one after another, then the gem's rank rises or not; with no try left the window goes.
func _try() -> void:
	if trying or gem.is_empty() or _tries() <= 0:
		return
	var row: Dictionary = (main.call("_legendary_gems_had") as Dictionary).get(gem, {})
	if row.is_empty():
		return
	trying = true
	result = ""
	_gems()
	var of: Dictionary = main.get("rift")
	of["gem_tries"] = _tries() - 1
	var rose := bool(main.call("upgrade_gem", row, _tier()))
	var mine := dialog
	if mine.play("OnUpgrade"):  # the signs light up one after another, as the file has it
		await get_tree().create_timer(float(mine.boards["onupgrade"]["length"])).timeout
		if dialog == null or dialog != mine:
			return
	trying = false
	result = _key("Vendor:JewelUpgradeSuccess" if rose else "Vendor:JewelUpgradeFailure")
	_gems()
	mine.play("OnRankReveal")
	if _tries() <= 0:
		await get_tree().create_timer(2.0).timeout
		if dialog != null and dialog == mine:
			close()


# --- the finished greater rift ---

func open_victory(tier: int, took: float, cap: int) -> bool:
	if visible or not _open("GreaterRifts_VictoryScreen", "GreaterRifts_VictoryScreen", "frame_background"):
		return false  # (Urshi's window open: it is not taken away)
	var of: Dictionary = main.get("rift")
	var hero: Dictionary = main.get("current_hero")
	dialog.on("button_exit", close)
	dialog.on("CloseButton", close)
	for n: String in ["ChallengeRift_CompletedTime", "ChallengeRift_Time", "ChallengeMode_LeaderboardButton", "FriendsTitle",
			"Player2", "Player3", "Player4", "Player1Clan", "ItemContainer.Item"]:
		dialog.show_node(n, false)
	dialog.set_text("RiftLevelText", _key("NephalemRift:Victory_Tier").replace("{s1}", str(tier)))
	dialog.set_text("TimeText", _clock(took))
	if took > float(main.call("_greater_rift_time")):
		dialog.show_node("CompletedText", false)
	dialog.set_text("GoldRewards", _by_hash("NephalemRift", 3924878795) + " " + _grouped(maxi(int(main.get("gold")) - int(of.get("gold0", 0)), 0)))
	dialog.set_text("XPRewards", _by_hash("NephalemRift", 3541921037) + " " + _grouped(int(of.get("xp", 0))))
	dialog.set_text("MaxBloodshardText", _by_hash("NephalemRift", 2021853700).replace("{s1}", str(cap)) if cap > 0 else "")
	dialog.set_text("Player1Name", String(hero.get("name", "")))
	var face: Callable = main.get("talk").get("portrait_of")
	if face.is_valid() and main.get("walker") != null:
		_picture(dialog, face.call(main.get("walker")), dialog.canvas_rect("Player1Portrait"))
	var best := int(hero.get("rift_best", 0))
	dialog.show_node("Right_Frame", best > 0)
	if best > 0:
		var at: Rect2 = dialog.canvas_rect("PersonalList")
		_picture(dialog, UiDialogLib.frame("UI:GreaterRifts_Reward_ListBackground_p2"), at)
		_line(dialog, String(hero.get("name", "")), Rect2(at.position + Vector2(6, 0), Vector2(150, 19)), 11, PALE, HORIZONTAL_ALIGNMENT_LEFT)
		_line(dialog, str(best), Rect2(at.position + Vector2(158, 0), Vector2(46, 19)), 11, PALE)
		if hero.has("rift_best_time"):
			_line(dialog, _clock(float(hero["rift_best_time"])), Rect2(at.position + Vector2(205, 0), Vector2(49, 19)), 11, PALE)
	return true


## A set dungeon's page (ConsoleSetDungeonCompletion.ui): its set's two objectives, the kills, all the kills, and the
## time it was given and took; each ticked or crossed as the game's flags of it stand.
func open_set_result() -> bool:
	if visible or not _open("ConsoleSetDungeonCompletion", "ConsoleSetDungeon_Completion_main", "Content"):
		return false
	var quests: Object = main.get("quests")
	var tracker: Object = main.get("quest_tracker")
	var stem := String(main.get("current_hero").get("world", "")).get_file().get_basename()
	var mark := "Sets_" + stem.get_slice("SetDung_", 1)
	var flags: Dictionary = quests.get("flags")
	var path := "Quest\\" + stem
	dialog.on("OkButton", close)
	dialog.show_node("LightBox", true)
	var won := flags.has(mark + "_Won")
	var full := flags.has(mark + "_Won_Full")
	dialog.show_node("BasicHeader", not full)
	dialog.show_node("MasteryHeader", full)
	dialog.show_node("MasteryNotification", not full)  # (its words urge to master the dungeon)
	for row: Array in [["SetObjective1", "_Bonus1", flags.has(mark + "_Obj1_Complete")], ["SetObjective2", "_Bonus2", flags.has(mark + "_Obj2_Complete")],
			["GeneralObjective", "_Kill", won], ["GeneralObjectiveMasteryKill", "_Master", full]]:
		dialog.set_text(row[0] + ".Description", String(tracker.call("set_text_of", path + String(row[1]) + ".qst")))
		dialog.show_node(row[0] + ".CheckboxSuccess", row[2])
		dialog.show_node(row[0] + ".CheckboxFailed", not row[2])
	dialog.show_node("PlayerNamesHelped", false)
	dialog.show_node("OkButton", false)  # (a pad's button)
	var ok := Button.new()
	ok.text = "OK"
	ok.flat = true
	ok.add_theme_font_size_override("font_size", 16)
	ok.pressed.connect(close)
	var at: Rect2 = dialog.canvas_rect("OkButton")
	_put(dialog, ok, Rect2(at.position - Vector2(15, 0), at.size + Vector2(30, 0)))
	dialog.set_text("List.Description", _by_hash(SET_WORDS, 2614570601 if full else 2614570600 if won else 2614570599))
	var goal: float = main.get("scripting").call("_timed_length", stem + "_TimedEvent")
	var took := (Time.get_ticks_msec() - int(main.get("rules_began"))) / 1000.0
	dialog.show_node("GeneralObjectivePlayerTime.CheckboxSuccess", took < goal)
	dialog.show_node("GeneralObjectivePlayerTime.CheckboxFailed", took >= goal)
	dialog.set_text("GoalTime", _by_hash(SET_WORDS, 2560208118).replace("{s1}", _clock(goal)))
	dialog.set_text("PlayerTime", _by_hash(SET_WORDS, 1121793308).replace("{s1}", _clock(minf(took, goal))))
	var page := dialog
	get_tree().create_timer(0.05).timeout.connect(func() -> void:  # (once its texts have their sizes)
		if is_instance_valid(page):
			_close_up(page))
	return true


const SET_WORDS := "p4_SetDung_Completion"


## The page's list, one under another by what each now holds: a text's lines, a row's box at least.
func _close_up(page: Control) -> void:
	var list: Control = page.node("Content.List") if is_instance_valid(page) else null
	if list == null:
		return
	var y := 0.0
	for c: Control in list.get_children().filter(func(n: Node) -> bool: return n is Control and (n as Control).visible):
		c.position.y = y
		var texts: Array = c.find_children("*", "Label", true, false).filter(func(l: Label) -> bool: return l.is_visible_in_tree() and not l.text.is_empty())
		if c is Label:
			texts.append(c)
		var high := c.size.y if texts.is_empty() else 0.0
		for l: Label in texts:
			l.vertical_alignment = VERTICAL_ALIGNMENT_TOP  # (centred, its lines would stand over the row's edge)
			var own := l.global_position.y - c.global_position.y if l != c else 0.0
			high = maxf(high, own + l.get_line_count() * l.get_line_height() + 4.0)
		if String(c.name).contains("Objective") and not String(c.name).contains("Title"):
			high = maxf(high, 46.0)
		y += high


static func _clock(s: float) -> String:
	return "%d:%02d" % [int(s) / 60, int(s) % 60]
