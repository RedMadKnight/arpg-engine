extends RefCounted
## The game's globals (Globals\globals.glo, Switch layout, at d3sno stage 43's places): the
## GlobalDefinition record at 0x10 and its server data (the pair at record 0x18), named fields read.
## {} when the file is missing or not the Switch layout.

const PATH := "Globals\\globals.glo"
const HEADER := 0x10
const SERVER_PAIR := 0x18  # ptServerData: offset, size
const SERVER_SIZE := 896
const START_NAMES_PAIR := 48  # the starting locations' names: offset, size (records of a number and char[64])
const START_NAME_STRIDE := 68
const DIFFICULTY_PARAMS := 6
const DIFFICULTY_STRIDE := 52
const LEGENDARY_MULTIPLIERS := 17  # by difficulty: Normal, Hard, Expert, Master, Torment I to XIII

## GlobalDefinition: name -> [offset, is a float]
const DEFINITION := {
	"sell_price_percent": [56, true], "repair_cost": [80, true], "repair_cost_high_level": [84, true],
	"stash_slots_cost": [128, false], "stash_tab_cost_0": [132, false], "stash_tab_cost_1": [136, false],
	"stash_tab_cost_2": [140, false], "stash_tab_cost_3": [144, false], "stash_tab_cost_4": [148, false],
	"durability_scale": [88, false], "items_damaged_threshold": [92, true],
	"enchant_crafted_cost_scalar": [96, true], "minimap_reveal_radius": [104, true],
	"monster_crit_damage": [120, true],
	# nMaximumAttackersPerPlayer, nMaximumLargeAttackersPerPlayer (braki2 252)
	"max_attackers": [832, false], "max_large_attackers": [836, false], "player_crit_damage": [124, true],
	"health_potion_heal_percent": [496, true], "rest_xp_bonus_percent": [516, true],
	"rest_xp_grant_percent": [520, true], "rest_xp_cap": [524, true],
	"loot_run_xp_percent": [528, true], "tiered_loot_run_xp_percent": [532, true],
	"tiered_loot_run_death_delay": [536, true], "tiered_loot_run_death_delay_max": [540, true],
	"player_error_cooldown": [408, true],  # flPlayerErrorCooldownTime: between two of the hero's "I cannot"
	"hireling_bonus_ratio": [100, true],  # flHirelingDiminishedBonusRatio: of a follower's finds and experience
	"paragon_reset_cost": [868, false],  # nParagonCategoryResetCost
	"corpse_revival_delay": [504, true], "corpse_charges_max": [508, false],
	# the kill streak (Massacre): its timers, the least count solo and the experience bonus of each tier
	"massacre_starting_timer": [904, true], "massacre_timer_coop": [908, true], "massacre_timer_ranged": [912, true],
	"massacre_timer_melee": [916, true], "massacre_min_solo": [920, false], "massacre_min_coop": [924, false],
	"massacre_xp_bonus_0": [928, true], "massacre_xp_bonus_1": [932, true], "massacre_xp_bonus_2": [936, true],
	"massacre_xp_bonus_3": [940, true], "massacre_xp_bonus_4": [944, true], "massacre_xp_bonus_5": [948, true],
	"massacre_xp_bonus_6": [952, true], "massacre_xp_bonus_7": [956, true], "massacre_xp_bonus_8": [960, true],
	"massacre_xp_bonus_9": [964, true],
	# trash to gold, the gold piles' scalar and the label drops' class targeting (flGreyToGoldConversion
	# Chance, flGoldReductionScalar, flTargetedClassItemChance)
	"grey_to_gold_chance": [856, true], "gold_reduction_scalar": [860, true],
	"targeted_class_item_chance": [864, true],
	# the console evade roll: the right stick's push threshold and the backwards roll's angle in degrees
	# (flControllerEvadeZone, flEvadeBackAngle; d3sno f62_layouts, switch: 0.35 and 45 in the data)
	"controller_evade_zone": [740, true], "evade_back_angle": [852, true],
	# a pad button held this long (ms) is held: the reticle, the max range (holdTime; 135 in the data)
	"hold_time": [784, false],
	# the left stick and the pad's target search (braki2 196; d3sno f62_layouts, switch)
	"controller_dead_zone": [724, true], "controller_move_facing_zone": [728, true],
	"controller_min_move_speed": [732, true], "controller_max_move_threshold": [736, true],
	"controller_rebound_detection_zone": [744, true], "controller_rebound_duration": [748, false],
	"controller_rebound_dead_zone": [752, true], "controller_normal_turn_speed": [816, true],
	"controller_fast_turn_speed": [820, true], "controller_fast_turn_threshold": [824, true],
	"controller_persistence_angle": [828, true],
	"target_search_near_width": [696, true], "target_search_angle": [700, true], "target_search_range": [704, true],
	"target_wreck_range": [708, true], "target_wreck_height": [712, true], "target_sticky_angle": [720, true],
	"target_close_range": [756, true], "target_close_angle": [760, true], "target_angle_growth": [764, true],
	"target_max_grow": [772, false], "target_second_range": [788, true], "target_second_angle": [792, true],
	"target_second_near_width": [796, true],
}
## GlobalServerData: name -> [offset, is a float]
const SERVER := {
	"monster_gethit_health_percent": [344, true],  # Monster GetHit Health Percent (braki2 352)
	"chill_magnitude": [348, true], "chill_duration": [352, true], "chill_magnitude_player": [356, true],
	"chill_duration_player": [360, true], "bleed_duration": [364, true], "hit_chance": [372, true],
	"durability_loss_frequency": [380, true], "player_resurrection_timer": [384, true],
	"hireling_resurrection_timer": [388, true], "player_ghost_duration": [392, true],
	"follower_globe_bonus": [444, true],  # a health globe's bonus percent for a follower (braki2 141)
	"health_globe_drop_distance": [448, true], "health_shrine_convert_chance": [456, true],
	"skill_swap_time": [676, true],  # arSkillSwapCoolupTime's first of two (1 s both)
	"base_gold_pickup_radius": [684, true], "vacuum_pickup_radius": [688, true], "cooldown_minimum": [696, true],
	# flAttackSpeedItemPercentCap (a percent) and flMovementScalarCap (d3sno f62_layouts, switch)
	"attack_speed_item_cap": [692, true], "movement_scalar_cap": [712, true],
	"minutes_to_reroll_vendor": [604, false], "base_globe_drop_chance": [608, true],
	"spender_globe_drop_chance": [612, true], "special_monster_globe_drop_chance": [616, true],
	"overkill_globe_drop_chance": [620, true], "global_elite_density": [760, true],
	# the XP density spawn budget's range (flGlobalMonsterXPDensityMin, Max; d3sno f62_layouts, switch; braki2 131)
	"monster_xp_density_min": [752, true], "monster_xp_density_max": [756, true],
	"loot_run_champion_globes": [728, false], "loot_run_rare_globes": [732, false],
	"loot_run_goblin_globes": [736, false], "loot_run_globe_xp_scalar": [740, true],
	"loot_run_globe_radius": [744, true], "loot_run_globe_radius_delta": [748, true],
	"primal_ancient_chance": [816, true], "crafter_ancient_chance": [820, true],
	"primal_rift_level": [824, false],
	"player_base_resurrection_delay": [396, true],  # flPlayerBaseResurrectionDelay
	"min_monster_level_shrine_globe": [460, false],  # nMinMonsterLevelForShrineGlobe
	# the legendary pity timer: the hours before it starts and its chance per hour after (just before
	# the legendary chance multipliers at 512; 1.0 and 0.3 in the Switch data)
	"unlucky_min_hours": [504, true], "unlucky_chance_per_hour": [508, true],
	# smart loot: the targeted legendary chance's base, its increment and the increment's random extra
	# (whole percents; nTargetedLegendaryDropChanceBase / Increment / IncrementDelta)
	"targeted_legendary_base": [468, false], "targeted_legendary_increment": [472, false],
	"targeted_legendary_delta": [476, false],
	# d3sno x360_struct_fields GlobalServerData (Switch offsets)
	"callout_delay_after_conversation": [424, false], "act_transition_time": [428, false],
	"multiplayer_quest_xp_multiplier": [440, true], "hireling_core_attribute_multiplier": [464, true],
	# Adventure Mode's bounties per act (nOpenWorldBounties...): the total and each kind's minimum and delta
	"bounties_total_min": [836, false], "bounties_total_delta": [840, false],
	"bounties_kill_boss_min": [844, false], "bounties_kill_boss_delta": [848, false],
	"bounties_clear_dungeon_min": [852, false], "bounties_clear_dungeon_delta": [856, false],
	"bounties_event_min": [860, false], "bounties_event_delta": [864, false],
	"bounties_kill_unique_min": [868, false], "bounties_kill_unique_delta": [872, false],
	"bounties_camps_min": [876, false], "bounties_camps_delta": [880, false],
}
const ANCIENT_CHANCES := 13  # arAncientLegendaryChance at 764: 2% rising to 10% (by difficulty, our reading)


static func read(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() < HEADER + 1016 or bytes.decode_u32(0) != 0xDEADBEEF:
		return {}
	var out := {}
	for k: String in DEFINITION:
		out[k] = _value(bytes, HEADER + int(DEFINITION[k][0]), bool(DEFINITION[k][1]))
	out["start_names"] = _start_names(bytes)
	var at := HEADER + bytes.decode_s32(HEADER + SERVER_PAIR)
	if bytes.decode_s32(HEADER + SERVER_PAIR + 4) != SERVER_SIZE or at + SERVER_SIZE > bytes.size():
		return out
	for k: String in SERVER:
		out[k] = _value(bytes, at + int(SERVER[k][0]), bool(SERVER[k][1]))
	var params: Array = []
	for d in DIFFICULTY_PARAMS:
		var p := at + 32 + DIFFICULTY_STRIDE * d
		# and the trash items' chances to turn to gold, white, magic and rare (flTrashItemConvertChance*)
		# (the monsters' cool-down scales: initial at +16, attack at +20, closing at +24)
		params.append({"elite_hp": bytes.decode_float(p + 32), "unique_boss_hp": bytes.decode_float(p + 36),
				"trash_white": bytes.decode_float(p + 40), "trash_magic": bytes.decode_float(p + 44),
				"trash_rare": bytes.decode_float(p + 48),
				"initial_cooldown_scale": bytes.decode_float(p + 16), "attack_cooldown_scale": bytes.decode_float(p + 20),
				"closing_cooldown_scale": bytes.decode_float(p + 24)})
	out["difficulty_params"] = params
	var legendary: Array = []
	for d in LEGENDARY_MULTIPLIERS:
		legendary.append(bytes.decode_float(at + 512 + 4 * d))
	out["legendary_multipliers"] = legendary
	var ancient: Array = []
	for i in ANCIENT_CHANCES:
		ancient.append(bytes.decode_float(at + 764 + 4 * i))
	out["ancient_chances"] = ancient
	return out


## The starting locations by name (lower case): the number a start marker bears as its Entrance Name.
static func _start_names(bytes: PackedByteArray) -> Dictionary:
	var at := HEADER + bytes.decode_s32(HEADER + START_NAMES_PAIR)
	var size := bytes.decode_s32(HEADER + START_NAMES_PAIR + 4)
	var out := {}
	if size <= 0 or size % START_NAME_STRIDE != 0 or at < HEADER or at + size > bytes.size():
		return out
	for i in size / START_NAME_STRIDE:
		var rec := at + START_NAME_STRIDE * i
		var name := bytes.slice(rec + 4, rec + START_NAME_STRIDE).get_string_from_ascii().to_lower()
		if not name.is_empty():
			out[name] = bytes.decode_s32(rec)
	return out


static func _value(bytes: PackedByteArray, at: int, is_float: bool) -> Variant:
	return bytes.decode_float(at) if is_float else bytes.decode_s32(at)


## A difficulty's row of a by-difficulty list, the last for a higher one; `fallback` for none.
static func by_difficulty(list: Array, difficulty: int, fallback: Variant) -> Variant:
	if list.is_empty():
		return fallback
	return list[clampi(difficulty, 0, list.size() - 1)]


## The difficulty tuning row (tDifficultyParams) a game uses: the handicap level's own row for Normal,
## Hard and Expert (0..2); Master and every Torment (3 and up) row 3, the old Inferno slot (rows 4 and 5,
## X1 and Dynamic, are never chosen); `tiered_rift` (a greater rift monster's elite and unique-and-boss
## HP scalars) row 3 whatever the difficulty. {} when the row is missing.
const DIFFICULTY_ROW_TOP := 3
static func difficulty_params(params: Array, handicap: int, tiered_rift := false) -> Dictionary:
	var row: int = DIFFICULTY_ROW_TOP if tiered_rift else clampi(handicap, 0, DIFFICULTY_ROW_TOP)
	if row >= params.size() or not params[row] is Dictionary:
		return {}
	return params[row]
