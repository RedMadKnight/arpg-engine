## The player's heroes, kept as the game keeps them (the console save layout): one hero record per
## hero, user://heroes/<16 hex>.dat (D3.Hero.SavedDefinition behind the save XOR stream, written and
## read by the native D3Game save calls), and user://account.dat (its last_played_hero_id) and
## user://profile.dat beside the folder. What the game's record has no place for goes to a small side
## file, user://heroes/<16 hex>.json: the class actor, our world path, "started", experience, gold,
## difficulty, which carried items are two cells tall, and the names behind the SNO handles (so a hero
## reads back whole without the game folder).
##
## The hero dictionary main.gd and menus.gd use: {id (the 16 hex digits), name, actor
## ("Actor\\Barbarian_Male.acr"), level, xp (towards the next level), gold, carried [{gbid, x, y, tall}],
## equipped {"slot": gbid} (body slots 1-13, inventory.gd), skills [5 power paths or ""], difficulty,
## world, started, created, played, time_played, save_point {world, number}, quests [{quest, step,
## counters (the step's objective counters, when kept)}]}.
##
## Where each key goes in the record: name, level, flags (female) and class (gbid_class of the class
## row) to the digest, with created / played as create_time / last_played_time and the last quest as
## last_played_quest; level (and the experience to the next level, when use_game gave a level_xp) to
## saved_attributes; skills to saved_data.active_skills, passives to saved_data.sno_traits, save_point to saved_data.save_point, quests to
## saved_quest (counters to its objective_state) and the digest's quest_history; items to the item list (backpack slot 272, square
## y * 10 + x; body slots 288-480), each with a generator of {Items, gbid}. Fields of a record we did
## not write (a game's save) are kept as they are.
##
## SNO handles (worlds, quests, powers) and the class row need the game folder: main.gd hands it over
## with use_game(). Without it the handles are written as -1 and the names live in the side file only.
## Old heroes of the earlier JSON format (user://heroes/*.json with no .dat) are converted on list(),
## and the old file is kept as *.json.old.
extends RefCounted

const NAME_LENGTH := 12  # letters, as the game's hero names
const BACKPACK := 272
const COLUMNS := 10  # our backpack's width (the game's grid width is not known)
## inventory.gd's body slot -> the save's item_slot
const BODY_SLOTS := {1: 288, 2: 304, 3: 320, 4: 336, 5: 352, 6: 368, 7: 384, 8: 400, 9: 416, 10: 432,
		11: 464, 12: 448, 13: 480}
const SAVED_LEVEL := 80
const SAVED_EXP_NEXT_LO := 64
const SAVED_EXP_NEXT_HI := 65
const GB_ITEMS := 2
const FEMALE := 2  # player_flags bit 1
const HARDCORE := 1  # player_flags bit 0: one life
const DECEASED := 8  # player_flags bit 3: a hardcore hero that died
## player_flags bits 25, 26, 27, 28 (Acts I-IV) and 30 (Act V): the hero has entered the act, so its
## first interstitial has played (main.gd _act_films).
const ACT_ENTERED := [1 << 25, 1 << 26, 1 << 27, 1 << 28, 1 << 30]


## The "entered" flag of act `act` (1 Act I .. 5 Act V).
static func act_entered(act: int) -> int:
	return int(ACT_ENTERED[clampi(act - 1, 0, ACT_ENTERED.size() - 1)])


## All the acts' "entered" flags.
static func acts_mask() -> int:
	var all := 0
	for bit: int in ACT_ENTERED:
		all |= bit
	return all

static var dir := "user://heroes"  # the heroes folder; account.dat and profile.dat go beside it
static var native: Object = null  # an opened D3Game (SNO names and handles)
static var classes: Array = []  # the Heros rows: [{name, male, female}] (loot.gd's heroes)
static var level_xp := Callable()  # level -> experience from it to the next (loot.gd's level_xp)
static var _codec_instance: Object = null


## The game folder for SNO handles and the class rows; level_xp lets the record carry the experience.
static func use_game(game: Object, hero_classes: Array = [], xp_to_next: Callable = Callable()) -> void:
	native = game
	classes = hero_classes
	level_xp = xp_to_next


## The heroes, the last played first. Old JSON heroes are converted first.
static func list() -> Array:
	var out := []
	_convert_old()
	var d := DirAccess.open(dir)
	if d == null:
		return out
	for f in d.get_files():
		if f.ends_with(".dat"):
			var hero := read(f.get_basename())
			if not hero.is_empty():
				out.append(hero)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("played", 0)) > int(b.get("played", 0)))
	return out


## A hero by its id (the file's 16 hex digits); {} when it cannot be read.
static func read(id: String) -> Dictionary:
	var codec := _codec()
	if codec == null or id.is_empty():
		return {}
	var bytes := FileAccess.get_file_as_bytes(_dat(id))
	if bytes.is_empty():
		return {}
	var info: Dictionary = codec.call("hero_save_info", bytes)
	var rec: Dictionary = info.get("record", {})
	if not rec.has("digest"):
		return {}  # the game drops a hero without a digest; we only skip it
	var side := _read_side(id)
	var digest: Dictionary = rec["digest"]
	var data: Dictionary = rec.get("saved_data", {})
	var female := (int(digest.get("player_flags", 0)) & FEMALE) != 0
	var hardcore := (int(digest.get("player_flags", 0)) & HARDCORE) != 0
	var deceased := (int(digest.get("player_flags", 0)) & DECEASED) != 0
	var level := int(digest.get("level", 1))
	var hero := {"id": id, "name": String(digest.get("hero_name", "")), "level": level,
			"actor": String(side.get("actor", "")), "gold": int(side.get("gold", 0)),
			"difficulty": int(side.get("difficulty", 0)), "world": String(side.get("world", "")),
			"started": bool(side.get("started", rec.has("saved_data"))),
			"created": int(digest.get("create_time", 0)), "time_played": int(digest.get("time_played", 0))}
	hero["played"] = int(digest.get("last_played_time", hero["created"]))
	if hardcore:
		hero["hardcore"] = true
	if deceased:
		hero["dead"] = true
	if side.has("dungeons"):  # world -> seed of our layout of a generated world (main.gd _world_layout)
		var seeds := {}
		for w: String in side["dungeons"]:
			seeds[w] = int(side["dungeons"][w])
		hero["dungeons"] = seeds
	if side.has("attributes"):
		var spent := {}
		for k: String in side["attributes"]:
			spent[k] = int(side["attributes"][k])
		hero["attributes"] = spent
	if side.has("waypoints"):  # the level areas whose waypoint the hero has reached (main.gd)
		hero["waypoints"] = (side["waypoints"] as Array).map(func(a: Variant) -> String: return String(a))
	if String(hero["actor"]).is_empty():
		hero["actor"] = _actor_of(int(digest.get("gbid_class", 0)), female)
	# experience: ours, else from the record's experience to the next level
	if side.has("xp"):
		hero["xp"] = int(side["xp"])
	else:
		var attrs: Array = rec.get("saved_attributes", {}).get("attributes", [])
		var lo: Variant = _attr(attrs, SAVED_EXP_NEXT_LO)
		var hi: Variant = _attr(attrs, SAVED_EXP_NEXT_HI)
		hero["xp"] = 0
		if level_xp.is_valid() and lo != null:
			var next := (int(lo) & 0xFFFFFFFF) | ((int(hi) if hi != null else 0) << 32)
			hero["xp"] = maxi(0, int(level_xp.call(level)) - next)
	# items
	var tall: Dictionary = side.get("tall", {})
	var gem_map: Dictionary = side.get("gems", {})  # item id -> the gems set in it (gbids)
	var state_map: Dictionary = side.get("item_states", {})  # item id -> its state (main.gd ITEM_STATE_KEYS)
	var carried := []
	var equipped := {}
	for it: Dictionary in rec.get("items", {}).get("items", []):
		if int(it.get("hireling_class", 0)) != 0:
			continue
		var gen: Dictionary = it.get("generator", {})
		var gbid := int(gen.get("gb_handle", {}).get("gbid", -1))
		# its affixes (gbids) and seed: their values are rolled again from the seed (loot.gd restore)
		var affixes: Array = Array(gen.get("base_affixes", [])).map(func(a: Variant) -> int: return int(a))
		var gems: Array = Array(gem_map.get(str(int(it.get("id", {}).get("id_low", 0))), [])).map(func(a: Variant) -> int: return int(a))
		var slot := int(it.get("item_slot", 0))
		if slot == BACKPACK:
			var sq := int(it.get("square_index", 0))
			var key := str(int(it.get("id", {}).get("id_low", 0)))
			var entry := {"gbid": gbid, "x": sq % COLUMNS, "y": sq / COLUMNS, "tall": bool(tall.get(key, false))}
			if int(gen.get("stack_size", 1)) > 1:  # a stack
				entry["count"] = int(gen["stack_size"])
			if not gems.is_empty():
				entry["gems"] = gems
			if not affixes.is_empty() or int(gen.get("seed", 0)) != 0:  # a legendary's own values need the seed too
				entry["affixes"] = affixes
				entry["seed"] = int(gen.get("seed", 0))
			var state: Dictionary = _kept_name(gen).merged(state_map.get(key, {}), true)
			for k: String in state:
				entry[k] = int(state[k])
			carried.append(entry)
		else:
			for body: int in BODY_SLOTS:
				if BODY_SLOTS[body] == slot:  # a gbid, or with affixes {"gbid", "affixes", "seed"}
					var state: Dictionary = _kept_name(gen).merged(state_map.get(str(int(it.get("id", {}).get("id_low", 0))), {}), true)
					equipped[str(body)] = gbid if affixes.is_empty() and int(gen.get("seed", 0)) == 0 and gems.is_empty() \
							and state.is_empty() else _worn_entry(gbid, affixes, int(gen.get("seed", 0)), gems)
					for k: String in state:
						equipped[str(body)][k] = int(state[k])
	hero["carried"] = carried
	hero["equipped"] = equipped
	# skills, save point, quests: names from the game folder, else from the side file
	var skill_names: Array = side.get("skills", [])
	var skills := []
	var active: Array = data.get("active_skills", [])
	for i in maxi(active.size(), skill_names.size()):
		var h := int(active[i].get("sno_skill", -1)) if i < active.size() else -1
		var known := String(skill_names[i]) if i < skill_names.size() else ""
		skills.append(_path_of(h, known, "Power", "pow"))
	hero["skills"] = skills
	# the chosen passives (182): saved_data.sno_traits (the game's own), names from the side file; a hero
	# saved before them has none (an empty list)
	var trait_names: Array = side.get("passives", [])
	var traits: Array = data.get("sno_traits", [])
	var passives := []
	for i in maxi(traits.size(), trait_names.size()):
		var h := int(traits[i]) if i < traits.size() else -1
		var known := String(trait_names[i]) if i < trait_names.size() else ""
		passives.append(_path_of(h, known, "Power", "pow"))
	hero["passives"] = passives
	if data.has("save_point") or side.has("save_point_world"):
		var sp: Dictionary = data.get("save_point", {})
		hero["save_point"] = {"world": _path_of(int(sp.get("sno_world", -1)), String(side.get("save_point_world", "")),
				"Worlds", "wrl"), "number": int(sp.get("savepoint_number", -1))}
	var quest_names: Array = side.get("quests", [])
	var quests := []
	var saved: Array = rec.get("saved_quest", [])
	for i in saved.size():
		var q: Dictionary = saved[i]
		var h := int(q.get("sno_quest", -1))
		var known: Variant = quest_names[i] if i < quest_names.size() else null
		var quest: Variant = h
		if known is String and not String(known).is_empty():
			quest = _path_of(h, String(known), "Quest", "qst")
		elif native != null:
			var named := _path_of(h, "", "Quest", "qst")
			if not named.is_empty():
				quest = named
		var entry := {"quest": quest, "step": int(q.get("current_step_uid", -1))}
		if not (q.get("objective_state", []) as Array).is_empty():  # the step's objective counters (quests.gd)
			entry["counters"] = (q["objective_state"] as Array).duplicate()
		quests.append(entry)
	hero["quests"] = quests
	hero["flags"] = side.get("flags", [])  # the game flags the scripts set (ours: side file only)
	hero["scenes_done"] = side.get("scenes_done", [])  # the scenes run to their end (conductors_done)
	hero["lore_paid"] = side.get("lore_paid", [])  # the lore entries whose experience it had
	hero["heard"] = side.get("heard", [])  # the conversations heard (quests.gd heard)
	hero["used"] = side.get("used", {})  # things opened or broken, by place (main.gd used_things)
	hero["came_from"] = String(side.get("came_from", ""))
	hero["led_from"] = side.get("led_from", {})  # the world each was gone into from (main.gd led_from)
	if side.has("boss_won"):  # the encounter won in the world it stands in (main.gd _play_hero)
		hero["boss_won"] = String(side["boss_won"])
	if side.has("resume_at"):
		hero["resume_at"] = side["resume_at"]
	for k: String in ["companions", "scenes_away"]:
		if side.has(k):
			hero[k] = side[k]
	for k: String in ["follower_skills", "loadouts"]:
		if side.has(k):
			hero[k] = side[k]
	if side.get("followers") is Array:  # the followers given (main.gd unlock_follower); none in older heroes
		hero["followers"] = (side["followers"] as Array).map(func(n: Variant) -> String: return String(n))
	for k: String in ["pet", "cosmetic", "frame"]:
		if side.has(k):
			hero[k] = int(side[k])
	if side.has("adventure_world"):
		hero["adventure_world"] = String(side["adventure_world"])
	if side.has("rift_best"):
		hero["rift_best"] = int(side["rift_best"])
	if side.has("targeted_legendary"):  # smart loot's Targeted_Legendary_Chance (loot.gd; none in older heroes)
		hero["targeted_legendary"] = int(side["targeted_legendary"])
	if side.has("gem_ranks"):
		hero["gem_ranks"] = (side["gem_ranks"] as Dictionary).duplicate()
	# the artisans: their levels (artisan.gd), the recipes learned from plans, the looks unlocked
	# (main.gd), and which artisans the game's scripts have unlocked (UnlockCrafter; a hero saved
	# before that has none: all of them, as it had)
	for k: String in ["recipes", "looks", "crafters", "cube_slots"]:  # gbids and numbers: whole (JSON reads floats)
		if side[k] is Array if side.has(k) else false:
			hero[k] = (side[k] as Array).map(func(x: Variant) -> int: return int(x))
	hero["blood_shards"] = int(side.get("blood_shards", 0))
	hero["rest_xp"] = int(side.get("rest_xp", 0))
	if side.get("artisans") is Dictionary:
		var levels := {}
		for c: String in side["artisans"]:
			levels[c] = int(side["artisans"][c])
		hero["artisans"] = levels
	if side.has("act"):  # the act the hero is in, 0 to 4 (main.gd _hero_act)
		hero["act"] = int(side["act"])
	hero["act_reached"] = int(side.get("act_reached", 0))  # the films of the acts played (main.gd)
	# the acts entered (player_flags); a hero saved before the flags: the acts up to its act_reached
	var entered := int(digest.get("player_flags", 0)) & acts_mask()
	if entered == 0:
		for a in mini(int(hero["act_reached"]), ACT_ENTERED.size()):
			entered |= int(ACT_ENTERED[a])
	hero["acts_entered"] = entered
	hero["special_events"] = side.get("special_events", {})  # event flags scripts set (main.gd set_special_event)
	hero["first_kills"] = side.get("first_kills", {})  # the story bosses killed, "<monster>@<difficulty>" (main.gd)
	hero["follower"] = String(side.get("follower", ""))  # the follower hired (main.gd FOLLOWERS)
	hero["follower_gear"] = side.get("follower_gear", {})  # each follower's gear (main.gd follower_gear)
	hero["explored"] = side.get("explored", {})  # world -> the squares seen, by tile (main.gd minimap)  # the world before this one (a ladder's way back)
	return hero


## Writes a hero (a new one gets its id); returns the id, "" when it cannot be written.
static func write(hero: Dictionary) -> String:
	var codec := _codec()
	if codec == null:
		push_error("heroes: the native module (D3Game) is needed to write heroes")
		return ""
	DirAccess.make_dir_recursive_absolute(dir)
	var id := String(hero.get("id", ""))
	var rec := {}
	if _is_id(id) and FileAccess.file_exists(_dat(id)):
		rec = codec.call("hero_save_info", FileAccess.get_file_as_bytes(_dat(id))).get("record", {})
	if rec.is_empty():
		var made: PackedByteArray = codec.call("hero_save_new", {"name": String(hero.get("name", "Hero")),
				"class_gbid": _class_gbid(String(hero.get("actor", ""))), "create_time": int(hero.get("created", _now())),
				"existing_ids": _taken_ids()})
		var info: Dictionary = codec.call("hero_save_info", made)
		rec = info.get("record", {})
		if not _is_id(id):
			id = String(info.get("summary", {}).get("file_name", "")).get_basename()
	if rec.is_empty() or not _is_id(id):
		push_error("heroes: cannot build the record: " + String(codec.call("get_error")))
		return ""
	hero["id"] = id
	var side := _fill_record(rec, hero)
	var bytes: PackedByteArray = codec.call("hero_save_bytes", rec)
	if bytes.is_empty():
		push_error("heroes: cannot write %s: %s" % [id, String(codec.call("get_error"))])
		return ""
	if not _store(_dat(id), bytes):
		return ""
	var f := FileAccess.open(_side(id), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(side, "\t"))
	_touch_account(rec["digest"]["hero_id"])
	return id


## Deletes a hero: its record and side file.
static func remove(id: String) -> void:
	if not _is_id(id):
		return
	DirAccess.remove_absolute(_dat(id))
	DirAccess.remove_absolute(_side(id))


## A new hero of a class actor, at the first level with nothing on it; `hardcore`: it has one life.
static func create(name: String, actor: String, hardcore := false) -> Dictionary:
	var now := _now()
	var hero := {"name": name, "actor": actor, "level": 1, "xp": 0, "gold": 0, "carried": [], "equipped": {},
			"skills": [], "difficulty": 0, "world": "", "started": false, "created": now, "played": now, "crafters": [],
			"quests": [], "hardcore": hardcore, "dead": false}
	write(hero)
	return hero


## A name the game would take: letters only, 2 to NAME_LENGTH of them.
static func valid_name(name: String) -> bool:
	if name.length() < 2 or name.length() > NAME_LENGTH:
		return false
	for c in name:
		if not (c.to_upper() != c.to_lower()):
			return false
	return true


# --- the record ---

## Puts the hero's keys into the record (kept fields stay); returns the side file's dictionary.
static func _fill_record(rec: Dictionary, hero: Dictionary) -> Dictionary:
	var actor := String(hero.get("actor", ""))
	var level := int(hero.get("level", 1))
	var digest: Dictionary = rec["digest"]
	digest["hero_name"] = String(hero.get("name", digest.get("hero_name", "")))
	if not actor.is_empty():
		digest["gbid_class"] = _class_gbid(actor)
		var flags := int(digest.get("player_flags", 0)) & ~FEMALE
		digest["player_flags"] = flags | (FEMALE if actor.to_lower().contains("_female") else 0)
	if hero.has("hardcore"):
		digest["player_flags"] = (int(digest.get("player_flags", 0)) & ~HARDCORE) | (HARDCORE if hero["hardcore"] else 0)
	if hero.has("dead"):
		digest["player_flags"] = (int(digest.get("player_flags", 0)) & ~DECEASED) | (DECEASED if hero["dead"] else 0)
	if hero.has("acts_entered"):
		digest["player_flags"] = (int(digest.get("player_flags", 0)) & ~acts_mask()) | (int(hero["acts_entered"]) & acts_mask())
	digest["level"] = level
	if hero.has("created"):
		digest["create_time"] = int(hero["created"])
	digest["last_played_time"] = int(hero.get("played", _now()))
	if hero.has("time_played"):
		digest["time_played"] = int(hero["time_played"])
	# attributes
	if not rec.has("saved_attributes"):
		rec["saved_attributes"] = {"gb_handle": {"game_balance_type": 7, "gbid": -1}}
	var sa: Dictionary = rec["saved_attributes"]
	if not sa.has("attributes"):
		sa["attributes"] = []
	var attrs: Array = sa["attributes"]
	_set_attr(attrs, SAVED_LEVEL, level)
	if level_xp.is_valid() and int(level_xp.call(level)) > 0:
		var next := maxi(0, int(level_xp.call(level)) - int(hero.get("xp", 0)))
		_set_attr(attrs, SAVED_EXP_NEXT_LO, _int32(next & 0xFFFFFFFF))
		_set_attr(attrs, SAVED_EXP_NEXT_HI, _int32((next >> 32) & 0xFFFFFFFF))
	# saved data: skills and the save point (the game fills the rest on first entry; we write defaults)
	var side := {"actor": actor, "world": String(hero.get("world", "")), "started": bool(hero.get("started", false)),
			"xp": int(hero.get("xp", 0)), "gold": int(hero.get("gold", 0)), "difficulty": int(hero.get("difficulty", 0))}
	var skills: Array = hero.get("skills", [])
	var passives: Array = hero.get("passives", [])
	var save_point: Dictionary = hero.get("save_point", {})
	if bool(hero.get("started", false)) or not skills.is_empty() or not passives.is_empty() or not save_point.is_empty():
		if not rec.has("saved_data"):
			rec["saved_data"] = {}
		var data: Dictionary = rec["saved_data"]
		if hero.has("time_played"):
			data["time_played"] = int(hero["time_played"])
		var active := []
		for s in skills:
			active.append({"sno_skill": _handle_of(String(s)), "rune_type": -1})
		data["active_skills"] = active
		if hero.has("passives"):  # sno_traits: the four passive slots (-1 an empty one)
			data["sno_traits"] = passives.map(func(s: Variant) -> int: return _handle_of(String(s)))
		if not save_point.is_empty():
			var world := String(save_point.get("world", ""))
			data["save_point"] = {"sno_world": _handle_of(world), "savepoint_number": int(save_point.get("number", -1)),
					"creates_portal": int(data.get("save_point", {}).get("creates_portal", 0))}
			side["save_point_world"] = world
		elif data.has("save_point"):  # cleared (a main quest complete): none, as a new hero's
			data["save_point"] = {"sno_world": -1, "savepoint_number": -1,
					"creates_portal": int(data["save_point"].get("creates_portal", 0))}
	side["skills"] = skills.map(func(s: Variant) -> String: return String(s))
	if hero.has("passives"):
		side["passives"] = passives.map(func(s: Variant) -> String: return String(s))
	# quests: saved_quest, the digest's history and its last quest
	if hero.has("quests"):
		var saved := []
		var history := []
		var names := []
		for q: Dictionary in hero["quests"]:
			var quest: Variant = q.get("quest", -1)
			var h := int(quest) if quest is int else _handle_of(String(quest))
			var step := int(q.get("step", -1))
			var kept := {"sno_quest": h, "current_step_uid": step}
			if not (q.get("counters", []) as Array).is_empty():
				kept["objective_state"] = (q["counters"] as Array).map(func(c: Variant) -> int: return int(c))
			saved.append(kept)
			history.append({"sno_quest": h, "highest_played_quest_step": step})
			names.append(String(quest) if quest is String else "")
		rec["saved_quest"] = saved
		digest["quest_history"] = history
		digest["last_played_quest"] = saved[-1]["sno_quest"] if not saved.is_empty() else -1
		digest["last_played_quest_step"] = saved[-1]["current_step_uid"] if not saved.is_empty() else -1
		side["quests"] = names
		if saved.is_empty():
			rec.erase("saved_quest")
			digest.erase("quest_history")
	if hero.has("dungeons"):
		side["dungeons"] = hero["dungeons"]
	if hero.has("waypoints"):
		side["waypoints"] = hero["waypoints"]
	if hero.has("attributes"):  # the attribute points spent (main.gd)
		side["attributes"] = hero["attributes"]
	if hero.has("scenes_done"):
		side["scenes_done"] = hero["scenes_done"]
	if hero.has("used"):
		side["used"] = hero["used"]
	if int(hero.get("act_reached", 0)) > 0:
		side["act_reached"] = int(hero["act_reached"])
	if hero.has("act"):
		side["act"] = int(hero["act"])
	if hero.has("explored"):
		side["explored"] = hero["explored"]
	if not String(hero.get("follower", "")).is_empty():
		side["follower"] = String(hero["follower"])
	if not (hero.get("follower_gear", {}) as Dictionary).is_empty():
		side["follower_gear"] = hero["follower_gear"]
	for k: String in ["followers", "follower_skills", "loadouts", "pet", "cosmetic", "frame"]:  # main.gd unlock_follower, choose_follower_skill, loadout_saved, call_pet, wear_cosmetic
		if hero.has(k):
			side[k] = hero[k]
	if not (hero.get("special_events", {}) as Dictionary).is_empty():
		side["special_events"] = hero["special_events"]
	if not (hero.get("first_kills", {}) as Dictionary).is_empty():
		side["first_kills"] = hero["first_kills"]
	if not String(hero.get("came_from", "")).is_empty():
		side["came_from"] = String(hero["came_from"])
	if not (hero.get("led_from", {}) as Dictionary).is_empty():
		side["led_from"] = hero["led_from"]
	if not String(hero.get("boss_won", "")).is_empty():
		side["boss_won"] = hero["boss_won"]
	if not (hero.get("resume_at", {}) as Dictionary).is_empty():
		side["resume_at"] = hero["resume_at"]
	for k: String in ["companions", "scenes_away"]:
		if not (hero.get(k, []) as Array).is_empty():
			side[k] = hero[k]
	if hero.has("adventure_world"):  # where the hero was in Adventure Mode (main.gd)
		side["adventure_world"] = String(hero["adventure_world"])
	if hero.has("rift_best"):  # the highest greater rift tier cleared in time (main.gd)
		side["rift_best"] = int(hero["rift_best"])
	if hero.has("targeted_legendary"):  # smart loot's chance, a whole percent (loot.gd)
		side["targeted_legendary"] = int(hero["targeted_legendary"])
	if hero.has("gem_ranks"):  # the legendary gems' ranks, by item name (legendary_gems.gd)
		side["gem_ranks"] = (hero["gem_ranks"] as Dictionary).duplicate()
	if int(hero.get("blood_shards", 0)) > 0:  # the Blood Shards (main.gd)
		side["blood_shards"] = int(hero["blood_shards"])
	if int(hero.get("rest_xp", 0)) > 0:  # the rest experience left (main.gd grant_rest_xp)
		side["rest_xp"] = int(hero["rest_xp"])
	if hero.has("cube_slots"):  # the powers worn from Kanai's Cube (kanai_cube.gd)
		side["cube_slots"] = (hero["cube_slots"] as Array).duplicate()
	for k: String in ["artisans", "recipes", "looks", "crafters"]:  # the artisans' (see read)
		if hero.has(k):
			side[k] = hero[k].duplicate() if hero[k] is Array or hero[k] is Dictionary else hero[k]
	if hero.has("heard"):
		side["heard"] = (hero["heard"] as Array).map(func(c: Variant) -> String: return String(c))
	if hero.has("lore_paid"):
		side["lore_paid"] = (hero["lore_paid"] as Array).map(func(c: Variant) -> String: return String(c))
	if hero.has("flags"):
		side["flags"] = (hero["flags"] as Array).map(func(f: Variant) -> String: return String(f))
	# items: the hero's own rebuilt (an item already there with the same gbid and place keeps its
	# record: seed, affixes), the followers' kept
	if hero.has("carried") or hero.has("equipped"):
		var old: Array = rec.get("items", {}).get("items", [])
		var kept := []
		var pool := {}
		var used := {}
		for it: Dictionary in old:
			if int(it.get("hireling_class", 0)) != 0:
				kept.append(it)
				used[int(it.get("id", {}).get("id_low", 0))] = true
			else:
				var k := _item_key(it)
				if not pool.has(k):
					pool[k] = []
				pool[k].append(it)
		var tall := {}
		var gems_out := {}
		var states_out := {}  # item id -> its state: the keys beyond the game's record (an ancient, a wear, ...)
		var keep_state := func(it: Dictionary, e: Dictionary) -> void:
			var state := {}
			for k: String in e:
				if not k in ["gbid", "x", "y", "tall", "count", "gems", "affixes", "seed"] and (e[k] is int or e[k] is float):
					state[k] = int(e[k])
			if state.has("rare_list"):
				it["generator"]["rare_item_name"] = {"item_name_is_prefix": int(state.get("rare_first", 0)) == 1,
						"sno_affix_string_list": state["rare_list"], "affix_string_list_index": int(state.get("rare_affix", 0)),
						"item_string_list_index": int(state.get("rare_item", 0))}
			if not state.is_empty():
				states_out[str(int(it["id"]["id_low"]))] = state
		var next_id := [1]
		var place := func(gbid: int, slot: int, square: int, affixes: Array, seed_value: int) -> Dictionary:
			var k := "%d|%d|%d" % [gbid, slot, square]
			if pool.has(k) and not pool[k].is_empty():
				var it: Dictionary = pool[k].pop_front()
				used[int(it.get("id", {}).get("id_low", 0))] = true
				(it["generator"] as Dictionary).erase("rare_item_name")  # (another item's may be in its place: keep_state)
				if not affixes.is_empty() or seed_value != 0 or (it.get("generator", {}) as Dictionary).has("base_affixes") \
						or int((it.get("generator", {}) as Dictionary).get("seed", 0)) != 0:
					it["generator"]["base_affixes"] = affixes
					it["generator"]["seed"] = seed_value
				kept.append(it)
				return it
			while used.has(next_id[0]):
				next_id[0] += 1
			used[next_id[0]] = true
			var it := {"id": {"id_high": 0, "id_low": next_id[0]}, "hireling_class": 0, "item_slot": slot,
					"square_index": square, "used_socket_count": 0,
					"generator": {"seed": seed_value, "gb_handle": {"game_balance_type": GB_ITEMS, "gbid": gbid}, "flags": 0,
						"durability": 0, "stack_size": 1}}
			if not affixes.is_empty():
				it["generator"]["base_affixes"] = affixes
			kept.append(it)
			return it
		for e: Dictionary in hero.get("carried", []):
			var it: Dictionary = place.call(int(e.get("gbid", -1)), BACKPACK, int(e.get("y", 0)) * COLUMNS + int(e.get("x", 0)),
					Array(e.get("affixes", [])), int(e.get("seed", 0)))
			if e.has("gems"):
				gems_out[str(int(it["id"]["id_low"]))] = e["gems"]
				it["used_socket_count"] = (e["gems"] as Array).size()
			it["generator"]["stack_size"] = maxi(1, int(e.get("count", 1)))
			keep_state.call(it, e)
			if bool(e.get("tall", false)):
				tall[str(int(it["id"]["id_low"]))] = true
		var worn: Dictionary = hero.get("equipped", {})
		for slot in worn:
			var body := int(slot)
			if BODY_SLOTS.has(body):
				var w: Variant = worn[slot]  # a gbid, or {"gbid", "affixes", "seed"}
				if w is Dictionary:
					var it: Dictionary = place.call(int(w.get("gbid", -1)), BODY_SLOTS[body], 0, Array(w.get("affixes", [])),
							int(w.get("seed", 0)))
					if not (w.get("gems", []) as Array).is_empty():
						gems_out[str(int(it["id"]["id_low"]))] = w["gems"]
						it["used_socket_count"] = (w["gems"] as Array).size()
					keep_state.call(it, w)
				else:
					place.call(int(w), BODY_SLOTS[body], 0, [], 0)
		rec["items"] = {"items": kept}
		side["tall"] = tall
		side["gems"] = gems_out
		side["item_states"] = states_out
	return side


static func _item_key(it: Dictionary) -> String:
	return "%d|%d|%d" % [int(it.get("generator", {}).get("gb_handle", {}).get("gbid", -1)), int(it.get("item_slot", 0)),
			int(it.get("square_index", 0))]


static func _attr(attrs: Array, saved_id: int) -> Variant:
	var key := int(ClassDB.class_call_static("D3Game", "save_attribute_key", saved_id, -1))
	for a: Dictionary in attrs:
		if int(a.get("key", 0)) == key:
			return int(a.get("value", 0))
	return null


static func _set_attr(attrs: Array, saved_id: int, value: int) -> void:
	var key := int(ClassDB.class_call_static("D3Game", "save_attribute_key", saved_id, -1))
	for a: Dictionary in attrs:
		if int(a.get("key", 0)) == key:
			a["value"] = value
			return
	attrs.append({"key": key, "value": value})


static func _int32(v: int) -> int:
	return v - 0x100000000 if v >= 0x80000000 else v


## The class row's gbid for a class actor; without the rows, the gbid of the actor's class word
## (Barbarian_Female -> "Barbarian").
static func _class_gbid(actor: String) -> int:
	for row: Dictionary in classes:
		if String(row.get("male", "")).to_lower() == actor.to_lower() or String(row.get("female", "")).to_lower() == actor.to_lower():
			return int(ClassDB.class_call_static("D3Game", "gbid", String(row.get("name", ""))))
	var word := _base_name(actor)
	for suffix in ["_Female", "_Male"]:
		if word.to_lower().ends_with(suffix.to_lower()):
			word = word.left(word.length() - suffix.length())
	return int(ClassDB.class_call_static("D3Game", "gbid", word))


static func _actor_of(class_gbid: int, female: bool) -> String:
	for row: Dictionary in classes:
		if int(ClassDB.class_call_static("D3Game", "gbid", String(row.get("name", "")))) == class_gbid:
			return String(row.get("female" if female else "male", ""))
	return ""


# --- SNO names and handles (the game folder's index) ---

## "Folder\\Name.ext" -> its SNO handle, -1 when the game folder or the index does not have it.
static func _handle_of(path: String) -> int:
	if native == null or path.is_empty():
		return -1
	var cut := maxi(path.rfind(char(92)), path.rfind("/"))
	var ext := path.get_extension()
	if cut < 0 or ext.is_empty():
		return -1
	var group := int(native.call("sno_group", path.left(cut) + char(92) + "*." + ext))
	return int(native.call("sno_handle", group, _base_name(path))) if group >= 0 else -1


## A handle as "Folder\\Name.ext" from the game folder, else the name kept in the side file.
static func _path_of(handle: int, known: String, folder: String, ext: String) -> String:
	if not known.is_empty() or handle == -1 or native == null:
		return known
	var group := int(native.call("sno_group", folder + char(92) + "*." + ext))
	if group < 0:
		return known
	var name := String(native.call("sno_name", group, handle))
	return "" if name.is_empty() else folder + char(92) + name + "." + ext


static func _base_name(path: String) -> String:
	var cut := maxi(path.rfind(char(92)), path.rfind("/"))
	return path.substr(cut + 1).get_basename()


# --- files ---

static func _codec() -> Object:
	if native != null:
		return native
	if _codec_instance == null and ClassDB.class_exists("D3Game"):
		_codec_instance = ClassDB.instantiate("D3Game")
	return _codec_instance


static func _dat(id: String) -> String:
	return "%s/%s.dat" % [dir, id]


static func _side(id: String) -> String:
	return "%s/%s.json" % [dir, id]


static func _is_id(id: String) -> bool:
	return id.length() == 16 and id.is_valid_hex_number(false)


static func _now() -> int:
	return int(Time.get_unix_time_from_system())


static func _read_side(id: String) -> Dictionary:
	var text := FileAccess.get_file_as_string(_side(id))
	var data: Variant = JSON.parse_string(text) if not text.is_empty() else null
	return data if data is Dictionary else {}


## The low 32 bits of every hero id in the folder (a new id must not repeat them).
static func _taken_ids() -> Array:
	var out := []
	var d := DirAccess.open(dir)
	if d != null:
		for f in d.get_files():
			if f.ends_with(".dat") and _is_id(f.get_basename()):
				out.append(f.get_basename().substr(8).hex_to_int())
	return out


static func _store(path: String, bytes: PackedByteArray) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("heroes: cannot write " + path)
		return false
	f.store_buffer(bytes)
	return true


## account.dat names the last played hero (a new default account when there is none; an account of
## an older release, or one that does not read, is left alone); profile.dat is made when missing.
static func _touch_account(hero_id: Dictionary) -> void:
	var codec := _codec()
	var root := dir.get_base_dir()
	var account := root.path_join("account.dat")
	var id_low := int(hero_id.get("id_low", 0))
	if FileAccess.file_exists(account):
		var info: Dictionary = codec.call("account_save_info", FileAccess.get_file_as_bytes(account))
		if info.is_empty() or bool(info.get("summary", {}).get("needs_upgrade", true)):
			return
		var rec: Dictionary = info["record"]
		if not rec.has("digest"):
			return
		rec["digest"]["last_played_hero_id"] = {"id_high": 0, "id_low": id_low}
		var bytes: PackedByteArray = codec.call("account_save_bytes", rec)
		if not bytes.is_empty():
			_store(account, bytes)
	else:
		_store(account, codec.call("account_save_new", id_low))
	var profile := root.path_join("profile.dat")
	if not FileAccess.file_exists(profile):
		_store(profile, codec.call("profile_save_bytes", {"account_profile": {}}))


## The earlier format: user://heroes/<id>.json holding the whole hero, with no .dat beside it. Each is
## written as a record once and kept as <id>.json.old.
static func _convert_old() -> void:
	var d := DirAccess.open(dir)
	if d == null or _codec() == null:
		return
	for f in d.get_files():
		if not f.ends_with(".json") or _is_id(f.get_basename()):
			continue
		var path := dir.path_join(f)
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not data is Dictionary:
			continue
		var hero: Dictionary = data
		hero.erase("id")
		if not hero.has("started"):
			hero["started"] = not String(hero.get("world", "")).is_empty()
		if write(hero).is_empty():
			continue
		var old := path + ".old"
		var n := 1
		while FileAccess.file_exists(old):
			old = "%s.old%d" % [path, n]
			n += 1
		DirAccess.rename_absolute(path, old)


## A saved rare item's name (the generator's RareItemName) as an item's state (item_names.gd KEYS); {} none.
static func _kept_name(gen: Dictionary) -> Dictionary:
	var n: Variant = gen.get("rare_item_name")
	if not n is Dictionary or int((n as Dictionary).get("sno_affix_string_list", -1)) <= 0:
		return {}
	return {"rare_first": int(bool(n.get("item_name_is_prefix", false))), "rare_list": int(n["sno_affix_string_list"]),
			"rare_affix": int(n.get("affix_string_list_index", 0)), "rare_item": int(n.get("item_string_list_index", 0))}


## A worn item kept as a dict: its gbid, affixes and seed, and its gems only when it has some.
static func _worn_entry(gbid: int, affixes: Array, seed_value: int, gems: Array) -> Dictionary:
	var d := {"gbid": gbid, "affixes": affixes, "seed": seed_value}
	if not gems.is_empty():
		d["gems"] = gems
	return d
