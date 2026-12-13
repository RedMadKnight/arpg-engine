## The developer tools' console (the Console tab): a line of commands typed against the game being
## played. Spawns actors and monsters, drops items, kills and removes what stands in the world, sets
## the current quest and its step, game flags, the hero's level, gold, life, and travels. "help" lists
## the commands; Up and Down go through the lines typed before; Tab completes a command's name.
## Ours: the engine's dev tool, not the game's.
extends RefCounted

const QuestsLib := preload("res://viewer/quests.gd")

var main: Node = null
var output: RichTextLabel = null
var line: LineEdit = null
var history: Array[String] = []
var _back := 0                   # how far back in the history Up has gone

const NEAR := 30.0               # "nearest" looks this far (game units) before taking any
const SPREAD := 6.0              # spawned ones stand this far apart, in front of the hero
const MOST_LISTED := 40

## The commands: name -> [arguments, what it does].
const COMMANDS := {
	"help": ["[command]", "the commands, or one command's use"],
	"find": ["<pattern> [kind]", "game files by name (kind: acr, qst, wrl, gam, ...; * and ? work)"],
	"spawn": ["<actor> [count]", "an actor or monster (Actor\\X.acr, or a part of its name) in front of the hero"],
	"item": ["<item> [count]", "an item at the hero's feet (its name or a part of it; rolled for the hero's level)"],
	"gold": ["<amount>", "gold to the purse"],
	"xp": ["<amount>", "experience to the hero"],
	"shards": ["<amount>", "Blood Shards to the hero (up to its most)"],
	"level": ["<level>", "the hero up to that level"],
	"heal": ["", "full life and resource"],
	"god": ["[on|off]", "the hero takes no damage"],
	"actors": ["[pattern]", "the actors near the hero, nearest first, with their distances"],
	"kill": ["[nearest|all|<pattern>|radius <r>]", "kills foes (rewards and quests count as for a blow)"],
	"remove": ["[nearest|all|drops|<pattern>|radius <r>]", "takes actors out of the world (hidden, still), or the drops lying about"],
	"quest": ["[<quest> [step]]", "the current quest and its step, or sets them (the earlier quests done)"],
	"steps": ["[quest]", "a quest's steps in order, the current one marked"],
	"next": ["", "the current quest's step done: on to the next one"],
	"flag": ["<name> [on|off]", "a game flag the scripts read"],
	"world": ["<world>", "travels to a world (Worlds\\X.wrl or a part of its name)"],
	"reload": ["", "builds the current world again (spawn conditions read anew)"],
	"where": ["", "the world, the hero's place and its level area"],
	"crafter": ["<0-4|all>", "unlocks an artisan (0 blacksmith, 1 jeweler, 2 mystic)"],
	"paragon": ["[level]", "the account's paragon level (normal or hardcore, as the hero), or sets it"],
	"cube": ["[open]", "gives the account Kanai's Cube (open: its window, anywhere)"],
	"clear": ["", "empties this output"],
}


## The tab's controls: the output above, the line below.
func build_tab(box: VBoxContainer) -> void:
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	output = RichTextLabel.new()
	output.size_flags_vertical = Control.SIZE_EXPAND_FILL
	output.custom_minimum_size.y = 360
	output.scroll_following = true
	output.selection_enabled = true
	output.bbcode_enabled = false
	box.add_child(output)
	line = LineEdit.new()
	line.placeholder_text = "help"
	line.keep_editing_on_text_submit = true
	line.text_submitted.connect(func(t: String) -> void:
		line.clear()
		submit(t))
	line.gui_input.connect(_line_key)
	box.add_child(line)
	_print("Console: type help.")


func _line_key(e: InputEvent) -> void:
	var k := e as InputEventKey
	if k == null or not k.pressed:
		return
	if k.keycode == KEY_UP or k.keycode == KEY_DOWN:
		if history.is_empty():
			return
		_back = clampi(_back + (1 if k.keycode == KEY_UP else -1), 0, history.size())
		line.text = history[history.size() - _back] if _back > 0 else ""
		line.caret_column = line.text.length()
		line.accept_event()
	elif k.keycode == KEY_TAB:
		var done := complete(line.text)
		if done != line.text:
			line.text = done
			line.caret_column = done.length()
		line.accept_event()


## A typed line: kept in the history, run, its answer printed.
func submit(text: String) -> String:
	text = text.strip_edges()
	if text.is_empty():
		return ""
	if history.is_empty() or history.back() != text:
		history.append(text)
	_back = 0
	_print("> " + text)
	var answer := run(text)
	if not answer.is_empty():
		_print(answer)
	return answer


func _print(text: String) -> void:
	if output != null:
		output.add_text(text + "\n")


## The command's name completed when one command begins so.
static func complete(text: String) -> String:
	if text.contains(" "):
		return text
	var found := COMMANDS.keys().filter(func(c: String) -> bool: return c.begins_with(text.to_lower()))
	return String(found[0]) + " " if found.size() == 1 else text


## A line split into words; "quoted words" stay one.
static func words(text: String) -> Array:
	var out: Array = []
	var cur := ""
	var quoted := false
	var any := false
	for c in text:
		if c == "\"":
			quoted = not quoted
			any = true
		elif c == " " and not quoted:
			if any:
				out.append(cur)
			cur = ""
			any = false
		else:
			cur += c
			any = true
	if any:
		out.append(cur)
	return out


## Does a name answer `pattern`: * and ? as wildcards, else a part of it; case left aside.
static func matches(name: String, pattern: String) -> bool:
	var n := name.to_lower()
	var p := pattern.to_lower()
	if p.contains("*") or p.contains("?"):
		return n.matchn(p)
	return n.contains(p)


## Runs one command line; its answer (or why it could not).
func run(text: String) -> String:
	var w := words(text)
	if w.is_empty():
		return ""
	var cmd := String(w[0]).to_lower()
	var args: Array = w.slice(1)
	if not COMMANDS.has(cmd):
		return "unknown command %s (help lists them)" % cmd
	if cmd == "help":
		return _help(args)
	if cmd == "clear":
		if output != null:
			output.clear()
		return ""
	var g: Object = main.call("_native_game")
	if g == null:
		return "no game folder open"
	if cmd == "find":
		return _find(g, args)
	if main.get("walker") == null or (main.get("current_hero") as Dictionary).is_empty():
		return "play a hero first"
	return call("_" + cmd, g, args)


func _help(args: Array) -> String:
	if not args.is_empty() and COMMANDS.has(String(args[0])):
		var c: Array = COMMANDS[String(args[0])]
		return "%s %s: %s" % [args[0], c[0], c[1]]
	var lines: Array = []
	for k: String in COMMANDS:
		lines.append("%-8s %s" % [k, COMMANDS[k][0]])
	return "\n".join(lines)


## Game files whose names answer the pattern, of a kind (an extension) when given.
func _names(g: Object, pattern: String, kind: String) -> Array:
	var p := pattern if pattern.contains("*") or pattern.contains("?") else "*" + pattern + "*"
	if not kind.is_empty() and not p.ends_with("." + kind):
		p += "." + kind
	return Array(g.call("list", p))


func _find(g: Object, args: Array) -> String:
	if args.is_empty():
		return "find <pattern> [kind]"
	var found := _names(g, String(args[0]), String(args[1]) if args.size() > 1 else "")
	if found.is_empty():
		return "nothing answers %s" % args[0]
	return "\n".join(found.slice(0, MOST_LISTED)) + ("\n... %d in all" % found.size() if found.size() > MOST_LISTED else "")


## The one file a name stands for: itself when the game has it, else the one whose base name is it,
## else the only one answering it (else the first, said so).
func _resolve(g: Object, name: String, kind: String) -> Array:
	if bool(g.call("has", name)):
		return [name, ""]
	var found := _names(g, name, kind)
	if found.is_empty():
		return ["", "no %s answers %s" % [kind, name]]
	for f: String in found:
		if f.get_file().get_basename().to_lower() == name.to_lower():
			return [f, ""]
	return [String(found[0]), "" if found.size() == 1 else "(%d answer; took the first: find lists them)" % found.size()]


func _spawn(g: Object, args: Array) -> String:
	if args.is_empty():
		return "spawn <actor> [count]"
	var r := _resolve(g, String(args[0]), "acr")
	if String(r[0]).is_empty():
		return r[1]
	var count := clampi(int(args[1]) if args.size() > 1 else 1, 1, 50)
	var walker: Node3D = main.get("walker")
	var ahead := Vector3(cos(walker.rotation.z), sin(walker.rotation.z), 0)
	var made := 0
	for i in count:
		var side := Vector3(-ahead.y, ahead.x, 0) * SPREAD * (i - (count - 1) / 2.0)
		if main.call("spawn_monster", String(r[0]), walker.position + ahead * SPREAD * 2.0 + side) != null:
			made += 1
	if made == 0:
		return "%s: no model to spawn (no appearance)" % r[0]
	return "spawned %d %s %s" % [made, String(r[0]).get_file().get_basename(), r[1]]


func _item(g: Object, args: Array) -> String:
	if args.is_empty():
		return "item <item> [count]"
	var loot: Object = main.get("loot")
	var rows: Array = (loot.get("items") as Array)
	var want := String(args[0])
	var found := rows.filter(func(r: Dictionary) -> bool: return String(r["name"]).to_lower() == want.to_lower())
	if found.is_empty():
		found = rows.filter(func(r: Dictionary) -> bool:
			return matches(String(r["name"]), want) or matches(String(main.call("_item_name", r)), want))
	if found.is_empty():
		return "no item answers %s" % want
	var row: Dictionary = found[0]
	var count := clampi(int(args[1]) if args.size() > 1 else 1, 1, 20)
	var walker: Node3D = main.get("walker")
	for i in count:
		var it: Dictionary = loot.call("enchant", row, int(main.get("hero_level"))) if loot.call("wearable", row) else row
		main.call("_drop", g, {"item": it}, walker.position + Vector3(randf_range(-3, 3), randf_range(-3, 3), 0))
	return "dropped %d %s (%s)%s" % [count, main.call("_item_name", row), row["name"],
			"" if found.size() == 1 else "; %d answer, took the first" % found.size()]


func _gold(_g: Object, args: Array) -> String:
	main.set("gold", int(main.get("gold")) + (int(args[0]) if not args.is_empty() else 1000))
	main.call("_show_progress")
	return "gold %d" % int(main.get("gold"))


func _shards(_g: Object, args: Array) -> String:
	main.call("add_shards", int(args[0]) if not args.is_empty() else 100)
	return "Blood Shards %d / %d" % [int(main.get("blood_shards")), int(main.call("shard_cap"))]


func _xp(g: Object, args: Array) -> String:
	main.call("_gain_xp", g, int(args[0]) if not args.is_empty() else 1000)
	main.call("_show_progress")
	return "level %d, %d experience" % [int(main.get("hero_level")), int(main.get("hero_xp"))]


func _level(g: Object, args: Array) -> String:
	if args.is_empty():
		return "level <level>"
	var want := int(args[0])
	var loot: Object = main.get("loot")
	var need := 0
	var at := int(main.get("hero_level"))
	while at < want and int(loot.call("level_xp", at)) > 0:
		need += int(loot.call("level_xp", at)) - (int(main.get("hero_xp")) if at == int(main.get("hero_level")) else 0)
		at += 1
	if need > 0:
		main.call("_gain_xp", g, need)
	main.call("_show_progress")
	return "level %d" % int(main.get("hero_level"))


func _heal(_g: Object, _args: Array) -> String:
	main.set("life", float(main.get("life_max")))
	var spec: Array = main.get("resource_spec")
	main.set("resource", float(spec[1]))
	return "life %d" % int(main.get("life"))


func _god(_g: Object, args: Array) -> String:
	var on: bool = not bool(main.get("dev_god")) if args.is_empty() else String(args[0]).to_lower() in ["on", "1", "true"]
	main.set("dev_god", on)
	return "god " + ("on" if on else "off")


## The actors near the hero answering a pattern (all when none), nearest first.
func _near(pattern: String, foes_only: bool) -> Array:
	var walker: Node3D = main.get("walker")
	var out: Array = []
	for p: Node3D in main.get("world_actors"):
		if not is_instance_valid(p) or p == walker or not p.visible or p.get_meta("dead", false):
			continue
		if foes_only and not main.call("_foe", p):
			continue
		if not pattern.is_empty() and not matches(String(p.get_meta("actor", p.name)).get_file().get_basename(), pattern):
			continue
		out.append(p)
	out.sort_custom(func(a: Node3D, b: Node3D) -> bool:
		return a.position.distance_to(walker.position) < b.position.distance_to(walker.position))
	return out


func _actors(_g: Object, args: Array) -> String:
	var walker: Node3D = main.get("walker")
	var list := _near(String(args[0]) if not args.is_empty() else "", false)
	if list.is_empty():
		return "no actors"
	var lines: Array = []
	for p: Node3D in list.slice(0, MOST_LISTED):
		lines.append("%6.1f  %s%s" % [p.position.distance_to(walker.position),
				String(p.get_meta("actor", p.name)).get_file().get_basename(), "  (foe)" if main.call("_foe", p) else ""])
	return "\n".join(lines) + ("\n... %d in all" % list.size() if list.size() > MOST_LISTED else "")


## Which actors a kill or a remove means: nearest (the default), all, radius r, or a name pattern.
func _chosen(args: Array, foes_only: bool) -> Array:
	var walker: Node3D = main.get("walker")
	var how := String(args[0]).to_lower() if not args.is_empty() else "nearest"
	if how == "nearest":
		var near := _near("", foes_only).filter(func(p: Node3D) -> bool: return p.position.distance_to(walker.position) <= NEAR)
		if near.is_empty():
			near = _near("", foes_only)
		return near.slice(0, 1)
	if how == "all":
		return _near("", foes_only)
	if how == "radius":
		var r := float(args[1]) if args.size() > 1 else NEAR
		return _near("", foes_only).filter(func(p: Node3D) -> bool: return p.position.distance_to(walker.position) <= r)
	return _near(String(args[0]), foes_only)


func _kill(_g: Object, args: Array) -> String:
	var list := _chosen(args, true)
	for p: Node3D in list:
		main.call("hurt_foe", p, 1e15, true)
	return "killed %d" % list.size()


func _remove(_g: Object, args: Array) -> String:
	if not args.is_empty() and String(args[0]).to_lower() == "drops":
		var drops: Array = (main.get("drops") as Array).duplicate()
		for d: Node3D in drops:
			if is_instance_valid(d):
				d.queue_free()
		(main.get("drops") as Array).clear()
		return "removed %d drops" % drops.size()
	var list := _chosen(args, false)
	var wanderers: Array = main.get("wanderers")
	for p: Node3D in list:
		p.visible = false
		p.set_meta("ai_off", true)
		p.set_meta("dead", true)
		for w: Dictionary in wanderers.duplicate():
			if w["piece"] == p:
				wanderers.erase(w)
		(main.get("world_actors") as Array).erase(p)  # hidden, not freed: the scripts may still hold it
	return "removed %d" % list.size()


## The quest a name stands for: of the story first (a part of its name), else any quest file.
func _quest_of(g: Object, name: String) -> String:
	var quests: Object = main.get("quests")
	for q: String in quests.get("story"):
		if q.get_file().get_basename().to_lower() == name.to_lower():
			return q
	for q: String in quests.get("story"):
		if matches(q.get_file().get_basename(), name):
			return q
	return String(_resolve(g, name, "qst")[0])


## A step of a quest by its place in the order (0, 1, ...), its uid, or a part of its name.
func _step_of(quests: Object, quest: String, which: String) -> int:
	var order: Array = quests.call("step_order", quest)
	if which.is_valid_int():
		var n := int(which)
		if order.has(n):
			return n
		return int(order[n]) if n >= 0 and n < order.size() else -999
	for st: Dictionary in (quests.call("info", quest) as Dictionary).get("steps", []):
		if matches(String(st["name"]), which):
			return int(st["uid"])
	return -999


func _quest(g: Object, args: Array) -> String:
	var quests: Object = main.get("quests")
	if args.is_empty():
		var q := String(quests.call("current_quest"))
		return "(none)" if q.is_empty() else "%s: %s" % [q, quests.call("step_name", q)]
	var quest := _quest_of(g, String(args[0]))
	if quest.is_empty():
		return "no quest answers %s" % args[0]
	var order: Array = quests.call("step_order", quest)
	var step: int = _step_of(quests, quest, String(args[1])) if args.size() > 1 else (int(order[0]) if not order.is_empty() else -1)
	if step == -999:
		return "%s has no step %s (steps lists them)" % [quest.get_file().get_basename(), args[1]]
	var state: Dictionary = quests.get("state")
	var story: Array = quests.get("story")
	var at := story.find(quest)
	if at >= 0:  # the story's quests before it done, those after it not begun
		for i in story.size():
			if i < at:
				state[story[i]] = QuestsLib.DONE
			elif i > at:
				state.erase(story[i])
	quests.call("set_step", quest, step)
	main.call("_save_hero")
	return "%s: %s (reload builds the world for it)" % [quest.get_file().get_basename(), quests.call("step_name", quest)]


func _steps(g: Object, args: Array) -> String:
	var quests: Object = main.get("quests")
	var quest := _quest_of(g, String(args[0])) if not args.is_empty() else String(quests.call("current_quest"))
	if quest.is_empty():
		return "no quest"
	var names := {}
	for st: Dictionary in (quests.call("info", quest) as Dictionary).get("steps", []):
		names[int(st["uid"])] = String(st["name"])
	var cur := int((quests.get("state") as Dictionary).get(quest, -1))
	var lines: Array = [quest]
	var order: Array = quests.call("step_order", quest)
	for i in order.size():
		lines.append("%s%2d  %4d  %s" % ["*" if int(order[i]) == cur else " ", i, int(order[i]), names.get(int(order[i]), "")])
	return "\n".join(lines)


func _next(_g: Object, _args: Array) -> String:
	var quests: Object = main.get("quests")
	var quest := String(quests.call("current_quest"))
	if quest.is_empty():
		return "no quest"
	var order: Array = quests.call("step_order", quest)
	var at := order.find(int((quests.get("state") as Dictionary).get(quest, -1)))
	quests.call("_enter", quest, int(order[at + 1]) if at >= 0 and at + 1 < order.size() else -1)
	main.call("_save_hero")
	var now := String(quests.call("current_quest"))
	return "%s: %s" % [now.get_file().get_basename(), quests.call("step_name", now)] if not now.is_empty() else "all done"


func _flag(_g: Object, args: Array) -> String:
	var flags: Dictionary = main.get("quests").get("flags")
	if args.is_empty():
		var keys := flags.keys()
		keys.sort()
		return "(none)" if keys.is_empty() else ", ".join(keys)
	var on := args.size() < 2 or String(args[1]).to_lower() in ["on", "1", "true"]
	if on:
		flags[String(args[0])] = true
	else:
		flags.erase(String(args[0]))
	main.call("_save_hero")
	return "%s %s" % [args[0], "on" if on else "off"]


func _world(g: Object, args: Array) -> String:
	if args.is_empty():
		return "world <world>"
	var r := _resolve(g, String(args[0]), "wrl")
	if String(r[0]).is_empty():
		return r[1]
	main.call("_travel_world", String(r[0]), Callable())
	return "to %s %s" % [r[0], r[1]]


func _reload(_g: Object, _args: Array) -> String:
	var world := String((main.get("current_hero") as Dictionary).get("world", ""))
	main.call("_travel_world", world, Callable())
	return "building %s again" % world


func _where(_g: Object, _args: Array) -> String:
	var walker: Node3D = main.get("walker")
	return "%s at (%.1f, %.1f, %.1f), level %d" % [(main.get("current_hero") as Dictionary).get("world", ""),
			walker.position.x, walker.position.y, walker.position.z, int(main.get("hero_level"))]


func _paragon(_g: Object, args: Array) -> String:
	var p: Object = main.get("paragon")
	var hc: bool = main.call("hero_hardcore")
	if not args.is_empty():
		var acc: Dictionary = p.call("account", hc)
		acc["level"] = maxi(0, int(args[0]))
		acc["xp"] = 0
		main.call("paragon_changed")
	return "paragon %d (%s), xp to next %d" % [int(p.call("level", hc)), "hardcore" if hc else "normal", int(p.call("xp_to_next", hc))]


func _cube(_g: Object, args: Array) -> String:
	var cube: Object = main.get("cube_panel")
	var given: bool = cube.call("give", main.call("hero_hardcore"))
	if not args.is_empty() and String(args[0]) == "open":
		cube.call("open_cube")
	return "Kanai's Cube " + ("given" if given else "already owned")


func _crafter(_g: Object, args: Array) -> String:
	var which: Array = [0, 1, 2, 3, 4] if args.is_empty() or String(args[0]) == "all" else [int(args[0])]
	for k: int in which:
		main.call("unlock_crafter", k)
	return "unlocked %s" % str(which)
