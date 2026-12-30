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
var buff_slots: Array = []  # [slot Control, TextureRect, Label (time), Label (instances)]
## The buffs' icons in the game's 2DUIBuffIcons (Buff_<name>); ours for the kinds it has none of.
const BUFF_ICONS := {"Blessed": "Buff_Blessed", "Enlightened": "Buff_Enlightened", "Fortune": "Buff_Fortune",
		"Frenzied": "Buff_Frenzied", "Reloaded": "Buff_Skill", "Skill": "Buff_Skill", "Hoarder": "Buff_Fortune"}
const FRAME_SKIP := ["hp_bar_bounty", "hp_bar_avenger", "online",
		"fastaccessmenu", "eventlist", "cooplootp1trail", "cooplootp1", "cooplootfx", "skillsparent",
		"hudnotify", "potionwindow", "potionicon", "potioncooldownguttercover", "potioncooldowncover",
		"potioncooldownspark", "anim_cooldownwhiteout", "potionbutton", "potioncountshadow", "potioncount", "death",
		"divider", "paragonxp", "apprenticewings", "crown", "mailnotifyp1solo",
		"lostfx", "expiredfx", "durability", "resource2", "resource3",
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
uniform float forecast = 0.0;  // the heal forecast's level, drawn lighter above the fill
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	if (r > 1.0) {
		discard;
	}
	float level = 1.0 - UV.y;
	vec3 c = level <= fill ? colour.rgb * (0.45 + 0.75 * (1.0 - r * r))
			: (level <= forecast ? mix(colour.rgb, vec3(1.0), 0.35) * 0.6 : vec3(0.04, 0.03, 0.03));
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
# played at GLOBE_FPS and cut from the top by the fill; [clip, picture, frames, atlas size]
var globes: Array = [[], []]
const GLOBE_FPS := 30.0  # the resource globes' .an2 files (the life globe has none: the same)
var target_box: VBoxContainer  # the attacked creature: its name and life, at the top
var target_name: Label
var target_bar: ProgressBar
var target_line: Label          # an elite's affixes under its name
var target_fill: StyleBoxFlat
var target_until := 0.0
const TARGET_SHOWN := 0.5      # seconds after the last update (main.gd refreshes it every frame while targeted)
var xp_bar: ProgressBar        # the experience to the next level, under the bar of skills
var level_label: Label         # level and gold, above the bar of skills at its left

## The console HUD's life curve (braki 68): the life share f = current / maximum is shown as f x 0.9
## below 0.5, 0.45 + (f - 0.5) x 0.75 up to 0.9, 0.75 + (f - 0.9) x 2.5 above (half life reads a
## little under half; the last tenth fills the top quarter). The heal forecast goes through it too.
static func life_shown(f: float) -> float:
	f = clampf(f, 0.0, 1.0)
	if f < 0.5:
		return f * 0.9
	if f < 0.9:
		return 0.45 + (f - 0.5) * 0.75
	return 0.75 + (f - 0.9) * 2.5


## Low life: the shown life at or under this (real life under about 36.7 %) turns on the frame's
## low-life bar and glow (lowhealth, lowhp_glow); off again above it.
const LOW_LIFE_SHOWN := 0.33
const LOW_LIFE_PULSE := 1.2  # without the frame: the life globe pulses this many times a second (ours)
var life_low := false
var low_nodes: Array = []  # the frame's low-life windows

## A skill's cooldown on its slot (braki 68, the console's): a dark cover over the button and a ring just
## outside its circle, from 12 o'clock clockwise with the elapsed share, of RING_STEPS steps of 3
## degrees, a fifth of the button's radius wide (every other step pokes out to that width, ours: the
## others half as wide), the UI timer's main colour at alpha 0xC4, its last RING_LEAD steps blending to
## the timer's highlight colour, a spark on the leading edge. No seconds written. When it ends the
## button flashes (FLASH_KEYS: seconds -> alpha, linear between).
const RING_STEPS := 120
const RING_LEAD := 13
const RING_ALPHA := 196.0 / 255.0
const RING_MAIN := Color(0.55, 0.72, 1.0)       # the UI timer's main colour: not read (ours)
const RING_HIGHLIGHT := Color(1.0, 0.97, 0.85)  # its highlight colour: not read (ours)
const FLASH_KEYS := [[0.0, 0.0], [0.15, 0.85], [0.2, 0.85], [0.3, 0.45], [0.35, 0.45], [0.45, 0.85],
		[0.5, 0.85], [0.65, 0.0]]


## The ready flash's alpha `t` seconds after a cooldown ended (0 past its last key).
static func flash_alpha(t: float) -> float:
	if t <= 0.0:
		return 0.0
	for k in range(1, FLASH_KEYS.size()):
		var a: Array = FLASH_KEYS[k - 1]
		var b: Array = FLASH_KEYS[k]
		if t <= float(b[0]):
			var span: float = float(b[0]) - float(a[0])
			return lerpf(float(a[1]), float(b[1]), (t - float(a[0])) / span if span > 0.0 else 1.0)
	return 0.0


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
	var shade := ColorRect.new()  # a cooldown: a dark cover over the whole button
	shade.color = Color(0, 0, 0, 0.65)
	shade.position = Vector2(2, 2)
	shade.size = Vector2(SLOT_SIZE - 4, SLOT_SIZE - 4)
	shade.visible = false
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(shade)
	var flash := ColorRect.new()  # the ready flash (white: ours)
	flash.color = Color(1, 1, 1, 0)
	flash.position = Vector2(2, 2)
	flash.size = Vector2(SLOT_SIZE - 4, SLOT_SIZE - 4)
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(flash)
	var ring := Control.new()  # the cooldown ring, drawn just outside the button's circle
	ring.size = Vector2(SLOT_SIZE, SLOT_SIZE)
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(ring)
	var buff := ColorRect.new()  # a buff's remaining duration: a small bar under the button
	buff.color = Color(0.95, 0.8, 0.35)
	buff.position = Vector2(2, SLOT_SIZE + 1)
	buff.size = Vector2(0, 3)
	buff.visible = false
	buff.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(buff)
	var count := Label.new()  # charges, or a buff's stacks (top right: ours)
	count.size = Vector2(SLOT_SIZE - 4, 16)
	count.position = Vector2(0, 1)
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	count.add_theme_font_size_override("font_size", 12)
	count.add_theme_color_override("font_outline_color", Color.BLACK)
	count.add_theme_constant_override("outline_size", 4)
	count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(count)
	var key := _key_label(SLOT_KEYS[i])
	b.add_child(key)
	var s := {"button": b, "icon": icon, "shade": shade, "flash": flash, "ring": ring, "buff": buff,
			"count": count, "key": key, "key_text": SLOT_KEYS[i], "share": 0.0, "flash_at": -1.0}
	ring.draw.connect(func() -> void: _draw_ring(ring, float(s["share"])))
	slots.append(s)
	return b


## The cooldown ring on `ring` (a slot's size): `share` of the cooldown gone (0: none drawn).
func _draw_ring(ring: Control, share: float) -> void:
	var steps := int(clampf(share, 0.0, 1.0) * RING_STEPS)
	if steps <= 0:
		return
	var c := ring.size / 2.0
	var r := SLOT_SIZE / 2.0
	var w := r / 5.0
	var step := TAU / RING_STEPS
	for k in steps:
		var a0 := -PI / 2.0 + k * step
		var a1 := a0 + step
		var out: float = r + (w if k % 2 == 0 else w * 0.5)
		var col := RING_MAIN
		var lead := k - (steps - RING_LEAD)
		if lead >= 0:
			col = RING_MAIN.lerp(RING_HIGHLIGHT, float(lead + 1) / RING_LEAD)
		col.a = RING_ALPHA
		ring.draw_colored_polygon(PackedVector2Array([c + Vector2.from_angle(a0) * r, c + Vector2.from_angle(a1) * r,
				c + Vector2.from_angle(a1) * out, c + Vector2.from_angle(a0) * out]), col)
	var edge := -PI / 2.0 + steps * step  # the spark on the leading edge (a dot: ours)
	ring.draw_circle(c + Vector2.from_angle(edge) * (r + w * 0.5), w * 0.6, Color(1.0, 1.0, 0.9, 0.9))


## The pad's glyph on a slot in place of its key's name (`logical` "": the key's name again).
func set_key_glyph(i: int, logical: String, kind: String) -> void:
	var s: Dictionary = slots[i]
	if s.has("glyph") and is_instance_valid(s["glyph"]):
		(s["glyph"] as Node).queue_free()
	s.erase("glyph")
	(s["key"] as Label).visible = logical.is_empty()
	if logical.is_empty():
		return
	var glyph := pad_glyph(logical, kind, 18.0)
	glyph.position = Vector2(2, SLOT_SIZE - 20)
	(s["button"] as Control).add_child(glyph)
	s["glyph"] = glyph


## --- Pad button glyphs (braki2 195). The game draws a {icon:NAME} token and its button legend from
## one glyph atlas per platform (2DUIFontIcons_<platform>.tex); the PS4 one exists only in the Xbox
## 360 data, which the engine does not read, so these glyphs are our own (ours): the face buttons as
## the PS symbols drawn on a dark disc (Cross blue, Circle red, Square pink, Triangle green, as the
## PS4 atlas colours them), the other buttons as their PS names on a dark plate. The set by the pad's
## kind (main.gd pad_kind): Share on a DualShock 4 and any other pad, Create on a DualSense ("ps5");
## the touchpad for the logical back (and the Switch texts' plus), Options for start (and minus). A
## token's NAME is the game's logical one (button1..4, l1 r1 l2 r2 l3 r3, up down left right, back
## start, l_stick r_stick, the PS4 atlas's own options, share, touchpad_left / right, Dpad_H_Button,
## Dpad_V_Button); its "_label" style is the same glyph here.
const PAD_FACE := {"button1": Color(0.45, 0.62, 0.95), "button2": Color(0.92, 0.33, 0.35),
		"button3": Color(0.9, 0.5, 0.78), "button4": Color(0.3, 0.8, 0.6)}


## The glyphs' names by logical name for a pad's kind ("ps5", "ps4", "").
static func pad_glyph_set(kind: String) -> Dictionary:
	return {"button1": "Cross", "button2": "Circle", "button3": "Square", "button4": "Triangle",
			"l1": "L1", "r1": "R1", "l2": "L2", "r2": "R2", "l3": "L3", "r3": "R3",
			"up": "Up", "down": "Down", "left": "Left", "right": "Right",
			"back": "Touchpad", "plus": "Touchpad", "touchpad_left": "Touchpad", "touchpad_right": "Touchpad",
			"start": "Options", "minus": "Options", "options": "Options", "share": "Create" if kind == "ps5" else "Share",
			"l_stick": "L Stick", "r_stick": "R Stick", "dpad_h_button": "Left/Right", "dpad_v_button": "Up/Down"}


## A token's glyph name (its "_label" style the same; an unknown one upper-cased).
static func pad_glyph_name(logical: String, kind: String) -> String:
	var n := logical.to_lower().trim_suffix("_label")
	return String(pad_glyph_set(kind).get(n, n.to_upper()))


## A drawn glyph `px` pixels high (a plate as wide as its name).
static func pad_glyph(logical: String, kind: String, px: float) -> Control:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.custom_minimum_size = Vector2(px, px)
	c.size = c.custom_minimum_size
	var n := logical.to_lower().trim_suffix("_label")
	var text := pad_glyph_name(n, kind)
	if not PAD_FACE.has(n):
		var font := ThemeDB.fallback_font
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(px * 0.55)).x
		c.custom_minimum_size.x = maxf(px, w + px * 0.6)
		c.size = c.custom_minimum_size
	c.draw.connect(func() -> void: _draw_pad_glyph(c, n, text))
	return c


static func _draw_pad_glyph(c: Control, n: String, text: String) -> void:
	var s := c.size
	var mid := s / 2.0
	var r := minf(s.x, s.y) / 2.0
	if PAD_FACE.has(n):
		c.draw_circle(mid, r, Color(0.08, 0.08, 0.1, 0.92))
		var col: Color = PAD_FACE[n]
		var k := r * 0.5
		var w := maxf(1.5, r * 0.18)
		match n:
			"button1":  # the cross
				c.draw_line(mid + Vector2(-k, -k), mid + Vector2(k, k), col, w, true)
				c.draw_line(mid + Vector2(-k, k), mid + Vector2(k, -k), col, w, true)
			"button2":  # the circle
				c.draw_arc(mid, k, 0.0, TAU, 32, col, w, true)
			"button3":  # the square
				c.draw_rect(Rect2(mid - Vector2(k, k) * 0.85, Vector2(k, k) * 1.7), col, false, w)
			"button4":  # the triangle
				c.draw_polyline(PackedVector2Array([mid + Vector2(0, -k), mid + Vector2(k, k * 0.75),
						mid + Vector2(-k, k * 0.75), mid + Vector2(0, -k)]), col, w, true)
		return
	var plate := StyleBoxFlat.new()
	plate.bg_color = Color(0.08, 0.08, 0.1, 0.92)
	plate.border_color = Color(0.7, 0.7, 0.75)
	plate.set_border_width_all(1)
	plate.set_corner_radius_all(int(r * 0.6))
	c.draw_style_box(plate, Rect2(Vector2.ZERO, s))
	var font := ThemeDB.fallback_font
	var fs := int(s.y * 0.55)
	var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	c.draw_string(font, Vector2((s.x - tw) / 2.0, s.y / 2.0 + fs * 0.36), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)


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
	slots[i]["normal"] = icon
	slots[i]["looks"] = []
	slots[i]["button"].tooltip_text = "%s (%s)\nclick to pick another skill" % [name, k] \
			if not name.is_empty() else "empty (%s): click to pick a skill" % k


## A slot's other icons: pointed at, pressed, not to be used (null: the normal one).
func set_slot_looks(i: int, looks: Array) -> void:
	slots[i]["looks"] = looks


func set_slot_usable(i: int, usable: bool) -> void:
	slots[i]["usable"] = usable


## The skill of slot `i` was just used: its pressed icon for a moment (PRESSED_FOR seconds, ours).
const PRESSED_FOR := 0.15
func slot_pressed(i: int) -> void:
	if i >= 0 and i < slots.size():
		slots[i]["pressed_at"] = Time.get_ticks_msec() / 1000.0


## The icon a slot shows now: pressed before not to be used before pointed at (ours).
func _slot_look(s: Dictionary, now: float) -> void:
	var looks: Array = s.get("looks", [])
	if looks.size() < 3:
		return
	var b: BaseButton = s["button"]
	var which := 1 if b.button_pressed or now - float(s.get("pressed_at", -INF)) < PRESSED_FOR \
			else 2 if not bool(s.get("usable", true)) else 0 if b.is_hovered() else -1
	var look: Texture2D = looks[which] if which >= 0 and looks[which] != null else s["normal"]
	if s["icon"].texture != look:
		s["icon"].texture = look


## A slot's cooldown: `left` seconds of `total` (0: ready): the cover and the ring while it runs, the
## flash when it ends.
func set_cooldown(i: int, left: float, total: float) -> void:
	var s: Dictionary = slots[i]
	var cooling := left > 0.0 and total > 0.0
	if (s["shade"] as ColorRect).visible and not cooling:
		s["flash_at"] = Time.get_ticks_msec() / 1000.0
	(s["shade"] as ColorRect).visible = cooling
	var share: float = 1.0 - clampf(left / total, 0.0, 1.0) if cooling else 0.0
	if absf(share - float(s["share"])) * RING_STEPS >= 1.0 or (share == 0.0) != (float(s["share"]) == 0.0):
		s["share"] = share
		(s["ring"] as Control).queue_redraw()


## A slot's counters: `charges` left (a power with a charge cost, Skill_Charges; -1: none), the stacks
## of a buff on its skill (shown above 1, when it has no charges), and the share left of the longest
## buff shown on the skill button (0: no bar).
func set_slot_counts(i: int, charges: int, stacks: int, buff_left: float, active := false) -> void:
	var s: Dictionary = slots[i]
	(s["icon"] as Control).self_modulate = Color(1.35, 1.25, 1.0) if active else Color.WHITE  # (lit while its buff is on: our look)
	(s["count"] as Label).text = str(charges) if charges >= 0 else (str(stacks) if stacks > 1 else "")
	var bar: ColorRect = s["buff"]
	bar.visible = buff_left > 0.0
	bar.size.x = (SLOT_SIZE - 4) * clampf(buff_left, 0.0, 1.0)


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


func _fill_globe(rect: ColorRect, f: float, ahead := 0.0) -> void:
	var parts: Array = rect.get_meta("globe")
	var shown: bool = parts[1].texture != null
	rect.material.set_shader_parameter("fill", 0.0 if shown else f)
	rect.material.set_shader_parameter("forecast", ahead)
	var clip: Control = parts[0]
	var cut := GLOBE_SIZE * (1.0 - clampf(f, 0.0, 1.0))
	clip.position.y = cut
	clip.size.y = GLOBE_SIZE - cut
	parts[1].position.y = -cut


## The hero's life through the life curve (life_shown), and the heal forecast: max(value, `healed`,
## the life a heal in progress will reach: Hitpoints_Healed_Target) through it too, lighter.
func set_life(value: float, maximum: float, healed := 0.0) -> void:
	var f: float = life_shown(value / maximum) if maximum > 0.0 else 0.0
	var ahead: float = life_shown(maxf(value, healed) / maximum) if maximum > 0.0 else 0.0
	_fill_globe(life_globe, f, ahead)
	var low := maximum > 0.0 and f <= LOW_LIFE_SHOWN
	if low != life_low:
		life_low = low
		for n: Control in low_nodes:
			n.visible = low
		if not low:
			life_globe.get_parent().modulate = Color.WHITE
	if frame != null:
		var bar: Control = frame.node("health")
		_set_fill(bar, f, ahead)
		bar.mouse_filter = Control.MOUSE_FILTER_PASS
		bar.tooltip_text = "Life %d / %d" % [int(value), int(maximum)]
	life_label.text = "%d" % int(roundf(value))
	life_globe.tooltip_text = "Life %d / %d" % [int(value), int(maximum)]


## The resource globe; a secondary resource (`second`, "" none: the Demon Hunter's Discipline, braki2
## 110) is shown beside the primary's number and in the tooltip (ours: the console's split globe was
## not traced).
func set_resource(name: String, value: float, maximum: float, colour: Color, second := "", second_value := 0.0,
		second_max := 0.0) -> void:
	_fill_globe(resource_globe, value / maximum if maximum > 0.0 else 0.0)
	resource_globe.material.set_shader_parameter("colour", colour)
	resource_label.text = "%d" % int(roundf(value))
	resource_globe.tooltip_text = "%s %d / %d" % [name, int(value), int(maximum)]
	if not second.is_empty():
		resource_label.text += " | %d" % int(roundf(second_value))
		resource_globe.tooltip_text += "\n%s %d / %d" % [second, int(second_value), int(second_max)]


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
		var many := Label.new()  # its instances
		many.add_theme_font_size_override("font_size", 11)
		many.add_theme_constant_override("outline_size", 4)
		many.add_theme_color_override("font_outline_color", Color.BLACK)
		many.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		many.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
		many.offset_top = -4.0
		many.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.add_child(many)
		slot.mouse_filter = Control.MOUSE_FILTER_STOP  # (its words under the pointer)
		buff_slots.append([slot, pic, secs, many])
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
	_bar_fill(bar, Color(0.72, 0.06, 0.04), Vector2(2, 3), true)
	for n: String in ["lowhealth", "lowhp_glow"]:  # shown by set_life at low life
		var low: Control = f.node(n)
		if low != null:
			low.visible = life_low
			low_nodes.append(low)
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


## The hero's buffs in the frame's slots, in the order given: the shrines' {kind: seconds left}, then `more`
## (buff_bar.gd "frame": the icon, the seconds left or -1, the instances, harmful, its words).
var shrine_buffs := {}
var power_buffs: Array = []


func set_buffs(left: Dictionary, more: Variant = null) -> void:
	shrine_buffs = left
	if more is Array:
		power_buffs = more
	var shown: Array = left.keys().map(func(kind: String) -> Dictionary:
		return {"icon": UiDialogLib.frame(String(BUFF_ICONS.get(kind, ""))), "left": left[kind], "count": 1, "harmful": false, "text": ""})
	shown.append_array(power_buffs)
	for i in buff_slots.size():
		var s: Array = buff_slots[i]
		var on := i < shown.size()
		(s[0] as Control).visible = on
		if not on:
			continue
		var b: Dictionary = shown[i]
		(s[1] as TextureRect).texture = b["icon"]
		(s[0] as Control).tooltip_text = String(b["text"])
		var t := ceili(float(b["left"]))
		var label := s[2] as Label
		label.text = "" if t < 0 else ("%d:%02d" % [t / 60, t % 60] if t >= 60 else str(t))
		label.self_modulate = Color(1.0, 0.45, 0.4) if b["harmful"] else Color.WHITE
		(s[3] as Label).text = str(b["count"]) if int(b["count"]) > 1 else ""


## A fill of ours in one of the frame's bars (the game draws its fills with a shader of its own),
## `inset` from its sides; _set_fill sets how much. `forecast`: a lighter fill behind it (the heal
## forecast; its look is ours).
func _bar_fill(bar: Control, colour: Color, inset: Vector2, forecast := false) -> void:
	if forecast:
		var ahead := ColorRect.new()
		ahead.name = "Ahead"
		ahead.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ahead.color = colour.lerp(Color.WHITE, 0.35)
		ahead.color.a = 0.6
		ahead.position = inset
		ahead.size = Vector2(0, bar.size.y - inset.y * 2.0)
		bar.add_child(ahead)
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


func _set_fill(bar: Control, f: float, ahead := 0.0) -> void:
	var fill := bar.get_node_or_null("Fill") as Control
	if fill != null:
		fill.size.x = float(bar.get_meta("fill_width")) * clampf(f, 0.0, 1.0)
	var lighter := bar.get_node_or_null("Ahead") as Control
	if lighter != null:
		lighter.size.x = float(bar.get_meta("fill_width")) * clampf(maxf(f, ahead), 0.0, 1.0)


## Puts one of ours on the game's bar at `r` (canvas), scaled from its own size `own`.
func _move(c: Control, r: Rect2, own: Vector2) -> void:
	c.get_parent().remove_child(c)
	dialog.place(c, Rect2(r.position, own))
	c.custom_minimum_size = Vector2.ZERO
	c.size = own
	c.scale = r.size / own


## `rest`: the share of the level its rest experience's marker stands at (above 1: at the bar's end; 0: none).
func set_progress(level: int, xp: int, need: int, gold: int, stats: String, rest := 0.0) -> void:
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
			var mark: Control = frame.node("poolsofreflectionxpmarker")
			if mark != null:
				mark.visible = rest > 0.0
				if rest > 0.0:
					var end := xp_place.global_position.x + xp_place.size.x * xp_place.get_global_transform().get_scale().x * minf(rest, 1.0)
					mark.global_position.x = end - mark.size.x * mark.get_global_transform().get_scale().x / 2.0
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
	var now := Time.get_ticks_msec() / 1000.0
	for s: Dictionary in slots:  # the ready flashes
		_slot_look(s, now)
		if float(s["flash_at"]) < 0.0:
			continue
		var t := now - float(s["flash_at"])
		var flash: ColorRect = s["flash"]
		flash.color.a = flash_alpha(t)
		if t > float(FLASH_KEYS[FLASH_KEYS.size() - 1][0]):
			s["flash_at"] = -1.0
	if life_low and low_nodes.is_empty():  # no frame: the life globe pulses (ours)
		life_globe.get_parent().modulate = Color(1, 1, 1).lerp(Color(1.6, 0.6, 0.6),
				0.5 + 0.5 * sin(now * TAU * LOW_LIFE_PULSE))
	if Time.get_ticks_msec() / 1000.0 > target_until:
		target_box.visible = false
		for k: String in frame_bars:
			(frame_bars[k]["bar"] as Control).visible = false


func set_portal_icon(icon: Texture2D) -> void:
	portal_button.icon = icon


## Floating health bars over actors (braki 83; main.gd _health_bars says which): up to 256 slots, handed
## out again from the first each frame in the order given, the rest hidden. A slot's bar is the
## foreground picture (HEALTH_BAR_FRIEND over a friend, HEALTH_BAR_FOE over a foe) at its frame's size,
## the same picture darkened under it (ours: the template's back is not read), its centre on the
## actor's point; its text (font size 16) centred on the point, its bottom edge HEALTH_TEXT_LIFT above.
const HEALTH_BAR_FRIEND := "UI:PartyHealthBar4"
const HEALTH_BAR_FOE := "UI:PartyHealthBar2"
const HEALTH_TEXT_LIFT := 10.0
const HEALTH_BAR_SIZE := Vector2(60, 8)  # without the game's pictures (ours)
var health_layer: Control = null
var health_slots: Array = []   # [TextureProgressBar, Label]
var health_pictures := {}      # friendly -> the game's picture, once found
var health_plain: Texture2D = null  # ours, without the game's pictures


## The bars this frame: [screen point, fill 0..1, friendly, bar shown, text ("": none)] each.
func set_health_bars(bars: Array) -> void:
	if health_layer == null:
		health_layer = Control.new()
		health_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		health_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(health_layer)
		move_child(health_layer, 0)  # under the hero's bar
	for i in bars.size():
		if i >= health_slots.size():
			health_slots.append(_health_slot())
		var b: Array = bars[i]
		var bar: TextureProgressBar = health_slots[i][0]
		var label: Label = health_slots[i][1]
		var at: Vector2 = b[0]
		bar.visible = bool(b[3])
		if bar.visible:
			_health_look(bar, bool(b[2]))
			bar.value = clampf(float(b[1]), 0.0, 1.0)
			bar.position = at - bar.size / 2.0
		var text := String(b[4])
		label.visible = not text.is_empty()
		if label.visible:
			label.text = text
			label.reset_size()
			label.position = Vector2(at.x - label.size.x / 2.0, at.y - HEALTH_TEXT_LIFT - label.size.y)
	for i in range(bars.size(), health_slots.size()):
		(health_slots[i][0] as Control).visible = false
		(health_slots[i][1] as Control).visible = false


func _health_slot() -> Array:
	var bar := TextureProgressBar.new()
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.min_value = 0.0
	bar.max_value = 1.0
	bar.step = 0.0
	bar.tint_under = Color(0.18, 0.18, 0.18, 0.85)  # ours
	bar.visible = false
	health_layer.add_child(bar)
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", 16)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 4)
	label.visible = false
	health_layer.add_child(label)
	return [bar, label]


## A slot's pictures: the game's for a friend or a foe, sized to its frame; else ours, tinted.
func _health_look(bar: TextureProgressBar, friendly: bool) -> void:
	if not health_pictures.has(friendly):
		var found: Texture2D = UiDialogLib.frame(HEALTH_BAR_FRIEND if friendly else HEALTH_BAR_FOE)
		if found != null:
			health_pictures[friendly] = found
	var picture: Texture2D = health_pictures.get(friendly, null)
	if picture != null:
		if bar.texture_progress != picture:
			bar.texture_progress = picture
			bar.texture_under = picture
			bar.nine_patch_stretch = false
			bar.tint_progress = Color.WHITE
			bar.size = picture.get_size()
		return
	if health_plain == null:
		var img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
		img.fill(Color.WHITE)
		health_plain = ImageTexture.create_from_image(img)
	if bar.texture_progress != health_plain:
		bar.texture_progress = health_plain
		bar.texture_under = health_plain
		bar.nine_patch_stretch = true
		bar.size = HEALTH_BAR_SIZE
	bar.tint_progress = Color(0.2, 0.75, 0.2) if friendly else Color(0.8, 0.1, 0.08)  # ours
