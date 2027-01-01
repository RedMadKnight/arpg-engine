## The kill streak ("Massacre"), the streak of smashed things ("Destruction") and the kills by a trap, with their
## stamps on the screen (braki 72, braki2 _opis_massacre_destruction). The kill streak: every kill the hero is
## rewarded for counts and puts the monster's experience in a pool; a blow on a monster keeps it alive too. It
## breaks when nothing comes within the globals' tolerance; from the least count on, a starting time runs first
## in which it cannot break. Broken at or above the least count it pays the pool times (its tier's
## flMassacreXPBonusLevel - 1). Every new tier drops a power globe. Smashed things count while no more than
## THINGS_TIME lies between two; at the count the run speed power asks (its Script Formula 3) that power starts,
## and its own script lengthens it. A trap's kills give the resource power, longer with each.
## The stamps are the game's own (UI ConsoleGameHUDMisc, ArcadeCombatWrapper): its pictures, words and sounds.
## Their coming, going and the kill streak's new tier are the file's storyboards. Ours: the
## spark at the fuse's end (a 3-D actor in the game).
extends Node

const UiDialogLib := preload("res://viewer/ui_dialog.gd")
const SkillsLib := preload("res://viewer/skills.gd")
const TextMarks := preload("res://viewer/text_marks.gd")
const AchievementsLib := preload("res://viewer/achievements.gd")

const TIERS := [10, 20, 30, 40, 50, 75, 100, 150, 200, 300]
const POOL_RANKS := {"champion": 3.0, "rare": 5.0}   # their experience in the pool, times the monster's
const THINGS_TIME := 2.0
const TRAP_TIME := 0.5
const THINGS_POWER := "Power\\DestructionStreak_Buff_Run_Speed.pow"
const TRAP_POWER := "Power\\EnvironmentKill_Buff_Resource_Regen.pow"
const FORMULA := 0x41100          # Script Formula 0; n at + 0x10 n
const HERO_IS_RANGED := (0x50 - 0x18) / 4  # HeroData IsRanged, in loot.gd's hero row "columns"
const GLOBE_AFTER := 0.1
const LEAST_THINGS := 7.0         # when the power's formula cannot be read

const SCREEN := "game_dialog_backgroundScreen.ArcadeCombatWrapper"
const INTRO := {"massacre": 0.4, "report": 0.5, "things": 0.3, "things_report": 0.5, "trap": 0.5}
const HOLD := {"report": 3.0, "things_report": 2.0, "trap": 2.0}
const OUTRO := 0.3
const COMES := {"massacre": "anim_MassacreProgression", "report": "anim_MassacreReport", "things": "anim_DestructionProgression",
		"things_report": "anim_DestructionReport", "trap": "anim_EnvironmentKill"}
const WRAPPERS := {"massacre": "massacreprogressionwrapper", "report": "massacrereportwrapper",
		"things": "destructionprogressionwrapper", "things_report": "destructionreportwrapper", "trap": "environmentkillwrapper"}
const COLOURS := [Color8(255, 248, 193), Color8(255, 234, 0), Color8(255, 120, 0), Color8(255, 90, 0), Color8(255, 42, 0)]  # two tiers each
const SHAKE_FRAMES := 6
const SHAKE := 2.5
const FLOATS := 5
const FLOAT_SPEED := 14.0         # the old number's way up a frame, times FLOAT_SLOWS each frame
const FLOAT_SLOWS := 0.73
const FLOAT_ALPHA := [128.0, 10.0]
const FRAME := 1.0 / 60.0

var main: Node
var kills := 0
var last := 0.0                   # the last kill or blow (_now)
var grace_until := 0.0            # the starting time's end, 0 none
var tier := -1                    # the tier the globe roll last recorded
var pool := 0.0
var things := 0
var things_last := 0.0
var things_least := -1
var trapped := 0
var trapped_last := -INF

var dialog: Control = null
var tried := false
var stamp := ""                   # what the screen shows: a key of WRAPPERS, "" nothing
var leaving := false              # its outro runs
var age := 0.0
var report := {}                  # the ended kill streak's waiting report {tier, kills, bonus}
var things_ended := {}            # the ended things' {things, seconds}
var ticker := ""                  # the running number's words
var ticker_age := INF
var floats: Array = []            # [Label, frames, home]
var float_next := 0
var spark: TextureRect = null
var fuse: Control = null
var fuse_box := Rect2()


static func tier_of(count: int) -> int:
	var out := -1
	for i in TIERS.size():
		if count >= int(TIERS[i]):
			out = i
	return out


## The experience a broken streak pays: the pool times its multiplier less one, rounded down.
static func pays(pooled: float, multiplier: float) -> int:
	return int(pooled * maxf(multiplier - 1.0, 0.0))


## The share of the fuse left at `now`.
static func fuse_left(now: float, from: float, until: float, tolerance: float) -> float:
	return clampf((maxf(from, until) + tolerance - now) / maxf(tolerance, 0.01), 0.0, 1.0)


## The seconds a trap's kills give: `add` each (a new power begins with the least for its first one), held between the two ends.
static func trap_seconds(left: float, count: int, least: float, add: float, most: float) -> float:
	return clampf(left + add * count if left > 0.0 else least + add * (count - 1), least, most)


## A line's "{s1}" filled, and its plural "|4one:few:many;" (or "|4one:many;") by the number.
static func filled(line: String, value: String, count: int) -> String:
	return TextMarks._chosen(line.replace("{s1}", value), "|4",
			func(_before: String, forms: PackedStringArray) -> int: return TextMarks.form_of(count, forms.size(), TextMarks.locale))


## Another hero, or another game: nothing is carried over.
## Killed with one blow (braki2 massacre 3: deaths at most 30 ticks apart, six or more): only told to the
## scripts, as their counter 2 (the hero's shout of it: PlayerCallouts Kill_Counter).
const BLOW_TIME := 0.5
const BLOW_LEAST := 6
const KILLED_WITH_ONE_BLOW := 2
var blow := 0
var blow_last := -1.0


func reset() -> void:
	blow = 0
	kills = 0
	pool = 0.0
	grace_until = 0.0
	tier = -1
	things = 0
	trapped = 0
	report = {}
	things_ended = {}
	_close()


func least() -> int:
	return int(main.call("global_value", "massacre_min_solo", 10.0))


func tolerance() -> float:
	var cls: Dictionary = main.loot.call("hero_class", main.player_choice) if main.loot != null else {}
	var cols: PackedFloat32Array = cls.get("columns", PackedFloat32Array())
	var ranged := cols.size() > HERO_IS_RANGED and cols[HERO_IS_RANGED] != 0.0
	return main.call("global_value", "massacre_timer_ranged", 2.0) if ranged else main.call("global_value", "massacre_timer_melee", 2.5)


func running() -> bool:
	return kills > 0 and kills >= least()


## A monster the hero is rewarded for died: `worth` its own experience (before every bonus).
func killed(g: Object, piece: Node3D, worth: float) -> void:
	_watch()  # a streak whose time ran out ends first
	if bool(piece.get_meta("grants_no_xp", false)) or bool(piece.get_meta("drops_no_loot", false)) or worth <= 0.0:
		return
	var now: float = main.call("_now")
	blow = blow + 1 if now - blow_last <= BLOW_TIME else 1
	blow_last = now
	kills += 1
	last = now
	pool += worth * float(POOL_RANKS.get(String(main.call("_rank", piece)), 1.0))
	if kills == least():
		grace_until = now + float(main.call("global_value", "massacre_starting_timer", 5.0))
	var t := tier_of(kills)
	if t > tier or kills == least():
		tier = t
		if t >= 0 and int(main.call("monster_level")) >= int(main.call("global_value", "min_monster_level_shrine_globe", 1.0)):
			if main.live_reader.open():  # (not in the frame of the blow, full as it is)
				get_tree().create_timer(GLOBE_AFTER).timeout.connect(main._drop_power_globe.bind(g))
			else:
				main.call("_drop_power_globe", g)
		if stamp == "massacre" and not leaving:
			_open("massacre")  # the new tier's picture, words and sound


## The hero's blow reached a monster, or a damage over time began on it: the streak goes on.
func touched() -> void:
	if kills > 0:
		_watch()
		if kills > 0:
			last = main.call("_now")


## The hero smashed a thing (told before it is marked broken: the power's script asks what it was).
func smashed(piece: Node3D) -> void:
	_watch()
	main.call("achieve_sno", AchievementsLib.SMASH, 1, String(piece.get_meta("actor", "")))
	things += 1
	things_last = main.call("_now")
	var scripts: Object = main.power_scripts
	if scripts == null or main.hero_dead:
		return
	if things_least < 0:
		things_least = int(SkillsLib.value_or(main.call("_native_game"), THINGS_POWER, FORMULA + 0x30, LEAST_THINGS))
	scripts.call("thing_smashed", piece, THINGS_POWER)
	if things == things_least and float(scripts.call("time_left", THINGS_POWER)) <= 0.0:
		scripts.call("cast", THINGS_POWER, null, main.walker.position)


## A trap killed a monster (whoever set it off).
func trap_killed() -> void:
	var now: float = main.call("_now")
	trapped = trapped + 1 if now - trapped_last <= TRAP_TIME else 1
	trapped_last = now


func _process(delta: float) -> void:
	if main == null or main.walker == null or not is_instance_valid(main.walker):
		if stamp != "":
			_close()
		return
	_watch()
	_stamps(delta)


## What ran out of time ends.
func _watch() -> void:
	var now: float = main.call("_now")
	if kills > 0 and now > maxf(last, grace_until) + tolerance():
		var count := kills
		var pooled := pool
		kills = 0
		pool = 0.0
		grace_until = 0.0
		tier = -1
		main.call("achieve", AchievementsLib.COUNTER_RESET, AchievementsLib.COUNTER_KILLS)
		if count >= least():
			_tell(0)
		if count >= least() and main.loot != null:
			var t := clampi(tier_of(count), 0, TIERS.size() - 1)
			var bonus: float = main.call("global_value", "massacre_xp_bonus_%d" % t, 1.0)
			var xp := 0 if main.hero_dead and bool(main.call("hero_hardcore")) else pays(pooled, bonus)
			report = {"tier": t, "kills": count, "bonus": bonus}
			if xp > 0:
				main.call("_gain_xp", main.call("_native_game"), xp)
	if things > 0 and now > things_last + THINGS_TIME:
		var many := things
		things = 0
		main.call("achieve", AchievementsLib.COUNTER_RESET, AchievementsLib.COUNTER_THINGS)
		if things_least > 0 and many >= things_least:
			_tell(1)
		if things_least > 0 and many >= things_least and main.power_scripts != null:
			var left := float(main.power_scripts.call("time_left", THINGS_POWER))
			things_ended = {"things": many, "seconds": left + THINGS_TIME if left > 0.0 else 0.0}
	if blow > 0 and now > blow_last + BLOW_TIME:
		if blow >= BLOW_LEAST:
			_tell(KILLED_WITH_ONE_BLOW)
		blow = 0
	if trapped > 0 and now > trapped_last + TRAP_TIME:
		var many := trapped
		trapped = 0
		_tell(3)
		_trap_power(many)


## A counter's end is told (_opis_small_leftovers 1 and 10): 0 the kill streak, 1 the smashed things, 2 the killed
## with one blow, 3 a trap's kills; the scripts hear which, the powers' scripts a callout event one higher.
func _tell(counter: int) -> void:
	if main.scripting != null:
		main.scripting.tell(main.scripting.EV_KILL_COUNTER, [main.scripting.PLAYER, float(counter)])
	if main.power_scripts != null:
		main.power_scripts.call("hero_event", "OnCalloutEventEffect", [float(counter + 1)])


func _trap_power(many: int) -> void:
	var g: Object = main.call("_native_game")
	var scripts: Object = main.power_scripts
	if scripts == null or main.hero_dead or g == null or not bool(g.call("has", TRAP_POWER)):
		return
	var f := func(n: int, other: float) -> float: return SkillsLib.value_or(g, TRAP_POWER, FORMULA + 0x10 * n, other)
	var seconds := trap_seconds(float(scripts.call("time_left", TRAP_POWER)), many, f.call(1, 30.0), f.call(2, 10.0), f.call(3, 120.0))
	scripts.call("cast", TRAP_POWER, null, main.walker.position)
	scripts.call("set_time_left", TRAP_POWER, seconds)
	if stamp in ["report", "trap"] and not leaving or not _ready_to_show():
		return
	_open("trap", many, seconds)


# --- on the screen ---

func _ready_to_show() -> bool:
	if tried:
		return dialog != null
	if UiDialogLib.game == null or main.hud == null:
		return false
	tried = true
	dialog = UiDialogLib.build("ConsoleGameHUDMisc", SCREEN)
	if dialog == null:
		return false
	dialog.set_meta("no_tr", true)
	main.hud.add_child(dialog)
	dialog.root_box.visible = true
	var all: Array = [dialog]
	var i := 0
	while i < all.size():  # it only shows: the world under it takes the mouse
		if all[i] is Control:
			(all[i] as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
		all.append_array(all[i].get_children())
		i += 1
	for k: String in dialog.nodes.keys():
		if k.ends_with("titlejp") or k.contains("_float"):
			(dialog.nodes[k] as Control).visible = false
	for w: String in WRAPPERS.values():
		dialog.show_node(w, false)
	dialog.show_node("massacrekillcountwrapper", false)
	dialog.show_node("massacretimerspark", false)
	var burning: Control = dialog.node("massacretimerbg")
	if burning != null:  # the fuse, cut from the right as it burns
		fuse_box = Rect2(burning.position, burning.size)
		fuse = Control.new()
		fuse.clip_contents = true
		fuse.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var parent := burning.get_parent()
		parent.add_child(fuse)
		fuse.position = fuse_box.position
		fuse.size = fuse_box.size
		parent.remove_child(burning)
		fuse.add_child(burning)
		burning.position = Vector2.ZERO
		burning.visible = true
		fuse.visible = false
		spark = TextureRect.new()
		var glow := GradientTexture2D.new()
		glow.fill = GradientTexture2D.FILL_RADIAL
		glow.fill_from = Vector2(0.5, 0.5)
		glow.fill_to = Vector2(0.5, 0.0)
		glow.width = 32
		glow.height = 32
		var colours := Gradient.new()
		colours.offsets = PackedFloat32Array([0.0, 0.25, 0.6, 1.0])
		colours.colors = PackedColorArray([Color(1, 1, 0.85), Color(1, 0.8, 0.3, 0.9), Color(1, 0.35, 0.05, 0.35), Color(1, 0.2, 0, 0)])
		glow.gradient = colours
		spark.texture = glow
		spark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		spark.size = Vector2(22, 22)
		spark.pivot_offset = spark.size / 2.0
		spark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var add := CanvasItemMaterial.new()
		add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		spark.material = add
		parent.add_child(spark)
		spark.visible = false
	return true


func _sound(name: String) -> void:
	if main.audio != null:
		main.audio.call("play_sound", "Sound\\%s.snd" % name)


static func words(key: String, value := "", count := 0) -> String:
	return filled(UiDialogLib.text_of_key(key), value, count)


static func clock(seconds: float) -> String:
	var s := maxi(roundi(seconds), 0)
	return "%d:%02d" % [s / 60, s % 60]


func _open(what: String, many := 0, seconds := 0.0) -> void:
	var again := stamp == what and not leaving
	if not again:
		_close()
	stamp = what
	leaving = false
	age = 0.0
	var w := String(WRAPPERS[what])
	dialog.show_node(w, true)
	match what:
		"massacre":
			dialog.play("anim_MassacreProgressionTierUp")
			var t := clampi(tier_of(kills), 0, TIERS.size() - 1)
			var picture: Control = dialog.node(w + ".positionoffset.graphicframebehind")
			if picture is TextureRect:
				(picture as TextureRect).texture = UiDialogLib.frame("Console_TextFX_BigStamp_Massacre%d" % (t + 1))
			dialog.set_text(w + ".title", words("X1_ConsoleCallouts:MassacreActive_Level%d" % (t + 1)))
			_coloured(w + ".title", t)
			dialog.show_node("massacrekillcountwrapper", true)
			_sound("x1_console_ui_massacreLevel_%02d" % (t + 1))
			_sound("x1_console_ui_massacreLevel_swtnr_%02d" % (t + 1))
		"report":
			dialog.set_text(w + ".title", words("X1_ConsoleCallouts:MassacreReport_Level%d" % (int(report["tier"]) + 1)))
			_coloured(w + ".title", int(report["tier"]))
			dialog.set_text(w + ".killcount", words("X1_ConsoleCallouts:MassacreReport_KillCount", str(report["kills"]), int(report["kills"])))
			dialog.set_text(w + ".experiencereward", words("Callouts:ExperienceBonus", String.num(float(report["bonus"]), 2).trim_suffix(".0")))
			report = {}
		"things_report":
			dialog.set_text(w + ".destructioncount", words("Callouts:ConsoleDestructionTicker", str(things_ended["things"]), int(things_ended["things"])))
			dialog.set_text(w + ".bonusreward", words("X1_ConsoleCallouts:DestructionReport_Reward", clock(things_ended["seconds"])))
			things_ended = {}
		"trap":
			dialog.set_text(w + ".killcount", words("X1_ConsoleCallouts:EnvironmentKill_KillCount", str(many), many))
			dialog.set_text(w + ".bonusreward", words("X1_ConsoleCallouts:EnvironmentKill_Reward", clock(seconds)))
	if HOLD.has(what):
		_sound("x1_soundGroup_console_massacreLevel_whooshOn")
	if what in ["massacre", "things"]:
		ticker = ""
	if not again:
		dialog.play(String(COMES[what]) + "Intro")


func _coloured(node: String, t: int) -> void:
	var l: Control = dialog.node(node)
	if l != null:
		l.add_theme_color_override("font_color", COLOURS[clampi(t / 2, 0, COLOURS.size() - 1)])


func _close() -> void:
	if dialog != null:
		dialog.playing.clear()
	if stamp != "" and dialog != null:
		dialog.show_node(String(WRAPPERS[stamp]), false)
		dialog.show_node("massacrekillcountwrapper", false)
	for f: Array in floats:
		(f[0] as Control).visible = false
	floats.clear()
	stamp = ""
	leaving = false


func _leave() -> void:
	leaving = true
	age = 0.0
	dialog.stop("anim_MassacreProgressionTierUp")
	dialog.stop(String(COMES[stamp]) + "Intro")
	dialog.play(String(COMES[stamp]) + "Outro")


func _stamps(delta: float) -> void:
	var live := running()
	if stamp == "" and not live and report.is_empty() and things < maxi(things_least, 1):
		things_ended = {}  # (it was not on show: no report)
		if fuse != null and fuse.visible:
			fuse.visible = false
			spark.visible = false
		return
	if not _ready_to_show():
		if not report.is_empty() and tried:  # a game folder without the stamps: a line
			main.call("_status", "%s %d" % [words("Callouts:Massacre"), int(report["kills"])])
			report = {}
		return
	age += delta
	var things_live := things_least > 0 and things >= things_least
	match stamp:
		"massacre":
			if not leaving and not live:
				_sound("x1_console_ui_monsterMassacre_finale_large")
				_leave()
			elif leaving and age >= OUTRO:
				_close()
				if not report.is_empty():
					_open("report")
		"things":
			if live:
				_close()
				_open("massacre")
			elif not leaving and not things_live:
				_sound("x1_console_ui_objectMassacre_01")
				_leave()
			elif leaving and age >= OUTRO:
				_close()
				if not things_ended.is_empty():
					_open("things_report")
		"report", "things_report", "trap":
			if stamp == "things_report" and live:
				_close()
				_open("massacre")
			elif not leaving and age >= float(INTRO[stamp]) + float(HOLD[stamp]):
				_sound("x1_soundGroup_console_massacreLevel_whooshOff")
				_leave()
			elif not leaving and stamp == "trap" and age >= float(INTRO[stamp]) and age - delta < float(INTRO[stamp]):
				_sound("x1_console_ui_trapMassacre")
			elif leaving and age >= OUTRO:
				_close()
	if stamp == "":
		if not report.is_empty() and not live:  # it ended behind another stamp
			_open("report")
		elif live:
			_open("massacre")
		elif things_live:
			_open("things")
	if stamp != "things" and stamp != "things_report":
		things_ended = {}
	_tick(delta)
	_burn(live)


## The running number: it shakes at every change, and the one before floats up and fades.
func _tick(delta: float) -> void:
	var name := ""
	var line := ""
	if stamp == "massacre":
		name = "massacrekillcountwrapper.killcount"
		if kills > 0:
			line = words("Callouts:ConsoleMassacreTicker", str(kills), kills)
	elif stamp == "things":
		name = "destructionprogressionwrapper.destructioncount"
		if things > 0:
			line = words("Callouts:ConsoleDestructionTicker", str(things), things)
	for f: Array in floats:
		f[1] = float(f[1]) + delta / FRAME
		var l: Label = f[0]
		var gone: float = float(FLOAT_ALPHA[0]) - float(FLOAT_ALPHA[1]) * float(f[1])
		l.visible = gone > 0.0
		l.modulate.a = maxf(gone, 0.0) / 255.0
		l.position.y = float(f[2]) - l.size.y / 2.0 - FLOAT_SPEED * (1.0 - pow(FLOAT_SLOWS, float(f[1]))) / (1.0 - FLOAT_SLOWS)
	floats = floats.filter(func(f: Array) -> bool: return (f[0] as Label).visible)
	var number: Control = dialog.node(name) if name != "" else null
	if number == null:
		return
	if not number.has_meta("home"):
		number.set_meta("home", number.position.y)
	var home: float = number.get_meta("home")
	if line != "" and line != ticker:
		if ticker != "":
			var old: Control = dialog.node("%s_float%d" % [name, float_next])
			float_next = (float_next + 1) % FLOATS
			if old is Label:
				(old as Label).text = ticker
				floats = floats.filter(func(f: Array) -> bool: return f[0] != old)
				floats.append([old, 0.0, home])
				old.visible = true
		ticker = line
		ticker_age = 0.0
		dialog.set_text(name, line)
	ticker_age += delta / FRAME
	number.position.y = home + (randf_range(-SHAKE, SHAKE) if ticker_age < SHAKE_FRAMES else 0.0)


func _burn(live: bool) -> void:
	if fuse == null:
		return
	fuse.visible = live
	spark.visible = false
	if not live:
		return
	var now: float = main.call("_now")
	var left := fuse_left(now, last, grace_until, tolerance())
	fuse.size.x = fuse_box.size.x * left
	if now > grace_until:
		spark.visible = true
		spark.position = fuse_box.position + Vector2(fuse_box.size.x * left, fuse_box.size.y / 2.0) - spark.size / 2.0
		spark.scale = Vector2.ONE * randf_range(0.75, 1.25)
