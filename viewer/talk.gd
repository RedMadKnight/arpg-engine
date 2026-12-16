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
const MENU_TEXT := 48        # characters of a line shown as a menu entry
const LABEL_PIXEL := 0.02
const TOO_FAR := 40.0        # the conversation stops when the hero walks this far from the speaker
var scripted_line := false  # a script's conversation (a scene's line): plays out wherever the hero is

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
var menu: PopupMenu = null
var menu_names: Array[String] = []
var strings_cache := {}
var current := ""  # the conversation being played
var boxed := false  # a conversation chosen in the talk menu: its lines also in the game's box
var box: Control = null  # the game's conversation box (ConversationDialog.ui), once the game is open
var box_holder: Control = null
## The box's portrait: as the game's, the speaker's face, live (a camera of ours in a view of the
## same world, at the speaker's head, from the side of whom it speaks to).
var portrait_cam: Camera3D = null
const PORTRAIT_FOV := 20.0
const PORTRAIT_FRAME := 0.36  # of the speaker's height the portrait shows, top to bottom
var name_of: Callable  # main.gd: a speaker's name (the hero's, or its actor's display name)
const UiDialogLib := preload("res://viewer/ui_dialog.gd")


func _class_index() -> int:
	return HERO_CLASSES.get(hero_name.get_file().get_basename().get_slice("_", 0).to_lower(), -1)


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
	stop()
	listener = piece
	hero = the_hero
	hero_name = the_hero_name
	actors = all_actors
	var o := offers(String(piece.get_meta("actor", "")), piece)
	if not String(o["important"]).is_empty():  # the game plays it at once, player-initiated
		play(String(o["important"]))
		return true
	var quest_spoken: Array = o["spoken"].filter(func(c: Dictionary) -> bool: return int(c["kind"]) in [13, 12])
	if not quest_spoken.is_empty():  # a quest's conversation the progress offers now comes first
		play(String(quest_spoken[0]["name"]))
		return true
	if not o["menu"].is_empty():
		_open_menu(piece, o["menu"], o["spoken"])
		return true
	if not o["spoken"].is_empty():
		var first_kind := int(o["spoken"][0]["kind"])
		var same: Array = o["spoken"].filter(func(c: Dictionary) -> bool: return int(c["kind"]) == first_kind)
		play(String(same[randi() % same.size()]["name"]))
		return true
	return false


func stop() -> void:
	_played()
	boxed = false
	if box_holder != null:
		box_holder.visible = false
	_hide_strip()
	scripted_line = false
	queue.clear()
	line_left = -1.0
	if bubble != null and is_instance_valid(bubble):
		bubble.queue_free()
	bubble = null
	if menu != null and is_instance_valid(menu):
		menu.queue_free()
	menu = null
	if audio != null:
		audio.call("stop_voice")


func _open_menu(piece: Node3D, convs: Array, spoken: Array) -> void:
	menu = PopupMenu.new()
	menu_names.clear()
	for c: Dictionary in convs:
		var name := String(c["name"])
		var title := _menu_title(name)
		menu.add_item(title, menu_names.size())
		menu_names.append(name)
	if not spoken.is_empty():
		menu.add_item("Gossip", menu_names.size())
		menu_names.append(String(spoken[randi() % spoken.size()]["name"]))
	menu.add_separator()
	menu.add_item("Goodbye", 1000)
	menu.id_pressed.connect(_on_menu)
	add_child(menu)
	var camera := get_viewport().get_camera_3d()
	var at := Vector2(get_viewport().get_visible_rect().size / 2)
	if camera != null:
		var head := _head(piece)
		if not camera.is_position_behind(head):
			at = camera.unproject_position(head)
	menu.reset_size()
	menu.popup(Rect2i(Vector2i(at - Vector2(menu.size.x / 2.0, menu.size.y + 8)), menu.size))


func _on_menu(id: int) -> void:
	var chosen := menu_names[id] if id >= 0 and id < menu_names.size() else ""
	if menu != null:
		menu.queue_free()
		menu = null
	if not chosen.is_empty():
		boxed = true
		play(chosen)


## A menu entry: the text of the conversation's first line the NPC speaks.
func _menu_title(conversation: String) -> String:
	var info: Dictionary = g.call("conversation_info", conversation)
	for line: Dictionary in _lines(info.get("nodes", [])):
		var text := _text(conversation, line)
		if not text.is_empty():
			return text if text.length() <= MENU_TEXT else text.substr(0, MENU_TEXT - 1) + "…"
	return conversation.get_file().get_basename()


var line_counts := {}


## Whether a conversation has a line with text (in some locale).
func _has_lines(conversation: String) -> bool:
	if not line_counts.has(conversation):
		var info: Dictionary = g.call("conversation_info", conversation)
		var n := 0
		for line: Dictionary in _lines(info.get("nodes", [])):
			if not _text(conversation, line).is_empty():
				n += 1
		line_counts[conversation] = n
	return line_counts[conversation] > 0


## Plays a conversation's lines in turn.
func _played() -> void:
	if not current.is_empty():
		var c := current
		current = ""
		played.emit(c)


## A conversation a script starts: said by its primary NPC (the speaker given, else the nearest placed
## copy of that actor to the hero, else the hero).
func say(conversation: String, the_hero: Node3D, the_hero_name: String, all_actors: Array[Node3D],
		speaker: Node3D = null) -> void:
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
	play(conversation)


func play(conversation: String) -> void:
	var info: Dictionary = g.call("conversation_info", conversation)
	if info.is_empty():
		return
	current = conversation
	started.emit(conversation)
	var npcs: Array = info.get("npcs", [])
	var used := {}
	queue.clear()
	var lines := _lines(info.get("nodes", []))
	# a read page (lore) gives its lines no length: when the voice bank holds as many samples as the
	# conversation has lines, they go in order (ours; Leah's journal: one line, one sample)
	var in_order := audio != null and lines.size() > 0 \
			and int(audio.call("voice_count", conversation)) == lines.size()
	for index in lines.size():
		var line: Dictionary = lines[index]
		var text := _text(conversation, line)
		var seconds := _seconds(line)
		var voice: AudioStream = null
		if audio != null and seconds > 0.0:
			voice = audio.call("voice_stream", conversation, seconds, used)
		if voice == null and in_order and not used.has(index):
			voice = audio.call("voice_at", conversation, index)
			if voice != null:
				used[index] = true
				seconds = 0.0
		if text.is_empty() and voice == null:
			continue
		if seconds <= 0.0:
			seconds = voice.get_length() if voice != null else 1.5 + 0.06 * text.length()
		queue.append({"text": text, "seconds": seconds, "voice": voice,
				"speaker": _speaker(int(line["speaker"]), npcs)})
	_next_line()


func _process(delta: float) -> void:
	if line_left < 0.0:
		return
	if not scripted_line and hero != null and is_instance_valid(hero) and listener != null and is_instance_valid(listener) \
			and hero.position.distance_to(listener.position) > TOO_FAR:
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
		if box_holder != null:
			box_holder.visible = false
		_played()
		finished.emit()
		return
	var line: Dictionary = queue.pop_front()
	var speaker: Node3D = line["speaker"]
	line_left = float(line["seconds"])
	if audio != null:
		audio.call("play_voice", line["voice"])
	if boxed and not String(line["text"]).is_empty() and _show_box(speaker, String(line["text"])):
		return  # in the game's box, not over the speaker
	if String(line["text"]).is_empty() or speaker == null or not is_instance_valid(speaker) or not subtitles:
		return
	if lines_in_strip:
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
			var view_box := SubViewportContainer.new()
			view_box.stretch = true
			view_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			view_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
			place.add_child(view_box)
			var view := SubViewport.new()
			view.world_3d = get_viewport().world_3d
			view.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
			view_box.add_child(view)
			portrait_cam = Camera3D.new()
			portrait_cam.fov = PORTRAIT_FOV
			view.add_child(portrait_cam)
			portrait_cam.current = true
	var who := ""
	if speaker != null and is_instance_valid(speaker) and name_of.is_valid():
		who = String(name_of.call(speaker))
	box.set_text("portrait_name", who)
	_aim_portrait(speaker)
	box.set_text("text", text)
	box_holder.visible = true
	return true


## The portrait's camera at the speaker's head (its highest bone; the world's up is its parent's z),
## from the side of whom it speaks to (the hero, or for the hero the actor clicked).
func _aim_portrait(speaker: Node3D, cam: Camera3D = null) -> void:
	if cam == null:
		cam = portrait_cam
	if cam == null or speaker == null or not is_instance_valid(speaker) or not speaker.is_inside_tree():
		return
	var parent := speaker.get_parent() as Node3D
	if parent == null:
		return
	var back := parent.global_transform.affine_inverse()
	var low := INF
	var head := Vector3.ZERO
	var high := -INF
	for sk in speaker.find_children("*", "Skeleton3D", true, false):
		for b in (sk as Skeleton3D).get_bone_count():
			var p: Vector3 = back * ((sk as Skeleton3D).global_transform * (sk as Skeleton3D).get_bone_global_pose(b)).origin
			low = minf(low, p.z)
			if p.z > high:
				high = p.z
				head = p
	if low == INF:
		return
	var tall := maxf(high - low, 1.0)
	var other: Node3D = hero if speaker != hero else listener
	var to := Vector3.ZERO
	if other != null and is_instance_valid(other) and other != speaker:
		to = Vector3(other.position.x - speaker.position.x, other.position.y - speaker.position.y, 0)
	if to.length() < 0.01:  # no one spoken to (the hero's own line): its face, the way it looks
		to = Vector3(cos(speaker.rotation.z), sin(speaker.rotation.z), 0.0)
	to = Vector3(to.x, to.y, 0).normalized()
	var aim := head - Vector3(0, 0, tall * PORTRAIT_FRAME * (0.35 if cam == portrait_cam else 0.12))
	var far := tall * PORTRAIT_FRAME / (2.0 * tan(deg_to_rad(PORTRAIT_FOV) / 2.0))
	var eye := aim + to * far + Vector3(0, 0, tall * 0.03)
	var up := parent.global_transform.basis.z.normalized()
	cam.global_position = parent.global_transform * eye
	cam.look_at(parent.global_transform * aim, up)


## Every other line (not of a conversation chosen in the talk menu) in a strip at the bottom, over the
## hero's bar: the speaker's face, live, its name and the line (the user's choice; the game writes
## them over the speaker). `strip_lift`: main.gd, how high over the window's bottom its bottom stands.
var lines_in_strip := true
var strip_lift: Callable
var strip: PanelContainer = null
var strip_cam: Camera3D = null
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
		var face := SubViewportContainer.new()
		face.stretch = true
		face.custom_minimum_size = Vector2(STRIP_FACE, STRIP_FACE)
		face.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(face)
		var view := SubViewport.new()
		view.world_3d = get_viewport().world_3d
		view.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
		face.add_child(view)
		strip_cam = Camera3D.new()
		strip_cam.fov = PORTRAIT_FOV
		view.add_child(strip_cam)
		strip_cam.current = true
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
	strip.visible = true
	strip.size = Vector2(STRIP_WIDTH, 0.0)
	strip.reset_size()
	var screen := get_viewport().get_visible_rect().size
	var lift: float = float(strip_lift.call()) if strip_lift.is_valid() else 90.0
	strip.position = Vector2((screen.x - strip.size.x) * 0.5, screen.y - lift - strip.size.y)
	_aim_portrait(speaker, strip_cam)


func _hide_strip() -> void:
	if strip != null:
		strip.visible = false


## The node that says a line: the hero (speaker 0), the clicked actor (the primary NPC), or the nearest
## placed copy of an alternate NPC's actor (else the clicked actor).
func _speaker(code: int, npcs: Array) -> Node3D:
	if code == 0:
		return hero
	if code == 1 or code - 1 >= npcs.size():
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


## The lines of a node tree in order: each line group (kind 3) with the variant (kind 5) for the hero;
## a random node (4) contributes one of its children; a conditional (1, 6) its true branch (or false).
func _lines(nodes: Array) -> Array:
	var out := []
	for n: Dictionary in nodes:
		match int(n.get("kind", 0)):
			NODE_LINE_GROUP:
				out.append(_variant(n))
			NODE_LINE:
				out.append({"uid": n["uid"], "speaker": n["speaker"], "class": n["class"], "gender": n["gender"],
						"times": n["times"]})
			NODE_RANDOM:
				var kids: Array = n.get("children", [])
				if not kids.is_empty():
					out.append_array(_lines([kids[randi() % kids.size()]]))
			_:
				if int(n.get("kind", 0)) in NODE_CONDITIONAL:
					var branch: Array = n.get("true", [])
					out.append_array(_lines(branch if not branch.is_empty() else n.get("false", [])))
				else:
					out.append_array(_lines(n.get("children", [])))
	return out


func _variant(group: Dictionary) -> Dictionary:
	var hero_class := _class_index()
	var gender := 1 if _hero_gender() == "F" else 0
	var best: Dictionary = {}
	var score := -1
	for c: Dictionary in group.get("children", []):
		if int(c.get("kind", 0)) != NODE_LINE:
			continue
		var cl := int(c.get("class", -1))
		var ge := int(c.get("gender", -1))
		if (cl >= 0 and cl < ANY_CLASS and cl != hero_class) or (ge in [0, 1] and ge != gender):
			continue
		var s := (2 if cl == hero_class else 0) + (1 if ge == gender else 0)
		if s > score:
			score = s
			best = c
	return {"uid": group["uid"], "speaker": group["speaker"], "class": best.get("class", -1),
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
