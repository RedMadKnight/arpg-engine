## Talking to a friendly actor: its conversations (D3Game.conversations_with / conversation_info),
## their lines' texts (StringList Conv_<name>.stl, labels Line<uid> with class and gender suffixes,
## as d3sno text.line_labels) and voices (Audio.voice_stream).
##
## An NPC with conversation lists (scripting.npc_talk, the game's rules): a click plays its important
## conversation at once, else opens a menu of those of kinds 2, 6, 7, 10, 11, 12, 13. Ours, an actor
## with no list: a click on one with talk-menu conversations (kinds 10 talk menu gossip, 11 quest
## standard) opens a menu above it, one entry per conversation; otherwise it speaks one of its other
## conversations (2 ambient float, 9 ambient gossip, 12 quest float, 13 quest event). A conversation
## with no line to show (no text in any locale, no voice) is left out. The lines
## of a conversation follow each other; each shows over its speaker's head for its display time (the
## English time of the line's variant for the hero's class and gender), with its voice when the
## conversation's voice bank has it.
extends Node

const QuestTrackerLib := preload("res://viewer/quest_tracker.gd")
const MENU_KINDS := [10, 11]
const LIST_MENU_KINDS := [2, 6, 7, 10, 11, 12, 13]  # an NPC with lists: its talk menu
const SPOKEN_KINDS := [2, 9, 12, 13, 6]
const NODE_CONDITIONAL := [1, 6]
const NODE_PARTICIPANT := 6
const NODE_LINE_GROUP := 3
const NODE_RANDOM := 4
const NODE_LINE := 5
const ENGLISH := 2           # display-time locale slot of enUS
const ANY_CLASS := 7         # Switch: the class count means any
const ANY_GENDER := 2
# text.py CONVERSATION_CLASSES without its leading "": a line's class index picks one
const CLASSES := ["DHunter", "Barb", "Wiz", "WitchDoc", "Monk", "Crusader", "Necromancer"]
const HERO_CLASSES := {"demonhunter": 0, "barbarian": 1, "wizard": 2, "witchdoctor": 3, "monk": 4,
		"crusader": 5, "necromancer": 6}
## Speaker codes past the NPCs' (1..5): the followers.
const FOLLOWER_SPEAKERS := {6: "Hireling_Templar", 7: "Hireling_Scoundrel", 8: "Hireling_Enchantress"}
var follower: Callable  # main.gd: the hired follower's node, null when none is with the hero
const MENU_TEXT := 48        # characters of a line shown as a menu entry
const LABEL_PIXEL := 0.02
## Priority, interruption and range (D3_opis braki 46; the game's fixed rules by conversation kind):
## a kind's priority (TYPE_PRIORITY by kind 0..13); a start carries a number priority (a click: 0)
## and whether the player started it. A start beside a running conversation: kinds 7, 12, 13 skip the
## test; otherwise the running one is kept and the new one refused when the new kind's priority is
## lower, or equal while the running kind does not interrupt its equal (only 1 does) and the running
## number priority is at least the new one, unless the start is forced, or player-started while the
## running kind yields to the player (YIELDS_TO_PLAYER). A conversation heard ends: close-range kinds
## (9, 10, 11) when the hero is farther than CLOSE_REACH from the primary NPC, long-range kinds (2..7)
## farther than LONG_REACH, the others farther than FAR_REACH (no limit when the NPC is the hero).
## Flags: bit 14 never repeat (refused once heard), the player flag (+0x28) set as it starts, when it
## is marked heard; at its end, finished or cut short, its piggyback conversation starts with the same
## number priority (its primary NPC present) and its boss encounter (+0x108) is due (`boss_due`).
## Ours: one conversation at a time (the game runs several: a kept one with no shared speaker goes on
## beside the new one, here the new one takes its place); the global kinds (1, 6, 7, 12, 13) never end
## by distance; a script's lines (`scripted_line`, a hero in a scripted sequence) are always in range;
## a conditional branch asks its conversation's own script (ConvConditional<n>: `condition`, main.gd) once, as the
## conversation begins; a node that checks a conversation variable (`vars`: kept while the game runs, ours) is left out
## when it does not hold, looked at as the conversation begins, and a line said sets its own; a line said to
## another NPC turns the speaker to it, one to the hero after that back to the hero (`turn_of`), and as the
## conversation ends each stands as it stood (ours); no cancel for combat (bit 15), no operate speaker on begin (bit 11), no callout cooldowns.
const TYPE_PRIORITY := [0, 0, 1, 1, 2, 2, 3, 3, 4, 5, 5, 5, 6, 6]
const BESIDE_ANYTHING := [7, 12, 13]
const INTERRUPTS_EQUAL := [1]
const YIELDS_TO_PLAYER := [0, 2, 3, 4, 5, 6, 7, 9, 10, 11, 12, 13]
const RESTS_CALLOUTS := [6, 7, 10, 11, 12, 13]  # after one of these no callout or banter for `callout_delay` (braki 46)
var callout_delay := 30.0  # the globals' callout delay after conversation (30; seconds: our reading)
var callouts_rest := 0     # ticks (ms)
const GLOBAL_KINDS := [1, 6, 7, 12, 13]
const CLOSE_RANGE_KINDS := [9, 10, 11]
const LONG_RANGE_KINDS := [2, 3, 4, 5, 6, 7]
const HEARD_FAR_KINDS := [0, 1, 8, 12, 13]  # begun within FAR_REACH of the hero, the others within LONG_REACH
const CLOSE_REACH := 20.0
const LONG_REACH := 60.0
const FAR_REACH := 90.0
const FLAG_NEVER_REPEAT := 1 << 14
var scripted_line := false  # a script's conversation (a scene's line): plays out wherever the hero is
var current_kind := -1      # the running conversation's kind
var current_priority := 0   # its number priority
var condition: Callable     # main.gd: whether a conversation's condition n holds for its NPC
var was_heard: Callable     # main.gd: whether the hero has heard a conversation (quests.heard)

var vars := {}              # a conversation variable's gbid -> its value (0 unset)
var turn_of: Callable       # main.gd: turns an actor to a place or a yaw; gives the yaw it had (or was turning to), null when it may not turn now
var turned := {}            # the actors turned to one another in this conversation -> the yaw they had
var turning_back := {}      # those still to turn back (busy when it ended) -> that yaw

signal boss_due(encounter: String)  # a conversation with a boss encounter ended: the fight begins

signal finished
signal started(conversation: String)  # a conversation begins
signal played(conversation: String)  # a conversation ended (or was cut short): it counts as heard

var subtitles := true  # the Quest Dialog Subtitles option: the words above the speaker
var g: Object = null
var audio: Node = null
var locale := ""
var hero: Node3D = null
var hero_name := ""
var listener: Node3D = null   # the actor clicked
var actors: Array[Node3D] = []
var queue: Array = []
var bubble: Label3D = null
var line_left := -1.0
var menu: CanvasLayer = null  # the talk menu (_open_menu)
var menu_names: Array[String] = []
var strings_cache := {}
var current := ""  # the conversation being played
var boxed := false  # a conversation chosen in the talk menu: its lines also in the game's box
var box: Control = null  # the game's conversation box (ConversationDialog.ui), once the game is open
var box_holder: Control = null
## The box's portrait: the speaker's own picture in the game's files (its actor's Portrait Image, braki2 286),
## by its actor, wherever it is. One whose actor names none has no picture.
var portrait: TextureRect = null
var portrait_of: Callable  # main.gd: a speaker -> its picture (Texture2D), null when none
var gesture_of: Callable  # main.gd: a speaker makes a line's gesture (a node's dwAnimTag: a nod, a wave, a shrug)
var name_of: Callable  # main.gd: a speaker's name (the hero's, or its actor's display name)
## A speaker not in the world (Cain reading his journal far from Cain, an NPC of another act): a node that
## only bears its actor, for its name and its portrait. `is_actor`: main.gd, whether the game has it.
var is_actor: Callable
var stand_ins := {}  # actor -> its node (this conversation's)


func _stand_in(actor: String) -> Node3D:
	if actor.is_empty() or not is_actor.is_valid() or not bool(is_actor.call(actor)):
		return null
	if stand_ins.has(actor) and is_instance_valid(stand_ins[actor]):
		return stand_ins[actor]
	var piece := Node3D.new()
	piece.set_meta("actor", actor)
	piece.set_meta("stand_in", true)
	add_child(piece)
	stand_ins[actor] = piece
	return piece


func _clear_stand_ins() -> void:
	for p: Variant in stand_ins.values():
		if is_instance_valid(p):
			(p as Node).queue_free()
	stand_ins.clear()
const UiDialogLib := preload("res://viewer/ui_dialog.gd")


func _class_index() -> int:
	return HERO_CLASSES.get(preload("res://viewer/skills.gd").class_word(hero_name), -1)


func _hero_gender() -> String:
	return "F" if hero_name.to_lower().contains("female") else "M"


## The talk an actor offers: the menu conversations and the spoken ones, as conversations_with entries
## where it is the primary NPC.
## `allowed` (set by the viewer: scripting.conversation_allowed) leaves out what the progress and the
## conversations heard do not offer yet.
var allowed: Callable
## `npc_talk` (set by the viewer: scripting.npc_talk): an NPC's conversations from its lists and the
## important one; an NPC with no list goes by `allowed`.
var npc_talk: Callable


func offers(actor: String, piece: Node3D = null) -> Dictionary:
	var menu_list := []
	var spoken := []
	if g == null:
		return {"menu": menu_list, "spoken": spoken, "important": ""}
	if piece != null and npc_talk.is_valid():
		var t: Dictionary = npc_talk.call(piece)
		if bool(t.get("lists", false)):
			for name: String in t["conversations"]:
				var kind := int(t["kinds"].get(name, -1))
				if kind in LIST_MENU_KINDS and _has_lines(name):
					menu_list.append({"name": name, "kind": kind})
			var important := String(t.get("important", ""))
			if not important.is_empty() and not _has_lines(important):
				important = ""
			return {"menu": menu_list, "spoken": spoken, "important": important}
	for c: Dictionary in g.call("conversations_with", actor):
		if int(c.get("role", -1)) != 0:
			continue
		if allowed.is_valid() and not bool(allowed.call(c, piece)):
			continue
		var kind := int(c.get("kind", -1))
		if not (kind in MENU_KINDS or kind in SPOKEN_KINDS) or not _has_lines(String(c.get("name", ""))):
			continue
		if kind in MENU_KINDS:
			menu_list.append(c)
		else:
			spoken.append(c)
	spoken.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return SPOKEN_KINDS.find(int(a["kind"])) < SPOKEN_KINDS.find(int(b["kind"])))
	return {"menu": menu_list, "spoken": spoken, "important": ""}


## The hero has reached `piece` and talks to it. Returns false when the actor has nothing to say.
func talk(piece: Node3D, the_hero: Node3D, the_hero_name: String, all_actors: Array[Node3D]) -> bool:
	if current.is_empty() or not _refused(10, 0, true):
		stop()
		listener = piece
		hero = the_hero
		hero_name = the_hero_name
		actors = all_actors
	elif listener != piece:
		return true  # a running conversation that does not yield to the player goes on
	var o := offers(String(piece.get_meta("actor", "")), piece)
	var chosen := ""
	if not String(o["important"]).is_empty():  # the game plays it at once, player-initiated
		chosen = String(o["important"])
	var quest_spoken: Array = o["spoken"].filter(func(c: Dictionary) -> bool: return int(c["kind"]) in [13, 12])
	if chosen.is_empty() and not quest_spoken.is_empty():  # a quest's conversation the progress offers now comes first
		chosen = String(quest_spoken[0]["name"])
	if chosen.is_empty() and not o["menu"].is_empty():
		if _refused(10, 0, true):
			return true
		_open_menu(piece, o["menu"], o["spoken"])
		return true
	if chosen.is_empty() and not o["spoken"].is_empty():
		var first_kind := int(o["spoken"][0]["kind"])
		var same: Array = o["spoken"].filter(func(c: Dictionary) -> bool: return int(c["kind"]) == first_kind)
		chosen = String(same[randi() % same.size()]["name"])
	if not chosen.is_empty():
		var kind := int((g.call("conversation_info", chosen) as Dictionary).get("kind", -1))
		if _refused(kind, 0, true) or _never_again(chosen):
			return true  # the running one is kept
		play(chosen, 0)
		return true
	return false


## Whether a conversation of `kind` starting now (number priority `priority`, started by the player or
## not, `forced`) is refused beside the running one.
func _refused(kind: int, priority: int, player: bool, forced := false) -> bool:
	if current.is_empty() or kind in BESIDE_ANYTHING or forced:
		return false
	if player and current_kind in YIELDS_TO_PLAYER:
		return false
	var new_rank: int = TYPE_PRIORITY[kind] if kind >= 0 and kind < TYPE_PRIORITY.size() else 0
	var old_rank: int = TYPE_PRIORITY[current_kind] if current_kind >= 0 and current_kind < TYPE_PRIORITY.size() else 0
	if new_rank < old_rank:
		return true
	return new_rank == old_rank and not (current_kind in INTERRUPTS_EQUAL) and current_priority >= priority


## Flag bit 14 "never repeat": refused once the hero has heard it.
func _never_again(conversation: String) -> bool:
	var flags := int((g.call("conversation_info", conversation) as Dictionary).get("flags", 0))
	return (flags & FLAG_NEVER_REPEAT) != 0 and was_heard.is_valid() and bool(was_heard.call(conversation))


## How far the hero may be from the primary NPC while a conversation of `kind` goes on (INF: any).
func _reach(kind: int) -> float:
	if kind in GLOBAL_KINDS or scripted_line:
		return INF
	if kind in CLOSE_RANGE_KINDS:
		return CLOSE_REACH
	return LONG_REACH if kind in LONG_RANGE_KINDS else FAR_REACH


func stop() -> void:
	_played()
	_clear_stand_ins()
	boxed = false
	if box_holder != null:
		box_holder.visible = false
	_hide_strip()
	scripted_line = false
	queue.clear()
	line_left = -1.0
	voice_due = 0
	_turn_back()
	if bubble != null and is_instance_valid(bubble):
		bubble.queue_free()
	bubble = null
	if menu != null and is_instance_valid(menu):
		menu.queue_free()
	menu = null
	if audio != null:
		audio.call("stop_voice")


## The talk menu: a panel above the actor, one button per conversation, those the hero has heard in
## grey and those not heard yet in gold (ours: the user's choice), then Gossip and Goodbye; a click
## outside it is Goodbye. (Not a PopupMenu: its entries have no colours of their own.)
const MENU_NEW := Color(1.0, 0.84, 0.42)
const MENU_HEARD := Color(0.62, 0.6, 0.56)
const MENU_OTHER := Color(0.92, 0.9, 0.85)
var menu_buttons: Array[Button] = []


var choice_made := Callable()  # the menu holds other choices (open_choices): called with the one taken


## The same menu with a list of `texts` instead of conversations; `chosen` gets the index taken.
func open_choices(piece: Node3D, texts: Array, chosen: Callable) -> void:
	if menu != null and is_instance_valid(menu):
		_on_menu(1000)
		return
	_open_menu(piece, [], [], texts)
	choice_made = chosen


func _open_menu(piece: Node3D, convs: Array, spoken: Array, texts: Array = []) -> void:
	choice_made = Callable()
	menu_names.clear()
	menu_buttons.clear()
	var layer := CanvasLayer.new()
	layer.layer = 4
	add_child(layer)
	menu = layer
	var outside := Control.new()
	outside.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outside.mouse_filter = Control.MOUSE_FILTER_STOP
	outside.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and (e as InputEventMouseButton).pressed:
			_on_menu(1000))
	layer.add_child(outside)
	var panel := PanelContainer.new()
	var look := StyleBoxFlat.new()
	look.bg_color = Color(0.05, 0.04, 0.03, 0.92)
	look.border_color = Color(0.55, 0.42, 0.22, 0.9)
	look.set_border_width_all(2)
	look.set_corner_radius_all(3)
	look.set_content_margin_all(6)
	panel.add_theme_stylebox_override("panel", look)
	outside.add_child(panel)
	var rows := VBoxContainer.new()
	panel.add_child(rows)
	var add := func(text: String, id: int, colour: Color) -> void:
		var b := Button.new()
		b.text = text
		b.flat = true
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		for k: String in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color"]:
			b.add_theme_color_override(k, colour if k == "font_color" else colour.lightened(0.25))
		b.pressed.connect(_on_menu.bind(id))
		rows.add_child(b)
		menu_buttons.append(b)
	for c: Dictionary in convs:
		var name := String(c["name"])
		var heard := was_heard.is_valid() and bool(was_heard.call(name))
		add.call(_menu_title(name), menu_names.size(), MENU_HEARD if heard else MENU_NEW)
		menu_names.append(name)
	if not spoken.is_empty():
		add.call("Gossip", menu_names.size(), MENU_OTHER)
		menu_names.append(String(spoken[randi() % spoken.size()]["name"]))
	for i in texts.size():
		add.call(String(texts[i]), i, MENU_OTHER)
	if texts.is_empty():
		rows.add_child(HSeparator.new())
		add.call("Goodbye", 1000, MENU_OTHER)
	var camera := get_viewport().get_camera_3d()
	var at := Vector2(get_viewport().get_visible_rect().size / 2)
	if camera != null:
		var head := _head(piece)
		if not camera.is_position_behind(head):
			at = camera.unproject_position(head)
	panel.reset_size()
	var size := panel.get_combined_minimum_size()
	var screen := get_viewport().get_visible_rect().size
	panel.position = Vector2(clampf(at.x - size.x / 2.0, 0.0, maxf(screen.x - size.x, 0.0)),
			clampf(at.y - size.y - 8.0, 0.0, maxf(screen.y - size.y, 0.0)))


func _on_menu(id: int) -> void:
	var chosen := menu_names[id] if id >= 0 and id < menu_names.size() else ""
	if menu != null and is_instance_valid(menu):
		menu.queue_free()
	menu = null
	menu_buttons.clear()
	if choice_made.is_valid():
		var made := choice_made
		choice_made = Callable()
		if id < 1000:
			made.call(id)
		return
	if not chosen.is_empty() and not _never_again(chosen):
		boxed = true
		play(chosen, 0)


## The gamepad on the conversation menu (main.gd _pad_talk_step): whether it is open; the highlight moved
## by `step` entries (separators skipped; 0: the first entry when none is highlighted); the highlighted
## entry taken; goodbye.
func pad_menu_open() -> bool:
	return menu != null and is_instance_valid(menu) and not menu_buttons.is_empty()


func pad_menu_move(step: int) -> void:
	if not pad_menu_open():
		return
	var at := -1
	for i in menu_buttons.size():
		if menu_buttons[i].has_focus():
			at = i
	if at < 0:
		at = 0 if step >= 0 else menu_buttons.size() - 1
	elif step == 0:
		return
	else:
		at = posmod(at + step, menu_buttons.size())
	menu_buttons[at].grab_focus()


func pad_menu_accept() -> void:
	if not pad_menu_open():
		return
	for b: Button in menu_buttons:
		if b.has_focus():
			b.pressed.emit()
			return
	pad_menu_move(0)


func pad_menu_back() -> void:
	if pad_menu_open():
		_on_menu(1000)


## A menu entry: the text of the conversation's first line the NPC speaks.
func _menu_title(conversation: String) -> String:
	var info: Dictionary = g.call("conversation_info", conversation)
	for line: Dictionary in _lines(info.get("nodes", [])):
		var text := _text(conversation, line)
		if not text.is_empty():
			return text if text.length() <= MENU_TEXT else text.substr(0, MENU_TEXT - 1) + "…"
	return conversation.get_file().get_basename()


var line_counts := {}
var lines_for := ""


## Whether a conversation has a line with text (in some locale).
func _has_lines(conversation: String) -> bool:
	if lines_for != hero_name:  # (counted for the hero's class and gender)
		lines_for = hero_name
		line_counts.clear()
	if not line_counts.has(conversation):
		var info: Dictionary = g.call("conversation_info", conversation)
		var n := 0
		for line: Dictionary in _lines(info.get("nodes", [])):
			if not _text(conversation, line).is_empty():
				n += 1
		line_counts[conversation] = n
	return line_counts[conversation] > 0


## A conversation ends, finished or cut short: it counts as heard to the quests and scripts; its
## piggyback starts after it with the same number priority (when its primary NPC is there) and its
## boss encounter is due.
func _played() -> void:
	if not current.is_empty():
		var c := current
		var priority := current_priority
		if current_kind in RESTS_CALLOUTS:
			callouts_rest = Time.get_ticks_msec() + int(callout_delay * 1000.0)
		current = ""
		current_kind = -1
		played.emit(c)
		var info: Dictionary = g.call("conversation_info", c) if g != null else {}
		var boss := String(info.get("boss_encounter", ""))
		if not boss.is_empty():
			boss_due.emit(boss)
		var next := String(info.get("piggyback", ""))
		if not next.is_empty():
			_piggyback.call_deferred(next, priority)


func _piggyback(conversation: String, priority: int) -> void:
	if hero == null or not is_instance_valid(hero) or not hero.is_inside_tree() or g == null:
		return
	var npcs: Array = (g.call("conversation_info", conversation) as Dictionary).get("npcs", [])
	var primary := String(npcs[0]) if not npcs.is_empty() else ""
	var there: Node3D = null
	for a in actors:
		if a != null and is_instance_valid(a) and a.visible and String(a.get_meta("actor", "")) == primary:
			there = a
			break
	if not primary.is_empty() and there == null:
		return  # its speaker is not here
	say(conversation, hero, hero_name, actors, there, priority)


## A conversation a script starts: said by its primary NPC (the speaker given, else the nearest placed
## copy of that actor to the hero, else the hero).
func say(conversation: String, the_hero: Node3D, the_hero_name: String, all_actors: Array[Node3D],
		speaker: Node3D = null, priority := 0, player := false, forced := false) -> void:
	var kind := int((g.call("conversation_info", conversation) as Dictionary).get("kind", -1))
	if _refused(kind, priority, player, forced) or _never_again(conversation):
		return
	stop()
	hero = the_hero
	hero_name = the_hero_name
	actors = all_actors
	var info: Dictionary = g.call("conversation_info", conversation)
	var npcs: Array = info.get("npcs", [])
	listener = speaker
	if listener == null and not npcs.is_empty() and not String(npcs[0]).is_empty():
		var gap := 1e9
		for a in actors:
			if a != null and is_instance_valid(a) and a.visible and String(a.get_meta("actor", "")) == String(npcs[0]):
				var d := a.global_position.distance_to(hero.global_position)
				if d < gap:
					gap = d
					listener = a
	if listener == null:
		listener = hero
	play(conversation, priority)


func play(conversation: String, priority := 0) -> void:
	var info: Dictionary = g.call("conversation_info", conversation)
	if info.is_empty():
		return
	current = conversation
	current_kind = int(info.get("kind", -1))
	current_priority = priority
	queue.clear()
	line_left = -1.0
	plays += 1
	voice_due = 0
	started.emit(conversation)
	if current != conversation:
		return  # what heard of it ended it
	# its voices read first, off the main thread (a long one's bank took 50 ms); said without waiting longer
	var fetch: Callable = audio.get("fetch") if audio != null else Callable()
	if fetch.is_valid() and bool(fetch.call("voice", conversation, _voices_read.bind(plays))):
		voice_due = Time.get_ticks_msec() + VOICE_WAIT
		return
	_begin(conversation, info)


const VOICE_WAIT := 2000   # ms
var plays := 0       # conversations begun so far
var voice_due := 0   # when the current one, its voices being read, begins without them (0: it has begun)


func _voices_read(play_number: int) -> void:
	if voice_due > 0 and play_number == plays and not current.is_empty():
		voice_due = 0
		_begin(current, g.call("conversation_info", current))


func _begin(conversation: String, info: Dictionary) -> void:
	var npcs: Array = info.get("npcs", [])
	var used := {}
	queue.clear()
	var lines := _lines(info.get("nodes", []), npcs)
	# a read page (lore) gives its lines no length: when the voice bank holds as many samples as the
	# conversation has lines, they go in order (ours; Leah's journal: one line, one sample)
	var in_order := audio != null and lines.size() > 0 \
			and int(audio.call("voice_count", conversation)) == lines.size()
	# a line's sample bears its name (_voice_names); a bank none of whose names are known is matched by length
	var named: Array = lines.map(func(l: Dictionary) -> AudioStream:
		return audio.call("voice_named", conversation, _voice_names(l, npcs)) if audio != null else null)
	var by_name := named.any(func(v: Variant) -> bool: return v != null)
	for index in lines.size():
		var line: Dictionary = lines[index]
		var text := _text(conversation, line)
		var seconds := _seconds(line)
		var voice: AudioStream = named[index]
		if voice == null and audio != null and seconds > 0.0 and not by_name:
			voice = audio.call("voice_stream", conversation, seconds, used)
		if voice == null and in_order and not by_name and not used.has(index):
			voice = audio.call("voice_at", conversation, index)
			if voice != null:
				used[index] = true
				seconds = 0.0
		if text.is_empty() and voice == null:
			continue
		if seconds <= 0.0:
			seconds = voice.get_length() if voice != null else 1.5 + 0.06 * text.length()
		var late := int(line.get("time_adjust", 0)) / 60.0  # nDisplayTimeAdjustment: the next line sooner or later
		var to := int(line.get("listener", -1))
		queue.append({"text": text, "seconds": maxf(seconds + late, 0.1), "voice": voice, "cuts_in": late < 0.0,
				"speaker": _speaker(int(line["speaker"]), npcs), "anim": int(line.get("anim", -1)),
				"to": _speaker(to, npcs) if to >= 0 and to != int(line["speaker"]) else null, "to_npc": to > 0,
				"set": line.get("set", [])})
	_next_line()


func _process(delta: float) -> void:
	if voice_due > 0 and Time.get_ticks_msec() > voice_due:
		_voices_read(plays)
	if not turning_back.is_empty():
		_step_back()
	if line_left < 0.0:
		return
	if hero != null and is_instance_valid(hero) and listener != null and is_instance_valid(listener) \
			and listener != hero and hero.position.distance_to(listener.position) > _reach(current_kind):
		stop()
		finished.emit()
		return
	line_left -= delta
	if line_left < 0.0:
		_next_line()


func _next_line() -> void:
	if bubble != null and is_instance_valid(bubble):
		bubble.queue_free()
	bubble = null
	_hide_strip()
	if queue.is_empty():
		line_left = -1.0
		boxed = false
		_clear_stand_ins()
		_turn_back()
		if box_holder != null:
			box_holder.visible = false
		_played()
		finished.emit()
		return
	var line: Dictionary = queue.pop_front()
	var said_by: Variant = line["speaker"]  # (may be gone since the talk began)
	var speaker: Node3D = said_by if is_instance_valid(said_by) else null
	line_left = float(line["seconds"])
	if audio != null:
		audio.call("play_voice", line["voice"], cuts_in)
	cuts_in = line.get("cuts_in", false)
	_set_var(line.get("set", []))
	var to: Variant = line.get("to")
	if speaker != null and speaker != hero and is_instance_valid(to) and to != speaker and turn_of.is_valid() \
			and not speaker.has_meta("stand_in") and not (to as Node3D).has_meta("stand_in") \
			and (line.get("to_npc", false) or turned.has(speaker)):
		var was: Variant = turn_of.call(speaker, (to as Node3D).position)
		if was != null and not turned.has(speaker):
			turned[speaker] = turning_back.get(speaker, was)
			turning_back.erase(speaker)
	if int(line.get("anim", -1)) > 0 and speaker != null and gesture_of.is_valid() and not speaker.has_meta("stand_in"):
		gesture_of.call(speaker, int(line["anim"]))
	if boxed and not String(line["text"]).is_empty() and _show_box(speaker, String(line["text"])):
		return  # in the game's box, not over the speaker
	if String(line["text"]).is_empty() or speaker == null or not is_instance_valid(speaker) or not subtitles:
		return
	if lines_in_strip or speaker.has_meta("stand_in"):
		_show_strip(speaker, String(line["text"]))
		return
	bubble = Label3D.new()
	bubble.text = line["text"]
	bubble.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	bubble.no_depth_test = true
	bubble.fixed_size = false
	bubble.pixel_size = LABEL_PIXEL
	bubble.font_size = 40
	bubble.outline_size = 12
	bubble.modulate = Color(1.0, 0.95, 0.8)
	bubble.outline_modulate = Color(0, 0, 0, 0.85)
	bubble.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bubble.width = 900
	bubble.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	bubble.render_priority = 10
	add_child(bubble)
	bubble.global_position = _head(speaker) + Vector3(0, 0.6, 0)


var cuts_in := false  # the line said is due to end before its voice does


func _turn_back() -> void:
	turning_back.merge(turned, true)
	turned.clear()
	_step_back()


func _step_back() -> void:
	for who: Variant in turning_back.keys():
		if not is_instance_valid(who) or not turn_of.is_valid() or (who as Node3D).has_meta("go_to") \
				or (who as Node3D).get_meta("fights", false) or turn_of.call(who, turning_back[who]) != null:
			turning_back.erase(who)  # (turned, or it has gone its own way)


## An actor that is to face the hero now: not turned back.
func let_go(who: Node3D) -> void:
	turned.erase(who)
	turning_back.erase(who)


## Another game: the variables as they were at first (kept while one is played, ours).
func new_game() -> void:
	vars.clear()
	line_counts.clear()
	turning_back.clear()


## [variable, op (0 incremented by, 1 decremented by, 2 set to), value]
func _set_var(rule: Array) -> void:
	if rule.size() < 3 or int(rule[0]) in [0, -1]:
		return
	var was := int(vars.get(int(rule[0]), 0))
	line_counts.clear()  # (what a conversation has to say may hang on it)
	vars[int(rule[0])] = [was + int(rule[2]), was - int(rule[2]), int(rule[2])][clampi(int(rule[1]), 0, 2)]


## [variable, op, value]: whether it holds; a check of no variable does.
func _var_holds(rule: Array) -> bool:
	if rule.size() < 3 or int(rule[0]) in [0, -1]:
		return true
	var its := int(vars.get(int(rule[0]), 0))
	var n := int(rule[2])
	return [its == n, its < n, its > n, its <= n, its >= n, its != n][clampi(int(rule[1]), 0, 5)]


## A line of a conversation chosen in the talk menu in the game's conversation box: the speaker's
## name and the line; its X ends the conversation. False when the game's box is not there.
func _show_box(speaker: Node3D, text: String) -> bool:
	if box == null:
		if UiDialogLib.game == null:
			return false
		box = UiDialogLib.build("ConversationDialog", "", ["button_ok"])
		if box == null:
			return false
		var layer := CanvasLayer.new()
		layer.layer = 3
		add_child(layer)
		box_holder = Control.new()
		box_holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		box_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(box_holder)
		box_holder.add_child(box)
		box.on("button_close", func() -> void:
			stop()
			finished.emit())
		var place: Control = box.node("portrait")
		if place != null:
			portrait = _picture()
			portrait.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			place.add_child(portrait)
	var who := ""
	if speaker != null and is_instance_valid(speaker) and name_of.is_valid():
		who = String(name_of.call(speaker))
	box.set_text("portrait_name", who)
	_show_portrait(portrait, speaker)
	box.set_text("text", text)
	box_holder.visible = true
	return true


## A place for a portrait: the whole picture, its sides as they are.
static func _picture() -> TextureRect:
	var out := TextureRect.new()
	out.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	out.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	out.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return out


func _show_portrait(at: TextureRect, speaker: Node3D) -> void:
	if at == null:
		return
	at.texture = portrait_of.call(speaker) if speaker != null and is_instance_valid(speaker) and portrait_of.is_valid() else null
	at.visible = at.texture != null


## Every other line (not of a conversation chosen in the talk menu) in a strip at the bottom, over the
## hero's bar: the speaker's portrait, its name and the line (the user's choice; the game writes
## them over the speaker). `strip_lift`: main.gd, how high over the window's bottom its bottom stands.
var lines_in_strip := true
var strip_lift: Callable
var strip: PanelContainer = null
var strip_face: TextureRect = null
var strip_name: Label = null
var strip_text: Label = null
const STRIP_WIDTH := 620.0
const STRIP_FACE := 76.0


func _show_strip(speaker: Node3D, text: String) -> void:
	if strip == null:
		var layer := CanvasLayer.new()
		layer.layer = 2
		add_child(layer)
		strip = PanelContainer.new()
		strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var look := StyleBoxFlat.new()
		look.bg_color = Color(0.04, 0.03, 0.02, 0.82)
		look.border_color = Color(0.55, 0.42, 0.22, 0.9)
		look.set_border_width_all(2)
		look.set_corner_radius_all(4)
		look.set_content_margin_all(6)
		strip.add_theme_stylebox_override("panel", look)
		layer.add_child(strip)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		strip.add_child(row)
		strip_face = _picture()
		strip_face.custom_minimum_size = Vector2(STRIP_FACE, STRIP_FACE)
		row.add_child(strip_face)
		var words := VBoxContainer.new()
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		words.alignment = BoxContainer.ALIGNMENT_CENTER
		words.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(words)
		strip_name = Label.new()
		strip_name.add_theme_color_override("font_color", Color(0.95, 0.78, 0.45))
		words.add_child(strip_name)
		strip_text = Label.new()
		strip_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		strip_text.add_theme_color_override("font_color", Color(1.0, 0.95, 0.85))
		strip_text.custom_minimum_size.x = STRIP_WIDTH - STRIP_FACE - 32.0
		words.add_child(strip_text)
	strip_name.text = String(name_of.call(speaker)) if name_of.is_valid() else ""
	strip_text.text = text
	_show_portrait(strip_face, speaker)
	strip.visible = true
	strip.size = Vector2(STRIP_WIDTH, 0.0)
	strip.reset_size()
	var screen := get_viewport().get_visible_rect().size
	var lift: float = float(strip_lift.call()) if strip_lift.is_valid() else 90.0
	strip.position = Vector2((screen.x - strip.size.x) * 0.5, screen.y - lift - strip.size.y)


func _hide_strip() -> void:
	if strip != null:
		strip.visible = false


## The node that says a line: the hero (speaker 0), the clicked actor (the primary NPC), or the nearest
## placed copy of an alternate NPC's actor (else the clicked actor).
func _speaker(code: int, npcs: Array) -> Node3D:
	if code == 0:
		return hero
	if FOLLOWER_SPEAKERS.has(code):
		var name: String = "Actor" + char(92) + FOLLOWER_SPEAKERS[code] + ".acr"
		var hired: Node3D = follower.call() if follower.is_valid() else null
		if hired != null and String(hired.get_meta("actor", "")) == name:
			return hired
		if listener != null and is_instance_valid(listener) and String(listener.get_meta("actor", "")) == name:
			return listener
		var stands := _stand_in(name)
		return stands if stands != null else listener
	if code - 1 >= npcs.size():
		return listener
	if code == 1:
		var primary := String(npcs[0])
		if listener == hero and not primary.is_empty() and hero != null \
				and String(hero.get_meta("actor", "")) != primary:  # its NPC not here: it stands in
			var shown := _stand_in(primary)
			return shown if shown != null else listener
		return listener
	var wanted := String(npcs[code - 1])
	var best: Node3D = null
	var gap := 1e9
	for a in actors:
		if a != null and is_instance_valid(a) and a.visible and String(a.get_meta("actor", "")) == wanted:
			var d := a.global_position.distance_to(listener.global_position)
			if d < gap:
				gap = d
				best = a
	if best == null and not wanted.is_empty():
		best = _stand_in(wanted)
	return best if best != null else listener


## The top of an actor in world space (its meshes' bounds; the bubble sits above).
func _head(piece: Node3D) -> Vector3:
	var top := -1e9
	for m in piece.find_children("*", "VisualInstance3D", true, false):
		var v := m as VisualInstance3D
		var box := v.global_transform * v.get_aabb()
		top = maxf(top, box.end.y)
	if top < -1e8:
		top = piece.global_position.y + 2.0
	return Vector3(piece.global_position.x, top, piece.global_position.z)


## The lines of a node tree in order: each line group (kind 3) with the variant (kind 5) for the hero, one
## whose variants are all for others (a crusader's alone) left out; a random node (4) contributes one of its
## children; a conditional (1) the branch its script says (either one, whether it has lines at all), one of a participant (6)
## its true branch when its speaker is here, else its false one (braki 46). `npcs`: the conversation's, null
## to take every participant as here (whether it has lines at all).
func _lines(nodes: Array, npcs: Variant = null) -> Array:
	var out := []
	for n: Dictionary in nodes:
		var holds := _var_holds(n.get("check", []))
		if not holds and not int(n.get("kind", 0)) in NODE_CONDITIONAL:
			continue
		match int(n.get("kind", 0)):
			NODE_LINE_GROUP:
				var line := _variant(n)
				if not line.is_empty():
					out.append(line)
			NODE_LINE:
				out.append({"uid": n["uid"], "speaker": n["speaker"], "class": n["class"], "gender": n["gender"],
						"times": n["times"], "anim": n.get("anim_tag", -1), "listener": n.get("listener", -1),
						"time_adjust": n.get("time_adjust", 0), "set": n.get("set", [])})
			NODE_RANDOM:
				var kids: Array = (n.get("children", []) as Array).filter(func(c: Dictionary) -> bool:
					return _var_holds(c.get("check", [])))
				if not kids.is_empty():
					out.append_array(_lines([kids[randi() % kids.size()]], npcs))
			NODE_PARTICIPANT when npcs != null:
				out.append_array(_lines(n.get("true" if holds and _is_here(int(n.get("speaker", 0)), npcs) else "false", []), npcs))
			_:
				if int(n.get("kind", 0)) in NODE_CONDITIONAL:
					if npcs != null and holds and condition.is_valid() and n.has("branch"):
						holds = bool(condition.call(current, int(n["branch"]), listener))
					var branch: Array = n.get("true", []) if holds else n.get("false", [])
					if branch.is_empty() and npcs == null:
						branch = n.get("false" if holds else "true", [])
					out.append_array(_lines(branch, npcs))
				else:
					out.append_array(_lines(n.get("children", []), npcs))
	return out


## Whether a speaker is here: the hero, the follower hired, the one spoken to, or a placed NPC.
func _is_here(code: int, npcs: Array) -> bool:
	if code <= 1:
		return true  # (the NPC spoken to, or one standing in for it: _speaker)
	var name := ""
	if FOLLOWER_SPEAKERS.has(code):
		name = "Actor" + char(92) + FOLLOWER_SPEAKERS[code] + ".acr"
		var hired: Node3D = follower.call() if follower.is_valid() else null
		if hired != null and String(hired.get_meta("actor", "")) == name:
			return true
	elif code - 1 < npcs.size():
		name = String(npcs[code - 1])
		for a in actors:
			if a != null and is_instance_valid(a) and a.visible and String(a.get_meta("actor", "")) == name:
				return true
	return not name.is_empty() and listener != null and is_instance_valid(listener) \
			and String(listener.get_meta("actor", "")) == name


## The names a line's voice sample may bear in the conversation's bank, the closest to the hero first: the
## line's number in three digits and who says it, in small letters: the hero's class and "m" or "f"
## ("002monkf"), or the speaker's actor, then the class and gender it is said to when it differs by them
## ("004a1c5rfarmermonk"). (Read off the banks' hashes.)
func _voice_names(line: Dictionary, npcs: Array) -> Array:
	var number := "%03d" % int(line["uid"])
	var c := _class_index()
	var hero_class: String = (CLASSES[c] as String).to_lower() if c >= 0 else ""
	var gender := _hero_gender().to_lower()
	var code := int(line["speaker"])
	if code == 0:
		return [number + hero_class + gender]
	var who: String = FOLLOWER_SPEAKERS.get(code, "")
	if who.is_empty() and code - 1 < npcs.size():
		who = String(npcs[code - 1]).get_file().get_basename()
	if who.is_empty():
		return []
	var said := number + who.to_lower()
	return [said + hero_class + gender, said + hero_class, said + gender, said]


func _variant(group: Dictionary) -> Dictionary:
	var hero_class := _class_index()
	var gender := 1 if _hero_gender() == "F" else 0
	var best: Dictionary = {}
	var score := -1
	var variants := 0
	for c: Dictionary in group.get("children", []):
		if int(c.get("kind", 0)) != NODE_LINE:
			continue
		variants += 1
		if not _var_holds(c.get("check", [])):
			continue
		var cl := int(c.get("class", -1))
		var ge := int(c.get("gender", -1))
		if (cl >= 0 and cl < ANY_CLASS and cl != hero_class) or (ge in [0, 1] and ge != gender):
			continue
		var s := (2 if cl == hero_class else 0) + (1 if ge == gender else 0)
		if s > score:
			score = s
			best = c
	if variants > 0 and best.is_empty():
		return {}  # said by or to another class or gender only
	var gesture := int(best.get("anim_tag", -1))  # (its variant's, else the group's)
	return {"uid": group["uid"], "speaker": group["speaker"], "class": best.get("class", -1),
			"anim": gesture if gesture > 0 else int(group.get("anim_tag", -1)),
			"listener": group.get("listener", -1), "set": best.get("set", group.get("set", [])),
			"time_adjust": group.get("time_adjust", 0),
			"gender": best.get("gender", -1), "times": best.get("times", group.get("times", []))}


## The English display time of a line for the hero's class and gender, in seconds (0 when none).
func _seconds(line: Dictionary) -> float:
	var hero_class := _class_index()
	var gender := 1 if _hero_gender() == "F" else 0
	var best := 0.0
	var score := -1
	for w: int in line.get("times", []):
		if (w & 31) != ENGLISH:
			continue
		var cl := (w >> 5) & 7
		var ge := (w >> 8) & 3
		if (cl != ANY_CLASS and cl != hero_class) or (ge != ANY_GENDER and ge != gender):
			continue
		var s := (2 if cl == hero_class else 0) + (1 if ge == gender else 0)
		if s > score:
			score = s
			best = (w >> 10) / 60.0
	return best


## A line's text (d3sno text.line_labels order), in the viewer's locale, else in English.
func _text(conversation: String, line: Dictionary) -> String:
	var name := "StringList" + char(92) + "Conv_" + conversation.get_file().get_basename() + ".stl"
	var line_class := ""
	var cl := int(line.get("class", -1))
	if cl >= 0 and cl < CLASSES.size():
		line_class = CLASSES[cl]
	var lg := int(line.get("gender", -1))
	var line_gender := "M" if lg == 0 else "F" if lg == 1 else ""
	var hero_class := _class_index()
	var player_class: String = CLASSES[hero_class] if hero_class >= 0 else ""
	var player_gender := _hero_gender()
	var first := ""
	if int(line.get("speaker", -1)) == 0:
		first = (line_class if not line_class.is_empty() else player_class) + \
				(line_gender if not line_gender.is_empty() else player_gender)
	else:
		first = line_class + (line_gender if not line_gender.is_empty() else ("F" if player_gender == "F" else ""))
	var suffixes := [first, line_class + line_gender, player_class, player_gender, ""]
	for loc: String in ([locale] if not locale.is_empty() else []) + ["enUS", ""]:
		var strings := _strings(name + ("|" + loc if not loc.is_empty() else ""))
		if strings.is_empty():
			continue
		for suffix: String in suffixes:
			var h := int(g.call("hash33", "Line%d%s" % [int(line["uid"]), suffix]))
			if strings.has(h):  # the game's marks (|5he:she;) resolved for the hero
				return QuestTrackerLib.marks(String(strings[h]), player_gender == "F")
	return ""


func _strings(name: String) -> Dictionary:
	if not strings_cache.has(name):
		strings_cache[name] = g.call("string_list", name)
	return strings_cache[name]
