## What an elite's affixes do. The affixes, their names and which rank may have them come from the
## game's data (elites.gd). An affix whose on-spawn power runs as a script (power_scripts.gd, braki2
## 189) acts through it alone and is left out here (keys_of); for the others what each one does here is
## our own, after the affixes' names. The reaches, times, damages and looks (plain discs, rods and orbs
## in the affix's colour) are ours too.
##
## The looks are the game's own effects for the affixes (actors and particle files named after them,
## FX below: which goes with which is our reading of their names), each put down where the power
## lands, a warning one before a burst; our plain discs, rods and orbs stand in where one cannot be drawn.
##
## Ground and air: hazards on the ground (Desecrator, Plagued, Poison, Molten's trail and its blast at
## death), bursts after a warning (Frozen, Mortar, Thunderstorm), moving ones (Arcane's turning beam,
## Frozen Pulse's orb, Orbiter's orbs, Fire Chains between the pack's champions).
## On the hero: Jailer holds it, Vortex pulls it to the elite, Wormhole throws it aside, Knockback
## pushes it away on a blow, Nightmarish makes it run, Waller closes the ground behind it.
## On the elite: Teleporter jumps to the hero, Shielding takes no damage a while, Reflects Damage
## returns a share of the hero's blows, Electrified sparks back, Health Link shares the damage in the
## pack, Illusionist splits into weak copies, Avenger grows when the pack's others fall, Missile
## Dampening halves the blows from afar, Juggernaut has more life. Fast quickens (main.gd _advance).
extends Node

var main: Node                 # viewer/main.gd
var elites: Array = []         # the living pieces with affixes
var effects: Array = []        # {"node", "at", "radius", "until", "start", "tick", "next", "damage", ...}
var held_until := 0.0          # the hero cannot walk (ours, kept: Jailer and Frozen go through main.gd control_hero)
var feared_until := 0.0        # the hero runs (Nightmarish)
var fear_to := Vector3.INF
var walls: Array = []          # {"keys", "until", "nodes"}
var guard := false             # a Health Link share is being dealt: it is not shared again

const HIT := 4.5               # the affixes' damage unit when the monster levels table is missing (_hit)
const ACTIVE := 60.0           # game units from the hero an elite uses its affixes within
const EVERY := {"ArcaneEnchanted": 7.0, "Desecrator": 5.0, "Plagued": 7.0, "PoisonEnchanted": 6.0,
		"Frozen": 7.0, "FrozenPulse": 9.0, "Mortar": 5.0, "Thunderstorm": 6.0, "Orbiter": 10.0,
		"Jailer": 8.0, "Vortex": 8.0, "Teleporter": 6.0, "Wormhole": 9.0, "Waller": 9.0,
		"Shielding": 10.0, "ReflectsDamage": 10.0, "Molten": 0.7}
const COLOURS := {"ArcaneEnchanted": Color(0.75, 0.35, 1.0), "Desecrator": Color(1.0, 0.25, 0.1),
		"Plagued": Color(0.45, 0.7, 0.15), "PoisonEnchanted": Color(0.3, 0.95, 0.25),
		"Molten": Color(1.0, 0.45, 0.05), "Frozen": Color(0.55, 0.85, 1.0), "FrozenPulse": Color(0.4, 0.75, 1.0),
		"Mortar": Color(1.0, 0.6, 0.2), "Thunderstorm": Color(0.85, 0.9, 1.0), "Orbiter": Color(0.6, 0.85, 1.0),
		"FireChains": Color(1.0, 0.35, 0.05), "Jailer": Color(0.8, 0.4, 1.0), "Waller": Color(0.55, 0.45, 0.35),
		"Shielding": Color(0.5, 0.8, 1.0), "ReflectsDamage": Color(1.0, 0.3, 0.6), "Electrified": Color(0.7, 0.8, 1.0)}
const P := "Particle\\"
const A := "Actor\\"
const S := "Sound\\"
## affix -> [the warning's effects, the effects while it acts]: particle files, actors (their model,
## animation, particles and sounds) and sounds of the game, named after the affixes; ours which is which
const FX := {
	"Desecrator": [[P + "monsterAffix_Desecrator_warmUp_glow.prt", P + "monsterAffix_Desecrator_warmUp_lava.prt",
			P + "monsterAffix_desecrator_warmUp_flames.prt", S + "MonsterAffix_Desecrator_Telegraph_Swtnr.snd"],
		[P + "monsterAffix_Desecrator_AOE_lava.prt", P + "monsterAffix_desecrator_AOE_flames.prt",
			P + "monsterAffix_Desecrator_AOE_motes.prt", P + "monsterAffix_desecrator_AOE_flash.prt",
			S + "MonsterAffix_Desecrator_AOE_Start.snd"]],
	"Plagued": [[], [P + "monsterAffix_plagued_groundArea.prt",
			P + "monsterAffix_plagued_flies.prt", S + "monsterAffix_Plagued_endCloud.snd"]],
	"PoisonEnchanted": [[P + "X1_Unique_Monster_Generic_AOE_Poison_Ring_Warning.prt"],
		[P + "X1_Unique_Monster_Generic_AOE_DOT_Poison_rune.prt", P + "X1_Unique_Monster_Generic_AOE_DOT_Poison_waves.prt",
			P + "X1_Unique_Monster_Generic_AOE_DOT_Poison_spray.prt", S + "x1_monsterAffix_generic_poisonPoof.snd"]],
	"Molten": [[], [P + "monsterAffix_molten_pool.prt", P + "monsterAffix_molten_sparks.prt"]],
	"MoltenDeath": [[P + "monsterAffix_molten_bomb_groundWarning.prt", P + "monsterAffix_molten_bomb_corona.prt",
			P + "monsterAffix_molten_bomb_warningLines.prt", A + "monsterAffix_molten_bomb_buildUp_geo.acr",
			S + "monsterAffix_Molten_deathStart_Proxy.snd"],
		[P + "monsterAffix_molten_blastWave.prt", P + "monsterAffix_molten_bombDeath_flames.prt",
			P + "monsterAffix_molten_bombDeath_burnmark.prt", P + "monsterAffix_molten_bombDeath_lavaSpray1.prt",
			A + "monsterAffix_molten_fireRing.acr", S + "monsterAffix_Molten_deathExplosion_Proxy.snd"]],
	"Frozen": [[A + "monsterAffix_frozen_iceClusters.acr", P + "monsterAffix_frozen_bomb_cloudSuck.prt"],
		[P + "monsterAffix_frozen_AOE_nova.prt", P + "monsterAffix_frozen_flash_ground.prt",
			P + "monsterAffix_frozen_bombDeath_iceShards.prt", P + "monsterAffix_frozen_AOE_groundSplatter.prt",
			S + "monsterAffix_frozen_bombDeath_iceBall.snd"]],
	"FrozenPulse": [[P + "x1_MonsterAffix_frozenPulse_spawnFlash.prt", S + "X1_affix_frozenPulse_cast.snd"],
		[A + "x1_MonsterAffix_frozenPulse_shard.acr"]],
	"FrozenPulseWave": [[], [P + "x1_MonsterAffix_frozenPulse_waves.prt", P + "x1_monsterAffix_frozenPulse_blastWave.prt",
			S + "X1_affix_frozenPulse_pulse.snd"]],
	"Mortar": [[P + "MonsterAffix_Mortar_castIndicator.prt", S + "Monsteraffix_grenadier_cast_launch.snd"],
		[A + "x1_monsteraffix_mortar_blastwave.acr", S + "X1_monsterAffix_generic_firePoof.snd",
			P + "x1_monsteraffix_mortar_blastwave.prt"]],
	"Thunderstorm": [[P + "x1_MonsterAffix_thunderstorm_flashGround.prt"], [A + "x1_MonsterAffix_Thunderstorm_Impact.acr"]],
	"ArcaneEnchanted": [[P + "MonsterAffix_arcaneEnchanted_indicator_spawn.prt", P + "MonsterAffix_arcaneEnchanted_summon_ground.prt",
			S + "affix_arcaneEnchanted_indicator.snd"],
		[A + "MonsterAffix_ArcaneEnchanted_PetSweep.acr", S + "MonsterAffix_ArcaneEnchanted_Cast.snd"]],
	"Orbiter": [[], [A + "x1_MonsterAffix_orbiter_projectile_orb.acr"]],
	"OrbiterFocus": [[], [A + "X1_MonsterAffix_Orbiter_FocalPoint.acr"]],
	"Jailer": [[P + "monsterAffix_entangler_centerFlashFloorOrangeIn.prt", P + "monsterAffix_entangler_centerFlashOrangeIn.prt",
			S + "affix_jailer_cast.snd"],
		[A + "monsterAffix_entangler_ringGlow_geo.acr", P + "monsterAffix_entangler_runes.prt",
			P + "monsterAffix_entangler_glow.prt", P + "monsterAffix_entangler_motes.prt", S + "affix_jailer_clang.snd"]],
	"Vortex": [[], [P + "monsterAffix_Vortex_cast_flash.prt", P + "monsterAffix_Vortex_cast_flash_ground.prt",
			P + "monsterAffix_vortex_target_trail.prt", S + "MonsterAffix_Vortex_Wind.snd"]],
	"Wormhole": [[], [A + "X1_MonsterAffix_TeleportMines.acr"]],
	"Teleporter": [[], [P + "x1_MonsterAffix_teleportMines_popGlow.prt", P + "x1_MonsterAffix_teleportMines_popRays.prt",
			S + "X1_Temp_affix_teleport_cast2.snd"]],
	"Waller": [[], [A + "monsterAffix_waller_model.acr", P + "monsterAffix_Waller_dustSpike.prt",
			P + "monsterAffix_waller_rockchips.prt", S + "MonsterAffix_Waller_Cast.snd"]],
	"WallerBones": [[], [A + "monsterAffix_waller_wall.acr", P + "monsterAffix_Waller_dustSpike.prt",
			P + "monsterAffix_waller_rockchips.prt", S + "MonsterAffix_Waller_Cast.snd"]],
	"WallerEnd": [[], [P + "monsterAffix_waller_endingDust.prt", S + "MonsterAffix_Waller_Despawn.snd"]],
	"WallerQuiet": [[], [A + "monsterAffix_waller_model.acr", P + "monsterAffix_Waller_dustSpike.prt"]],
	"WallerBonesQuiet": [[], [A + "monsterAffix_waller_wall.acr", P + "monsterAffix_Waller_dustSpike.prt"]],
	"WallerEndQuiet": [[], [P + "monsterAffix_waller_endingDust.prt"]],
	"Shielding": [[], [A + "monsterAffix_invulnerableMinion_colorGeo.acr", P + "monsterAffix_invulnerableMinion_glow_med.prt"]],
	"ReflectsDamage": [[], [A + "monsterAffix_reflectDamage_warmUp_sphere.acr", P + "MonsterAffix_reflectDamage_swirly.prt",
			P + "MonsterAffix_reflectDamage_sparkles.prt"]],
	"Reflected": [[], [P + "MonsterAffix_reflectDamage_sparkles_onPLayer.prt", P + "MonsterAffix_reflectDamage_swirly_onPlayer.prt"]],
	"Electrified": [[], [P + "actor_electrified_death_forks.prt", P + "actor_electrified_death_flash.prt",
			S + "x1_monsterAffix_generic_lightning_zap.snd"]],
	"FireChains": [[], [P + "X1_WickerMan_firePhantom_fireChain_flames.prt", P + "X1_WickerMan_firePhantom_fireChain_Embers.prt"]],
	"FireChainsStart": [[], [S + "affix_linked_cast.snd"]],
	"Health Link": [[], [P + "monsterAffix_healthLink_receive_flash.prt"]],
	"Illusionist": [[], [P + "monsterAffix_ghostly_glow_med.prt", P + "monsterAffix_ghostly_motes_med.prt",
			S + "x1_monsterAffix_generic_snoPoof.snd"]],
	"Avenger": [[], [P + "monsterAffix_Avenger_onset_flash.prt", P + "monsterAffix_Avenger_onset_embers.prt",
			P + "monsterAffix_Avenger_glow.prt", S + "MonsterAffix_Avenger_Start.snd"]],
	"Nightmarish": [[], [P + "p2_potionAffix_fear_groundRing.prt", P + "p2_potionAffix_fear_motes.prt",
			P + "p2_potionAffix_fear_groundBeams.prt"]],
	"Missile Dampening": [[], [P + "monsterAffix_MissileDampening_geo.prt", P + "monsterAffix_MissileDampening_outsideGeo.prt"]],
}
const FX_LINGER := 2.5         # seconds a one-off effect (a burst, a flash) is kept before it is freed
const HOLD := 2.0              # seconds Jailer holds the hero
const FREEZE_HOLD := 1.2       # seconds a Frozen burst holds it
const FEAR := 2.0              # seconds Nightmarish makes it run
const FEAR_CHANCE := 0.3
const SHIELD := 3.5            # seconds Shielding lasts
const REFLECT := 4.0           # seconds Reflects Damage lasts
const REFLECT_SHARE := 0.2
const SPARK_CHANCE := 0.3
const PUSH := 10.0             # game units Knockback pushes
const FAR_BLOW := 15.0         # Missile Dampening: blows from beyond this are halved
const WALL_LIFE := 5.0
const WALL_PIECES := 3         # bone wall segments in a row (ours)
const WALL_SPAN := 6.0         # game units between them (ours, by the segment's look)
const WALL_RISE := 5.0         # how far below the ground a segment rises from and sinks back to
## The wall's look by the place: the cathedral's bone wall in the cathedral's levels (trDun_*), else the
## affix's own wall of rock (our choice of where each goes).
func _wall_kind() -> String:
	return "WallerBones" if String(main.get("shown_world")).get_file().to_lower().begins_with("a1trdun") else "Waller"
const ILLUSIONS := 2
const AVENGE := 1.3            # damage multiplier per fallen pack mate (Avenger)


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


## A piece's affixes this file acts for: those whose on-spawn power does not run as a script (meta
## "scripted_affixes", main.gd _make_elite, braki2 189: those act through their power alone).
static func keys_of(piece: Node3D) -> Array:
	if not is_instance_valid(piece):
		return []
	var scripted: Array = piece.get_meta("scripted_affixes", [])
	return (piece.get_meta("affix_keys", []) as Array).filter(func(k: Variant) -> bool: return not (k in scripted))


func has(piece: Node3D, key: String) -> bool:
	return key in keys_of(piece)


func register(piece: Node3D) -> void:
	if (not keys_of(piece).is_empty() or _timed_champion(piece)) and not piece in elites:
		elites.append(piece)
		var next := {}
		for key: String in keys_of(piece):
			next[key] = _now() + randf_range(1.0, 3.0)  # not all at once on sight
		piece.set_meta("affix_next", next)
		if has(piece, "Missile Dampening"):
			_fx_on("Missile Dampening", piece, INF)  # its bubble, always about it


## Everything gone (a new world): the effects, the walls, the hero free.
func clear() -> void:
	for e: Dictionary in effects:
		if is_instance_valid(e.get("node")):
			e["node"].queue_free()
	effects.clear()
	for wall: Dictionary in walls:
		_unwall(wall)
	walls.clear()
	elites.clear()
	held_until = 0.0
	feared_until = 0.0


func holds_hero() -> bool:
	return _now() < held_until


func _alive(piece: Variant) -> bool:  # (it may be freed already)
	return is_instance_valid(piece) and piece.visible and not piece.get_meta("dead", false) \
			and float(piece.get_meta("life", 1.0)) > 0.0


func _hero_ok() -> bool:
	return main.walker != null and is_instance_valid(main.walker) and not main.hero_dead


func _process(_delta: float) -> void:
	if main == null or main.walker == null or not is_instance_valid(main.walker):
		return
	var now := _now()
	_step_effects(now)
	for wall: Dictionary in walls.duplicate():
		if now >= float(wall["until"]):
			_unwall(wall)
			walls.erase(wall)
	if now < feared_until and _hero_ok():
		_run_away()
	elites = elites.filter(_alive)
	if not _hero_ok() or main.menus.call("is_loading"):
		return
	for piece: Node3D in elites:
		var far: float = main._flat_distance(piece.position, main.walker.position)
		if far > ACTIVE or absf(piece.position.z - main.walker.position.z) > 12.0:
			continue
		if piece.visible and _champion_timers(piece, now):
			continue
		var next: Dictionary = piece.get_meta("affix_next", {})
		for key: String in keys_of(piece):
			if not EVERY.has(key) or now < float(next.get(key, 0.0)):
				continue
			if _use(piece, key, far):
				next[key] = now + float(EVERY[key]) * randf_range(0.85, 1.15)
		if has(piece, "FireChains"):
			_chain(piece)


## One use of a timed affix; false when it does not fit now (tried again next frame).
func _use(piece: Node3D, key: String, far: float) -> bool:
	var hero: Vector3 = main.walker.position
	var scale := float(piece.get_meta("damage_scale", 1.0))
	var colour: Color = COLOURS.get(key, Color.WHITE)
	match key:
		"Desecrator":
			_zone(hero, 5.0, colour, 5.0, 0.8, 0.5, _hit() * 0.5 * scale, key)
		"Plagued":
			_zone(_near(hero, 4.0), 6.5, colour, 8.0, 0.8, 0.5, _hit() * 0.35 * scale, key)
		"PoisonEnchanted":
			var at := _near(hero, 3.0)
			for off: Vector3 in [Vector3.ZERO, Vector3(5, 0, 0), Vector3(-5, 0, 0), Vector3(0, 5, 0), Vector3(0, -5, 0)]:
				_zone(_ground(at + off), 2.6, colour, 6.0, 0.8, 0.5, _hit() * 0.4 * scale, key)
		"Molten":
			if far > 25.0:
				return false
			_zone(piece.position, 2.5, colour, 4.0, 0.3, 0.5, _hit() * 0.4 * scale, key)
		"Frozen":
			for k in 3:
				_burst(_near(hero, 6.0) if k > 0 else hero, 4.5, colour, 1.5, _hit() * 1.5 * scale, FREEZE_HOLD, key)
		"Mortar":
			if far < 15.0:
				return false
			for k in 3:
				_burst(_near(hero, 5.0), 4.0, colour, 1.3, _hit() * 1.5 * scale, 0.0, key)
		"Thunderstorm":
			_burst(hero, 4.0, colour, 1.0, _hit() * 2.0 * scale, 0.0, key)
			_burst(_near(hero, 7.0), 4.0, colour, 1.4, _hit() * 2.0 * scale, 0.0, key)
		"ArcaneEnchanted":
			_beam(_ground(piece.position.lerp(hero, 0.5)), colour, _hit() * 0.6 * scale)
		"FrozenPulse":
			_pulse_orb(piece.position, colour, _hit() * 0.8 * scale)
		"Orbiter":
			_orbits(piece, colour, _hit() * 0.7 * scale)
		"Jailer":
			if far > 40.0:
				return false
			_hold_ring(hero, colour)
		"Vortex":
			if far > 40.0 or far < 10.0:
				return false
			var d: Vector3 = hero - piece.position
			_fx_once(key, hero)
			_put_hero(piece.position + Vector3(d.x, d.y, 0).normalized() * 5.0)
			_fx_once(key, main.walker.position)
			main._status(("%s pulls the hero in" % main.call("_creature_name", piece)).strip_edges())
		"Wormhole":
			if far > 40.0:
				return false
			var turn := randf() * TAU
			_fx_once(key, hero, 0.0, 3.0)
			_put_hero(hero + Vector3(cos(turn), sin(turn), 0) * 20.0)
			_fx_once(key, main.walker.position, 0.0, 3.0)
		"Teleporter":
			if far < 15.0:
				return false
			var turn := randf() * TAU
			var at: Vector3 = _walkable(hero + Vector3(cos(turn), sin(turn), 0) * 5.0)
			if at == Vector3.INF:
				return false
			if not _fx_once(key, piece.position):
				_flash(piece.position, COLOURS["ArcaneEnchanted"], 2.5)
			piece.position = at
			main._move_body(piece)
			if not _fx_once(key, at):
				_flash(at, COLOURS["ArcaneEnchanted"], 2.5)
		"Waller":
			if far > 40.0:
				return false
			_wall(piece, colour)
		"Shielding":
			if far > 40.0:
				return false
			piece.set_meta("shield_until", _now() + SHIELD)
			_aura(piece, colour, SHIELD, 1.6, key)
		"ReflectsDamage":
			if far > 40.0:
				return false
			piece.set_meta("reflect_until", _now() + REFLECT)
			_aura(piece, colour, REFLECT, 1.2, key)
	return true


## A point within `spread` of `at` on walkable ground (else `at`).
func _near(at: Vector3, spread: float) -> Vector3:
	for attempt in 6:
		var turn := randf() * TAU
		var p: Vector3 = _walkable(at + Vector3(cos(turn), sin(turn), 0) * randf_range(0.3, 1.0) * spread)
		if p != Vector3.INF:
			return p
	return at


## `at` on its square's ground, or INF where it is not walkable.
func _walkable(at: Vector3) -> Vector3:
	var map: Object = main.walk_map
	if map == null or map.is_empty():
		return Vector3.INF
	var key: Vector2i = map.cell_of(at)
	if not map.is_open(key):
		return Vector3.INF
	return Vector3(at.x, at.y, float(map.heights[key]))


func _ground(at: Vector3) -> Vector3:
	var p := _walkable(at)
	return p if p != Vector3.INF else at


## The hero set down at the walkable point nearest `to` on the way from where it stands (not through
## walls: it stops at the last walkable square), its walk stopped.
func _put_hero(to: Vector3) -> void:
	var from: Vector3 = main.walker.position
	var last := from
	var steps := int(ceilf(main._flat_distance(from, to) / 1.0))
	for i in range(1, steps + 1):
		var p := _walkable(from.lerp(to, float(i) / steps))
		if p == Vector3.INF:
			break
		last = p
	main.walker.position = last
	main._move_body(main.walker)
	main.walk_path = PackedVector3Array()


func _parent() -> Node:
	return main.walker.get_parent()


func _material(colour: Color, alpha: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = Color(colour, alpha)
	return m


## A flat disc on the ground (game space: z up).
func _disc(at: Vector3, radius: float, colour: Color, alpha := 0.45) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = 0.2
	mesh.radial_segments = 24
	mesh.rings = 1
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = _material(colour, alpha)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.transform = Transform3D(Basis(Vector3(1, 0, 0), PI / 2), at + Vector3(0, 0, 0.2))
	_parent().add_child(node)
	return node


func _orb(at: Vector3, radius: float, colour: Color, alpha := 0.7) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 12
	mesh.rings = 6
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = _material(colour, alpha)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.position = at
	_parent().add_child(node)
	return node


## A rod from `a` to `b` (a box along x, turned and stretched between them).
func _rod(colour: Color, width: float) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(1, width, width)
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = _material(colour, 0.75)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_parent().add_child(node)
	return node


static func _place_rod(node: Node3D, a: Vector3, b: Vector3) -> void:
	var d := b - a
	var length := maxf(Vector2(d.x, d.y).length(), 0.01)
	node.transform = Transform3D(Basis(Vector3(0, 0, 1), atan2(d.y, d.x)).scaled(Vector3(length, 1, 1)),
			(a + b) * 0.5 + Vector3(0, 0, 2.0))


func _flash(at: Vector3, colour: Color, radius: float) -> void:
	var node := _disc(at, radius, colour, 0.8)
	var fade := node.create_tween()
	fade.tween_property(node, "scale", Vector3(1.6, 1.0, 1.6), 0.35)
	fade.tween_callback(node.queue_free)


## The game's effects of `kind` (FX: `which` 0 the warning, 1 while it acts) put down at `at`.
func _fx(kind: String, which: int, at: Vector3, yaw := 0.0, scale := 1.0) -> Array:
	var out: Array = []
	for file: String in (FX.get(kind, [[], []]) as Array)[which]:
		if file.ends_with(".snd"):  # heard where it happens
			if main.sfx != null:
				main.sfx.call("play_at", file, main.walker.get_parent().to_global(at))
			continue
		var node: Node3D = main.call("effect_at", file, at, yaw, scale)
		if node != null:
			out.append(node)
	return out


## Effects shown once (a burst, a flash): freed FX_LINGER seconds later (or `linger`). False when none
## could be drawn (the caller's stand-in shows instead).
func _fx_once(kind: String, at: Vector3, yaw := 0.0, linger := FX_LINGER, which := 1) -> bool:
	var nodes := _fx(kind, which, at, yaw)
	if not nodes.is_empty():
		get_tree().create_timer(linger).timeout.connect(_free.bind(nodes))
	return not nodes.is_empty()


## Effects carried by `piece` (they move with it) for `linger` seconds (INF: until it is freed).
func _fx_on(kind: String, piece: Node3D, linger := FX_LINGER) -> Array:
	var nodes := _fx(kind, 1, piece.position)  # pieces stand under the world root, in game space
	for n: Node3D in nodes:
		n.reparent(piece, true)
	if linger < INF and not nodes.is_empty():
		get_tree().create_timer(linger).timeout.connect(_free.bind(nodes))
	return nodes


static func _free(nodes: Array) -> void:
	for n: Variant in nodes:
		if is_instance_valid(n):
			(n as Node).queue_free()


## A hazard on the ground: after `arm` seconds, the hero standing in it loses `damage` every `tick`.
## `kind`'s warning effects show while it arms, its effects while it lasts (the disc when it has none).
func _zone(at: Vector3, radius: float, colour: Color, life: float, arm: float, tick: float, damage: float,
		kind := "") -> void:
	var node := _disc(at, radius, colour, 0.2)
	node.visible = not FX.has(kind)  # (a plain disc only for one the game's looks are not known of)
	effects.append({"node": node, "at": at, "radius": radius, "start": _now() + arm, "until": _now() + arm + life,
			"tick": tick, "next": 0.0, "damage": damage, "colour": colour, "kind": kind, "warn": _fx(kind, 0, at)})


## A burst after `arm` seconds (a warning first): the hero within it loses `damage` once, and with
## `hold`, cannot walk that long.
func _burst(at: Vector3, radius: float, colour: Color, arm: float, damage: float, hold := 0.0, kind := "") -> void:
	var node := _disc(at, radius, colour, 0.18)
	var warn := _fx(kind, 0, at)
	node.visible = not FX.has(kind)
	node.scale = Vector3(0.2, 1, 0.2)
	node.create_tween().tween_property(node, "scale", Vector3.ONE, arm)
	effects.append({"node": node, "at": at, "radius": radius, "start": _now() + arm, "until": _now() + arm,
			"burst": true, "damage": damage, "hold": hold, "colour": colour, "kind": kind, "warn": warn})


## Arcane: a beam turning about a point, hurting the hero it sweeps over. As long as the rope the game's
## sentry wears (from its middle to its hardpoint 30 units before it).
const ARCANE_REACH := 30.0
const SENTRY_HEIGHT := 2.0
func _beam(at: Vector3, colour: Color, damage: float) -> void:
	var node := _rod(colour, 0.8)
	var core := _orb(at + Vector3(0, 0, 2.0), 1.0, colour)
	node.visible = false
	core.visible = false
	effects.append({"node": node, "extra": [core], "at": at, "start": _now() + 1.2, "until": _now() + 8.0,
			"tick": 0.25, "next": 0.0, "damage": damage, "beam": ARCANE_REACH, "turn": randf() * TAU,
			"speed": 0.9 * (1.0 if randf() < 0.5 else -1.0), "kind": "ArcaneEnchanted",
			"warn": _fx("ArcaneEnchanted", 0, at), "turns": true})


## Frozen Pulse: an orb drifting after the hero, pulsing cold.
func _pulse_orb(at: Vector3, colour: Color, damage: float) -> void:
	var node := _orb(at + Vector3(0, 0, 2.0), 1.3, colour)
	var fx := _fx("FrozenPulse", 1, at)
	node.visible = fx.is_empty()
	_fx_once("FrozenPulse", at, 0.0, FX_LINGER, 0)
	effects.append({"node": node, "at": at, "radius": 5.0, "start": _now() + 0.5, "until": _now() + 8.0,
			"tick": 1.0, "next": 0.0, "damage": damage, "chase": 6.0, "colour": colour, "fx": fx, "pulse": "FrozenPulseWave"})


## Orbiter: three orbs circling the elite, about its focus.
func _orbits(piece: Node3D, colour: Color, damage: float) -> void:
	_fx_on("OrbiterFocus", piece, 8.0)
	for k in 3:
		var node := _orb(piece.position, 1.0, colour)
		var fx := _fx("Orbiter", 1, piece.position)
		node.visible = fx.is_empty()
		effects.append({"node": node, "at": piece.position, "radius": 2.5, "start": _now(), "until": _now() + 8.0,
				"tick": 0.5, "next": 0.0, "damage": damage, "around": piece, "turn": TAU * k / 3.0, "speed": 1.5, "fx": fx})


## Jailer: a ring closes on the hero, then holds it.
func _hold_ring(at: Vector3, colour: Color) -> void:
	var node := _disc(at, 3.0, colour, 0.35)
	var warn := _fx("Jailer", 0, at)
	node.visible = false
	effects.append({"node": node, "at": at, "radius": 3.5, "start": _now() + 0.8, "until": _now() + 0.8,
			"burst": true, "damage": 0.0, "hold": HOLD, "follow_hero": true, "colour": colour, "kind": "Jailer",
			"warn": warn, "linger": HOLD})


## Shielding, Reflects Damage: the game's look about the elite (a bubble where it has none) for `life` s.
func _aura(piece: Node3D, colour: Color, life: float, size: float, kind: String) -> void:
	var r := 3.0 * size
	var node := _orb(piece.position + Vector3(0, 0, 2.5), r, colour, 0.25)
	var fx := _fx_on(kind, piece, life)
	node.visible = fx.is_empty()
	effects.append({"node": node, "at": piece.position, "until": _now() + life, "around": piece, "speed": 0.0,
			"turn": 0.0, "lift": 2.5, "ring": 0.0})


## Fire Chains: a burning line from this champion to the next one of its pack with the affix (the
## game's chain flames along it, the rod where they cannot be drawn).
const CHAIN_FLAMES := [0.2, 0.4, 0.6, 0.8]
func _chain(piece: Node3D) -> void:
	var mates := elites.filter(func(p: Variant) -> bool:
			return p != piece and _alive(p) and has(p, "FireChains") and p.get_meta("pack", -1) == piece.get_meta("pack", -2))
	if mates.is_empty():
		return
	var other: Node3D = mates[0]
	if piece.get_instance_id() > other.get_instance_id():
		return  # each pair once
	for e: Dictionary in effects:
		if e.get("chain") == [piece, other]:
			return
	var node := _rod(COLOURS["FireChains"], 0.5)
	_fx_once("FireChainsStart", piece.position)
	var flames: Array = []
	for f: float in CHAIN_FLAMES:
		flames.append(_fx("FireChains", 1, piece.position.lerp(other.position, f)))
	node.visible = flames.all(func(a: Array) -> bool: return a.is_empty())
	effects.append({"node": node, "chain": [piece, other], "until": INF, "start": _now(), "tick": 0.4, "next": 0.0,
			"damage": _hit() * 0.5 * float(piece.get_meta("damage_scale", 1.0)), "width": 1.5, "flames": flames, "of": "FireChains",
			"fx": flames.reduce(func(all: Array, a: Array) -> Array: return all + a, [])})


func _step_effects(now: float) -> void:
	var hero_ok := _hero_ok()
	var hero: Vector3 = main.walker.position
	var delta := get_process_delta_time()
	for e: Dictionary in effects.duplicate():
		var node: Node3D = e.get("node")
		if not is_instance_valid(node):
			_drop(e)
			continue
		if e.has("chain"):
			var pair: Array = e["chain"]
			if not _alive(pair[0]) or not _alive(pair[1]) or main._flat_distance(pair[0].position, pair[1].position) > 45.0:
				_drop(e)
				continue
			var a: Vector3 = pair[0].position
			var b: Vector3 = pair[1].position
			_place_rod(node, a, b)
			for i in CHAIN_FLAMES.size():
				for n: Variant in e["flames"][i]:
					if is_instance_valid(n):
						(n as Node3D).position = a.lerp(b, CHAIN_FLAMES[i]) + Vector3(0, 0, 2.0)
			if hero_ok and now >= float(e["next"]) and _to_segment(hero, a, b) < float(e["width"]):
				e["next"] = now + float(e["tick"])
				_hurt(float(e["damage"]), String(e.get("of", e.get("kind", ""))))
			continue
		if e.has("around"):
			var by: Node3D = e["around"] if is_instance_valid(e["around"]) else null
			if not _alive(by):
				_drop(e)
				continue
			e["turn"] = float(e["turn"]) + float(e["speed"]) * delta
			var off := Vector3(cos(e["turn"]), sin(e["turn"]), 0) * (10.0 if e.has("radius") else 0.0)
			e["at"] = by.position + off
			node.position = e["at"] + Vector3(0, 0, float(e.get("lift", 2.0)))
		if e.has("chase") and hero_ok and now >= float(e["start"]):
			var to := hero - (e["at"] as Vector3)
			to.z = 0.0
			if to.length() > 0.5:
				e["at"] = _ground((e["at"] as Vector3) + to.normalized() * minf(float(e["chase"]) * delta, to.length()))
			node.position = e["at"] + Vector3(0, 0, 2.0)
		if e.get("follow_hero", false) and hero_ok:
			e["at"] = hero
			node.position = hero + Vector3(0, 0, 0.2)
			for n: Variant in e.get("warn", []):
				if is_instance_valid(n):
					(n as Node3D).position = hero
		for n: Variant in e.get("fx", []):  # the game's look goes where the effect is
			if is_instance_valid(n) and not e.has("chain"):
				(n as Node3D).position = e["at"] + Vector3(0, 0, SENTRY_HEIGHT if e.has("around") or e.has("chase") or e.has("beam") else 0.0)
		if not e.get("armed", false) and now >= float(e.get("start", 0.0)) and not e.get("burst", false):
			e["armed"] = true  # the warning gives way to the effect itself
			_free(e.get("warn", []))
			e["warn"] = []
			if not String(e.get("kind", "")).is_empty():
				# the arcane sentry floats: on the ground half its beam was under it (ours)
				var fx := _fx(String(e["kind"]), 1, (e["at"] as Vector3) + Vector3(0, 0, SENTRY_HEIGHT if e.has("beam") else 0.0))
				e["fx"] = (e.get("fx", []) as Array) + fx
				if not fx.is_empty():
					node.visible = false
		if e.has("beam"):
			e["turn"] = float(e["turn"]) + float(e["speed"]) * delta
			var dir := Vector3(cos(e["turn"]), sin(e["turn"]), 0)
			var a: Vector3 = e["at"]
			var b: Vector3 = a + dir * float(e["beam"])
			_place_rod(node, a, b)
			if (e.get("fx", []) as Array).is_empty() and now >= float(e["start"]):
				node.visible = now >= float(e["start"]) - 0.2
				for n: Variant in e.get("extra", []):
					(n as Node3D).visible = true
			else:
				for n: Variant in e.get("extra", []):
					(n as Node3D).visible = false
				for n: Variant in e.get("fx", []):
					if is_instance_valid(n):
						(n as Node3D).basis = Basis(Vector3(0, 0, 1), float(e["turn"]))  # the sweep turns with the beam
			if hero_ok and now >= float(e["start"]) and now >= float(e["next"]) and _to_segment(hero, a, b) < 1.8 \
					and absf(hero.z - (e["at"] as Vector3).z) < 8.0:
				e["next"] = now + float(e["tick"])
				_hurt(float(e["damage"]), String(e.get("of", e.get("kind", ""))))
		if e.get("burst", false):
			if now < float(e["start"]):
				continue
			if hero_ok and _inside(hero, e):
				if float(e["damage"]) > 0.0:
					_hurt(float(e["damage"]), String(e.get("of", e.get("kind", ""))))
				if float(e.get("hold", 0.0)) > 0.0:  # Frozen freezes, Jailer roots (main.gd control_hero)
					main.control_hero("freeze" if String(e.get("kind", "")) == "Frozen" else "immobilize", float(e["hold"]))
					main.walk_path = PackedVector3Array()
			_free(e.get("warn", []))
			if not _fx_once(String(e.get("kind", "")), e["at"], 0.0, float(e.get("linger", FX_LINGER))):
				_flash(e["at"], e["colour"], float(e["radius"]))
			_drop(e)
			continue
		if now >= float(e["until"]):
			_drop(e)
			continue
		if e.has("damage") and not e.has("beam") and e.has("radius") and now >= float(e["start"]):
			if node is MeshInstance3D and e.has("colour") and not e.has("chase") and not e.has("around"):
				(node.material_override as StandardMaterial3D).albedo_color.a = 0.45  # armed: brighter
			if hero_ok and now >= float(e["next"]) and _inside(hero, e):
				e["next"] = now + float(e["tick"])
				_hurt(float(e["damage"]), String(e.get("of", e.get("kind", ""))))
			if e.has("pulse") and now >= float(e.get("next_pulse", 0.0)):
				e["next_pulse"] = now + float(e["tick"])
				_fx_once(String(e["pulse"]), e["at"], 0.0, 1.5)


func _drop(e: Dictionary) -> void:
	if is_instance_valid(e.get("node")):
		e["node"].queue_free()
	_free(e.get("extra", []))
	_free(e.get("warn", []))
	_free(e.get("fx", []))
	effects.erase(e)


func _inside(hero: Vector3, e: Dictionary) -> bool:
	var at: Vector3 = e["at"]
	return Vector2(hero.x - at.x, hero.y - at.y).length() <= float(e["radius"]) and absf(hero.z - at.z) < 8.0


static func _to_segment(p: Vector3, a: Vector3, b: Vector3) -> float:
	var q := Geometry2D.get_closest_point_to_segment(Vector2(p.x, p.y), Vector2(a.x, a.y), Vector2(b.x, b.y))
	return q.distance_to(Vector2(p.x, p.y))


## The kind of damage of each affix's effect (ours, by the affixes' names), else physical.
const ELEMENTS := {"ArcaneEnchanted": "arcane", "Desecrator": "fire", "Plagued": "poison",
		"PoisonEnchanted": "poison", "Molten": "fire", "Frozen": "cold", "FrozenPulse": "cold", "Mortar": "fire",
		"Thunderstorm": "lightning", "Orbiter": "lightning", "FireChains": "fire", "Electrified": "lightning"}


func _hurt(damage: float, kind := "") -> void:
	main.call("hurt_hero", damage, ELEMENTS.get(kind, "physical"))


## Waller: a row of stones across the hero's way back (behind it, seen from the elite): its squares
## closed to walking a few seconds.
func _wall(piece: Node3D, colour: Color) -> void:
	var map: Object = main.walk_map
	if map == null or map.is_empty():
		return
	var hero: Vector3 = main.walker.position
	var d := hero - piece.position
	d.z = 0.0
	if d.length() < 0.1:
		return
	d = d.normalized()
	var side := Vector3(-d.y, d.x, 0)
	var centre := hero + d * 5.0
	var keys: Array[Vector2i] = []
	var hero_key: Vector2i = map.cell_of(hero)
	for i in range(-4, 5):
		var key: Vector2i = map.cell_of(centre + side * (i * float(map.square)))
		if map.is_open(key) and key != hero_key and not key in keys:
			keys.append(key)
	if keys.is_empty():
		return
	map.set_blocked(keys, true)
	var nodes: Array = []  # the game's bone wall: WALL_PIECES segments along the row
	for k in WALL_PIECES:
		var spot := _ground(centre + side * WALL_SPAN * (k - (WALL_PIECES - 1) * 0.5))
		for n: Node3D in _fx(_wall_kind() if k == 0 else _wall_kind() + "Quiet", 1, spot, atan2(side.y, side.x)):
			n.position.z -= WALL_RISE  # it rises out of the ground
			n.create_tween().tween_property(n, "position:z", spot.z, 0.35)
			nodes.append(n)
	for key: Vector2i in keys if nodes.is_empty() else []:
		var at: Vector3 = map.centre_of(key)
		var stone := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(map.square, map.square, 4.0)
		stone.mesh = mesh
		var m := StandardMaterial3D.new()
		m.albedo_color = colour
		stone.material_override = m
		stone.position = at + Vector3(0, 0, -4.0)
		_parent().add_child(stone)
		stone.create_tween().tween_property(stone, "position", at + Vector3(0, 0, 2.0), 0.3)
		nodes.append(stone)
	walls.append({"keys": keys, "until": _now() + WALL_LIFE, "nodes": nodes})
	if not (main.walk_path as PackedVector3Array).is_empty():  # its way crossed the wall: found again
		var last: Vector3 = main.walk_path[main.walk_path.size() - 1]
		main.walk_path = map.find_path(hero, last)
		if main.walk_path.size() > 0:
			main.walk_path.remove_at(0)


func _unwall(wall: Dictionary) -> void:
	if main.walk_map != null and not main.walk_map.is_empty():
		main.walk_map.set_blocked(wall["keys"], false)
	var ends := 0
	for key: Vector2i in wall["keys"]:
		if main.walk_map != null and main.walk_map.heights.has(key) and ends < WALL_PIECES:
			_fx_once("WallerEnd" if ends == 0 else "WallerEndQuiet", main.walk_map.centre_of(key))
			ends += 1
	for n: Variant in wall["nodes"]:  # it sinks back into the ground
		if is_instance_valid(n) and n is Node3D and (n as Node3D).is_inside_tree():
			var sink := (n as Node3D).create_tween()
			sink.tween_property(n, "position:z", (n as Node3D).position.z - WALL_RISE, 0.4)
			sink.tween_callback((n as Node3D).queue_free)
		elif is_instance_valid(n):
			(n as Node).queue_free()


## Nightmarish: the hero runs from where the fear came, whatever it is told.
func _run_away() -> void:
	main.attack_target = null
	main.use_target = null
	var path: PackedVector3Array = main.walk_path
	if path.is_empty() or path[path.size() - 1].distance_to(fear_to) > 3.0:
		var map: Object = main.walk_map
		if map == null or map.is_empty():
			return
		path = map.find_path(main.walker.position, fear_to)
		if path.size() > 0:
			path.remove_at(0)
		if path.is_empty():
			feared_until = 0.0
		main.walk_path = path


# --- what main.gd calls ----------------------------------------------------------------------

## A blow (`damage`) on an elite: what reaches it after its affixes (0 under a shield, halved from
## afar under Missile Dampening, shared out by Health Link), and what they do back. `by_hero` is the
## hero's own blow (a companion's is not reflected or sparked at).
func hurt(piece: Node3D, damage: float, by_hero: bool) -> float:
	var keys := keys_of(piece)
	if keys.is_empty() or guard:
		return damage
	var now := _now()
	if now < float(piece.get_meta("shield_until", 0.0)):
		return 0.0
	if by_hero and _hero_ok():
		var far: float = main._flat_distance(piece.position, main.walker.position)
		if "Missile Dampening" in keys and far > FAR_BLOW and not bool(main.payload_flags.get("raw", false)):
			damage *= 0.5
		if now < float(piece.get_meta("reflect_until", 0.0)):
			_hurt(minf(damage * REFLECT_SHARE, _hit() * 2.0))
			_fx_on("Reflected", main.walker, 1.0)
		if "Electrified" in keys and randf() < SPARK_CHANCE and far < 20.0:
			if not _fx_once("Electrified", main.walker.position, 0.0, 1.0):
				_flash(main.walker.position, COLOURS["Electrified"], 1.5)
			_hurt(_hit() * 0.6 * float(piece.get_meta("damage_scale", 1.0)), "Electrified")
	if "Illusionist" in keys and not piece.get_meta("split", false) and not _clones_on_timer(piece):
		var top: float = main._life_top(piece)
		if float(piece.get_meta("life", top)) - damage < top * 0.5:
			piece.set_meta("split", true)
			_illusions(piece)
	if "Health Link" in keys:
		var mates := elites.filter(func(p: Variant) -> bool:
				return p != piece and _alive(p) and has(p, "Health Link") and p.get_meta("pack", -1) == piece.get_meta("pack", -2))
		if not mates.is_empty():
			var share := damage / (mates.size() + 1)
			guard = true
			for p: Node3D in mates:
				main._hurt_foe(p, share)
				if _alive(p):
					_fx_on("Health Link", p, 1.0)
			guard = false
			return share
	return damage


## The affixes' damage unit: a monster's blow at its level (main.gd monster_hit), else HIT.
func _hit() -> float:
	return float(main.call("monster_hit")) if main != null and main.has_method("monster_hit") else HIT


## The champion brain's timers (braki2 355), from its affix formulas' attributes (main.gd meta
## "affix_attributes"): the clone timer (Champion_Clone_Time_Min / Delta_In_Seconds above 0): first at
## min + random delta seconds, then again each time it comes: it uses the Champion Clone power
## (ChampionClone, found by its name: the global SNO list not read) when its script runs here, else our
## copies (_illusions); nothing else that update. The ghostly timer (Champion_Ghostly_Inactive_Time_Min
## above 0): it turns ghostly (every blow dodged: main.gd hurt_foe, meta "ghostly") and back, for
## random(active min, delta) seconds while not ghostly and random(inactive min, delta) while ghostly.
## Returns whether it cloned.
const CLONE_POWER := "Power\\ChampionClone.pow"


const CLONES_MOST := 4  # live copies of one champion at once (ours)


## Whether its affix attributes give it a clone or ghostly timer (registered for them alone too).
static func _timed_champion(piece: Node3D) -> bool:
	var a: Dictionary = piece.get_meta("affix_attributes", {})
	return float(a.get("Champion_Clone_Time_Min_In_Seconds", 0.0)) > 0.0 \
			or float(a.get("Champion_Ghostly_Inactive_Time_Min_In_Seconds", 0.0)) > 0.0


func _clones_on_timer(piece: Node3D) -> bool:
	var a: Dictionary = piece.get_meta("affix_attributes", {})
	return float(a.get("Champion_Clone_Time_Min_In_Seconds", 0.0)) > 0.0


func _champion_timers(piece: Node3D, now: float) -> bool:
	var a: Dictionary = piece.get_meta("affix_attributes", {})
	if a.is_empty() or piece.get_meta("illusion", false):
		return false
	var ghost_min := float(a.get("Champion_Ghostly_Inactive_Time_Min_In_Seconds", 0.0))
	if ghost_min > 0.0:
		if not piece.has_meta("ghostly_next"):
			piece.set_meta("ghostly_next", now + _span(a, "Champion_Ghostly_Active_Time"))
		elif now >= float(piece.get_meta("ghostly_next")):
			var ghostly: bool = not bool(piece.get_meta("ghostly", false))
			piece.set_meta("ghostly", ghostly)
			piece.set_meta("ghostly_next", now + _span(a, "Champion_Ghostly_Inactive_Time" if ghostly else "Champion_Ghostly_Active_Time"))
			if ghostly:
				_fx_on("Illusionist", piece, float(piece.get_meta("ghostly_next")) - now)
	if not _clones_on_timer(piece):
		return false
	if not piece.has_meta("clone_next"):
		piece.set_meta("clone_next", now + _span(a, "Champion_Clone_Time"))
		return false
	if now < float(piece.get_meta("clone_next")):
		return false
	piece.set_meta("clone_next", now + _span(a, "Champion_Clone_Time"))
	var copies := 0
	for w: Dictionary in main.wanderers:
		var c: Variant = w["piece"]
		if is_instance_valid(c) and not (c as Node3D).get_meta("dead", false) and (c as Node3D).has_meta("illusion_of") \
				and is_same((c as Node3D).get_meta("illusion_of"), piece):
			copies += 1
	if copies >= CLONES_MOST:
		return false
	var ps: Node = main.power_scripts
	if ps != null and bool(ps.call("runs", CLONE_POWER)):
		ps.call("cast_by", CLONE_POWER, piece, null, piece.position)
	else:
		_illusions(piece)
	return true


## Min + random delta seconds of an attribute pair (`stem` + "_Min_In_Seconds" / "_Delta_In_Seconds").
static func _span(a: Dictionary, stem: String) -> float:
	return maxf(float(a.get(stem + "_Min_In_Seconds", 0.0)) + randf() * float(a.get(stem + "_Delta_In_Seconds", 0.0)), 0.5)


## Illusionist: weak copies of the elite climb out beside it; they hunt, and give nothing when killed.
func _illusions(piece: Node3D) -> void:
	for k in ILLUSIONS:
		var at := _near(piece.position, 5.0)
		var copy: Node3D = main.spawn_monster(String(piece.get_meta("actor", "")), at, false)
		if copy == null:
			continue
		main.takes_side(copy, piece)
		copy.set_meta("illusion", true)
		copy.set_meta("illusion_of", piece)
		copy.set_meta("life_scale", 0.2)
		copy.set_meta("damage_scale", 0.3)
		copy.set_meta("elite_name", main.call("_creature_name", piece))
		for w: Dictionary in main.wanderers:
			if w["piece"] == copy:
				w["hunting"] = true
				w["hero_on"] = true
		if _fx_on("Illusionist", copy, INF).is_empty():  # a ghostly glow on it while it lasts
			_flash(at, COLOURS["ArcaneEnchanted"], 2.0)


## An elite's blow landed on the hero: Knockback pushes it, Nightmarish may frighten it.
func landed(piece: Node3D) -> void:
	var keys := keys_of(piece)
	if keys.is_empty() or not _hero_ok():
		return
	var d: Vector3 = main.walker.position - piece.position
	d.z = 0.0
	if d.length() < 0.01:
		d = Vector3(1, 0, 0)
	d = d.normalized()
	if "Knockback" in keys:  # PUSH as its magnitude, after the hero's row and resistance (main.gd control_hero)
		var far: float = main.control_hero("knockback", 0.0, PUSH)
		if far > 0.0:
			_put_hero(main.walker.position + d * far)
	if "Nightmarish" in keys and randf() < FEAR_CHANCE:
		var seconds: float = main.control_hero("fear", FEAR, 0.0, piece.position)
		if seconds > 0.0:
			main._status("the hero is terrified")
			_fx_on("Nightmarish", main.walker, seconds)


## A fear on the hero (main.gd control_hero) for `seconds`: it runs 25 units away from `from`.
func frighten(from: Vector3, seconds: float) -> void:
	if not _hero_ok():
		return
	var d: Vector3 = main.walker.position - from
	d.z = 0.0
	d = d.normalized() if d.length() > 0.01 else Vector3(1, 0, 0)
	feared_until = maxf(feared_until, _now() + seconds)
	fear_to = _ground(main.walker.position + d * 25.0)


## A knockback on the hero (main.gd control_hero gave the distance `far`): pushed away from `from`.
func push_hero(from: Vector3, far: float) -> void:
	if not _hero_ok():
		return
	var d: Vector3 = main.walker.position - from
	d.z = 0.0
	d = d.normalized() if d.length() > 0.01 else Vector3(1, 0, 0)
	_put_hero(main.walker.position + d * far)


## A monster died: Molten bursts where it fell; Avenger's pack mates grow stronger.
func died(piece: Node3D) -> void:
	var keys := keys_of(piece)
	if "Molten" in keys:
		_burst(piece.position, 8.0, COLOURS["Molten"], 2.0, _hit() * 3.0 * float(piece.get_meta("damage_scale", 1.0)), 0.0,
				"MoltenDeath")
	if not piece.has_meta("pack"):
		return
	for p: Variant in elites:
		if p != piece and _alive(p) and has(p, "Avenger") and p.get_meta("pack", -1) == piece.get_meta("pack", -2):
			p.set_meta("damage_scale", float(p.get_meta("damage_scale", 1.0)) * AVENGE)
			p.scale *= 1.1
			if _fx_on("Avenger", p, INF).is_empty():  # its glow stays on it
				_flash(p.position, Color(1.0, 0.2, 0.2), 3.0)
