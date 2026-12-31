## The hero at a thing it uses: the animation its actor names (Operate Animation 0x10304), and its use time
## (0x103A4, seconds) with a bar when it asks for one (0x103A3). Without a time the animation is played once at
## the hero's attack speed and the thing works at its contact; with one it loops until the time is over. Walking
## off, another action, a hit the hero reels from, a loss of control or death stops it, and the time starts anew. A thing without the
## animation and the time works at once.
## And the chests and lore books that open as the hero comes near (0x103CB, a console game's): no walk up to them,
## no animation, one try each time the hero comes in. Ours: the thing's own reach is the one it is walked up to.
extends Node

const TAG_ANIMATION := 0x10304
const TAG_SECONDS := 0x103A4
const TAG_BAR := 0x103A3
const TAG_NEAR := 0x103CB
const NEAR_MORE := 1.25   # game units past the thing's own
const NEAR_PAD := 5.0     # and with a gamepad
const LEDGE := 8.0        # game units up or down it still counts as here (ours)
const NEAR_EVERY := 0.1   # seconds between looks (ours)

var main: Node = null
var at_work := {}         # {"piece", "until", "key", "life", "long", "looped"}
var near := {}            # the things the hero stands by, tried already
var opens_near := {}      # actor -> whether its things open so
var next_look := 0.0
var bar: ProgressBar = null


## The hero has come to `piece`: true when it works at it first (then `main._use_now` is called at the end).
func begins(piece: Node3D) -> bool:
	if not at_work.is_empty() and at_work["piece"] == piece:
		return true
	stop()
	var g: Object = main.call("_native_game")
	var actor := String(piece.get_meta("actor", ""))
	if g == null or actor.is_empty() or not g.call("has", actor) or piece.get_meta("opened", false) or piece.get_meta("looted", false):
		return false
	var tags: Dictionary = (g.call("actor_info", actor) as Dictionary).get("tags", {})
	var long := float(tags.get(TAG_SECONDS, 0.0))
	var key: StringName = main.call("_hero_tagged", g, [int(tags.get(TAG_ANIMATION, 0))])
	var player: AnimationPlayer = main.get("walker_player")
	if player == null or key == &"" and long <= 0.0:
		return false
	var looped := long > 0.0
	if key != &"":
		main.call("_play_blended", player, key, main.ACT_BLEND)
		if looped:
			main.call("_pace_player", player, 1.0)
			main.set("hero_free", [key, 0.0])  # (no bar to walking off, a blow or a roll)
		else:  # one swing's time, as a blow's
			var pace := maxf(maxf(float(main.call("attacks_per_second")), 0.2) * player.current_animation_length, 0.1)
			main.call("_pace_player", player, pace)
			long = float(main.call("_first_contact", player)) / pace
	at_work = {"piece": piece, "until": float(main.call("_now")) + long, "key": key, "long": long, "looped": looped,
			"opened": piece.get_meta("opened", false)}
	if looped and int(tags.get(TAG_BAR, 0)) != 0:
		_show_bar()
	return true


func stop() -> void:
	if bar != null:
		bar.hide()
	if at_work.is_empty():
		return
	var key: StringName = at_work["key"]
	var player: AnimationPlayer = main.get("walker_player")
	if bool(at_work["looped"]) and key != &"" and player != null and is_instance_valid(player) and player.current_animation == key:
		main._play_blended(player, &"idle", main.BLEND_TIME, false)
	at_work = {}


func _process(_delta: float) -> void:
	if main == null or main.get("walker") == null or not is_instance_valid(main.get("walker")):
		at_work = {}
		stop()
		return
	var now: float = main.call("_now")
	if not at_work.is_empty():
		_work(now)
	if now >= next_look:
		next_look = now + NEAR_EVERY
		_look_near()


func _work(now: float) -> void:
	var piece: Variant = at_work["piece"]
	var key: StringName = at_work["key"]
	var player: AnimationPlayer = main.get("walker_player")
	if not is_instance_valid(piece) or bool(main.get("hero_dead")) or not (main.get("walk_path") as PackedVector3Array).is_empty() \
			or bool(main.get("pad_steering")) or main.get("attack_target") != null \
			or _held():
		stop()
		return
	var playing := String(player.current_animation)
	if playing.begins_with("hero/") and playing != String(key):
		stop()  # another action
		return
	if bar != null and bar.visible:
		bar.value = 1.0 - (float(at_work["until"]) - now) / float(at_work["long"])
	if now < float(at_work["until"]):
		if bool(at_work["looped"]) and key != &"" and playing != String(key):
			main.call("_play_blended", player, key, main.ACT_BLEND)
		return
	var as_it_was: bool = at_work["opened"] == piece.get_meta("opened", false)
	stop()
	if as_it_was and not bool(main.call("_not_for_hero", piece)) \
			and bool(main.call("_usable_from", (main.get("walker") as Node3D).position, piece)):  # (not shut off or opened meanwhile)
		main.call("_use_now", piece)


## The hero is not its own master: stunned, out of sight (a portal), in a scripted scene.
func _held() -> bool:
	return bool(main.call("_hero_stunned")) or bool(main.call("hero_hidden")) or bool((main.get("script_view") as Node).call("scripted"))


func _show_bar() -> void:
	if bar == null:
		bar = ProgressBar.new()
		bar.max_value = 1.0
		bar.step = 0.0
		bar.show_percentage = false
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var fill := StyleBoxFlat.new()
		fill.bg_color = Color(0.85, 0.65, 0.2)
		bar.add_theme_stylebox_override("fill", fill)
		var back := StyleBoxFlat.new()
		back.bg_color = Color(0.0, 0.0, 0.0, 0.7)
		bar.add_theme_stylebox_override("background", back)
		(main.get("hud") as Control).add_child(bar)
		bar.set_anchors_preset(Control.PRESET_CENTER)
		bar.offset_left = -130.0
		bar.offset_right = 130.0
		bar.offset_top = 150.0
		bar.offset_bottom = 164.0
	bar.value = 0.0
	bar.show()


func _look_near() -> void:
	if _held() or bool(main.get("hero_dead")) or bool((main.get("menus") as Node).call("is_loading")):
		return
	var hero: Node3D = main.get("walker")
	var more := NEAR_MORE + (NEAR_PAD if bool(main.get("pad_used")) else 0.0)
	var now_near := {}
	for piece: Variant in main.call("_actors_near", hero.global_position, 20.0):
		if not is_instance_valid(piece) or absf(piece.position.x - hero.position.x) > 20.0 or absf(piece.position.y - hero.position.y) > 20.0:
			continue
		if not _opens_near(piece) or main.call("_flat_distance", piece.position, hero.position) > float(main.call("_act_reach", piece)) + more:
			continue
		now_near[piece] = true
	var before := near
	near = now_near
	var ways := 0
	for piece: Node3D in now_near.keys():
		if before.has(piece) or not piece.is_visible_in_tree() or piece.get_meta("opened", false) or piece.get_meta("looted", false) \
				or bool(main.call("_not_for_hero", piece)) or main.call("_breakable", piece):
			continue
		ways += 1
		if ways > 1 or not _way_to(piece, float(main.call("_act_reach", piece)) + more):
			near.erase(piece)  # behind a wall or on a ledge (ours): looked at again
			continue
		main.call("_use_now", piece)


## Whether the hero could walk to it at once, not only see it over a wall.
func _way_to(piece: Node3D, reach: float) -> bool:
	var map: Object = main.get("walk_map")
	var hero: Node3D = main.get("walker")
	if map == null or absf(piece.position.z - hero.position.z) > LEDGE:
		return false
	var way: PackedVector3Array = map.call("find_path_to", hero.position, piece.position, main._usable_from.bind(piece))
	var long := 0.0
	for i in range(1, way.size()):
		long += main.call("_flat_distance", way[i - 1], way[i])
	return not way.is_empty() and long <= reach


func _opens_near(piece: Node3D) -> bool:
	var actor := String(piece.get_meta("actor", ""))
	if not opens_near.has(actor):
		var g: Object = main.call("_native_game")
		if g == null:
			return false
		var info: Dictionary = g.call("actor_info", actor) if not actor.is_empty() and g.call("has", actor) else {}
		opens_near[actor] = int((info.get("tags", {}) as Dictionary).get(TAG_NEAR, 0)) != 0 \
				and int(info.get("gizmo_type", -1)) in [main.GIZMO_CHEST, main.GIZMO_LORE]
	return opens_near[actor]


func clear() -> void:
	stop()
	near.clear()
