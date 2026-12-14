## The developer tools' Quests tab: every quest the loaded hero has (the story's, the side quests and
## events started), each with its step and that step's objectives, what is counted of each and
## whether it is met, refreshed while the tab is shown. A quest picked lists its steps in order; a
## step activated (double-click, or "Set step") moves the quest there as the console's "quest" does.
## Ours: the engine's dev tool, not the game's.
extends RefCounted

const QuestsLib := preload("res://viewer/quests.gd")
const REFRESH := 0.5             # seconds between looks while the tab is shown

var main: Node = null
var tree: Tree = null
var steps_list: ItemList = null
var summary: Label = null
var show_done: CheckBox = null
var picked := ""                 # the quest whose steps are listed
var shown_key := ""              # what the tree shows now (rebuilt only when it changes)


## The tab's controls: the quests above, the picked quest's steps below.
func build_tab(box: VBoxContainer) -> void:
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var row := HBoxContainer.new()
	summary = Label.new()
	summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(summary)
	show_done = CheckBox.new()
	show_done.text = "Complete too"
	show_done.toggled.connect(func(_on: bool) -> void: refresh(true))
	row.add_child(show_done)
	box.add_child(row)
	tree = Tree.new()
	tree.columns = 2
	tree.hide_root = true
	tree.custom_minimum_size.y = 320
	tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tree.set_column_expand(1, false)
	tree.set_column_custom_minimum_width(1, 90)
	tree.item_selected.connect(func() -> void:
		var it := tree.get_selected()
		while it != null and it.get_parent() != tree.get_root():
			it = it.get_parent()
		if it != null:
			picked = String(it.get_metadata(0))
			_list_steps())
	box.add_child(tree)
	var steps_row := HBoxContainer.new()
	var steps_title := Label.new()
	steps_title.text = "Steps of the picked quest (* current)"
	steps_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	steps_row.add_child(steps_title)
	var set_button := Button.new()
	set_button.text = "Set step"
	set_button.pressed.connect(func() -> void:
		var sel := steps_list.get_selected_items()
		if not sel.is_empty():
			_set_step(int(sel[0])))
	steps_row.add_child(set_button)
	box.add_child(steps_row)
	steps_list = ItemList.new()
	steps_list.custom_minimum_size.y = 200
	steps_list.item_activated.connect(_set_step)
	box.add_child(steps_list)
	var timer := Timer.new()
	timer.wait_time = REFRESH
	timer.autostart = true
	timer.timeout.connect(func() -> void:
		if box.is_visible_in_tree():
			refresh())
	box.add_child(timer)


func _quests() -> Object:
	return main.get("quests") if main != null else null


## A quest text (its name, an objective's description) in the viewer's language, "" when none.
func _text(quest: String, label: String) -> String:
	var tracker: Object = main.get("quest_tracker")
	return String(tracker.call("_text", quest, label)) if tracker != null else ""


func _name(quest: String) -> String:
	var n := _text(quest, "Name")
	var file := quest.get_file().get_basename()
	return file if n.is_empty() else "%s  (%s)" % [n, file]


## The quests the hero has, the story's in their order first, then the rest by name.
func _listed(quests: Object) -> Array:
	var state: Dictionary = quests.get("state")
	var story: Array = quests.get("story")
	var out: Array = []
	for q: String in story:
		if state.has(q):
			out.append(q)
	var rest: Array = state.keys().filter(func(q: String) -> bool: return not story.has(q))
	rest.sort()
	out.append_array(rest)
	if not show_done.button_pressed:
		out = out.filter(func(q: String) -> bool: return int(state[q]) != QuestsLib.DONE)
	return out


## One line per objective of a set: met or not, its description (else its kind and targets), the
## count so far of the needed.
func _objective_lines(quests: Object, quest: String, step: int, set_index: int, s: Dictionary) -> Array:
	var out: Array = []
	for o: Dictionary in s["objectives"]:
		var text := _text(quest, "Objective%dDesc" % int(o["uid"]))
		if text.is_empty():
			var what: Array = []
			for t: Variant in o["targets"]:
				if not String(t).is_empty():
					what.append(String(t).get_file())
			if not String(o["text_1"]).is_empty():
				what.append(String(o["text_1"]))
			text = "kind %d %s" % [int(o["kind"]), " ".join(what)]
		var need := int(quests.call("_needed", o))
		var have := int((quests.get("progress") as Dictionary).get("%s|%d|%d|%d" % [quest, step, set_index, int(o["uid"])], 0))
		var met := have >= need or bool(quests.call("_met", o))
		out.append("%s %s%s%s" % ["[x]" if met else "[ ]", text, " (%d/%d)" % [mini(have, need), need] if need > 1 else "",
				"  (hidden)" if bool(o.get("hidden", false)) else ""])
	return out


## Rebuilds the tree when what it would show has changed (the selection kept).
func refresh(force := false) -> void:
	var quests := _quests()
	if quests == null or tree == null:
		return
	var state: Dictionary = quests.get("state")
	var rows: Array = []  # [quest, step text, [set lines...]]
	for q: String in _listed(quests):
		var step := int(state[q])
		var step_text := "complete" if step == QuestsLib.DONE else ("waiting" if step == QuestsLib.START
				else "%d %s" % [step, quests.call("step_name", q)])
		var sets: Array = (quests.call("info", q) as Dictionary).get("unassigned", []) if step == QuestsLib.START \
				else ([] if step == QuestsLib.DONE else quests.call("_sets_of", q, step))
		var set_lines: Array = []
		for si in sets.size():
			set_lines.append(_objective_lines(quests, q, step, si, sets[si]))
		rows.append([q, step_text, set_lines])
	var key := str(rows)
	var current := String(quests.call("current_quest"))
	summary.text = "%d quests shown; current: %s" % [rows.size(), "(none)" if current.is_empty() else current.get_file().get_basename()]
	if key == shown_key and not force:
		return
	shown_key = key
	tree.clear()
	var root := tree.create_item()
	for r: Array in rows:
		var it := tree.create_item(root)
		it.set_text(0, _name(String(r[0])))
		it.set_metadata(0, r[0])
		it.set_text(1, String(r[1]))
		if String(r[0]) == current:
			it.set_custom_color(0, Color(1.0, 0.85, 0.4))
		var sets: Array = r[2]
		for si in sets.size():
			var parent := it
			if sets.size() > 1:  # a step with several ways on: each set apart (any one moves it on)
				parent = tree.create_item(it)
				parent.set_text(0, "or set %d" % si)
			for line: String in sets[si]:
				var o := tree.create_item(parent)
				o.set_text(0, line)
				if line.begins_with("[x]"):
					o.set_custom_color(0, Color(0.55, 0.55, 0.55))
		if String(r[0]) == picked:
			it.select(0)
	_list_steps()


## The picked quest's steps in order, the current one marked.
func _list_steps() -> void:
	var quests := _quests()
	steps_list.clear()
	if quests == null or picked.is_empty():
		return
	var cur := int((quests.get("state") as Dictionary).get(picked, QuestsLib.START))
	for st: int in quests.call("step_order", picked):
		var info: Dictionary = quests.call("step_info", picked, st)
		steps_list.add_item("%s %4d  %s" % ["*" if st == cur else " ", st, String(info.get("name", ""))])
		steps_list.set_item_metadata(steps_list.item_count - 1, st)


func _set_step(row: int) -> void:
	if picked.is_empty() or main == null:
		return
	var step := int(steps_list.get_item_metadata(row))
	var console: Object = main.get("dev_console")
	var said := String(console.call("run", "quest %s %d" % [picked.get_file().get_basename(), step]))
	summary.text = said
	refresh(true)
