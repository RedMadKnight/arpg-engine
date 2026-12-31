## The rest of the Hydra calls the game's scripts and conductors make (the quest audit's list of the
## missing ones), set on the shared Hydra table by scripting.gd. What a call answers is read from the
## scripts themselves: the values they compare its result with (PlayerGetClass "Barb", "DHunter",
## "Monk", "WitchDoc", "Wiz", "Crusader", "Necromancer"; the genders "M" and "F"; a hit point share
## from 0 to 1, Envy's phases at 0.9 .. 0.35; ActorGetTeam "TEAM_MONSTER_0", "TEAM_PLAYER_0"; the AI
## state "AISTATE_TYPE_IDLE"; a hireling's class "HC_TEMPLAR" ...). Ours: one player and no
## hirelings; the adventure mode's, rifts', set dungeons' and achievements' calls do nothing and
## answer "no" (the campaign is what is played); the weather calls go to weather.gd.
extends RefCounted

const Lua := preload("res://viewer/lua_vm.gd")
const WORLD_WAIT := 15.0  # seconds a script waits for a world at most (ours)
const Gates := preload("res://viewer/gates.gd")
const Brains := preload("res://viewer/brains.gd")
const ACTION_CLOSE := 5  # a power's Brain Action Type: close with the target
const CRAFTER_TYPES := {"CRAFTER_TYPE_BLACKSMITH": 0, "CRAFTER_TYPE_JEWEL": 1, "CRAFTER_TYPE_MYSTIC": 2,
		"CRAFTER_TYPE_HORADRIM": 3, "CRAFTER_TYPE_JEWEL_UPGRADE": 4}
const MinimapLib := preload("res://viewer/minimap.gd")
const RopesLib := preload("res://viewer/ropes.gd")
const HydraMonstersLib := preload("res://viewer/hydra_monsters.gd")
const ROPE_POSITIONS := {"ROPE_POSITION_DEFAULT": 0, "ROPE_POSITION_PELVIS": 1, "ROPE_POSITION_CHEST": 2,
		"ROPE_POSITION_LEFT_HAND": 3, "ROPE_POSITION_RIGHT_HAND": 4, "ROPE_POSITION_HEAD": 5}
const TAG_SECONDARY_GROUP := 0x8020f
const PLAYER := 1.0  # the hero's id, as scripting.gd gives it to the scripts
## The hero's class as the scripts name it, by a word in the hero actor's name (Barbarian_Male,
## X1_Crusader_Female, p6_Necro_Male). The necromancer: the Spirit Well compares with "Necromancer",
## Diablo's shadow clones (an achievement only) with "Necro"; the well's is taken.
const CLASS_WORDS := {"barbarian": "Barb", "demonhunter": "DHunter", "monk": "Monk", "witchdoctor": "WitchDoc",
		"wizard": "Wiz", "crusader": "Crusader", "necro": "Necromancer"}
const HIRELING_NUMBERS := ["Templar", "Scoundrel", "Enchantress"]  # PlayerUnlockHireling's class by number (ours)
const FEMALE_WORDS := ["female", "woman", "girl", "wife", "mother", "lady", "_f_", "maiden", "daughter", "sister"]


static func install(s: Object, h: Lua.LuaTable) -> void:
	var main: Node = s.get("main")
	var g: Object = s.get("g")
	var quests: RefCounted = s.get("quests")
	var nothing := func(_a: Array) -> Array: return []
	var no := func(_a: Array) -> Array: return [false]
	var zero := func(_a: Array) -> Array: return [0.0]
	var same := func(a: Array) -> Array: return [Lua._arg(a, 0)]
	var said := {}
	var noted := func(name: String) -> Callable:  # said in the notes the first time only
		return func(a: Array) -> Array:
			if not said.has(name):
				said[name] = true
				s.call("_note", "%s %s (done as nothing)" % [name, " ".join(a.map(func(x: Variant) -> String: return String(s.call("_shown", x))))])
			return []
	var piece_of := func(id: Variant) -> Node3D: return s.call("_piece", id)
	var actors: Dictionary = s.get("actors")

	# --- the player ---
	h.set_value("PlayerGetClass", func(_a: Array) -> Array:
		var stem := String(main.current_hero.get("actor", "")).get_file().get_basename().to_lower()
		for k: String in CLASS_WORDS:
			if stem.contains(k):
				return [CLASS_WORDS[k]]
		return ["Barb"])
	h.set_value("PlayerGetGender", func(_a: Array) -> Array:
		return ["F" if String(main.current_hero.get("actor", "")).to_lower().contains("female") else "M"])
	h.set_value("IsPlayer", func(a: Array) -> Array:
		var id: Variant = Lua._arg(a, 0)
		return [id is float and id == PLAYER])
	h.set_value("PlayerGetInactionTime", zero)
	h.set_value("PlayerGetCurrentHirelingClass", func(_a: Array) -> Array:
		var cls: Variant = main.HIRELING_CLASSES.find_key(main.follower_kind)
		return [cls if cls != null else "HC_NONE"])
	h.set_value("GetCurrentAct", func(_a: Array) -> Array: return ["ACT_%d" % (int(main.call("_hero_act")) + 1)])
	h.set_value("GetSpecialEventFlag", func(a: Array) -> Array:  # (player, SPECIAL_EVENT_FLAG_...)
		var flag: Variant = Lua._arg(a, 1)
		var n := int(flag) if flag is float else SPECIAL_EVENT_FLAGS.find(Lua.to_text(flag))
		return [bool(main.call("special_event", n))])
	h.set_value("ItemHasLabel", func(a: Array) -> Array:  # (whose, SLOT_..., ITL_...): of what is worn there
		var shield: bool = main.follower_kind == "Templar"  # (a bow is held in the left hand)
		var places := {"SLOT_HIRELING_LEFT_HAND": "off_hand" if shield else "weapon", "SLOT_HIRELING_RIGHT_HAND": "weapon"}
		var item: Dictionary = (main.follower_gear.get(main.follower_kind, {}) as Dictionary).get(places.get(Lua.to_text(Lua._arg(a, 1)), ""), {})
		var label := int(preload("res://viewer/power_scripts.gd").CONSTANTS.get(Lua.to_text(Lua._arg(a, 2)), -1))
		return [not item.is_empty() and main.power_scripts != null and bool(main.power_scripts.call("_item_label", item, label))])
	# a follower a script has given (main.follower_given) by its class "HC_TEMPLAR" ..., or made one by a script
	h.set_value("PlayerHasUnlockedHireling", func(a: Array) -> Array:
		var cls := Lua.to_text(Lua._arg(a, 1))
		return [main.HIRELING_CLASSES.has(cls) and bool(main.call("follower_given", main.HIRELING_CLASSES[cls]))])
	h.set_value("ActorMakeHireling", func(a: Array) -> Array:  # (player, actor, class)
		var cls := Lua.to_text(Lua._arg(a, 2))
		if main.HIRELING_CLASSES.has(cls):
			main.call("make_follower", main.HIRELING_CLASSES[cls])
		return [])
	for n in ["PlayerPaidForLootRun", "PlayerIsInChallengeRift", "ActorIsHireling",
			"ActorIsAtLeastPlayerLevelCap", "IsBurrowed", "WorldContainsLabel", "GameIsBlizzcon",
			"GameIsWeeklyChallenge", "GameIsLastGenConsole", "GameRiftIsOrphaned", "GameRiftIsDynamicPylonSpawningDisabled"]:
		h.set_value(n, no)
	h.set_value("PlayerHasPlayedAdventureModeTutorial", func(_a: Array) -> Array: return [true])
	h.set_value("PlayerHasUnlockedConversation", func(a: Array) -> Array:
		return [_heard(quests, a) or _unlocked_conversation(main, a)])
	h.set_value("PlayerHasHeardConversation", func(a: Array) -> Array: return [_heard(quests, a)])
	h.set_value("PlayerConversationSetHeard", func(a: Array) -> Array:
		for x in a:
			if x is String:
				quests.get("heard")["Conversation\\" + x + ".cnv"] = true
		return [])
	h.set_value("PlayerHasLearnedLore", func(a: Array) -> Array:
		for x in a:
			if x is String and quests.get("flags").has("lore:" + x):
				return [true]
		return [false])
	h.set_value("AllPlayersLearnLore", func(a: Array) -> Array:
		s.get("main").call("learn_lore", Lua.to_text(Lua._arg(a, 0)), true)  # (its experience too)
		quests.get("flags")["lore:" + Lua.to_text(Lua._arg(a, 0))] = true
		return [])
	h.set_value("PlayerGetFollowers", func(_a: Array) -> Array:
		return [s.call("_table", _followers(s, actors))])
	h.set_value("PlayerWarpToWorld", func(a: Array) -> Variant:  # (player, world, a starting location, ...):
		# the hero goes there; the script waits until that world stands (the game's worlds all stand: a scene
		# looks for its actors there at once, the Diablo of his third phase)
		var world := ""
		var place := ""
		for x in a:
			if x is String:
				if world.is_empty():
					world = x
				else:
					place = x
					break
		s.call("_note", "PlayerWarpToWorld " + world)
		if not world.is_empty():
			var starts: Dictionary = (main.call("game_globals") as Dictionary).get("start_names", {})
			main.call_deferred("_take_way", {"worlds": ["Worlds\\" + world + ".wrl"], "entrance": int(starts.get(place.to_lower(), -1)),
					"position": Vector3.ZERO})
			s.set("warp_to", "Worlds\\" + world + ".wrl")
			return Lua.Suspend.new("world", WORLD_WAIT)
		return [])
	h.set_value("PlayerCountItemsInStash", zero)
	h.set_value("GameGetDifficulty", zero)  # Normal
	h.set_value("TimeGetMonth", func(_a: Array) -> Array: return [float(Time.get_date_dict_from_system()["month"])])
	h.set_value("TimeGetDay", func(_a: Array) -> Array: return [float(Time.get_date_dict_from_system()["day"])])

	# --- actors: what they are ---
	h.set_value("ActorGetGender", func(a: Array) -> Array:
		var id: Variant = Lua._arg(a, 0)
		if id is float and id == PLAYER:
			return h.get_value("PlayerGetGender").call([])
		var name := (String(actors[id].get("actor", "")) + String(actors[id]["name"])).to_lower() if id is float and actors.has(id) else ""
		return ["F" if FEMALE_WORDS.any(func(w: String) -> bool: return name.contains(w)) else "M"])
	h.set_value("ActorGetTeam", func(a: Array) -> Array:
		var id: Variant = Lua._arg(a, 0)
		if id is float and id == PLAYER:
			return ["TEAM_PLAYER_0"]
		if id is float and actors.has(id):
			var act: Dictionary = actors[id]
			if act.has("team"):
				return [act["team"]]
			var piece: Node3D = piece_of.call(id)
			var named := String(main.call("team_name", piece)) if piece != null else ""
			if not named.is_empty():  # its team (main.gd _team_of)
				return [named]
			return ["TEAM_MONSTER_0" if act.get("spawned", false) else "TEAM_TOWN"]
		return [null])
	h.set_value("ActorSetTeam", func(a: Array) -> Array:  # a monster's team: it fights; the player's: it does not
		var id: Variant = Lua._arg(a, 0)
		var team := Lua.to_text(Lua._arg(a, 1))
		if id is float and actors.has(id):
			actors[id]["team"] = team
			var piece: Node3D = piece_of.call(id)
			if piece != null:
				var hostile := team.contains("MONSTER") or team.contains("HOSTILE")
				var foe := bool(main.call("_foe", piece))
				var id_of := int(main.call("team_id", team))
				# its team override (main.gd _team_of) when the name is known: a foe's, any set to the
				# players' team, and a monster that stood by on no one's side (Maghda, neutral by her marker
				# till her fight begins); a townsman set to a monster team keeps fighting the foes instead (ours)
				if id_of >= 0 and (foe or id_of == main.TEAM_PLAYERS or bool(main.call("_monster_kind", piece))):
					piece.set_meta("team_override", id_of)
				if hostile and bool(main.call("_foe", piece)):
					main.call("set_foe_hunting", piece)  # a foe on the monsters' team: after the hero (the Skeleton King risen)
				elif not foe or not bool(main.call("_foe", piece)):
					piece.set_meta("fights", hostile)  # a townsman or ally set fighting: it takes on the foes
		return [])
	h.set_value("ActorGetAIState", func(_a: Array) -> Array: return ["AISTATE_TYPE_IDLE"])
	h.set_value("ActorIsAIEnabled", func(a: Array) -> Array:
		var piece: Node3D = piece_of.call(Lua._arg(a, 0))
		return [piece != null and not bool(piece.get_meta("ai_off", false))])
	h.set_value("ActorIsEnabled", func(a: Array) -> Array:
		var id: Variant = Lua._arg(a, 0)
		return [id is float and (id == PLAYER or (actors.has(id) and not actors[id].get("hidden", false) and not actors[id]["deleted"]))])
	h.set_value("ActorGetAttribute", func(a: Array) -> Array:  # numbers 0; a hireling's class: none
		var what := Lua.to_text(Lua._arg(a, 1))
		if what.to_lower().ends_with("gate_position"):  # how far a gate is open, 0 to 1 (gates.gd)
			return [Gates.position_of(piece_of.call(Lua._arg(a, 0)))]
		if what.to_lower().ends_with("hireling_class"):  # a follower's class as the scripts name it
			var who: Node3D = piece_of.call(Lua._arg(a, 0))
			return [main.HIRELING_CLASSES.find_key(String(who.get_meta("hireling", ""))) if who != null else null]
		return [null if what.to_lower().contains("hireling") else 0.0])
	var note_attribute: Callable = noted.call("ActorSetAttribute")
	h.set_value("ActorSetAttribute", func(a: Array) -> Array:  # (actor, value, attribute[, its parameter])
		var piece: Node3D = piece_of.call(Lua._arg(a, 0))
		var value: Variant = Lua._arg(a, 1)
		if piece == null or not (value is float) or not set_attribute(main, piece, attribute_name(Lua.to_text(Lua._arg(a, 2))), value):
			return note_attribute.call(a)
		return [])
	for by: int in [1, -1]:
		var gate_call := "GateIncrementTriggeringCount" if by > 0 else "GateDecrementTriggeringCount"
		h.set_value(gate_call, func(a: Array) -> Array:  # (gate)
			var id: Variant = Lua._arg(a, 0)
			var piece: Node3D = piece_of.call(id)
			var done: bool = id is float and s.get("gates").call("change_count", id, piece, by)
			s.call("_note", "%s %s%s" % [gate_call, s.call("_shown", id), "" if done else " (no gate)"])
			return [])
	h.set_value("ActorGetLevel", func(a: Array) -> Array: return [float(main.hero_level)])
	h.set_value("ActorGetPrimaryGroup", func(a: Array) -> Array:  # its group's hash (ActorsInGroup takes it)
		var id: Variant = Lua._arg(a, 0)
		if id is float and actors.has(id):
			return [s.call("group_told", int(s.call("group_of", actors[id])))]
		return [null])
	h.set_value("ActorGetSecondaryGroup", func(a: Array) -> Array:
		var id: Variant = Lua._arg(a, 0)
		if id is float and actors.has(id):
			return [s.call("group_told", int(s.call("group_of", actors[id], TAG_SECONDARY_GROUP)))]
		return [null])
	h.set_value("ActorSetSecondaryGroup", func(a: Array) -> Array:
		var id: Variant = Lua._arg(a, 0)
		if id is float and actors.has(id):
			var told: Variant = Lua._arg(a, 1)
			s.call("set_group", id, TAG_SECONDARY_GROUP, int(told) if told is float \
					else int(s.call("hash33_ci", Lua.to_text(told))) if told != null else 0)
		return [])
	h.set_value("ActorGroupGetCount", func(a: Array) -> Array:  # the live ones
		var grp: Variant = Lua._arg(a, 0)
		var gh := int(grp) if grp is float else int(s.call("hash33_ci", Lua.to_text(grp)))
		return [float((s.call("_in_group", gh) as Array).size())])
	h.set_value("ActorGetScene", func(a: Array) -> Array:
		if not (Lua._arg(a, 0) is float) or Lua._arg(a, 0) == PLAYER:
			return [String(main.hero_scene).get_file().get_basename() if not String(main.hero_scene).is_empty() else null]
		var at: Vector3 = s.call("_position", float(Lua._arg(a, 0)) if Lua._arg(a, 0) is float else PLAYER)
		var e: Array = main.call("_scene_box_at", at)
		return [String(e[2]).get_file().get_basename() if not e.is_empty() else null])
	h.set_value("ActorGetLevelArea", func(a: Array) -> Array:
		if not (Lua._arg(a, 0) is float) or Lua._arg(a, 0) == PLAYER:
			return [String(main.hero_area).get_file().get_basename() if not String(main.hero_area).is_empty() else null]
		var at: Vector3 = s.call("_position", float(Lua._arg(a, 0)) if Lua._arg(a, 0) is float else PLAYER)
		var area := String(main.call("area_at", at))
		return [area.get_file().get_basename() if not area.is_empty() else null])
	h.set_value("ActorIsInTown", func(_a: Array) -> Array:
		return [bool(main.call("_in_town", main.call("_town_of_act", main.call("_hero_act"))))])
	h.set_value("ActorsInSameWorld", func(_a: Array) -> Array: return [true])  # one world is shown
	h.set_value("ActorsNearActor", func(a: Array) -> Array:  # (actor, radius): the live actors near it
		var at: Vector3 = s.call("_position", float(Lua._arg(a, 0)) if Lua._arg(a, 0) is float else PLAYER)
		var reach := float(Lua._arg(a, 1)) if Lua._arg(a, 1) is float else 50.0
		var out := []
		for id: float in actors:
			if actors[id]["alive"] and not actors[id]["deleted"] and s.call("_active", id) \
					and not s.call("_spent", id) \
					and (s.call("_position", id) as Vector3).distance_to(at) <= reach:
				out.append(id)
		if (s.call("_position", PLAYER) as Vector3).distance_to(at) <= reach:
			out.append(PLAYER)
		return [s.call("_table", out)])
	h.set_value("ActorFindNearestActor", func(a: Array) -> Array:  # (actor, name): the nearest of that name
		var at: Vector3 = s.call("_position", float(Lua._arg(a, 0)) if Lua._arg(a, 0) is float else PLAYER)
		var name := Lua.to_text(Lua._arg(a, 1)).to_lower()
		var best: Variant = null
		var near := INF
		for id: float in actors:
			var act: Dictionary = actors[id]
			if act["deleted"] or not act["alive"] or String(act["name"]).to_lower() != name:
				continue
			var d := (s.call("_position", id) as Vector3).distance_to(at)
			if d < near:
				near = d
				best = id
		return [best])

	# --- life ---
	h.set_value("ActorGetHitPointsPercent", func(a: Array) -> Array:  # its share of life, 0 .. 1
		var piece: Node3D = piece_of.call(Lua._arg(a, 0))
		if piece == null:
			return [1.0]
		if piece == main.walker:
			return [float(main.life) / maxf(float(main.life_max), 1.0)]
		if not _is_foe(main, piece):
			return [1.0]
		var top := float(main.call("_life_top", piece))
		return [clampf(float(piece.get_meta("life", top)) / maxf(top, 1.0), 0.0, 1.0)])
	h.set_value("ActorGetHitPointsMax", func(a: Array) -> Array:
		var piece: Node3D = piece_of.call(Lua._arg(a, 0))
		if piece != null and piece != main.walker and _is_foe(main, piece):
			return [float(main.call("_life_top", piece))]
		return [float(main.life_max)])
	for setter in ["ActorSetHitPointsPercent", "ActorSetHitPoints", "ActorHeal"]:
		var sn: String = setter
		h.set_value(sn, func(a: Array) -> Array:
			var piece: Node3D = piece_of.call(Lua._arg(a, 0))
			if piece == null or piece == main.walker or not _is_foe(main, piece):
				return []
			var top := float(main.call("_life_top", piece))
			var v: Variant = Lua._arg(a, 1)
			var life := top
			if sn == "ActorSetHitPointsPercent" and v is float:
				life = top * clampf(v, 0.0, 1.0)
			elif sn == "ActorSetHitPoints" and v is float:
				life = minf(v, top)
			var before := float(piece.get_meta("life", top))
			life = maxf(life, float(main.call("life_floor", piece)) * top)
			piece.set_meta("life", life)
			if top > 0.0:
				s.call("health_changed", piece, before / top, life / top)
			return [])
	h.set_value("ActorDamageByPercent", func(a: Array) -> Array:  # (actor, share)
		var piece: Node3D = piece_of.call(Lua._arg(a, 0))
		var p: Variant = Lua._arg(a, 1)
		if piece != null and piece != main.walker and p is float and _is_foe(main, piece):
			main.hurt_foe(piece, float(main.call("_life_top", piece)) * p)
		return [])
	for n in ["ActorInterruptPrimaryPower", "ActorPowerForceInterruptPrimary"]:  # (actor): its blow broken off
		h.set_value(n, func(a: Array) -> Array:
			var piece: Node3D = piece_of.call(Lua._arg(a, 0))
			if piece != null and piece != main.walker:
				main.call("_interrupt_swing", piece)
			return [])
	h.set_value("ActorSetDamageCap", func(a: Array) -> Array:  # (actor, share): its life falls no lower
		var piece: Node3D = piece_of.call(Lua._arg(a, 0))
		if piece != null and Lua._arg(a, 1) is float:
			piece.set_meta("life_floor", maxf(Lua._arg(a, 1), 0.0))
		return [])
	h.set_value("ActorSetInvulnerable", func(a: Array) -> Array:  # (actor, on): blows do nothing
		var piece: Node3D = piece_of.call(Lua._arg(a, 0))
		if piece != null:
			piece.set_meta("invulnerable", Lua._arg(a, 1) != false and Lua._arg(a, 1) != null)
		return [])
	h.set_value("ActorSetNoDamage", h.get_value("ActorSetInvulnerable"))
	h.set_value("ActorSetTargetable", func(a: Array) -> Array:  # (actor, on)
		var piece: Node3D = piece_of.call(Lua._arg(a, 0))
		if piece != null and piece != main.walker:
			HydraMonstersLib.untarget(piece, Lua._arg(a, 1) == false or Lua._arg(a, 1) == null)
		return [])
	h.set_value("QActorKill", func(a: Array) -> Array: return h.get_value("ActorKill").call(a))
	h.set_value("GameKillAllMonstersInWorld", func(_a: Array) -> Array:
		for id: float in actors:
			if actors[id].get("spawned", false) and actors[id]["alive"]:
				h.get_value("ActorKill").call([id])
		main.call("kill_all_foes")  # and those the world itself is peopled with (a set dungeon whose time is up)
		return [])

	# --- moving, facing, animations (the queued ones go at once: ours have no queue but the walk) ---
	# (the walks and runs to a place: scripting.gd, each at its own pace)
	h.set_value("QActorWalkForward", nothing)
	for face in ["ActorSnapFaceActor", "ActorLookAtActor", "QActorFaceActor"]:
		h.set_value(face, func(a: Array) -> Array:  # (actor, toward)
			var piece: Node3D = piece_of.call(Lua._arg(a, 0))
			var to: Variant = Lua._arg(a, 1)
			if piece != null and to is float:
				main.call("_face_actor_to", piece, s.call("_position", to))
			return [])
	h.set_value("ActorSnapFaceAbsolute", func(a: Array) -> Array:  # (actor, degrees)
		var piece: Node3D = piece_of.call(Lua._arg(a, 0))
		var deg: Variant = Lua._arg(a, 1)
		if piece != null and deg is float:
			main.call("_face_actor_to", piece, piece.position + Vector3(cos(deg_to_rad(deg)), sin(deg_to_rad(deg)), 0.0))
		return [])
	h.set_value("QActorAnimAndNewIdle", func(a: Array) -> Array:  # (actor, anim, idle)
		var piece: Node3D = piece_of.call(Lua._arg(a, 0))
		if piece != null:
			var once := int(s.call("_anim_tag", a[1] if a.size() > 1 else null))
			var idle := int(s.call("_anim_tag", a[2] if a.size() > 2 else null))
			if idle >= 0:
				main.set_idle_animation(piece, idle)
			if once >= 0:
				main.play_scripted_once(piece, once)
		return [])
	h.set_value("QActorAnimLoop", func(a: Array) -> Array: return h.get_value("ActorSetIdleAnim").call(a))
	h.set_value("ActorHasQueuedActions", func(a: Array) -> Array:
		var piece: Node3D = piece_of.call(Lua._arg(a, 0))
		return [piece != null and piece.has_meta("go_to")])
	h.set_value("QActorWait", nothing)  # a wait in its queue: ours run the queue's walk only
	h.set_value("QActorWaitForConversationFinished", nothing)
	h.set_value("ActorSetOperable", func(a: Array) -> Array:
		var piece: Node3D = piece_of.call(Lua._arg(a, 0))
		if piece != null:
			piece.set_meta("inoperable", Lua._arg(a, 1) == false)
		return [])
	h.set_value("ActorGizmoSwitchIsOn", func(a: Array) -> Array:
		var piece: Node3D = piece_of.call(Lua._arg(a, 0))
		return [piece != null and bool(piece.get_meta("opened", false))])

	# --- followers (the hero's escorts: Leah, Tyrael...) ---
	for pet in ["ActorMakeFollowerPet", "ActorMakeFollowerProxyPet", "ActorRemoveFollowerPet"]:
		var pn: String = pet
		h.set_value(pn, func(a: Array) -> Array:
			var piece: Node3D = piece_of.call(Lua._arg(a, 0))
			if piece != null:
				piece.set_meta("follow", pn != "ActorRemoveFollowerPet")
			return [])
	h.set_value("ActorIsPet", func(a: Array) -> Array:  # an escort, or a hero's pet (main.gd spawn_hero_pet)
		var piece: Node3D = piece_of.call(Lua._arg(a, 0))
		return [piece != null and (bool(piece.get_meta("follow", false)) or piece.has_meta("hero_pet"))])
	for owner in ["ActorGetPetOwner", "ActorGetFollowTarget"]:
		h.set_value(owner, func(a: Array) -> Array:
			var piece: Node3D = piece_of.call(Lua._arg(a, 0))
			return [PLAYER if piece != null and (bool(piece.get_meta("follow", false)) or piece.has_meta("hero_pet")) else null])
	h.set_value("ActorGetNearbyFollower", func(_a: Array) -> Array:
		var f := _followers(s, actors)
		return [f[0] if not f.is_empty() else null])

	# --- events, waits, timed events, quests ---
	# (name, actor, actor): which one it is sent to is not told apart, so each that listens for it hears it (ours)
	h.set_value("EventSendToActor", func(a: Array) -> Array:
		var who: Array = [Lua._arg(a, 1), Lua._arg(a, 2)].filter(func(id: Variant) -> bool: return id is float)
		s.call("user_event", Lua.to_text(Lua._arg(a, 0)), who[0] if not who.is_empty() else -1.0, who)
		return [])
	h.set_value("QActorEventSendToActor", func(a: Array) -> Array:  # (the queue's actor, name, actor)
		var who: Array = [Lua._arg(a, 2), Lua._arg(a, 0)].filter(func(id: Variant) -> bool: return id is float)
		s.call("user_event", Lua.to_text(Lua._arg(a, 1)), who[0] if not who.is_empty() else -1.0, who)
		return [])
	h.set_value("WaitForUserEvent", func(a: Array) -> Variant:  # until EventSend sends it
		return Lua.Suspend.new("event|" + Lua.to_text(Lua._arg(a, 0)).to_lower(), 3600.0))
	h.set_value("WaitForActorKilled", func(a: Array) -> Variant:  # until that actor dies
		var id: Variant = Lua._arg(a, 0)
		return Lua.Suspend.new("killed|%s" % id if id is float else "", 3600.0 if id is float else 0.0))
	h.set_value("WaitForAnyPlayerInBounds", func(_a: Array) -> Variant: return Lua.Suspend.new("", 0.5))
	h.set_value("TimedEventReset", func(a: Array) -> Array:
		var ev: Variant = Lua._arg(a, 0)
		var name := String(g.call("sno_name", 55, int(ev))) if ev is float else Lua.to_text(ev)
		(s.get("timed") as Dictionary).erase(name)
		return [])
	h.set_value("BossEncounterFlagEncounterComplete", func(a: Array) -> Array:
		quests.get("flags")["boss:" + Lua.to_text(Lua._arg(a, 0))] = true
		main.call("encounter_flagged")  # over at once, whatever its quest range says
		return [])
	h.set_value("BossEncounterIsComplete", func(a: Array) -> Array:
		return [quests.get("flags").has("boss:" + Lua.to_text(Lua._arg(a, 0)))])
	# the artisans the hero has (main.gd unlock_crafter): the crafter types by number (d3sno's crafter
	# list: 0 blacksmith, 1 jeweler, 2 mystic, 3 Horadrim, 4 jewel upgrade) or by name
	for k: String in CRAFTER_TYPES:
		h.set_value(k, float(CRAFTER_TYPES[k]))
	var crafter_of := func(v: Variant) -> int:
		return int(v) if v is float or v is int else int(CRAFTER_TYPES.get(Lua.to_text(v), -1))
	h.set_value("UnlockCrafter", func(a: Array) -> Array:
		main.call("unlock_crafter", crafter_of.call(Lua._arg(a, 1)))
		return [])
	h.set_value("IsCrafterUnlocked", func(a: Array) -> Array:
		return [bool(main.call("crafter_unlocked", crafter_of.call(Lua._arg(a, 1))))])
	h.set_value("QuestReset", func(a: Array) -> Array:  # (quest)
		var named: Variant = Lua._arg(a, 0)
		var name := String(g.call("sno_name", 31, int(named))) if named is float else Lua.to_text(named)
		quests.call("reset_quest", "Quest\\" + name.get_file().trim_suffix(".qst") + ".qst")
		return [])
	h.set_value("QuestLoad", noted.call("QuestLoad"))
	h.set_value("QuestGetQuestType", zero)
	h.set_value("QuestGetBountyAct", zero)

	# --- conversations, words, sounds, items ---
	h.set_value("ActorSilenceCallouts", func(a: Array) -> Array:  # (actor, seconds)
		var id: Variant = Lua._arg(a, 0)
		if id is float and actors.has(id) and Lua._arg(a, 1) is float:
			actors[id]["silent_until"] = Time.get_ticks_msec() + int(float(Lua._arg(a, 1)) * 1000.0)
		return [])
	h.set_value("ActorPlayCallout", func(a: Array) -> Array:  # (actor, conversation or its list, ...)
		var by: Variant = Lua._arg(a, 0)
		if by is float and actors.has(by) and Time.get_ticks_msec() < int(actors[by].get("silent_until", 0)):
			return []
		var name := Lua.to_text(Lua._arg(a, 1))
		var conv := "Conversation\\" + name + ".cnv"
		if bool(g.call("has", conv)):
			s.call("_say", conv, Lua._arg(a, 0))
		else:
			var convs: Array = s.call("list_conversations", "ConversationList\\" + name + ".cnl")
			if not convs.is_empty():
				s.call("_say", String(convs.pick_random()), Lua._arg(a, 0))
		return [])
	# (list, player, speaker[, chance %, ticks to the next, a random part more]): our reading of the numbers
	# from the scripts that give them (Leah_Banter each 5 s with 100, 3600, 180; ZK_Banter 100, 7200,
	# 14400). A chatter, not said over another talk (ours).
	var banter_next := {}
	h.set_value("ActorPlayRandomBanterFromList", func(a: Array) -> Array:
		var who := "%s|%s" % [Lua.to_text(Lua._arg(a, 0)), Lua._arg(a, 2)]
		var number := func(n: int, other: float) -> float:
			var x: Variant = Lua._arg(a, n)
			return x if x is float else other
		var now := Time.get_ticks_msec()
		if now < int(banter_next.get(who, 0)) or main.talk == null or now < int(main.talk.get("callouts_rest")) or String(main.talk.get("current")) != "" \
				or randf() * 100.0 >= number.call(3, 100.0):
			return []
		banter_next[who] = now + int((number.call(4, 0.0) + randf() * number.call(5, 0.0)) * 1000.0 / 60.0)
		return (h.get_value("ActorPlayRandomConversationFromList") as Callable).call([Lua._arg(a, 2), Lua._arg(a, 0)]))
	for cancel in ["CancelConversationsForPlayer", "CancelConversation"]:
		h.set_value(cancel, func(_a: Array) -> Array:
			if main.talk != null:
				main.talk.call("stop")
			return [])
	for msg in ["DisplayGameMessage", "DisplayGameMessageForAllPlayers", "DisplayChatGameMessage",
			"DisplayChatGameMessageForAllPlayers"]:
		h.set_value(msg, func(a: Array) -> Array:  # ([player,] key, its values): on the status line
			for i in a.size():
				if a[i] is String:
					main.call("game_message", a[i], a.slice(i + 1).map(func(v: Variant) -> Variant: return int(v) if v is float else v))
					break
			return [])
	h.set_value("ActorPlaySound", func(a: Array) -> Array:  # (actor, sound)
		var sound := "Sound\\" + Lua.to_text(Lua._arg(a, 1)) + ".snd"
		if bool(g.call("has", sound)) and main.sfx != null:
			main.sfx.call("play_at", sound, s.call("_position", float(Lua._arg(a, 0)) if Lua._arg(a, 0) is float else PLAYER))
		return [])
	for drop in ["TreasureClassDropAtActor", "TreasureClassDropAtActorForPlayer"]:
		h.set_value(drop, func(a: Array) -> Array:  # (treasure class, actor)
			var tc := ""
			var at_id: Variant = PLAYER
			for x in a:
				if x is String and tc.is_empty():
					tc = x
				elif x is float and (x == PLAYER or actors.has(x)):
					at_id = x
			var path := "TreasureClass\\" + tc + ".trs"
			if bool(g.call("has", path)):
				main.call("_drop_treasure", g, path, s.call("_position", at_id))
			return [])
	for give in ["ItemGiveToPlayer", "ItemGiveRewardToPlayer"]:
		h.set_value(give, func(a: Array) -> Array:  # (item name): into the backpack, as a quest item
			for x in a:
				if x is String:
					main.call("give_quest_item", x)
					quests.get("flags")["item:" + x] = true
					quests.call("happened", "item", x)
					break
			return [])
	for ref in ["ReferenceWorld", "ReferenceRope", "ReferenceConversationList", "ReferenceTreasureClass",
			"ReferenceQuestRange", "ReferenceConductor", "PowerSNOFromName"]:
		h.set_value(ref, same)
	# (player[, pet type]): the hero's pets (main.gd hero_pets_of), of that PETTYPE_ number when one is given
	h.set_value("PowerPlayerGetPets", func(a: Array) -> Array:
		var kind: Variant = Lua._arg(a, 1)
		var ids := []
		for piece: Node3D in main.call("hero_pets_of", int(kind) if kind is float else -2):
			ids.append(s.call("adopt_piece", piece))
		return [s.call("_table", ids)])
	h.set_value("PowerGetDamageType", zero)
	h.set_value("ActorGetAnimContactFrameTime", func(_a: Array) -> Array: return [0.5])
	h.set_value("DungeonFinderGetTieredLevel", zero)
	h.set_value("DungeonFingerGetNumParticipants", func(_a: Array) -> Array: return [1.0])
	h.set_value("GetSetDungeonOwner", func(_a: Array) -> Array: return [PLAYER])
	h.set_value("GameGetLootRunProgressPercent", func(_a: Array) -> Array: return [float(main.call("rift_percent"))])
	h.set_value("DungeonFinderGetTieredLevel", func(_a: Array) -> Array: return [float(main.rift.get("tier", 0))])
	for n in ["GameGetArtificiallyElapsedRiftTimeMS", "GameGetChallengeRiftTargetTime"]:
		h.set_value(n, zero)
	h.set_value("GameGetLootRunJewelUpgradeVendor", func(_a: Array) -> Array: return [null])
	h.set_value("Trace", func(a: Array) -> Array:
		s.call("_note", "trace: " + Lua.to_text(Lua._arg(a, 0)))
		return [])

	# --- the camera (viewer/script_view.gd) and effect groups (viewer/effect_groups.gd) ---
	var view: Node = main.get("script_view")
	var effects: Node = main.get("effect_groups")
	var num := func(a: Array, i: int, default: float) -> float:
		var v: Variant = Lua._arg(a, i)
		return float(v) if v is float else default
	var at_once := func(a: Array, i: int) -> bool: return Lua._arg(a, i) == true
	var target := func(id: Variant) -> Variant:  # an actor's node, else its place
		var piece: Node3D = piece_of.call(id)
		if piece != null:
			return piece
		return s.call("_position", id) if id is float else null
	h.set_value("CameraScriptedSequenceStart", func(a: Array) -> Array:  # (camera actor, ...)
		view.call("sequence", true, target.call(Lua._arg(a, 0)) if Lua._arg(a, 0) is float else null)
		return [])
	h.set_value("CameraScriptedSequenceStop", func(_a: Array) -> Array:
		view.call("sequence", false)
		return [])
	h.set_value("CameraFocusOnActor", func(a: Array) -> Array:  # (actor, at once, seconds)
		var to: Variant = target.call(Lua._arg(a, 0))
		if to != null:
			view.call("focus", to, 0.0 if at_once.call(a, 1) else num.call(a, 2, 1.0))
		return [])
	h.set_value("CameraFocusClear", func(a: Array) -> Array:
		view.call("clear", 0.0 if at_once.call(a, 0) else 1.0)
		return [])
	for reset in ["SetCameraDefaults", "Console_SetCameraDefaults"]:
		h.set_value(reset, func(_a: Array) -> Array:
			view.call("clear", 0.5)
			main.get("camera").call("turn_on")
			main.call("_play_observer", main.call("_native_game"), String(main.get("observer_world")))  # the play camera's
			return [])
	h.set_value("SetCameraObserver", func(a: Array) -> Array:  # (name): the game's camera of that name
		main.get("camera").call("turn_on")  # it turns to it over the Observer's time
		main.call("_use_observer", main.call("_native_game"), Lua.to_text(Lua._arg(a, 0)))
		return [])
	h.set_value("CameraSetZoom", func(a: Array) -> Array:  # (share, at once, seconds)
		view.call("zoom", num.call(a, 0, 0.0), 0.0 if at_once.call(a, 1) else num.call(a, 2, 1.0))
		return [])
	h.set_value("BossZoom", func(a: Array) -> Array:  # (?, share, speed): the boss's arena seen wider
		view.call("zoom", num.call(a, 1, 0.0), 1.0)
		return [])
	h.set_value("CameraSetYaw", func(a: Array) -> Array:  # (degrees, at once, seconds)
		view.call("turn", num.call(a, 0, 0.0), 0.0 if at_once.call(a, 1) else num.call(a, 2, 1.0))
		return [])
	h.set_value("CameraTriggerFadeToBlack", func(_a: Array) -> Array:
		view.call("fade", true, view.get("FADE"))
		return [])
	h.set_value("CameraTriggerInstantFadeToBlack", func(_a: Array) -> Array:
		view.call("fade", true, 0.0)
		return [])
	h.set_value("CameraTriggerFadeFromBlack", func(_a: Array) -> Array:
		view.call("fade", false, view.get("FADE"))
		return [])
	h.set_value("CameraTriggerFade", func(a: Array) -> Array:  # (to black, seconds); none: back from black
		view.call("fade", at_once.call(a, 0), num.call(a, 1, view.get("FADE")))
		return [])
	var play_on := func(id: Variant, name: String) -> float:
		var piece: Node3D = piece_of.call(id)
		var at: Vector3 = s.call("_position", id) if id is float else Vector3.ZERO
		return float(effects.call("play", name, piece, at))
	h.set_value("ActorPlayEffectGroup", func(a: Array) -> Array:  # (actor, group): its handle
		return [play_on.call(Lua._arg(a, 0), Lua.to_text(Lua._arg(a, 1)))])
	# the rope points (ROPE_POSITION_*; the numbers ours, the heights in ropes.gd)
	for k: String in ROPE_POSITIONS:
		h.set_value(k, float(ROPE_POSITIONS[k]))
	var between := func(from: Variant, from_point: Variant, to: Variant, to_point: Variant, name: String) -> float:
		var piece: Node3D = piece_of.call(from)
		var at: Vector3 = s.call("_position", from) if from is float else Vector3.ZERO
		var heights := Vector2(RopesLib.height_of(from_point), RopesLib.height_of(to_point))
		return float(effects.call("play", name, piece, at, piece_of.call(to), heights))
	h.set_value("ActorPlayEffectGroupActorToActor", func(a: Array) -> Array:  # (from, to, group): at `to`, ropes to `from`
		return [between.call(Lua._arg(a, 1), null, Lua._arg(a, 0), null, Lua.to_text(Lua._arg(a, 2)))])
	h.set_value("ActorPlayEffectGroupRopeActorToActor", func(a: Array) -> Array:  # (a, its point, b, its point, group): at a, ropes to b
		return [between.call(Lua._arg(a, 0), Lua._arg(a, 1), Lua._arg(a, 2), Lua._arg(a, 3), Lua.to_text(Lua._arg(a, 4)))])
	h.set_value("PowerPlayRopeActorToActor", func(a: Array) -> Array:  # (a, its point, b, its point, rope)
		var name := Lua.to_text(Lua._arg(a, 4))
		var file := name if name.ends_with(".rop") else "Rope\\" + name + ".rop"
		var from: Node3D = piece_of.call(Lua._arg(a, 0))
		var to: Node3D = piece_of.call(Lua._arg(a, 2))
		if from == null or to == null:
			return [0.0]
		return [float(effects.call("play_rope", file, from, RopesLib.height_of(Lua._arg(a, 1)), to,
				RopesLib.height_of(Lua._arg(a, 3))))])
	h.set_value("ClientPlayEffectGroup", func(a: Array) -> Array:  # (player, actor, group)
		return [play_on.call(Lua._arg(a, 1), Lua.to_text(Lua._arg(a, 2)))])
	h.set_value("ActorRemoveComplexEffect", func(a: Array) -> Array:  # (actor, handle)
		var handle: Variant = Lua._arg(a, 1)
		if handle is float:
			effects.call("remove", int(handle))
		return [])

	# --- powers cast by scripts (effect_groups.gd `cast`: their looks; what they do is not done) ---
	var cast := func(caster: Variant, power: Variant, target: Variant) -> void:
		var name := Lua.to_text(power)
		var c: Node3D = piece_of.call(caster)
		var t: Node3D = piece_of.call(target)
		var from: Vector3 = s.call("_position", caster) if caster is float else Vector3.ZERO
		var to: Vector3 = s.call("_position", target) if target is float else from
		var ps: Node = main.get("power_scripts")
		var file := name if name.ends_with(".pow") else "Power\\" + name + ".pow"
		if c != null and c != main.get("walker") and not bool(c.get_meta("creature", false)) and ps != null and bool(ps.call("runs", file)):
			effects.call("cast_look", file, c)
			ps.call("_start_power", ps.call("_id", c), c, to, file)  # a thing's power with a script (a set dungeon's totem)
			return
		if c != null and c == main.get("walker") and ps != null and bool(ps.call("runs", file)) and not bool(ps.call("is_walk", file)):
			# the hero made to use a power by the world (a gate of the Pandemonium Fortress): its script runs
			effects.call("cast_look", file, c)
			ps.call("_start_power", ps.get("HERO"), t, to, file,
					float(target) + float(ps.get("SCRIPT_ACTORS")) if t == null and target is float else ps.get("NO_ACTOR"))
			return
		var spells: Object = main.get("spell_effects")
		if c != null and c != main.get("walker") and target is float and target != caster and spells != null \
				and actors.has(target) and not bool((actors[target] as Dictionary).get("away", false)) and bool(spells.call("leaps", file)) and bool(main.call("start_foe_power", c, file, null, to)):
			return  # a monster's leap takes it there (the King of the Hill's floors)
		if not bool(effects.call("cast", name, c, from, t, to)):
			s.call("_note", "power %s: none" % name)
		if c != null and c != main.get("walker") and spells != null and bool(spells.call("turns", file)):
			# at the cast's contact: the townsfolk slain in Westmarch rise as skeletons
			main.get_tree().create_timer(float(effects.get("CONTACT_TIME"))).timeout.connect(
					preload("res://viewer/alive.gd").then(c, func(who: Node3D) -> void: spells.call("turn", who, file)))
	h.set_value("ActorTriggerPowerAtFeet", func(a: Array) -> Array:  # (actor, power)
		cast.call(Lua._arg(a, 0), Lua._arg(a, 1), Lua._arg(a, 0))
		return [])
	for at_target in ["ActorTriggerPowerAtTarget", "ActorTriggerPowerAtTargetsFeet", "ActorTriggerBrainStancePowerAtTarget",
			"ActorTriggerBrainStancePowerAtTargetsFeet"]:
		h.set_value(at_target, func(a: Array) -> Array:  # (caster, target, power)
			cast.call(Lua._arg(a, 0), Lua._arg(a, 2), Lua._arg(a, 1))
			return [])
	var run_to: Callable = h.get_value("QActorRunToLocation")  # (itself, not yet its queued call)
	h.set_value("QActorPower", func(a: Array) -> Array:  # (actor, power, target)
		var aim: Variant = Lua._arg(a, 2)
		var name := Lua.to_text(Lua._arg(a, 1))
		if aim is float and int(Brains.power_tag(s.get("g"), name if name.ends_with(".pow") else "Power\\" + name + ".pow",
				Brains.TAG_BRAIN_ACTION, -1.0)) == ACTION_CLOSE:  # never cast: it runs up to the target
			return run_to.call([Lua._arg(a, 0), aim])
		cast.call(Lua._arg(a, 0), Lua._arg(a, 1), aim if aim is float else Lua._arg(a, 0))
		return [])

	# --- the minimap (minimap.gd): markers by name or actor, icons, arrows, pings ---
	var map: Control = main.get("minimap")
	var mark := func(what: Variant, on: bool) -> void:
		if map == null:
			return
		var piece: Node3D = piece_of.call(what) if what is float else null
		if piece != null:
			if not on:
				main.call("quest_actor", piece, false)
			piece.set_meta("map_on", on)
			map.call("icons_changed")
		elif what is float and actors.has(what):
			map.call("set_mark", String(actors[what]["name"]), on)
		elif what is String:
			map.call("set_mark", what, on)
	h.set_value("MinimapActivateMarker", func(a: Array) -> Array:  # (marker name or actor)
		mark.call(Lua._arg(a, 0), true)
		return [])
	h.set_value("MinimapDeactivateMarker", func(a: Array) -> Array:
		mark.call(Lua._arg(a, 0), false)
		return [])
	h.set_value("RegisterQuestActor", func(a: Array) -> Array:  # (actor, on): the hero is shown to it
		var piece: Node3D = piece_of.call(Lua._arg(a, 0))
		if piece != null:
			main.call("quest_actor", piece, a.size() < 2 or Lua._arg(a, 1) == true)
		return [])
	h.set_value("MinimapSetIcon", func(a: Array) -> Array:  # (actor, icon name)
		var piece: Node3D = piece_of.call(Lua._arg(a, 0))
		if piece != null and Lua._arg(a, 1) is String:
			piece.set_meta("map_icon", "Textures\\" + String(Lua._arg(a, 1)) + ".tex")
			piece.set_meta("map_on", true)
			if main.get("minimap") != null:
				main.get("minimap").call("icons_changed")
		return [])
	h.set_value("MinimapEnableMarkerArrow", func(a: Array) -> Array:  # (marker, on)
		var what: Variant = Lua._arg(a, 0)
		var name := String(actors[what]["name"]) if what is float and actors.has(what) else Lua.to_text(what)
		if map != null:
			map.call("set_arrow", name, Lua._arg(a, 1) == true)
		return [])
	var ping_at := func(what: Variant, seconds: float) -> void:
		if map == null:
			return
		var piece: Node3D = piece_of.call(what)
		if piece != null:
			map.call("ping", piece, seconds)
		elif what is float:
			map.call("ping", s.call("_position", what), seconds)
	h.set_value("MinimapAddPing", func(a: Array) -> Array:  # (actor, seconds, icon)
		var secs: Variant = Lua._arg(a, 1)
		ping_at.call(Lua._arg(a, 0), float(secs) if secs is float and secs > 0.0 else MinimapLib.PING_TIME)
		return [])
	h.set_value("MinimapAddActorPing", func(a: Array) -> Array:  # (actor): until removed
		ping_at.call(Lua._arg(a, 0), MinimapLib.PING_FOREVER)
		return [])
	h.set_value("MinimapRemoveActorPing", func(a: Array) -> Array:
		var piece: Node3D = piece_of.call(Lua._arg(a, 0))
		if map != null and piece != null:
			map.call("unping", piece)
		return [])

	# --- the weather (weather.gd) ---
	var sky: Node = main.get("weather")
	h.set_value("WeatherOverride", func(a: Array) -> Array:  # (world, weather)
		if sky != null and Lua._arg(a, 0) is String and Lua._arg(a, 1) is String:
			sky.call("override", Lua._arg(a, 0), Lua._arg(a, 1))
		return [])
	h.set_value("ClearWeatherOverride", func(a: Array) -> Array:  # (world)
		if sky != null and Lua._arg(a, 0) is String:
			sky.call("clear_override", Lua._arg(a, 0))
		return [])
	h.set_value("WeatherIntensityOverride", func(a: Array) -> Array:  # (world, intensity, seconds)
		var k: Variant = Lua._arg(a, 1)
		var secs: Variant = Lua._arg(a, 2)
		if sky != null and Lua._arg(a, 0) is String and k is float:
			sky.call("hold", Lua._arg(a, 0), k, float(secs) if secs is float else 1e9)
		return [])
	h.set_value("WeatherTriggerLightning", func(a: Array) -> Array:
		if sky != null:
			sky.call("strike")
		return [])

	# (actor): its Using_Bossbar set, the boss bar shows it (main.gd set_boss_bar; braki2 146); no actor
	# known: the bar cleared
	h.set_value("SetBossBarTarget", func(a: Array) -> Array:
		var id: Variant = Lua._arg(a, 0)
		main.call("set_boss_bar", piece_of.call(id) if id is float else null)
		return [])

	# --- the script calls of braki2 147 ---
	# (list, heard, player): every conversation of the ConversationList marked heard (true) or not
	h.set_value("PlayerConversationListSetHeard", func(a: Array) -> Array:
		var list := ""
		var hear := true
		for x in a:
			if x is String and list.is_empty():
				list = x
			elif x is bool:
				hear = x
		var path := list if list.contains("\\") else "ConversationList\\" + list + ".cnl"
		if list.is_empty() or not bool(g.call("has", path)):
			return []
		var heard: Dictionary = quests.get("heard")
		for e: Dictionary in g.call("conversation_list_info", path):
			var conv := String(e.get("conversation", ""))
			if conv.is_empty():
				continue
			if hear:
				heard[conv] = true
			else:
				heard.erase(conv)
		return [])
	# (player, conversation): kept by the hero as unlocked, not played ("unlocked_conversations")
	h.set_value("PlayerUnlockConversation", func(a: Array) -> Array:
		for x in a:
			if x is String:
				var conv: String = x if x.contains("\\") else "Conversation\\" + x + ".cnv"
				var hero: Dictionary = main.current_hero
				if hero.is_empty():
					break
				if not hero.get("unlocked_conversations") is Array:
					hero["unlocked_conversations"] = []
				if not (hero["unlocked_conversations"] as Array).has(conv):
					(hero["unlocked_conversations"] as Array).append(conv)
				break
		return [])
	# (player, class): the follower made available ("HC_TEMPLAR" ...; a number: 1 Templar, 2 Scoundrel,
	# 3 Enchantress, ours), "follower unlocked" said the first time
	h.set_value("PlayerUnlockHireling", func(a: Array) -> Array:
		var name := ""
		for x in a:
			if x is String and main.HIRELING_CLASSES.has(x):
				name = String(main.HIRELING_CLASSES[x])
			elif x is float and x != PLAYER and int(x) >= 1 and int(x) <= HIRELING_NUMBERS.size():
				name = HIRELING_NUMBERS[int(x) - 1]
		if not name.is_empty() and not (main.current_hero.get("followers", []) as Array).has(name):
			main.call("unlock_follower", name)
			main.call("_status", "%s: %s" % [name, main.call("_word", "Follower Unlocked")])
		return [])
	# (name): the TimedEvent of that name becomes the rift's clock (main.gd set_rift_timed_event)
	h.set_value("DungeonFinderSetTimedEvent", func(a: Array) -> Array:
		main.call("set_rift_timed_event", Lua.to_text(Lua._arg(a, 0)))
		return [])
	# (player, item, affix 1..6): the named item with the named affixes (up to the first missing one)
	# into the account's stash, else the bag, else the ground (braki2 240)
	h.set_value("ItemGiveToPlayerStash", func(a: Array) -> Array:
		var at := -1
		for k in a.size():
			if a[k] is String:
				at = k
				break
		if at < 0:
			return []
		var affixes: Array = []
		for k in range(at + 1, mini(at + 7, a.size())):
			if not (a[k] is String) or String(a[k]).is_empty():
				break
			affixes.append(String(a[k]))
		main.call("give_to_stash", String(a[at]), affixes)
		return [])

	# (tier): the greater rift tiers unlocked up to tier + 1 for the account's partition (braki2 152)
	h.set_value("GameUnlockRiftLevelsForParticipants", func(a: Array) -> Array:
		var tier: Variant = Lua._arg(a, 0)
		if tier is float:
			main.call("unlock_rift_levels", int(tier))
		return [])

	# --- the buffs on an actor: a power script's (power_scripts.gd has its own actor numbers), and the looks
	# of a power a scene had it cast (effect_groups.gd) ---
	for n: String in ["ActorCancelPowerBuff", "PowerRemoveBuffs"]:  # (actor, power, n[, reason, source]); -1 every one
		h.set_value(n, func(a: Array) -> Array:
			var piece: Node3D = piece_of.call(Lua._arg(a, 0))
			if piece == null:
				return []
			var ps: Node = main.get("power_scripts")
			var which := int(a[2]) if a.size() > 2 and a[2] is float else -1
			var power := _power_file(Lua._arg(a, 1), g)
			if ps != null:
				(ps.get("hydra") as Lua.LuaTable).get_value(n).call([ps.call("_id", piece), ps.call("live_power", power), float(which)])
			if effects != null:
				effects.call("buff_looks", piece, power, which, true)
			return [])
	for n: String in ["PowerRemoveNegativeBuffs", "PowerRemoveCCBuffs"]:  # (actor[, hard controls only])
		h.set_value(n, func(a: Array) -> Array:
			var piece: Node3D = piece_of.call(Lua._arg(a, 0))
			var ps: Node = main.get("power_scripts")
			if piece != null and ps != null:
				(ps.get("hydra") as Lua.LuaTable).get_value(n).call([ps.call("_id", piece)] + a.slice(1))
			return [])
	h.set_value("PowerBuffIsOnActor", func(a: Array) -> Array:  # (power, n, actor)
		var piece: Node3D = piece_of.call(Lua._arg(a, 2))
		if piece == null:
			return [false]
		var ps: Node = main.get("power_scripts")
		var which := int(a[1]) if a[1] is float else -1
		var power := _power_file(Lua._arg(a, 0), g)
		return [ps != null and not (ps.call("_records", ps.call("live_power", power), which, ps.call("_id", piece)) as Array).is_empty()
				or effects != null and int(effects.call("buff_looks", piece, power, which)) > 0])

	# --- what an actor is like ---
	h.set_value("ActorSetWeaponClass", func(a: Array) -> Array:  # (actor, WEAPONCLASS_...)
		var piece: Node3D = piece_of.call(Lua._arg(a, 0))
		if piece != null:
			main.call("take_weapon_class", piece, weapon_class_of(Lua._arg(a, 1)))
		return [])
	h.set_value("ActorSetDamageState", func(a: Array) -> Array:  # (actor, n)
		var piece: Node3D = piece_of.call(Lua._arg(a, 0))
		if piece != null and Lua._arg(a, 1) is float:
			main.call("set_damage_state", piece, int(a[1]))
		return [])
	h.set_value("ActorClearEnemyTarget", func(a: Array) -> Array:
		var piece: Node3D = piece_of.call(Lua._arg(a, 0))
		if piece != null:
			main.call("clear_foe_target", piece)
		return [])

	# --- the hero ---
	h.set_value("SetSpecialEventFlag", func(a: Array) -> Array:  # (player, SPECIAL_EVENT_FLAG_..., on)
		var flag: Variant = Lua._arg(a, 1)
		var n := int(flag) if flag is float else SPECIAL_EVENT_FLAGS.find(Lua.to_text(flag))
		if n >= 0 and n < SPECIAL_EVENT_FLAGS.size():
			main.call("set_special_event", n, Lua._arg(a, 2) != false and Lua._arg(a, 2) != null)
		return [])
	h.set_value("PlayerClearReturnPointsInWorld", func(a: Array) -> Array:  # (world)
		for x: Variant in a:
			if x is String and not String(x).is_empty():
				main.call("forget_return_points", x)
		return [])
	h.set_value("StartBountyConductors", func(_a: Array) -> Array:
		s.call("start_bounty_scenes")
		return [])

	for n: String in ["AchievementSendEvent", "AchievementSendSetDungeonEvent"]:
		h.set_value(n, func(a: Array) -> Array:
			main.call("achieve_scripted", a)
			return [])
	h.set_value("AchievementSendCursedChestCompletedEvent", func(a: Array) -> Array:  # its last number: the killed (ours)
		var counts := a.filter(func(x: Variant) -> bool: return x is float)
		main.call("achieve", 3200, -1, {"killed": int(counts[-1]) if not counts.is_empty() else 0})
		return [])

	# --- done as nothing (said once in the notes): rifts, set dungeons, hirelings; overlay music
	# (none is played), an escort's next look at the only player there is, a turned head with no reach ---
	h.set_value("GameDestroyDeathPortalWorld", func(a: Array) -> Array:  # (world)
		var named: Variant = Lua._arg(a, 0)
		var name := String(g.call("sno_name", 48, int(named))) if named is float else Lua.to_text(named)
		main.call("destroy_portal_world", "Worlds\\" + name.get_file().trim_suffix(".wrl") + ".wrl")
		return [])
	h.set_value("SetDungeonComplete", func(a: Array) -> Array:
		s.call("_note", "set dungeon: %s" % str(a))
		main.call("set_dungeon_over", a)
		return [])
	h.set_value("PlayerSetDungeonLoreFlagGet", func(a: Array) -> Array:  # (player, which): told before
		return [quests.get("flags").has("player:set_lore_%s" % Lua.to_text(Lua._arg(a, 1)))])
	h.set_value("PlayerSetDungeonLoreFlagSet", func(a: Array) -> Array:
		quests.get("flags")["player:set_lore_%s" % Lua.to_text(Lua._arg(a, 1))] = true
		return [])
	for n in ["PowerIncrementLockGlobalsCounter", "ActorResetFollowTarget",
			"MinimapSetUseAltIcon", "ActorBroadcastLookAt",
			"ActorScaleHPAndDamageToTieredRiftLevel", "ActorClearBuffsFlaggedForGreaterRiftEntry", "MusicStopOverlays",
			"SetDungeonStatsRecordFailure", "SetDungeonReset", "SetDungeonClosingTriggered", "PlayerSetCheckpoint",
			"GameSetLootRunBossActive", "GameSetLootRunBossKilled", "GameUpdateRiftStats",
			"GameLootRunNotifyClientsPreloadLeaderboardData", "GameBlizzconShowGreaterRiftEndScreen", "DungeonFinderReset",
			"TriggerTrialEnd", "TriggerDemoEnd", "StartChallengeRiftTimer",
			"QuestShowTieredRiftReward", "QuestShowTieredRiftEndScreen",
			"PlayerTagMonsterForXP", "PlayerPlayAdventureModeTutorial",
			"GreedRealmClosingTriggered",
			"GameSetPlayersLastStartedRiftLevel", "GameSetLootRunChallengeCompleted", "GameRiftRecordDynamicPylonSpawn",
			"GamePostRiftTime", "GamePostChallengeRiftTime", "GameKillAllTieredLootRunMonsters",
			"GameEvaluateTieredLootRunBossFirstKill", "GameChallengeRiftHandleCompletion",
			"DungeonFinderGivePlayersRewardChoices", "DungeonFinderClosingTriggered", "DungeonFinderChallengeReset",
			"DebugBreakMessage", "Assert"]:
		h.set_value(n, noted.call(n))


const SPECIAL_EVENT_FLAGS := ["SPECIAL_EVENT_FLAG_X1_TEMPLAR", "SPECIAL_EVENT_FLAG_X1_SCOUNDREL",
		"SPECIAL_EVENT_FLAG_X1_ENCHANTRESS", "SPECIAL_EVENT_FLAG_X1_DEAD_KING", "SPECIAL_EVENT_FLAG_X1_JEWELER",
		"SPECIAL_EVENT_FLAG_X1_BLACKSMITH", "SPECIAL_EVENT_FLAG_P1_GEMNPC", "SPECIAL_EVENT_FLAG_P1_CRAZED_HERMIT"]
const WEAPON_CLASSES := ["HTH", "1HSWING", "1HTHRUST", "2HSWING", "2HTHRUST", "STAFF", "BOW", "XBOW", "WAND",
		"DUALWIELD", "HTH_WITH_ORB", "1HSWING_WITH_ORB", "1HTHRUST_WITH_ORB", "DUALWIELD_SWORD_FIST",
		"DUALWIELD_FIST_FIST", "1HFIST", "2H_AXE_MACE", "HANDXBOW", "WAND_WITH_ORB", "1HSWING_WITH_SHIELD",
		"1HTHRUST_WITH_SHIELD", "HTH_WITH_SHIELD", "2HSWING_WITH_SHIELD", "2HTHRUST_WITH_SHIELD",
		"STAFF_WITH_SHIELD", "2H_FLAIL", "2HFLAIL_WITH_SHIELD", "ON_HORSE"]
## The attributes a script may set that are a yes or no kept on the actor (main.gd reads them).
const FLAG_ATTRIBUTES := ["does_no_damage", "drops_no_loot", "grants_no_xp", "fear_immune", "gethit_immune"]


## A weapon class from a script's constant, -1 for none.
static func weapon_class_of(x: Variant) -> int:
	return int(x) if x is float else WEAPON_CLASSES.find(Lua.to_text(x).trim_prefix("WEAPONCLASS_"))


static func attribute_name(constant: String) -> String:
	return constant.to_lower().trim_prefix("attribute_")


## An attribute set by a script, those that change something here. False for another.
static func set_attribute(main: Node, piece: Node3D, name: String, value: float) -> bool:
	if FLAG_ATTRIBUTES.has(name):
		piece.set_meta(name, value != 0.0)
		return true
	match name:
		"gizmo_state":
			if value == 0.0:
				main.call("unused_again", piece)  # a switch to be thrown again (the Stonefort's winch)
			main.call("gizmo_state", piece, int(value))
		"untargetable":
			if piece == main.get("walker"):
				return false
			HydraMonstersLib.untarget(piece, value != 0.0)
		"damage_state_current":
			main.call("set_damage_state", piece, int(value))
		"conversation_icon_override":  # -1: its own again
			piece.set_meta("talk_icon", int(value))
		_:
			return false
	return true


## The file of a power a script names, with or without its folder, or gives by its number.
static func _power_file(x: Variant, g: Object) -> String:
	if x is float:
		x = String(g.call("sno_name", int(g.call("sno_group", "Power\\*.pow")), int(x)))
	var name := Lua.to_text(x)
	return name if name.ends_with(".pow") else "Power\\" + name + ".pow"


## A creature with life (a monster's numbers): not a gizmo, a cart or a marker.
static func _is_foe(main: Node, piece: Node3D) -> bool:
	if piece.has_meta("life"):
		return true
	return bool(main.call("_foe", piece)) and (main.get("monster_specs") as Dictionary).has(piece.get_meta("actor", ""))


## Whether a conversation named in `a` is one the hero keeps as unlocked (PlayerUnlockConversation).
static func _unlocked_conversation(main: Node, a: Array) -> bool:
	var kept: Array = main.current_hero.get("unlocked_conversations", []) if main.current_hero.get("unlocked_conversations") is Array else []
	for x in a:
		if x is String and kept.has(x if x.contains("\\") else "Conversation\\" + x + ".cnv"):
			return true
	return false


static func _heard(quests: RefCounted, a: Array) -> bool:
	for x in a:
		if x is String and (quests.get("heard") as Dictionary).has("Conversation\\" + x + ".cnv"):
			return true
	return false


static func _followers(s: Object, actors: Dictionary) -> Array:
	var out := []
	for id: float in actors:
		var piece: Node3D = s.call("_piece", id)
		if piece != null and bool(piece.get_meta("follow", false)):
			out.append(id)
	return out
