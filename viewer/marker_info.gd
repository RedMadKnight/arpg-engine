## Names for a world's markers, from d3sno: the marker types (world.py MARKER_TYPES) and the marker
## tags (data/cov_tags.tsv, category marker). Used by the developer view of markers.
extends RefCounted

const TYPES := {0: "actor", 1: "light", 3: "camera", 4: "audio volume", 5: "weather volume",
		6: "ambient sound", 7: "particle", 10: "encounter", 13: "script", 14: "adventure",
		16: "sub scene slot", 28: "map", 29: "event", 30: "conductor", 31: "effect group"}

const TAGS := {
	0x806: "Disabled in Story Mode Games",
	0x807: "Enabled Only In Dungeon Finder",
	0x808: "Disabled In Dungeon Finder",
	0x80000: "Scale",
	0x80001: "Team Index",
	0x80004: "OBB Radius X",
	0x80005: "OBB Radius Y",
	0x80006: "OBB Radius Z",
	0x80100: "Quest Range",
	0x80110: "Unlocked Quest Range",
	0x80205: "Trigger Radius",
	0x80206: "Perturb",
	0x80207: "Fade Group",
	0x80208: "Script 1",
	0x80209: "AI Disabled",
	0x8020a: "Damage Disabled",
	0x8020b: "Monster Rarity",
	0x8020d: "Does Fake Damage",
	0x8020e: "Primary Group",
	0x8020f: "Secondary Group",
	0x80230: "AI Starts In Special State",
	0x80231: "Weapons Sheathed",
	0x80240: "Hidden Until Unlocked",
	0x80248: "Unlock On Quest Range",
	0x80300: "Light Radius Scalar",
	0x80400: "AO Override",
	0x80402: "AO Cast Disable",
	0x80500: "Only Spawn In Level Area",
	0x80600: "Client Only",
	0x80680: "PTR Only",
	0x80700: "Conversation List",
	0x80800: "Start Inactive (DEPRECATED DONT USE)",
	0x80801: "Start Disabled",
	0x80805: "Disabled In Open World Games",
	0x80810: "Known With Scene",
	0x80815: "Known Only To Class",
	0x80816: "Known Only To Gender",
	0x80900: "Triggered By Actor SNO",
	0x80a01: "World To Choose",
	0x80a02: "Specified World",
	0x80a03: "Entrance Name To Find",
	0x80a04: "Entrance Name",
	0x80a05: "Dest Level Area",
	0x80a06: "Entrance Is Dynamic",
	0x80a07: "Sets Dynamic Return Location",
	0x80a80: "Save point Number",
	0x80a90: "Save point Doesnt Create Portal",
	0x80b00: "Level Area Spawn Index",
	0x80c00: "Gizmo Door Open",
	0x80c10: "Gizmo Door Open On Quest Range",
	0x80c80: "Unusable By Trial Characters",
	0x80d00: "Allow Destruction By AI",
	0x80e00: "Portal Taken Anim Tag",
	0x80e08: "Weekly Challenge Rift Tier",
	0x80f00: "Generic Script Conversation",
	0x80f01: "Generic Script Conversation List",
	0x80f04: "Generic Script Conductor",
	0x80f05: "Generic Script Music",
	0x80f06: "Generic Script Power",
	0x80f07: "Generic Script Actor",
	0x81000: "Proximity Detector Radius",
	0x81001: "Proximity Detector Pulse Interval",
	0x81002: "Proximity Detector Pulse Interval Delta",
	0x81003: "Proximity Detector Effect",
	0x81004: "Proximity Detector One Shot",
	0x81005: "Proximity Detector Type",
	0x81008: "Proximity Detector Pulse",
	0x82000: "First Spawn Min",
	0x82001: "First Spawn Delta",
	0x82002: "Next Spawn Min",
	0x82003: "Next Spawn Delta",
	0x82004: "Max Concurrent",
	0x82005: "Max Generated",
	0x82006: "Spawn Quantity Min",
	0x82007: "Spawn Quantity Delta",
	0x82009: "Spawn Time is a Delay",
	0x82010: "Spawn Actor SNO",
	0x82011: "Spawn At Exact Location",
	0x82012: "Spawn Stay Open Time",
	0x82013: "Spawn Monster SNO",
	0x82014: "Spawn Encounter",
	0x82017: "Spawn Near Spawner",
	0x82018: "Spawned Monster Rarity",
	0x82019: "Spawned Monsters Inherit Target List",
	0x82020: "Spawned Monsters Give Loot",
	0x82021: "Spawned Monsters Give XP",
	0x82022: "Spawn Effect Group (Actor To Actor)",
	0x82023: "Spawn Item",
	0x82024: "Spawn Item Rotate In Group",
	0x82028: "Spawn Trigger Type",
	0x82030: "Delay Before Death",
	0x82032: "Spawned Monsters AI Starts in Special State",
	0x82033: "Spawned Monsters Start AI State",
	0x82034: "Spawned Monsters Start Weapon Class",
	0x82036: "Spawn Using Linked Markers For Location",
	0x83000: "AI Broadcast AIState 0",
	0x83040: "AI Broadcast Radius 0",
	0x83080: "AI Broadcast Condition 0",
	0x83100: "AI Broadcast AIState 1",
	0x83140: "AI Broadcast Radius 1",
	0x83180: "AI Broadcast Condition 1",
	0x83200: "AI Broadcast AIState 2",
	0x83240: "AI Broadcast Radius 2",
	0x83280: "AI Broadcast Condition 2",
	0x83300: "AI Broadcast AIState 3",
	0x83340: "AI Broadcast Radius 3",
	0x83380: "AI Broadcast Condition 3",
	0x83400: "AI Broadcast AIState 4",
	0x83440: "AI Broadcast Radius 4",
	0x83480: "AI Broadcast Condition 4",
	0x83500: "AI Broadcast AIState 5",
	0x83540: "AI Broadcast Radius 5",
	0x83580: "AI Broadcast Condition 5",
	0x83600: "AI Broadcast AIState 6",
	0x83640: "AI Broadcast Radius 6",
	0x83680: "AI Broadcast Condition 6",
	0x83700: "AI Broadcast AIState 7",
	0x83740: "AI Broadcast Radius 7",
	0x83780: "AI Broadcast Condition 7",
	0x84000: "No Spawn Radius",
	0x84800: "AI Tether Radius",
	0x84810: "AI Tether Type",
	0x85000: "Script 2",
	0x85001: "Script 3",
	0x85002: "Script 4",
	0x85003: "Script 5",
	0x85004: "Script 6",
	0x85005: "Script 7",
	0x85006: "Script 8",
	0x85007: "Script 9",
	0x85008: "Script 10",
	0x86000: "Minimap Icon",
	0x86001: "Minimap Name",
	0x86002: "Minimap Initially Visible",
	0x86003: "Minimap Disable Arrow",
	0x86004: "Minimap Max Visible Range",
	0x86005: "Minimap Min Visible Range",
	0x86006: "Minimap Hide Until Explored",
	0x86007: "Minimap Reveal To Others",
	0x86008: "'Minimap ''Discovery'' Radius'",
	0x86010: "Minimap Force Start With World",
	0x87000: "Music",
	0x87002: "Ambient",
	0x87003: "Reverb",
	0x87100: "Shape",
	0x87101: "Radius",
	0x87102: "OBB Radius X",
	0x87103: "OBB Radius Y",
	0x87104: "OBB Radius Z",
	0x87105: "EffectGroup On Entry",
	0x88000: "Capsule Length",
	0x88030: "Path ID",
	0x88040: "ControlPoint Index",
	0x88051: "Open World Mode Act",
	0x88100: "Shape",
	0x88101: "Radius",
	0x88102: "OBB Radius X",
	0x88103: "OBB Radius Y",
	0x88104: "OBB Radius Z",
}


static func type_name(t: int) -> String:
	if TYPES.has(t):
		return TYPES[t]
	if t >= 50 and t < 76:
		return "gizmo location %s" % char(65 + t - 50)
	if t >= 76 and t < 102:
		return "location %d" % t
	return "type %d" % t


## A marker described in lines: its name or type, place, conditional and quest range, a portal's way,
## then every tag by name (hex when the table has none).
static func describe(m: Dictionary) -> String:
	var out: PackedStringArray = []
	var actor := String(m.get("actor", "")).get_file().get_basename()
	var head := actor if not actor.is_empty() else "[%s]" % type_name(int(m.get("type", -1)))
	var p: Vector3 = m.get("position", Vector3.ZERO)
	out.append("%s  (%.0f, %.0f, %.0f)" % [head, p.x, p.y, p.z])
	if bool(m.get("conditional", false)):
		out.append("conditional")
	if not String(m.get("quest_range", "")).is_empty():
		out.append("quest range: " + String(m["quest_range"]).get_file().get_basename())
	if not String(m.get("dest_world", "")).is_empty():
		out.append("-> %s #%s" % [String(m["dest_world"]).get_file().get_basename(), str(m.get("entrance", ""))])
	var tags: Dictionary = m.get("tags", {})
	for k in tags:
		var tag := int(k)
		if tag == 0x80000 or tag == 0x80100 or tag == 0x80a02 or tag == 0x80a03:
			continue  # scale; quest range and a way are above
		var v: Variant = tags[k]
		out.append("%s: %s" % [TAGS.get(tag, "0x%x" % tag), ("%.2f" % v) if v is float else str(v)])
	return "\n".join(out)
