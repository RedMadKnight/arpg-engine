## The player's heroes, each kept in its own file under user://heroes (JSON): its name, class actor
## (e.g. Barbarian_Female), level, experience, gold, the items it carries and wears (item gbids and
## backpack places), its skill bar, the difficulty and the place it was last in. Our own format, not
## the game's saves; one file per hero so a hero is created, saved and deleted on its own.
extends RefCounted

const DIR := "user://heroes"
const NAME_LENGTH := 12  # letters, as the game's hero names


## The heroes, the last played first.
static func list() -> Array:
	var out := []
	var d := DirAccess.open(DIR)
	if d == null:
		return out
	for f in d.get_files():
		if f.ends_with(".json"):
			var hero := read(f.get_basename())
			if not hero.is_empty():
				out.append(hero)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("played", 0)) > int(b.get("played", 0)))
	return out


static func read(id: String) -> Dictionary:
	var text := FileAccess.get_file_as_string("%s/%s.json" % [DIR, id])
	var data: Variant = JSON.parse_string(text) if not text.is_empty() else null
	if not data is Dictionary:
		return {}
	(data as Dictionary)["id"] = id
	return data


## Writes a hero (a new one gets its id); returns the id.
static func write(hero: Dictionary) -> String:
	DirAccess.make_dir_recursive_absolute(DIR)
	var id := String(hero.get("id", ""))
	if id.is_empty():
		id = "%d_%04d" % [int(Time.get_unix_time_from_system()), randi() % 10000]
		hero["id"] = id
	var f := FileAccess.open("%s/%s.json" % [DIR, id], FileAccess.WRITE)
	if f == null:
		return ""
	f.store_string(JSON.stringify(hero, "\t"))
	return id


static func remove(id: String) -> void:
	DirAccess.remove_absolute("%s/%s.json" % [DIR, id])


## A new hero of a class actor, at the first level with nothing on it.
static func create(name: String, actor: String) -> Dictionary:
	var hero := {"name": name, "actor": actor, "level": 1, "xp": 0, "gold": 0, "carried": [], "equipped": {},
			"skills": [], "difficulty": 0, "world": "", "created": int(Time.get_unix_time_from_system()),
			"played": int(Time.get_unix_time_from_system())}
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
