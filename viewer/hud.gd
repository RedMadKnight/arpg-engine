extends Control
## The hero's bar at the bottom of a location, as in the game: the life globe on the left, the class
## resource's globe on the right, between them the skill slots (the right mouse button, then keys 1
## to 4) and the town portal (T). A click on a skill slot picks the skill it holds. Its look (sizes,
## colours, the globes drawn by a small shader) is our own; the icons are the game's (the skills'
## atlases, see skills.gd).

signal slot_clicked(index: int)   # a skill slot was clicked: pick its skill
signal portal_clicked()
signal panel_clicked(which: String)  # a button of the game's bar: "skills", "inventory", "quests", "menu"

const UiDialogLib := preload("res://viewer/ui_dialog.gd")
# what the game's bar (GameHUDPC.ui) has and the engine does not draw: the creatures' life bars (ours
# at the top), its 3-D overlays, the skill arrows, the rested experience, the latency meter
const HUD_SKIP := ["hp_bar_template", "hp_bar_template_player", "hp_bar_normal", "hp_bar_minion", "hp_bar_special",
		"hp_bar_bounty", "hp_bar_player", "game_window_hud_overlay", "game_window_hud_overlay_classic",
		"game_window_healthAreaEater", "game_window_manaAreaEater", "game_window_manaAreaEater_resource1",
		"game_window_manaAreaEater_resource2", "game_progressBar_manaBall2", "game_skill_hotbar_arrow_1",
		"game_skill_hotbar_arrow_2", "game_skill_hotbar_arrow_3", "game_skill_hotbar_arrow_4",
		"game_activeSkillLeft_arrow", "game_activeSkillRight_arrow", "latency_meter", "game_activeSkillLeft",
		"game_progressBar_restExperienceMarker", "lostRestXPFX", "expiredRestXPFX", "button_achievements",
		"game_window_experience_tooltip", "game_progressBar_healthBall", "game_progressBar_manaBall"]
# our slots on the game's: the right mouse button, keys 1 to 4, the potion
const HUD_SLOTS := ["game_activeSkillRight", "game_skill_hotbar_1", "game_skill_hotbar_2", "game_skill_hotbar_3",
		"game_skill_hotbar_4", "game_potion"]
var dialog: Control = null  # the game's bar, once the game is open
var frame: Control = null   # the game's player frame (ConsoleHUD.ui) at the bottom left
## its creatures' bars, in place of our target box: kind -> {"bar", "name", "affixes", "fill"}; a normal
## creature's, an elite's minion's, and the special one (champions, rares, uniques, bosses). The bounty
## target's and the avenger's are not ours.
var frame_bars := {}
## The frame's buff slots (buffslot1 to 14, a row of 7 above the life bar, then another above it),
## each with the buff's icon and the seconds left: set_buffs fills them.
var buff_slots: Array = []  # [slot Control, TextureRect, Label]
## The buffs' icons in the game's 2DUIBuffIcons (Buff_<name>); ours for the kinds it has none of.
const BUFF_ICONS := {"Blessed": "Buff_Blessed", "Enlightened": "Buff_Enlightened", "Fortune": "Buff_Fortune",
		"Frenzied": "Buff_Frenzied", "Reloaded": "Buff_Skill", "Skill": "Buff_Skill", "Hoarder": "Buff_Fortune"}
const FRAME_SKIP := ["hp_bar_bounty", "hp_bar_avenger", "online",
		"fastaccessmenu", "eventlist", "cooplootp1trail", "cooplootp1", "cooplootfx", "skillsparent",
		"hudnotify", "potionwindow", "potionicon", "potioncooldownguttercover", "potioncooldowncover",
		"potioncooldownspark", "anim_cooldownwhiteout", "potionbutton", "potioncountshadow", "potioncount", "death",
		"divider", "lowhealth", "paragonxp", "apprenticewings", "crown", "mailnotifyp1solo",
		"poolsofreflectionxpmarker", "lostfx", "expiredfx", "durability", "lowhp_glow", "resource2", "resource3",
		"player2", "player3", "player4"]

const SLOT_KEYS := ["RMB", "1", "2", "3", "4", "R"]  # the last: the potion (main.gd: their bound keys)
const POTION_SLOT := 5
const SLOT_SIZE := 46.0
const GLOBE_SIZE := 64.0
const BOTTOM := 30.0  # above the status line
const GLOBE_SHADER := """
shader_type canvas_item;
uniform vec4 colour : source_color = vec4(0.75, 0.08, 0.06, 1.0);
uniform float fill = 1.0;
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	if (r > 1.0) {
		discard;
	}
	float level = 1.0 - UV.y;
	vec3 c = level <= fill ? colour.rgb * (0.45 + 0.75 * (1.0 - r * r)) : vec3(0.04, 0.03, 0.03);
	c += vec3(0.35) * smoothstep(0.55, 0.0, length(p - vec2(-0.35, -0.45)));  // a glint
	c = mix(c, vec3(0.45, 0.35, 0.2), smoothstep(0.88, 0.97, r));               // the rim
	COLOR = vec4(c, 1.0);
}
"""

const LIFE_BAR_SHADER := """
shader_type canvas_item;
uniform vec4 colour : source_color = vec4(0.72, 0.06, 0.04, 1.0);
void fragment() {
	float y = UV.y * 2.0 - 1.0;
	vec3 c = colour.rgb * (1.15 - 0.6 * y * y);
	c += colour.rgb * 0.35 * smoothstep(0.0, -0.9, y);
	COLOR = vec4(c, 1.0);
}
"""

## The game's globe frames are square pictures of the liquid: cut round (by the picture's own
## place, not its UV, which is the atlas's), with a dark rim (ours).
const ROUND_SHADER := """
shader_type canvas_item;
uniform float side = 64.0;
varying vec2 at;
void vertex() {
	at = VERTEX / side;
}
void fragment() {
	vec2 p = at * 2.0 - 1.0;
	float r = length(p);
	if (r > 1.0) {
		discard;
	}
	vec4 c = texture(TEXTURE, UV) * COLOR;
	c.rgb *= mix(1.0, 0.35, smoothstep(0.82, 1.0, r));
	COLOR = c;
}
"""

var slots: Array = []        # [{"button", "icon", "shade", "time"}] per skill slot
var portal_button: Button
var life_globe: ColorRect
var resource_globe: ColorRect
var life_label: Label
var resource_label: Label
# the game's globes (Textures\2DUI_HealthGlobe_Classic, 2DUI_<Class>ResourceGlobe): 60 frames each,
# played at GLOBE_FPS (our rate) and cut from the top by the fill; [clip, picture, frames, atlas size]
var globes: Array = [[], []]
const GLOBE_FPS := 20.0
var target_box: VBoxContainer  # the attacked creature: its name and life, at the top
var target_name: Label
var target_bar: ProgressBar
var target_line: Label          # an elite's affixes under its name
var target_fill: StyleBoxFlat
var target_until := 0.0
const TARGET_SHOWN := 0.5      # seconds after the last update (main.gd refreshes it every frame while targeted)
var xp_bar: ProgressBar        # the experience to the next level, under the bar of skills
var level_label: Label         # level and gold, above the bar of skills at its left


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(row)
	var life := _globe(Color(0.78, 0.08, 0.06))
	life_globe = life[0]
	life_label = life[1]
	row.add_child(life[2])
	for i in SLOT_KEYS.size():
		row.add_child(_slot(i))
	portal_button = Button.new()
	portal_button.custom_minimum_size = Vector2(SLOT_SIZE, SLOT_SIZE)
	portal_button.focus_mode = Control.FOCUS_NONE
	portal_button.expand_icon = true
	portal_button.tooltip_text = "Town portal (T)"
	portal_button.pressed.connect(func() -> void: portal_clicked.emit())
	var t := _key_label("T")
	portal_button.add_child(t)
	row.add_child(portal_button)
	var res := _globe(Color(0.85, 0.45, 0.05))
	resource_globe = res[0]
	resource_label = res[1]
	row.add_child(res[2])
	target_box = VBoxContainer.new()
	target_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	target_box.visible = false
	target_name = Label.new()
	target_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	target_name.add_theme_color_override("font_outline_color", Color.BLACK)
	target_name.add_theme_constant_override("outline_size", 4)
	target_box.add_child(target_name)
	target_line = Label.new()
	target_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	target_line.add_theme_color_override("font_outline_color", Color.BLACK)
	target_line.add_theme_constant_override("outline_size", 3)
	target_line.add_theme_font_size_override("font_size", 13)
	target_line.visible = false
	target_box.add_child(target_line)
	target_bar = ProgressBar.new()
	target_bar.custom_minimum_size = Vector2(320, 14)
	target_bar.show_percentage = false
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.7, 0.06, 0.05)
	target_fill = fill
	target_bar.add_theme_stylebox_override("fill", fill)
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0.05, 0.03, 0.03, 0.85)
	target_bar.add_theme_stylebox_override("background", back)
	target_box.add_child(target_bar)
	add_child(target_box)
	var place_target := func() -> void:
		target_box.position = Vector2((size.x - target_box.size.x) / 2.0, 8.0)
	target_box.resized.connect(place_target)
	resized.connect(place_target)
	place_target.call_deferred()
	xp_bar = ProgressBar.new()
	xp_bar.show_percentage = false
	xp_bar.mouse_filter = Control.MOUSE_FILTER_PASS
	var xp_fill := StyleBoxFlat.new()
	xp_fill.bg_color = Color(0.85, 0.7, 0.25)
	xp_bar.add_theme_stylebox_override("fill", xp_fill)
	var xp_back := StyleBoxFlat.new()
	xp_back.bg_color = Color(0.05, 0.04, 0.02, 0.85)
	xp_bar.add_theme_stylebox_override("background", xp_back)
	add_child(xp_bar)
	level_label = Label.new()
	level_label.add_theme_color_override("font_outline_color", Color.BLACK)
	level_label.add_theme_constant_override("outline_size", 4)
	level_label.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(level_label)
	var place := func() -> void:  # centred at the bottom of the window, over the status line
		if dialog != null:
			return  # on the game's bar
		row.position = Vector2((size.x - row.size.x) / 2.0, size.y - row.size.y - BOTTOM)
		xp_bar.size = Vector2(row.size.x, 6)
		xp_bar.position = Vector2(row.position.x, row.position.y + row.size.y + 2)
		level_label.position = Vector2(row.position.x, row.position.y - level_label.size.y - 2)
	row.resized.connect(place)
	resized.connect(place)
	place.call_deferred()


func _globe(colour: Color) -> Array:
	var box := Control.new()
	box.custom_minimum_size = Vector2(GLOBE_SIZE, GLOBE_SIZE)
	var rect := ColorRect.new()
	rect.size = Vector2(GLOBE_SIZE, GLOBE_SIZE)
	var m := ShaderMaterial.new()
	var s := Shader.new()
	s.code = GLOBE_SHADER
	m.shader = s
	m.set_shader_parameter("colour", colour)
	rect.material = m
	rect.mouse_filter = Control.MOUSE_FILTER_PASS
	box.add_child(rect)
	var clip := Control.new()  # the game's globe, shown up to the fill
	clip.clip_contents = true
	clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip.size = Vector2(GLOBE_SIZE, GLOBE_SIZE)
	var picture := TextureRect.new()
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_SCALE
	picture.size = Vector2(GLOBE_SIZE, GLOBE_SIZE)
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var round := ShaderMaterial.new()
	var rs := Shader.new()
	rs.code = ROUND_SHADER
	round.shader = rs
	round.set_shader_parameter("side", float(GLOBE_SIZE))
	picture.material = round
	clip.add_child(picture)
	box.add_child(clip)
	rect.set_meta("globe", [clip, picture])
	var label := Label.new()
	label.size = Vector2(GLOBE_SIZE, GLOBE_SIZE)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 4)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(label)
	return [rect, label, box]


func _key_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 11)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 4)
	l.position = Vector2(3, SLOT_SIZE - 17)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _slot(i: int) -> Control:
	var b := Button.new()
	b.custom_minimum_size = Vector2(SLOT_SIZE, SLOT_SIZE)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(func() -> void: slot_clicked.emit(i))
	var icon := TextureRect.new()
	icon.size = Vector2(SLOT_SIZE - 4, SLOT_SIZE - 4)
	icon.position = Vector2(2, 2)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_SCALE
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(icon)
	var shade := ColorRect.new()  # a cooldown: darkened from the top, its seconds over it
	shade.color = Color(0, 0, 0, 0.65)
	shade.position = Vector2(2, 2)
	shade.size = Vector2(SLOT_SIZE - 4, 0)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(shade)
	var time := Label.new()
	time.size = Vector2(SLOT_SIZE, SLOT_SIZE)
	time.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	time.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	time.add_theme_color_override("font_outline_color", Color.BLACK)
	time.add_theme_constant_override("outline_size", 4)
	time.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(time)
	var key := _key_label(SLOT_KEYS[i])
	b.add_child(key)
	slots.append({"button": b, "icon": icon, "shade": shade, "time": time, "key": key, "key_text": SLOT_KEYS[i]})
	return b


## The key shown on a slot (its bound key).
func set_key(i: int, text: String) -> void:
	slots[i]["key"].text = text
	slots[i]["key_text"] = text


## The potion slot: the potion's icon and how many the hero carries (0: none, dimmed).
func set_potion(icon: Texture2D, count: int, name: String) -> void:
	var s: Dictionary = slots[POTION_SLOT]
	s["icon"].texture = icon
	s["icon"].modulate = Color.WHITE if count > 0 else Color(1, 1, 1, 0.35)
	s["button"].tooltip_text = "%s (%s): %d" % [name, s["key_text"], count] if not name.is_empty() else "(%s)" % s["key_text"]


## A slot's skill: its icon (null: none) and name (the tooltip).
func set_slot(i: int, icon: Texture2D, name: String) -> void:
	var k: String = slots[i]["key_text"]
	slots[i]["icon"].texture = icon
	slots[i]["button"].tooltip_text = "%s (%s)\nclick to pick another skill" % [name, k] \
			if not name.is_empty() else "empty (%s): click to pick a skill" % k


## A slot's cooldown: `left` seconds of `total` (0: ready).
func set_cooldown(i: int, left: float, total: float) -> void:
	var shade: ColorRect = slots[i]["shade"]
	var f := clampf(left / total, 0.0, 1.0) if total > 0.0 else 0.0
	shade.size.y = (SLOT_SIZE - 4) * f
	slots[i]["time"].text = ("%.1f" % left if left < 10.0 else "%d" % int(left)) if left > 0.0 else ""


## A globe's frames from the game (0 life, 1 resource): an atlas and its frames' rects (0..1); a null
## atlas leaves the drawn globe.
func set_globe(which: int, atlas: Texture2D, frames: Array) -> void:
	var rect: ColorRect = life_globe if which == 0 else resource_globe
	var parts: Array = rect.get_meta("globe")
	parts[1].texture = null
	globes[which] = []
	if atlas == null or frames.is_empty():
		return
	var cut: Array = []
	var s := Vector2(atlas.get_width(), atlas.get_height())
	for f: Rect2 in frames:
		var t := AtlasTexture.new()
		t.atlas = atlas
		t.region = Rect2(f.position * s, f.size * s)
		cut.append(t)
	globes[which] = [parts[0], parts[1], cut]
	parts[1].texture = cut[0]


func _fill_globe(rect: ColorRect, f: float) -> void:
	var parts: Array = rect.get_meta("globe")
	var shown: bool = parts[1].texture != null
	rect.material.set_shader_parameter("fill", 0.0 if shown else f)
	var clip: Control = parts[0]
	var cut := GLOBE_SIZE * (1.0 - clampf(f, 0.0, 1.0))
	clip.position.y = cut
	clip.size.y = GLOBE_SIZE - cut
	parts[1].position.y = -cut


func set_life(value: float, maximum: float) -> void:
	_fill_globe(life_globe, value / maximum if maximum > 0.0 else 0.0)
	if frame != null:
		var bar: Control = frame.node("health")
		_set_fill(bar, value / maximum if maximum > 0.0 else 0.0)
		bar.mouse_filter = Control.MOUSE_FILTER_PASS
		bar.tooltip_text = "Life %d / %d" % [int(value), int(maximum)]
	life_label.text = "%d" % int(roundf(value))
	life_globe.tooltip_text = "Life %d / %d" % [int(value), int(maximum)]


func set_resource(name: String, value: float, maximum: float, colour: Color) -> void:
	_fill_globe(resource_globe, value / maximum if maximum > 0.0 else 0.0)
	resource_globe.material.set_shader_parameter("colour", colour)
	resource_label.text = "%d" % int(roundf(value))
	resource_globe.tooltip_text = "%s %d / %d" % [name, int(value), int(maximum)]


## The targeted creature's name and life (main.gd _target_bar sets it every frame while it is targeted,
## braki 53; gone TARGET_SHOWN after the last call, at once with a value of 0). Its name in `colour`,
## the line under it, in the HUD layout's hp_bar_<frame> window (normal, minion, special; else by rank).
func set_target(name: String, value: float, maximum: float, colour := Color.WHITE, line := "", big := false,
		rank := "", frame := "") -> void:
	if value <= 0.0:
		for k: String in frame_bars:
			(frame_bars[k]["bar"] as Control).visible = false
		target_box.visible = false
		target_until = 0.0
		return
	if not frame_bars.is_empty():
		var kind := frame if frame_bars.has(frame) else "minion" if rank == "minion" \
				else ("normal" if rank.is_empty() else "special")
		for k: String in frame_bars:
			(frame_bars[k]["bar"] as Control).visible = k == kind
		var parts: Dictionary = frame_bars.get(kind, frame_bars.values()[0])
		(parts["name"] as Label).text = name
		(parts["name"] as Label).add_theme_color_override("font_color", colour)
		(parts["affixes"] as Label).text = line
		var fill := parts["fill"] as Range
		fill.max_value = maximum
		fill.value = value
		target_box.visible = false
		target_until = Time.get_ticks_msec() / 1000.0 + TARGET_SHOWN
		return
	target_name.text = name
	target_name.add_theme_color_override("font_color", colour)
	target_name.add_theme_font_size_override("font_size", 22 if big else 16)
	target_line.text = line
	target_line.visible = not line.is_empty()
	target_bar.custom_minimum_size = Vector2(520 if big else 320, 18 if big else 14)
	target_fill.bg_color = Color(0.85, 0.3, 0.05) if big else Color(0.7, 0.06, 0.05)
	target_bar.max_value = maximum
	target_bar.value = value
	target_box.visible = true
	target_until = Time.get_ticks_msec() / 1000.0 + TARGET_SHOWN


## The hero's level, its experience towards the next (need 0: the last level), its gold, and its
## attributes in the level label's tooltip.
var word := func(english: String) -> String: return english  # main.gd: the game's words (game_text.gd)


## The game's bar (GameHUDPC.ui) under ours: our globes, slots and portal on its places, its
## experience bar, its buttons for the skills, the inventory, the quests and the menu. Its stone frame
## is a 3-D actor of the game's interface, not drawn.
func use_game() -> bool:
	if dialog != null:
		return true
	if UiDialogLib.game == null:
		return false
	dialog = UiDialogLib.build("GameHUDPC", "", HUD_SKIP)
	if dialog == null:
		return false
	add_child(dialog)
	move_child(dialog, 0)
	var row: Control = life_globe.get_parent().get_parent()
	row.visible = false
	if not _use_frame():
		for pair: Array in [[life_globe, Rect2(149, 611, 101, 101)], [resource_globe, Rect2(710, 611, 101, 101)]]:
			var box: Control = (pair[0] as Control).get_parent()
			_move(box, pair[1], Vector2(GLOBE_SIZE, GLOBE_SIZE))
	for i in mini(slots.size(), HUD_SLOTS.size()):
		var r: Rect2 = dialog.call("canvas_rect", HUD_SLOTS[i])
		if r.size == Vector2.ZERO:
			r.size = Vector2(38, 38)
		_move(slots[i]["button"], r, Vector2(SLOT_SIZE, SLOT_SIZE))
	_move(portal_button, dialog.call("canvas_rect", "button_recall"), Vector2(SLOT_SIZE * 23.0 / 38.0, SLOT_SIZE))
	xp_bar.visible = false
	remove_child(level_label)
	dialog.place(level_label, Rect2(256, 638, 300, 16))
	level_label.add_theme_font_size_override("font_size", 11)
	for which: String in ["skills", "inventory", "quests", "menu"]:
		var w := which
		dialog.on("button_" + which, func() -> void: panel_clicked.emit(w))
	return true


## The player frame of the game's console screen (ConsoleHUD.ui, player 1: its frame and glass, the
## life bar, the experience bar, the level): the game's PC frame around the globes is a 3-D actor
## that the console builds have not. Our resource globe in its globe's place, our life in its bar;
## our life globe is not shown.
func _use_frame() -> bool:
	var f: Control = UiDialogLib.build("ConsoleHUD", "", FRAME_SKIP)
	if f == null:
		return false
	f.set_meta("no_tr", true)
	var all: Array = [f]
	var i := 0
	while i < all.size():  # it only shows: the world under it takes the mouse
		if all[i] is Control:
			(all[i] as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
		all.append_array(all[i].get_children())
		i += 1
	add_child(f)
	for k: String in f.nodes.keys():  # the creatures' bars (not their parts): shown by set_target
		if k.get_extension().begins_with("hp_bar") or k.begins_with("hp_bar"):
			(f.nodes[k] as Control).visible = false
	for kind: String in ["normal", "minion", "special"]:
		var parts := {}
		for k: String in f.nodes.keys():
			var at := k.find("hp_bar_" + kind)
			if at < 0:
				continue
			var rest := k.substr(at + ("hp_bar_" + kind).length())
			match rest:
				"": parts["bar"] = f.nodes[k]
				".name": parts["name"] = f.nodes[k]
				".affixes": parts["affixes"] = f.nodes[k]
				".progressbar": parts["fill"] = f.nodes[k]
		if parts.size() == 4:
			frame_bars[kind] = parts
	f.show_node("player1", true)
	for n in range(1, 15):
		var slot: Control = f.node("buffslot%d" % n)
		if slot == null:
			continue
		slot.visible = false
		var pic := TextureRect.new()
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_SCALE
		pic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.add_child(pic)
		var secs := Label.new()
		secs.add_theme_font_size_override("font_size", 10)
		secs.add_theme_constant_override("outline_size", 3)
		secs.add_theme_color_override("font_outline_color", Color.BLACK)
		secs.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		secs.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		secs.offset_top = -4.0
		secs.offset_bottom = 10.0
		secs.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.add_child(secs)
		buff_slots.append([slot, pic, secs])
	var globe_place: Control = f.node("resource1")
	var bar: Control = f.node("health")
	if globe_place == null or bar == null:
		f.queue_free()
		return false
	frame = f
	var res_box: Control = resource_globe.get_parent()
	res_box.get_parent().remove_child(res_box)
	globe_place.add_child(res_box)
	res_box.position = Vector2.ZERO
	res_box.custom_minimum_size = Vector2.ZERO
	res_box.size = Vector2(GLOBE_SIZE, GLOBE_SIZE)
	res_box.scale = globe_place.size / GLOBE_SIZE
	life_globe.get_parent().visible = false
	_bar_fill(bar, Color(0.72, 0.06, 0.04), Vector2(2, 3))
	var xp_place: Control = f.node("xp")
	if xp_place != null:
		_bar_fill(xp_place, Color(0.85, 0.55, 0.12), Vector2(1, 1))
	life_label.get_parent().remove_child(life_label)
	bar.add_child(life_label)
	life_label.position = Vector2.ZERO
	life_label.size = bar.size
	life_label.add_theme_font_size_override("font_size", 12)
	f.set_text("name", "")
	for k: String in dialog.nodes.keys():  # the bar's experience: the frame shows it
		if k.ends_with("progressbar_experience"):
			(dialog.nodes[k] as Control).visible = false
	return true


## The hero's buffs in the frame's slots, in the order given: {kind: seconds left}.
func set_buffs(left: Dictionary) -> void:
	var kinds := left.keys()
	for i in buff_slots.size():
		var s: Array = buff_slots[i]
		var on := i < kinds.size()
		(s[0] as Control).visible = on
		if not on:
			continue
		var kind := String(kinds[i])
		(s[1] as TextureRect).texture = UiDialogLib.frame(String(BUFF_ICONS.get(kind, "")))
		var t := ceili(float(left[kind]))
		(s[2] as Label).text = "%d:%02d" % [t / 60, t % 60] if t >= 60 else str(t)


## A fill of ours in one of the frame's bars (the game draws its fills with a shader of its own),
## `inset` from its sides; _set_fill sets how much.
func _bar_fill(bar: Control, colour: Color, inset: Vector2) -> void:
	var fill := ColorRect.new()
	fill.name = "Fill"
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fm := ShaderMaterial.new()
	var fs := Shader.new()
	fs.code = LIFE_BAR_SHADER
	fm.shader = fs
	fm.set_shader_parameter("colour", colour)
	fill.material = fm
	fill.position = inset
	fill.size = bar.size - inset * 2.0
	bar.add_child(fill)
	bar.set_meta("fill_width", fill.size.x)


func _set_fill(bar: Control, f: float) -> void:
	var fill := bar.get_node_or_null("Fill") as Control
	if fill != null:
		fill.size.x = float(bar.get_meta("fill_width")) * clampf(f, 0.0, 1.0)


## Puts one of ours on the game's bar at `r` (canvas), scaled from its own size `own`.
func _move(c: Control, r: Rect2, own: Vector2) -> void:
	c.get_parent().remove_child(c)
	dialog.place(c, Rect2(r.position, own))
	c.custom_minimum_size = Vector2.ZERO
	c.size = own
	c.scale = r.size / own


func set_progress(level: int, xp: int, need: int, gold: int, stats: String) -> void:
	if dialog != null:
		dialog.set_value("game_progressBar_experience", float(xp) / need if need > 0 else 1.0)
		var bar: Control = dialog.node("game_progressBar_experience")
		if bar != null:
			bar.mouse_filter = Control.MOUSE_FILTER_PASS
			bar.tooltip_text = "%s %d / %d" % [word.call("Experience"), xp, need] if need > 0 else "Highest level"
	if frame != null:
		var xp_place: Control = frame.node("xp")
		if xp_place != null:
			_set_fill(xp_place, float(xp) / need if need > 0 else 1.0)
		frame.set_text("level", str(level))
	xp_bar.max_value = maxi(1, need)
	xp_bar.value = xp if need > 0 else need
	xp_bar.tooltip_text = "%s %d / %d" % [word.call("Experience"), xp, need] if need > 0 else "Highest level"
	level_label.text = "%s %d    %s %d" % [word.call("Level"), level, word.call("Gold"), gold] if frame == null \
			else "%s %d" % [word.call("Gold"), gold]  # the level in the frame
	level_label.tooltip_text = stats


func _process(_delta: float) -> void:
	var frame := int(Time.get_ticks_msec() / 1000.0 * GLOBE_FPS)
	for g: Array in globes:
		if not g.is_empty():
			g[1].texture = g[2][frame % g[2].size()]
	if Time.get_ticks_msec() / 1000.0 > target_until:
		target_box.visible = false
		for k: String in frame_bars:
			(frame_bars[k]["bar"] as Control).visible = false


func set_portal_icon(icon: Texture2D) -> void:
	portal_button.icon = icon
