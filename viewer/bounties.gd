## Adventure Mode's bounties as the player meets them (main.gd picks them, quests.gd runs them): the
## quest that rewards an act's bounties, the tracker's list, the waypoint window's marks and the
## "Bounty Complete" window (BountyReward.ui).
##
## Each act has a turn-in quest (its start waits for the event "A<n>BountyTurnin" five times): every
## bounty done sends the event once, so the quest starts with the act's last one; its step is a talk
## with Tyrael in the act's town, which its conversation lists offer while it is active, and its reward
## is the act's Horadric Cache for the difficulty, opened from the bag (main.gd USE_TREASURE_BAG).
## Ours: an act with fewer bounties than the quest counts sends the rest with its last one; how long
## the window stays.
extends Node

const UiDialogLib := preload("res://viewer/ui_dialog.gd")
const TURNIN := "BountyTurnin"      # the end of the turn-in quests' event names, after "A1" .. "A5"
const EVENT := 13                   # the objective that waits for an event
const SHOWN_FOR := 8.0              # seconds the window stays when not closed
const KIND_BOSS := 1

var main: Node = null
var quests: Object = null
var turnins := {}                   # act (0..4) -> {"quest", "event", "count"}
var window: Control = null
var said: Label = null
var left := 0.0


## The turn-in quests among `list` (quest paths), by the event their start waits for.
static func find_turnins(of: Object, list: Array) -> Dictionary:
	var out := {}
	for q: Variant in list:
		for s: Dictionary in (of.call("info", String(q)) as Dictionary).get("unassigned", []):
			for o: Dictionary in s["objectives"]:
				var event := String(o["text_1"])
				if int(o["kind"]) == EVENT and event.begins_with("A") and event.ends_with(TURNIN):
					var act := event.trim_prefix("A").trim_suffix(TURNIN)
					if act.is_valid_int() and int(act) > 0:
						out[int(act) - 1] = {"quest": String(q), "event": event, "count": maxi(int(o["param_2"]), 1)}
	return out


## The world is ready: the turn-in quests that wait beside the bounties (none in the campaign).
func setup(g: Object, story: Object) -> Array:
	quests = story
	if turnins.is_empty():
		turnins = find_turnins(quests, g.call("list", "Quest" + char(92) + "*Bounty*"))
	return turnins.values().map(func(t: Dictionary) -> String: return t["quest"])


func _done(list: Array) -> int:
	return list.filter(func(q: String) -> bool: return quests.call("is_complete", q)).size()


func _events(act: int, list: Array) -> int:
	var n := _done(list)
	return n if n < list.size() else maxi(n, int(turnins[act]["count"]))


## What the turn-in quests have counted this game, told them again in a new world.
func recount(picked: Dictionary) -> void:
	for act: int in turnins:
		if picked.has(act):
			quests.call("count_waiting", String(turnins[act]["quest"]), _events(act, picked[act]))


## A bounty is done: its act's turn-in quest counts it.
func count(act: int, list: Array) -> void:
	if not turnins.has(act) or list.is_empty():
		return
	var n := _events(act, list) - (_done(list) - 1)
	for i in n:
		quests.call("happened", "event", String(turnins[act]["event"]))


## The turn-in quest of an act: 0 waits, 1 under way (the reward waits in town), 2 done.
func turnin_state(act: int) -> int:
	if not turnins.has(act):
		return 0
	var q := String(turnins[act]["quest"])
	if bool(quests.call("is_complete", q)):
		return 2
	return 1 if int((quests.get("state") as Dictionary).get(q, -1)) >= 0 else 0


## The tracker's list while no bounty is under way: the act's, those done ticked, and the rewards that
## wait in a town.
func overview(act: int, picked: Dictionary, text: Callable, title: String) -> Array:
	var rows: Array = []
	for a: int in turnins:
		if turnin_state(a) == 1:
			var step := int((quests.get("state") as Dictionary)[turnins[a]["quest"]])
			rows.append([text.call(String(turnins[a]["quest"]), "Step%dSplash" % step), false])
	var list: Array = picked.get(act, [])
	for q: String in list:
		rows.append([text.call(q, "Name"), quests.call("is_complete", q)])
	return ["%s (%d/%d)" % [title, _done(list), list.size()], rows] if not rows.is_empty() else []


## The waypoint window's marks (waypoints.gd bounties).
func marks(picked: Dictionary, text: Callable) -> Dictionary:
	var out := {}
	for act: int in picked:
		for q: String in picked[act]:
			var info: Dictionary = quests.call("info", q)
			var area := String(info.get("level_area", "")).to_lower()
			if not area.is_empty():
				out[area] = {"name": text.call(q, "Name"), "done": quests.call("is_complete", q),
						"boss": int(info.get("bounty_kind", -1)) == KIND_BOSS}
	return out


## "Bounty Complete": the bounty's name and what it gave.
func show_done(name: String, reward: String, layer: Node) -> void:
	if window == null:
		if UiDialogLib.game == null:
			return
		window = UiDialogLib.build("BountyReward", "", ["platinumwrapper"])
		if window == null:
			return
		window.set_meta("no_tr", true)
		layer.add_child(window)
		window.show_node("rewards", false)
		window.on("button_exit", func() -> void: window.visible = false)
		said = window.call("_label", {58: "Serif", 59: 10, 51: -1, 61: 1, 62: 2})
		said.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		said.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var r: Rect2 = window.call("canvas_rect", "rewardstext")
		window.call("place", said, Rect2(r.position + Vector2(0, 20), Vector2(r.size.x, 40)))
	window.set_text("rewardstext", name)
	said.text = reward
	window.visible = true
	window.call("play", "OnLoad")
	left = SHOWN_FOR


func _process(delta: float) -> void:
	if left > 0.0:
		left -= delta
		if left <= 0.0 and window != null:
			window.visible = false
