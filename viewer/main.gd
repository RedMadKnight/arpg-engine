extends Node3D
## Model viewer (milestone M1): pick an actor or a mesh from a d3sno export folder, see it with
## its textures, and play each animation of its animation set.
##
## Command line (after "--"):
##   --export=DIR      the export folder to open (else the last one used)
##   --actor=HANDLE    show this actor          --mesh=HANDLE   show this mesh
##   --anim=N          play the N-th animation of the list (0 = first)
##   --time=SECONDS    stop the animation at this time
##   --parts=0,3,7     show only these parts (mesh nodes, in file order)
##   --look=N          the N-th look of the appearance (d3sno 0.29 exports)
##   --slots=2:5,9:3   armour component per body slot (d3sno 0.29 exports); hair:1 for the hair style
##   --texture=NAME    read this .tex straight from the game folder (native module) and show it
##   --app=NAME        read this .app straight from the game folder (native module) and show it
##   --screenshot=PNG  save one frame to this file and quit
##   --view=YAW,PITCH,ZOOM,HEIGHT   camera angles (radians), distance as a fraction of the framed
##                     one, look-at height as a fraction of the model's
##   --game=DIR --d3sno=DIR --build=switch   the game folder, d3sno's folder and the build (remembered)
##   --load-list=1     list the game folder's actors (as the Load actor list button)
##   --attach=hp_helm:NAME[,hp_shield:NAME]   export these game actors (when needed) and attach them
##   --native-actor=NAME   show this actor read straight from the game folder (with --attach: attach
##                         actors read the same way)
##   --no-start-screen     go straight into the world, without the start screen
##   --native-world=NAME   lay out this world (.wrl) read straight from the game folder: its scenes and
##                         the actors of its markers, under the isometric camera
##   --fetch=NAME      export this actor of the game folder into the open export folder and show it
##   --render-scale=S  draw the 3D view at S of the window's size, sharpened back up by FSR (default
##                     0.75; 1 draws it at full size)

const SETTINGS := "user://viewer.cfg"
## The 3D view drawn at three quarters of the window and sharpened back up (FSR 1): on an integrated
## GPU (Intel UHD 620) the town went from 26 to 36 frames a second with little visible change; the
## panels and text are 2D and stay sharp.
const RENDER_SCALE := 0.75

var index: ExportIndex
var catalog: AnimCatalog
var camera: OrbitCamera
var holder: Node3D
var model: Node3D            # the loaded mesh scene
var skeleton: Skeleton3D
var player: AnimationPlayer
var anim_items: Array = []
var shown: Array = []        # the list's [group, handle] rows

var export_label: Label
var mode_button: OptionButton
var filter_edit: LineEdit
var item_list: ItemList
var info_label: Label
var anim_list: ItemList
var parts_tree: Tree
var outfit := Outfit.new()
var part_nodes: Array = []   # MeshInstance3D per outfit part (null when the scene has none)
var outfit_box: VBoxContainer
var world_box: VBoxContainer    # the marker check boxes of a world
var light_infos: Dictionary = {}  # .lit name -> D3Game.light_info
var walk_map: WalkMap           # the walkable ground of the world shown, or null
var physics: Physics            # what the game leaves to its physics (falls, breaks)
var world_anims := {}           # "appearance|animation" -> AnimationLibrary bound to that mesh (null: none)
var world_players: Array[AnimationPlayer] = []  # the animated actors of the world shown
var world_bound := {}           # "appearance|animation" -> Animation bound to that mesh (null: none)
var wanderers: Array = []       # [{piece, player, home, path, rest, area, scale, wander_at}] (see _step_wanderers)
const WANDER_SPEED := 7.0       # game units per second when the walk names no speed (our own choice)
const ACTOR_MONSTER := 1        # eType values (d3sno actor_kind)
const BODY_RADIUS := 1.1        # game units: two characters keep twice this apart (our own choice)
const BLEND_TIME := 0.25        # seconds of cross-fade between standing and walking
var bodies := {}                # Vector2i square -> [Node3D] characters standing or walking there
var world_actors: Array[Node3D] = []  # the placed actors with a skeleton, which a click can pick
var get_hit_anims := {}  # "actor|tag" -> its animation for that tag ("" when it has none)
var blockers: Array[Dictionary] = []  # objects that stand on the walkable ground: {piece, box, keys}
var picked: Node3D = null       # the actor picked in the location, whose animations the list shows
const PICK_PIXELS := 24.0       # how near (on screen) to an actor's feet-to-head line a click picks it
var body_square := {}           # Node3D -> its square in `bodies`
const ACTOR_CRITTER := 6
const ACTOR_AXE_SYMBOL := 9     # a designer's symbol (path ends and the like), not drawn in the game
const ACTOR_SERVER_PROP := 4    # ACTORTYPE_SERVER_PROP (d3sno): a prop the server keeps (bushes, carts)
## Server props the game does not draw (our reading): the editor's markers and collision helpers, by
## appearance (MarkerLocation's arrow disc, the conductor's marker, the test cylinder of invisible
## collision; the no-spawn zones wear the chicken) and by name (invisible walls).
const HIDDEN_SERVER_APPS := ["MarkerLocation", "ConductorMarker", "pCylinder1_PT_test", "Chicken"]
const PORTAL_GIZMOS := [2, 12]        # Portal, HearthPortal (d3sno gActorGizmoNames)
const GIZMO_TOWN_PORTAL := 11          # a town portal the story opens (Adria's in the sewers): to the act's town
const BossLib := preload("res://viewer/boss_encounters.gd")
const MESSAGE_HILIGHT := 1001         # an actor's events when under the pointer (a portal's brighter sparks)
## Spawner, Trigger, Checkpoint, Portal Destination (a start location), Save Point (d3sno
## gActorGizmoNames): their meshes are the editor's helpers (pink.tex rings, coloured volumes, a grey
## grid figure, red crayon rings), not drawn in the game (our reading of those textures).
const DESIGNER_GIZMOS := [28, 44, 7, 20, 68]


## An actor the game does not draw: a designer's symbol, a server prop that is only a marker or a
## collision helper (HIDDEN_SERVER_APPS, "invis" in its name), or a gizmo that only spawns or triggers
## (its mesh a pink ring or a coloured volume, our reading of their textures). Other server props are
## drawn: New Tristram's corpse wagon, its blocking cart, bushes, the triage tents.
static func _designer_only(info: Dictionary, actor := "") -> bool:
	var kind := int(info.get("type", 0))
	if kind == ACTOR_SERVER_PROP:
		var app := String(info.get("appearance", "")).get_file().get_basename()
		return app.is_empty() or app in HIDDEN_SERVER_APPS or actor.get_file().containsn("invis")
	return kind == ACTOR_AXE_SYMBOL or (kind == ACTOR_GIZMO and int(info.get("gizmo_type", -1)) in DESIGNER_GIZMOS)
var players_checked := 0.0      # seconds since the near players were last chosen
## Anim set tags (d3sno data/cov_tags.tsv): what an actor in a location plays standing, and walking.
const TAG_NEUTRAL := 0x11000
const TAG_UNALERT_NEUTRAL := 0x11150
## A spawned monster's way in, the first it has (d3sno's names): Spawn From Ground, Spawn From
## Ground 2, Spawn 1, Climbing Spawn.
const SPAWN_TAGS := [0x47100, 0x47108, 0x64800, 0x47200]
const TAG_SPAWN_FIRST := 0x64800  # Spawn 1 .. Spawn 10
const TAG_SPAWN_LAST := 0x64845
const TAG_GETTING_SUMMONED := 0x111d1
## An actor's walk: Town Walk, else Walk, else Run, else Sprint (0x11084: the crawling zombies move
## only so; d3sno's tag names, the order ours).
const MOVING_TAGS := [TAG_TOWN_WALK, TAG_WALK, TAG_RUN, 0x11084]
## An actor's standing animation: Neutral, else Unalert Neutral, else Emote Idle (0x64208), else
## Talk 1 (0x111b0), else Gizmo State 1 (0x11210), else Job (0x11160): New Tristram's grave digger
## and the duelling NPC have only Emote Idle and Talk, the craftsmen's stations (forge, anvil, the
## jeweller's and the mystic's tables, Kanai's cube) only gizmo states, the town's sleeping zombies
## (Zombie_A) only their Job (d3sno's tag names; the order is ours).
const STANDING_TAGS := [TAG_NEUTRAL, TAG_UNALERT_NEUTRAL, 0x64208, 0x111b0, 0x11210, 0x11160]
const TAG_WALK := 0x11070
const TAG_TOWN_WALK := 0x11080
const TAG_RUN := 0x11060
const TAG_ATTACK := 0x11090  # Normal Attack 1 (TAG_ACTOR_ANIMATION_NORMAL_ATTACK_01)
const TAG_GET_HIT := 0x11020  # Get Hit (TAG_ACTOR_ANIMATION_GETHIT)
const TAG_DEATH := 0x11010    # Death 1
const TAG_DEAD := 0x11050     # Dead 1: the pose lying on the ground after Death 1
## A death in the game data is often one frame (the pose on the ground: the game lets physics drop
## the body there). Ours: the body cross-fades into it over DEATH_FALL seconds; a corpse then lives
## as its actor's tags say (_corpse_life, braki 66) and fades (alpha) away. Remains of broken things
## sink SINK_DEPTH game units into the ground over SINK_TIME.
const DEATH_FALL := 0.7
const BODY_REST := 0.3  # game units from the ground to a lying body's lowest bone (our choice)
const SINK_TIME := 2.0
const SINK_DEPTH := 6.0
## Combat (milestone 6, begun). A monster's life is the game's: the monster levels table's health
## minimum at its level (GameBalance\MonsterLevels.gam, d3sno balance) times its GBA_HITPOINTS slot
## (the .mon's attribute modifier 4). Every monster is at the hero's level (monster_level; the
## worlds' own levels are not read), the hero's damage (WEAPON_DAMAGE a swing, SKILL_SCALE times it for a skill). Who
## is a foe goes by teams (_foe, _team_of); the monster types Ally, Team and Helper (6 to 8: the
## townsfolk, vendors, followers) without a DefaultTeam are not foes, nor actors without a monster file.
const FRIENDLY_TYPES := [6, 7, 8]
const WEAPON_DAMAGE := Vector2(2.0, 3.0)
const SKILL_SCALE := 2.0
var monster_specs := {}       # actor -> [fighter type, life maximum, idle radius, combat radius, flags, modifiers, experience, abandon time, LOS, warn radius, flee chance, flee cooldown, its random extra, default team, has a monster file]
## Foes fight back. When the hero comes within a foe's awareness (_hunts: the .mon's radii, abandon
## time and line of sight) or hits it, the foe hunts: it walks after the hero (CHASE times its wandering pace) and, within
## its power's reach (_attack_reach), uses it at the pace its .mon gives (_step_hunter); at the contact moment
## the hero, if still in reach, loses MONSTER_DAMAGE life. Ours: MONSTER_REACH (a power with no Attack Radius), pace and damage,
## the hero's life regenerating LIFE_REGEN of its maximum a second after
## REGEN_AFTER seconds unhurt, and at 0 the hero's Death 1 and the death window's revives (_hero_dies).
const MONSTER_REACH := 6.5
const CHASE := 1.5
const MONSTER_DAMAGE := Vector2(3.0, 6.0)
const COMBAT_RADIUS_UNSET := 20.0  # a combat radius of 0 reads as this (at least the idle radius)
const LIFE_REGEN := 0.02
const REGEN_AFTER := 5.0
const RESPAWN_AFTER := 4.0  # how long a Hardcore hero lies dead before Select Hero (ours)
const TAG_RESURRECTION := 0x11390  # Resurrection: the hero rises (the heroes' sets have none: its fall backwards)
## A hero's fall by the kind of the blow that killed it (anim tags Death - Fire 0x12010, ...)
const DEATH_BY_KIND := {"fire": 0x12010, "lightning": 0x12020, "arcane": 0x12030, "poison": 0x12040,
		"cold": 0x12120, "holy": 0x12140}
var last_hurt_kind := "physical"
var hero_fall: StringName = &""  # the fall played at its death
const GHOST_SEEN := 0.45           # how much of the hero shows while a ghost (ours)
var hero_ghost_until := 0.0        # after rising, a ghost until then (_now): not hurt, not noticed
var hero_chill_until := 0.0  # a cold blow's chill on the hero ends then (_now)
var blow_spends := false     # the hero's last blow was a skill that costs (a spender: globe chance)
var globe_cast := -1          # the power use that last dropped a health globe
var blow_primary := false    # the hero's last blow was a swing or a primary skill (legendary gem 013)
var hero_dead := false
var hero_spawn := Vector3.ZERO
var last_hurt := -100.0
var monster_health := PackedFloat32Array()  # per level from 1
var monster_damage := PackedFloat32Array()  # per level from 1: a blow's least (Dmg)
var monster_damage_delta := PackedFloat32Array()  # its spread (DmgDelta)
var monster_rows: Array = []  # per level from 1: the row's 60 columns (column k at +4k; _level_column)
var monster_health_delta := PackedFloat32Array()  # per level from 1: the life's spread (HPDelta, row 0x18), when read
var monster_console_health := PackedFloat32Array()  # per level from 1: the console health scalar (Switch: live)
var monster_console_damage := PackedFloat32Array()  # per level from 1: the console damage scalar
## The difficulty (GameBalance\HandicapLevels.gam, type 28: per level the monsters' health and damage
## scalars, and gold find and experience bonus, not used yet). Their names are ours, as the game shows
## them (the table has none); the first, Normal, at first.
var handicaps: Array = []     # [{health, damage, magic_find, gold_find, xp_bonus}]
var difficulty := 0:
	set(v):
		difficulty = v
		if loot != null:
			loot.set("difficulty", v)  # the legendary chance's multiplier (globals)
const DIFFICULTY_NAMES := ["Normal", "Hard", "Expert", "Master", "Torment I", "Torment II", "Torment III",
		"Torment IV", "Torment V", "Torment VI", "Torment VII", "Torment VIII", "Torment IX", "Torment X",
		"Torment XI", "Torment XII", "Torment XIII", "Torment XIV", "Torment XV", "Torment XVI"]


## Which difficulties a hero may choose (the game's fixed table, not in HandicapLevels.gam): from
## Torment VII (DIFFICULTY_GATED) up the hero must be at the top level; the public game's highest solo
## greater rift is not asked (one player: a private game). Below it every difficulty is open (Switch
## 2.7.7; the PS4 1.47 build had level gates of its own there). In a running game the pick differs from
## the difficulty the game started with (game_difficulty) by at most one step, and a Hardcore hero is
## not offered a lower one. The difficulty the hero plays now always stays open (menus.gd): a hero
## saved at a difficulty it would not reach now keeps it, only the change is limited.
const DIFFICULTY_GATED := 10  # Torment VII
var game_difficulty := 0      # the difficulty the running game started with


func _difficulty_open(i: int) -> bool:
	if current_hero.is_empty():  # the viewer: every one
		return true
	if i >= DIFFICULTY_GATED and hero_level < top_level():
		return false
	if absi(i - game_difficulty) > 1:
		return false
	return not (hero_hardcore() and i < game_difficulty)


## The chosen difficulty's scalar ("health" or "damage"); 1 without the table.
func _scalar(what: String) -> float:
	return float(_difficulty_row().get(what, 1.0))


## The difficulties the game folder has: its table's rows up to the first empty one.
func _load_handicaps(g: Object) -> void:
	handicaps = []
	var name := "GameBalance" + char(92) + "HandicapLevels.gam"
	var b: Dictionary = g.call("balance_info", name) if g.call("has", name) else {}
	for h: Dictionary in b.get("handicaps", []):
		if float(h["health"]) <= 0.0:
			break
		handicaps.append(h)
	difficulty = mini(difficulty, maxi(handicaps.size() - 1, 0))
var walker: Node3D              # the stand-in that walks on it (game space, under the world root)
var walker_player: AnimationPlayer  # its idle and run, when it is a hero class's model
var walk_path := PackedVector3Array()
const ACTOR_PLAYER := 7
const PLAYER_DEFAULT := "Barbarian_Male"  # the hero class that walks, unless --player= names another
var player_actors: PackedStringArray = []  # the hero classes' actors (eType player), found on first use
var player_choice := ""          # the chosen one's actor name
const WALK_SPEED := 18.0        # game units per second when the run names no speed (our own choice)
var texture_cache: Dictionary = {}
var texture_alpha: Dictionary = {}  # texture name -> has transparent pixels
var game := GameCatalog.new()
var worker: Thread
var work_started := 0
var work_label := ""
var game_box: VBoxContainer
var game_label: Label
var build_button: OptionButton
var game_dialog: FileDialog
var d3sno_dialog: FileDialog
const BUILDS := ["switch", "ps3", "x360"]
var attachments := Attachments.new()
var attached: Dictionary = {}     # hardpoint name -> {"name": actor name, "node": Node3D}
var attach_target := ""           # the hardpoint the next game actor pick attaches to ("" = show it)
var attach_queue: Array = []      # [[hardpoint, actor name], ...] from --attach
var attach_box: VBoxContainer
var server: D3snoServer          # one d3sno serve process (d3sno 0.31+), started on first use
var use_server := true           # false once the server failed: one d3sno run per request
var loading_input_off := false  # while a world is built (the loading screen answers the window only)
var native: Object = null       # D3Game (the native module) on the game folder, opened on first use
var native_dir := ""
var native_textures: PackedStringArray = []
var native_apps: PackedStringArray = []
var native_actors: PackedStringArray = []
var native_worlds: PackedStringArray = []
var world_pieces: Dictionary = {}  # appearance or actor name -> a dressed mesh to copy, or null
var world_packs: Dictionary = {}   # the same key -> its mesh packed (_world_piece)
var native_mesh := ""         # the .app shown when it was read directly, for its animations
var native_info := {}         # its appearance_info
var native_textured := 0      # parts textured in the chosen look
var anim_tag_names := {}      # anim set tag -> name, from d3sno's tag table when d3sno is set
var anim_tag_groups := {}     # anim set tag -> its group (AXETAGGROUP_ANIMATION_MOVEMENT and the like)
var tex_view: TextureRect        # a texture read straight from the game folder
var refreshed: Dictionary = {}    # actor names exported again this session because an old d3sno wrote them
var play_button: Button
var speed_slider: HSlider
var time_label: Label
var status_label: Label
var dir_dialog: FileDialog
var args := {}


func _apply_render_scale(scale: float) -> void:
	var viewport := get_viewport()
	scale = clampf(scale, 0.25, 1.0)
	viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if scale < 1.0 else Viewport.SCALING_3D_MODE_BILINEAR
	viewport.scaling_3d_scale = scale


func _ready() -> void:
	args = _parse_args(OS.get_cmdline_user_args())
	_apply_render_scale(float(args.get("render-scale", RENDER_SCALE)))
	_build_scene()
	physics = Physics.new()
	physics.main = self
	physics.blasted.connect(_blast_critters)  # critters killed by blasts (braki 79)
	add_child(physics)
	_build_ui()
	_load_game_settings()
	Input.joy_connection_changed.connect(_on_joy_connection_changed)  # the gamepad played with (braki2 193)
	_pick_pad()
	audio = AudioLib.new()
	add_child(audio)
	talk = TalkLib.new()
	talk.audio = audio
	talk.name_of = func(who: Node3D) -> String:  # the conversation box's speaker
		if who == walker:
			return String(current_hero.get("name", ""))
		return _display_name(String(who.get_meta("actor", "")))
	talk.strip_lift = func() -> float:  # the lines' strip: over the status line, over the hero's bar
		return float(STATUS_LIFT[0] if current_hero.is_empty() else STATUS_LIFT[1]) + 26.0
	add_child(talk)
	quests = QuestsLib.new()
	scripting = ScriptingLib.new()
	add_child(scripting)
	power_scripts = PowerScriptsLib.new()
	add_child(power_scripts)
	power_scripts.call("setup", self)
	script_view = ScriptViewLib.new()
	add_child(script_view)
	script_view.call("setup", self)
	effect_groups = EffectGroupsLib.new()
	add_child(effect_groups)
	effect_groups.call("setup", self, script_view)
	shakes = ShakesLib.new()
	add_child(shakes)
	trails = TrailsLib.new()  # the ribbons swings leave (trails.gd)
	add_child(trails)
	shakes.call("setup", self)
	ropes = RopesLib.new()
	ropes.set("main", self)
	add_child(ropes)
	weather = WeatherLib.new()
	weather.set("main", self)
	add_child(weather)
	talk.started.connect(func(c: String) -> void:
		mark_wait = 0.0  # the icons over the NPCs looked at again
		_conversation_begun(c)
		if scripting.get("g") != null:
			scripting.call("conversation_started", c))
	talk.set("was_heard", func(c: String) -> bool: return quests != null and (quests.get("heard") as Dictionary).has(c))
	talk.connect("boss_due", func(e: String) -> void: _conversation_boss.call_deferred(e))
	talk.played.connect(func(c: String) -> void:
		mark_wait = 0.0
		_maybe_outro(c)
		if scripting.get("g") != null:
			scripting.call("conversation_played", c))
	sfx = SfxLib.new()
	sfx.audio = audio
	add_child(sfx)
	affix_powers = AffixesLib.new()
	affix_powers.main = self
	add_child(affix_powers)
	legendary_gems = LegendaryGemsLib.new()
	legendary_gems.main = self
	add_child(legendary_gems)
	shrines = ShrinesLib.new()
	shrines.main = self
	add_child(shrines)
	for b: Node in find_children("*", "BaseButton", true, false):  # the buttons' sounds
		_sound_button(b)
	get_tree().node_added.connect(_sound_button)
	menus.call("remember_bus_levels")
	menus.call("apply_sound")
	menus.call("apply_video")
	if args.has("render-scale"):
		_apply_render_scale(float(args["render-scale"]))
	talk.subtitles = bool(_setting("subtitles", true))
	# the developer tools open at the start unless a world is shown (they are F10 or Menu away)
	dev_window.visible = not args.has("native-world") and not _game_mode()
	name_locale = String(args.get("locale", _setting("locale", NAME_LOCALE)))  # --locale=plPL
	game_names = bool(_setting("game_names", true)) if not args.has("file-names") else false
	var dir: String = args.get("export", _setting("export_dir", ""))
	if not dir.is_empty():
		_open_export(dir, not args.has("export"))
	if args.has("actor"):
		_show_actor(int(args["actor"]))
	elif args.has("mesh"):
		_show_mesh(int(args["mesh"]))
	elif index != null and not _game_mode() and index.has("acr", int(_setting("last_actor", -1))):
		_show_actor(int(_setting("last_actor", -1)))  # where the last session left off
	elif index != null and not index.entries("acr").is_empty():
		_status("click an actor in the list to show it")
	_apply_outfit_args()
	if args.has("parts"):
		var wanted := String(args["parts"]).split(",")
		_set_parts(func(i: int) -> bool: return str(i) in wanted)
	_apply_anim_args()
	var direct_model := args.has("app") or args.has("native-actor")
	if not args.has("native-world") and _game_mode():
		_game_start()
		return
	if args.has("native-world"):
		mode_button.select(6)
		_on_mode_changed(6)
		var world := String(args["native-world"])
		_show_native_world(world if world.contains(char(92)) else "Worlds" + char(92) + world + ".wrl")
		_apply_view_args()
		_dress_menus()
		menus.call("set_place", world.get_file().get_basename())
		if args.has("screenshot"):
			_screenshot.call_deferred(String(args["screenshot"]))
		elif not args.has("no-start-screen"):
			menus.call("start_screen")
		return
	if args.has("attach"):
		for pair in String(args["attach"]).split(",", false):
			var kv := pair.split(":")
			if kv.size() == 2:
				attach_queue.append([kv[0], kv[1]])
	if args.has("attach") and not direct_model:
		_next_attach.call_deferred()
	elif args.has("load-list"):
		mode_button.select(2)
		_on_mode_changed(2)
		_load_game_list()
	elif args.has("fetch"):
		mode_button.select(2)
		_on_mode_changed(2)
		_fetch_actor(String(args["fetch"]))
	elif args.has("texture") or direct_model:
		var direct := 3 if args.has("texture") else (5 if args.has("native-actor") else 4)
		mode_button.select(direct)
		_on_mode_changed(direct)
		if args.has("texture"):
			_show_native_texture(String(args["texture"]))
		else:
			if args.has("native-actor"):
				var actor := String(args["native-actor"])
				_show_native_actor(actor if actor.contains(char(92)) else "Actor" + char(92) + actor + ".acr")
			else:
				_show_native_mesh(String(args["app"]))
			_apply_outfit_args()
			_apply_anim_args()
		if args.has("attach") and direct_model:
			_next_attach.call_deferred()
		elif args.has("screenshot"):
			_screenshot.call_deferred(String(args["screenshot"]))
	elif args.has("screenshot"):
		_screenshot.call_deferred(String(args["screenshot"]))


## --look and --slots: the outfit choices.
func _apply_outfit_args() -> void:
	if args.has("look") or args.has("slots"):
		if args.has("look"):
			outfit.look_choice = clampi(int(args["look"]), 0, maxi(outfit.looks.size() - 1, 0))
		for pair in String(args.get("slots", "")).split(",", false):
			var kv := pair.split(":")
			if kv.size() == 2:
				if kv[0] == "hair":
					outfit.hair_choice = int(kv[1])
				else:
					outfit.slot_choice[int(kv[0])] = int(kv[1])
		_apply_outfit()
		_fill_outfit_ui()


## --anim and --time: play (and stop at a time) the N-th animation of the list.
func _apply_anim_args() -> void:
	if args.has("anim") and anim_list.item_count > int(args["anim"]):
		anim_list.select(int(args["anim"]))
		_play_anim(int(args["anim"]))
		if args.has("time") and player != null:
			player.seek(float(args["time"]), true)
			player.pause()
			play_button.text = "Play"
	_apply_view_args()


## --view=yaw,pitch,zoom,height: the camera angles (radians), its distance as a fraction
## of the framed one, and the height it looks at as a fraction of the model's (1 = top).
func _apply_view_args() -> void:
	if not args.has("view"):
		return
	var v := String(args["view"]).split_floats(",")
	if v.size() != 4:
		return
	camera.yaw = v[0]
	camera.pitch = v[1]
	camera.frame(camera.framed)
	camera.distance *= v[2]
	camera.target.y = camera.framed.position.y + camera.framed.size.y * v[3]
	camera._apply()


func _process(_delta: float) -> void:
	_check_range_portals(_delta)
	_float_tick(_delta)
	_recall_tick()
	_boss_tick(_delta)
	_massacre_tick()
	drop_layout_left -= _delta
	if drop_layout_left <= 0.0:
		drop_layout_left = DROP_NAME_EVERY
		_layout_drop_names()
	if hero_dead and death_dialog != null and death_dialog.visible:  # the seconds until it can stand again
		death_left = maxf(death_left - _delta, 0.0)
		corpse_left = maxf(corpse_left - _delta, 0.0)
		death_dialog.set_text("timer_text", "%d" % ceili(death_left) if death_left > 0.0 else "")
		_death_buttons()
	if not current_hero.is_empty():
		traps.tick()
	if not through.is_empty() and walker != null and is_instance_valid(walker) and walker.is_inside_tree():
		for i in through.size():
			through[i].set_shader_parameter("hero_at", walker.global_position)
			var mi: MeshInstance3D = through_parts[i]
			if is_instance_valid(mi):  # its texture as worn now (gear changes it)
				var texture := _albedo_of(mi)
				if texture != through[i].get_shader_parameter("albedo_tex"):
					through[i].set_shader_parameter("albedo_tex", texture)
					through[i].set_shader_parameter("use_albedo", texture != null)
	if not below_veils.is_empty() and walker != null and is_instance_valid(walker) and walker.is_inside_tree() \
			and absf(walker.global_position.y - below_height) > 0.5:
		below_height = walker.global_position.y
		for m in below_veils:
			m.set_shader_parameter("ceiling", below_height + BELOW_CLEARANCE)
	fade_left -= _delta
	if fade_left <= 0.0:
		fade_left = FADE_EVERY
		_fade_between()
		_keep_follower()
		_pets_arrive()
	loading_input_off = false  # a frame of the main loop: the build is over
	if worker != null:
		status_label.text = "%s... %d s" % [work_label, (Time.get_ticks_msec() - work_started) / 1000]
	if player != null and player.current_animation != "":
		time_label.text = "%.2f / %.2f s" % [player.current_animation_position, player.current_animation_length]
	_attract_tick(_delta)
	_hold_to_walk(_delta)
	_step_turns(_delta)
	_spin_preview(_delta)
	_arrive_landing()
	_populate()
	_watch_boss(_delta)
	_target_bar()
	_health_bars()
	_menu_music()
	_check_ways()
	_check_waypoints()
	_check_area(_delta)
	_check_save_points()
	_step_quest_marks(_delta)
	block_wait -= _delta
	if block_wait <= 0.0:
		block_wait = BLOCK_EVERY
		_sync_blockers()
	_refresh_marker_view(_delta)
	if not current_hero.is_empty():  # the hero being played, saved now and then
		save_clock += _delta
		if save_clock >= SAVE_EVERY:
			save_clock = 0.0
			_save_hero()
	_pad_poll(_delta)
	_pad_step(_delta)
	_hover()
	_step_channel(_delta)
	_step_walker(_delta)
	_update_live()
	_stream_particles()
	_fill_far_step()
	_update_world_players(_delta)
	_step_wanderers(_delta)
	_step_hero_pets(_delta)
	_step_guards(_delta)
	_step_bar(_delta)


# --- opening -------------------------------------------------------------------------------------

## remember: keep the folder for the next start (not for a folder given on the command line)
func _open_export(dir: String, remember := true) -> void:
	var opened := ExportIndex.new()
	if not opened.open(dir):
		_status(opened.error)
		return
	index = opened
	catalog = AnimCatalog.new(index)
	if remember:
		_set_setting("export_dir", dir)
	var m := index.manifest
	export_label.text = "%s\n%s, d3sno %s, %d files%s" % [index.root, m.get("build", "?"), m.get("library_version", "?"),
			m.get("entries", []).size(), "" if catalog.has_anim_sets() else "\n(no anim sets: animations by skeleton)"]
	_fill_list()


func _fill_list() -> void:
	item_list.clear()
	shown.clear()
	if mode_button.selected == 2:
		_fill_game_list()
		return
	if mode_button.selected == 3:
		_fill_native_textures()
		return
	if mode_button.selected == 4:
		_fill_native_meshes()
		return
	if mode_button.selected == 5:
		_fill_native_actors()
		return
	if mode_button.selected == 6:
		_fill_native_worlds()
		return
	if index == null:
		return
	var group := "acr" if mode_button.selected == 0 else "app"
	var needle := filter_edit.text.strip_edges().to_lower()
	for entry: Dictionary in index.entries(group):
		if String(entry.get("path", "")).ends_with(".json") and group == "app":
			continue
		var label := "%s  (%d)" % [entry.get("name", ""), int(entry["handle"])]
		if needle.is_empty() or label.to_lower().contains(needle):
			item_list.add_item(label)
			shown.append([group, int(entry["handle"])])
	_status("%d %s" % [shown.size(), "actors" if group == "acr" else "meshes"])


func _on_item_selected(row: int) -> void:
	var pick: Array = shown[row]
	if pick[0] == "tex":
		_show_native_texture(pick[1])
		return
	tex_view.visible = false
	if pick[0] == "native_app":
		_show_native_mesh(pick[1])
		return
	if pick[0] == "native_wrl":
		_show_native_world(pick[1])
		return
	if pick[0] == "native_acr":
		if not attach_target.is_empty():
			_attach_native(attach_target, pick[1])
		else:
			_show_native_actor(pick[1])
		return
	if pick[0] == "game":
		var handle := _exported_handle(pick[1])
		if handle >= 0 and not attach_target.is_empty():
			_attach(attach_target, handle, pick[1])
		elif handle >= 0:
			_show_actor(handle)
		else:
			_status("%s is not exported yet: double-click it, or press Export and show" % pick[1])
		return
	if pick[0] == "acr":
		_show_actor(pick[1])
	else:
		_show_mesh(pick[1])


func _show_actor(handle: int) -> void:
	if index == null:
		return
	var actor: Variant = index.read_json("acr", handle)
	if not (actor is Dictionary):
		_status("actor %d is not in the export" % handle)
		return
	var links: Dictionary = actor.get("links", {})
	var app := ExportIndex.link(links.get("appearance"))
	var anim_set := ExportIndex.link(links.get("anim_set"))
	var lines := ["Actor %s (%d)" % [index.name_of("acr", handle), handle]]
	var kind: Variant = actor.get("actor_type")
	if kind is Dictionary:
		lines.append("Type: %s" % kind.get("name", kind.get("value")))
	lines.append("Appearance: %s" % ("none" if app.is_empty() else "%s (%d)" % [index.name_of("app", app[1]), app[1]]))
	lines.append("Anim set: %s" % ("none" if anim_set.is_empty() else "%s (%d)" % [index.name_of("ans", anim_set[1]), anim_set[1]]))
	if app.is_empty() or not index.has("app", app[1]):
		_clear_model()
		lines.append("The appearance is not in the export.")
		info_label.text = "\n".join(lines)
		return
	_load_model(app[1], lines)
	_set_setting("last_actor", handle)
	_default_look(actor)
	_fill_anims(catalog.for_actor(actor))
	_refresh_if_old(handle, actor, app[1])


## An actor exported by an older d3sno lacks data the viewer uses (looks, hardpoints): export it
## again from the game folder, once per session, and show it again when that is done.
func _refresh_if_old(handle: int, actor: Dictionary, app_handle: int) -> void:
	var missing := ExportIndex.missing_data(actor, index.read_json("app", app_handle))
	if missing.is_empty():
		return
	var name := index.name_of("acr", handle)
	if refreshed.has(name) or not game.is_ready():
		_status("%s was exported by an older d3sno: %s. %s" % [name, missing,
				"Exporting it again did not add it." if refreshed.has(name)
				else "Set the game folder and the d3sno folder to export it again."])
		return
	refreshed[name] = true
	_status("%s was exported by an older d3sno (%s): exporting it again" % [name, missing])
	_fetch_actor(name)


func _show_mesh(handle: int) -> void:
	if index == null or not index.has("app", handle):
		_status("mesh %d is not in the export" % handle)
		return
	_load_model(handle, ["Mesh %s (%d)" % [index.name_of("app", handle), handle]])
	_fill_anims(catalog.for_appearance(handle))


func _clear_model() -> void:
	world_sound_on = false
	if affix_powers != null:
		affix_powers.call("clear")
	if shrines != null:
		shrines.call("clear")
	if audio != null:
		audio.call("stop")
	if talk != null:
		talk.call("stop")
	if sfx != null:
		sfx.call("clear")
	drops.clear()
	if model != null:
		model.get_parent().queue_free()
	model = null
	skeleton = null
	player = null
	native_mesh = ""
	native_info = {}
	camera.iso = false
	walk_map = null
	walker = null
	walker_player = null
	camera.follow_node(null)
	world_anims = {}
	world_players.clear()
	far_pieces.clear()
	world_bound = {}
	_pets_leave_world()  # the hero's pets that travel come along into the next world
	wanderers.clear()
	world_actors.clear()
	corpses = []
	marked = []
	by_actor_of = null
	actor_cells_of = null
	on_screen = []
	if is_instance_valid(follower_piece):  # the hired follower comes again into the next world
		follower_piece.queue_free()
	follower_piece = null
	guards = []
	guards_found = false
	_set_hovered(null)
	blockers.clear()
	picked = null
	bodies = {}
	body_square = {}
	walk_path = PackedVector3Array()
	if world_box != null:
		for child in world_box.get_children():
			child.queue_free()
	if gameplay_box != null:
		for child in gameplay_box.get_children():
			child.queue_free()
	if hero_box != null:
		for child in hero_box.get_children():
			child.queue_free()
	anim_list.clear()
	anim_items.clear()
	parts_tree.clear()
	part_nodes.clear()
	outfit = Outfit.new()
	_fill_outfit_ui()
	attached.clear()
	attach_target = ""
	attachments = Attachments.new()
	_fill_attach_ui()


func _load_model(app_handle: int, lines: Array) -> void:
	_clear_model()
	var scene := ModelLoader.load_glb(index.path_of("app", app_handle))
	if scene == null:
		lines.append("The mesh file could not be read.")
		info_label.text = "\n".join(lines)
		return
	_place_model(scene, index.up_axis(), lines)
	_setup_outfit(app_handle, ModelLoader.find_all(model, "MeshInstance3D"))
	_status("loaded mesh %d" % app_handle)


## Put a loaded scene under the axes root, frame it and list its parts.
func _place_model(scene: Node3D, up: String, lines: Array) -> void:
	var axes := ModelLoader.up_axis_root(up)
	holder.add_child(axes)
	axes.add_child(scene)
	model = scene
	skeleton = ModelLoader.find_first(scene, "Skeleton3D") as Skeleton3D
	var meshes := ModelLoader.find_all(scene, "MeshInstance3D")
	var box := AABB()
	var first := true
	var surfaces := 0
	for mi: MeshInstance3D in meshes:
		if mi.mesh == null:
			continue
		surfaces += mi.mesh.get_surface_count()
		var b := mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	camera.frame(box if not first else AABB(Vector3(-1, -1, -1), Vector3(2, 2, 2)))
	lines.append("Mesh nodes: %d, surfaces: %d, bones: %d" % [meshes.size(), surfaces,
			0 if skeleton == null else skeleton.get_bone_count()])
	lines.append("Size: %.2f x %.2f x %.2f" % [box.size.x, box.size.y, box.size.z])
	info_label.text = "\n".join(lines)
	_fill_parts(meshes)


# --- parts ---------------------------------------------------------------------------------------

## One row per mesh node, with its material. With a d3sno 0.29 export the Outfit choices above set
## these checkboxes (see Outfit); with an older one every part starts visible. Either way a part can
## be switched on or off here by hand.
func _fill_parts(meshes: Array) -> void:
	parts_tree.clear()
	var top := parts_tree.create_item()
	for mi: MeshInstance3D in meshes:
		var row := parts_tree.create_item(top)
		row.set_cell_mode(0, TreeItem.CELL_MODE_CHECK)
		row.set_checked(0, true)
		row.set_editable(0, true)
		var label := String(mi.name)
		if mi.mesh != null and mi.mesh.get_surface_count() > 0 and mi.mesh.surface_get_material(0) != null:
			label += "  " + mi.mesh.surface_get_material(0).resource_name
		row.set_text(0, label)
		row.set_metadata(0, mi)


func _on_part_edited() -> void:
	var row := parts_tree.get_edited()
	if row != null:
		(row.get_metadata(0) as MeshInstance3D).visible = row.is_checked(0)


func _set_parts(wanted: Callable) -> void:
	var top := parts_tree.get_root()
	if top == null:
		return
	var i := 0
	for row in top.get_children():
		var on: bool = wanted.call(i)
		row.set_checked(0, on)
		(row.get_metadata(0) as MeshInstance3D).visible = on
		i += 1


# --- game folder: actor list and export on demand -------------------------------------------------

func _load_game_settings() -> void:
	game.python = String(args.get("python", _setting("python", "python")))
	game.d3sno_dir = String(args.get("d3sno", _setting("d3sno_dir", "")))
	game.game_dir = String(args.get("game", _setting("game_dir", "")))
	game.build = String(args.get("build", _setting("build", "switch")))
	for key: String in ["python", "d3sno", "game", "build"]:
		if args.has(key):
			_set_setting({"d3sno": "d3sno_dir", "game": "game_dir"}.get(key, key), args[key])
	build_button.select(maxi(BUILDS.find(game.build), 0))
	game.load_cache()
	_update_game_label()


func _update_game_label() -> void:
	var lines := ["Game: " + (game.game_dir if not game.game_dir.is_empty() else "(choose the folder of the .cpk files)"),
			"d3sno: " + (game.d3sno_dir if not game.d3sno_dir.is_empty() else "(choose the folder that holds d3sno)")]
	lines.append("%d actors listed" % game.actors.size() if not game.actors.is_empty() else "Actor list not loaded yet")
	game_label.text = "\n".join(lines)


func _on_mode_changed(i: int) -> void:
	game_box.visible = i >= 2
	_fill_list()


# --- reading the game folder directly (the native module) ------------------------------------------

## The game folder opened by the native module (no export, no Python), or null with a status line.
func _native_game() -> Object:
	if not ClassDB.class_exists("D3Game"):
		_status("the native module is not built: see native/ in the README")
		return null
	if game.game_dir.is_empty():
		_status("choose the game folder first")
		return null
	if native != null and native_dir == game.game_dir:
		return native
	native = ClassDB.instantiate("D3Game")
	native_dir = game.game_dir
	native_textures = []
	var t0 := Time.get_ticks_msec()
	if not native.call("open", game.game_dir):
		_status("cannot open the game folder: " + String(native.call("get_error")))
		native = null
		return null
	native_textures = native.call("list", "*.tex")
	native_apps = native.call("list", "*.app")
	native_actors = native.call("list", "*.acr")
	player_actors = []
	native_worlds = native.call("list", "*.wrl")
	_free_world_pieces()
	light_infos = {}
	_open_helpers()
	_start_indexer()
	print("native: opened %d archives (%s) in %d ms" % [native.call("archives").size(), native.call("get_build"),
			Time.get_ticks_msec() - t0])
	return native


func _fill_native_textures() -> void:
	if _native_game() == null:
		return
	var needle := filter_edit.text.strip_edges().to_lower()
	for name: String in native_textures:
		if needle.is_empty() or name.to_lower().contains(needle):
			item_list.add_item(name.get_file().get_basename())
			shown.append(["tex", name])
	_status("%d of %d textures, read straight from the game folder" % [shown.size(), native_textures.size()])


func _fill_native_meshes() -> void:
	if _native_game() == null:
		return
	var needle := filter_edit.text.strip_edges().to_lower()
	for name: String in native_apps:
		if needle.is_empty() or name.to_lower().contains(needle):
			item_list.add_item(name.get_file().get_basename())
			shown.append(["native_app", name])
	_status("%d of %d meshes, read straight from the game folder" % [shown.size(), native_apps.size()])


func _fill_native_actors() -> void:
	if _native_game() == null:
		return
	var needle := filter_edit.text.strip_edges().to_lower()
	for name: String in native_actors:
		if needle.is_empty() or name.to_lower().contains(needle):
			item_list.add_item(name.get_file().get_basename())
			shown.append(["native_acr", name])
	_status("%d of %d actors, read straight from the game folder" % [shown.size(), native_actors.size()])


## An actor read directly: its appearance, with the animations and the default look of this actor.
func _show_native_actor(name: String) -> void:
	var g := _native_game()
	if g == null:
		return
	var info: Dictionary = g.call("actor_info", name)
	var app := String(info.get("appearance", ""))
	if app.is_empty():
		_status("%s has no appearance" % name)
		return
	_show_native_mesh(app, name)


## An .app read and turned into glTF by the native module. `actor` (optional) gives the animations
## and the default look; without it, the actor of the same name does when it links this mesh.
func _show_native_mesh(name: String, actor := "") -> void:
	var g := _native_game()
	if g == null:
		return
	var t0 := Time.get_ticks_msec()
	var glb: PackedByteArray = g.call("appearance_glb", name, false)
	if glb.is_empty():
		_status("%s: %s" % [name, g.call("get_error")])
		return
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_buffer(glb, "", state) != OK:
		_status("%s: the glTF import failed" % name)
		return
	var scene := doc.generate_scene(state) as Node3D
	if scene == null:
		_status("%s: the glTF import gave no scene" % name)
		return
	_clear_model()
	var info: Dictionary = g.call("appearance_info", name)
	var lines := ["Mesh %s" % name, "read straight from the game folder in %d ms" % (Time.get_ticks_msec() - t0),
			"Looks: %d" % info.get("looks", []).size()]
	_place_model(scene, "+z", lines)
	native_mesh = name
	native_info = info
	var t1 := Time.get_ticks_msec()
	_setup_native_outfit(info)
	info_label.text += "\nTextures: %d parts, decoded in %d ms" % [native_textured, Time.get_ticks_msec() - t1]
	attachments = Attachments.new()
	attachments.setup(Attachments.native_json(info))
	_fill_attach_ui()
	_status(name)
	_fill_native_anims(g, name, actor)


## The outfit of a mesh read directly: the same choices as for an export (look, armour component per
## body slot, hair style), from the parts' name info and the materials' per-look flags.
func _setup_native_outfit(info: Dictionary) -> void:
	outfit = Outfit.new()
	outfit.setup(_native_outfit_nodes(info), _native_outfit_json(info))
	var by_name := {}
	for mi: MeshInstance3D in ModelLoader.find_all(model, "MeshInstance3D"):
		by_name[String(mi.name)] = mi
	part_nodes.clear()
	for p: Dictionary in outfit.parts:
		part_nodes.append(by_name.get(p["name"]))
	_apply_outfit()
	_fill_outfit_ui()


## The nodes Outfit.setup takes, from the parts of a mesh read directly.
static func _native_outfit_nodes(info: Dictionary) -> Array:
	var nodes: Array = []
	for part: Dictionary in info.get("parts", []):
		nodes.append({"name": part["node"], "extras": {"d3sno_part": part.get("part", {})}})
	return nodes


## The appearance JSON Outfit.setup takes (looks, per-look material visibility), from a mesh read
## directly.
static func _native_outfit_json(info: Dictionary) -> Dictionary:
	var materials := {}
	for part: Dictionary in info.get("parts", []):
		var looks: Array = []
		for flag in part.get("drawn", PackedInt32Array()):
			looks.append({"visible": flag != 0, "textures": []})
		materials[int(part["material"])] = looks
	var app_json := {"looks": [], "materials": []}
	var hashes: Array = info.get("looks", [])
	for i in hashes.size():
		app_json["looks"].append({"index": i, "hash": hashes[i]})
	for hash: int in materials:
		app_json["materials"].append({"hash": hash, "looks": materials[hash]})
	return app_json


## The animations of a mesh read directly come from an actor that uses it: the actor of the same
## name when it links this mesh, else (on request, as it reads every actor) the first actor found.
func _fill_native_anims(g: Object, app: String, actor := "") -> void:
	native_mesh = app
	if actor.is_empty():
		actor = "Actor" + char(92) + app.get_file().get_basename() + ".acr"
	var items: Array = []
	if g.call("has", actor):
		var info: Dictionary = g.call("actor_info", actor)
		if String(info.get("appearance", "")).to_lower() == app.to_lower():
			items = _native_anim_items(actor, info)
			_default_look(info)
	if items.is_empty():
		items = [{"name": "Find the actors that use this mesh (reads every actor)", "tag": "", "map": "",
				"exported": true, "search": true}]
	_fill_anims(items)


func _native_anim_items(actor: String, info: Dictionary) -> Array:
	_load_anim_tag_names()
	var items: Array = []
	for a: Dictionary in info.get("animations", []):
		var tag: int = a["tag"]
		items.append({"name": String(a["name"]).get_file().get_basename(), "path": a["name"],
				"tag": anim_tag_names.get(tag, "0x%X" % tag), "tag_id": tag, "map": a["map"], "exported": true,
				"native": true, "actor": actor})
	return items


func _load_anim_tag_names() -> void:
	if not anim_tag_names.is_empty() or game.d3sno_dir.is_empty():
		return
	var file := FileAccess.open(game.d3sno_dir.path_join("d3sno/data/cov_tags.tsv"), FileAccess.READ)
	if file == null:
		return
	while not file.eof_reached():
		var row := file.get_line().split("\t")
		if row.size() > 2 and row[0] == "anim" and row[1].begins_with("0x") and not row[2].is_empty():
			anim_tag_names[row[1].hex_to_int()] = row[2]
			if row.size() > 10:
				anim_tag_groups[row[1].hex_to_int()] = row[10]


func _search_native_actors() -> void:
	var g := _native_game()
	if g == null or native_mesh.is_empty():
		return
	_status("reading every actor…")
	await get_tree().process_frame
	var t0 := Time.get_ticks_msec()
	var actors: PackedStringArray = g.call("appearance_actors", native_mesh)
	for actor in actors:
		var info: Dictionary = g.call("actor_info", actor)
		var items := _native_anim_items(actor, info)
		if not items.is_empty():
			_fill_anims(items)
			_status("%d animations of %s (%d actors use this mesh; read in %d ms)" % [items.size(), actor, actors.size(),
					Time.get_ticks_msec() - t0])
			return
	_fill_anims([])
	_status("no actor with animations uses this mesh (%d actors use it)" % actors.size())


# --- worlds (M2) --------------------------------------------------------------------------------

func _fill_native_worlds() -> void:
	if _native_game() == null:
		return
	var needle := filter_edit.text.strip_edges().to_lower()
	for name: String in native_worlds:
		if needle.is_empty() or name.to_lower().contains(needle):
			item_list.add_item(name.get_file().get_basename())
			shown.append(["native_wrl", name])
	_status("%d of %d worlds, read straight from the game folder" % [shown.size(), native_worlds.size()])


## A world laid out from the game folder: each scene's terrain mesh at its place, and the mesh of the
## actor of each actor marker, in the actor's default look, under the isometric camera. A generated
## world (its scenes chosen when it is made) has no fixed layout: only reported.
## The act a world belongs to, by its name (ours: the game's world names start a1/tr (Act I), a2/ca,
## a3, a4, x1).
static func _act_of_world(name: String) -> int:
	var w := name.get_file().to_lower()
	for pre: Array in [["a2", 2], ["ca", 2], ["a3", 3], ["a4", 4], ["x1", 5]]:
		if w.begins_with(String(pre[0])):
			return int(pre[1])
	return 1


## The hero's word in the films' names (Interstitial_Act1_00_Barb_F) and its sex letter.
func _film_hero(of_actor := "") -> Array:
	var actor := (of_actor if not of_actor.is_empty() else String(current_hero.get("actor", player_choice))).get_file().to_lower()
	var word := ""
	for pair: Array in [["barbarian", "Barb"], ["crusader", "Crusader"], ["demonhunter", "DHunter"],
			["monk", "Monk"], ["necromancer", "Necromancer"], ["witchdoctor", "WitchDoc"], ["wizard", "Wiz"]]:
		if actor.replace("_", "").contains(String(pair[0])):
			word = String(pair[1])
	return [word, "F" if actor.contains("female") else "M"]


## A film for this hero: the class's own cut (_Crusader, _Necromancer; _Barb_F for the act's first)
## when the game has one, else the common one.
func _hero_film(base: String) -> String:
	var who := _film_hero()
	for name: String in [base + "_" + String(who[0]) + "_" + String(who[1]), base + "_" + String(who[0]), base]:
		if cutscene != null and cutscene.call("has", name):
			return name
	return base


## The films of a world shown (braki 81, 82): after a campaign act change (_change_act: act_films_due)
## the new act's film (ACT_FILMS; none for Act I) and then its first interstitial, forced, on every act
## change; else the act's first interstitial when the hero enters the act for the first time (its
## "entered" flag, acts_entered: heroes.gd ACT_ENTERED, saved with the hero). None in the adventure
## mode (its flags left as they are: ours); none with the cutscenes disabled (_films_on), the flags set
## all the same. A new hero's first film is that interstitial (the game's intro plays on the main
## screen, _attract_tick).
func _act_films(_g: Object, world: String) -> void:
	var due := act_films_due
	act_films_due = 0
	if current_hero.is_empty() or adventure_mode:
		return
	var act := _act_of_world(world)
	var entered := int(current_hero.get("acts_entered", 0))
	var films: Array = []
	if due > 0:
		films.append_array(ACT_FILMS.get(due, []))
		films.append(_interstitial(due, 0))
		entered |= HeroesLib.act_entered(due)
	else:
		var bit := HeroesLib.act_entered(act)
		if (entered & bit) != 0:
			return
		if entered == 0 and bool(current_hero.get("started", false)):
			current_hero["acts_entered"] = bit  # a hero saved before the films: none played
			return
		entered |= bit
		films.append(_interstitial(act, 0))
	current_hero["acts_entered"] = entered
	if _films_on():
		cutscene.call("play", films)


## An act's interstitial `n` for this hero (braki 82): [film, audio track, subtitles] (cutscene.gd play).
## Act I's first: the class-and-sex film (Interstitial_Act1_00_<word>_<M|F>), track 0, its own
## subtitles. Act V's fourth (index 3): the one film, track 0 for a man, 1 for a woman, subtitles
## <film>_M / _F. Crusader and Necromancer: their own film <film>_Crusader / _Necromancer, track 0 or 1
## by sex, subtitles <that film>_M / _F. The five first classes: the shared film with one voice per
## class and sex (VOICE_TRACKS, + 1 for a woman), subtitles <film>_<VOICE_WORDS word>_<M|F>. A film the
## game lacks: the shared one, track 0, its own subtitles (ours).
const VOICE_TRACKS := {"Barb": 0, "DHunter": 2, "Monk": 4, "WitchDoc": 6, "Wiz": 8}
const VOICE_WORDS := {"Barb": "Barb", "DHunter": "DHunter", "Monk": "Monk", "WitchDoc": "WitchDoctor", "Wiz": "Wiz"}
func _interstitial(act: int, n: int) -> Array:
	var base := "Interstitial_Act%d_%02d" % [act, n]
	var who := _film_hero()
	var word := String(who[0])
	var sex := String(who[1])
	var woman := 1 if sex == "F" else 0
	if act == 1 and n == 0:
		# the class's word in these names: the engine's (WitchDoc) or the subtitles' (WitchDoctor)
		for film: String in [base + "_" + word + "_" + sex, base + "_" + String(VOICE_WORDS.get(word, word)) + "_" + sex]:
			if cutscene != null and bool(cutscene.call("has", film)):
				return [film, 0, film]
		return [base, 0, base]
	if act == 5 and n == 3:
		return [base, woman, base + "_" + sex]
	if word in ["Crusader", "Necromancer"]:
		var own := base + "_" + word
		if cutscene != null and bool(cutscene.call("has", own)):
			return [own, woman, own + "_" + sex]
		return [base, 0, base]
	if VOICE_TRACKS.has(word):
		return [base, int(VOICE_TRACKS[word]) + woman, base + "_" + String(VOICE_WORDS[word]) + "_" + sex]
	return [base, 0, base]


## Whether films play: a film player, a window, and the cutscenes not disabled in the options.
func _films_on() -> bool:
	return cutscene != null and videos_on and not bool(_setting("cutscenes_off", false))


## The console's start screen plays the game's intro after ATTRACT_IDLE seconds idle, again and again
## (ours: the engine's main screen stands for it, its idle time counted while it is shown alone).
const ATTRACT_IDLE := 30.0
const ATTRACT_FILM := "Cinematic_1_Intro"
var attract_idle := 0.0


func _attract_tick(delta: float) -> void:
	var start: Control = menus.get("start") if menus != null else null
	var creating: Control = menus.get("create_screen") if menus != null else null
	if start == null or not start.is_visible_in_tree() or (creating != null and creating.is_visible_in_tree()) \
			or not current_hero.is_empty() or (cutscene != null and bool(cutscene.call("is_playing"))):
		attract_idle = 0.0
		return
	attract_idle += delta
	if attract_idle >= ATTRACT_IDLE:
		attract_idle = 0.0
		if _films_on():
			cutscene.call("play", [ATTRACT_FILM])


## PlayAnniversaryCutsceneForPlayer (the anniversary's Diablo, p43_AD_DiabloFight): Diablo's ending of
## the first game (ours: the Rogue's for a heroine, the Warrior's for a hero).
func play_anniversary() -> void:
	if _films_on():
		cutscene.call("play", ["D1_Outro_Rogue" if String(_film_hero()[1]) == "F" else "D1_Outro_Warrior"])


## The game's ending: after Tyrael's conversation of the conversation list X1_Cinematic_Outro, which
## x1_Malthael_Boss_Outro gives him (ours: the film then, the class's own Cinematic_7_Outro).
const OUTRO_LIST := "ConversationList\\X1_Cinematic_Outro.cnl"
var outro_talks := {}


func _maybe_outro(conversation: String) -> void:
	var g := _native_game()
	if g == null or not _films_on():
		return
	if outro_talks.is_empty() and g.call("has", OUTRO_LIST):
		for row: Dictionary in g.call("conversation_list_info", OUTRO_LIST):
			outro_talks[String(row.get("conversation", "")).to_lower()] = true
	if outro_talks.has(conversation.to_lower()):
		cutscene.call("play", [_hero_film("Cinematic_7_Outro")])


## PlayCutsceneForPlayer (the game's scripts): the interstitial number `n` of the game's current act
## (_hero_act), this hero's voice and subtitles (_interstitial).
func play_interstitial(n: int) -> void:
	if not _films_on() or adventure_mode:
		return
	cutscene.call("play", [_interstitial(_hero_act() + 1, n)])


## Adds `node` under `parent` with a readable name: its own, or a number after it when a sibling has it
## (Name2, Name3...). Godot's own readable naming counts up from 2 on every add, so thousands of one
## actor took seconds; the next number per name is kept on the parent here.
static func add_named(parent: Node, node: Node) -> void:
	var base := String(node.name)
	if parent.has_node(NodePath(base)):
		var counts: Dictionary = parent.get_meta(&"name_counts", {})
		var n := int(counts.get(base, 2))
		while parent.has_node(NodePath(base + str(n))):
			n += 1
		counts[base] = n + 1
		parent.set_meta(&"name_counts", counts)
		node.name = base + str(n)
	parent.add_child(node)


var shown_world := ""  # the world on show (its file): what is drawn may go by it (an affix's wall)


func _show_native_world(name: String) -> void:
	var g := _native_game()
	if g == null:
		return
	if quests != null:
		quests.set("world", name)  # its side quests (events) show in the world they began in
	_act_films(g, name)
	if scene_env != null:  # beyond the scenes (a pit past a balustrade, the dark round a level): black
		# in a game as in the game, the viewer's grey otherwise
		scene_env.background_color = Color.BLACK if not current_hero.is_empty() else Color(0.16, 0.17, 0.19)
	var t0 := Time.get_ticks_msec()
	var w: Dictionary = _world_layout(g, name)
	if w.is_empty():
		_status("%s: %s" % [name, g.call("get_error")])
		return
	_clear_model()
	shown_world = name
	script_entries = []
	if power_scripts != null:
		power_scripts.call("world_changed")
	population_due = {}
	var due_areas := {}  # its level areas' populations, once the hero stands in it
	if w.has("dungeon"):  # a generated level: the level areas of its placed pieces
		for p: Dictionary in (w["dungeon"] as Dictionary).get("placed", []):
			if int(p.get("area", -1)) > 0:
				due_areas[String(g.call("sno_name", LevelAreas.GROUP_AREA, int(p["area"])))] = true
	else:
		for sc: Dictionary in w.get("scenes", []):
			for a: String in sc.get("level_areas", []):
				due_areas[a.get_file().get_basename()] = true
	due_areas.erase("")
	if not due_areas.is_empty():
		population_due = {"world": name, "areas": due_areas.keys()}
	var root := Node3D.new()
	root.name = "World"
	fade_parts.clear()
	fade_bodies.clear()
	fade_boxes.clear()
	fade_cells.clear()
	faded.clear()
	var lines := ["World %s" % name]
	var scenes: Array = w.get("scenes", [])
	if scenes.is_empty():
		lines.append("no scene list%s" % (" (a generated world: %d generators)" % int(w.get("generators", 0))
				if int(w.get("generated", 0)) != 0 or int(w.get("generators", 0)) > 0 else ""))
	var terrain := 0
	var box := AABB()
	var first := true
	var built := 0
	area_boxes.clear()
	hero_area = ""
	if quests != null:
		quests.set("area", "")  # (the next one the hero stands in is told to the quests)
	hero_scene = ""
	_start_ahead(scenes, w.get("markers", []))
	_start_navigation(scenes)
	for s: Dictionary in scenes:
		built += 1
		_loading_tick(0.45 * built / maxf(scenes.size(), 1.0))
		var piece := _world_piece(g, String(s.get("appearance", "")), [])
		if piece == null:
			continue
		piece.transform = Transform3D(_basis_of(s["rotation"]), s["position"])
		piece.name = String(s.get("scene", s.get("appearance", "Scene"))).get_file().get_basename()
		add_named(root, piece)  # a scene placed twice: its name and a number
		for mi: MeshInstance3D in ModelLoader.find_all(piece, "MeshInstance3D"):
			if not _is_foliage(mi):
				fade_parts.append(mi)  # its bounds measured once it stands in the tree (_fade_between)
		terrain += 1
		if s.has("centre"):  # the scene's bounds (centre, half extent), moved as its mesh is
			var b := AABB(s["centre"] - s["half_extent"], s["half_extent"] * 2.0)
			b = piece.transform * b
			box = b if first else box.merge(b)
			first = false
			var las: Array = s.get("level_areas", [])
			area_boxes.append([b, String(las[0]) if not las.is_empty() else "", String(s.get("scene", "")),
					String(s.get("music", "")), String(s.get("ambient", ""))])  # its own music and ambience
	var placed := 0
	var no_mesh := 0
	var others := 0
	var conditional := 0
	var gizmos := {}  # marker kind -> positions of the markers that are not actors
	var game_lights: Array = []  # the light markers that name a .lit
	var particle_marks: Array = []  # the particle markers (type 7)
	event_stand_ins.clear()
	start_points.clear()
	first_start = {}
	town_waypoints.clear()
	here_waypoints.clear()
	here_waypoint_turns.clear()
	ways.clear()
	map_marks.clear()
	way_target = {}
	save_points.clear()
	turn_targets.clear()
	particle_counts = [0, 0]
	hearth_spot = {}
	range_portals.clear()
	boss_fallen = false
	boss_fight_of = ["", {}]
	portal_piece = null
	portal_config.listed.clear()
	traps.clear()
	var animated := 0
	var symbols := 0
	var actor_apps := {}
	var marks: Array = _campaign_marks(_resolve_encounters(g, name,
			_resolve_gizmo_locations(g, name, scenes, w.get("markers", []))))
	_find_waypoints(g, name, scenes, marks)
	var marked := 0
	for m: Dictionary in marks:
		marked += 1
		_loading_tick(0.45 + 0.45 * marked / maxf(marks.size(), 1.0))
		var actor := String(m.get("actor", ""))
		if actor.is_empty():
			others += 1
			if int(m.get("type", -1)) == MARKER_MINIMAP:
				map_marks.append(m)
			var kind := _marker_kind(int(m.get("type", -1)))
			if not gizmos.has(kind):
				gizmos[kind] = []
			gizmos[kind].append(m["position"])
			if not String(m.get("light", "")).is_empty():
				game_lights.append(m)
			if int(m.get("type", -1)) == MARKER_PARTICLE:
				particle_marks.append(m)
			continue
		if not actor_apps.has(actor):
			var info: Dictionary = g.call("actor_info", actor) if g.call("has", actor) else {}
			actor_apps[actor] = [String(info.get("appearance", "")), info.get("looks", []),
					_tagged_animation(info, STANDING_TAGS),
					_tagged_animation(info, MOVING_TAGS) if int(info.get("type", 0)) in
							[ACTOR_MONSTER, ACTOR_CRITTER] else "",
					int(info.get("type", 0)) in [ACTOR_MONSTER, ACTOR_CRITTER],
					_designer_only(info, actor), _blocking_box(info), _standing_particles(info), _standing_lights(info),
					_hilight_particles(info), _proxy_portal(g, info),
					int(info.get("type", 0)) == ACTOR_GIZMO and int(info.get("gizmo_type", -1)) in PORTAL_GIZMOS,
					int(info.get("gizmo_type", -1)) if int(info.get("type", 0)) == ACTOR_GIZMO else -1,
					int(info.get("type", 0)) == ACTOR_CRITTER]
		# a creature or thing of the other mode (tags Disabled in Story Mode Games 0x806, Disabled In
		# Open World Games 0x80805, d3sno): left out, as the game leaves it (Gluttony's adventure copy
		# beside the story's); portals are weighed below
		var mode_tags: Dictionary = m.get("tags", {})
		if not actor_apps[actor][11] and int(mode_tags.get(0x80805 if adventure_mode else 0x806, 0)) != 0:
			continue
		var entry := {"m": m, "piece": null}  # for the scripts (scripting.gd), drawn or not
		script_entries.append(entry)
		var marker_name := actor.get_file().get_basename()
		if String(m.get("dest_world", "")).is_empty() and actor_apps[actor][12] in [BossLib.GIZMO_BOSS_PORTAL,
				GIZMO_TOWN_PORTAL]:
			m = _boss_portal_mark(g, actor, m, int(actor_apps[actor][12]))
			entry["m"] = m
		if actor_apps[actor][11]:  # a portal: left out unless the story or the hero opens it
			var out := _portal_left_out(g, actor, m)
			if out == "hearth":  # where the hero's town portal stands in the town
				hearth_spot = {"position": m["position"], "rotation": m["rotation"]}
			var pkey := PortalConfigLib.key_of(actor, m["position"])
			portal_config.listed.append({"key": pkey, "actor": actor, "dest": String(m.get("dest_world", "")), "out": out})
			if not portal_config.wanted(name, pkey, out):  # the developer tools can switch it on or off
				symbols += 1
				continue
			var dest := portal_config.dest_of(name, pkey, String(m.get("dest_world", "")))
			if not out.is_empty() or dest != String(m.get("dest_world", "")):  # shown by the tools: it leads
				m = m.duplicate()
				var tags: Dictionary = (m.get("tags", {}) as Dictionary).duplicate()
				tags.erase(0x806)
				m["tags"] = tags
				m["quest_range"] = ""
				if dest != String(m.get("dest_world", "")):
					m["dest_world"] = dest
					m["entrance"] = -1
				entry["m"] = m  # the scripts too: not hidden by its quest range
		if not String(m.get("dest_world", "")).is_empty():
			_add_way(m)
		elif int((m.get("tags", {}) as Dictionary).get(0x80a01, 0)) != 0:
			# World To Choose set, no Specified World (the ladder out of Adria's cellar): back to the
			# world the hero came from (our reading; d3sno does not name the method's values), kept in
			# the save; a save from before that kept it goes back to the town
			var here := String(current_hero.get("world", ""))
			var came := String(current_hero.get("came_from", ""))
			var to := came if not came.is_empty() and came != here else FIRST_WORLD
			if to != here:
				var back := m.duplicate()
				back["dest_world"] = to
				_add_way(back)
		if marker_name == "Savepoint" and (m.get("tags", {}) as Dictionary).has(0x80a80):
			save_points.append({"position": m["position"], "number": int(m["tags"][0x80a80]),
					"quest_range": String(m.get("quest_range", ""))})
		if marker_name == START_MARKER:
			start_points.append(m)
		elif marker_name == FIRST_START_MARKER and int((m.get("tags", {}) as Dictionary).get(0x80a04, -1)) == 0:
			first_start = m
		elif marker_name == FIRST_START_MARKER and m.has("dest_entrance"):
			start_points.append(m)  # a team start that bears an entrance (the inn's front door, 172)
		elif marker_name.begins_with(TOWN_WAYPOINT):
			town_waypoints.append(m["position"])
		if actor_apps[actor][5]:
			symbols += 1  # its mesh (a large clear sphere and the like) would hide the place
			continue
		var app: String = actor_apps[actor][0]
		# a plant or a thing that only stands (or sways): its model is put in when the camera comes
		# near (_fill_far); its node, where it stands, is there from the start for all that asks
		var later := not app.is_empty() and _filled_later(g, actor, actor_apps[actor], m)
		var later_lib: AnimationLibrary = null
		var piece: Node3D = null
		if later:
			var template := _piece_template(g, app, actor_apps[actor][1], actor)
			if template != null:
				piece = Node3D.new()
				piece.set_meta("far", true)
				later_lib = _world_library(g, template, app, actor_apps[actor][2], actor_apps[actor][3])
		else:
			piece = _world_piece(g, app, actor_apps[actor][1], actor) if not app.is_empty() else null
		if piece == null:
			no_mesh += 1
			continue
		var scale := float(m.get("scale", 1.0))
		piece.transform = Transform3D(_basis_of(m["rotation"]).scaled(Vector3(scale, scale, scale)), m["position"])
		piece.name = actor.get_file().get_basename()
		piece.set_meta("actor", actor)
		piece.set_meta("app", app)
		piece.set_meta("creature", actor_apps[actor][4])  # a monster or a critter
		var team_index := int((m.get("tags", {}) as Dictionary).get(TAG_MARKER_TEAM, 0))
		if team_index > 0:  # its marker's Team Index (0 or none: its actor's DefaultTeam, _natural_team)
			piece.set_meta("team", team_index)
		add_named(root, piece)  # its actor's name; the second and later ones numbered (Name2)
		entry["piece"] = piece
		if (actor_apps[actor][11] or actor_apps[actor][12] == BossLib.GIZMO_BOSS_PORTAL) and not actor_apps[actor][10] \
				and not String(m.get("quest_range", "")).is_empty():
			# a portal drawn as such (not a doorway's stand-in slab)
			# shown while its quest range holds (a boss portal: while it leads somewhere)
			range_portals.append([piece, String(m["quest_range"]), String(m.get("encounter", ""))])
			piece.visible = _range_portal_shown(range_portals.back())
		var listed := false  # in world_actors: a fresh piece is not, so no search of a long list
		if traps.consider(g, piece, m) and _gizmo_of(piece) in BREAKABLE_GIZMOS:
			world_actors.append(piece)  # a trap the hero breaks: pointed at and struck
			listed = true
		if actor.get_file().containsn("stash") and _gizmo_of(piece) == GIZMO_STASH and not listed:
			world_actors.append(piece)  # the stash: pointed at and clicked
			listed = true
		for e: Array in actor_apps[actor][7]:
			_attach_stand_in(g, piece, app, e)
		if actor_apps[actor][10]:  # the slab is not drawn; the piece stays to be pointed at
			for mi: MeshInstance3D in ModelLoader.find_all(piece, "MeshInstance3D"):
				mi.visible = false
			piece.set_meta("proxy", true)
		var hilights: Array = []
		for e: Array in actor_apps[actor][9]:
			var node := _attach_stand_in(g, piece, app, e)
			if node != null:
				event_stand_ins.erase(node)  # shown only under the pointer, not by the particles switch
				node.visible = false
				hilights.append(node)
		if not hilights.is_empty():
			piece.set_meta("hilight", hilights)
			if not listed:
				world_actors.append(piece)
				listed = true
		for e: Array in actor_apps[actor][8]:  # lit like a light marker, at the hardpoint's place
			game_lights.append({"light": e[0], "rotation": m["rotation"],
					"position": piece.transform * _hardpoint_position(g, app, e[1])})
		if not actor_apps[actor][6].is_empty():
			blockers.append({"piece": piece, "box": actor_apps[actor][6], "keys": []})
		if later:
			far_pieces.append([piece, app, actor, later_lib, listed, m["position"], scale])
			animated += int(later_lib != null)
			placed += 1
			conditional += int(bool(m.get("conditional", false)))
			continue
		if not listed and not ModelLoader.find_all(piece, "Skeleton3D").is_empty():
			world_actors.append(piece)
		var walk: String = actor_apps[actor][3]
		if actor_apps[actor][4]:
			_move_body(piece)
		# A portal stands as modelled, facing along its marker: the town portal's idle and open
		# animations hold its frame turned 44 degrees and tipped 10 (our choice, against that data; its
		# swirl is in its textures' scroll)
		if not actor_apps[actor][11] and _play_world_animation(g, piece, app, actor_apps[actor][2], walk):
			animated += 1
			if not walk.is_empty() and world_players.back().has_animation(&"walk"):
				wanderers.append({"piece": piece, "player": world_players.back(), "home": m["position"],
						"path": PackedVector3Array(), "rest": randf() * 4.0, "area": -1, "scale": scale})
			elif actor_apps[actor][4] and _foe(piece) and world_players.back().has_animation(&"idle"):
				# a foe with no walk (Belial's true form, a rooted boss or turret): it fights where it
				# stands, turning and using its powers, never moving (ours)
				var still: AnimationPlayer = world_players.back()
				var lib: AnimationLibrary = still.get_animation_library(&"")
				if not lib.has_animation(&"walk"):
					lib.add_animation(&"walk", still.get_animation(&"idle"))
				wanderers.append({"piece": piece, "player": still, "home": m["position"], "rooted": true,
						"path": PackedVector3Array(), "rest": randf() * 4.0, "area": -1, "scale": scale})
		placed += 1
		conditional += int(bool(m.get("conditional", false)))
	_place_gizmos(root, gizmos)
	_marker_view_row(root, w.get("markers", []))
	_veil_box(root)
	if not lightmapped.is_empty():
		var lit := CheckBox.new()
		lit.text = "Baked light: lightmaps (%d materials)" % lightmapped.size()
		lit.button_pressed = lightmap_strength > 0.0
		lit.toggled.connect(func(on: bool) -> void:
			lightmap_strength = 1.0 if on else 0.0
			for m in lightmapped:
				m.set_shader_parameter("lightmap_strength", lightmap_strength))
		world_box.add_child(lit)
	var lit := _place_game_lights(g, root, game_lights)
	_add_stand_ins(g, root, particle_marks)
	_language_row(g)
	_loading_tick(0.92)
	_stop_ahead()
	lines.append(_place_navigation(g, root, scenes))
	if walker != null:  # the models about where the hero stands, before the world shows
		_fill_far(walker.position, FILL_REACH)
	_settle_wanderers()
	if not wanderers.is_empty():
		lines.append("Wandering: %d monsters and critters walk around their place on the walkable ground" %
				wanderers.size())
	if not game_lights.is_empty():
		lines.append("Lights: %d of %d light markers lit (%d directional or unreadable left out)" % [lit,
				game_lights.size(), game_lights.size() - lit])
	lines.append("Scenes: %d listed, %d meshes placed, %d not found" % [scenes.size(), terrain,
			int(w.get("missing_scenes", 0))])
	lines.append("Actors: %d placed (%d in conditional sets), %d without a mesh, %d designer symbols, server props, spawners and triggers not drawn; %d other markers" % [
			placed, conditional, no_mesh, symbols, others])
	lines.append("Animated: %d actors play their standing animation (%d animations bound)" % [animated,
			world_anims.values().filter(func(l: Variant) -> bool: return l != null).size()])
	lines.append("Marker sets not found: %d, unreadable files: %d" % [int(w.get("missing_sets", 0)),
			int(w.get("unread", 0))])
	lines.append("read straight from the game folder in %d ms" % (Time.get_ticks_msec() - t0))
	_start_world_sound(g, w)
	if weather != null:
		weather.call("start", g, w, name)
	var axes := ModelLoader.up_axis_root("+z")
	holder.add_child(axes)
	axes.add_child(root)
	model = root
	_play_observer(g, name)
	if walker != null:
		surface_root = null
		surface_at(walker)  # the world's surfaces listed now, while it loads
	camera.set_iso(axes.transform * box if not first else AABB(Vector3(-10, 0, -10), Vector3(20, 2, 20)))
	if walker != null:
		camera.follow_node(walker)
		lines.append("The camera follows the hero; only C or its switch unpins and pins it")
	lines.append("Isometric camera: drag or W/A/S/D to move, wheel to zoom, Q/E to turn, F to frame")
	info_label.text = "
".join(lines)
	_viewer_status(name)  # a game shows the area's name on the map instead


## Marker kinds drawn as dots, by marker type (d3sno `world.MARKER_TYPES`): name and colour.
const MARKER_KINDS := {
	"light": ["Lights", Color(1.0, 0.85, 0.2)],
	"effect": ["Particles and effects", Color(1.0, 0.45, 0.1)],
	"sound": ["Sounds", Color(0.3, 0.6, 1.0)],
	"encounter": ["Encounters and adventures", Color(0.95, 0.2, 0.2)],
	"location": ["Gizmo and other locations", Color(0.3, 0.9, 0.35)],
	"other": ["Other markers", Color(0.75, 0.75, 0.75)],
}


## The game's particle systems at the particle markers (ParticleSystem, read natively), our own fire,
## embers, smoke, glow and mist (StandIns) where a file cannot be drawn, under one switch.
const MARKER_PARTICLE := 7
const MARKER_MINIMAP := 28  # MARKERTYPE_MINIMAP (d3sno): a map mark (minimap.gd)
var map_marks: Array = []   # the world's minimap markers
var event_stand_ins: Array[Node3D] = []  # stand-ins an actor's events put on it
var app_hardpoints := {}  # appearance -> its hardpoints by name hash


## The particle systems an actor puts on itself from the start: its events that add an object
## (trigger kind 0) of attach kind 1 (a particle system) on message 1000, as [particle file,
## hardpoint hash, scale]. That message 1000 means "from the start" is our own reading: it is by far
## the most common message of such events, and the burning roofs of trOUT_TownAttack (actors
## trOut_TownAttack_RoofFire*) put their flames, embers and smoke on with it.
const MESSAGE_FROM_START := 1000
static func _standing_particles(info: Dictionary) -> Array:
	var out: Array = []
	for e: Dictionary in info.get("events", []):
		if int(e["message"]) == MESSAGE_FROM_START and int(e["trigger"]) == 0 and int(e["attach"]) == 1 \
				and not String(e["file"]).is_empty():
			out.append([String(e["file"]), int(e["hardpoint"]), float(e["scale"])])
	return out


## The particles an actor puts on itself when highlighted (message 1001, a portal's brighter sparks and
## rays under the pointer), as [particle file, hardpoint hash, scale].
static func _hilight_particles(info: Dictionary) -> Array:
	var out: Array = []
	for e: Dictionary in info.get("events", []):
		if int(e["message"]) == MESSAGE_HILIGHT and int(e["trigger"]) == 0 and int(e["attach"]) == 1 \
				and not String(e["file"]).is_empty():
			out.append([String(e["file"]), int(e["hardpoint"]), float(e["scale"])])
	return out


## A portal whose mesh is only a grey stand-in (grey.tex: g_Portal_ArchTall's slab): the game shows its
## sparks, rays and light, not the slab (our reading: grey.tex is the editor's placeholder grey).
static func _proxy_portal(g: Object, info: Dictionary) -> bool:
	if int(info.get("type", 0)) != ACTOR_GIZMO or int(info.get("gizmo_type", -1)) not in PORTAL_GIZMOS:
		return false
	var app := String(info.get("appearance", ""))
	if app.is_empty() or not g.call("has", app):
		return false
	var parts: Array = (g.call("appearance_info", app) as Dictionary).get("parts", [])
	return not parts.is_empty() and parts.all(func(p: Dictionary) -> bool:
		return Array(p.get("diffuse", [])).all(func(d: String) -> bool: return d.get_file().to_lower() == "grey.tex"))


## The lights an actor puts on itself from the start (its lanterns, a portal's glow): events
## on message 1000 that add an object (trigger kind 0) of attach kind 2 (a light), as [light
## file, hardpoint hash].
static func _standing_lights(info: Dictionary) -> Array:
	var out: Array = []
	for e: Dictionary in info.get("events", []):
		if int(e["message"]) == MESSAGE_FROM_START and int(e["trigger"]) == 0 and int(e["attach"]) == 2 \
				and not String(e["file"]).is_empty():
			out.append([String(e["file"]), int(e["hardpoint"])])
	return out


## Where a hardpoint (by its name hash) sits in the appearance's model space: the origin when the
## appearance lacks it.
func _hardpoint_position(g: Object, app: String, hash: int) -> Vector3:
	if not app_hardpoints.has(app):
		var by := {}
		for hp: Dictionary in (g.call("appearance_info", app) as Dictionary).get("hardpoints", []):
			by[int(hp["hash"])] = hp
		app_hardpoints[app] = by
	return app_hardpoints[app].get(hash, {}).get("position", Vector3.ZERO)


## A stand-in for one of those particles, at its hardpoint's place on the actor (upright; at the
## actor's own place when the appearance lacks the hardpoint).
func _attach_stand_in(g: Object, piece: Node3D, app: String, e: Array) -> Node3D:
	var scale: float = e[2] if e[2] > 0.0 else 1.0
	var node := _particle_node(g, String(e[0]), scale)
	if node == null:
		return null
	node.position = _hardpoint_position(g, app, int(e[1]))
	piece.add_child(node)
	if node.get_script() == ParticleSystem:
		if String(e[0]).get_file().to_lower().contains("lightrays"):  # a passage's rays (g_Portal_*Lightrays)
			node.set_length(PASSAGE_RAYS_LONGER, PASSAGE_RAYS_BRIGHTER, PASSAGE_RAYS_FAN, PASSAGE_RAYS_WIDEN)
		node.emit_from(piece)
		node.start()
	event_stand_ins.append(node)
	return node
## A passage's (door's, portal's) rays drawn this many times as long, so the way out shows from a
## camera that sees little of the doorway (ours).
const PASSAGE_RAYS_LONGER := 5.0
const PASSAGE_RAYS_BRIGHTER := 8.0  # and this many times as bright, not softened by the ground
const PASSAGE_RAYS_FAN := 0.5       # and spread like a fan: each ray turned up to this (radians, ~30 deg)
const PASSAGE_RAYS_WIDEN := 1.0     # and up to twice as wide at its far end
const StandIns := preload("res://viewer/stand_ins.gd")
const ParticleSystem := preload("res://viewer/particle_system.gd")
const UiDialogLib := preload("res://viewer/ui_dialog.gd")
const TrailsLib := preload("res://viewer/trails.gd")
var trails: Node3D = null


## One of the game's effects put down at `at` (game space, turned `yaw`, sized `scale`), under the world:
## a particle file, or an actor: its model (unless an emitter or hardpoint stand-in), playing its
## standing animation (else its first) from the start, and the particles it puts on itself from the
## start. Null when nothing of it can be drawn. The caller frees it.
const EFFECT_STAND_INS := ["emitter", "mrhardpoint"]
## Actor type 3 (the affixes' and powers' shapes of light: a ring's glow, a ground geo, a sphere): its
## model is drawn added to what is behind it, unlit, with its own texture. Our reading: the game's FX
## material for them is not read, and drawn plain they stand as opaque white or blue shapes.
const EFFECT_GEO_ACTOR := 3


const GLOW_SHADER := preload("res://viewer/glow.gdshader")
## An alpha layer (the second of a LAYER_SLOTS pair) whose colour layer is not in the material is a wipe
## across the glow (viewer/glow.gdshader), moved by its scroll.
func _glow_materials(piece: Node3D) -> void:
	var g := _native_game()
	for mi: MeshInstance3D in piece.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var slots: Dictionary = mi.get_meta("slots", {})
		var scrolls: Dictionary = mi.get_meta("scrolling", {})
		var wipe: Texture2D = null
		var wipe_uv := Vector4(1, 1, 0, 0)
		for pair: Array in LAYER_SLOTS:
			if wipe == null and slots.has(pair[1]) and not slots.has(pair[0]) and g != null:
				wipe = texture_cache.get(slots[pair[1]])
				if wipe == null:
					wipe = _texture_ready(g, String(slots[pair[1]]))
					if wipe != null:
						texture_cache[slots[pair[1]]] = wipe
				var sc: Dictionary = scrolls.get(pair[1], {})
				var at: Vector2 = sc.get("scale", Vector2.ONE)
				var speed: Vector2 = sc.get("speed", Vector2.ZERO) * 60.0  # per tick
				wipe_uv = Vector4(at.x if at.x != 0.0 else 1.0, at.y if at.y != 0.0 else 1.0, speed.x, speed.y)
		for s in mi.mesh.get_surface_count():
			var m := mi.get_surface_override_material(s)
			var glow := ShaderMaterial.new()
			glow.shader = GLOW_SHADER
			glow.set_shader_parameter("albedo_tex", (m as StandardMaterial3D).albedo_texture if m is StandardMaterial3D else null)
			if wipe != null:
				glow.set_shader_parameter("use_wipe", true)
				glow.set_shader_parameter("wipe_tex", wipe)
				glow.set_shader_parameter("wipe_from_alpha", wipe.get_image() != null and wipe.get_image().detect_alpha() != Image.ALPHA_NONE)
				glow.set_shader_parameter("wipe_uv", wipe_uv)
			mi.set_surface_override_material(s, glow)
func effect_at(file: String, at: Vector3, yaw := 0.0, scale := 1.0, quiet := false) -> Node3D:
	var g := _native_game()
	if g == null or walker == null or not is_instance_valid(walker) or not g.call("has", file):
		return null
	var root := Node3D.new()
	root.name = file.get_file().get_basename().validate_node_name()
	root.transform = Transform3D(Basis(Vector3(0, 0, 1), yaw).scaled(Vector3.ONE * scale), at)
	walker.get_parent().add_child(root)
	if file.ends_with(".prt"):
		var node := _particle_node(g, file, 1.0)
		if node != null:
			root.add_child(node)
			if node.get_script() == ParticleSystem:
				node.start()
	else:
		var info: Dictionary = g.call("actor_info", file)
		var app := String(info.get("appearance", ""))
		var stand_in := EFFECT_STAND_INS.any(func(s: String) -> bool: return app.get_file().to_lower().begins_with(s))
		var piece: Node3D = null
		if not app.is_empty() and not stand_in and g.call("has", app):
			piece = _world_piece(g, app, info.get("looks", []), file)
		if piece != null:
			root.add_child(piece)
			if int(info.get("type", 0)) == EFFECT_GEO_ACTOR:
				_glow_materials(piece)
			var ani := _tagged_animation(info, STANDING_TAGS)
			if ani.is_empty() and not (info.get("animations", []) as Array).is_empty():
				ani = String(info["animations"][0]["name"])
			if _play_world_animation(g, piece, app, ani):
				var player: AnimationPlayer = world_players.pop_back()  # its own: it is freed with the effect
				player.seek(0.0, true)
		for e: Dictionary in info.get("events", []):  # its sounds as it comes (message 1000, trigger 0 or 25)
			var sound := String(e["file"])
			if int(e["message"]) == MESSAGE_FROM_START and int(e["attach"]) == 3 and int(e["trigger"]) in [0, 25] \
					and sound.ends_with(".snd") and sfx != null and not quiet:
				sfx.call("play_at", sound, root.global_position)
		for e: Array in _standing_particles(info):
			var node := _particle_node(g, String(e[0]), e[2] if e[2] > 0.0 else 1.0)
			if node == null:
				continue
			node.position = _hardpoint_position(g, app, int(e[1])) if piece != null else Vector3.ZERO
			(piece if piece != null else root).add_child(node)
			if node.get_script() == ParticleSystem:
				if piece != null:
					node.emit_from(piece)
				node.start()
	if root.get_child_count() == 0:
		root.queue_free()
		return null
	return root
var particle_infos := {}  # particle file -> D3Game.particle_info
var particle_textures := {}  # texture name -> [Texture2D, its frames as Rect2s] (or [] unreadable)
var particle_counts := [0, 0]  # game systems, our stand-ins: of the world shown


## A particle file's effect: the game's own system (viewer/particle_system.gd, read natively as d3sno's
## render view) when it can be drawn, else our stand-in chosen by its name, else null.
const PARTICLE_ACTORS := 1  # a particle system's kind whose particles are actors (d3sno particle kind)
const ActorParticles := preload("res://viewer/actor_particles.gd")
var actor_particle_depth := 0


func _particle_node(g: Object, file: String, scale: float) -> Node3D:
	if not particle_infos.has(file):  # read once per file (a torch's flame is on every torch)
		var ready: Variant = _ahead_take("prt:" + file)
		particle_infos[file] = ready if ready is Dictionary else g.call("particle_info", file)
	var node: Node3D = ParticleSystem.build(g, file, func(tex: String) -> Array: return _particle_texture(g, tex),
			particle_infos[file])
	var info: Dictionary = particle_infos[file]
	if node == null and int(info.get("kind", 0)) == PARTICLE_ACTORS and actor_particle_depth < 2 \
			and not String(info.get("actor", "")).is_empty():
		# a system whose particles are actors (kind 1: Tempest Rush's rush of air, a trail's pieces): its
		# actor shown where the system is, with its look, animation and own particles, for the system's
		# life, as the particles that live at once (viewer/actor_particles.gd), each the particle scale's
		# size (ours: the system's scale left out, it would draw Tempest Rush's glowing staff 1.7 times
		# the staff)
		var holder := ActorParticles.new()
		var curves: Dictionary = info.get("curves", {})
		var copies := holder.read(curves, int(info.get("emitter_type", 1)))
		var size := ActorParticles._first(curves.get("particle_scale"), 1.0)
		actor_particle_depth += 1
		for k in copies:
			var one := effect_at(String(info["actor"]), Vector3.ZERO, 0.0, 1.0, k > 0)  # its sounds once
			if one != null:
				one.get_parent().remove_child(one)
				one.scale = Vector3.ONE * size
				holder.add_child(one)
		actor_particle_depth -= 1
		if holder.get_child_count() > 0:
			holder.scale = Vector3.ONE * scale
			particle_counts[0] += 1
			holder.name = file.get_file().get_basename().validate_node_name()
			return holder
		holder.free()
	if node != null:
		particle_counts[0] += 1
	else:
		node = StandIns.make(StandIns.kind_of(file.get_file()), scale)
		if node == null:
			return null
		particle_counts[1] += 1
	if node.get_script() == ParticleSystem:
		node.scale = Vector3.ONE * scale
	node.name = file.get_file().get_basename().validate_node_name()
	return node


func _particle_texture(g: Object, name: String) -> Array:
	if not particle_textures.has(name):
		var image: Image = g.call("texture", name) if g.call("has", name) else null
		if image == null:
			particle_textures[name] = []
		else:
			image.generate_mipmaps()
			var info: Dictionary = g.call("texture_info", name)
			particle_textures[name] = [ImageTexture.create_from_image(image), info.get("frames", []), name]
	return particle_textures[name]


## The world's particle markers are kept in a grid of PARTICLE_CELL cells and made only near the camera's
## target (within LIVE_REACH and a cell, at most PARTICLE_BUDGET a frame), freed when it leaves them: the
## Bogs hold 17 000 grass systems, made all at once they took half a minute to load and 300 ms a frame.
const PARTICLE_CELL := 40.0
const PARTICLE_BUDGET := 150
var particle_group: Node3D = null
var particle_cells := {}   # cell -> [[file, scale, position, rotation or null]]
var particle_made := {}    # cell -> the nodes made for it


func _add_stand_ins(g: Object, root: Node3D, marks: Array) -> void:
	var group := Node3D.new()
	group.name = "Particles"
	particle_group = group
	particle_cells.clear()
	particle_made.clear()
	var files := {}
	for m: Dictionary in marks:
		var key := Vector2i(int(m["group"]), int(m["handle"]))
		if not files.has(key):
			files[key] = "Particle" + char(92) + String(g.call("sno_name", key.x, key.y)) + ".prt"
		var at: Vector3 = m["position"]
		var cell := Vector2i(floori(at.x / PARTICLE_CELL), floori(at.y / PARTICLE_CELL))  # the world's z is up
		if not particle_cells.has(cell):
			particle_cells[cell] = []
		(particle_cells[cell] as Array).append([files[key], float(m.get("scale", 1.0)), at, m.get("rotation")])
	root.add_child(group)
	var box := CheckBox.new()
	box.text = "Particles: %d markers, made near the camera (%d on actors)" % [marks.size(), event_stand_ins.size()]
	box.tooltip_text = "The game's particle systems (.prt, our simulation of d3sno's description); our own fire, smoke and mist where a file cannot be drawn"
	box.button_pressed = true
	box.toggled.connect(func(on: bool) -> void:
		group.visible = on
		for n in event_stand_ins:
			if is_instance_valid(n):
				n.visible = on)
	world_box.add_child(box)
	particles_box = box
	if bool(_setting("low_fx", false)):
		box.button_pressed = false


## Makes the particle markers' systems in the cells near the camera's target, frees those of cells left.
func _stream_particles() -> void:
	if particle_group == null or not is_instance_valid(particle_group) or not particle_group.is_inside_tree():
		return
	var c := particle_group.to_local(ParticleSystem.centre)
	var r := LIVE_REACH + PARTICLE_CELL
	var lo := Vector2i(floori((c.x - r) / PARTICLE_CELL), floori((c.y - r) / PARTICLE_CELL))
	var hi := Vector2i(floori((c.x + r) / PARTICLE_CELL), floori((c.y + r) / PARTICLE_CELL))
	for cell: Vector2i in particle_made.keys():
		if cell.x < lo.x - 1 or cell.x > hi.x + 1 or cell.y < lo.y - 1 or cell.y > hi.y + 1:
			for n: Node in particle_made[cell]:
				if is_instance_valid(n):
					n.queue_free()
			particle_made.erase(cell)
	var budget := PARTICLE_BUDGET
	var g: Object = null
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			var cell := Vector2i(x, y)
			if particle_made.has(cell) or not particle_cells.has(cell):
				continue
			if budget <= 0:
				return
			if g == null:
				g = _native_game()
				if g == null:
					return
			var made: Array = []
			for e: Array in particle_cells[cell]:
				var node := _particle_node(g, String(e[0]), float(e[1]))
				if node == null:
					continue
				node.position = e[2]
				if e[3] != null:
					node.quaternion = _basis_of(e[3]).get_rotation_quaternion()
				particle_group.add_child(node)
				if node.get_script() == ParticleSystem:
					node.start()
				made.append(node)
			budget -= maxi(made.size(), 1)
			particle_made[cell] = made


## An encounter (.enc, SNO group 15): after a 16-byte header, a (offset, size) pair at 0x28 (from
## byte 16) of 16-byte options: the actor's SNO (-1: nothing), its weight, two values not read (our
## reading of the data). Cached by handle: [[actor path or "", weight]].
const MARKER_ENCOUNTER := 10
var encounter_options := {}


func _encounter_options(g: Object, handle: int) -> Array:
	if encounter_options.has(handle):
		return encounter_options[handle]
	var out: Array = []
	var name := String(g.call("sno_name", 15, handle))
	var path := "Encounter\\" + name + ".enc"
	if not name.is_empty() and g.call("has", path):
		var b: PackedByteArray = g.call("read", path)
		if b.size() >= 0x30:
			var at := 16 + b.decode_s32(0x28)
			var size := b.decode_s32(0x2c)
			for k in range(0, size, 16):
				if at + k + 8 > b.size():
					break
				var sno := b.decode_s32(at + k)
				var weight := maxi(b.decode_s32(at + k + 4), 0)
				var actor := String(g.call("sno_name", 1, sno)) if sno >= 0 else ""
				out.append(["Actor\\" + actor + ".acr" if not actor.is_empty() else "", weight])
	encounter_options[handle] = out
	return out


## The world's encounter markers (type 10) as the actors they roll (by their weights; "nothing" may
## win): the same for a hero each time (seeded by the hero, the world and the marker). The roll per
## marker and its seed are ours.
func _resolve_encounters(g: Object, world: String, marks: Array) -> Array:
	var out: Array = []
	var base := hash(String(current_hero.get("id", "")) + world) ^ int((current_hero.get("dungeons", {}) as Dictionary).get(world, 0))
	var rolled := 0
	for m: Dictionary in marks:
		if int(m.get("type", -1)) != MARKER_ENCOUNTER or int(m.get("group", -1)) != 15 or not String(m.get("actor", "")).is_empty():
			out.append(m)
			continue
		var options := _encounter_options(g, int(m.get("handle", -1)))
		var total := 0
		for o: Array in options:
			total += int(o[1])
		if total <= 0:
			out.append(m)
			continue
		var rng := RandomNumberGenerator.new()
		rng.seed = base ^ int(m.get("hash", 0)) * 2654435761
		var roll := rng.randi_range(0, total - 1)
		var actor := ""
		for o: Array in options:
			roll -= int(o[1])
			if roll < 0:
				actor = String(o[0])
				break
		if actor.is_empty() or not g.call("has", actor):
			continue  # this time, nothing
		var a := m.duplicate()
		a["actor"] = actor
		a["type"] = 0
		a["encounter"] = int(m.get("handle", -1))
		out.append(a)
		rolled += 1
	return out


static func _marker_kind(type: int) -> String:
	match type:
		1:
			return "light"
		7, 31:  # particle, effect group
			return "effect"
		4, 6:  # audio volume, ambient sound
			return "sound"
		10, 14:  # encounter, adventure
			return "encounter"
	return "location" if type >= 50 and type <= 101 else "other"


## A dot at each marker that is not an actor, one multimesh per kind, and a check box per kind
## in the right panel to show it (hidden at first).
func _place_gizmos(root: Node3D, gizmos: Dictionary) -> void:
	for child in world_box.get_children():
		child.queue_free()
	if gizmos.is_empty():
		return
	var title := Label.new()
	title.text = "Markers that are not actors"
	world_box.add_child(title)
	var sphere := SphereMesh.new()
	sphere.radius = 0.006  # with fixed_size: the same size on screen at any zoom
	sphere.height = 0.012
	sphere.radial_segments = 8
	sphere.rings = 4
	for kind: String in MARKER_KINDS:
		if not gizmos.has(kind):
			continue
		var at: Array = gizmos[kind]
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = MARKER_KINDS[kind][1]
		material.no_depth_test = true  # seen through walls and roofs: most sit inside meshes
		material.render_priority = 1
		material.fixed_size = true
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = sphere
		mm.instance_count = at.size()
		for i in at.size():
			mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, at[i]))
		var dots := MultiMeshInstance3D.new()
		dots.name = "Markers_" + kind
		dots.multimesh = mm
		dots.material_override = material
		dots.visible = false  # shown by its check box: a whole town has thousands
		root.add_child(dots)
		var box := CheckBox.new()
		box.text = "%s (%d)" % [MARKER_KINDS[kind][0], at.size()]
		box.button_pressed = false
		box.add_theme_color_override("font_color", MARKER_KINDS[kind][1])
		box.toggled.connect(func(on: bool) -> void: dots.visible = on)
		world_box.add_child(box)


## A Godot light at each light marker, from its .lit (D3Game.light_info), and a check box for them.
## This is the viewer's own reading of the values, which d3sno does not describe at run time: state A,
## the first node of each path (its minimum); colour and intensity as the light's colour and energy,
## radius as its range; point, point linear and cylindrical lights as omni lights, spot lights as spot
## lights turned as their marker (falloff as the cone's half angle, in radians). Directional lights are
## left out (the viewer keeps its own sun). Returns the lights placed.
func _place_game_lights(g: Object, root: Node3D, markers: Array) -> int:
	var made: Array[Light3D] = []
	for m: Dictionary in markers:
		var light := game_light(g, String(m["light"]))
		if light == null:
			continue
		light.transform = Transform3D(_basis_of(m["rotation"]), m["position"])
		add_named(root, light)
		made.append(light)
	if not made.is_empty():
		var box := CheckBox.new()
		box.text = "Game lights (%d)" % made.size()
		box.button_pressed = true
		box.toggled.connect(func(on: bool) -> void:
			for l in made:
				l.visible = on)
		world_box.add_child(box)
	return made.size()


## A .lit file as a Godot light, as _place_game_lights reads it (also an effect group's lights); null
## for a directional light or none.
func game_light(g: Object, name: String) -> Light3D:
	if not light_infos.has(name):
		light_infos[name] = g.call("light_info", name) if g.call("has", name) else {}
	var info: Dictionary = light_infos[name]
	var states: Array = info.get("states", [])
	var type := int(info.get("type", -1))
	if states.is_empty() or type == 0 or type < 0:
		return null
	var state: Dictionary = states[0]
	var light: Light3D
	if type == 2:
		var spot := SpotLight3D.new()
		spot.spot_range = float(_first_node(state, "radius", 10.0))
		var falloff := float(_first_node(state, "falloff", 0.0))
		spot.spot_angle = rad_to_deg(falloff) if falloff > 0.0 else 45.0
		light = spot
	else:
		var omni := OmniLight3D.new()
		omni.omni_range = float(_first_node(state, "radius", 10.0))
		light = omni
	var colour: Variant = _first_node(state, "color", Color.WHITE)
	light.light_color = colour if colour is Color else Color.WHITE
	light.light_energy = maxf(float(_first_node(state, "intensity", 1.0)), 0.0)
	light.shadow_enabled = false
	light.name = "Light_" + name.get_file().get_basename()
	return light


## The navigation and collision of each scene: the walkable squares as one green overlay, the
## collision triangles as a red one (both off at first, a check box each), and a stand-in that walks
## there: a left click (without dragging) on the ground walks it along an A* path (WalkMap).
## Returns the info line.
func _place_navigation(g: Object, root: Node3D, scenes: Array) -> String:
	var t0 := Time.get_ticks_msec()
	var read: Dictionary = _take_navigation()
	if read.is_empty():  # not read beside the world's building: read now
		read = _while_loading(func() -> Dictionary: return _read_navigation(g, scenes), 0.94)
	var collision: Array = read["collision"]
	var no_nav := int(read["no_nav"])
	walk_map = read["map"]
	# the vendors' goods are kept across worlds until each vendor's reroll time (_vendor_goods)
	_restore_used()
	_block_objects()
	_aim_passage_rays()
	# the developer overlays: built when first switched on (building them cost about half a second of
	# every large world's loading, for views seldom opened)
	if not walk_map.is_empty():
		var map := walk_map
		_overlay_box("Walkable squares (%d)" % walk_map.heights.size(), root, func() -> Node3D:
			var ground := MeshInstance3D.new()
			ground.name = "Navigation"
			ground.mesh = map.overlay_mesh()
			ground.material_override = _overlay_material(Color(0.2, 0.95, 0.3, 0.35))
			return ground)
	if not collision.is_empty():
		var count := 0
		for c: Array in collision:
			if (c[2] as PackedVector3Array).size() >= 3:
				count += (c[2] as PackedVector3Array).size() / 3
		_overlay_box("Collision (%d triangles)" % count, root, func() -> Node3D:
			var walls := Node3D.new()
			walls.name = "Collision"
			var meshes := {}  # mesh name -> its ArrayMesh, shared by the scenes that use it
			var material := _overlay_material(Color(1.0, 0.2, 0.15, 0.3))
			for c: Array in collision:
				var tris: PackedVector3Array = c[2]
				if tris.size() < 3:
					continue
				if not meshes.has(c[1]):
					var arrays := []
					arrays.resize(Mesh.ARRAY_MAX)
					arrays[Mesh.ARRAY_VERTEX] = tris
					meshes[c[1]] = ArrayMesh.new()
					(meshes[c[1]] as ArrayMesh).add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
				var part := MeshInstance3D.new()
				part.mesh = meshes[c[1]]
				part.transform = c[0]
				part.material_override = material
				walls.add_child(part)
			return walls)
	physics.set_world_collision(collision, root)  # the floor and walls of what falls
	if not walk_map.is_empty():
		_place_walker(g, root)
	return "Navigation: %d walkable squares in %d areas, %d scenes without navigation data; collision %d triangles (%d ms)%s" % [
			walk_map.heights.size(), walk_map.sizes.size(), no_nav, collision.size() / 3, Time.get_ticks_msec() - t0,
			"; click the ground to walk" if walker != null else ""]


## The scenes' navigation (the walkable map built from it) and collision, read with `g` (touches no
## node: run on a thread).
static func _read_navigation(g: Object, scenes: Array) -> Dictionary:
	var navs := []
	var collision := []  # [transform, mesh name, triangles]: a scene's collision, placed as the scene is
	var no_nav := 0
	var phm_cache := {}
	for s: Dictionary in scenes:
		var xf := Transform3D(_basis_of(s["rotation"]), s["position"])
		var scene := String(s.get("scene", ""))
		var nav: Dictionary = g.call("scene_navigation", scene) if not scene.is_empty() else {}
		if nav.is_empty() or not bool(nav.get("has_sections", false)):
			no_nav += 1
		if not nav.is_empty():
			navs.append([xf, nav])
		var phm := String(s.get("collision", ""))
		if not phm.is_empty():
			if not phm_cache.has(phm):
				phm_cache[phm] = g.call("collision_triangles", phm)
			collision.append([xf, phm, phm_cache[phm]])
	var map := WalkMap.new()
	map.build(navs)
	return {"map": map, "collision": collision, "no_nav": no_nav}


## The navigation read beside the world's building (seconds on a large world, which waited for the
## scenes and actors before): on a thread with a D3Game of its own on the game folder (opened with
## the helpers), started as soon as the world's scene list is known.
var side_game: Object = null
var side_state := ""             # "opening", "open" or "failed" (under ahead_lock)
var side_opener: Thread = null
var navigation_thread: Thread = null


func _start_navigation(scenes: Array) -> void:
	_join_navigation()
	if side_game == null or helpers_dir != native_dir:
		return
	var h := side_game
	navigation_thread = Thread.new()
	navigation_thread.start(func() -> Dictionary:
		while true:  # opening still: waits for it
			ahead_lock.lock()
			var state := side_state
			ahead_lock.unlock()
			if state == "failed":
				return {}
			if state == "open":
				break
			OS.delay_msec(5)
		return _read_navigation(h, scenes))


## What the navigation thread read (waiting for it while the loading screen shows); empty when none
## was started or its D3Game could not open the folder.
func _take_navigation() -> Dictionary:
	if navigation_thread == null:
		return {}
	while navigation_thread.is_alive():
		OS.delay_msec(15)
		_loading_tick(0.94)
	var read: Variant = navigation_thread.wait_to_finish()
	navigation_thread = null
	return read if read is Dictionary else {}


func _join_navigation() -> void:
	if navigation_thread != null:
		navigation_thread.wait_to_finish()
		navigation_thread = null


## The side D3Game (_start_navigation) opened on a thread of its own on the helpers' folder.
func _open_side_game() -> void:
	_join_navigation()
	if side_opener != null:
		side_opener.wait_to_finish()
		side_opener = null
	var h: Object = ClassDB.instantiate("D3Game")
	side_game = h
	side_state = "opening"
	var dir := helpers_dir
	side_opener = Thread.new()
	side_opener.start(func() -> void:
		var opened: bool = h.call("open", dir)
		ahead_lock.lock()
		side_state = "open" if opened else "failed"
		ahead_lock.unlock())


func _overlay_material(colour: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = colour
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.render_priority = 1
	return m


## A check box showing an overlay under `root`, made by `make` when first switched on.
func _overlay_box(text: String, root: Node3D, make: Callable) -> void:
	var box := CheckBox.new()
	box.text = text
	box.button_pressed = false
	var made: Array = [null]
	box.toggled.connect(func(on: bool) -> void:
		if made[0] == null and on and is_instance_valid(root):
			made[0] = make.call()
			root.add_child(made[0])
		if made[0] != null and is_instance_valid(made[0]):
			(made[0] as Node3D).visible = on)
	world_box.add_child(box)


## Where the hero appears. Come through a portal: the Start_Location_0 marker numbered as the
## portal's entrance (marker tags Entrance Name To Find and Entrance Name). Back in the world of its
## last save point: that Savepoint marker (tag Save point Number). A new hero: the world's
## Start_Location_Team_0 numbered 0 (first_start). Otherwise the start location nearest the town
## waypoint (in the town), the first one in a world without a town; empty when it has none.
func _start_marker() -> Dictionary:
	if arrival_spot is Vector3:  # back through the hero's town portal: its return place, as it faced
		return {"position": arrival_spot, "rotation": Quaternion(Vector3(0, 0, 1), arrival_facing)}
	if arrival_hearth and not hearth_spot.is_empty():  # come to the town by it: at the HearthPortal spot,
		# keeping its facing
		return {"position": hearth_spot["position"], "rotation": Quaternion(Vector3(0, 0, 1), float(recall["facing"]))
				if recall.has("facing") else hearth_spot["rotation"]}
	if not arrival_waypoint.is_empty() and here_waypoints.has(arrival_waypoint):  # come by waypoint: on its marker
		return {"position": here_waypoints[arrival_waypoint],
				"rotation": here_waypoint_turns.get(arrival_waypoint, Quaternion.IDENTITY)}
	if arrival_entrance >= 0:  # come through a portal: the start location that bears its number
		for m: Dictionary in start_points:
			if int(m.get("dest_entrance", -2)) == arrival_entrance:
				return m
	var saved: Dictionary = current_hero.get("save_point", {})
	if String(saved.get("world", "")) == String(current_hero.get("world", "")):
		for sp: Dictionary in save_points:  # the save point the hero last reached in this world
			if int(sp["number"]) == int(saved.get("number", -1)):
				return {"position": sp["position"], "rotation": Quaternion.IDENTITY}
	if current_hero.has("name") and not bool(current_hero.get("started", false)) \
			and not first_start.is_empty():
		return first_start
	if start_points.is_empty():
		return {}
	if town_waypoints.is_empty():
		return start_points[0]
	var town: Vector3 = town_waypoints[0]
	var best := {}
	for m: Dictionary in start_points:
		var at: Vector3 = m["position"]
		if best.is_empty() or at.distance_to(town) < (best["position"] as Vector3).distance_to(town):
			best = m
	return best


## The walker at the world's start location (_start_marker), or in the biggest walkable area, on its
## square nearest the area's middle: the chosen hero
## class's model standing and running (`_place_hero`), or a capsule when it cannot be read.
func _place_walker(g: Object, root: Node3D) -> void:
	var sum := Vector2.ZERO
	for key: Vector2i in walk_map.heights:
		if walk_map.component[key] == walk_map.largest:
			sum += Vector2(key)
	var mid := (sum / walk_map.sizes[walk_map.largest] + Vector2(0.5, 0.5)) * walk_map.square
	var start := walk_map.centre_of(walk_map.nearest_walkable(Vector3(mid.x, mid.y, 0), 400, walk_map.largest))
	var turn := 0.0
	var mark := _start_marker()
	if not mark.is_empty():  # the world's start location: the hero stands there, turned as it is
		start = walk_map.centre_of(walk_map.nearest_walkable(mark["position"], 60))
		var q: Variant = mark["rotation"]
		turn = 2.0 * atan2(float(q.z), float(q.w)) if q is Quaternion or q is Vector4 else 0.0
	_fill_player_box(g, root)
	if not _place_hero(g, root, start, turn):
		_place_capsule(root, start)
	else:  # tag Portal Taken Anim Tag of the start location (Jump Down Land into the cathedral), come
		# through its portal or loaded there (a waypoint's, a save point's spot bears none)
		arrive_tag = maxi(0, int((mark.get("tags", {}) as Dictionary).get(TAG_PORTAL_TAKEN_ANIM, 0)))  # -1: none (Belial's rooms)
	_show_town_portal.call_deferred()
	_place_added_portals.call_deferred()


## The hero classes' actors: those named like one (…_Male, …_Female; not the menu's _FrontEnd copies)
## whose actor type is player. Read once per game folder.
func _player_actors(g: Object) -> PackedStringArray:
	if player_actors.is_empty():
		for name: String in native_actors:
			var base := name.get_file().get_basename().to_lower()
			if (base.ends_with("_male") or base.ends_with("_female")) and \
					int((g.call("actor_info", name) as Dictionary).get("type", 0)) == ACTOR_PLAYER:
				player_actors.append(name)
	return player_actors


## A choice of the hero class that walks, under the location's overlays.
func _fill_player_box(g: Object, root: Node3D) -> void:
	var names := _player_actors(g)
	if names.is_empty():
		return
	if args.has("armour") and armour_choice == 0:
		armour_choice = clampi(int(args["armour"]), 0, 6)  # --armour=<component>, see Outfit.COMPONENT_NAMES
	if args.has("weapon") and weapon_choice == 0:
		weapon_choice = int(args["weapon"])  # --weapon=<weapon class>, see HERO_WEAPONS
	if not names.has(player_choice):
		var wanted := String(args.get("player", PLAYER_DEFAULT)).to_lower()
		player_choice = names[0]
		for n in names:
			if n.get_file().get_basename().to_lower() == wanted:
				player_choice = n
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = "Hero"
	row.add_child(label)
	var pick := OptionButton.new()
	for n in names:
		pick.add_item(n.get_file().get_basename())
	pick.selected = names.find(player_choice)
	var arms := OptionButton.new()
	var replace := func() -> void:
		var at := walker.position
		var turn := walker.rotation.z
		_remove_walker()
		if not _place_hero(g, root, at, turn):
			_place_capsule(root, at)
		if camera.following:
			camera.follow_node(walker)
		else:
			camera.follow = walker
	var skill_pick := OptionButton.new()
	var skill_text := RichTextLabel.new()
	pick.item_selected.connect(func(i: int) -> void:
		player_choice = names[i]
		_fill_weapon_pick(g, arms)
		_fill_skill_pick(g, skill_pick, skill_text)
		replace.call())
	row.add_child(pick)
	hero_box.add_child(row)
	var arms_row := HBoxContainer.new()
	var arms_label := Label.new()
	arms_label.text = "Weapon"
	arms_row.add_child(arms_label)
	arms.item_selected.connect(func(i: int) -> void:
		weapon_choice = arms.get_item_id(i)
		replace.call())
	arms_row.add_child(arms)
	hero_box.add_child(arms_row)
	_fill_weapon_pick(g, arms)
	_load_handicaps(g)
	if not handicaps.is_empty():
		var levels := []  # the game menu's Change Difficulty
		for i in handicaps.size():
			var h: Dictionary = handicaps[i]
			levels.append([DIFFICULTY_NAMES[i] if i < DIFFICULTY_NAMES.size() else "Level %d" % (i + 1),
					SkillsLib.number(snappedf(h["health"], 0.01)), SkillsLib.number(snappedf(h["damage"], 0.01))])
		menus.set("difficulty_open", _difficulty_open)
		menus.call("set_difficulties", levels, difficulty, func(i: int) -> void:
			difficulty = i
			_status("difficulty: " + String(levels[i][0]))
			for piece in world_actors:  # the living foes at the new difficulty's full life
				piece.remove_meta("life"))
	var armour_row := HBoxContainer.new()
	var armour_label := Label.new()
	armour_label.text = "Armour"
	armour_row.add_child(armour_label)
	var armour := OptionButton.new()
	for c: int in Outfit.COMPONENT_NAMES:
		armour.add_item(Outfit.COMPONENT_NAMES[c], c)
	armour.select(armour.get_item_index(armour_choice))
	armour.item_selected.connect(func(i: int) -> void:
		armour_choice = armour.get_item_id(i)
		gear_from_items = false
		replace.call())
	armour_row.add_child(armour)
	hero_box.add_child(armour_row)
	var skill_row := HBoxContainer.new()
	var skill_label := Label.new()
	skill_label.text = "Skill"
	skill_row.add_child(skill_label)
	skill_pick.clip_text = true
	skill_pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	skill_pick.item_selected.connect(func(i: int) -> void:
		skill_text.text = SkillsLib.describe(g, skill_pick.get_item_metadata(i), _skill_texts(g)))
	skill_row.add_child(skill_pick)
	hero_box.add_child(skill_row)
	skill_text.bbcode_enabled = true
	skill_text.fit_content = true
	skill_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	skill_text.custom_minimum_size.x = 300
	hero_box.add_child(skill_text)
	_fill_skill_pick(g, skill_pick, skill_text)
	var follow := CheckButton.new()
	follow.text = "Camera follows the hero (C)"
	follow.focus_mode = Control.FOCUS_NONE
	follow.button_pressed = camera.following
	follow.toggled.connect(func(on: bool) -> void:
		if on != camera.following:
			camera.follow = walker
			camera.toggle_follow())
	follow_button = follow
	hero_box.add_child(follow)


const SkillsLib := preload("res://viewer/skills.gd")
const HudScript := preload("res://viewer/hud.gd")
const QuestTracker := preload("res://viewer/quest_tracker.gd")
const JournalScript := preload("res://viewer/journal.gd")
var journal: Control = null  # the lore journal and the tutorial tips (journal.gd)
var quest_tracker: Control = null
const Minimap := preload("res://viewer/minimap.gd")
const ElitesLib := preload("res://viewer/elites.gd")
var elites: RefCounted = null  # the monster affixes and rare names, read on first use
const AffixesLib := preload("res://viewer/affixes.gd")
var affix_powers: Node = null  # what the elites' affixes do (affixes.gd)
const LegendaryGemsLib := preload("res://viewer/legendary_gems.gd")
var legendary_gems: Node = null  # what the legendary gems worn do (legendary_gems.gd)


## A call on the legendary gems' node, `fallback` without it.
func _gem(method: String, args: Array, fallback: Variant) -> Variant:
	return legendary_gems.callv(method, args) if legendary_gems != null else fallback
const ShrinesLib := preload("res://viewer/shrines.gd")
var shrines: Node = null  # shrines' buffs and the health well (shrines.gd)
var pack_count := 0            # packs placed: an elite's pack (meta "pack") for Fire Chains, Health Link, Avenger
var minimap: Control = null
const Cutscene := preload("res://viewer/cutscene.gd")
var cutscene: CanvasLayer = null  # the game's films (cutscene.gd)
var videos_on := true             # off for test runs (no window to show them in)
## The new act's film at a campaign act change (braki 81), by act (1 Act I .. 5 Act V): none for Act I;
## Act V's is The Shadow of Death without the logo (_nl). Act IV's outro (Cinematic_5_Outro) is not
## played at the change: only listed among the Cinematics.
const ACT_FILMS := {2: ["Cinematic_2_DOC"], 3: ["Cinematic_3_BlackSoulstone"], 4: ["Cinematic_4_HeavensGate"],
		5: ["Cinematic_6_Intro_nl"]}
var act_films_due := 0  # the act (1..5) changed to: its films when its world is shown (_act_films)
const AudioLib := preload("res://viewer/audio.gd")
const TalkLib := preload("res://viewer/talk.gd")
const QuestsLib := preload("res://viewer/quests.gd")
const ScriptingLib := preload("res://viewer/scripting.gd")
const PowerScriptsLib := preload("res://viewer/power_scripts.gd")
var power_scripts: Node = null      # the powers' own scripts (power_scripts.gd)
const ScriptViewLib := preload("res://viewer/script_view.gd")
const EffectGroupsLib := preload("res://viewer/effect_groups.gd")
const ShakesLib := preload("res://viewer/shakes.gd")
var shakes: Node = null             # the game's camera shakes (shakes.gd)
const WeatherLib := preload("res://viewer/weather.gd")
const RopesLib := preload("res://viewer/ropes.gd")
var script_view: Node = null        # the scripts' camera and fades (script_view.gd)
var effect_groups: Node = null      # the scripts' effect groups (effect_groups.gd)
var weather: Node = null            # the world's weather (weather.gd)
var ropes: Node = null              # ropes between actors (ropes.gd)
const BrainsLib := preload("res://viewer/brains.gd")
var brains: RefCounted = null          # monster brains (brains.gd), for the native game
var monster_brains := {}
var guards: Array = []  # [piece, fake damage] of the friendly shooters (the town's archers), found once per place
var guards_found := false
var guard_think := 0.0               # actor -> its brain's slots ([] for none)
var quests: RefCounted = null       # the hero's story: quests, their steps and ranges (quests.gd)
var scripting: Node = null          # the world's scripts and spawners (scripting.gd)
var script_entries: Array = []      # the world's markers with actors: {"m", "piece"} for scripting
const SfxLib := preload("res://viewer/sfx.gd")
const LootLib := preload("res://viewer/loot.gd")
const MenusLib := preload("res://viewer/menus.gd")
const GameTextLib := preload("res://viewer/game_text.gd")
const InventoryLib := preload("res://viewer/inventory.gd")
const ShopLib := preload("res://viewer/shop.gd")
const ArtisanLib := preload("res://viewer/artisan.gd")
var shop_panel: PanelContainer = null  # a vendor's goods (shop.gd)
var artisan_panel: PanelContainer = null  # the blacksmith's, jeweler's and mystic's services (artisan.gd)
const StashLib := preload("res://viewer/stash.gd")
const GIZMO_STASH := 25
var stash_panel: PanelContainer = null  # the account's stash in town (stash.gd)
const FollowerPanelLib := preload("res://viewer/follower_panel.gd")
var follower_panel: PanelContainer = null  # the hired follower's gear (follower_panel.gd)
var follower_gear := {}  # follower (FOLLOWERS key) -> {place: item} (follower_panel.gd PLACES)
const HeroesLib := preload("res://viewer/heroes.gd")
## The campaign's first place: Act I's Tristram outskirts, New Tristram's world (it takes over a
## minute to build; the loading screen shows meanwhile).
const FIRST_WORLD := "Worlds\\trOUT_Town.wrl"
## Adventure Mode (the start screen's button in place of Multiplayer): the hero starts in the game's
## adventure town of act 1 (X1_Tristram_Adventure_Mode_Hub, New Tristram's place in it), every
## waypoint of every act open; no story: its quests rest, the adventure mode's quest range
## (x1_OpenWorld, its quest Assigned) holds, so the adventure mode's actors, portals and markers are
## there; spawn conditions see the open world's act (3000); the scripts' GameIsOpenWorld is true. The
## hero's campaign (its world, quests, flags, waypoints, save point) is kept as it was: the save
## writes it back untouched, the adventure's world apart (adventure_world).
const ADVENTURE_HUB := "Worlds\\X1_Tristram_Adventure_Mode_Hub.wrl"
const OPEN_WORLD_QUEST := "Quest\\x1_OpenWorld_quest.qst"
const OPEN_WORLD_STEP := 2  # Assigned
const OPEN_WORLD_ACT := 3000
const CAMPAIGN_KEYS := ["world", "quests", "flags", "heard", "waypoints", "save_point", "came_from",
		"started", "scenes_done", "act_reached", "act", "act_change_due"]
var adventure_mode := false


## Adventure Mode's bounties (D3_opis braki 47), picked once per game for each act: the bounty quests
## (type 5) with a bounty block (quest_info bounty_act: 0..4 or 0, 100, .. 400; bounty_kind: 0 kill
## unique, 1 kill boss, 2 event, 3 clear dungeon, 4 camps). The total is the globals' bounties total
## min + 0..delta; each kind starts at its globals' minimum; the rest (total - the minimums) is
## handed out from a shuffled pool holding each kind its delta times. The kinds are then filled in a
## fixed order per act (Acts I-III: camps, kill boss, clear dungeon, event, kill unique; Act IV: clear
## dungeon, kill boss, event, camps, kill unique; Act V: kill boss, clear dungeon, event, camps, kill
## unique), each pick uniform among the act's bounties of that kind still in the pool, and every other
## bounty of the same bounty level area leaves the pool. They wait until the hero enters their level
## area; their steps pay the replay rewards (_quest_reward). All of an act's done: the act's Horadric
## Cache is opened at the hero's feet (its contents' treasure class, DoubleBountyBagAct<n><difficulty>;
## ours: the game gives it on turning the act in, whose quests are not resolved).
const BOUNTIES_PER_ACT := 5  # ours: the total when the globals have none
const BOUNTY_TYPE := 5
const BOUNTY_KIND_KEYS := ["kill_unique", "kill_boss", "event", "clear_dungeon", "camps"]  # by bounty kind
const BOUNTY_ORDER := [[4, 1, 3, 2, 0], [4, 1, 3, 2, 0], [4, 1, 3, 2, 0], [3, 1, 2, 4, 0], [1, 3, 2, 4, 0]]


func _bounties_of_game(g: Object) -> Dictionary:
	if current_hero.has("bounties"):
		return current_hero["bounties"]
	var pool := {}  # act -> kind -> [quests]
	var area_of := {}  # quest -> its bounty level area
	for f: Variant in g.call("list", "Quest" + char(92) + "*Bounty*"):
		var path := String(f)
		var q: Dictionary = quests.call("info", path)
		if int(q.get("type", -1)) != BOUNTY_TYPE:
			continue
		var act_value := int(q.get("bounty_act", -1))
		var act := act_value / 100 if act_value >= 100 else act_value
		var kind := int(q.get("bounty_kind", -1))
		if act < 0 or act > 4 or kind < 0 or kind >= BOUNTY_KIND_KEYS.size():
			continue
		if not pool.has(act):
			pool[act] = {}
		if not pool[act].has(kind):
			pool[act][kind] = []
		pool[act][kind].append(path)
		area_of[path] = String(q.get("level_area", "")).to_lower()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(String(current_hero.get("id", "")) + "bounties" + str(Time.get_ticks_usec()))
	var globals := game_globals()
	var out := {}
	for act: int in pool:
		var total := int(globals.get("bounties_total_min", 0))
		total = (total if total > 0 else BOUNTIES_PER_ACT) + rng.randi_range(0, maxi(int(globals.get("bounties_total_delta", 0)), 0))
		var counts: Array = []
		var extra_pool: Array = []
		for k in BOUNTY_KIND_KEYS.size():
			counts.append(maxi(int(globals.get("bounties_%s_min" % BOUNTY_KIND_KEYS[k], 0)), 0))
			for i in maxi(int(globals.get("bounties_%s_delta" % BOUNTY_KIND_KEYS[k], 0)), 0):
				extra_pool.append(k)
		var minimums: int = counts.reduce(func(x: int, y: int) -> int: return x + y, 0)
		if minimums == 0 and extra_pool.is_empty():  # ours: no globals, any kind
			for k in BOUNTY_KIND_KEYS.size():
				extra_pool.append(k)
		for i in range(extra_pool.size() - 1, 0, -1):  # shuffled with the game's random numbers
			var j := rng.randi_range(0, i)
			var t: Variant = extra_pool[i]
			extra_pool[i] = extra_pool[j]
			extra_pool[j] = t
		for i in mini(maxi(total - minimums, 0), extra_pool.size()):
			counts[int(extra_pool[i])] += 1
		var left: Dictionary = (pool[act] as Dictionary).duplicate(true)
		var picked: Array = []
		for kind: int in BOUNTY_ORDER[act]:
			for n in int(counts[kind]):
				var list: Array = left.get(kind, [])
				if list.is_empty():
					break
				var chosen: String = list[rng.randi_range(0, list.size() - 1)]
				picked.append(chosen)
				var where := String(area_of.get(chosen, ""))
				for k: int in left:  # the chosen one and every bounty of its level area leave the pool
					left[k] = (left[k] as Array).filter(func(q: String) -> bool:
						return q != chosen and (where.is_empty() or String(area_of.get(q, "")) != where))
		out[act] = picked
	current_hero["bounties"] = out
	return out


## The waypoint window's lines under an act's places: its bounties, lit when done.
func _bounty_notes(g: Object) -> Dictionary:
	var out := {}
	var bounties := _bounties_of_game(g)
	for act: int in bounties:
		var lines: Array = []
		for q: String in bounties[act]:
			var name := String(quest_tracker.call("_text", q, "Name")) if quest_tracker != null else ""
			if name.is_empty():
				name = q.get_file().get_basename()
			lines.append([("✔ " if quests.call("is_complete", q) else "• ") + name, quests.call("is_complete", q)])
		out[act] = lines
	return out


func _bounty_done(quest: String) -> void:
	if not adventure_mode or not current_hero.has("bounties"):
		return
	for act: int in current_hero["bounties"]:
		var list: Array = current_hero["bounties"][act]
		if not list.has(quest):
			continue
		var name := String(quest_tracker.call("_text", quest, "Name")) if quest_tracker != null else quest.get_file().get_basename()
		var left := list.filter(func(q: String) -> bool: return not quests.call("is_complete", q)).size()
		_status("%s: %d / %d" % [name, list.size() - left, list.size()])
		var given: Dictionary = current_hero.get("caches_given", {})
		if left == 0 and not given.has(act):
			given[act] = true
			current_hero["caches_given"] = given
			_open_horadric_cache(act)


func _open_horadric_cache(act: int) -> void:
	var g := _native_game()
	if g == null or walker == null:
		return
	var level: String = "" if difficulty <= 0 else (["Hard", "Expert", "Master"][difficulty - 1] if difficulty <= 3
			else "T%d" % mini(difficulty - 3, 13))
	var tc := "TreasureClass" + char(92) + "DoubleBountyBagAct%d%s.trs" % [act + 1, level]
	if not bool(g.call("has", tc)):
		tc = "TreasureClass" + char(92) + "DoubleBountyBagAct%d.trs" % (act + 1)
	if bool(g.call("has", tc)):
		_drop_treasure(g, tc, walker.position + walker.basis.x.normalized() * 4.0)
	_drop_shards(g, CACHE_SHARDS.x + randi() % (CACHE_SHARDS.y - CACHE_SHARDS.x + 1), walker.position + walker.basis.x.normalized() * 4.0)
	var said := "Horadric Cache (%s)" % _word(String(["Act I", "Act II", "Act III", "Act IV", "Act V"][act]))
	_status(said)
	if quest_tracker != null:
		quest_tracker.call("announce", said)


## --- Nephalem Rifts (Adventure Mode; rifts.gd reads the dungeon finder) ---
## The obelisk (x1_OpenWorld_LootRunObelisk) opens one: its first level is a level table picked by
## weight, the table's tileset world built with one of its populations (of the level area
## X1_LR_DungeonFinder, by name) at the table's density. Every way out of a level leads one level on:
## a transition picked by weight, the table of its world. Each kill of a foe that grants experience
## adds its monster file's Experience modifier to the rift's progress (no rank factor); a rare, the
## last champion of a champion pack and a treasure goblin add their progress globes too (globals:
## their count, each worth the globe scalar, flat; given at once, ours: no globes fall). The rift is
## full at the globals' loot run experience percent to complete (650 summed modifiers; the tiered one
## in a greater rift). Full, the rift guardian comes once (the table's boss encounter, an option picked
## by weight with the rift's own seed) at the placed boss location adventure nearest the kill that
## filled it, within RIFT_BOSS_REACH, else at the hero. Its death opens a town portal there, back to
## the adventure town; leaving the rift closes it.
## A greater rift: the obelisk's menu offers the tiers up to one above the hero's best. Its levels are
## the greater rift dungeon finder's (out-of-tier tables left out), its tier's row (tiered loot run
## levels) stands for the difficulty (the monsters' health and damage, gold find, experience bonus),
## each death lies longer (the globals' flTieredLootRunDelayPerDeath times the deaths before it, at most
## flTieredLootRunDelayDeathMax), and the guardian killed within the rift's time (_greater_rift_time: the
## tiered rift TimedEvent's duration) makes the tier the hero's best. Reviving at the corpse before the
## death's wait is over adds the rest of the wait to the rift's time and takes it off every cooldown.
## Ours: which adventures are boss locations (their names hold "boss"; the globals' field for it is not
## read), which TimedEvent is the rift's (the first whose name holds RIFT_TIMER_WORD: the globals' entry
## naming it is not read; GREATER_RIFT_TIME without one), the closing and one tier unlocked per clear.
const RiftsLib := preload("res://viewer/rifts.gd")
const RIFT_OBELISK_WORD := "lootrunobelisk"
const RIFT_POPULATION_AREA := "X1_LR_DungeonFinder"
const RIFT_BOSS_REACH := 316.0  # game units: a boss location this near the filling kill (distance squared under 100000)
const RIFT_BOSS_WORD := "boss"  # ours: an adventure whose name holds it is a boss location
const GREATER_RIFT_TIME := 900.0  # seconds, without the rift's TimedEvent (ours)
const RIFT_TIMER_WORD := "tiered"  # ours: the TimedEvent whose name holds it is the greater rift's clock
var _rift_time := -1.0  # the greater rift's time (s), read once
## {world, table, level, population, density, progress, target, guardian, done, tier (0: a Nephalem
## rift), started (ms), deaths, added (s the clock jumped: corpse revives before their wait was over)}
var rift := {}
var rift_tables := {}  # dungeon finder path -> its tables
var rift_tiers: Array = []  # tiered loot run levels, tier 1 first


func _is_rift_obelisk(piece: Node3D) -> bool:
	return adventure_mode and String(piece.get_meta("actor", "")).to_lower().contains(RIFT_OBELISK_WORD)


func in_greater_rift() -> bool:
	return not rift.is_empty() and int(rift.get("tier", 0)) > 0 and int(rift["tier"]) <= rift_tiers.size() \
			and String(current_hero.get("world", "")) == String(rift.get("world", ""))


func rift_percent() -> float:
	return 0.0 if rift.is_empty() else minf(100.0 * float(rift["progress"]) / maxf(float(rift.get("target", 1.0)), 1.0), 100.0)


func _rift_tables(g: Object, greater := false) -> Array:
	var path: String = RiftsLib.GREATER_PATH if greater else RiftsLib.PATH
	if not rift_tables.has(path) and g != null and bool(g.call("has", path)):
		var t: Array = RiftsLib.read(g.call("file_bytes", path))
		rift_tables[path] = RiftsLib.tiered(t) if greater else t
	return rift_tables.get(path, [])


func _load_rift_tiers(g: Object) -> void:
	if rift_tiers.is_empty() and g != null and bool(g.call("has", RiftsLib.TIERS_PATH)):
		rift_tiers = (g.call("balance_info", RiftsLib.TIERS_PATH) as Dictionary).get("rift_tiers", [])


## The obelisk's menu: a Nephalem rift, or a greater rift of a tier up to one above the hero's best.
func _open_rift() -> void:
	var g := _native_game()
	_load_rift_tiers(g)
	if rift_tiers.is_empty() or _rift_tables(g, true).is_empty():
		_start_rift(0)
		return
	var menu := PopupMenu.new()
	menu.add_item("Nephalem Rift", 0)
	var best := int(current_hero.get("rift_best", 0))
	var keys := keystones()
	for tier in range(1, mini(best + 1, rift_tiers.size()) + 1):
		menu.add_item("Greater Rift %d" % tier + ("" if keys > 0 else " (%s)" % _item_name({"name": KEYSTONE})), tier)
		menu.set_item_disabled(menu.item_count - 1, keys <= 0)
	menu.id_pressed.connect(_start_rift)
	menu.popup_hide.connect(menu.queue_free)
	hud.add_child(menu)
	menu.popup(Rect2i(Vector2i(get_viewport().get_mouse_position()), Vector2i(220, 0)))


func _start_rift(tier: int) -> void:
	var g := _native_game()
	var tables := _rift_tables(g, tier > 0)
	if tables.is_empty():
		_status("the rift cannot be opened: no dungeon finder")
		return
	if tier > 0 and not _use_keystone():
		_status("%s: 0" % _item_name({"name": KEYSTONE}))
		return
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var percent := global_value("tiered_loot_run_xp_percent" if tier > 0 else "loot_run_xp_percent", 650.0)
	rift = {"level": 0, "progress": 0.0, "target": RiftsLib.target(percent), "guardian": "",
			"done": false, "tier": tier, "started": Time.get_ticks_msec(), "deaths": 0, "seed": rng.randi()}
	if tier > 0:  # ported into a tiered rift: every cooldown reset and Nephalem Glory taken off
		skill_ready.clear()
		glory_until = 0.0
	_rift_level(g, RiftsLib.weighted(rng, tables), rng)


func _rift_next_level() -> void:
	var g := _native_game()
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var t: Dictionary = rift.get("table", {})
	var go := RiftsLib.weighted(rng, (t.get("transitions", []) as Array).filter(func(e: Dictionary) -> bool:
			return float(e["weight"]) > 0.0))
	var next := {}
	var greater := int(rift.get("tier", 0)) > 0
	for table: Dictionary in _rift_tables(g, greater):
		if not go.is_empty() and int(table["world"]) == int(go["world"]):
			next = table
			break
	if next.is_empty():
		next = RiftsLib.weighted(rng, _rift_tables(g, greater))
	_rift_level(g, next, rng)


func _rift_level(g: Object, table: Dictionary, rng: RandomNumberGenerator) -> void:
	var world := "Worlds" + char(92) + String(g.call("sno_name", 48, int(table["world"]))) + ".wrl"
	var pops: Array = (table["populations"] as Array).filter(func(p: Dictionary) -> bool:
			return not bool(p["playstation_only"]) and int(p["area"]) > 0)
	var pop := RiftsLib.weighted(rng, pops)
	rift["table"] = table
	rift["world"] = world
	rift["level"] = int(rift.get("level", 0)) + 1
	rift["population"] = String(pop.get("name", ""))
	rift["density"] = float(table.get("density", 1.0))
	_rift_status()
	_take_way({"worlds": [world], "entrance": -1, "position": Vector3.ZERO, "rift": true})


func _rift_kill(piece: Node3D) -> void:
	if String(current_hero.get("world", "")) != String(rift.get("world", "")):
		return
	if piece.get_meta("rift_guardian", false):
		rift["done"] = true
		var g := _native_game()
		current_hero["town_portal"] = {"world": String(current_hero.get("world", "")),
				"position": [piece.position.x, piece.position.y, piece.position.z], "facing": 0.0, "act": 0, "rift": true}
		_portal_piece_at(g, piece.position, 0.0, "out", true)
		var said := "Nephalem Rift: the guardian is dead"
		var tier := int(rift.get("tier", 0))
		var shards := RIFT_SHARDS.x + randi() % (RIFT_SHARDS.y - RIFT_SHARDS.x + 1)
		if tier > 0:  # a greater rift's: by its tier's Blood Shard bonus
			shards = roundi(GREATER_RIFT_SHARDS * float((rift_tiers[tier - 1] as Dictionary).get("blood_shard_bonus", 1.0)))
		_drop_shards(g, shards, piece.position)
		if tier == 0:  # a Nephalem Rift's guardian: a Greater Rift Keystone
			_drop_named(g, KEYSTONE, piece.position)
		if tier > 0:
			var took := _rift_seconds()
			said = "Greater Rift %d: the guardian is dead in %d:%02d" % [tier, int(took) / 60, int(took) % 60]
			_drop_legendary_gem(g, piece.position)
			if took <= _greater_rift_time():
				if tier > int(current_hero.get("rift_best", 0)):
					current_hero["rift_best"] = tier
					said += ", Greater Rift %d is open" % mini(tier + 1, rift_tiers.size())
				_save_hero()
				# the tier's JewelUpgradeCharges (row tier - 1, clamped) and the bonus tries: +1 when
				# no death in the rift (+1 for an empowered rift: the engine has none)
				var tries := LegendaryGemsLib.upgrade_tries(int((rift_tiers[clampi(tier - 1, 0, rift_tiers.size() - 1)] \
						as Dictionary).get("gem_upgrades", 0)), false, int(rift.get("deaths", 0)))
				var charges := tries.x + tries.y
				if charges > 0:
					get_tree().create_timer(DROP_DELAY + 0.5).timeout.connect(func() -> void: offer_gem_upgrades(tier, charges))
			else:
				said += ", out of time"
		_status(said)
		if quest_tracker != null:
			quest_tracker.call("announce", said)
		return
	if not String(rift.get("guardian", "")).is_empty():
		return
	if rift_percent() >= 100.0:  # full: nothing more of note (the guardian, should it not have come)
		_rift_guardian(piece.position)
		return
	var spec: Array = monster_specs.get(String(piece.get_meta("actor", "")), [])
	if spec.size() < 7 or not bool(spec[0]) or float(spec[6]) <= 0.0 or piece.get_meta("illusion", false):
		return  # not a foe, or one that grants no experience
	var worth := float(spec[6])  # its Experience modifier, whatever its rank
	var rank := _rank(piece)
	var globes := 0
	if rank == ElitesLib.RARE:
		globes = int(global_value("loot_run_rare_globes", 0.0))
	elif rank == ElitesLib.CHAMPION and _last_champion(piece):  # only the pack's last champion
		globes = int(global_value("loot_run_champion_globes", 0.0))
	elif String(piece.get_meta("actor", "")).to_lower().contains("treasuregoblin"):
		globes = int(global_value("loot_run_goblin_globes", 0.0))
	worth += globes * global_value("loot_run_globe_xp_scalar", 0.0)
	rift["progress"] = float(rift["progress"]) + worth
	_rift_status()
	if rift_percent() >= 100.0:
		_rift_guardian(piece.position)


## Whether a champion is the last of its pack alive.
func _last_champion(piece: Node3D) -> bool:
	for p: Node3D in world_actors:
		if is_instance_valid(p) and p != piece and not p.get_meta("dead", false) \
				and String(p.get_meta("rank", "")) == ElitesLib.CHAMPION and p.get_meta("pack", -1) == piece.get_meta("pack", -2):
			return false
	return true


## A legendary gem dropped by a greater rift's guardian: one the hero has none of, else any (ours:
## one each time).
func _drop_legendary_gem(g: Object, at: Vector3) -> void:
	if loot == null:
		return
	var all: Array = (loot.get("items") as Array).filter(func(r: Dictionary) -> bool: return LegendaryGemsLib.is_legendary_gem(r))
	if all.is_empty():
		return
	var had := _legendary_gems_had()
	var fresh := all.filter(func(r: Dictionary) -> bool: return not had.has(String(r["name"])))
	_drop(g, {"item": (fresh if not fresh.is_empty() else all).pick_random()}, at)


## The legendary gems the hero has, carried or set in a carried or worn item: name -> row.
func _legendary_gems_had() -> Dictionary:
	var out := {}
	if loot == null:
		return out
	var rows: Dictionary = loot.get("by_gbid")
	var items: Array = equipped.values() + carried.map(func(e: Dictionary) -> Dictionary: return e["item"])
	for it: Dictionary in items:
		if LegendaryGemsLib.is_legendary_gem(it):
			out[String(it["name"])] = it
		for gb: Variant in it.get("gems", []):
			var r: Dictionary = rows.get(int(gb), {})
			if LegendaryGemsLib.is_legendary_gem(r):
				out[String(r["name"])] = r
	return out


func _is_jewelry(item: Dictionary) -> bool:
	if loot == null:
		return false
	var types: Dictionary = loot.get("item_types")
	return (loot.call("type_chain", int(item.get("type", -1))) as Array).any(func(t: int) -> bool:
			return String(types[t]["name"]) in ["Ring", "Amulet", "Jewelry"])


## After a greater rift cleared in time: `charges` tries to raise a legendary gem's rank, each by the
## chance for `tier` (legendary_gems.gd upgrade_chance, the game's tables). A menu of the hero's gems
## each time; a try is spent even when its chance is 0 or it fails.
func offer_gem_upgrades(tier: int, charges: int) -> void:
	var had := _legendary_gems_had()
	var names: Array = had.keys().filter(func(n: String) -> bool:
			return LegendaryGemsLib.can_rise(int(legendary_gems.call("rank_of", had[n])), int((had[n] as Dictionary).get("jewel_max_rank", 0))))
	if charges <= 0 or names.is_empty() or hud == null:
		return
	names.sort()
	var menu := PopupMenu.new()
	for i in names.size():
		var row: Dictionary = had[names[i]]
		var rank := int(legendary_gems.call("rank_of", row))
		menu.add_item("%s -> %d: %d%%" % [_item_name(row), rank + 1, int(round(100.0 * LegendaryGemsLib.upgrade_chance(tier, rank)))], i)
	menu.id_pressed.connect(func(i: int) -> void:
		upgrade_gem(had[names[i]], tier)
		call_deferred("offer_gem_upgrades", tier, charges - 1))
	menu.popup_hide.connect(menu.queue_free)
	hud.add_child(menu)
	menu.popup(Rect2i(Vector2i(get_viewport().get_visible_rect().size / 2.0) - Vector2i(160, 80), Vector2i(320, 0)))
	_status("%s: %d" % [_word("Upgrade"), charges])


## One try at raising `row`'s rank; whether it rose.
func upgrade_gem(row: Dictionary, tier: int) -> bool:
	var ranks: Dictionary = current_hero.get("gem_ranks", {})
	var rank := int(ranks.get(String(row["name"]), 0))
	var rose := randf() <= LegendaryGemsLib.upgrade_chance(tier, rank) and LegendaryGemsLib.upgrade_chance(tier, rank) > 0.0
	if rose:
		ranks[String(row["name"])] = rank + 1
		current_hero["gem_ranks"] = ranks
		_save_hero()
	_status("%s: %s" % [_item_name(row), "+1" if rose else "-"])
	_hero_progress(_native_game(), false)
	return rose


func _rift_name() -> String:
	return "Greater Rift %d" % int(rift["tier"]) if int(rift.get("tier", 0)) > 0 else "Nephalem Rift"


func _rift_seconds() -> float:
	return float(Time.get_ticks_msec() - int(rift.get("started", Time.get_ticks_msec()))) / 1000.0 \
			+ float(rift.get("added", 0.0))


## The greater rift's time in seconds: the duration (+0x0C, ticks at 60 a second) of the TimedEvent
## whose name holds RIFT_TIMER_WORD, else GREATER_RIFT_TIME.
func _greater_rift_time() -> float:
	if _rift_time < 0.0:
		_rift_time = GREATER_RIFT_TIME
		var g := _native_game()
		if g != null:
			for f: Variant in g.call("list", "TimedEvent" + char(92) + "*.tme"):
				if String(f).get_file().to_lower().contains(RIFT_TIMER_WORD):
					var secs := LevelAreas.timed_seconds(g.call("read", String(f)))
					if secs > 0.0:
						_rift_time = secs
						break
	return _rift_time


func _rift_status() -> void:
	var tier := int(rift.get("tier", 0))
	if tier > 0:
		var left := maxf(_greater_rift_time() - _rift_seconds(), 0.0)
		_status("Greater Rift %d, level %d: %d%%, %d:%02d left" % [tier, int(rift["level"]), int(rift_percent()),
				int(left) / 60, int(left) % 60])
	else:
		_status("Nephalem Rift %d: %d%%" % [int(rift["level"]), int(rift_percent())])


## The rift guardian, once: its actor by the table's boss encounter with the rift's own seed (the same
## rift, the same guardian), at the placed boss location nearest `near` (the kill that filled the bar)
## within RIFT_BOSS_REACH, else at the hero.
func _rift_guardian(near: Vector3) -> void:
	var g := _native_game()
	if g == null or walker == null or not String(rift.get("guardian", "")).is_empty():
		return
	var options := _encounter_options(g, int((rift.get("table", {}) as Dictionary).get("boss_encounter", -1)))
	var total := 0
	for o: Array in options:
		total += maxi(int(o[1]), 0)
	if total <= 0:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = int(rift.get("seed", 0)) ^ int(rift.get("level", 0))
	var roll := rng.randi_range(0, total - 1)
	var actor := ""
	for o: Array in options:
		roll -= maxi(int(o[1]), 0)
		if roll < 0:
			actor = String(o[0])
			break
	var at := walker.position
	var best := RIFT_BOSS_REACH * RIFT_BOSS_REACH
	for spot: Array in adventure_spots:
		var p: Vector3 = spot[1]
		var d := Vector2(p.x - near.x, p.y - near.y).length_squared()
		if d < best and String(g.call("sno_name", LevelAreas.GROUP_ADVENTURE, int(spot[0]))).to_lower().contains(RIFT_BOSS_WORD):
			best = d
			at = p
	if walk_map != null:
		at = walk_map.centre_of(walk_map.nearest_walkable(at, 20))
	var piece := spawn_monster(actor, at)
	if piece == null:
		return
	piece.set_meta("rift_guardian", true)
	rift["guardian"] = actor
	var said := "%s: the guardian has come (%s)" % [_rift_name(), actor.get_file().get_basename()]
	_status(said)
	if quest_tracker != null:
		quest_tracker.call("announce", said)


## A world as the mode plays it: New Tristram is the adventure town in Adventure Mode.
func _mode_world(world: String) -> String:
	return ADVENTURE_HUB if adventure_mode and world == FIRST_WORLD else world
## A new hero's place: the world's Start_Location_Team_0 marker numbered 0 (tag Entrance Name); in
## trOUT_Town the one above New Tristram's east side.
const FIRST_START_MARKER := "Start_Location_Team_0"
var first_start := {}
const START_MARKER := "Start_Location_0"   # a world's start locations (gizmo Portal Destination)
const TOWN_WAYPOINT := "Waypoint_Town"
const SAVE_EVERY := 20.0                   # seconds between saves of the hero being played
var current_hero := {}                     # the hero being played (heroes.gd), empty in the viewer
var start_points: Array = []               # the world's start location markers
var town_waypoints: Array = []
var save_clock := 0.0
const SkillsPanelLib := preload("res://viewer/skills_panel.gd")
var inventory_panel: PanelContainer = null  # I: the hero's items and details (inventory.gd)
var skills_panel: PanelContainer = null     # K: the hero's skills as a tree (skills_panel.gd)
var words: RefCounted = null       # game_text.gd: the game's words in the chosen language
var menus: Control = null          # the Menu button, the game menu and its options (menus.gd)
var dev_window: Window = null      # the developer tools: the export, game folder, lists, world boxes
var gameplay_box: VBoxContainer    # the options' Gameplay rows (the text language)
var dev_tabs: TabContainer         # the developer tools' tabs
const DevConsoleLib := preload("res://viewer/dev_console.gd")
var dev_console = DevConsoleLib.new()  # the developer tools' Console tab (dev_console.gd)
const DevQuestsLib := preload("res://viewer/dev_quests.gd")
var dev_quests = DevQuestsLib.new()  # the developer tools' Quests tab (dev_quests.gd)
const ParagonLib := preload("res://viewer/paragon.gd")
const ParagonPanelLib := preload("res://viewer/paragon_panel.gd")
const SetBonusesLib := preload("res://viewer/set_bonuses.gd")
const KanaiCubeLib := preload("res://viewer/kanai_cube.gd")
var paragon = ParagonLib.new()          # the account's paragon levels and points (paragon.gd)
var paragon_panel: PanelContainer = null
var set_bonuses = SetBonusesLib.new()   # what sets worn together give (set_bonuses.gd)
const LegendaryPowersLib := preload("res://viewer/legendary_powers.gd")
var legendary_powers = LegendaryPowersLib.new()  # the powers of legendaries, sets and the cube
var blow_skill := ""                    # the skill of the hero's last blow ("" a plain swing)
var _power_key := ""                    # the powers worn when _powers was summed
var _powers := {}                       # their effects summed (legendary_powers.gd total)
var _burn_next := 0.0                   # when the burning ground next hurts
var _skill_english := {}                # power -> its English name (the powers' words name skills so)
var cube_panel: PanelContainer = null   # Kanai's Cube (kanai_cube.gd)
var _bonus_game: Object = null          # the game the paragon and set tables were read from
var _paragon_stats := {}                # what the paragon points give the hero now
var dev_god := false               # the console's god: the hero takes no damage
var hero_box: VBoxContainer        # its Hero tab: class, weapon, armour, skill, camera
var scene_env: Environment         # the environment and sun, for the video options
var scene_sun: DirectionalLight3D
var particles_box: CheckBox        # the world's particles switch (the Low FX option turns it off)
var sfx: Node = null     # the sounds of the actors' animations
var audio: Node = null   # music, ambience and voices of the shown world
var talk: Node = null    # conversations with friendly actors
var hud: Control
var hero_info := {}           # the walking hero's actor_info
var hero_powers: Array = []   # its class's active skills (skills.gd actives)
var skill_slots := ["", "", "", "", ""]  # the bar's skills: the right button, then keys 1 to 4
## The keys the player may bind (Options, Key Bindings): action -> default key; a bound one is kept in
## the settings as key_<action>.
const KEY_DEFAULTS := {"skill1": KEY_1, "skill2": KEY_2, "skill3": KEY_3, "skill4": KEY_4, "portal": KEY_T,
		"sound": KEY_M, "inventory": KEY_I, "skills": KEY_K, "attributes": KEY_P, "potion": KEY_R, "journal": KEY_J}
var key_cache := {}
func key_of(action: String) -> int:
	if not key_cache.has(action):
		key_cache[action] = int(_setting("key_" + action, KEY_DEFAULTS.get(action, KEY_NONE)))
	return key_cache[action]


## Binds `action` to `key`; an action that had that key takes this one's old key (a swap).
func bind_key(action: String, key: int) -> void:
	var old := key_of(action)
	for other: String in KEY_DEFAULTS:
		if other != action and key_of(other) == key:
			key_cache[other] = old
			_set_setting("key_" + other, old)
	key_cache[action] = key
	_set_setting("key_" + action, key)


## Whether the hero's level has reached a skill's unlock level.
func skill_unlocked(power: String) -> bool:
	for s: Dictionary in hero_powers:
		if s["power"] == power:
			return int(s["unlock_level"]) <= hero_level
	return true


## A skill's unlock level (0 when not one of the hero's).
func skill_level(power: String) -> int:
	for s: Dictionary in hero_powers:
		if s["power"] == power:
			return int(s["unlock_level"])
	return 0


## The skills the last level up unlocked go to empty slots of the bar and are named.
func _unlock_skills(from_level: int) -> void:
	var g := _native_game()
	for s: Dictionary in hero_powers:
		var at := int(s["unlock_level"])
		if at <= from_level or at > hero_level:
			continue
		_status("%s: %s" % [_word("New Skill Unlocked") if _word("New Skill Unlocked") != "New Skill Unlocked" else "new skill", s["name"]])
		if not skill_slots.has(s["power"]):
			var free := skill_slots.find("")
			if free >= 0:
				skill_slots[free] = String(s["power"])
	if g != null:
		_show_slots(g)
## The passive skills (braki2 182): four slots, opened at hero levels 10, 20, 30 and 70 (fixed in the
## game, not in its data); each chosen passive's power runs from its script (power_scripts.gd
## apply_passives: OnStart once, its buffs without end), in the kit's order.
const PASSIVE_SLOT_LEVELS := [10, 20, 30, 70]
var passive_slots := ["", "", "", ""]  # the chosen passives (Power paths), kept in the save ("passives")
var hero_passive_kit: Array = []  # its class's passive skills (skills.gd passives)
var passive_kit_of := ""          # the hero (player_choice) hero_passive_kit was read for


func passive_kit() -> Array:
	var g := _native_game()
	if g != null and passive_kit_of != player_choice:
		passive_kit_of = player_choice
		var kit := SkillsLib.kit_for(g, player_choice)
		hero_passive_kit = SkillsLib.passives(g, kit, _skill_texts(g)) if not kit.is_empty() else []
	return hero_passive_kit


func passive_slot_level(slot: int) -> int:
	return int(PASSIVE_SLOT_LEVELS[slot]) if slot >= 0 and slot < PASSIVE_SLOT_LEVELS.size() else 0


func passive_slot_open(slot: int) -> bool:
	return slot >= 0 and slot < PASSIVE_SLOT_LEVELS.size() and hero_level >= int(PASSIVE_SLOT_LEVELS[slot])


## Passive `power` goes in passive slot `slot` ("" empties it), refused whole (with a status line, false)
## as the game refuses it: the hero dead, the slot not open, a power not one of the kit's or above the
## hero's level, the power coming in or going out still on cooldown. One already in another slot
## moves (the two swap). The power coming in starts its cooldown (its Cooldown Time; ours: the game's
## swap cost was not checked), then the passives are applied again.
func assign_passive(slot: int, power: String) -> bool:
	var g := _native_game()
	if slot < 0 or slot >= passive_slots.size() or g == null:
		return false
	if hero_dead:
		return false
	if not passive_slot_open(slot):
		_status(_word_filled("Required Level {c_white}{s1}{/c}", [PASSIVE_SLOT_LEVELS[slot]]))
		return false
	if not power.is_empty():
		var row := {}
		for t: Dictionary in passive_kit():
			if String(t["power"]) == power:
				row = t
		if row.is_empty():
			return false
		if int(row["unlock_level"]) > hero_level:
			_status("%s: %s" % [_skill_name(power), _word_filled("Required Level {c_white}{s1}{/c}", [int(row["unlock_level"])])])
			return false
	var out_power: String = passive_slots[slot]
	if out_power == power:
		return true
	var now := _now()
	for p: String in [power, out_power]:
		if not p.is_empty() and float(skill_ready.get(p, 0.0)) > now:
			_status("%s: %s" % [_skill_name(p), _word("This skill is not ready.")])
			return false
	var was := passive_slots.find(power) if not power.is_empty() else -1
	if was >= 0:
		passive_slots[was] = out_power
	passive_slots[slot] = power
	if not power.is_empty() and was < 0:
		var cooldown := SkillsLib.value(g, power, SkillsLib.TAG_COOLDOWN, 1, [])
		if cooldown > 0.0:
			skill_ready[power] = now + cooldown
			skill_cooldown[power] = cooldown
	if not current_hero.is_empty():
		current_hero["passives"] = passive_slots.duplicate()
	_apply_passives()
	_hero_progress(g, false)
	return true


## The powers applied as passives, in order (power_scripts.gd apply_passives: [power, is item power,
## value]): the chosen passives in the kit's order (182), then the item powers (185): each worn item's
## Item_Power_Passive, the complete set tiers' powers, the cube's, a power already listed (an item worn
## and cubed) not again.
func passive_list() -> Array:
	var out: Array = []
	for t: Dictionary in passive_kit():
		if passive_slots.has(String(t["power"])) and int(t["unlock_level"]) <= hero_level:
			out.append([String(t["power"]), false, 0.0])
	var seen := {}
	for p: Array in worn_powers():
		var handle := int(p[0])
		var name: String = legendary_powers.power_name(handle) if legendary_powers != null else ""
		if handle < 0 or name.is_empty() or seen.has(handle):
			continue
		seen[handle] = true
		out.append(["Power" + char(92) + name + ".pow", true, float(p[1])])
	return out


## Applies the passives again when they changed (`force`: at a revive), for a living hero in a world.
func _apply_passives(force := false) -> void:
	if power_scripts == null or hero_dead or walker == null or current_hero.is_empty():
		return
	power_scripts.call("apply_passives", passive_list(), force)
var skill_ready := {}         # power -> the time (s) it can be used again
var skill_cooldown := {}      # power -> its whole cooldown (s)
var skill_runes := {}         # power -> its chosen rune (0 .. 4 for A .. E), kept in the save ("skill_runes")


## The rune `rune` (0 .. 4; -1: none) chosen for the skill `power`, when the hero's level has unlocked
## it (the kit's rune unlock levels): its formulas see it from now on (SkillsLib.runes).
func set_skill_rune(power: String, rune: int) -> void:
	if rune >= 0:
		var levels: Array = []
		for s: Dictionary in hero_powers:
			if String(s["power"]) == power:
				levels = s.get("runes", [])
		if rune >= levels.size() or int(levels[rune]) > hero_level:
			return
		skill_runes[power] = rune
	else:
		skill_runes.erase(power)
	SkillsLib.runes = skill_runes
	skill_shares.erase(power)  # its numbers are worked out again
	skill_missiles.erase(power)
	skill_kinds.erase(power)
	if not current_hero.is_empty():
		current_hero["skill_runes"] = skill_runes.duplicate()
		_save_hero()
var last_cast := -100.0       # when a skill was last used (s): Fury ebbs only after a while
var life := 100.0             # the hero's life
var life_max := 100.0         # its maximum: its hero class's at its level (loot.gd hero_stats)
## Loot and experience (milestone 6, loot.gd): a foe the hero kills gives its experience and rolls its
## normal treasure class; the drops fall around the body (gold as the gold item's actor, an item as its
## actor, each with its name above it). Gold within GOLD_REACH of the hero is taken as it passes; an
## item is taken by clicking it (the hero walks to it). A level gained refills life and plays the
## class's level-up line. Ours: the monsters at the hero's level (monster_level), the drop spread DROP_SPREAD, the reach,
## and DROP_DELAY seconds after the death before the loot falls.
var loot: RefCounted = null   # loot.gd, per game folder
var hero_level := 1
var hero_xp := 0              # towards the next level
var gold := 0
var blood_shards := 0         # Blood Shards (HoradricRelic), spent at Kadala (saved: side file)
var carried: Array = []       # the backpack: [{"item": row, "x", "y", "tall"}] (inventory.gd)
var equipped := {}            # body slot -> item row (inventory.gd lists the slots)
var hero_stats := {}
var drops: Array[Node3D] = []
const GOLD_REACH := 3.0
const DROP_SPREAD := 4.0
const DROP_DELAY := 0.6
const DROP_NAME_HEIGHT := 1.2
const DROP_NAME_SIZE := 20     # the names' font size, in the label's pixels (ours)
const DROP_NAME_STEP := 25.0  # one name's height, in the label's pixels (font 20 and its outline)
const DROP_NAME_EVERY := 0.1  # seconds between two layouts of the names on the screen
var resource := 0.0
var resource_spec: Array = ["Resource", 100.0, Color.GRAY, false]  # skills.gd RESOURCES
var resource_kind := ""       # the resource `resource` holds ("" none yet)
var portal_piece: Node3D      # the hero's town portal's piece in the world shown, one at a time
const PortalConfigLib := preload("res://viewer/portal_config.gd")
const TrapsLib := preload("res://viewer/traps.gd")
var traps := TrapsLib.new()  # the world's traps (traps.gd)
var portal_config := PortalConfigLib.new()  # the developer tools' portals (portal_config.gd)
const PORTAL_ACTOR := "g_Portal_TownPortal"
const GIZMO_HEARTH := 12
const HIDDEN_PORTAL_WORLDS := ["_qa_", "dev_hell", "uber_", "x1_lr_", "tieredrift", "p43_", "adventure_mode"]
var hearth_spot: Dictionary = {}  # the town's portal spot in the world shown ({"position", "rotation"})
var range_portals: Array = []     # [piece, quest range, boss encounter]: the story's portals, shown while it holds
var range_check := 0.0
var arrival_spot: Variant = null  # where the hero comes out, back through its town portal
var arrival_hearth := false       # the hero comes to the town through its town portal
const PORTAL_AHEAD := 7.0     # game units before the hero (our own choice)
const REFILL := 0.06          # of the maximum a second, for the resources that refill by themselves


## The hero's resource maximum: its class row's at its level (loot.gd hero_stats), else the class's
## fixed one (skills.gd RESOURCES).
func _resource_top() -> float:
	var top := float(hero_stats.get("resource_max", 0.0))
	return top if top > 0.0 else float(resource_spec[1]) if not resource_spec.is_empty() else 100.0


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


## The bar for the chosen hero: the first five skills by unlock level in the right button and 1 to 4,
## its resource (full when it refills by itself, else empty), the town portal's icon.
func _reset_bar(g: Object) -> void:
	resource_spec = SkillsLib.resource_of(player_choice)
	if resource_spec[0] != resource_kind:  # another hero or class: it starts afresh; else it is kept
		resource_kind = resource_spec[0]
		resource = 0.0 if resource_spec[3] else _resource_top()
	skill_ready.clear()
	skill_buffs.clear()  # the last hero's skill buffs
	var open: Array = hero_powers.filter(func(s: Dictionary) -> bool: return int(s["unlock_level"]) <= hero_level)
	for i in skill_slots.size():  # the skills the hero's level has unlocked, in unlock order
		skill_slots[i] = String(open[i]["power"]) if i < open.size() else ""
	_adopt_atlases()
	var load := func(n: String) -> Texture2D: return _cached_texture(g, n)
	var life_globe := SkillsLib.globe(g, SkillsLib.LIFE_GLOBE)
	hud.set_globe(0, load.call(life_globe[0]) if not life_globe.is_empty() else null,
			life_globe[1] if not life_globe.is_empty() else [])
	var res_globe := SkillsLib.globe(g, "2DUI_%sResourceGlobe" % resource_spec[4])
	if res_globe.is_empty():
		res_globe = SkillsLib.globe(g, SkillsLib.CLASSIC_GLOBE)
	hud.set_globe(1, load.call(res_globe[0]) if not res_globe.is_empty() else null,
			res_globe[1] if not res_globe.is_empty() else [])
	var recall_power := SkillsLib.power_named(g, SkillsLib.RECALL)
	hud.set_portal_icon(SkillsLib.icon(g, recall_power, func(n: String) -> Texture2D: return _cached_texture(g, n))
			if not recall_power.is_empty() else null)
	_show_slots(g)


func _show_slots(g: Object) -> void:
	for i in 4:
		hud.set_key(i + 1, OS.get_keycode_string(key_of("skill%d" % (i + 1))))
	hud.set_key(hud.POTION_SLOT, OS.get_keycode_string(key_of("potion")))
	_show_potion()
	for i in skill_slots.size():
		var power: String = skill_slots[i]
		hud.set_slot(i, SkillsLib.icon(g, power, func(n: String) -> Texture2D: return _cached_texture(g, n))
				if not power.is_empty() else null, _skill_name(power))


func _skill_name(power: String) -> String:
	for s: Dictionary in hero_powers:
		if s["power"] == power:
			return s["name"]
	# a power outside the hero's kit (another class's, a monster's): its name in the power texts, as the
	# kits' are (<base>_name), else its file name
	var base := power.get_file().get_basename()
	var g := _native_game()
	if g != null:
		var named := String(_skill_texts(g).get(SkillsLib.label_hash(base + "_name"), ""))
		if not named.is_empty():
			return named
	return base


## Every frame: the bar shown with a hero, the resource refilling (all but Fury and Wrath), the cooldowns.
func _step_bar(delta: float) -> void:
	var shown := walker != null and is_instance_valid(walker) and walker_player != null and not hero_powers.is_empty()
	hud.visible = shown
	if not shown:
		return
	var now := _now()
	var gear := gear_stats()
	var top := _resource_top() + float(gear.get("resource_max", 0.0))  # paragon, sets
	var fighting := now - last_hurt < REGEN_AFTER or now - last_cast < REGEN_AFTER
	# the class's regeneration a second (HeroData; below 0 the resource ebbs), out of combat its share
	# of the maximum a second besides; life: its regeneration always, out of combat its share. Where
	# the row gives none (or there is no row), our own refill: REFILL of the maximum for a resource
	# that refills by itself, LIFE_REGEN of life after REGEN_AFTER seconds unhurt
	var regen := float(hero_stats.get("resource_regen", 0.0))
	var ooc_resource := float(hero_stats.get("ooc_resource", 0.0))
	if regen != 0.0 or ooc_resource > 0.0:
		resource = clampf(resource + regen * delta, 0.0, top)
		if not fighting:
			resource = minf(top, resource + top * ooc_resource * delta)
	elif not resource_spec[3]:  # Fury, Wrath and Spirit, once gained, stay until a skill spends them
		resource = minf(top, resource + REFILL * top * delta)
	var ooc_life := float(hero_stats.get("ooc_life", 0.0))
	if not hero_dead:
		heal_hero(float(hero_stats.get("base_life_regen", 0.0)) * delta)
		if ooc_life > 0.0 and not fighting:
			heal_hero(life_max * ooc_life * delta)
		elif ooc_life <= 0.0 and now - last_hurt > REGEN_AFTER:
			heal_hero(LIFE_REGEN * life_max * delta)
	resource = minf(top, resource + float(gear.get("resource_regen", 0.0)) * delta)  # sets
	if not hero_dead:
		heal_hero(float(gear.get("life_regen", 0.0)) * delta)  # sets
	_power_burn(power_totals())
	if not hero_dead and legendary_gems != null:  # a gem's Life per Second, its timed effects
		heal_hero(float(legendary_gems.call("life_regen")) * delta)
		legendary_gems.call("tick", delta)
	hud.set_life(life, life_max)  # no heal over time in the engine yet: no forecast above life
	# hurt out of combat (the shown life at or under 0.75, braki 68): the potion tip, or the damage-taken
	# one when the hero has no potion (its file name DamageTaken is ours); each once learnt, never
	if life_max > 0.0 and hud.life_shown(life / life_max) <= 0.75 and not fighting and not hero_dead \
			and journal != null:
		journal.call("show_tutorial", "HealthPotions" if not _carried_potions().is_empty() else "DamageTaken")
	_take_gold_near()
	hud.set_resource(resource_spec[0], resource, top, resource_spec[2])
	for i in skill_slots.size():
		var power: String = skill_slots[i]
		hud.set_cooldown(i, maxf(0.0, float(skill_ready.get(power, 0.0)) - now), float(skill_cooldown.get(power, 0.0)))
	var wait := POTION_COOLDOWN - (Time.get_ticks_msec() - potion_drunk) / 1000.0 if potion_drunk > 0 else 0.0
	hud.set_cooldown(hud.POTION_SLOT, maxf(0.0, wait), POTION_COOLDOWN)
	potion_shown -= delta
	if potion_shown <= 0.0:  # the count kept up with the backpack (pickups, sales) now and then
		potion_shown = 0.5
		_show_potion()


## A click on a slot: a menu of the hero's skills; the one picked goes in that slot.
func _pick_slot_skill(i: int) -> void:
	var g := _native_game()
	if g == null or hero_powers.is_empty():
		return
	var menu := PopupMenu.new()
	for k in hero_powers.size():
		var s: Dictionary = hero_powers[k]
		menu.add_item("%s (level %d)" % [s["name"], s["unlock_level"]], k)
		menu.set_item_disabled(menu.item_count - 1, int(s["unlock_level"]) > hero_level)  # locked yet
	menu.id_pressed.connect(func(k: int) -> void:
		_put_skill(i, String(hero_powers[k]["power"]))
		_show_slots(g))
	menu.popup_hide.connect(menu.queue_free)
	hud.add_child(menu)
	menu.popup(Rect2i(Vector2i(get_viewport().get_mouse_position()) - Vector2i(0, 320), Vector2i(260, 0)))


## Alt+Enter, as on the game's PC build: windowed and back to the full screen mode last chosen
## (borderless at first), saved as the video options' Window Mode. Taken before the controls see the
## Enter (a focused button would be pressed).
func _input(event: InputEvent) -> void:
	attract_idle = 0.0  # any input: the main screen is not idle (_attract_tick)
	if event is InputEventMouseMotion and pad_used and (event as InputEventMouseMotion).relative.length() > 2.0:
		pad_used = false  # the mouse again: its hover
	var jb := event as InputEventJoypadButton
	if jb != null:  # the gamepad's buttons by their logical names (_pad_button)
		if pad_device < 0:
			_pick_pad()
		var logical := String(PAD_BUTTONS.get(jb.button_index, ""))
		if jb.device == pad_device and not logical.is_empty() and _pad_button(logical, jb.pressed):
			get_viewport().set_input_as_handled()
		return
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo or not k.alt_pressed or k.keycode not in [KEY_ENTER, KEY_KP_ENTER]:
		return
	get_viewport().set_input_as_handled()
	var mode := int(_setting("display_mode", 0))
	if mode != 0:
		_set_setting("fullscreen_mode", mode)
	_set_setting("display_mode", 0 if mode != 0 else int(_setting("fullscreen_mode", 1)))
	if menus != null:
		menus.call("apply_video")


## Closes the side panels (Esc's first step, the pad's back); false when none was open.
func _close_panels() -> bool:
	if not (shop_panel.visible or inventory_panel.visible or skills_panel.visible or waypoint_panel.visible
			or attributes_panel.visible or stash_panel.visible or artisan_panel.visible or follower_panel.visible
			or paragon_panel.visible or cube_panel.visible):
		return false
	paragon_panel.visible = false
	cube_panel.visible = false
	follower_panel.call("close_follower")
	shop_panel.call("close_shop")
	artisan_panel.call("close_artisan")
	stash_panel.call("close_stash")
	inventory_panel.visible = false
	skills_panel.visible = false
	waypoint_panel.visible = false
	attributes_panel.visible = false
	return true


func _unhandled_key_input(event: InputEvent) -> void:
	if loading_input_off:  # keys pressed while a world was being built
		return
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo:
		return
	if k.keycode == KEY_ESCAPE:
		if not socket_gem.is_empty():  # Esc first puts back a gem being set
			socket_gem = {}
			get_viewport().set_input_as_handled()
			return
		if map_dialog != null and map_dialog.visible:
			toggle_map()
			get_viewport().set_input_as_handled()
			return
		if not _close_panels():  # Esc closes the panels first
			menus.call("toggle_game_menu")
		get_viewport().set_input_as_handled()
		return
	var key := k.keycode
	if key == key_of("attributes") and hud.visible and not menus.call("is_open") and not current_hero.is_empty():
		attributes_panel.call("toggle")
		get_viewport().set_input_as_handled()
		return
	if key == key_of("journal") and hud.visible and not menus.call("is_open") and journal != null:
		journal.call("toggle_lore")
		get_viewport().set_input_as_handled()
		return
	if (key == key_of("inventory") or key == key_of("skills")) and hud.visible and not menus.call("is_open"):
		(inventory_panel if key == key_of("inventory") else skills_panel).call("toggle")
		get_viewport().set_input_as_handled()
		return
	if k.keycode == KEY_F9 and marker_view != null:  # the developer view of markers
		_show_marker_view(not marker_view.visible)
		return
	if k.keycode == KEY_F10:
		_toggle_dev_tools()
		get_viewport().set_input_as_handled()
		return
	if not hud.visible:
		return
	var bar := [key_of("skill1"), key_of("skill2"), key_of("skill3"), key_of("skill4")].find(key)
	if bar >= 0:
		# aimed at a creature outside the power's use range: the hero walks up first, as for any button
		var pointer := get_viewport().get_mouse_position()
		var aimed: Node3D = _pick_actor(pointer) if model != null else null
		if aimed != null and _foe(aimed) and walker != null and walk_map != null and walker_player != null \
				and not skill_slots[bar + 1].is_empty() and not _in_use_range(aimed, bar + 1):
			_go_attack(aimed, bar + 1)
		else:
			_cast(bar + 1, pointer)
		get_viewport().set_input_as_handled()
	elif key == key_of("potion"):
		_drink_potion()
		get_viewport().set_input_as_handled()
	elif key == key_of("portal"):
		_open_portal()
		get_viewport().set_input_as_handled()
	elif k.keycode == KEY_TAB and k.shift_pressed:  # ours: the minimap hidden or shown
		minimap.visible = not minimap.visible
		_place_tracker()
		_minimap_frame(true)
		get_viewport().set_input_as_handled()
	elif k.keycode == KEY_TAB:  # the game's: the map window
		toggle_map()
		get_viewport().set_input_as_handled()
	elif key == key_of("sound") and audio != null:
		_status("sound off" if audio.call("toggle_mute") else "sound on")
		get_viewport().set_input_as_handled()


## The game's map window (Map.ui): the minimap drawn in its place for the map, farther, its zoom
## buttons, the area's name as its title. Tab opens and closes it (the game's key), Esc closes it.
var map_dialog: Control = null
const MAP_ZOOM := 0.7  # a zoom button's step (ours)


func toggle_map() -> void:
	if map_dialog == null:
		if UiDialogLib.game == null:
			return
		map_dialog = UiDialogLib.build("Map", "", [])
		if map_dialog == null:
			return
		map_dialog.visible = false
		hud.add_child(map_dialog)  # the HUD's own: the minimap may sit in its frame, hidden with it
		map_dialog.on("zoomin", func() -> void: minimap.call("zoom", MAP_ZOOM))
		map_dialog.on("zoomout", func() -> void: minimap.call("zoom", 1.0 / MAP_ZOOM))
		# its instructions: only the line on closing it, with our key (centring by a key and the
		# world map, the other lines, are not ours)
		var how := map_dialog.node("instructions") as Label
		if how != null:
			var lines := Array(how.text.split("\n")).filter(func(l: String) -> bool: return l.contains("HOTKEY_MAP"))
			var keep := "" if lines.is_empty() else String(lines[0]).replace("{HOTKEY_MAP}", "Tab")
			for code in ["{c_white}", "{/c}", "{c}"]:
				keep = keep.replace(code, "")
			how.text = keep.replace("[(", "[").replace(")]", "]").replace("(Tab)", "Tab")
	var on := not map_dialog.visible
	map_dialog.visible = on
	minimap.call("show_big", map_dialog.node("localmap"), on)
	if on:
		map_dialog.set_text("pagetitle", "" if hero_area.is_empty() else String(waypoint_panel.call("area_name", hero_area)))
	_place_tracker()
	_minimap_frame(true)


## The game's minimap frame (Minimap.ui): its frame over the minimap, the area's name above it, the
## clock (the computer's, while the options show a clock: ours gives way to it) beside that. Its boosts, the PvP map and its map button are left out. Made in
## a world, once the game's windows can be read; hidden with the minimap and while the map window has it.
var minimap_frame: Control = null
var _frame_wait := 0.0


func _minimap_frame(now := false, delta := 0.0) -> void:
	_frame_wait -= delta
	if _frame_wait > 0.0 and not now:
		return
	_frame_wait = 1.0
	if hud != null and shrines != null:  # the buffs in the player frame, each second
		hud.call("set_buffs", shrines.call("left"))
	if minimap_frame == null:
		if UiDialogLib.game == null or minimap == null:
			return
		minimap_frame = UiDialogLib.build("Minimap", "", ["minimap_dialog_pvp", "boostsstackwrapper", "button_map"])
		if minimap_frame == null:
			return
		hud.add_child(minimap_frame)
		hud.move_child(minimap_frame, minimap.get_index())
		minimap.call("set_small_home", minimap_frame.node("minimap_pve_main"))
		menus.set("framed_clock", minimap_frame.node("clock"))
	minimap_frame.visible = minimap.visible and minimap.get("home") == null
	minimap_frame.set_text("area_name", "" if hero_area.is_empty() else String(waypoint_panel.call("area_name", hero_area)))
	var clock_on := bool((menus.get("clock") as Label).visible)
	minimap_frame.set_text("clock", Time.get_time_string_from_system().substr(0, 5) if clock_on else "")
	var clock: Control = minimap_frame.node("clock")
	var named: Control = minimap_frame.node("area_name")
	if clock != null and named != null:  # under the name, at its right (the boosts beside it are not ours)
		clock.reset_size()
		clock.global_position.x = named.get_global_rect().end.x - clock.size.x * clock.get_global_transform().get_scale().x
	_place_tracker()


## The quest tracker stands under the minimap while it is shown.
func _place_tracker() -> void:
	if quest_tracker == null:
		return
	var framed: Control = minimap_frame.node("minimap_frame") if minimap_frame != null and minimap_frame.visible else null
	if framed != null:
		quest_tracker.offset_top = framed.get_global_rect().end.y + 8.0
	else:
		quest_tracker.offset_top = 48.0 + (Minimap.SIZE + 10.0 if minimap != null and minimap.visible
				and minimap.get("home") == null else 0.0)


## An option of the menus that changes the scene (the rest the menus apply themselves).
func _on_setting_changed(key: String, value: Variant) -> void:
	match key:
		"item_labels":
			for piece in drops:
				if is_instance_valid(piece) and piece.has_node("Label"):
					piece.get_node("Label").visible = bool(value)
		"subtitles":
			talk.subtitles = bool(value)
		"damage_numbers", "crit_numbers", "heal_numbers", "defensive_numbers", "long_numbers":
			float_options.clear()  # read again at the next number
		"monster_health_bars", "player_health_bars", "player_names", "health_bar_numbers":
			health_bar_options.clear()  # read again at the next frame
		"low_fx":
			if particles_box != null and is_instance_valid(particles_box):
				particles_box.button_pressed = not bool(value)


func _toggle_dev_tools() -> void:
	dev_window.visible = not dev_window.visible
	if dev_window.visible:
		dev_window.grab_focus()


## Turns the hero to the ground under the pointer (or to the foe there, `_aim`).
func _face_point(at: Vector2) -> void:
	var p := _ground_under(at)
	if not is_nan(p.x):
		_face_toward(_aim(p))


## Aim help: a swing or skill toward `p` turns instead to the live foe within AIM_REACH of the hero
## whose direction is nearest the pointer's, when within AIM_ARC degrees of it; else `p`. Ours.
const AIM_REACH := 30.0
const AIM_ARC := 50.0
func _aim(p: Vector3) -> Vector3:
	if walker == null:
		return p
	var want := Vector2(p.x - walker.position.x, p.y - walker.position.y)
	if want.length() < 0.5:
		return p
	var best := p
	var best_angle := deg_to_rad(AIM_ARC)
	for foe: Node3D in world_actors:
		if not foe.get_meta("creature", false) or not foe.visible or foe.get_meta("dead", false) or not _foe(foe):
			continue
		var d := Vector2(foe.position.x - walker.position.x, foe.position.y - walker.position.y)
		if d.length() > AIM_REACH * maxf(1.0, foe.basis.x.length()) or absf(foe.position.z - walker.position.z) > 12.0:
			continue
		var angle := absf(want.angle_to(d))
		if angle < best_angle:
			best_angle = angle
			best = foe.position
	return best


func _face_toward(p: Vector3) -> void:
	var d := p - walker.position
	if Vector2(d.x, d.y).length() > 0.5:
		_turn_to(walker, atan2(d.y, d.x))


## A click on a creature (left: the swing, right: the right button's skill, `slot` 0; -1 the swing;
## a skill key aimed at it, its slot): the hero walks until it is in the power's use range
## (_in_use_range), then turns to it and attacks. A creature wandering off is followed: its place is
## looked up again on the way.
var attack_target: Node3D = null
var attack_slot := -1
const ATTACK_NEAR := 0.75  # of the reach: the hero stops this close (our own choice)


func _attack_reach(piece: Node3D) -> float:
	return HIT_REACH * maxf(1.0, piece.basis.x.length())


## How far a power reaches before the hero walks up (its use range): its Attack Radius (a combo's next
## stage: its Combo Attack Radius N, else the Attack Radius), with Uses Weapon Range the basic attack's
## (HIT_REACH: ours, the weapon powers' radii are not read), plus Power_Bonus_Attack_Radius (not kept
## here: 0); INF (unlimited) when 0. The plain swing (`power` ""): HIT_REACH.
const TAG_USES_WEAPON_RANGE := 0x5039F  # Uses Weapon Range (d3sno cov_tags)


func _use_range(power: String) -> float:
	var g := _native_game()
	if power.is_empty() or g == null:
		return HIT_REACH
	var radius := 0.0
	if SkillsLib.value(g, power, TAG_USES_WEAPON_RANGE, 1, []) > 0.0:
		radius = HIT_REACH
	else:
		var stage := _next_combo_stage(g, power)
		if stage >= 0:
			radius = SkillsLib.value(g, power, SkillsLib.TAG_COMBO_RADIUS + stage, 1, [])
		if radius <= 0.0:
			radius = SkillsLib.value(g, power, SkillsLib.TAG_ATTACK_RADIUS, 1, [])
	return radius if radius > 0.0 else INF


## The stage a combo power's next use plays (as _cast picks it), -1 for a power that is no combo.
func _next_combo_stage(g: Object, power: String) -> int:
	if SkillsLib.combo_stages(g, power) <= 0:
		return -1
	var last: Array = combo_stage.get(power, [0, -INF])
	return int(last[0]) if _now() - float(last[1]) < COMBO_KEEP else 0


## Whether `piece` is close enough for the hero's `slot` (-1 the plain swing): the gap between the two
## (the centres' distance less the hero's and its collision radii, _actor_radius, not below 0) at most
## the power's use range (_use_range). An unlimited one, or one aimed at the creature where it is (an
## Attack Radius beyond AREA_BEYOND blows, _cast), needs no more. A blow struck about the hero (the
## swing, any other skill) must also have it within the blow's own reach as _cast and _swing strike it
## (HIT_REACH, a combo stage's Combo Attack Radius when larger, times its scale; ATTACK_NEAR of it:
## ours), as that blow's area (HIT_REACH, HIT_ARC) stays as it is.
func _in_use_range(piece: Node3D, slot: int) -> bool:
	var power: String = skill_slots[slot] if slot >= 0 and slot < skill_slots.size() else ""
	var range_of := _use_range(power)
	var far := _flat_distance(walker.position, piece.position)
	if maxf(0.0, far - _actor_radius(walker) - _actor_radius(piece)) > range_of:
		return false
	if is_inf(range_of):
		return true
	var reach := HIT_REACH
	var g := _native_game()
	if g != null and not power.is_empty():
		if SkillsLib.value(g, power, SkillsLib.TAG_ATTACK_RADIUS, 1, []) > HIT_REACH * AREA_BEYOND:
			return true  # aimed at the creature where it is
		var stage := _next_combo_stage(g, power)
		if stage >= 0:
			reach = maxf(HIT_REACH, SkillsLib.value(g, power, SkillsLib.TAG_COMBO_RADIUS + stage, 1, []))
	return far <= reach * maxf(1.0, piece.basis.x.length()) * ATTACK_NEAR


## An actor's collision radius: its actor's bound cylinder (actor_info cylinder_radius, read once per
## actor) times its scale; 0 without an actor.
var actor_radius_cache := {}
func _actor_radius(piece: Node3D) -> float:
	var actor := String(piece.get_meta("actor", ""))
	if actor.is_empty():
		return 0.0
	if not actor_radius_cache.has(actor):
		var g := _native_game()
		if g == null:
			return 0.0
		actor_radius_cache[actor] = maxf(float((g.call("actor_info", actor) as Dictionary).get("cylinder_radius", 0.0)), 0.0)
	return float(actor_radius_cache[actor]) * piece.basis.x.length()


## The left button's blow on a monster: the first slotted skill that costs nothing and gains the
## resource (a primary skill, the Monk's Fists of Thunder), as the game's left button is; -1 (the plain
## swing) when there is none.
func _generator_slot() -> int:
	var g := _native_game()
	if g == null:
		return -1
	for i in skill_slots.size():
		var power: String = skill_slots[i]
		if not power.is_empty() and SkillsLib.value(g, power, SkillsLib.TAG_COST, 1, []) <= 0.0 \
				and SkillsLib.gain(g, power) > 0.0 and _skill_share(g, power) > 0.0:
			return i
	return -1


func _go_attack(piece: Node3D, slot: int) -> void:
	if hero_dead:
		return
	if String(walker_player.current_animation).begins_with("hero/"):
		return
	use_target = null
	attack_target = piece
	attack_slot = slot
	if _in_use_range(piece, slot):
		_attack_now()
		return
	_path_to_attack()
	_viewer_status("walking to %s" % piece.name)


func _path_to_attack() -> void:
	var piece := attack_target
	walk_path = walk_map.find_path(walker.position, piece.position)
	if walk_path.size() > 0:
		walk_path.remove_at(0)
	if walk_path.is_empty():  # no way there: try from where the hero stands
		_attack_now()


## Each step on the way: in reach, the attack; otherwise the path's end follows the creature.
func _step_attack() -> void:
	var piece := attack_target
	if piece == null:
		return
	if not is_instance_valid(piece) or walker == null or piece.get_meta("dead", false):
		attack_target = null
		return
	if _in_use_range(piece, attack_slot):
		walk_path = PackedVector3Array()
		_attack_now()
	elif walk_path.is_empty():
		attack_target = null
		_viewer_status("%s: cannot get close enough" % piece.name)
	elif _flat_distance(walk_path[walk_path.size() - 1], piece.position) > _attack_reach(piece) * 0.5:
		_path_to_attack()  # it has wandered off


func _attack_now() -> void:
	var piece := attack_target
	attack_target = null
	if piece == null or not is_instance_valid(piece):
		return
	walk_path = PackedVector3Array()
	if attack_slot >= 0 and not skill_slots[attack_slot].is_empty():
		_cast(attack_slot, Vector2.ZERO, piece)
	else:
		_swing(piece.position)


## The hero's animation for a power (its Animation Tag, else the anim set's Normal Attack 1 when
## `swing` is true), bound once in the hero's library: "hero/skill_<tag>", or &"" when none.
func _skill_animation(g: Object, power: String, swing := true) -> StringName:
	var tags := [SkillsLib.int_tag(g, power, SkillsLib.TAG_ANIMATION, -1)]
	if swing:
		tags.append(TAG_ATTACK)
	return _hero_tagged(g, tags)


## The first of `tags` the hero's anim set has, bound once (played once) in its library:
## "hero/skill_<tag>", or &"" when none.
func _hero_tagged(g: Object, tags: Array) -> StringName:
	for tag: int in tags:
		if tag == -1 or tag == 0:
			continue
		var key := StringName("skill_%x" % tag)
		if walker_player.has_animation(StringName("hero/" + key)):
			return StringName("hero/" + key)
		var ani := _hero_animation(hero_info, tag, weapon_choice)
		if ani.is_empty():
			continue
		var anim := _bound_animation(g, walker, String(hero_info.get("appearance", "")), ani)
		if anim == null:
			continue
		if not walker_player.has_animation_library(&"hero"):
			walker_player.add_animation_library(&"hero", AnimationLibrary.new())
		var once := anim.duplicate() as Animation
		once.loop_mode = Animation.LOOP_NONE
		walker_player.get_animation_library(&"hero").add_animation(key, once)
		return StringName("hero/" + key)
	return &""


## A skill used (its slot's key, or the right button): when ready and paid for (Resource Cost), the
## hero turns to the pointer and plays the power's animation (Animation Tag); its Cooldown Time starts.
## At the contact moment (HIT_AT of the animation, our choice) the creatures in front flinch as under a
## swing and take the skill's damage (_skill_lands), and a first hit gains Resource Gained On First
## Hit. The formulas see skill level 1. Its projectiles and effects come later.
func _cast(i: int, at: Vector2, target: Node3D = null) -> void:
	if hero_dead or hero_hidden() or not recall.is_empty():  # the town portal's cast or its hiding
		return
	var power: String = skill_slots[i]
	var g := _native_game()
	if power.is_empty() or g == null or walker == null or walker_player == null or walk_map == null:
		return
	if not skill_unlocked(power):  # a skill the hero's level has not reached
		_status("%s: %s" % [_skill_name(power), _word_filled("Required Level {c_white}{s1}{/c}", [skill_level(power)])])
		return
	if String(walker_player.current_animation).begins_with("hero/"):
		return  # a cast plays to its end
	var name := _skill_name(power)
	var now := _now()
	if float(skill_ready.get(power, 0.0)) > now:
		_status(_word("This skill is not ready."))
		return
	var warnings := []
	SkillsLib.attacks_per_second = attacks_per_second()
	var channelled := SkillsLib.value(g, power, SkillsLib.TAG_IS_CHANNELLED, 1, []) > 0.0
	var powers := power_totals()
	# a channelled power is checked by its Continual Resource Cost and pays it each tick (_channel_tick);
	# Resource Cost Min To Cast, after the same percent reductions, is needed to start any power
	var cost := _skill_cost(g, power, channelled, powers, warnings)
	var needs := maxf(cost, _cost_share(power, powers) * SkillsLib.value(g, power, SkillsLib.TAG_COST_MIN, 1, []))
	if _free_cost():
		needs = 0.0  # a Reloaded shrine's buff; a gem's after a level gained
	if channelled:
		cost = 0.0
	if needs > resource + 0.001:
		_status(_word("Not enough %s to use this skill." % resource_spec[0]))
		return
	var stages := SkillsLib.combo_stages(g, power)
	var stage := -1
	var key: StringName
	if stages > 0:  # a combo: the next stage while the last use is recent, else the first
		var last: Array = combo_stage.get(power, [0, -INF])
		stage = int(last[0]) if now - float(last[1]) < COMBO_KEEP else 0
		key = _hero_tagged(g, [SkillsLib.int_tag(g, power, SkillsLib.TAG_COMBO_ANIMATION + stage, -1),
				SkillsLib.int_tag(g, power, SkillsLib.TAG_ANIMATION, -1), TAG_ATTACK])
	else:
		key = _skill_animation(g, power)
	if key == &"":
		_viewer_status("%s: the hero has no animation for it" % name)
		return
	if stage >= 0:
		combo_stage[power] = [(stage + 1) % stages, now]
	resource -= cost
	last_cast = now
	_gem("attacked", [], null)
	_gem("cast", [SkillsLib.value(g, power, TAG_IS_CHANNELLED, 1, []) > 0.0, cost], null)
	var cooldown := _skill_cooldown_time(g, power, powers, warnings)
	skill_cooldown[power] = cooldown
	skill_ready[power] = now + cooldown
	_skill_buff(g, power)  # its Generic Buff on the hero, when it has one
	if power_scripts != null:
		power_scripts.call("attacking", power, target)  # the script buffs' OnAttackEffect
		power_scripts.call("spent", power, cost)  # and their OnCostEffect
	if target != null:
		_face_toward(target.position)
	else:
		_face_point(at)
	walk_path = PackedVector3Array()
	use_target = null
	attack_target = null
	if channelled:
		_start_channel(i, power, key)
		return
	_play_blended(walker_player, key, ACT_BLEND)
	# the animation plays at the power's Attack Speed (a combo stage's Combo Attack Speed N), whose
	# default is the hero's attacks a second: 1.5 attacks a second plays it half as fast again
	var pace := _power_pace(g, power, stage)
	var reach := HIT_REACH
	if stage >= 0:
		reach = maxf(HIT_REACH, SkillsLib.value(g, power, SkillsLib.TAG_COMBO_RADIUS + stage, 1, []))
	_pace_player(walker_player, pace)
	var shown: Array = effect_groups.call("hero_cast", power, walker, _hero_female()) if effect_groups != null else []
	get_tree().create_timer(maxf(cooldown, SKILL_FX_TIME)).timeout.connect(func() -> void:
		for h: int in shown:
			if effect_groups != null:
				effect_groups.call("remove", h))
	var contact := _first_contact(walker_player) / pace
	# a skill reaching beyond a blow (its Attack Radius): it lands where the pointer (or the target) is,
	# within that range; one that moves the hero (IsTranslate: a leap, a charge) takes it there first
	var radius := SkillsLib.value(g, power, SkillsLib.TAG_ATTACK_RADIUS, 1, [])
	var aim := Vector3(NAN, 0, 0)
	if radius > HIT_REACH * AREA_BEYOND:
		aim = target.position if target != null else _ground_under(at)
		var facing := walker.rotation.z
		if is_nan(aim.x):
			aim = walker.position + Vector3(cos(facing), sin(facing), 0.0) * radius * 0.5
		var off := aim - walker.position
		if Vector2(off.x, off.y).length() > radius:
			aim = walker.position + Vector3(off.x, off.y, 0.0).normalized() * radius
		if walk_map != null:
			aim = walk_map.centre_of(walk_map.nearest_walkable(aim, 8))
		if SkillsLib.value(g, power, SkillsLib.TAG_IS_TRANSLATE, 1, []) > 0.0:
			_leap(aim, contact)
	# where the power is aimed (the target, the ground under the pointer, else ahead within its radius):
	# its payload's shape points there
	var point: Vector3 = target.position if target != null else _ground_under(at)
	if is_nan(point.x):
		var ahead := walker.rotation.z
		point = walker.position + Vector3(cos(ahead), sin(ahead), 0.0) * maxf(radius, HIT_REACH)
	# a power that runs from its script (power_scripts.gd): OnStart now, its contact at the contact
	# keyframe, OnEnd when its animation is done; the others land as the engine guesses (_skill_lands)
	var run: Dictionary = power_scripts.call("cast", power, target, point if is_nan(aim.x) else aim) \
			if power_scripts != null else {}
	if not run.is_empty():
		get_tree().create_timer(contact).timeout.connect(_script_lands.bind(power, name, run, stage))
		get_tree().create_timer(maxf(walker_player.current_animation_length / pace, contact)).timeout.connect(
				func() -> void: power_scripts.call("finish", run))
		return
	get_tree().create_timer(contact).timeout.connect(_skill_lands.bind(power, name, aim, reach, stage, point, target))


## A scripted power's contact (power_scripts.gd contact): its OnContact handler deals the blows; the
## resource a blow of it gains (SkillsLib.gain) once it reached something, as _skill_lands gives it.
func _script_lands(power: String, name: String, run: Dictionary, stage: int) -> void:
	var g := _native_game()
	_new_blow(power)
	blow_skill = power
	blow_spends = g != null and SkillsLib.value(g, power, SkillsLib.TAG_COST, 1, []) > 0.0
	blow_primary = _is_primary(power)
	var hit := int(power_scripts.call("contact", run, maxi(stage, 0)))
	var gain := SkillsLib.gain(g, power) if g != null and hit > 0 else 0.0
	resource = minf(_resource_top(), resource + gain)
	if hit > 0 and current_hero.is_empty():
		_status("%s reaches %d %s (script)" % [name, hit, "creature" if hit == 1 else "creatures"])
	else:
		_status(name)


## A skill's resource cost as the game pays it: its Resource Cost (a channelled one's Continual
## Resource Cost) times (1 - Resource_Cost_Reduction_Percent: paragon, sets, combined as 1 - (1 - a)(1
## - b)) times (1 - the power's own reduction: a legendary power's), no cap; then at least 1 for a
## one-shot power that costs anything (a channel's tick may cost 0). 0 while costs are free (a
## Reloaded shrine, a gem). Not kept here: the flat cost reductions, the damage-type reduction.
func _skill_cost(g: Object, power: String, channelled: bool, powers: Dictionary, warnings := []) -> float:
	if _free_cost():
		return 0.0
	var base := SkillsLib.value(g, power, SkillsLib.TAG_CONTINUAL_COST if channelled else SkillsLib.TAG_COST, 1, warnings)
	if base <= 0.0:
		return 0.0
	var cost := base * _cost_share(power, powers)
	return maxf(cost, 0.0) if channelled else maxf(cost, 1.0)


## The share of a cost left after the percent reductions (they multiply, not add).
func _cost_share(power: String, powers: Dictionary) -> float:
	return (1.0 - clampf(float(gear_stats().get("cost_reduction", 0.0)), 0.0, 1.0)) \
			* (1.0 - clampf(LegendaryPowersLib.for_skill(powers, "skill_cost", _skill_en(power)), 0.0, 1.0))


func _free_cost() -> bool:
	return (shrines != null and bool(shrines.call("free_skills"))) or bool(_gem("free_costs", [], false))


## A skill's cooldown as the game sets it: its Cooldown Time, unless the power has Dont Allow Cooldown
## Reduction first less the flat seconds (a legendary power's), then times (1 - the power's own share)
## (1 - Power_Cooldown_Reduction_Percent_All: paragon, sets, combined as 1 - (1 - a)(1 - b)) and a
## gem's factor, no cap; at least the globals' cooldown minimum when it had one; in whole ticks
## (1/60 s).
const TAG_DONT_REDUCE_COOLDOWN := 0x507D0  # Dont Allow Cooldown Reduction (d3sno cov_tags)


func _skill_cooldown_time(g: Object, power: String, powers: Dictionary, warnings := []) -> float:
	var start := SkillsLib.value(g, power, SkillsLib.TAG_COOLDOWN, 1, warnings)
	if start <= 0.0:
		return 0.0
	var t := start
	if SkillsLib.value(g, power, TAG_DONT_REDUCE_COOLDOWN, 1, []) <= 0.0:
		t -= LegendaryPowersLib.for_skill(powers, "skill_cooldown_seconds", _skill_en(power))
		t *= (1.0 - clampf(LegendaryPowersLib.for_skill(powers, "skill_cooldown_share", _skill_en(power)), 0.0, 1.0)) \
				* (1.0 - clampf(float(gear_stats().get("cooldown_reduction", 0.0)), 0.0, 1.0)) * float(_gem("cooldown_factor", [], 1.0))
	t = maxf(t, global_value("cooldown_minimum", 0.0))
	return floorf(t * 60.0) / 60.0


## A combo power's next stage and when it was used (power -> [stage, time]); a use within COMBO_KEEP
## seconds goes on to the next stage (ours: the game's window is not in the data).
var combo_stage := {}
const COMBO_KEEP := 2.0


## The speed a power's animation plays at: its Attack Speed tag (a combo stage's Combo Attack Speed
## N), the hero's attacks a second when the tag is not there or gives nothing we can work out; below
## a millionth it is 0.3, and never under 0.1.
func _power_pace(g: Object, power: String, stage := -1) -> float:
	var tag := SkillsLib.TAG_COMBO_SPEED + stage if stage >= 0 else SkillsLib.TAG_ATTACK_SPEED
	var pace := SkillsLib.value(g, power, tag, 1, []) if g != null and not power.is_empty() else 0.0
	if pace <= 0.0:
		pace = attacks_per_second()
	if pace < 0.000001:
		pace = 0.3
	return maxf(pace, 0.1)


## Plays `player`'s current animation `pace` times as fast, back to 1 when it has played once.
func _pace_player(player: AnimationPlayer, pace: float) -> void:
	if player == null or is_equal_approx(pace, 1.0):
		return
	player.speed_scale = pace
	get_tree().create_timer(player.current_animation_length / pace).timeout.connect(
			func() -> void: if is_instance_valid(player): player.speed_scale = 1.0)


## When the playing animation's first hit comes, in seconds at its own speed: its first contact
## keyframe (animation_info "contacts", kept on the animation by _chosen_animation), else HIT_AT of
## its length (ours).
static func _first_contact(player: AnimationPlayer) -> float:
	var length := player.current_animation_length
	if player.current_animation != &"" and player.has_animation(player.current_animation):
		var contacts: PackedFloat32Array = player.get_animation(player.current_animation).get_meta(
				"contacts", PackedFloat32Array())
		if not contacts.is_empty():
			return minf(contacts[0], length)
	return length * HIT_AT


## A skill's controls (SkillsLib.controls, kept per power) on the creatures it struck: a stun (and a
## freeze, a blinding) stands them, a slow slows them as a chill does, an immobilizing keeps them in
## place, a fear sends them away, a knockback pushes them KNOCKBACK units from the hero.
var skill_controls := {}
const KNOCKBACK := 8.0      # game units (ours: the hero's powers give no Knockback Magnitude)
const KNOCKBACK_TIME := 0.25


func _control(g: Object, power: String, struck: Array, stage := -1) -> void:
	if g == null or struck.is_empty():
		return
	if not skill_controls.has(power):
		var list := "StringList" + char(92) + "Powers.stl|enUS"
		var texts: Dictionary = g.call("string_list", list) if g.call("has", list) else {}
		skill_controls[power] = SkillsLib.controls(g, power, texts) if not texts.is_empty() else []
	for c: Dictionary in skill_controls[power]:
		if int(c["stage"]) >= 0 and int(c["stage"]) != stage:
			continue
		for piece: Node3D in struck:
			if not is_instance_valid(piece) or piece.get_meta("dead", false) or randf() >= float(c["chance"]):
				continue
			control_foe(piece, String(c["kind"]), float(c["seconds"]), float(c["amount"]))


## One control on a foe for `seconds` (a skill's, a power script's payload or buff): stun (a freeze, a
## blinding), immobilize, fear, slow (a chill: `amount` the share it slows), knockback (pushed
## KNOCKBACK units from the hero, or `amount` when a script gives its magnitude).
func control_foe(piece: Node3D, kind: String, seconds: float, amount := 0.0) -> void:
	if not is_instance_valid(piece) or piece.get_meta("dead", false):
		return
	var until := _now() + seconds
	match kind:
		"stun":
			piece.set_meta("stunned_until", maxf(until, float(piece.get_meta("stunned_until", -INF))))
		"immobilize":
			piece.set_meta("rooted_until", maxf(until, float(piece.get_meta("rooted_until", -INF))))
		"fear":
			piece.set_meta("feared_until", maxf(until, float(piece.get_meta("feared_until", -INF))))
		"slow":
			piece.set_meta("chill", clampf(maxf(amount, float(piece.get_meta("chill", 0.0))), 0.0, 0.95))
			piece.set_meta("chill_until", maxf(until, float(piece.get_meta("chill_until", 0.0))))
		"knockback":
			if walker == null:
				return
			var far := _knockback(piece, amount if amount > 0.0 else KNOCKBACK)
			if far <= 0.0:
				return  # resisted
			var away := piece.position - walker.position
			away.z = 0.0
			var to := piece.position + (away.normalized() if away.length() > 0.01 else Vector3.RIGHT) * far
			if walk_map != null:
				to = walk_map.centre_of(walk_map.nearest_walkable(to, 4))
				to.z = piece.position.z if is_nan(to.z) else to.z
			create_tween().tween_property(piece, "position", to, KNOCKBACK_TIME)


## --- A skill's own buff on the hero (SkillsLib.generic_buff, stack_buff): a power that sets Generic
## Buff Attributes gives the hero those attributes (the ones the engine uses: LootLib.stat_name) for its
## Buff Duration from each use, kept per power and buff index. Ours: the generic buff is buff index 0;
## the hero is the caster and the buff level is the skill level the formulas see (1); the stack rule is
## Refresh (SKILL_BUFF_RULE: a power's own rule is set in its script, which is not run) up to its
## Generic Buff Max Stack 0; stacked instances add their amounts (how the game combines them was not
## traced); every one ends at death (the game's "remove on death"; a script's PersistAfterDeath is not
## read). The foes' controls (_control) keep the longest end, as BUFF_STACK_LONGEST. ---
var skill_buffs := {}  # "power|buff index" -> [{"source", "level", "until", "stats"}]
const SKILL_BUFF_RULE := SkillsLib.BUFF_STACK_REFRESH
const SKILL_BUFF_SOURCE := 0  # the hero as the caster


func _skill_buff(g: Object, power: String) -> void:
	var buff := SkillsLib.generic_buff(g, power)
	if buff.is_empty():
		return
	var gives := {}
	for a: Dictionary in buff["attributes"]:
		var stat := LootLib.stat_name({"attribute": int(a["attribute"]), "param": int(a["param"])})
		if not stat.is_empty():
			gives[stat] = LootLib.add_stat(gives, stat, float(a["amount"]))
	if gives.is_empty():
		return
	var key := "%s|0" % power
	var instances: Array = skill_buffs.get(key, [])
	var seconds := float(buff["seconds"])
	var made := {"source": SKILL_BUFF_SOURCE, "level": 1, "until": _now() + seconds, "stats": gives}
	if not SkillsLib.stack_buff(instances, made, SKILL_BUFF_RULE, int(buff["max_stack"])):
		return
	skill_buffs[key] = instances
	_hero_progress(g, false)
	get_tree().create_timer(seconds + 0.05).timeout.connect(_skill_buffs_ended)


## What the skills' buffs give now (stat -> amount); the ended ones are taken away first.
func skill_buff_stats() -> Dictionary:
	var out := {}
	var now := _now()
	for key: String in skill_buffs.keys():
		var left: Array = (skill_buffs[key] as Array).filter(func(b: Dictionary) -> bool: return float(b["until"]) > now)
		if left.is_empty():
			skill_buffs.erase(key)
			continue
		skill_buffs[key] = left
		for b: Dictionary in left:
			var gives: Dictionary = b["stats"]
			for k: String in gives:
				out[k] = LootLib.add_stat(out, k, float(gives[k]))
	return out


## A skill's buff may have ended: the hero's numbers again without it.
func _skill_buffs_ended() -> void:
	if walker != null and is_instance_valid(walker):
		_hero_progress(_native_game(), false)


## A knockback of `magnitude` on a foe after its elite class's Elite Modifiers row (ElitesLib
## elite_modifier, by its rank): a roll under its Knockback Resist stops it, else it is cut by its
## Knockback ER, and none below its Knockback Min. 0 when resisted. Ours: the magnitude is our
## distance (KNOCKBACK), compared with the row's minimum as it is.
var elite_modifier_rows := {}
var elite_modifiers_read := false


func _knockback(piece: Node3D, magnitude: float) -> float:
	if not elite_modifiers_read:
		elite_modifiers_read = true
		elite_modifier_rows = ElitesLib.elite_modifiers(_native_game())
	var row := ElitesLib.elite_modifier(elite_modifier_rows, _rank(piece))
	if row.is_empty():
		return magnitude
	if randf() < float(row["resist"]):
		return 0.0
	var out := magnitude * (1.0 - float(row["er"]))
	return 0.0 if out < float(row["min"]) else out


## The hero carried to `to` in `seconds` (a leap, a charge: over the foes), on the ground there.
func _leap(to: Vector3, seconds: float) -> void:
	var move := create_tween()
	move.tween_method(func(p: Vector3) -> void:
		if walker != null and is_instance_valid(walker):
			walker.position = p
			_move_body(walker), walker.position, to, maxf(seconds, 0.1))


const SKILL_FX_TIME := 2.0  # how long a skill's casting and buff effects stay at least (ours: its cooldown when longer)


func _hero_female() -> bool:
	return player_choice.to_lower().contains("female")


## The hero's attacks a second (Attacks_Per_Second_Total), as a swing's (_swing); the power formulas
## read it: the weapon's (1 bare-handed) times Max(0.1, 1 + Min(cap, Attacks_Per_Second_Percent)),
## the percent every attack speed bonus added together (a shrine's, the gems', paragon, sets: shares
## added, not multiplied source by source), the cap the globals' attack speed item percent cap / 100
## (none when the globals give none); within 0.01 and 5. Ours: every source counted as capped (which
## buffs are uncapped is not read); the off hand's speed when dual wielding not used.
func attacks_per_second() -> float:
	var w: Dictionary = equipped.get(3, {})
	var base := float(w.get("attacks_per_second", 0.0)) if float(w.get("attacks_per_second", 0.0)) > 0.0 else 1.0
	var bonus: float = ((shrines.call("attack_speed") if shrines != null else 1.0) - 1.0) \
			+ (float(_gem("attack_speed", [], 1.0)) - 1.0) + float(gear_stats().get("attack_speed", 0.0))
	var cap := global_value("attack_speed_item_cap", 0.0) / 100.0
	if cap > 0.0:
		bonus = minf(bonus, cap)
	return clampf(base * maxf(0.1, 1.0 + bonus), 0.01, 5.0)


## The hero's Movement_Scalar_Total: Movement_Scalar (1) times (1 + its movement bonus: paragon, sets
## and the gems' added together) times (1 - a chill's slow x (1 - slow resistance: none kept)), the
## whole at most Movement_Scalar_Cap (the globals' cap, at least 1; MOVE_CAP without it, ours). No
## uncapped bonus is kept.
const MOVE_CAP := 1.25


func movement_scalar() -> float:
	var bonus := float(gear_stats().get("move_speed", 0.0)) + (float(_gem("move_factor", [], 1.0)) - 1.0)
	var slow := 0.0
	if hero_chill_until > _now():  # chilled by a cold blow (the globals' player magnitude)
		slow = clampf(global_value("chill_magnitude_player", 0.0), 0.0, 0.95)
	var sub := maxf(0.1, 1.0) * (1.0 + bonus) * (1.0 - slow)
	return minf(maxf(1.0, global_value("movement_scalar_cap", MOVE_CAP)), sub)


## The share of a weapon's blow a skill deals (SkillsLib.weapon_share on the English description,
## kept per power): SKILL_SCALE when its number could not be worked out.
var skill_shares := {}


func _skill_share(g: Object, power: String) -> float:
	if not skill_shares.has(power):
		var list := "StringList" + char(92) + "Powers.stl|enUS"
		var texts: Dictionary = g.call("string_list", list) if g != null and g.call("has", list) else {}
		var share := SkillsLib.weapon_share(g, power, texts) if not texts.is_empty() else -1.0
		skill_shares[power] = SKILL_SCALE if share < 0.0 else share
	return float(skill_shares[power])


## A skill's kind of damage (SkillsLib.damage_kind: its Damage Type for the chosen rune), kept per
## power; "" for the weapon's.
var skill_kinds := {}


func _skill_kind(g: Object, power: String) -> String:
	if not skill_kinds.has(power):
		skill_kinds[power] = SkillsLib.damage_kind(g, power) if g != null else ""
	return String(skill_kinds[power])


## The seconds a skill's damage is dealt over (SkillsLib.damage_over), 0 for a blow at once.
func _skill_over(g: Object, power: String) -> float:
	var list := "StringList" + char(92) + "Powers.stl|enUS"
	var texts: Dictionary = g.call("string_list", list) if g != null and g.call("has", list) else {}
	return SkillsLib.damage_over(g, power, texts) if not texts.is_empty() else 0.0


const AREA_BEYOND := 1.5  # an Attack Radius this many times a blow's reach makes a skill reach afar (ours)
const AREA_SPLASH := 12.0  # how far round the spot a skill reaching afar lands on it strikes (ours)


## The foes within `radius` of `spot` lose `damage` (times the main attribute's share), as _strike's.
func _strike_at(spot: Vector3, radius: float, damage: float, kind: String, power: String, struck: Array) -> int:
	damage *= _damage_scale()
	var hit := 0
	for piece: Node3D in world_actors.duplicate():
		if not _foe(piece) or not piece.visible or piece.get_meta("dead", false):
			continue
		var d := piece.position - spot
		if Vector2(d.x, d.y).length() > radius * maxf(1.0, piece.basis.x.length()):
			continue
		if sfx != null:
			sfx.call("play_hit", SfxLib.hero_blow(player_choice), piece.global_position)
		if effect_groups != null:
			effect_groups.call("hero_contact", power, piece)
		hurt_foe(piece, damage, true, kind if not kind.is_empty() else _blow_kind())
		struck.append(piece)
		hit += 1
	var g := _native_game()
	for piece: Node3D in world_actors.duplicate():
		if piece.visible and _breakable(piece) and Vector2(piece.position.x - spot.x, piece.position.y - spot.y).length() <= radius:
			_break_thing(g, piece)
			hit += 1
	return hit


## The foes a power's payload (SkillsLib.payload: {type, p0, p1, pie_facing}) takes in at its contact,
## from `source` (the hero, or where a power reaching afar lands) toward `point`. A foe counts as near
## by its own size (PAYLOAD_SIZE game units times its scale; ours) besides the shape's reach. Lines of
## sight are not checked.
const PAYLOAD_SIZE := 2.0
const PIE_DEGREES := 60.0  # a pie with no angle (Payload Param 1 = 0)


func _payload_foes(shape: Dictionary, source: Vector3, point: Vector3, clicked: Node3D, radius: float) -> Array:
	var kind := int(shape["type"])
	var p0 := float(shape["p0"])
	var p1 := float(shape["p1"])
	var facing := Vector2(cos(walker.rotation.z), sin(walker.rotation.z))
	var toward := Vector2(point.x - source.x, point.y - source.y) if not is_nan(point.x) else Vector2.ZERO
	var dir := toward.normalized() if toward.length() > 0.01 else facing
	var length := toward.length() if toward.length() > 0.01 else maxf(p0, HIT_REACH)
	var from := Vector2(source.x, source.y)
	var foes := []
	var live := world_actors.filter(func(q: Node3D) -> bool:
		return _foe(q) and q.visible and not q.get_meta("dead", false))
	if kind == SkillsLib.PAYLOAD_MELEE or kind == SkillsLib.PAYLOAD_SINGLE and is_instance_valid(clicked):
		var reach := p0 if p0 > 0.0 else radius if radius > 0.0 else HIT_REACH
		if is_instance_valid(clicked) and clicked in live and _gap(clicked, from) <= reach:
			return [clicked]  # the clicked foe, in reach: it alone
		if kind == SkillsLib.PAYLOAD_SINGLE:
			return []
		var best: Node3D = null
		var aside := INF
		for q: Node3D in live:  # else the one in reach nearest the line it faces
			var d := Vector2(q.position.x, q.position.y) - from
			if _gap(q, from) > reach or d.dot(dir) < -_size(q):
				continue
			var side := absf(d.cross(dir))
			if side < aside:
				aside = side
				best = q
		return [best] if best != null else []
	for q: Node3D in live:
		var d := Vector2(q.position.x, q.position.y) - from
		var size := _size(q)
		var inside := false
		match kind:
			SkillsLib.PAYLOAD_SINGLE:  # aimed at the ground: what stands within Param 0 of that spot
				inside = Vector2(q.position.x - point.x, q.position.y - point.y).length() <= p0 + size
			SkillsLib.PAYLOAD_RAY:
				inside = _off_segment(d, dir, length) <= size
			SkillsLib.PAYLOAD_LINE:
				inside = _off_segment(d, dir, p0) <= size
			SkillsLib.PAYLOAD_AOE, SkillsLib.PAYLOAD_AOE_ALL:
				inside = d.length() <= p0 + size
			SkillsLib.PAYLOAD_FRONT:
				inside = d.length() <= p0 + size and d.dot(facing) > 0.0
			SkillsLib.PAYLOAD_BACK:
				inside = d.length() <= p0 + size and d.dot(facing) < 0.0
			SkillsLib.PAYLOAD_PIE:
				var half := (p1 if p1 > 0.0 else PIE_DEGREES) / 2.0
				var axis := facing if bool(shape["pie_facing"]) else dir
				inside = d.length() <= p0 + size and (d.length() < size or absf(rad_to_deg(axis.angle_to(d))) <= half)
			SkillsLib.PAYLOAD_CAPSULE:
				inside = _off_segment(d, dir, length) <= p0 + size
			SkillsLib.PAYLOAD_BOX:
				var width := p1 if p1 > 0.0 else p0
				var along := d.dot(dir)
				inside = along >= -size and along <= p0 + size and absf(d.cross(dir)) <= width / 2.0 + size
		if inside:
			foes.append(q)
	return foes


func _size(q: Node3D) -> float:
	return PAYLOAD_SIZE * maxf(1.0, q.basis.x.length())


## How far a foe is from `from` past its own size (0 when touching).
func _gap(q: Node3D, from: Vector2) -> float:
	return maxf(0.0, Vector2(q.position.x, q.position.y).distance_to(from) - _size(q))


## How far `d` (from a segment's start) lies off the segment `length` long along `dir`.
static func _off_segment(d: Vector2, dir: Vector2, length: float) -> float:
	var along := clampf(d.dot(dir), 0.0, maxf(length, 0.0))
	return d.distance_to(dir * along)


## Each of `foes` loses `damage` (times the main attribute's share), as _strike's; they go in `struck`.
func _hit_foes(foes: Array, damage: float, kind: String, power: String, struck: Array) -> int:
	damage *= _damage_scale()
	for piece: Node3D in foes:
		if not is_instance_valid(piece) or piece.get_meta("dead", false):
			continue
		if sfx != null:
			sfx.call("play_hit", SfxLib.hero_blow(player_choice), piece.global_position)
		if effect_groups != null:
			effect_groups.call("hero_contact", power, piece)
		hurt_foe(piece, damage, true, kind if not kind.is_empty() else _blow_kind())
		struck.append(piece)
	return struck.size()


## The things that break (tables, barrels) within `radius` of `spot` break.
func _break_in_reach(spot: Vector3, radius: float) -> int:
	var g := _native_game()
	var hit := 0
	for piece: Node3D in world_actors.duplicate():
		if piece.visible and _breakable(piece) and Vector2(piece.position.x - spot.x, piece.position.y - spot.y).length() <= radius:
			_break_thing(g, piece)
			hit += 1
	return hit


## Damage dealt over time: each of `pieces` still alive loses `per_second` once a second, `ticks` times.
func _hurt_over_time(pieces: Array, per_second: float, ticks: int, kind: String) -> void:
	if ticks <= 0 or pieces.is_empty():
		return
	get_tree().create_timer(1.0).timeout.connect(func() -> void:
		var left := []
		for p: Variant in pieces:
			if is_instance_valid(p) and not (p as Node3D).get_meta("dead", false):
				blow_over_time = true  # a damage over time: no life or resource on hit
				hurt_foe(p, per_second, true, kind)
				blow_over_time = false
				left.append(p)
		_hurt_over_time(left, per_second, ticks - 1, kind))


## A channelled skill (its IsChannelled tag) goes on while its button is held and the hero has the
## resource: its animation loops, its casting and buff effect groups stay on the hero, and each tick
## (one attack: 1 / attacks a second) costs its Continual Resource Cost and deals its share of a
## weapon's blow for that tick (the description's share as a second's) to the foes in reach, or sends
## its missile. One that moves the hero (IsTranslate: a charge, a whirlwind) carries it toward the
## pointer at CHANNEL_DASH times the faster of its animation's speed and the run's, times its Walking
## Speed Multiplier, through the foes (they do not stop it: the game's special walk), striking those
## it passes all round. The tick and the dash are ours.
var channel := {}
var channel_hold := false  # kept on without a button (a probe's)
const CHANNEL_DASH := 1.5


func _start_channel(slot: int, power: String, key: StringName) -> void:
	var g := _native_game()
	var loop := _looped(key)
	_play_blended(walker_player, loop, ACT_BLEND)
	var aps := attacks_per_second()
	var anim := walker_player.get_animation(loop)
	var speed := maxf(float(anim.get_meta("speed", 0.0)) if anim != null else 0.0,
			_move_speed(walker_player, WALK_SPEED)) * CHANNEL_DASH
	channel = {"power": power, "slot": slot, "anim": loop, "tick": 1.0 / maxf(aps, 0.2), "next": 0.0,
			"cost": _skill_cost(g, power, true, power_totals()),
			"share": _skill_share(g, power), "kind": _skill_kind(g, power), "missile": _skill_missile(g, power),
			"translate": SkillsLib.value(g, power, SkillsLib.TAG_IS_TRANSLATE, 1, []) > 0.0,
			"speed": speed * maxf(SkillsLib.value(g, power, SkillsLib.TAG_WALK_MULTIPLIER, 1, []), 1.0),
			"fx": effect_groups.call("hero_cast", power, walker, _hero_female()) if effect_groups != null else []}
	blow_skill = power
	blow_spends = true
	blow_primary = _is_primary(power)
	_status(_skill_name(power))


## A looping copy of the hero's skill animation `key` ("hero/loop_<tag>"), made once.
func _looped(key: StringName) -> StringName:
	var name := String(key).replace("hero/skill_", "loop_")
	var loop := StringName("hero/" + name)
	if not walker_player.has_animation(loop):
		var anim := (walker_player.get_animation(key) as Animation).duplicate() as Animation
		anim.loop_mode = Animation.LOOP_LINEAR
		walker_player.get_animation_library(&"hero").add_animation(StringName(name), anim)
	return loop


func _channel_held() -> bool:
	if channel_hold:
		return true
	var slot := int(channel["slot"])
	if _pad_slot_held(slot):  # a pad's skill button held (braki2 193)
		return true
	if slot == 0:
		return Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	return Input.is_key_pressed(key_of("skill%d" % slot) as Key)


func _step_channel(delta: float) -> void:
	if channel.is_empty():
		return
	if hero_dead or walker == null or not is_instance_valid(walker) or walker_player == null or not _channel_held():
		_end_channel()
		return
	walk_path = PackedVector3Array()
	use_target = null
	attack_target = null
	if walker_player.current_animation != StringName(channel["anim"]):
		walker_player.play(StringName(channel["anim"]), ACT_BLEND)
	var p := _ground_under(get_viewport().get_mouse_position()) if not channel_hold else Vector3(NAN, 0, 0)
	if pad_used and not channel_hold:  # with the pad: along the left stick, else ahead
		var pd := _pad_direction()
		p = walker.position + Vector3(pd.x, pd.y, 0.0) * 10.0 if pd != Vector2.ZERO else Vector3(NAN, 0, 0)
	if channel.has("toward"):  # a probe's aim
		p = channel["toward"]
	var d := p - walker.position
	if not is_nan(p.x) and Vector2(d.x, d.y).length() > 1.0:
		turn_targets.erase(walker)
		walker.rotation.z = lerp_angle(walker.rotation.z, atan2(d.y, d.x), 1.0 - exp(-delta * FACE_RATE))
	if bool(channel["translate"]) and walk_map != null and (is_nan(p.x) or Vector2(d.x, d.y).length() > 2.0):
		var way := Vector3(cos(walker.rotation.z), sin(walker.rotation.z), 0.0)
		var step := float(channel["speed"]) * delta
		for try: Vector3 in [way, Vector3(way.x, 0, 0), Vector3(0, way.y, 0)]:  # along a wall when straight on is shut
			var next := walker.position + try * step
			var z: float = walk_map.height_at(next)
			if not is_nan(z) and walk_map.is_open(walk_map.cell_of(next)) and absf(z - walker.position.z) < 4.0:
				walker.position = Vector3(next.x, next.y, z)
				_move_body(walker)
				_squish_under_hero()
				break
	channel["next"] = float(channel["next"]) - delta
	while float(channel["next"]) <= 0.0 and not channel.is_empty():
		channel["next"] = float(channel["next"]) + float(channel["tick"])
		_channel_tick()


func _channel_tick() -> void:
	var cost := float(channel["cost"])  # its Continual Resource Cost after the reductions (_skill_cost)
	if _free_cost():
		cost = 0.0
	if cost > resource + 0.001:
		_status(_word("Not enough %s to use this skill." % resource_spec[0]))
		_end_channel()
		return
	resource -= cost
	channel["ticks"] = int(channel.get("ticks", 0)) + 1
	_new_blow(String(channel["power"]))  # a tick is one attack: its own life on hit
	var share := float(channel["share"]) * float(channel["tick"])
	if share <= 0.0:
		return
	var power := String(channel["power"])
	var missile: Dictionary = channel["missile"]
	if not missile.is_empty():
		_fly_missile(missile, _weapon_hit() * share * _damage_scale(), String(channel["kind"]), power)
		return
	var moving := bool(channel["translate"])
	var hit := _strike(_weapon_hit() * share, String(channel["kind"]), HIT_REACH, 180.0 if moving else HIT_ARC, power)
	if hit > 0:
		resource = minf(_resource_top(), resource + SkillsLib.gain(_native_game(), power))


func _end_channel() -> void:
	if channel.is_empty():
		return
	for h: int in channel.get("fx", []):
		if effect_groups != null:
			effect_groups.call("remove", h)
	channel = {}
	if walker_player != null and String(walker_player.current_animation).begins_with("hero/loop_"):
		walker_player.play(&"idle", ACT_BLEND)


## A skill's own missile: its Projectile Actor tag (0x40100, any of its maps), else the actor named
## after its power with "_projectile" (Wizard_MagicMissile -> Wizard_magicMissile_projectile.acr;
## "_impact" and "_explosion" likewise for where it strikes), only for a skill that deals damage; one
## without the tag also only when it is not an area around the hero: its English description sends
## something (Launch, Hurl, Throw, Shoot, Lob) or names no "within" (pairing by name and these words
## are ours). Its flight from the power's tags: Projectile Speed (0x50DB0, units a tick, default 1),
## Projectile Scale Velocity (0x40123), Projectile Count (0x50DB9, default 1), Projectile Spread Angle
## (0x50DBA, default 90 degrees), Pierce Chance (0x50D20), Projectile Min Target Distance (0x50DB8),
## IsLobbed (0x500C0), Projectile Throw Over Guys (0x40108) and Projectile Wall/Floor Explosion
## (0x4010A, the "wall" actor). {} for the others.
var skill_missiles := {}
static var _sends := RegEx.create_from_string("(?i)\\b(launch|hurl|throw|shoot|lob)\\b")
const TAG_PROJECTILE_ACTOR := 0x40100
const TAG_PROJECTILE_THROW_OVER := 0x40108
const TAG_PROJECTILE_WALL := 0x4010A
const TAG_PROJECTILE_SCALE_VELOCITY := 0x40123
const TAG_IS_LOBBED := 0x500C0
const TAG_PIERCE_CHANCE := 0x50D20
const TAG_PROJECTILE_SPEED := 0x50DB0
const TAG_PROJECTILE_MIN_DISTANCE := 0x50DB8
const TAG_PROJECTILE_COUNT := 0x50DB9
const TAG_PROJECTILE_SPREAD := 0x50DBA


func _skill_missile(g: Object, power: String) -> Dictionary:
	if skill_missiles.has(power):
		return skill_missiles[power]
	var out := {}
	if g == null or _skill_share(g, power) <= 0.0:
		skill_missiles[power] = out
		return out
	var base := power.get_file().get_basename()
	var tagged := _actor_of(g, SkillsLib.sno_tag(g, power, TAG_PROJECTILE_ACTOR))
	if not tagged.is_empty():
		out["projectile"] = tagged
	var list := "StringList" + char(92) + "Powers.stl|enUS"
	var texts: Dictionary = g.call("string_list", list) if g.call("has", list) else {}
	var said := SkillsLib.describe(g, power, texts) if not texts.is_empty() else ""
	if out.has("projectile") or _sends.search(said) != null or not said.contains("within"):
		for kind: String in ["projectile", "impact", "explosion"]:
			if out.has(kind):
				continue
			var want := ("Actor" + char(92) + base + "_" + kind + ".acr").to_lower()
			for f: String in g.call("list", "Actor" + char(92) + base + "_" + kind + ".acr"):
				if f.to_lower() == want:
					out[kind] = f
	if not out.has("projectile"):
		out = {}
	else:
		var wall := _actor_of(g, SkillsLib.sno_tag(g, power, TAG_PROJECTILE_WALL))
		if not wall.is_empty():
			out["wall"] = wall
		out["speed"] = SkillsLib.value_or(g, power, TAG_PROJECTILE_SPEED, 1.0) * 60.0  # units a second
		out["scale_velocity"] = SkillsLib.value_or(g, power, TAG_PROJECTILE_SCALE_VELOCITY, 0.0) > 0.0
		out["count"] = maxi(roundi(SkillsLib.value_or(g, power, TAG_PROJECTILE_COUNT, 1.0)), 1)
		out["spread"] = SkillsLib.value_or(g, power, TAG_PROJECTILE_SPREAD, PROJECTILE_SPREAD_DEFAULT)
		out["pierce"] = SkillsLib.value_or(g, power, TAG_PIERCE_CHANCE, 0.0)
		out["min_distance"] = SkillsLib.value_or(g, power, TAG_PROJECTILE_MIN_DISTANCE, 0.0)
		out["lobbed"] = SkillsLib.value_or(g, power, TAG_IS_LOBBED, 0.0) > 0.0
		out["throw_over"] = SkillsLib.value_or(g, power, TAG_PROJECTILE_THROW_OVER, 0.0) > 0.0
	skill_missiles[power] = out
	return out


## An actor's file for its SNO handle, "" when none or absent.
func _actor_of(g: Object, handle: int) -> String:
	if handle <= 0:
		return ""
	var n := String(g.call("sno_name", LevelAreas.GROUP_ACTOR, handle))
	var path := "Actor" + char(92) + n + ".acr"
	return path if not n.is_empty() and g.call("has", path) else ""


## A skill projectile's flight: MISSILE_RANGE game units (a standard projectile lives 75 / speed
## ticks), then it ends; aimed at the clicked foe or the ground point, straight ahead (at the minimum
## target distance, else MISSILE_AHEAD) when there is none, the foe is dead or nearer than the
## minimum. Its extra projectiles (count - 1) turn by spread x 0.125 x (floor(i / 2) + 1), right and
## left in turn. Each flies step by step and strikes the foes whose footprint (PAYLOAD_SIZE times
## their scale, ours) comes within MISSILE_RADIUS (ours: the projectile actor's cylinder is not read)
## of its path, each once; a foe struck stops it unless the Pierce Chance roll passes. A wall ends it
## (with its Wall/Floor Explosion actor); a thing that breaks in its way breaks and stops it. A lobbed
## one flies on an arc of LOB_HEIGHT and, thrown over the foes, strikes only where it comes down.
const MISSILE_RANGE := 75.0
const MISSILE_AHEAD := 200.0
const MISSILE_RADIUS := 1.0  # ours
const PROJECTILE_SPREAD_DEFAULT := 90.0  # degrees (the tag's default; ours: its value is not in the data we read)
const LOB_HEIGHT := 8.0  # ours: the arc's top above the line


func _fly_missile(missile: Dictionary, damage: float, kind := "", power := "", point := Vector3(NAN, 0, 0),
		clicked: Node3D = null) -> void:
	if walker == null or not is_instance_valid(walker):
		return
	var start := walker.position
	var aim := Vector2.ZERO
	if is_instance_valid(clicked) and not clicked.get_meta("dead", false):
		aim = Vector2(clicked.position.x - start.x, clicked.position.y - start.y)
	elif not is_nan(point.x):
		aim = Vector2(point.x - start.x, point.y - start.y)
	var least := float(missile.get("min_distance", 0.0))
	var facing := Vector2(cos(walker.rotation.z), sin(walker.rotation.z))
	if aim.length() < maxf(least, 0.01):
		aim = facing * (least if least > 0.0 else MISSILE_AHEAD)
	var speed := maxf(float(missile.get("speed", PROJECTILE_SPEED)), 1.0)
	if bool(missile.get("scale_velocity", false)):
		speed *= lerpf(0.75, 1.75, clampf(aim.length() / 40.0, 0.0, 1.0))
	var lobbed := bool(missile.get("lobbed", false))
	var reach: float = minf(aim.length(), MISSILE_RANGE) if lobbed else MISSILE_RANGE
	var turn := atan2(aim.y, aim.x)
	var spread := deg_to_rad(float(missile.get("spread", PROJECTILE_SPREAD_DEFAULT)))
	var cast := [blow_cast, blow_life_ok]  # the cast it belongs to (its life on hit)
	for i in int(missile.get("count", 1)):
		var yaw := turn
		if i > 0:
			var k := i - 1
			yaw += spread * 0.125 * (floori(k / 2.0) + 1) * (1.0 if k % 2 == 0 else -1.0)
		_launch_missile(missile, damage, kind, power, start, yaw, reach, speed, cast)


func _launch_missile(missile: Dictionary, damage: float, kind: String, power: String, start: Vector3, yaw: float,
		reach: float, speed: float, cast: Array) -> void:
	var way := Vector3(cos(yaw), sin(yaw), 0.0)
	var far := reach
	var walled := false
	if walk_map != null:
		far = walk_map.missile_reach(start, start + way * reach)
		walled = far < reach - 0.01
	var lift := Vector3(0, 0, PROJECTILE_HEIGHT)
	var node := effect_at(String(missile["projectile"]), start + lift, yaw)
	var m := {"at": 0.0, "done": false, "struck": [], "node": node, "tween": null}
	var throw_over := bool(missile.get("throw_over", false)) and bool(missile.get("lobbed", false))
	var arc := LOB_HEIGHT if bool(missile.get("lobbed", false)) else 0.0
	var finish := func(spot: Vector3, wall: bool) -> void:
		m["done"] = true
		if m["tween"] != null:
			(m["tween"] as Tween).kill()
		if node != null and is_instance_valid(node):
			node.queue_free()
		for look: String in ["impact", "explosion"]:
			if missile.has(look):
				_power_effect(String(missile[look]), spot)
		if wall and missile.has("wall"):
			_power_effect(String(missile["wall"]), spot)
	var strike := func(piece: Node3D) -> void:
		if sfx != null:
			sfx.call("play_hit", SfxLib.hero_blow(player_choice), piece.global_position)
		if not power.is_empty() and effect_groups != null:
			effect_groups.call("hero_contact", power, piece)
		var now_cast := [blow_cast, blow_life_ok]
		blow_cast = int(cast[0])
		blow_life_ok = bool(cast[1])
		hurt_foe(piece, damage, true, kind if not kind.is_empty() else _blow_kind())
		blow_cast = int(now_cast[0])
		blow_life_ok = bool(now_cast[1])
		if not power.is_empty():
			_control(_native_game(), power, [piece])
	# the foes and breakables met between `a` and `b` along the way (game units from the start); false
	# when it ends there
	var step := func(b: float) -> bool:
		var a := float(m["at"])
		m["at"] = b
		var p0 := Vector2(start.x, start.y) + Vector2(way.x, way.y) * a
		var dir := Vector2(way.x, way.y)
		var met: Array = []  # [along, piece]
		for piece: Node3D in world_actors.duplicate():
			if not piece.visible or piece in m["struck"]:
				continue
			var breaks := _breakable(piece)
			if not breaks and (not _foe(piece) or piece.get_meta("dead", false)):
				continue
			var c := Vector2(piece.position.x, piece.position.y)
			if breaks:
				var near: Vector3 = _thing_nearest(piece, start + way * clampf((c - Vector2(start.x, start.y)).dot(dir), a, b))
				c = Vector2(near.x, near.y)
			var size: float = MISSILE_RADIUS + (0.0 if breaks else _size(piece))
			var d := c - p0
			if _off_segment(d, dir, b - a) <= size:
				met.append([clampf(d.dot(dir), 0.0, b - a) + a, piece])
		met.sort_custom(func(x: Array, y: Array) -> bool: return float(x[0]) < float(y[0]))
		for e: Array in met:
			var piece: Node3D = e[1]
			if not is_instance_valid(piece):
				continue
			m["struck"].append(piece)
			var spot := start + way * float(e[0])
			if _breakable(piece):  # a barrel, a balustrade: it breaks, the missile ends
				_break_thing(_native_game(), piece)
				finish.call(spot, false)
				return false
			strike.call(piece)
			if randf() >= float(missile.get("pierce", 0.0)):
				finish.call(spot, false)
				return false
		return true
	var move := func(d: float) -> void:
		if bool(m["done"]):
			return
		var t := d / maxf(far, 0.01)
		if node != null and is_instance_valid(node):
			node.position = start + lift + way * d + Vector3(0, 0, arc * 4.0 * t * (1.0 - t))
		if throw_over:
			m["at"] = d
			return
		step.call(d)
	var landed := func() -> void:
		if bool(m["done"]):
			return
		var spot := start + way * far
		if throw_over:  # it comes down: what stands there
			m["at"] = maxf(far - MISSILE_RADIUS * 2.0, 0.0)
			if not bool(step.call(far + MISSILE_RADIUS)):
				return
		finish.call(spot, walled)
	if far <= 0.01:
		landed.call()
		return
	var fly := create_tween()
	m["tween"] = fly
	fly.tween_method(move, 0.0, far, far / speed)
	fly.tween_callback(landed)


## The skill's moment of contact: one that deals damage (its description's share of a weapon's blow,
## _skill_share) strikes what is in front, or sends its missile (_skill_missile); one that names none
## (a shout, an armour) strikes nothing and gains its resource at once.
func _skill_lands(power: String, name: String, aim := Vector3(NAN, 0, 0), reach := HIT_REACH, stage := -1,
		point := Vector3(NAN, 0, 0), clicked: Node3D = null) -> void:
	var g := _native_game()
	_new_blow(power)
	blow_skill = power
	blow_spends = g != null and SkillsLib.value(g, power, SkillsLib.TAG_COST, 1, []) > 0.0  # a spender (globes)
	blow_primary = _is_primary(power)
	if _summon_skill(g, power):  # its pets deal its damage (braki2 184)
		resource = minf(_resource_top(), resource + SkillsLib.gain(g, power))
		_status(name)
		return
	var share := _skill_share(g, power)
	var kind := _skill_kind(g, power)
	var over := _skill_over(g, power)  # damage dealt over seconds: a second's share now, the rest each second
	var missile := _skill_missile(g, power)
	if not missile.is_empty():
		_fly_missile(missile, _weapon_hit() * share * _damage_scale(), kind, power, point, clicked)
		resource = minf(_resource_top(), resource + SkillsLib.gain(g, power))
		_status(name)
		return
	var struck := []
	var hit := 0
	var shape := SkillsLib.payload(g, power, stage) if g != null and share > 0.0 else {}
	if not shape.is_empty() and walker != null:  # its contact map's Payload Type: the shape it hits
		var radius := SkillsLib.value(g, power, SkillsLib.TAG_ATTACK_RADIUS, 1, [])
		var source := aim if not is_nan(aim.x) else walker.position  # reaching afar: where it lands
		var foes := _payload_foes(shape, source, point, clicked, radius)
		hit = _hit_foes(foes, _weapon_hit() * share, kind, power, struck)
		hit += _break_in_reach(source, maxf(float(shape["p0"]), reach))
	elif share > 0.0 and not is_nan(aim.x):  # a skill reaching afar: what stands about the spot it lands on
		hit = _strike_at(aim, AREA_SPLASH, _weapon_hit() * share, kind, power, struck)
	elif share > 0.0:
		hit = _strike(_weapon_hit() * share, kind, reach, HIT_ARC, power, struck)
	if stage >= 0 and effect_groups != null:
		for piece: Node3D in struck:
			effect_groups.call("combo_contact", power, stage, piece, _hero_female())
	_control(g, power, struck, stage)
	if over > 1.0 and share > 0.0:
		_hurt_over_time(struck, _weapon_hit() * share * _damage_scale(), ceili(over) - 1, kind)
	var gain := SkillsLib.gain(g, power) if g != null and (hit > 0 or share == 0.0) else 0.0
	resource = minf(_resource_top(), resource + gain)
	if hit > 0 and current_hero.is_empty():  # the viewer's count; a game shows the skill's name
		_status("%s reaches %d %s%s" % [name, hit, "creature" if hit == 1 else "creatures",
				" (+%d %s)" % [int(gain), resource_spec[0]] if gain > 0.0 else ""])
	else:
		_status(name)


## T or the portal button: the town portal (UseStoneOfRecall, the hero's town-portal key). Refused
## where the level area the hero stands in has the "town portal not allowed" flag, and while its
## Cooldown Time runs; there is no rule of the town's waypoint. Else the cast starts: Player Town
## Portal (script event 18) is sent and the hero plays the power's Animation Tag for its Looping
## Animation Time (0x40480); walking away or dying (a blow too, when CAST_HIT_STOPS) stops it, and
## nothing else happens. Done: its cooldown starts and EnterStoneOfRecall takes the hero to the hub
## world of its act (_recall_tick); no portal stays in the field. The game's unlock (the Skill
## attribute keyed by the power, set by a "town portal unlock" item) is not kept by the engine:
## every hero may cast it (ours).
const RECALL_ENTER := "EnterStoneOfRecall"
const RECALL_EXIT := "ExitStoneOfRecall"
const RECALL_PORTAL_ENTER := "EnterRecallPortal"
const RECALL_PORTAL_EXIT := "ExitRecallPortal"
const TAG_LOOPING_TIME := 0x40480     # Looping Animation Time: the town portal's cast
const TAG_GENERIC_GROUP_0 := 0x40205  # Generic Effect Group 0: the proxy plays it where the hero stood
const PROXY_LIFE := 2.0               # the globals' generic proxy is removed after 2 s
const STONE_USED_EVENT := "StoneOfRecallUsed"  # the user event sent for the hero in the town (quests wait for it)
## The LevelArea flag "town portal not allowed" (dwFlags): bit 7 (ours: read over every .lvl, only
## the boss arenas, Belial's, Azmodan's, Diablo's and Adria's, and the duel world carry it).
const AREA_NO_TOWN_PORTAL := 0x80
const CAST_HIT_STOPS := false  # whether a blow stops the cast: the power's tags do not say (ours: no)
## The town portal under way: {"stage", "wait" (s), "until" (_now, set when the wait starts), ...}.
## Stages: "cast", "enter", "moved", "show", "exit" to the town; "back", "going_home" from it.
var recall := {}
var hero_hidden_until := 0.0  # hidden, untargetable, invulnerable and still until then (_now): the recall's buff
var arrival_facing := 0.0     # the hero's facing where arrival_spot puts it


func _open_portal() -> void:
	if hero_dead or not recall.is_empty() or hero_hidden():
		return
	var g := _native_game()
	if g == null or walker == null or walker_player == null or current_hero.is_empty():
		return
	if String(walker_player.current_animation).begins_with("hero/"):
		return
	var power := SkillsLib.power_named(g, SkillsLib.RECALL)
	if power.is_empty():
		return
	if _town_portal_barred(g):
		_status("%s: %s" % [_word("Town Portal"), "not allowed here"])
		return
	var now := _now()
	if float(skill_ready.get(power, 0.0)) > now:
		_status(_word("This skill is not ready."))
		return
	var key := _skill_animation(g, power, false)
	walk_path = PackedVector3Array()
	attack_target = null
	use_target = null
	if key != &"":
		_play_blended(walker_player, key, ACT_BLEND)
	var length := SkillsLib.value(g, power, TAG_LOOPING_TIME, 1, [])
	if length <= 0.0:
		length = walker_player.current_animation_length if key != &"" else 0.3
	recall = {"stage": "cast", "wait": length, "key": key, "power": power, "life": life}
	if scripting != null:
		scripting.call("town_portal_cast")


## Whether the level area the hero stands in bars the town portal (AREA_NO_TOWN_PORTAL).
func _town_portal_barred(g: Object) -> bool:
	var area := hero_area if not hero_area.is_empty() else area_at(walker.position)
	if area.is_empty():
		return false
	return (int(_level_area(g, area.get_file().get_basename()).get("flags", 0)) & AREA_NO_TOWN_PORTAL) != 0


func hero_hidden() -> bool:
	return hero_hidden_until > _now()


## The recall's buff on (Invulnerable, Untargetable, Hidden, Power_Immobilize, CantStartDisplayedPowers)
## or off: the hero unseen, not struck nor noticed (hero_is_ghost), and still.
func _hide_hero(on: bool) -> void:
	hero_hidden_until = INF if on else 0.0
	if on:
		walk_path = PackedVector3Array()
		attack_target = null
		use_target = null
	if walker != null and is_instance_valid(walker):
		walker.visible = not on


## Script Formula `slot` of the power named `base` (EnterStoneOfRecall...), 0 when absent.
func _recall_formula(base: String, slot: int) -> float:
	var g := _native_game()
	var power := SkillsLib.power_named(g, base) if g != null else ""
	return SkillsLib.value(g, power, SkillsLib.formula_tag(slot), 1, []) if not power.is_empty() else 0.0


## The proxy of a recall power at `at`: the power's Generic Effect Group 0, removed after PROXY_LIFE.
func _recall_proxy(base: String, at: Vector3) -> void:
	var g := _native_game()
	var power := SkillsLib.power_named(g, base) if g != null else ""
	if power.is_empty() or effect_groups == null:
		return
	var group := String(effect_groups.call("power_group", power, TAG_GENERIC_GROUP_0))
	if group.is_empty():
		return
	var handle := int(effect_groups.call("play", group, null, at))
	if handle != 0:
		get_tree().create_timer(PROXY_LIFE).timeout.connect(func() -> void:
			if effect_groups != null:
				effect_groups.call("remove", handle))


## Every frame, the town portal under way (the powers' numbers read from their files):
## - "cast": UseStoneOfRecall's animation plays (again when it ends) until its Looping Animation Time;
##   walking away, death (or a blow) stops it. Done: its Cooldown Time starts, then "enter".
## - "enter": EnterStoneOfRecall: hidden (_hide_hero); its proxy where the hero stood; after its
##   Script Formula 0 the return place is kept and the hero moved (_recall_move): "moved".
## - "show": come to the hub (_recall_arrived, StoneOfRecallUsed sent); after EnterStoneOfRecall's
##   Script Formula 3 the town side shows at the HearthPortal spot; "exit".
## - "exit": after its Script Formula 4 the hero walks out (ExitStoneOfRecall: to its spot plus that
##   power's Script Formulas 1, 2 on x and y), its own hiding lasting its Script Formula 0.
## - "back": through the town side: EnterRecallPortal, hidden, its proxy; after its Script Formula 0
##   the hero is put back at the return place and the portal is gone (_recall_back); "going_home"
##   until it has arrived, where ExitRecallPortal's proxy plays.
func _recall_tick() -> void:
	if walker == null or not is_instance_valid(walker):
		return
	if hero_hidden():
		walk_path = PackedVector3Array()
	if recall.is_empty() or menus.call("is_loading"):
		return
	var now := _now()
	if not recall.has("until"):  # the wait starts once the world shows
		recall["until"] = now + float(recall.get("wait", 0.0))
	var stage := String(recall["stage"])
	if stage == "cast":
		if hero_dead or not walk_path.is_empty() or (CAST_HIT_STOPS and life < float(recall["life"])):
			recall = {}  # stopped: nothing else happens
			return
		var key: StringName = recall["key"]
		if now < float(recall["until"]):
			if key != &"" and walker_player != null and walker_player.current_animation != key:
				_play_blended(walker_player, key, ACT_BLEND)  # the cast's animation loops for its time
			return
		var g := _native_game()
		var power := String(recall["power"])
		var cooldown := SkillsLib.value(g, power, SkillsLib.TAG_COOLDOWN, 1, []) if g != null else 0.0
		skill_cooldown[power] = cooldown
		skill_ready[power] = now + cooldown
		_hide_hero(true)
		_recall_proxy(RECALL_ENTER, walker.position)
		recall = {"stage": "enter", "wait": _recall_formula(RECALL_ENTER, 0)}
		return
	if now < float(recall["until"]):
		return
	match stage:
		"enter":
			_recall_move()
		"back":
			_recall_back()
		"show":
			_town_side()
			recall = {"stage": "exit", "wait": _recall_formula(RECALL_ENTER, 4)}
		"exit":
			var out := Vector3(_recall_formula(RECALL_EXIT, 1), _recall_formula(RECALL_EXIT, 2), 0.0)
			var hidden := _recall_formula(RECALL_EXIT, 0)
			_hide_hero(false)
			if hidden > 0.0:
				hero_hidden_until = now + hidden
			if walk_map != null and out != Vector3.ZERO:
				walk_path = walk_map.find_path(walker.position,
						walk_map.centre_of(walk_map.nearest_walkable(walker.position + out, 10)))
			recall = {}


## The hub world of an act, where the town portal comes out (the Act record's start locations,
## D3Game.act_info): the first override whose quest range holds now and which names both a start
## world and a hub world gives its hub world; else the default start world. In Adventure Mode the
## open world's hub.
func _hub_of_act(act: int) -> String:
	if adventure_mode:
		return ADVENTURE_HUB
	var g := _native_game()
	if g == null or act < 0 or act >= QuestsLib.ACTS.size():
		return ""
	var info: Dictionary = g.call("act_info", QuestsLib.ACTS[act])
	for o: Dictionary in info.get("start_overrides", []):
		if not String(o["world"]).is_empty() and not String(o["hub_world"]).is_empty() \
				and _range_holds(String(o["quest_range"])):
			return String(o["hub_world"])
	return String(info.get("start_world", ""))


## The hub world a town portal record leads to: the one kept with it, else (a save from before) its act's.
func _portal_hub(rec: Dictionary) -> String:
	var hub := String(rec.get("hub", ""))
	return hub if not hub.is_empty() else _hub_of_act(int(rec.get("act", _hero_act())))


## The move to the town: the hero's place (world, position, facing) kept as the return place (an
## earlier one overwritten), then the hero put at the hub's HearthPortal spot keeping its facing.
func _recall_move() -> void:
	var here := String(current_hero.get("world", ""))
	var act := _hero_act()
	var hub := _hub_of_act(act)
	if hub.is_empty():
		_recall_end()
		return
	var p := walker.position
	current_hero["town_portal"] = {"world": here, "position": [p.x, p.y, p.z], "facing": walker.rotation.z,
			"act": act, "hub": hub, "area": hero_area}  # the area: a bounty's reward in town
	_close_portal_piece()  # an earlier town side, when the hub is shown
	_save_hero()
	recall = {"stage": "moved", "facing": walker.rotation.z}
	if hub == here:
		if not hearth_spot.is_empty() and walk_map != null:
			walker.position = walk_map.centre_of(walk_map.nearest_walkable(hearth_spot["position"], 60))
		_recall_arrived()
		return
	_recall_travel(hub, Callable(self, "_arrive_by_hearth"))


## Back from the town side: the hero put at the return place exactly (world, position, facing), the
## record cleared (the portal is gone); when that world cannot be built, only the record goes.
func _recall_back() -> void:
	var rec: Dictionary = current_hero.get("town_portal", {})
	current_hero.erase("town_portal")
	_close_portal_piece()
	var world := String(rec.get("world", ""))
	var p: Array = rec.get("position", [0, 0, 0])
	var at := Vector3(float(p[0]), float(p[1]), float(p[2]))
	recall = {"stage": "going_home"}
	if world.is_empty():
		_save_hero()
		_recall_end()
		return
	if world == String(current_hero.get("world", "")):
		if walk_map != null:
			walker.position = walk_map.centre_of(walk_map.nearest_walkable(at, 60))
		walker.rotation.z = float(rec.get("facing", walker.rotation.z))
		_save_hero()
		_recall_arrived()
		return
	arrival_facing = float(rec.get("facing", 0.0))
	_recall_travel(world, Callable(), at)


## To another world for the recall; when it cannot be built the hero stays, shown again.
func _recall_travel(world: String, setup: Callable, spot: Variant = null) -> void:
	var from := String(current_hero.get("world", ""))
	arrival_spot = spot
	await _travel_world(world, setup)
	arrival_spot = null
	if String(current_hero.get("world", "")) == from:
		_recall_end()


## The hero has come where the recall took it (its world built, or moved within the one shown).
func _recall_arrived() -> void:
	var stage := String(recall.get("stage", ""))
	if stage == "moved":
		_hide_hero(true)  # a new world's hero is drawn afresh
		if scripting != null:
			scripting.call("user_event", STONE_USED_EVENT)
		recall = {"stage": "show", "wait": _recall_formula(RECALL_ENTER, 3)}
	elif stage == "going_home":
		_recall_end()
		_recall_proxy(RECALL_PORTAL_EXIT, walker.position)


func _recall_end() -> void:
	recall = {}
	_hide_hero(false)


## The town side of the hero's town portal at the hub's HearthPortal spot, turned as its marker.
func _town_side() -> void:
	var g := _native_game()
	if g == null or hearth_spot.is_empty() or not current_hero.has("town_portal"):
		return
	var q: Variant = hearth_spot["rotation"]
	var turn := 2.0 * atan2(float(q.z), float(q.w)) if q is Quaternion or q is Vector4 else 0.0
	_portal_piece_at(g, hearth_spot["position"], turn, "back", true)


## The hero's town portal's piece at `at` facing `facing`: "out" where it was opened, "back" in the
## town. `opening`: it plays its opening first.
func _portal_piece_at(g: Object, at: Vector3, facing: float, side: String, opening := false) -> void:
	if portal_piece != null and is_instance_valid(portal_piece):
		world_actors.erase(portal_piece)
		portal_piece.queue_free()
	portal_piece = null
	if walker == null or not is_instance_valid(walker):
		return
	var actor := "Actor" + char(92) + PORTAL_ACTOR + ".acr"
	var info: Dictionary = g.call("actor_info", actor) if g.call("has", actor) else {}
	var app := String(info.get("appearance", ""))
	var piece := _world_piece(g, app, info.get("looks", []), actor) if not app.is_empty() else null
	if piece == null:
		_status("no town portal actor in this game folder")
		return
	piece.position = at
	piece.basis = Basis(Vector3(0, 0, 1), facing + PI)
	piece.name = "HeroTownPortal"
	piece.set_meta("actor", actor)
	piece.set_meta("app", app)
	piece.set_meta("hero_portal", side)
	walker.get_parent().add_child(piece)
	for e: Array in _standing_particles(info):
		_attach_stand_in(g, piece, app, e)
	portal_piece = piece
	world_actors.append(piece)  # pointed at and clicked
	var anims := _native_anim_items(actor, info).filter(func(i: Dictionary) -> bool: return i["map"] == "default")
	var open_anim := {}
	var idle_anim := {}
	for i: Dictionary in anims:
		var t := String(i["tag"]).to_lower()
		if t.begins_with("open") and open_anim.is_empty():
			open_anim = i
		elif (t.contains("idle") or t.contains("neutral")) and idle_anim.is_empty():
			idle_anim = i
	var first: Dictionary = open_anim if opening and not open_anim.is_empty() else idle_anim
	if not first.is_empty():
		picked = piece
		_play_on_picked(first)
		if first == open_anim and not idle_anim.is_empty():  # then it stands open
			var player := _actor_player(piece)
			if player != null:
				player.animation_finished.connect(func(_n: StringName) -> void:
					if is_instance_valid(piece):
						picked = piece
						_play_on_picked(idle_anim), CONNECT_ONE_SHOT)
	if opening:
		for e: Dictionary in info.get("events", []):  # its sounds as it comes (as effect_at plays them)
			var sound := String(e["file"])
			if int(e["message"]) == MESSAGE_FROM_START and int(e["attach"]) == 3 and int(e["trigger"]) in [0, 25] \
					and sound.ends_with(".snd") and sfx != null:
				sfx.call("play_at", sound, piece.global_position)
		_status(_word("Town Portal"))


## The hero's town portal as the save keeps it, in the world shown: its town side at the HearthPortal
## spot of its hub world; a rift's portal where the guardian fell. A save from before, whose portal
## stood in the field, keeps that place as the return place. A recall under way goes on.
func _show_town_portal() -> void:
	var g := _native_game()
	if g == null or walker == null:
		return
	if String(recall.get("stage", "")) in ["moved", "going_home"]:
		_recall_arrived()
		return
	var rec: Dictionary = current_hero.get("town_portal", {})
	if rec.is_empty():
		return
	var here := String(current_hero.get("world", ""))
	if bool(rec.get("rift", false)) and String(rec.get("world", "")) == here:
		var p: Array = rec.get("position", [0, 0, 0])
		_portal_piece_at(g, Vector3(float(p[0]), float(p[1]), float(p[2])), float(rec.get("facing", 0.0)), "out")
		return
	if _portal_hub(rec) == here:
		_town_side()


## Through the hero's town portal: its town side back to the return place (EnterRecallPortal, then
## _recall_back); a rift's portal to the town as the cast's end takes the hero (EnterStoneOfRecall).
func _through_town_portal(piece: Node3D) -> void:
	if not current_hero.has("town_portal") or not recall.is_empty() or hero_dead or _now() < portal_next_time:
		return
	portal_next_time = _now() + PORTAL_LOCK
	_hide_hero(true)
	if String(piece.get_meta("hero_portal", "")) == "out":
		_recall_proxy(RECALL_ENTER, walker.position)
		recall = {"stage": "enter", "wait": _recall_formula(RECALL_ENTER, 0)}
		return
	_recall_proxy(RECALL_PORTAL_ENTER, walker.position)
	recall = {"stage": "back", "wait": _recall_formula(RECALL_PORTAL_ENTER, 0)}


## The developer tools' portals of the world shown (portal_config.gd), placed with their ways.
func _place_added_portals() -> void:
	var g := _native_game()
	if g == null or walker == null or current_hero.is_empty():
		return
	for rec: Dictionary in portal_config.added(String(current_hero.get("world", ""))):
		_spawn_added_portal(g, rec)
	portal_config.fill()


func _spawn_added_portal(g: Object, rec: Dictionary) -> void:
	var actor := String(rec.get("actor", ""))
	if not bool(g.call("has", actor)):
		_status("%s: no such actor" % actor)
		return
	var info: Dictionary = g.call("actor_info", actor)
	var app := String(info.get("appearance", ""))
	var piece := _world_piece(g, app, info.get("looks", []), actor) if not app.is_empty() else null
	if piece == null:
		return
	var p: Array = rec.get("position", [0, 0, 0])
	var at := Vector3(float(p[0]), float(p[1]), float(p[2]))
	piece.position = at
	piece.basis = Basis(Vector3(0, 0, 1), float(rec.get("facing", 0.0)) + PI)
	piece.name = "AddedPortal"
	piece.set_meta("actor", actor)
	piece.set_meta("app", app)
	walker.get_parent().add_child(piece)
	for e: Array in _standing_particles(info):
		_attach_stand_in(g, piece, app, e)
	_play_world_animation(g, piece, app, _tagged_animation(info, STANDING_TAGS))
	world_actors.append(piece)
	var dest := String(rec.get("dest", ""))
	if not dest.is_empty():
		ways.append({"position": at, "worlds": [dest], "entrance": -1})


## The developer tools' "add a portal": before the hero, leading to `dest`; kept for this world.
func add_dev_portal(actor: String, dest: String) -> void:
	var g := _native_game()
	if g == null or walker == null or current_hero.is_empty():
		_status("portals are added for a hero being played")
		return
	var facing := walker.rotation.z
	var at := walker.position + Vector3(cos(facing), sin(facing), 0.0) * PORTAL_AHEAD
	if walk_map != null:
		at = walk_map.centre_of(walk_map.nearest_walkable(at, 10))
	_spawn_added_portal(g, portal_config.add(String(current_hero.get("world", "")), actor, at, facing, dest))


## The developer tools' "build the world again": the hero stays where it stands.
func rebuild_world() -> void:
	if current_hero.is_empty() or walker == null:
		return
	arrival_spot = walker.position
	arrival_facing = walker.rotation.z
	await _travel_world(String(current_hero.get("world", "")), Callable())
	arrival_spot = null


func shown_world_path() -> String:
	return String(current_hero.get("world", shown_world))


## The town portal's piece closes: its Closing played, then it goes.
func _close_portal_piece() -> void:
	var piece := portal_piece
	portal_piece = null
	if piece == null or not is_instance_valid(piece):
		return
	world_actors.erase(piece)
	var info: Dictionary = _native_game().call("actor_info", String(piece.get_meta("actor", "")))
	for i: Dictionary in _native_anim_items(String(piece.get_meta("actor", "")), info):
		if String(i["map"]) == "default" and String(i["tag"]).to_lower().begins_with("clos"):
			picked = piece
			_play_on_picked(i)
			get_tree().create_timer(1.5).timeout.connect(func() -> void:
				if is_instance_valid(piece):
					piece.queue_free())
			return
	piece.queue_free()


func _arrive_by_hearth(on: bool) -> void:
	arrival_hearth = on


## Builds another world for the hero being played, as a waypoint does; `setup` (on, then off) marks
## how it arrives.
func _travel_world(world: String, setup: Callable) -> void:
	if _buildable([world]).is_empty():
		_status("%s: this world cannot be built yet" % world.get_file().get_basename())
		return
	menus.call("show_loading", "", _loading_act(world))
	await get_tree().process_frame
	await get_tree().process_frame
	_save_hero()
	current_hero["came_from"] = String(current_hero.get("world", ""))
	current_hero["world"] = world
	current_hero["started"] = true
	if setup.is_valid():
		setup.call(true)
	_play_hero(current_hero)
	if setup.is_valid():
		setup.call(false)
	ways_armed = false


## The act the hero is in: that of the world shown's waypoints, else the last one it was in (saved).
func _hero_act() -> int:
	var here := String(current_hero.get("world", ""))
	if here == ADVENTURE_HUB:
		return 0
	if waypoint_panel != null:
		for p: Dictionary in waypoint_panel.places:
			if String(p["world"]) == here:
				current_hero["act"] = int(p["act"])
				return int(p["act"])
	return int(current_hero.get("act", 0))


## The act a world belongs to, for its loading screen (0 Act I .. 4 Act V): the act of a campaign
## waypoint in it, else what its name says (_act_of_world: a2/ca, a3, a4, x1).
func _loading_act(world: String) -> int:
	if waypoint_panel != null:
		for p: Dictionary in waypoint_panel.places:
			if String(p["world"]) == world:
				return int(p["act"])
	return _act_of_world(world) - 1


## An act's town: its first campaign waypoint (New Tristram, the refugee camp, Bastion's Keep...).
func _town_of_act(act: int) -> Dictionary:
	if waypoint_panel == null:
		return {}
	for p: Dictionary in waypoint_panel.places:
		if int(p["act"]) == act:
			if adventure_mode and String(p["world"]) == FIRST_WORLD:
				var town := p.duplicate()
				town["world"] = ADVENTURE_HUB
				return town
			return p
	return {}


## Whether the hero stands in the town itself: in its world, the town's waypoint the nearest one.
func _in_town(town: Dictionary) -> bool:
	if String(town.get("world", "")) != String(current_hero.get("world", "")) or walker == null:
		return false
	var best := ""
	var near := INF
	for area: String in here_waypoints:
		var d := _flat_distance(here_waypoints[area], walker.position)
		if d < near:
			near = d
			best = area
	return best == String(town["area"])


## The portals the game places that are not the story's nor the hero's: left out. "hearth": the town's
## portal spot (gizmo HearthPortal: the hero's town portal comes out there); "story": tagged Disabled
## in Story Mode Games (0x806); "adventure": of the adventure mode's quest range (x1_OpenWorld); "other":
## leading to the adventure mode's, the event and the test worlds (rifts, the Uber worlds, the QA and
## dev worlds, the anniversary's Old Tristram). Our reading of the names.
func _portal_left_out(g: Object, actor: String, m: Dictionary) -> String:
	var info: Dictionary = g.call("actor_info", actor)
	if int(info.get("gizmo_type", -1)) == GIZMO_HEARTH:
		return "hearth"
	if int((m.get("tags", {}) as Dictionary).get(0x806, 0)) != 0 and not adventure_mode:
		return "story"
	if String(m.get("quest_range", "")).containsn("OpenWorld") and not adventure_mode:
		return "adventure"
	var dest := String(m.get("dest_world", "")).to_lower()
	for w: String in HIDDEN_PORTAL_WORLDS:
		if dest.contains(w) and not (adventure_mode and w == "adventure_mode"):
			return "other"
	return ""


## A boss portal's marker (gizmo 66) given its encounter's first world and entrance (BossEncounter,
## boss_encounters.gd) and the encounter's name (what it does is weighed when it is used:
## _boss_portal_use); a town portal the story opens (gizmo 11, with a quest range: Adria's in the
## sewers) the town of the hero's act. Unchanged when none is found or the encounter's world is one
## of those left out (the Uber worlds...).
func _boss_portal_mark(g: Object, actor: String, m: Dictionary, gizmo: int) -> Dictionary:
	var to := ""
	var entrance := -1
	var encounter := ""
	if gizmo == BossLib.GIZMO_BOSS_PORTAL:
		var e := BossLib.of_portal(g, actor, String(m.get("quest_range", "")))
		if e.is_empty():
			return m
		to = String(e["worlds"][0])
		entrance = int(e["entrance"])
		encounter = String(e["name"])
	elif not String(m.get("quest_range", "")).is_empty():
		to = String(_town_of_act(_hero_act()).get("world", ""))
	if to.is_empty() or HIDDEN_PORTAL_WORLDS.any(func(w: String) -> bool: return to.to_lower().contains(w)):
		return m
	var out := m.duplicate()
	out["dest_world"] = to
	out["entrance"] = entrance
	if not encounter.is_empty():
		out["encounter"] = encounter
	return out


## Whether a quest range holds now (no quests: it does).
func _range_holds(range_path: String) -> bool:
	return quests == null or (quests.get("state") as Dictionary).is_empty() or bool(quests.call("range_active", range_path))


## Whether a quest range is over: it does not hold and the hero is past the end of each of its parts
## (an act quest's place in the story after the part's end step, or a quest outside the act past it).
## A range with no end, or no quests, is never over.
func _range_passed(range_path: String) -> bool:
	if range_path.is_empty() or quests == null or (quests.get("state") as Dictionary).is_empty() \
			or bool(quests.call("range_active", range_path)):
		return false
	var parts: Array = quests.call("range_parts", range_path)
	if parts.is_empty():
		return false
	var state: Dictionary = quests.get("state")
	var story: Array = quests.get("story")
	var now := int(quests.call("current_place"))
	for part: Dictionary in parts:
		var end_q := String(part["end_quest"])
		if end_q.is_empty():
			return false
		if story.has(end_q):
			if now <= int(quests.call("place", end_q, int(part["end_step"]))):
				return false
		elif not state.has(end_q) or (int(quests.call("_step_place", end_q, int(state[end_q])))
				<= int(quests.call("_step_place", end_q, int(part["end_step"])))):
			return false
	return true


## Every few seconds: the story's portals are shown while their quest ranges hold; a boss portal
## while it leads somewhere (_boss_portal_use).
func _check_range_portals(delta: float) -> void:
	range_check -= delta
	if range_check > 0.0 or range_portals.is_empty():
		return
	range_check = 2.0
	for e: Array in range_portals:
		if is_instance_valid(e[0]):
			(e[0] as Node3D).visible = _range_portal_shown(e)


## A story's portal [piece, quest range, encounter name] shown now.
func _range_portal_shown(e: Array) -> bool:
	var encounter := BossLib.named(_native_game(), String(e[2]))
	return _range_holds(String(e[1])) if encounter.is_empty() else _boss_portal_use(encounter) != "none"


## --- Boss encounters (BossEncounter .bos, boss_encounters.gd), as the game runs them; there is no
## door locking in it: the scripts shut and open the ways. One runs at a time; the hero is its only
## player. ---
const BOSS_TICK := 0.5        # seconds between the running encounter's checks
## The encounter running: {"e": its record, "in": the hero takes part (InBossEncounter; else a former
## participant), "down": the hero lay dead in it at the last check}; {} none.
var boss_run := {}
var boss_wait := 0.0
var bosses_won := {}          # the game's completed encounters (name -> true): their portals plain portals
var boss_fallen := false      # the encounter's boss died in this world, this visit
var boss_fight_of := ["", {}]  # [world, its encounter or {}]


## What a boss portal does now: "plain" (to the first world at its entrance, no fight), "none"
## (nothing), "start" (the encounter starts). Campaign: plain once its quest range is over or it is
## completed; before its range plain with Work As Portal Before Quest Range, else nothing; while the
## range holds it starts. Adventure Mode: plain with Always Work As Portal In Open World or completed
## in this game, else it starts. While another one runs: plain (ours).
func _boss_portal_use(e: Dictionary) -> String:
	if not boss_run.is_empty() or bosses_won.has(String(e["name"])):
		return "plain"
	if adventure_mode:
		return "plain" if bool(e["portal_in_open_world"]) else "start"
	var range_path := String(e["range"])
	if _range_passed(range_path):
		return "plain"
	if not _range_holds(range_path):
		return "plain" if bool(e["portal_before_range"]) else "none"
	return "start"


## Whether the hero is in one of an encounter's boss worlds.
func _in_boss_worlds(e: Dictionary) -> bool:
	var here := String(current_hero.get("world", "")).replace("/", char(92))
	for w: String in e["worlds"]:
		if w.replace("/", char(92)).nocasecmp_to(here) == 0:
			return true
	return false


## An encounter starts (no vote with one player): the hero takes part (InBossEncounter), its harmful
## buffs are gone (a chill, an elite's hold or fear), its running power stops and its queue empties,
## it stands idle; then it goes to the first world at the entrance (_take_way), faded in over the
## record's fade-in time, and the Start script's OnStart runs (_boss_started).
func _boss_begin(e: Dictionary) -> void:
	boss_run = {"e": e, "in": true, "down": false}
	boss_wait = BOSS_TICK
	hero_chill_until = 0.0
	if affix_powers != null:
		affix_powers.set("held_until", 0.0)
		affix_powers.set("feared_until", 0.0)
	walk_path = PackedVector3Array()
	attack_target = null
	use_target = null
	if walker_player != null and walker_player.has_animation(&"idle"):
		walker_player.play(&"idle", 0.1)


func _boss_started() -> void:
	if boss_run.is_empty():
		return
	var e: Dictionary = boss_run["e"]
	if not _in_boss_worlds(e):  # its world could not be built: no fight
		boss_run = {}
		return
	if scripting != null:
		scripting.call("encounter_script", String(e["start"]), "OnStart")
	_fade_in(float(e["fade"]))


## The screen comes up from black over `seconds` once the world shows (a boss encounter's warp).
func _fade_in(seconds: float) -> void:
	if seconds <= 0.0:
		return
	var layer := CanvasLayer.new()
	layer.layer = 100
	var black := ColorRect.new()
	black.color = Color.BLACK
	black.set_anchors_preset(Control.PRESET_FULL_RECT)
	black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(black)
	add_child(layer)
	while menus.call("is_loading"):
		await get_tree().process_frame
	var tween := create_tween()
	tween.tween_property(black, "color:a", 0.0, seconds)
	tween.tween_callback(layer.queue_free)


## Every BOSS_TICK while an encounter runs: in the campaign it completes once its quest range is
## over; the hero out of its boss worlds is a former participant, and with none taking part it
## resets. While the hero lies dead in it, it does not rise where it fell (the corpse's revive timer
## cancelled): the checkpoint takes it out (_hero_respawns). None running and the hero in a boss
## world whose portal would start it (a save loaded there): it takes part at once (ours).
func _boss_tick(delta: float) -> void:
	if current_hero.is_empty() or menus.call("is_loading"):
		return
	boss_wait -= delta
	if boss_wait > 0.0:
		return
	boss_wait = BOSS_TICK
	if boss_run.is_empty():
		var here := _boss_fight()
		if not here.is_empty() and not hero_dead and _boss_portal_use(here) == "start":
			boss_run = {"e": here, "in": true, "down": false}
			if scripting != null:
				scripting.call("encounter_script", String(here["start"]), "OnStart")
		return
	var e: Dictionary = boss_run["e"]
	if not adventure_mode and _range_passed(String(e["range"])):
		_boss_complete()
		return
	if bool(boss_run["in"]) and not _in_boss_worlds(e):
		boss_run["in"] = false
	if not bool(boss_run["in"]):
		_boss_reset()
		return
	if hero_dead and not bool(boss_run["down"]):
		boss_run["down"] = true
		deaths += 1  # its timer no longer counts
	elif not hero_dead:
		boss_run["down"] = false


## The encounter resets: the Reset script's OnReset (with the former participant), Boss Encounter
## Reset (script event 52); with Reset On Fail its boss worlds are deleted (laid out and built afresh
## next time) and, with Reset Quest Step too, the quest goes back to the first step of its range.
func _boss_reset() -> void:
	var e: Dictionary = boss_run["e"]
	boss_run = {}
	if scripting != null:
		scripting.call("encounter_script", String(e["reset"]), "OnReset")
		scripting.call("boss_encounter_reset")
	if not bool(e["reset_on_fail"]):
		return
	var dungeons: Dictionary = current_hero.get("dungeons", {})
	for w: String in e["worlds"]:
		dungeons.erase(w)
	var parts: Array = quests.call("range_parts", String(e["range"])) if quests != null and bool(e["reset_quest_step"]) else []
	if not parts.is_empty():
		var first: Dictionary = parts[0]
		var quest := String(first["start_quest"]) if not String(first["start_quest"]).is_empty() else String(first["end_quest"])
		if not quest.is_empty():
			quests.call("set_step", quest, int(first["start_step"]))
	_save_hero()


## The encounter completes: the Complete script's OnComplete (with the participant and the former
## one); with Cleanup Monsters And Powers the living hero is healed to full and every living foe in
## the boss worlds dies with no experience, no loot and no globe, its harmful effects gone. Its portal
## is a plain portal from then on (bosses_won).
func _boss_complete() -> void:
	var e: Dictionary = boss_run["e"]
	boss_run = {}
	bosses_won[String(e["name"])] = true
	if scripting != null:
		scripting.call("encounter_script", String(e["complete"]), "OnComplete")
	if not bool(e["cleanup"]) or not _in_boss_worlds(e):
		return
	if not hero_dead:
		life = life_max
	var g := _native_game()
	for w: Dictionary in wanderers.duplicate():
		var piece: Node3D = w["piece"]
		if is_instance_valid(piece) and piece.visible and _foe(piece):
			piece.set_meta("life", 0.0)
			_die(g, piece)  # not _reward: nothing is gained
	if affix_powers != null:
		affix_powers.call("clear")  # the foes' powers do no more harm


## A boss died: in Adventure Mode, where no quest range ends the encounter, the running encounter's
## boss dying in its world completes it (ours).
func _boss_died(piece: Node3D) -> void:
	if not boss_fallen and _is_fight_boss(piece):
		boss_fallen = true
		if adventure_mode and not boss_run.is_empty() and String((boss_run["e"] as Dictionary)["name"]) == String(_boss_fight().get("name", "")):
			_boss_complete()


## A boss encounter runs in the world shown (the scripts' fight proxies start: scripting._appear).
func boss_encounter_running() -> bool:
	return not boss_run.is_empty() and _in_boss_worlds(boss_run["e"])


## The players of the running encounter (BossEncounterGetPlayers): the hero while it takes part.
func boss_players() -> Array:
	return [1.0] if not boss_run.is_empty() and bool(boss_run["in"]) else []


## Revive at Checkpoint while an encounter runs and the hero lies in its boss world: back at the save
## point it last reached, when that is outside the boss worlds (the encounter then resets). False
## when there is none such.
func _boss_checkpoint() -> bool:
	if boss_run.is_empty() or not _in_boss_worlds(boss_run["e"]):
		return false
	var saved: Dictionary = current_hero.get("save_point", {})
	var world := String(saved.get("world", ""))
	if world.is_empty() or world == String(current_hero.get("world", "")):
		return false
	life = life_max
	hero_dead = false
	_travel_world(world, Callable())
	return true


## The encounter of the world shown ({} none): of two with that world (x1_Urzael and its open world
## copy), the one whose quest range holds (ours).
func _boss_fight() -> Dictionary:
	var here := String(current_hero.get("world", ""))
	if boss_fight_of[0] != here:
		boss_fight_of = [here, {}]
		for e: Dictionary in BossLib.all(_native_game()):
			var best: Dictionary = boss_fight_of[1]
			if _in_boss_worlds(e) and (best.is_empty() or (_range_holds(String(e["range"]))
					and not _range_holds(String(best["range"])))):
				boss_fight_of[1] = e
	return boss_fight_of[1]


## Whether a creature is its world's encounter boss: its actor, or one named after it (the encounter
## names Belial, the fight's Belial_TrueForm).
func _is_fight_boss(piece: Node3D) -> bool:
	var boss := String(_boss_fight().get("boss", "")).get_file().get_basename().to_lower()
	var actor := String(piece.get_meta("actor", "")).get_file().get_basename().to_lower()
	return not boss.is_empty() and (actor == boss or actor.begins_with(boss + "_"))


## A way not taken: behind a closed passage, or a boss portal that does nothing now.
func _way_shut(w: Dictionary) -> bool:
	if _behind_closed_passage(w["position"]):
		return true
	var encounter := BossLib.named(_native_game(), String(w.get("encounter", "")))
	return not encounter.is_empty() and _boss_portal_use(encounter) == "none"


## A way whose opening a closed passage stands in (the blacksmith's cellar door before he opens it, a
## door not yet broken): shut until the passage opens or is gone (ours; the game's portal is a
## separate actor a script enables).
const PASSAGE_COVER := 10.0


func _behind_closed_passage(at: Vector3) -> bool:
	if walk_map == null or walk_map.is_empty():
		return false
	var cell: Vector2i = walk_map.cell_of(at)
	for b: Dictionary in blockers:
		if not bool(b.get("on", false)) or not (int(b["box"][2]) in PASSAGE_GIZMOS):
			continue
		var piece: Node3D = b["piece"]
		if (b["keys"] as Array).has(cell) or (is_instance_valid(piece) and absf(piece.position.z - at.z) < 10.0
				and Vector2(piece.position.x - at.x, piece.position.y - at.y).length() < PASSAGE_COVER):
			return true
	return false
var skill_texts := {}  # the game's power texts (Powers.stl) by label hash, in name_locale, read once


func _skill_texts(g: Object) -> Dictionary:
	if skill_texts.is_empty():
		var name := "StringList" + char(92) + "Powers.stl|" + name_locale
		if not g.call("has", name):
			name = "StringList" + char(92) + "Powers.stl|" + NAME_LOCALE
		skill_texts = g.call("string_list", name) if g.call("has", name) else {}
	return skill_texts


var rune_texts := {}  # the game's attribute texts (AttributeDescriptions.stl), where rune names are, read once


## The name of rune `r` (0 .. 4 for A .. E) of the skill `power`: AttributeDescriptions.stl at the hash33
## of "NameRune_<letter>#<power file name>" (d3sno stage 48); "" when the game has none.
func skill_rune_name(power: String, r: int) -> String:
	var g := _native_game()
	if g == null or r < 0 or r > 4:
		return ""
	if rune_texts.is_empty():
		for loc: String in [name_locale, NAME_LOCALE]:
			var name := "StringList" + char(92) + "AttributeDescriptions.stl|" + loc
			if g.call("has", name):
				rune_texts = g.call("string_list", name)
				break
	var label := "NameRune_%s#%s" % ["ABCDE"[r], power.get_file().get_basename()]
	return String(rune_texts.get(SkillsLib.label_hash(label), ""))


## The chosen hero's active skills (its class's skill kit, by unlock level) and the first one's
## description, its values worked out by the power's formulas (see skills.gd).
func _fill_skill_pick(g: Object, pick: OptionButton, text: RichTextLabel) -> void:
	SkillsLib.load_tag_names(game.d3sno_dir)
	pick.clear()
	text.text = ""
	var kit := SkillsLib.kit_for(g, player_choice)
	if kit.is_empty():
		pick.add_item("(no skill kit)")
		pick.disabled = true
		return
	pick.disabled = false
	hero_powers = SkillsLib.actives(g, kit, _skill_texts(g))
	for s: Dictionary in hero_powers:
		pick.add_item("%s (level %d)" % [s["name"], s["unlock_level"]])
		pick.set_item_metadata(pick.item_count - 1, s["power"])
	_reset_bar(g)
	if pick.item_count > 0:
		pick.select(0)
		text.text = SkillsLib.describe(g, pick.get_item_metadata(0), _skill_texts(g))


## The hero's weapons: [label, weapon class, item type]. The class is the index of the anim set's
## weapon map (they match the game's weapon class table, gWeaponClasses: map 1 holds the heroes' "1HS"
## animations, 3 "2HS", 5 "STF", 6 "Bow", 7 "XBow", 8 "Wand", 9 "DW", 17 "1HXBow"); the item tables
## have no weapon class, so which item type stands for a class is our own pick. The actor comes from
## the game's items (GameBalance\Items_Weapons.gam): the first item of that type with an actor; the
## hand from the type's first body slot (3 the right hand, 4 the left: a bow's is 4). Dual wield
## (class 9) holds the first two items of the type, one in each hand.
const HERO_WEAPONS := [
	["Bare hands", 0, ""],
	["Sword", 1, "Sword"],
	["Spear", 2, "Spear"],
	["Two-handed sword", 3, "Sword2H"],
	["Polearm", 4, "Polearm"],
	["Staff", 5, "Staff"],
	["Bow", 6, "Bow"],
	["Crossbow", 7, "Crossbow"],
	["Wand", 8, "Wand"],
	["Two swords", 9, "Sword"],
	["Hand crossbow", 17, "HandXbow"],
]
const SLOT_RIGHT_HAND := 3
const SLOT_LEFT_HAND := 4
var weapon_items := {}  # item type name -> {"slot": first body slot, "actors": [actor files]}, read once


## The weapon items of the game's balance tables, by type name (see HERO_WEAPONS).
func _weapon_items(g: Object) -> Dictionary:
	if not weapon_items.is_empty():
		return weapon_items
	var types: Dictionary = g.call("balance_info", "GameBalance" + char(92) + "ItemTypes.gam")
	var names := {}
	for t: Dictionary in types.get("item_types", []):
		var slots: Array = t.get("body_slots", [])
		names[t["gbid"]] = String(t["name"])
		weapon_items[String(t["name"])] = {"slot": int(slots[0]) if not slots.is_empty() else -1, "actors": []}
	var items: Dictionary = g.call("balance_info", "GameBalance" + char(92) + "Items_Weapons.gam")
	for it: Dictionary in items.get("items", []):
		var n: String = names.get(it["type"], "")
		if not n.is_empty() and not String(it["actor"]).is_empty():
			weapon_items[n]["actors"].append(String(it["actor"]))
	return weapon_items


## [right-hand actor, left-hand actor] for a HERO_WEAPONS row ("" for an empty hand).
func _weapon_actors(g: Object, weapon: Array) -> Array:
	var kind: Dictionary = _weapon_items(g).get(weapon[2], {})
	var actors: Array = kind.get("actors", [])
	if actors.is_empty():
		return ["", ""]
	if weapon[1] == 9:
		return [actors[0], actors[1] if actors.size() > 1 else actors[0]]
	return ["", actors[0]] if kind["slot"] == SLOT_LEFT_HAND else [actors[0], ""]


var weapon_choice := 0
var follow_button: CheckButton  # the location's "Camera follows the hero" switch  # a weapon class of HERO_WEAPONS


## The weapons the chosen hero has animations for (a Neutral or a Run in that weapon map).
func _fill_weapon_pick(g: Object, arms: OptionButton) -> void:
	var info: Dictionary = g.call("actor_info", player_choice)
	var maps := {}
	for a: Dictionary in info.get("animations", []):
		if int(a["tag"]) in [TAG_NEUTRAL, TAG_RUN] and not String(a["name"]).is_empty():
			maps[String(a["map"])] = true
	arms.clear()
	for w: Array in HERO_WEAPONS:
		if w[1] == 0 or maps.has("weapon%d" % w[1]):
			arms.add_item(w[0], w[1])
	var at := arms.get_item_index(weapon_choice)
	if at < 0:
		weapon_choice = 0
		at = 0
	arms.select(at)


## Puts the chosen weapon in the hero's hands: each weapon actor's mesh at the hand's hardpoint,
## following its bone. Returns how many were placed.
func _arm_hero(g: Object, piece: Node3D, app: String) -> int:
	var weapon: Array = []
	for w: Array in HERO_WEAPONS:
		if w[1] == weapon_choice:
			weapon = w
	if weapon.is_empty():
		return 0
	var skel := ModelLoader.find_all(piece, "Skeleton3D")
	if skel.is_empty():
		return 0
	var skeleton_node: Skeleton3D = skel[0]
	var points := Attachments.new()
	points.setup(Attachments.native_json(g.call("appearance_info", app)))
	var placed := 0
	var hands := _weapon_actors(g, weapon)
	if equipped.has(3) or equipped.has(4):  # the items the hero wears, not the class's first ones
		hands = _equipped_hands()
	var held: Array = [["hp_rightweapon", hands[0]], ["hp_leftweapon", hands[1]]]
	var weapon_trails: Array = []  # [[mesh, trail file, hardpoint hash, hardpoint hash, its hardpoints]]
	for gear: Array in _hero_gear():
		held.append([gear[0], "" if String(gear[1]).is_empty() else "Actor" + char(92) + String(gear[1]) + ".acr"])
	for hand: Array in held:
		var hp := points.find(hand[0])
		if String(hand[1]).is_empty() or hp.is_empty():
			continue
		var actor := String(hand[1])
		var actor_info: Dictionary = g.call("actor_info", actor)
		var mesh := _world_piece(g, String(actor_info.get("appearance", "")), actor_info.get("looks", []), actor)
		var b := Attachments.bone_of(skeleton_node, int(hp.get("bone", -1)))
		if mesh == null or b < 0:
			continue
		var follow := BoneAttachment3D.new()
		follow.bone_idx = b
		skeleton_node.add_child(follow)
		mesh.transform = Attachments.offset(skeleton_node, hp)
		follow.add_child(mesh)
		placed += 1
		if not hand[0].ends_with("weapon"):
			continue
		# the weapon's trail (ADD_TRAIL) in a swing: its own, else the physical one of the game's
		# weapon trail switcher (between HP_Trail1 and HP_Trail2, when the weapon has them)
		var trail: Dictionary = {}
		for e: Dictionary in actor_info.get("events", []):
			if String(e.get("file", "")).ends_with(".trl"):
				trail = e
				break
		if trail.is_empty():  # the game's switcher, by the weapon's damage (the item in that hand)
			var kind := "physical"
			for slot: int in [3, 4]:
				if equipped.has(slot) and String(look_of(equipped[slot]).get("actor", "")) == actor:
					kind = _weapon_element(equipped[slot])
			trail = _switcher_trail(g, kind)
		if not trail.is_empty():
			var points_of: Array = Attachments.native_json(
					g.call("appearance_info", String(actor_info.get("appearance", "")))).get("hardpoints", [])
			weapon_trails.append([mesh, String(trail["file"]), int(trail["hardpoint"]), int(trail["hardpoint2"]), points_of])
	piece.set_meta("weapon_trails", weapon_trails)
	return placed


const TRAIL_SWITCHER := "EffectGroup\\weapon_norm_trail_switcher.efg"
var switcher_trail: Variant = null  # its physical item, read once ({} none)


## The switcher's trail for a kind of damage (its items: Sword1h_norm_<kind>_trail.trl, physical,
## fire, cold, lightning, poison, arcane, holy and more); the physical one when it has none of `kind`.
func _switcher_trail(g: Object, kind := "physical") -> Dictionary:
	if switcher_trail == null:
		switcher_trail = {}
		var items: Array = (g.call("effect_group_info", TRAIL_SWITCHER) as Dictionary).get("items", []) \
				if bool(g.call("has", TRAIL_SWITCHER)) else []
		for it: Dictionary in items:
			var f := String(it.get("file", "")).to_lower()
			for k: String in ["physical", "fire", "cold", "lightning", "poison", "arcane", "holy"]:
				if f.ends_with("_%s_trail.trl" % k) and not (switcher_trail as Dictionary).has(k):
					switcher_trail[k] = it
	return (switcher_trail as Dictionary).get(kind, (switcher_trail as Dictionary).get("physical", {}))


## Which kind of damage a weapon item deals beyond the physical, by its affixes' names (the weapons'
## damage rows are named <Kind>D: FireD 1, HolyD 3; the resistances <Kind>Resist): its first such
## affix, else physical. Our reading of the names; the game picks the trail from the weapon's damage.
static var element_rx := RegEx.create_from_string("(Fire|Cold|Lightning|Poison|Arcane|Holy)D\\b")


## A blow of the hero's may make the foe bleed: the worn weapons' bleed chance (affix 1xx_Bleed), its
## damage from base to base + delta, spread over the globals' bleed duration (2 s) in ticks of
## BLEED_TICK. A new bleed replaces the one running.
const BLEED_TICK := 0.5  # seconds (ours)


func _maybe_bleed(piece: Node3D) -> void:
	var gear := gear_stats()
	var chance := float(gear.get("bleed_chance", 0.0))
	if chance <= 0.0 or randf() >= chance:
		return
	var total := float(gear.get("bleed_damage", 0)) + randf() * float(gear.get("bleed_delta", 0))
	var seconds := maxf(global_value("bleed_duration", 2.0), BLEED_TICK)
	if total <= 0.0:
		return
	var ticks := maxi(1, int(round(seconds / BLEED_TICK)))
	var id := int(piece.get_meta("bleed_id", 0)) + 1
	piece.set_meta("bleed_id", id)
	piece.set_meta("bleeding_until", _now() + seconds)
	for i in ticks:
		get_tree().create_timer(BLEED_TICK * (i + 1)).timeout.connect(func() -> void:
			if is_instance_valid(piece) and not piece.get_meta("dead", false) and int(piece.get_meta("bleed_id", 0)) == id:
				hurt_foe(piece, total / ticks, true, "bleed"))


## The kind of damage the hero's blow deals: its weapons' (the first of the hands' that is not physical).
func _blow_kind() -> String:
	for slot: int in [3, 4]:
		if equipped.has(slot):
			var k := _weapon_element(equipped[slot])
			if k != "physical":
				return k
	return "physical"


func _weapon_element(item: Dictionary) -> String:
	if loot == null:
		return "physical"
	var by: Dictionary = loot.get("affix_by_gbid")
	for gbid: Variant in item.get("affixes", []):
		var m := element_rx.search(String((by.get(int(gbid), {}) as Dictionary).get("name", "")))
		if m != null:
			return m.get_string(1).to_lower()
	return "physical"


## Lays a trail (trails.gd) between two hardpoints of `piece` (by their name hashes), the hardpoints
## following its bones (`points`: its appearance's hardpoints, Attachments.native_json).
func lay_trail(file: String, piece: Node3D, points: Array, h1: int, h2: int, lasts := -1.0) -> void:
	if trails == null or not is_instance_valid(piece) or not piece.is_inside_tree():
		return
	trails.set("g", _native_game())
	var skel := ModelLoader.find_all(piece, "Skeleton3D")
	var m: Array = TrailsLib.markers(skel[0] if not skel.is_empty() else null, piece, points, h1, h2)
	if not m.is_empty():
		trails.call("start", file, m[0], m[1], m[2], lasts)


## The hero's weapons leave their trails in a swing: over the stroke its attack animation marks (two
## TRIGGER_TRAIL events, _ani_looks), else from the swing's start for the trail's own duration.
## `fast`: the swing's speed (Frenzied).
func _swing_trails(fast := 1.0) -> void:
	if walker == null:
		return
	var stroke: Array = _ani_looks(String(walker.get_meta("attack_ani", "")))[4]
	for t: Array in walker.get_meta("weapon_trails", []):
		if not is_instance_valid(t[0]):
			continue
		if stroke.is_empty():
			lay_trail(t[1], t[0], t[4], t[2], t[3])
			continue
		var mesh: Node3D = t[0]
		get_tree().create_timer(float(stroke[0]) / fast).timeout.connect(func() -> void:
			if is_instance_valid(mesh) and String(walker_player.current_animation) == "hero/attack":
				lay_trail(t[1], mesh, t[4], t[2], t[3], (float(stroke[1]) - float(stroke[0])) / fast))


## The hero's armour: a component for every body slot (Outfit.COMPONENT_NAMES: 0 naked to 6 heavy B;
## each slot takes the highest it has up to this), and from light B up a helmet and shoulder pads of
## the class, `<Helm|shoulderPad>_<class><M|F>_norm_base_0<n>` (n = 2 to 6 by the component; the
## pairing of component and number is our own).
var armour_choice := 0
const HERO_GEAR_CODES := {"barbarian": "barb", "demonhunter": "DH", "witchdoctor": "WD", "wizard": "wiz", "monk": "monk"}


## [[hardpoint, actor name], ...] of the helmet and shoulder pads the hero wears, or []. A hero of a
## game (gear_from_items): the ones of the items in its Head (1) and Shoulders (8) slots, each item's
## worn model by its name (the item's actor Helm_norm_base_02 is worn as Helm_<class>_norm_base_02,
## shoulderPads_norm_base_03 as shoulderPad_<class>_norm_base_03_L and _R, a wizard's hat
## wizardHat_norm_base_01 as wizardHat_<class>_norm_base_01; our reading of the names), nothing in a
## slot left empty. Otherwise (the viewer's armour pick) the ones that go with the armour.
var gear_from_items := false


func _hero_gear() -> Array:
	var base := player_choice.get_file().get_basename()
	var parts := base.split("_")
	if parts.size() < 2:
		return []
	var code := String(HERO_GEAR_CODES.get(parts[0].to_lower(), ""))
	if code.is_empty():
		return []
	code += "M" if parts[1].to_lower() == "male" else "F"
	if gear_from_items:
		return _worn_gear(code)
	if armour_choice < 2:
		return []
	var n := "norm_base_%02d" % clampi(armour_choice, 2, 6)
	var gear: Array = [["hp_helm", "Helm_%s_%s" % [code, n]],
			["hp_left_shoulderpad", "shoulderPad_%s_%s_L" % [code, n]],
			["hp_right_shoulderpad", "shoulderPad_%s_%s_R" % [code, n]]]
	var g := _native_game()
	var known: Array = []
	for item: Array in gear:
		if g != null and not (g.call("actor_info", "Actor" + char(92) + item[1] + ".acr") as Dictionary).is_empty():
			known.append(item)
	return known


func _worn_gear(code: String) -> Array:
	var g := _native_game()
	var out: Array = []
	for slot: int in [1, 8]:
		if not equipped.has(slot) or g == null:
			continue
		var stem := String(look_of(equipped[slot]).get("actor", "")).get_file().get_basename()
		var cut := stem.split("_", true, 1)
		if cut.size() < 2:
			continue
		var kind := String(cut[0])
		var names: Array = []
		if kind.to_lower() == "shoulderpads":
			names = [["hp_left_shoulderpad", "shoulderPad_%s_%s_L" % [code, cut[1]]],
					["hp_right_shoulderpad", "shoulderPad_%s_%s_R" % [code, cut[1]]]]
		else:
			names = [["hp_helm", "%s_%s_%s" % [kind, code, cut[1]]]]
		for n: Array in names:
			if not (g.call("actor_info", "Actor" + char(92) + String(n[1]) + ".acr") as Dictionary).is_empty():
				out.append(n)
	return out


## Whether the gear puts a helmet on (the hair is then the style cut under one).
static func _has_helm(gear: Array) -> bool:
	return gear.any(func(e: Array) -> bool: return String(e[0]) == "hp_helm")


## The anim set's animation for `tag`: from the default map, else from the first weapon map that has
## one (some classes stand only with a weapon: their default map has no Neutral), or "".
static func _hero_animation(info: Dictionary, tag: int, weapon := 0) -> String:
	if weapon > 0:
		for a: Dictionary in info.get("animations", []):
			if int(a["tag"]) == tag and String(a["map"]) == "weapon%d" % weapon and not String(a["name"]).is_empty():
				return a["name"]
	var found := _tagged_animation(info, [tag], true)
	if not found.is_empty():
		return found
	if tag == TAG_NEUTRAL:  # the male Crusader's set files its idles under another tag: by name
		var want := "weapon%d" % weapon if weapon > 0 else "default"
		for map: String in [want, "default"]:
			for a: Dictionary in info.get("animations", []):
				var n := String(a["name"]).to_lower()
				if String(a["map"]) == map and n.ends_with("_idle_01.ani") and not "town" in n:
					return a["name"]
	var best := 1 << 30
	for a: Dictionary in info.get("animations", []):
		var map := String(a["map"])
		if int(a["tag"]) == tag and map.begins_with("weapon") and not String(a["name"]).is_empty() \
				and map.trim_prefix("weapon").to_int() < best:
			best = map.trim_prefix("weapon").to_int()
			found = a["name"]
	return found


## The chosen hero class standing at `at` (turned `turn` about the up axis), playing its Neutral and,
## on the way, its Run. False when the model or its animations cannot be read.
func _place_hero(g: Object, root: Node3D, at: Vector3, turn: float) -> bool:
	if player_choice.is_empty():
		return false
	var info: Dictionary = g.call("actor_info", player_choice)
	var app := String(info.get("appearance", ""))
	var idle := _hero_animation(info, TAG_NEUTRAL, weapon_choice)
	var run := _hero_animation(info, TAG_RUN, weapon_choice)
	var gear := _hero_gear()
	var hair := 1 if _has_helm(gear) else -1  # the hair as cut under a helmet
	var piece := _world_piece(g, app, info.get("looks", []), "%s|%d|%d" % [player_choice, armour_choice, hair],
			armour_choice, hair)
	if piece == null or idle.is_empty():
		return false
	piece.name = "Walker"
	piece.position = at
	piece.rotation = Vector3(0, 0, turn)
	piece.scale = Vector3.ONE * actor_scale(info)  # the class's own size (Barbarian 1.2, Monk 1.43)
	root.add_child(piece)
	var playing := _play_world_animation(g, piece, app, idle, run)
	if not playing or not world_players.back().has_animation(&"walk"):
		if playing:
			world_players.pop_back()
		piece.queue_free()
		return false
	_arm_hero(g, piece, app)
	_show_through(piece)
	for e: Array in _standing_particles(info):  # its aura, as its actor puts it on from the start
		_attach_stand_in(g, piece, app, e)
	walker = piece
	walker.set_meta("actor", player_choice)  # its footsteps (sfx.gd)
	walker_player = world_players.back()
	hero_info = info
	hero_spawn = at
	hero_dead = false
	_hero_progress(g, false)
	life = life_max
	var attack := _hero_animation(info, TAG_ATTACK, weapon_choice)
	piece.set_meta("attack_ani", attack)
	var swing := _bound_animation(g, piece, app, attack) if not attack.is_empty() else null
	if swing != null:
		var hero_lib := AnimationLibrary.new()
		var once := swing.duplicate() as Animation
		once.loop_mode = Animation.LOOP_NONE
		hero_lib.add_animation(&"attack", once)
		walker_player.add_animation_library(&"hero", hero_lib)
		walker_player.animation_finished.connect(func(n: StringName) -> void:
			if String(n).begins_with("hero/") and walk_path.is_empty() and not hero_dead:
				walker_player.play(&"idle", BLEND_TIME))
	_move_body(walker)
	return true


## Removes the walker (to place another hero class there).
func _remove_walker() -> void:
	var old: Variant = body_square.get(walker)
	if old != null:
		bodies[old].erase(walker)
		body_square.erase(walker)
	world_players.erase(walker_player)
	walker.get_parent().remove_child(walker)  # its name is free for the next one at once
	walker.queue_free()
	walker = null
	walker_player = null
	walk_path = PackedVector3Array()


## A capsule standing in for the walker.
func _place_capsule(root: Node3D, start: Vector3) -> void:
	var body := MeshInstance3D.new()
	var capsule := CapsuleMesh.new()
	capsule.radius = 1.2
	capsule.height = 5.0
	body.mesh = capsule
	body.rotation = Vector3(PI / 2, 0, 0)  # the capsule's axis (y) along the game's up (z)
	body.position = Vector3(0, 0, 2.5)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.95, 0.8, 0.2)
	m.emission_enabled = true
	m.emission = Color(0.5, 0.35, 0.0)
	body.material_override = m
	walker = Node3D.new()
	walker.name = "Walker"
	walker.position = start
	walker.add_child(body)
	root.add_child(walker)
	_move_body(walker)


## A click on the ground: the point under the mouse (the ray met with the walkable ground's height,
## refined a few times), and a path there.
func _on_world_click(at: Vector2) -> void:
	if hero_dead or (script_view != null and script_view.call("scripted")):  # a scripted scene: no orders
		return
	if model == null:
		return
	pad_used = false
	_order(_pick_actor(at), at)


## An order on `hit` (an actor) or, with none, on the ground: under the screen point `at` (a click), or
## at `ground` (a game-space point: the gamepad's, braki 51).
func _order(hit: Node3D, at: Vector2, ground: Variant = null) -> void:
	if hit != null and hit.get_meta("looted", false) and _is_corpse(hit):
		hit = null  # a searched body: the click walks over it, as on the ground
	if hit != null and hit.has_meta("loot") and walker != null and walk_map != null:
		use_target = hit  # an item on the ground: the hero walks to it and takes it
		walk_path = walk_map.find_path(walker.position, hit.position)
		if walk_path.size() > 0:
			walk_path.remove_at(0)
		_viewer_status("walking to %s" % String(hit.get_meta("loot_name", hit.name)))
		if _in_act_reach(hit):
			walk_path = PackedVector3Array()
		if walk_path.is_empty():
			_arrive_to_use()
		return
	if hit != null and _foe(hit) and walker != null and walk_map != null and walker_player != null:
		way_target = {}
		_go_attack(hit, _generator_slot())  # a monster: the hero walks up to it and strikes
		return
	if hit != null and walker != null and walk_map != null and not _talker(hit) and _use_item(hit).is_empty() \
			and not _is_waypoint(hit) and not _is_shrine(hit) and not _breakable(hit) and not hit.has_meta("hero_portal") \
			and _gizmo_of(hit) != GIZMO_STASH and _go_to_way(hit.position, true):
		return  # a portal (or what else stands at a way, nothing to use) clicked: the hero goes through it
	way_target = {}
	if hit != null:
		var was_acting: bool = hit.get_meta("acting", false)
		if hit.get_meta("broken", false):
			return  # broken for good
		if not _breakable(hit):
			_select_actor(hit)
		if hit.get_meta("looted", false) and not _is_door(hit):
			_viewer_status("%s: already opened" % _creature_name(hit))
			return  # opened or broken for good (a rack, a chest, a book, a corpse): once only
		if was_acting:  # a click on an actor playing or holding a picked animation: back to standing
			for twin in _twins(hit) + [hit]:
				_rest(twin)
				_set_passage(twin, false)  # a gate shut again blocks the way
			_viewer_status("%s: back to its standing animation" % hit.name)
			return
		if walker != null and walk_map != null and (_talker(hit) or not _use_item(hit).is_empty() or _is_waypoint(hit)
				or _is_shrine(hit) or _breakable(hit) or hit.has_meta("hero_portal") or _gizmo_of(hit) == GIZMO_STASH
				or _is_rift_obelisk(hit)):
			# an object the hero can use (a chest, a door, a log): the hero walks to it, then uses it
			use_target = hit
			walk_path = walk_map.find_path(walker.position, hit.position)
			if walk_path.size() > 0:
				walk_path.remove_at(0)
			while walk_path.size() > 0 and _flat_distance(walk_path[walk_path.size() - 1], hit.position) < USE_STOP:
				walk_path.remove_at(walk_path.size() - 1)  # stand beside it, not inside it
			_viewer_status("walking to %s" % hit.name)
			if _in_act_reach(hit):
				walk_path = PackedVector3Array()  # already near enough: at once
			if walk_path.is_empty():
				_arrive_to_use()
		return
	use_target = null
	attack_target = null
	_clear_pick()
	if walker == null or walk_map == null:
		return
	var p: Vector3 = _ground_under(at) if ground == null else ground
	if is_nan(p.x):
		return
	if _go_to_way(p):
		return  # a click close to a way: the hero walks there and goes through
	var shown: Dictionary = _way_on_screen(at) if ground == null else {}
	if not shown.is_empty() and _go_to_way(shown["position"], true):
		return  # a click on a gate's arch or a portal's face, above the ground it stands on
	walk_path = walk_map.find_path(walker.position, p)
	if walk_path.size() > 0:
		walk_path.remove_at(0)
	_viewer_status("walking: %d squares" % walk_path.size() if walk_path.size() > 0 else "no way there")


## The ground an object stands on, from its actor's bounding box: [centre, half size, gizmo type]
## (centre and half size in its own space, x and y), or [] when it does not block. Gizmos (actor type
## 2) of the kinds in BLOCKING_GIZMOS block (the actor tag Gizmo Type, 0x10301, named by the game's
## gActorGizmoNames table): a chest, a log stack, a gate, a door; triggers, spawners, portals,
## waypoints and the like do not. The box is stored as a centre and half extents (d3sno names the
## fields min and extent, but the values are centred: a guard's is (0, 0, 3.5) + (2.2, 3.4, 3.5), from
## the ground to 7 units up). Which kinds block is our own choice: d3sno does not describe the game's
## movement code.
const ACTOR_GIZMO := 2
const BLOCKING_GIZMOS := {0: "Door", 1: "Chest", 18: "Headstone", 23: "Breakable Chest", 25: "Shared Stash",
		48: "Destroyable Object", 56: "Breakable Door", 57: "Switch", 59: "Gate",
		63: "Reforming Destroyable Object", 65: "Lore Chest"}
## Kinds that let walkers through once used: a door or a gate open, a log stack or a cart broken (a
## chest stays in the way when open). Our own reading of the names.
const PASSAGE_GIZMOS := [0, 23, 48, 56, 59, 63]
static func _blocking_box(info: Dictionary) -> Array:
	var gizmo := int(info.get("gizmo_type", -1))
	# a server prop with its own collision mesh (trOut_NewTristram_Blocking_Cart) stands in the way
	# too, while it is shown: the story hides it when the way opens (ours)
	var solid_prop := int(info.get("type", 0)) == ACTOR_SERVER_PROP and not String(info.get("collision", "")).is_empty()
	if not solid_prop and (int(info.get("type", 0)) != ACTOR_GIZMO or not BLOCKING_GIZMOS.has(gizmo)):
		return []
	if String(info.get("anim_set", "")).get_file().to_lower().contains("corpse"):
		return []  # a lootable body (a chest kind with a corpse's animation set) is walked over (ours)
	var c: Vector3 = info.get("box_min", Vector3.ZERO)
	var e: Vector3 = info.get("box_extent", Vector3.ZERO)
	if e.x <= 0.0 or e.y <= 0.0:
		return []
	return [Vector2(c.x, c.y), Vector2(e.x, e.y), gizmo]


## Every blocking object's squares taken off the walk map.
## A passage's rays lean toward the side of it the hero walks on: into the room from a dungeon's way
## out, out over the open ground from a cave's or a house's mouth (the user's rule; the game rolls its
## cards toward the camera). That side: of the passage's two axes, the one with the most open ground
## on one side and the least on the other, near the passage's height.
const RAYS_LOOK := [4.0, 7.0, 10.0, 13.0, 16.0, 19.0]


func _aim_passage_rays() -> void:
	if walk_map == null or walk_map.is_empty():
		return
	for node: Node3D in event_stand_ins:
		if not is_instance_valid(node) or node.get_script() != ParticleSystem or (node.long_rays as Array).is_empty():
			continue
		var piece := node.get_parent() as Node3D
		var best := Vector2.ZERO
		var gap := 1
		for axis: Vector3 in [piece.basis.x, piece.basis.y]:
			var flat := Vector2(axis.x, axis.y).normalized()
			var ahead := 0
			var behind := 0
			for d: float in RAYS_LOOK:
				ahead += int(_open_near(piece.position + Vector3(flat.x, flat.y, 0.0) * d, piece.position.z))
				behind += int(_open_near(piece.position - Vector3(flat.x, flat.y, 0.0) * d, piece.position.z))
			if absi(ahead - behind) > gap:
				gap = absi(ahead - behind)
				best = flat if ahead > behind else -flat
		if best == Vector2.ZERO:
			continue
		node.call("lean_toward", Vector3(best.x, best.y, 0.0))  # in world space once it stands there


func _open_near(at: Vector3, z: float) -> bool:
	var k: Vector2i = walk_map.cell_of(at)
	return walk_map.is_open(k) and absf(float(walk_map.heights.get(k, z)) - z) < 6.0


func _block_objects() -> void:
	if walk_map == null or walk_map.is_empty():
		return
	for b: Dictionary in blockers:
		var piece: Node3D = b["piece"]
		b["keys"] = walk_map.footprint(piece.transform, b["box"][0], b["box"][1])
		b["on"] = false
		var top := _top_of(piece, b["keys"])
		var span := _z_range(piece)
		if span.x - top <= ROCK_HIGH:  # it stands on the ground (not a rock hanging over it)
			physics.add_surface(piece, b["keys"], top)
		if span.y <= top + FLOOR_RISE:  # nothing of it stands above the floor: it is the floor (the
			(b["keys"] as Array).clear()  # bridge to Cain, a breakable one): walked on, not round (ours)
	_sync_blockers()


## An object blocks its squares only while it is there: shown (its quest range holds, no script hid
## it), not opened (a passage) and not broken. Checked every BLOCK_EVERY seconds and on each change,
## so a cart or a person absent at this point of the story does not stop the hero.
const BLOCK_EVERY := 0.25
var block_wait := 0.0


func _sync_blockers() -> void:
	if walk_map == null or walk_map.is_empty():
		return
	for b: Dictionary in blockers:
		_sync_blocker(b)


func _sync_blocker(b: Dictionary) -> void:
	if not b.has("keys") or walk_map == null:
		return
	var piece: Node3D = b["piece"]
	var want := is_instance_valid(piece) and piece.is_visible_in_tree() and not bool(b.get("open", false)) \
			and not bool(b.get("gone", false))
	if want != bool(b.get("on", false)):
		b["on"] = want
		walk_map.set_blocked(b["keys"], want)


## Used (open, broken), a passage frees its squares; set back to standing, it blocks them again.
func _set_passage(piece: Node3D, open: bool) -> void:
	if walk_map == null:
		return
	for b: Dictionary in blockers:
		if b["piece"] == piece and b["box"][2] in PASSAGE_GIZMOS and bool(b.get("open", false)) != open:
			b["open"] = open
			_sync_blocker(b)


## A right click: the hero stops, turns to the ground under the pointer and swings its weapon (the
## anim set's Normal Attack 1 of the weapon's map, else of the default map), then stands again. A right
## click during a swing is ignored, so a swing always plays to its end. Only
## the animation: nothing is hit yet (combat comes with milestone 6).
func _on_world_right_click(at: Vector2) -> void:
	if hero_dead or (script_view != null and script_view.call("scripted")):
		return
	var slot := 0 if not skill_slots[0].is_empty() else -1
	var hit := _pick_actor(at) if model != null else null
	if hit != null and _foe(hit) and walker != null and walk_map != null and walker_player != null:
		_go_attack(hit, slot)  # the hero walks up to it and uses the right button's skill
		return
	if slot == 0:
		_cast(0, at)
		return
	var p := _ground_under(at)
	if not is_nan(p.x):
		_swing(p)


## The plain weapon swing (Normal Attack 1), turned toward `toward`.
func _swing(toward: Vector3) -> void:
	if walker == null or walk_map == null or walker_player == null or not walker_player.has_animation(&"hero/attack"):
		return
	if String(walker_player.current_animation).begins_with("hero/"):
		return  # a swing is not cut short: a press counts only once the last swing has ended
	_face_toward(_aim(toward))
	walk_path = PackedVector3Array()
	use_target = null
	attack_target = null
	_play_blended(walker_player, &"hero/attack", ACT_BLEND)
	_gem("attacked", [], null)
	# the basic attack plays at the hero's attacks a second (the weapon's, Frenzied, the gems' Swiftness
	# and Blood Frenzy, paragon, sets), its blow at the animation's contact moment
	var fast := attacks_per_second()
	_swing_trails(fast)
	var contact := _first_contact(walker_player) / fast
	_pace_player(walker_player, fast)
	get_tree().create_timer(contact).timeout.connect(_swing_lands)


## Where a swing lands: the monsters and critters in front of the hero, within HIT_REACH game units
## (times the creature's scale, as a big one is reached sooner) and HIT_ARC degrees either side of its
## facing, flinch: each turns to the hero and plays its anim set's Get Hit (tag 0x11020) once, then
## stands again. The reach, the arc and the moment (HIT_AT of the swing) are our own choices; no
## damage is dealt yet (combat comes with milestone 6).
const HIT_REACH := 9.0
const HIT_ARC := 60.0
const HIT_AT := 0.45
func _swing_lands() -> void:
	_new_blow("")
	blow_skill = ""
	blow_spends = false
	blow_primary = true
	var hit := _strike(_weapon_hit())
	if hit > 0 and current_hero.is_empty():  # the viewer's count; a game says nothing
		_status("the swing reaches %d %s" % [hit, "creature" if hit == 1 else "creatures"])


## The foes in reach in front of the hero lose `damage` life: they flinch, or die at 0; how many.
## A skill's blow: its kind of damage (`kind`; else the weapon's), its reach and arc, its power's
## contact effects on each foe struck (`power`), the foes struck added to `struck`.
func _strike(damage: float, kind := "", reach_of := HIT_REACH, arc := HIT_ARC, power := "", struck: Array = []) -> int:
	if walker == null or not is_instance_valid(walker):
		return 0
	damage *= _damage_scale()
	var g := _native_game()
	var facing := walker.rotation.z
	var hit := 0
	for piece: Node3D in world_actors.duplicate():  # a foe dying leaves the list
		if not _foe(piece) or not piece.visible:
			continue
		var d := piece.position - walker.position
		var reach := reach_of * maxf(1.0, piece.basis.x.length())
		if Vector2(d.x, d.y).length() > reach or absf(rad_to_deg(angle_difference(facing, atan2(d.y, d.x)))) > arc:
			continue
		if sfx != null:
			sfx.call("play_hit", SfxLib.hero_blow(player_choice), piece.global_position)
		if not power.is_empty() and effect_groups != null:
			effect_groups.call("hero_contact", power, piece)
		hurt_foe(piece, damage, true, kind if not kind.is_empty() else _blow_kind())
		struck.append(piece)
		hit += 1
	for piece: Node3D in world_actors.duplicate():  # and the things that break (tables, barrels, pews)
		if not piece.visible or not _breakable(piece):
			continue
		var d := _thing_nearest(piece, walker.position) - walker.position  # its nearest part
		var far := Vector2(d.x, d.y).length()
		if far > reach_of or (far > 2.0 and absf(rad_to_deg(angle_difference(facing, atan2(d.y, d.x)))) > arc):
			continue
		_break_thing(g, piece)
		hit += 1
	return hit


## A foe takes `damage` (a blow of the hero's when `by_hero`, else a trap's): its life, its bar, its
## death and reward, else its flinch and its pack woken.
## `from_gem`: a legendary gem's own damage (no crit, no gems' on-hit effects again).
func hurt_foe(piece: Node3D, damage: float, by_hero := false, kind := "", from_gem := false) -> void:
	var g := _native_game()
	var top: float = _life_top(piece)
	if piece.get_meta("invulnerable", false):  # a script's ActorSetInvulnerable (a boss between phases)
		if by_hero:
			float_number(piece, FLOAT_IMMUNE)
			_hit_shown(g, piece, kind, false, true, true)  # the immune woosh
		return
	var blow := by_hero and kind != "bleed" and not from_gem  # the hero's own blow
	if by_hero:  # the monster's resistance to the kind, then its armour, against the hero's level
		var k := kind if kind in RESIST_KINDS else "physical"
		damage *= (1.0 - resist_share(monster_resistance(piece, k), hero_level)) \
				* (1.0 - armour_share(monster_armour(piece), hero_level))
	var crit := false
	var gear := gear_stats() if blow else {}
	var powers := power_totals() if blow else {}
	# the critical chance: the hero's own (the class's base, paragon, sets) capped at the class's
	# Crit_Percent_Cap (HeroData 0xB0), then the target's chance to be crit (a gem's against chilled
	# ones; ours: counted as the target's, outside the cap); none for a power with Doesn't Crit
	var crit_chance := 0.0
	if blow:
		crit_chance = minf(float(hero_stats.get("crit_chance", 0.0)) + float(gear.get("crit_chance", 0.0)),
				float(hero_stats.get("crit_cap", 1.0))) + float(_gem("crit_bonus", [piece], 0.0))
	if blow and life < life_max * float(powers.get("low_life_crit", 0.0)):
		crit_chance = 1.0  # a power: every blow critical below a share of life
	if blow and not blow_skill.is_empty() and _power_flag(blow_skill, TAG_DOESNT_CRIT):
		crit_chance = 0.0
	if blow and randf() < crit_chance:  # a critical hit (the class's chance; not a bleed's tick)
		damage *= _crit_multiplier(gear)
		piece.set_meta("crit_at", _now())
		crit = true
	if blow:
		damage *= float(_gem("damage_factor", [piece], 1.0))
		damage *= glory_factor()  # Nephalem Glory: x its damage bonus on the skill damage
		if not _rank(piece).is_empty():  # Damage Versus Elites (sets)
			damage *= 1.0 + float(gear.get("elite_damage", 0.0))
		# the skills group, one sum: Damage_Percent_All_From_Skills (sets) and the skill's own bonus (a
		# power's "+x% damage of <skill>"), added together, not multiplied
		var skills := float(gear.get("skills_damage", 0.0))
		if not blow_skill.is_empty():
			skills += LegendaryPowersLib.for_skill(powers, "skill_damage", _skill_en(blow_skill))
		damage *= 1.0 + skills
		# the elemental group: Damage_Dealt_Percent_Bonus for the blow's damage type (sets)
		damage *= 1.0 + float(gear.get("damage_dealt_" + (kind if not kind.is_empty() else "physical"), 0.0))
		if power_scripts != null:  # the script buffs' OnDoDamageEffect (a passive's bonus) may change it
			damage = float(power_scripts.call("dealing", piece, damage, kind, crit, blow_skill))
		_area_damage(piece, damage, kind)
		_power_procs(piece, powers)
	if kind == "cold":  # a cold blow chills: slower by the globals' magnitude, for their duration
		piece.set_meta("chill", clampf(global_value("chill_magnitude", 0.0)
				+ (float(_gem("chill_bonus", [], 0.0)) if by_hero else 0.0), 0.0, 0.95))
		piece.set_meta("chill_until", _now() + global_value("chill_duration", 0.0))
	var dealt: float = affix_powers.call("hurt", piece, damage, by_hero) if affix_powers != null else damage
	if by_hero:  # its floating number (a trap's blow shows none): a bleed's ticks summed, a critical's own
		float_number(piece, FLOAT_DOT_DONE if kind == "bleed" else (FLOAT_CRIT_DONE if crit else FLOAT_DONE), dealt)
	var before := float(piece.get_meta("life", top))
	var life := before - dealt
	piece.set_meta("life", life)
	piece.set_meta("hit_at", _now())  # (its brain's condition 9)
	if blow and dealt > 0.0:
		_on_hit_gains(dealt, gear)
		if power_scripts != null:  # the script buffs' OnHitEffect (the hero's) and OnGetHitEffect (the foe's)
			power_scripts.call("dealt", piece, dealt, kind, crit, blow_skill)
	if blow and life <= 0.0 and before > 0.0 and float(gear.get("life_per_kill", 0)) > 0.0:
		heal_hero(float(gear["life_per_kill"]))  # Hitpoints_On_Kill_Total (no reduction kept: 0)
	if life <= 0.0 and by_hero and -life >= top:  # overkill: beyond its life by its whole life (ours)
		piece.set_meta("overkill", true)
	if blow and life > 0.0:
		_maybe_bleed(piece)
		_gem("hit", [piece, crit], null)
	if scripting.get("g") != null and top > 0.0:  # the scripts' Actor Health Entered Range (bosses' phases)
		scripting.call("health_changed", piece, before / top, maxf(life, 0.0) / top)
	_show_target(piece, life, top)
	if dealt > 0.0 and kind != "bleed":  # a blow landing (not a damage-over-time tick): its look and sound
		_hit_shown(g, piece, kind, crit, by_hero and not from_gem, false)
	if life <= 0.0:
		piece.set_meta("death_blow", {"kind": kind, "crit": crit, "dot": kind == "bleed"})  # _death_pair
		_die(g, piece)
		_reward(g, piece)
		if by_hero and power_scripts != null:  # the script buffs' OnDeathEffect and OnKillEffect
			power_scripts.call("killed", piece)
	else:
		if _gets_hit(piece, dealt):
			_flinch(g, piece)
		_spill_gold(g, piece)
		for w: Dictionary in wanderers:
			if w["piece"] == piece:
				w["forced"] = true  # hit: the hero stays on its list (_hunts)
			if w["piece"] == piece and not w.get("hunting", false):
				w["hunting"] = true
				w["hunt_since"] = _now()
		_warn_others(piece)


## Whether a foe's hit of `dealt` life makes it flinch: its Get_Hit_Current decays by its
## Get_Hit_Recovery a second since the last hit, grows by the hit times the attacker's
## Get_Hit_Damage_Scalar plus its Get_Hit_Damage, and when above its Get_Hit_Max it flinches and starts
## again from 0. The foe's max and recovery: MonsterLevels GetHit Max / Recovery at its level times its
## modifiers (slots 38, 39; 1 when unset, ours). The attacker's damage and scalar: the same table's
## GetHit Damage / Scalar at the monster level (ours: the hero's own are not in its data). Without the
## table every hit flinches.
const ML_GET_HIT_DAMAGE := 0x84 / 4
const ML_GET_HIT_SCALAR := 0x88 / 4
const ML_GET_HIT_MAX := 0x8C / 4
const ML_GET_HIT_RECOVERY := 0x90 / 4
const MOD_GET_HIT_MAX := 38
const MOD_GET_HIT_RECOVERY := 39


func _gets_hit(piece: Node3D, dealt: float) -> bool:
	if dealt <= 0.0:
		return false
	var mods := _monster_mods(piece)
	var most := _level_column(ML_GET_HIT_MAX) * _mod_or_one(mods, MOD_GET_HIT_MAX)
	if most <= 0.0:
		return true
	var now := _now()
	var recovery := _level_column(ML_GET_HIT_RECOVERY) * _mod_or_one(mods, MOD_GET_HIT_RECOVERY)
	var since := now - float(piece.get_meta("get_hit_at", now))
	var current := maxf(0.0, float(piece.get_meta("get_hit", 0.0)) - recovery * since)
	current += dealt * _level_column(ML_GET_HIT_SCALAR) + _level_column(ML_GET_HIT_DAMAGE)
	piece.set_meta("get_hit_at", now)
	if current > most:
		piece.set_meta("get_hit", 0.0)
		return true
	piece.set_meta("get_hit", current)
	return false


static func _mod_or_one(mods: PackedFloat32Array, slot: int) -> float:
	return mods[slot] if slot < mods.size() and mods[slot] > 0.0 else 1.0


## What a hero's blow that dealt `dealt` life gives back, after the damage: its life steal
## (Steal_Health_Percent of the damage), its resource on hit (Resource_On_Hit times the power's On Hit
## Proc Coefficient, each foe struck) and its life on hit (Hitpoints_On_Hit as it is, not scaled):
## once a cast (the first foe it damages), only from a power with a proc coefficient that is the
## class's primary skill or has a cooldown longer than the minimum (_pays_life_on_hit), once an attack
## for a channelled one (each tick a cast). None from a damage over time. Ours: the free-cast
## exception is not kept.
var cast_count := 0             # casts and swings so far (each blow's own number)
var blow_cast := 0              # the cast the blows being dealt belong to
var blow_life_ok := true        # whether that cast may give life on hit
var life_hit_cast := -1         # the last cast that gave its life on hit
var blow_over_time := false     # a damage over time's tick is being dealt
var life_hit_powers := {}       # power -> may give life on hit


func _new_blow(power: String) -> void:
	cast_count += 1
	blow_cast = cast_count
	blow_life_ok = _pays_life_on_hit(power)


func _pays_life_on_hit(power: String) -> bool:
	if power.is_empty():
		return true  # the plain swing: the weapon's attack
	if not life_hit_powers.has(power):
		var g := _native_game()
		var ok := g != null and _proc_coefficient(power) > 0.0
		if ok and not _is_primary(power):
			ok = SkillsLib.value(g, power, SkillsLib.TAG_COOLDOWN, 1, []) > global_value("cooldown_minimum", 0.0)
		life_hit_powers[power] = ok
	return bool(life_hit_powers[power])


## A power's On Hit Proc Coefficient (1 when it has none; 1 for the plain swing), kept per power.
var proc_coefficients := {}


func _proc_coefficient(power: String) -> float:
	if power.is_empty():
		return 1.0
	if not proc_coefficients.has(power):
		var g := _native_game()
		proc_coefficients[power] = SkillsLib.value_or(g, power, SkillsLib.TAG_PROC_COEFFICIENT, 1.0) if g != null else 1.0
	return float(proc_coefficients[power])


func _on_hit_gains(dealt: float, gear: Dictionary) -> void:
	if blow_over_time:
		return
	if float(gear.get("life_steal", 0.0)) > 0.0:
		heal_hero(float(gear["life_steal"]) * dealt)
	var proc := _proc_coefficient(blow_skill)
	if float(gear.get("resource_on_hit", 0)) > 0.0 and proc > 0.0:
		resource = minf(_resource_top(), resource + float(gear["resource_on_hit"]) * proc)
	if float(gear.get("life_on_hit", 0)) > 0.0 and blow_life_ok and life_hit_cast != blow_cast:
		life_hit_cast = blow_cast
		heal_hero(float(gear["life_on_hit"]))


## A critical hit's damage multiplier: the globals' player crit damage scalar plus Crit_Damage_Percent
## (paragon, sets), at most the class's Crit_Damage_Cap (HeroData 0xA8) when that is set. Ours: a cap
## below the globals' scalar is taken for another unit and not applied.
func _crit_multiplier(gear: Dictionary) -> float:
	var base := global_value("player_crit_damage", 1.0)  # the globals' 1.5
	var times := base + float(gear.get("crit_damage", 0.0))
	var cap := float(hero_stats.get("crit_damage_cap", 0.0))
	if cap >= base:
		times = minf(times, cap)
	return times


## A power's flag tag (a bool: Doesn't Crit, ...) set, kept per power and tag.
const TAG_DOESNT_CRIT := 0x9C200  # Doesn't Crit (d3sno cov_tags power_tuning)
var power_flags := {}


func _power_flag(power: String, tag: int) -> bool:
	var key := "%s|%x" % [power, tag]
	if not power_flags.has(key):
		var g := _native_game()
		power_flags[key] = g != null and SkillsLib.value(g, power, tag, 1, []) > 0.0
	return bool(power_flags[key])


## A thing the hero can break with a blow: gizmo Breakable Chest (23), Destroyable Object (48),
## Breakable Door (56: trDun_Cath_Barricade_A, ...) or Reforming Destroyable Object (63) with a death
## animation, not broken yet. What it gives comes from its treasure class (_open_treasure). Chests and
## doors are operable (clicked, highlighted); the other two never are (_never_operable): only a
## skill's blow that reaches them breaks them.
const GIZMO_BREAKABLE_CHEST := 23
const GIZMO_DESTROYABLE := 48
const GIZMO_BREAKABLE_DOOR := 56
const GIZMO_REFORMING := 63
const BREAKABLE_GIZMOS := [GIZMO_BREAKABLE_CHEST, GIZMO_DESTROYABLE, GIZMO_BREAKABLE_DOOR, GIZMO_REFORMING]
const TAG_DAMAGE_STATES := 0x10374         # Gizmo Num Damage States (default 0)
const TAG_CONVERTS_TO_STATES := 0x40504    # Converts Damage To Damage States (default 0)
const TAG_CHANCE_TO_SPAWN := 0x10375       # Gizmo Chance To Spawn Monster (default 0)
const TAG_SPAWNED_ENCOUNTER := 0x10318     # Encounter To Spawn (Spawned Encounter)
const DAMAGE_STATES_MOST := 15


func _breakable(piece: Node3D) -> bool:
	if piece.get_meta("looted", false) or piece.get_meta("broken", false) or not piece.has_meta("actor"):
		return false
	var g := _native_game()
	if g == null:
		return false
	var actor := String(piece.get_meta("actor"))
	if not breakable_cache.has(actor):
		var info: Dictionary = g.call("actor_info", actor)
		var ok := int(info.get("gizmo_type", -1)) in BREAKABLE_GIZMOS
		if ok:
			ok = _native_anim_items(actor, info).any(func(i: Dictionary) -> bool:
					return i["map"] == "default" and String(i["tag"]).begins_with("Death"))
		var r := maxf(float(info.get("cylinder_radius", 0.0)), maxf(float((info.get("box_extent", Vector3.ZERO) as Vector3).x),
				float((info.get("box_extent", Vector3.ZERO) as Vector3).y)))
		var tags: Dictionary = info.get("tags", {})
		var gizmo := int(info.get("gizmo_type", -1))
		var states := 0  # a breakable door (or one converting damage) counts hits, not life
		if gizmo == GIZMO_BREAKABLE_DOOR or int(tags.get(TAG_CONVERTS_TO_STATES, 0)) != 0:
			states = mini(maxi(int(tags.get(TAG_DAMAGE_STATES, 0)), 1), DAMAGE_STATES_MOST)
		breakable_cache[actor] = [ok, r, info.get("box_min", Vector3.ZERO), info.get("box_extent", Vector3.ZERO),
				gizmo, states, float(tags.get(TAG_CHANCE_TO_SPAWN, 0.0)), int(tags.get(TAG_SPAWNED_ENCOUNTER, -1))]
	return bool(breakable_cache[actor][0])
var breakable_cache := {}  # actor -> [breakable, radius, box centre, box half size (its own units), gizmo type, damage states, chance to spawn a monster, encounter]


## A Destroyable Object (48) or a Reforming one (63): never picked by the pointer (no highlight, no
## name); a click walks past it.
func _never_operable(piece: Node3D) -> bool:
	return _breakable(piece) and int(breakable_cache[String(piece.get_meta("actor"))][4]) in [GIZMO_DESTROYABLE, GIZMO_REFORMING]


## The point of a breakable thing's footprint (its actor's box, as d3sno reads it: box_min the
## centre, box_extent the half size; turned and scaled with the piece) nearest `from`, on the ground.
## A long thing (a balustrade, a barricade) is struck at its nearest part, not at its middle.
func _thing_nearest(piece: Node3D, from: Vector3) -> Vector3:
	var box: Array = breakable_cache.get(String(piece.get_meta("actor", "")), [])
	if box.size() < 4 or (box[3] as Vector3).is_zero_approx():
		return piece.position
	var centre: Vector3 = box[2]
	var half: Vector3 = box[3]
	var local := piece.transform.affine_inverse() * from
	var near := Vector3(clampf(local.x, centre.x - half.x, centre.x + half.x),
			clampf(local.y, centre.y - half.y, centre.y + half.y), 0.0)
	var at := piece.transform * near
	return Vector3(at.x, at.y, piece.position.z)


func _thing_radius(piece: Node3D) -> float:
	var actor := String(piece.get_meta("actor", ""))
	return float(breakable_cache.get(actor, [false, 0.0])[1]) * piece.basis.x.length()


## A blow breaks a thing: its death plays, its treasure drops, its squares free, and after
## REMAINS_TIME its remains sink away.
func _break_thing(g: Object, piece: Node3D) -> void:
	if traps.is_trap(piece):  # a trap: it falls or rolls, then flies apart (traps.gd)
		if sfx != null:
			sfx.call("play_hit", SfxLib.hero_blow(player_choice), piece.global_position)
		traps.spring(piece)
		return
	var spec: Array = breakable_cache.get(String(piece.get_meta("actor", "")), [])
	if spec.size() > 7 and int(spec[5]) > 1:  # a door's damage states: each blow one, whatever its size
		var state := mini(int(piece.get_meta("damage_state", 0)) + 1, int(spec[5]))
		piece.set_meta("damage_state", state)
		if state < int(spec[5]):
			if sfx != null:
				sfx.call("play_hit", SfxLib.hero_blow(player_choice), piece.global_position)
			_act_once(g, piece, TAG_GET_HIT, false, 0.05, false)  # its next look (ours: its Get Hit, when it has one)
			return
	if spec.size() > 7 and int(spec[4]) == GIZMO_REFORMING:  # it collapses (its Death 1), then stands again
		piece.set_meta("broken", true)
		if sfx != null:
			sfx.call("play_hit", SfxLib.hero_blow(player_choice), piece.global_position)
		var length := _act_once(g, piece, TAG_DEATH, true, 0.05, false)
		get_tree().create_timer(maxf(length, 0.5)).timeout.connect(func() -> void:
			if is_instance_valid(piece):
				piece.set_meta("broken", false)
				_rest(piece))
		return
	piece.set_meta("broken", true)
	_mark_used(piece, "broken")
	if spec.size() > 7 and int(spec[4]) == GIZMO_BREAKABLE_CHEST:
		_wreck_spawn(g, piece, float(spec[6]), int(spec[7]))
	_open_treasure(piece)
	piece.set_meta("looted", true)
	if sfx != null:
		sfx.call("play_hit", SfxLib.hero_blow(player_choice), piece.global_position)
	_change_look(piece, MESSAGE_USED)
	_shatter(g, piece)
	for b: Dictionary in blockers:
		if b["piece"] == piece:
			b["gone"] = true
			_sync_blocker(b)
	var sink := create_tween()
	sink.tween_interval(REMAINS_TIME)
	sink.tween_property(piece, "position:z", -SINK_DEPTH, SINK_TIME).as_relative()
	sink.tween_callback(func() -> void:
		if is_instance_valid(piece):
			piece.visible = false
			piece.process_mode = Node.PROCESS_MODE_DISABLED)


## A breakable chest broken: below its Gizmo Chance To Spawn Monster (0x10375) a roll spawns one of
## its Spawned Encounter's (0x10318) actors by weight at it ("nothing" may win). Not read: Spawn
## Exact Location, the trap power roll. `entrance`: the chest's Spawned Monster Anim tag (0x10340)
## the monster comes in with (else it rises as a spawned one does).
func _wreck_spawn(g: Object, piece: Node3D, chance: float, encounter: int, entrance := -1) -> void:
	if chance <= 0.0 or encounter < 0 or g == null or randf() >= chance:
		return
	var options := _encounter_options(g, encounter)
	var total := 0
	for o: Array in options:
		total += int(o[1])
	if total <= 0:
		return
	var roll := randi() % total
	for o: Array in options:
		roll -= int(o[1])
		if roll < 0:
			if not String(o[0]).is_empty():
				var mon := spawn_monster(String(o[0]), piece.position, entrance < 0)
				if mon != null and entrance >= 0 and _act_once(g, mon, entrance, false, 0.05, false) <= 0.0:
					for tag: int in SPAWN_TAGS:  # the chest's entrance is not in its set: it rises
						if _act_once(g, mon, tag, false, 0.05, false) > 0.0:
							break
			return


func _creature_name(piece: Node3D) -> String:
	if piece.has_meta("elite_name"):
		return String(piece.get_meta("elite_name"))
	var actor := String(piece.get_meta("actor", ""))
	var shown := _display_name(actor)
	return shown if not shown.is_empty() else actor.get_file().get_basename()


## A foe of the story that holds back until the hero has a talk its quest step waits for
## (quests.waits_for_talk); one the hero hits fights back.
func _held_for_talk(piece: Node3D) -> bool:
	if scripting == null or quests == null or piece.get_meta("woken", false) or not piece.has_meta("script_id"):
		return false
	return bool(scripting.call("held_for_talk", float(piece.get_meta("script_id"))))


## Whether a placed actor is a living foe: a monster with a monster file whose current team
## (_team_of) is hostile to the heroes' team 2 (its numbers looked up once per actor). Never a critter
## (actor type 6): it lives on the client alone, no target, no XP, no loot (braki 79).
func _foe(piece: Node3D) -> bool:
	if not piece.get_meta("creature", false) or piece.get_meta("dead", false) or bool(_critter(piece)[0]):
		return false
	var actor := String(piece.get_meta("actor", ""))
	if not monster_specs.has(actor) and not _read_monster_spec(actor):
		return false
	return bool(monster_specs[actor][14]) and teams_hostile(_team_of(piece), TEAM_PLAYERS)


## An actor's monster numbers (monster_specs), read once; false without the game.
func _read_monster_spec(actor: String) -> bool:
	if not monster_specs.has(actor):
		var g := _native_game()
		if g == null:
			return false
		_monster_levels(g)
		var info: Dictionary = g.call("actor_info", actor)
		var mon := String(info.get("monster", ""))
		var m: Dictionary = g.call("monster_info", mon) if not mon.is_empty() and g.call("has", mon) else {}
		var mods: PackedFloat32Array = m.get("modifiers", PackedFloat32Array())
		var idle := maxf(float(m.get("idle_radius", 0.0)), 0.0)
		var combat := float(m.get("combat_radius", 0.0))
		monster_specs[actor] = [not m.is_empty() and int(m.get("type", -1)) not in FRIENDLY_TYPES \
					and not FOLLOWERS.has(actor.get_file().get_basename()),  # the Scoundrel is typed Human
				mods[4] if mods.size() > 4 and mods[4] > 0.0 else 1.0,  # its share of the level's life
				idle,
				maxf(combat if combat != 0.0 else COMBAT_RADIUS_UNSET, idle),
				int(m.get("flags", 0)), mods,
				mods[58] if mods.size() > 58 else 1.0,  # its Experience modifier (GBA_EXPERIENCE, slot 58)
				maxf(float(m.get("abandon_time", 0.0)), 0.0),  # +0x2C, seconds
				int(m.get("require_los", 0)) != 0,  # +0x34
				maxf(float(m.get("warn_radius", 0.0)), 0.0),  # +0x30, its warn-others radius
				clampf(float(m.get("flee_chance", 0.0)), 0.0, 1.0),  # +0x3B4
				maxf(float(m.get("flee_cooldown", 0.0)), 0.0),  # +0x3B8, seconds
				maxf(float(m.get("flee_cooldown_delta", 0.0)), 0.0),  # +0x3BC
				_default_team(actor, info, m),  # its team when nothing else names one
				not m.is_empty()]  # it has a monster file
	return true


## Teams (23 of them): 0 scenery, 1 neutral, 2 to 9 the players' (every hero and follower on 2), 10 to
## 13 the monsters', 14 the monsters' friend, 15 to 22 hating everyone but the players; -1 none.
## Friendly, checked in order: the same team; either one scenery or neutral; 14 with a monster team;
## 15-22 with a player team. Everything else is hostile; a team of -1 is neither.
const TEAM_NONE := -1
const TEAM_NEUTRAL := 1
const TEAM_PLAYERS := 2
const TEAM_MONSTERS := 10
const TEAM_MONSTER_FRIEND := 14
const TAG_DEFAULT_TEAM := 0x10014  # actor tag DefaultTeam (default 0)
const TAG_MARKER_TEAM := 0x80001   # marker tag Team Index
const MONSTER_TYPE_ALLY := 6
static func teams_friendly(a: int, b: int) -> bool:
	if a < 0 or b < 0:
		return false
	if a == b or a <= TEAM_NEUTRAL or b <= TEAM_NEUTRAL:
		return true
	var monster_a := a >= 10 and a <= 13
	var monster_b := b >= 10 and b <= 13
	if (a == TEAM_MONSTER_FRIEND and monster_b) or (b == TEAM_MONSTER_FRIEND and monster_a):
		return true
	var player_a := a >= 2 and a <= 9
	var player_b := b >= 2 and b <= 9
	return (a >= 15 and a <= 22 and player_b) or (b >= 15 and b <= 22 and player_a)


static func teams_hostile(a: int, b: int) -> bool:
	return a >= 0 and b >= 0 and not teams_friendly(a, b)


## The scripts' team names (ours, from the names they compare with: TEAM_PLAYER_n, TEAM_MONSTER_n;
## TEAM_MONSTER_FRIEND, TEAM_NEUTRAL, TEAM_TOWN, TEAM_SCENERY guessed): a team's id, -1 unknown.
static func team_id(name: String) -> int:
	var upper := name.to_upper()
	for e: Array in [["TEAM_PLAYER_", 2, 7], ["TEAM_MONSTER_", 10, 3], ["TEAM_HOSTILE_", 15, 7]]:
		var suffix := upper.trim_prefix(String(e[0]))
		if suffix != upper and suffix.is_valid_int() and int(suffix) >= 0 and int(suffix) <= int(e[2]):
			return int(e[1]) + int(suffix)
	return {"TEAM_MONSTER_FRIEND": TEAM_MONSTER_FRIEND, "TEAM_NEUTRAL": TEAM_NEUTRAL, "TEAM_TOWN": TEAM_NEUTRAL,
			"TEAM_SCENERY": 0}.get(upper, TEAM_NONE)


## A placed actor's team as the scripts name it (team_id's names), "" for none.
func team_name(piece: Node3D) -> String:
	var t := _team_of(piece)
	if t >= 2 and t <= 9:
		return "TEAM_PLAYER_%d" % (t - 2)
	if t >= 10 and t <= 13:
		return "TEAM_MONSTER_%d" % (t - 10)
	if t >= 15 and t <= 22:
		return "TEAM_HOSTILE_%d" % (t - 15)
	return {0: "TEAM_SCENERY", TEAM_NEUTRAL: "TEAM_TOWN", TEAM_MONSTER_FRIEND: "TEAM_MONSTER_FRIEND"}.get(t, "")


## Whether two placed actors' current teams are friendly (the hero: team 2).
func _pieces_friendly(a: Node3D, b: Node3D) -> bool:
	return teams_friendly(_team_of(a), _team_of(b))


## An actor's current team: its team override (a script's ActorSetTeam, meta "team_override") if
## set, else its natural team (_natural_team). The hero's is 2.
func _team_of(piece: Node3D) -> int:
	if piece == walker:
		return TEAM_PLAYERS
	if piece.has_meta("team_override"):
		return int(piece.get_meta("team_override"))
	return _natural_team(piece)


## An actor's natural team (meta "team"): its marker's Team Index, a level area spawn group's team, its
## summoner's, set where it is placed; else (kept in the meta) its actor's default (_default_team).
func _natural_team(piece: Node3D) -> int:
	if not piece.has_meta("team"):
		var actor := String(piece.get_meta("actor", ""))
		var known := monster_specs.has(actor) or _read_monster_spec(actor)
		piece.set_meta("team", int(monster_specs[actor][13]) if known else TEAM_NONE)
	return int(piece.get_meta("team"))


## The team of an actor no spawn names one for: a follower's and a monster file of type Ally (6) the
## players' (2); else its actor tag DefaultTeam (0x10014) when above 0; else, as a placed marker
## without a team: a monster team (10); a monster file of the types Team or Helper (7, 8), or none,
## neutral (1; ours: as the engine treated them, not foes).
func _default_team(actor: String, info: Dictionary, m: Dictionary) -> int:
	var type := int(m.get("type", -1))
	if FOLLOWERS.has(actor.get_file().get_basename()) or type == MONSTER_TYPE_ALLY:  # (the Scoundrel is typed Human)
		return TEAM_PLAYERS
	var tagged := int((info.get("tags", {}) as Dictionary).get(TAG_DEFAULT_TEAM, 0))
	if tagged > 0:
		return tagged
	return TEAM_NEUTRAL if m.is_empty() or type in FRIENDLY_TYPES else TEAM_MONSTERS


## The monsters' level: the hero's (as Reaper of Souls scales them; the commonly described rule, the
## worlds' own levels not read), within the monster levels table.
func monster_level() -> int:
	return clampi(hero_level, 1, maxi(1, monster_health.size()))


## The monster levels table (MonsterLevels.gam): life, a blow's damage and spread per level.
func _monster_levels(g: Object) -> void:
	if not monster_health.is_empty() or g == null:
		return
	var levels := "GameBalance" + char(92) + "MonsterLevels.gam"
	var b: Dictionary = g.call("balance_info", levels) if g.call("has", levels) else {}
	monster_health = b.get("monster_health", PackedFloat32Array())
	monster_damage = b.get("monster_damage", PackedFloat32Array())
	monster_damage_delta = b.get("monster_damage_delta", PackedFloat32Array())
	monster_rows = b.get("monster_rows", [])
	monster_console_health = b.get("monster_console_health", PackedFloat32Array())
	monster_console_damage = b.get("monster_console_damage", PackedFloat32Array())
	monster_health_delta = PackedFloat32Array()
	for row: Variant in monster_rows:  # a level's columns, 4 bytes each: HPDelta the 7th
		monster_health_delta.append(float(row[6]) if row.size() > 6 else 0.0)
	if monster_health.is_empty():
		monster_health = PackedFloat32Array([1.0])


## A MonsterLevels console column at the monsters' level (this is the Switch build: the console
## health and damage scalars are live); 1.0 where it is missing or not positive.
func _console_scalar(column: PackedFloat32Array) -> float:
	_monster_levels(_native_game())
	var i := monster_level() - 1
	return column[i] if i >= 0 and i < column.size() and column[i] > 0.0 else 1.0


## What every monster's damage is multiplied by: the difficulty's damage scalar (HandicapLevels) times
## the console damage scalar at the monsters' level; in a greater rift its tier's damage scalar alone.
## (Solo: the per-player shares are 0.)
func _monster_damage_scalar() -> float:
	if in_greater_rift():
		return _scalar("damage")
	return _scalar("damage") * _console_scalar(monster_console_damage)


## A monster's blow at the monsters' level (MonsterLevels.gam Dmg plus up to DmgDelta; its middle
## unless `rolled`), MONSTER_DAMAGE without the table.
func monster_hit(rolled := false) -> float:
	_monster_levels(_native_game())
	var i := monster_level() - 1
	if i >= monster_damage.size() or monster_damage[i] <= 0.0:
		return randf_range(MONSTER_DAMAGE.x, MONSTER_DAMAGE.y) if rolled else (MONSTER_DAMAGE.x + MONSTER_DAMAGE.y) * 0.5
	var spread := monster_damage_delta[i] if i < monster_damage_delta.size() else 0.0
	return monster_damage[i] + (randf() * spread if rolled else spread * 0.5)


## The monster levels table's columns (d3sno cov_gam_row_fields_switch.tsv, the offset / 4) and the
## monster file's modifier slots (d3sno monster_attribute_indices.tsv) that scale them: a monster's
## number at its level is the table's column times its own modifier (life: column 5, slot 4).
const ML_STR := 1
const ML_DEX := 2
const ML_ARMOR := 10
const ML_RESIST := 44  # ResistPhysical; fire, lightning, cold, poison, arcane follow
const MOD_ARMOR := 45
const MOD_RESIST := 66  # Resistance#0 physical; the same order as the table's
const MOD_STR := 120
const MOD_DEX := 121
const RESIST_KINDS := ["physical", "fire", "lightning", "cold", "poison", "arcane"]
## Per damage kind: [kind, the modifier slot of its minimum (its range the next), the table column of
## its minimum (its range the next)].
const MONSTER_DAMAGE_KINDS := [["physical", 22, 11], ["fire", 24, 13], ["lightning", 26, 15],
		["cold", 28, 17], ["poison", 30, 19], ["arcane", 32, 21], ["holy", 109, 23]]


## Column `col` of the monster levels table at `level` (the monsters' level when -1); 0 without it.
func _level_column(col: int, level := -1) -> float:
	var i := (monster_level() if level < 0 else level) - 1
	if i < 0 or i >= monster_rows.size():
		return 0.0
	var row: PackedFloat32Array = monster_rows[i]
	return row[col] if col < row.size() else 0.0


## A placed monster's modifier slots (its monster file's), empty when it has none.
func _monster_mods(piece: Node3D) -> PackedFloat32Array:
	_foe(piece)
	var spec: Array = monster_specs.get(String(piece.get_meta("actor", "")), [])
	return spec[5] if spec.size() > 5 else PackedFloat32Array()


static func _mod(mods: PackedFloat32Array, i: int) -> float:
	return mods[i] if i < mods.size() else 0.0


## A monster's blow, per kind of damage: each kind's table damage at the monsters' level times the
## monster's own modifier for it, plus up to its range likewise (its middle unless `rolled`). A
## monster whose file gives no damage of any kind hits with the table's physical blow (monster_hit).
func monster_blow(piece: Node3D, rolled := true) -> Dictionary:
	_monster_levels(_native_game())
	var mods := _monster_mods(piece)
	var out := {}
	for k: Array in MONSTER_DAMAGE_KINDS:
		var low := _level_column(k[2]) * _mod(mods, k[1])
		var spread := _level_column(k[2] + 1) * _mod(mods, k[1] + 1)
		var d := low + (randf() * spread if rolled else spread * 0.5)
		if d > 0.0:
			out[k[0]] = d
	if out.is_empty():
		out["physical"] = monster_hit(rolled)
	return out


## A monster's armor: the table's armor, strength and dexterity at the monsters' level, each times its
## own modifier, summed and floored (the attribute Armor_Total).
func monster_armour(piece: Node3D) -> float:
	var mods := _monster_mods(piece)
	return floorf(_level_column(ML_ARMOR) * _mod(mods, MOD_ARMOR) + _level_column(ML_STR) * _mod(mods, MOD_STR)
			+ _level_column(ML_DEX) * _mod(mods, MOD_DEX))


## A monster's resistance to `kind`: the table's at the monsters' level times its own modifier.
func monster_resistance(piece: Node3D, kind: String) -> float:
	var i := RESIST_KINDS.find(kind)
	if i < 0:
		return 0.0
	return _level_column(ML_RESIST + i) * _mod(_monster_mods(piece), MOD_RESIST + i)


## The share of a blow that armour `a` takes from an attacker of `level`: a / (a + 50 x level); and that
## resistance `r` takes: r / (r + 5 x level) (the attacker's level, not the defender's).
static func armour_share(a: float, level: int) -> float:
	return a / (a + 50.0 * maxi(1, level)) if a > 0.0 else 0.0


static func resist_share(r: float, level: int) -> float:
	return r / (r + 5.0 * maxi(1, level)) if r > 0.0 else 0.0


## A foe at 0 life: it plays Death 1 and holds its last pose (or, with none, is hidden); it no longer
## wanders, blocks the way or can be attacked.
## An actor's own size: its tags Scale Min plus up to Scale Delta (d3sno cov_tags 0x10007, 0x10008),
## used where no marker gives one (the hero, a monster a spawner puts out).
static func actor_scale(info: Dictionary) -> float:
	var low := float(info.get("scale_min", 1.0))
	if low <= 0.0:
		low = 1.0
	return low + randf() * maxf(float(info.get("scale_delta", 0.0)), 0.0)


## A monster a spawner puts out (scripting.gd): placed, animated and moving like a placed one, and
## hunting the hero when it is a foe.
## Builds an actor a script will put out later (its dressed model and its standing, moving and dying
## animations, all kept), so that putting it out does not hold a frame up (the Skeleton King's ghost
## in Cain's rescue held one 140 ms).
func warm_actor(actor: String) -> void:
	var g := _native_game()
	if g == null or not g.call("has", actor) or world_pieces.has(actor):
		return
	var info: Dictionary = g.call("actor_info", actor)
	var app := String(info.get("appearance", ""))
	var piece := _world_piece(g, app, info.get("looks", []), actor)
	if piece == null:
		return
	for ani: String in [_tagged_animation(info, STANDING_TAGS), _tagged_animation(info, MOVING_TAGS),
			_tagged_animation(info, [TAG_DEATH])]:
		if not ani.is_empty():
			_bound_animation(g, piece, app, ani)
	piece.free()


func spawn_monster(actor: String, at: Vector3, rise := true) -> Node3D:
	var g := _native_game()
	if g == null or walker == null or not g.call("has", actor):
		return null
	var info: Dictionary = g.call("actor_info", actor)
	var app := String(info.get("appearance", ""))
	if app.is_empty():
		return null
	var piece := _world_piece(g, app, info.get("looks", []), actor)
	if piece == null:
		return null
	var size := actor_scale(info)
	piece.transform = Transform3D(Basis(Vector3(0, 0, 1), randf() * TAU).scaled(Vector3.ONE * size), at)
	piece.name = actor.get_file().get_basename()
	piece.set_meta("actor", actor)
	piece.set_meta("app", app)
	piece.set_meta("creature", true)
	if _designer_only(info, actor):  # put out by a script (the Cain scene's invisible wall): there, unseen
		piece.set_meta("unseen", true)
		piece.visible = false
	walker.get_parent().add_child(piece, true)
	if not ModelLoader.find_all(piece, "Skeleton3D").is_empty():
		world_actors.append(piece)
	_move_body(piece)
	for e: Array in _standing_particles(info):  # its glow, flames, smoke, as a placed one has them
		_attach_stand_in(g, piece, app, e)
	var walk := _tagged_animation(info, MOVING_TAGS)
	if _play_world_animation(g, piece, app, _tagged_animation(info, STANDING_TAGS), walk) \
			and not walk.is_empty() and world_players.back().has_animation(&"walk"):
		wanderers.append({"piece": piece, "player": world_players.back(), "home": at,
				"path": PackedVector3Array(), "rest": randf() * 2.0, "area": -1, "scale": size})
	for tag: int in SPAWN_TAGS if rise else []:  # it comes out of the ground (or climbs out) once, then stands
		if _act_once(g, piece, tag, false, 0.05, false) > 0.0:
			break
	return piece


func _die(g: Object, piece: Node3D) -> void:
	piece.set_meta("dead", true)
	_boss_died(piece)
	if physics.gave_way_under(piece.position):  # the ground under it gave way (Cain's skeletons on the bridge)
		_body_falls(piece)
	if affix_powers != null:
		affix_powers.call("died", piece)  # Molten's blast, Avenger
	_ally_died(piece)  # its allies' condition 7, and their flee rolls
	_change_look(piece, MESSAGE_DEAD)  # message 17, dead: its look, its sounds (22 is "re-create dead")
	_actor_sounds(piece, MESSAGE_DEAD)
	turn_targets.erase(piece)  # a body falls as it stood
	if scripting != null and scripting.get("g") != null:
		scripting.call("killed", piece)
		if not rift.is_empty():
			_rift_kill(piece)
		if adventure_mode and quests != null and not world_actors.any(func(p: Node3D) -> bool:
				return is_instance_valid(p) and p != piece and _foe(p) and not p.get_meta("dead", false)):
			quests.call("happened", "world_cleared", String(current_hero.get("world", "")))  # objective 18
	var mon := String((g.call("actor_info", String(piece.get_meta("actor", ""))) as Dictionary).get("monster", "")) \
			if g != null else ""
	if not mon.is_empty():  # its kind's bestiary entry, learnt at the first kill
		learn_lore(String((g.call("monster_info", mon) as Dictionary).get("lore", "")).get_file().get_basename(), true)
	for w: Dictionary in wanderers.duplicate():
		if w["piece"] == piece:
			wanderers.erase(w)
	var sq: Variant = body_square.get(piece)
	if sq != null:
		bodies[sq].erase(piece)
		body_square.erase(piece)
	world_actors.erase(piece)  # no longer pointed at, picked or hit
	piece.set_meta("posed", false)
	piece.set_meta("alive_tall", _tall(piece))
	var blow: Dictionary = piece.get_meta("death_blow") if piece.has_meta("death_blow") else {}
	if _death_replacement(g, piece, blow):  # a rare's or a critical death: an effect group, no body
		return
	var pair := _death_pair(g, piece, blow)
	piece.set_meta("dead_tag", pair[1])
	var fall := _act_once(g, piece, pair[0], true, DEATH_FALL, false)  # not turned: a turn would set
	if fall < 0.0:                                                     # the tipping body upright again
		fall = 0.0
	var start := _ragdoll_event(g, piece)  # an enable-ragdoll event (kind 27) in its death or on message 17
	if start >= 0.0 and _ragdoll_falls(piece, start):
		return
	# A one-frame death with no Dead pose is the game's start of a physics fall (its bones stand as
	# high as alive): its ragdoll falls from it (ours, for a death with no enable-ragdoll event; else
	# ours tips the body over backwards, away from the hero, about its feet).
	if piece.get_meta("posed", false) and _act_animation(g, piece, pair[1]).is_empty():
		if _ragdoll_falls(piece):
			return
		_tip_over(piece)
	get_tree().create_timer(fall + 0.05).timeout.connect(_lie_dead.bind(g, piece))


## How a monster dies (braki 64). The death animation and its dead pose: by the killing blow's
## damage kind (fire 0x12010, lightning 0x12020, arcane 0x12030, poison 0x12040, cold 0x12120, holy
## 0x12140; its dead pose 0x1000 above) when the actor's set has it; else (physical, or the set lacks
## it) one at random among Death 1 0x11010, Death 2 0x14010, Death 3 0x14020, as many as exist counting
## up from 1, with Dead 1 0x11050, Dead 2 0x14015, Dead 3 0x14025. [death tag, dead tag].
const MESSAGE_DEAD := 17
const DEATH_PLAIN := [0x11010, 0x14010, 0x14020]
const DEAD_PLAIN := [0x11050, 0x14015, 0x14025]
func _death_pair(g: Object, piece: Node3D, blow: Dictionary) -> Array:
	var kind := String(blow.get("kind", "physical"))
	if g != null and DEATH_BY_KIND.has(kind):
		var tag: int = DEATH_BY_KIND[kind]
		if not _act_animation(g, piece, tag).is_empty():
			return [tag, tag + 0x1000]
	var n := 0
	while g != null and n < DEATH_PLAIN.size() and not _act_animation(g, piece, DEATH_PLAIN[n]).is_empty():
		n += 1
	var i := randi() % n if n > 0 else 0
	return [DEATH_PLAIN[i], DEAD_PLAIN[i]]


## A death replacement (braki 64): an effect group takes the body away (its model is gone the next
## tick; the group plays on). A rare (yellow) monster always: its actor's "rare monster death" group
## (tag 0x13550); else a critical blow that is not a damage-over-time tick: the critical death of the
## blow's damage kind (0x13500 physical, 0x13501 fire, 0x13502 poison, 0x13503 arcane, 0x13504
## lightning, 0x13505 cold, 0x13506 holy: gibs, burn-up, shatter). Not with the actor tag 0x12300
## (prevent death replacement). An actor without the group's tag keeps its body (ours: the game would
## show nothing). False when no replacement happens.
const TAG_PREVENT_REPLACEMENT := 0x12300
const TAG_RARE_DEATH := 0x13550
const TAG_CRIT_DEATH := 0x13500
const CRIT_DEATH_KINDS := ["physical", "fire", "poison", "arcane", "lightning", "cold", "holy"]
const REPLACED_GONE := 5.0  # seconds before the emptied piece is put away (ours; its group plays on)
func _death_replacement(g: Object, piece: Node3D, blow: Dictionary) -> bool:
	if g == null or effect_groups == null:
		return false
	var info: Dictionary = g.call("actor_info", String(piece.get_meta("actor", "")))
	if int((info.get("tags", {}) as Dictionary).get(TAG_PREVENT_REPLACEMENT, 0)) != 0:
		return false
	var tag := -1
	if _rank(piece) == ElitesLib.RARE:
		tag = TAG_RARE_DEATH
	elif bool(blow.get("crit", false)) and not bool(blow.get("dot", false)):
		tag = TAG_CRIT_DEATH + maxi(0, CRIT_DEATH_KINDS.find(String(blow.get("kind", "physical"))))
	var sno: Dictionary = info.get("sno_tags", {})
	if tag < 0 or not sno.has(tag):
		return false
	var group := String(g.call("sno_name", 14, int(sno[tag])))
	if group.is_empty():
		return false
	var meshes: Array[Node] = piece.find_children("*", "MeshInstance3D", true, false)
	if int(effect_groups.call("play", group, piece, piece.position)) == 0:
		return false
	piece.set_meta("replaced", true)
	get_tree().create_timer(1.0 / 60.0).timeout.connect(func() -> void:  # the next tick: no body
		for m: Node in meshes:
			if is_instance_valid(m):
				(m as MeshInstance3D).visible = false)
	get_tree().create_timer(REPLACED_GONE).timeout.connect(_corpse_gone.bind(piece))
	return true


## When a dying actor's ragdoll starts (braki 69): at once when its own events have an enable-ragdoll
## event (trigger kind 27) on message 17 (dead), else at its death animation's first such keyed event
## (seconds from now, at the speed it plays). -1 when neither has one.
const TRIGGER_RAGDOLL := 27
func _ragdoll_event(g: Object, piece: Node3D) -> float:
	if g == null:
		return -1.0
	for e: Dictionary in (g.call("actor_info", String(piece.get_meta("actor", ""))) as Dictionary).get("events", []):
		if int(e.get("message", -1)) == MESSAGE_DEAD and int(e.get("trigger", -1)) == TRIGGER_RAGDOLL:
			return 0.0
	var player := _actor_player(piece)
	if player == null or player.current_animation == &"" or not player.has_animation(player.current_animation):
		return -1.0
	var at: PackedFloat32Array = player.get_animation(player.current_animation).get_meta("ragdoll_at", PackedFloat32Array())
	if at.is_empty():
		return -1.0
	return maxf(at[0] - player.current_animation_position, 0.0) / maxf(player.speed_scale, 0.01)


## A body the game's physics drops (an enable-ragdoll event, _ragdoll_event, `wait` seconds from now;
## ours also: its death one frame, or it still stands after it): its ragdoll (its Appearance's shapes
## and joints, its .phy) falls from the pose it holds, when its Appearance allows one (structure flag
## 2). Its bones start moving as the animation moved them (_ragdoll_start); nothing pushes it away from
## the hero. It lies there, then sinks as bodies do. False when it has no ragdoll with joints (a body
## tips over then).
const RAGDOLL_LIE := 1.5     # seconds it is let fall before it lies as a body (then _corpse_life)
func _ragdoll_falls(piece: Node3D, wait := 0.05) -> bool:
	if piece.get_meta("ragdolled", false):
		return true
	var skel := ModelLoader.find_all(piece, "Skeleton3D")
	var rd := _ragdoll_of(piece)
	if skel.is_empty() or (rd.get("joints", []) as Array).is_empty() or not bool(rd.get("allowed", false)):
		return false
	var sk: Skeleton3D = skel[0]
	var shaped: Array = rd.get("bones", [])
	if shaped.size() != sk.get_bone_count():
		return false
	var g := _native_game()
	var blast := float((g.call("actor_info", String(piece.get_meta("actor", ""))) as Dictionary).get("explosion_factor", 1.0)) \
			if g != null else 1.0
	piece.set_meta("ragdolled", true)
	piece.set_meta("tipped", true)
	var player := _actor_player(piece)
	get_tree().create_timer(maxf(wait, 0.01)).timeout.connect(func() -> void:  # from the pose shown then
		if not is_instance_valid(piece) or not is_instance_valid(sk):
			return
		physics.space = piece.get_parent() as Node3D
		var parts := _ragdoll_start(sk, shaped, player)
		for part: Dictionary in parts:
			part["explosion"] = blast  # the actor's explosion factor (the render actor's force multiplier: 1, ours)
		if player != null:
			player.stop(true)
			player.active = false
		physics.drop_bones(sk, parts, 0.25, Callable(), rd.get("mat", {}), rd["joints"]))
	get_tree().create_timer(maxf(wait, 0.0) + RAGDOLL_LIE).timeout.connect(_settle_dead.bind(piece))
	return true


## A ragdoll's bones as it starts (Physics.drop_bones parts): the playing animation sampled where it
## stands and one tick earlier (1/60 s times its play speed: the "scaled tick", ours); each bone's
## shape centre moves and turns as the pose changed, times 60, the permutation's ragdoll velocity
## factor (animation_info "ragdoll_velocity", .ani +0x70) and the bone's own (the mean of its shapes'
## velocity factors); then every bone gets (momentum factor - 1) times the body's momentum over its
## mass added (+0x74). A body whose animation stood still falls straight down.
func _ragdoll_start(sk: Skeleton3D, shaped: Array, player: AnimationPlayer) -> Array:
	var to_game := physics.to_game_of(sk)
	var now: Array = []
	for b in sk.get_bone_count():
		now.append(to_game * sk.get_bone_global_pose(b))
	var before: Array = now
	var factors := Vector2.ONE
	if player != null and player.current_animation != &"" and player.has_animation(player.current_animation):
		factors = player.get_animation(player.current_animation).get_meta("ragdoll", Vector2.ONE)
		var t := player.current_animation_position
		var tick := maxf(player.speed_scale, 0.0) / 60.0
		if t > 0.0 and tick > 0.0:
			player.seek(maxf(t - tick, 0.0), true)
			before = []
			for b in sk.get_bone_count():
				before.append(to_game * sk.get_bone_global_pose(b))
			player.seek(t, true)
	var parts: Array = []
	var momentum := Vector3.ZERO
	var mass := 0.0
	for b in sk.get_bone_count():
		var info: Dictionary = shaped[b]
		if not info.get("piece", false):
			continue
		var pose: Transform3D = now[b]
		var was: Transform3D = before[b]
		var scale := pose.basis.get_scale().x
		var k := 60.0 * factors.x * float(info.get("velocity", 1.0))
		var v := (pose * (info["centre"] as Vector3) - was * (info["centre"] as Vector3)) * k
		var spin := Physics._rotation_between(was.basis.orthonormalized(), pose.basis.orthonormalized()) * k
		parts.append({"bone": b, "centre": info["centre"], "velocity": v, "spin": spin,
				"low": float(info["half"]) * scale, "reach": float(info["reach"]) * scale, "mass": float(info["mass"])})
		momentum += v * float(info["mass"])
		mass += float(info["mass"])
	if mass > 0.0 and factors.y != 1.0:
		var add := momentum / mass * (factors.y - 1.0)
		for part: Dictionary in parts:
			part["velocity"] = (part["velocity"] as Vector3) + add
	return parts


## A body tipped over backwards about its feet, away from the hero, over DEATH_FALL (once).
func _tip_over(piece: Node3D) -> float:
	if piece.get_meta("tipped", false):
		return 0.0
	piece.set_meta("tipped", true)
	var upright := piece.basis
	var tip := create_tween()
	tip.tween_method(func(f: float) -> void:
		if is_instance_valid(piece):
			piece.basis = upright * Basis(Vector3(0, 1, 0), -PI / 2.0 * f), 0.0, 1.0, DEATH_FALL) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	return DEATH_FALL


## How tall a creature stands now: from its lowest bone to its highest (game units, its parent's).
const STILL_STANDING := 0.7  # of its height alive: a body this tall after its death still stands
func _tall(piece: Node3D) -> float:
	var low := INF
	var high := -INF
	var back: Transform3D = (piece.get_parent() as Node3D).global_transform.affine_inverse()
	for sk: Skeleton3D in ModelLoader.find_all(piece, "Skeleton3D"):
		for b in sk.get_bone_count():
			var z: float = (back * (sk.global_transform * sk.get_bone_global_pose(b)).origin).z
			low = minf(low, z)
			high = maxf(high, z)
	return high - low if low < INF else 0.0


## The anim set's animation for `tag` on a placed actor ("" when none), looked up once.
## A monster's (or any actor's) use of a power: the animation its power's Animation Tag names in the
## actor's set (else `fallback`'s), and the power's casting effect groups and its own buffs on the actor
## for as long as the act (at least SKILL_FX_TIME). The animation's length, or -1 with none.
func _power_act(g: Object, piece: Node3D, power: String, fallback: int) -> float:
	var length := -1.0
	if g != null and not power.is_empty() and bool(g.call("has", power)):
		var tag := SkillsLib.int_tag(g, power, SkillsLib.TAG_ANIMATION, -1)
		if tag > 0:
			length = _act_once(g, piece, tag, false)
	if length <= 0.0:
		length = _act_once(g, piece, fallback, false)
	if effect_groups != null and not power.is_empty():
		var shown: Array = effect_groups.call("hero_cast", power, piece, false)
		if not shown.is_empty():
			get_tree().create_timer(maxf(length, SKILL_FX_TIME)).timeout.connect(func() -> void:
				for h: int in shown:
					effect_groups.call("remove", h))
	return length


func _act_animation(g: Object, piece: Node3D, tag: int) -> String:
	var actor := String(piece.get_meta("actor", ""))
	var key_of := "%s|%x" % [actor, tag]
	if not get_hit_anims.has(key_of):
		get_hit_anims[key_of] = _tagged_animation(g.call("actor_info", actor), [tag])
	return get_hit_anims[key_of]


## How far a placed actor's lowest bone is above its place (game units, in its parent's space).
func _lowest_bone(piece: Node3D) -> float:
	var low := INF
	var back: Transform3D = (piece.get_parent() as Node3D).global_transform.affine_inverse()
	for sk: Skeleton3D in ModelLoader.find_all(piece, "Skeleton3D"):
		for b in sk.get_bone_count():
			low = minf(low, (back * (sk.global_transform * sk.get_bone_global_pose(b)).origin).z)
	return low - piece.position.z if low < INF else 0.0


## After the fall: the Dead 1 pose when its set has one (else the death's last pose held); the corpse
## then lives as _corpse_life says.
func _lie_dead(g: Object, piece: Node3D) -> void:
	if not is_instance_valid(piece) or piece.get_meta("ragdolled", false):
		return
	var lie := _act_once(g, piece, int(piece.get_meta("dead_tag", TAG_DEAD)), true, 0.2, false)
	get_tree().create_timer(maxf(lie, 0.0) + 0.05).timeout.connect(_stand_check.bind(piece))


## A body still standing after its death and Dead pose (a pose the game's physics would drop: the
## Unburied, a Fallen shaman; or one with no death animation at all) is tipped over, then settles.
func _stand_check(piece: Node3D) -> void:
	if not is_instance_valid(piece):
		return
	var alive := float(piece.get_meta("alive_tall", 0.0))
	var wait := 0.0
	if alive > 0.0 and _tall(piece) > STILL_STANDING * alive:
		if _ragdoll_falls(piece):
			return
		wait = _tip_over(piece)
	get_tree().create_timer(wait + 0.05).timeout.connect(_settle_dead.bind(piece))


## The sounds an actor's own events (actor_info "events", attach kind 3) play on a message: 25 when
## its body hits the ground (a cultist's body fall and dropped weapon; our reading of the message,
## from the events that use it).
const MESSAGE_BODY_FALL := 25
func _actor_sounds(piece: Node3D, message: int) -> void:
	var g := _native_game()
	if g == null or sfx == null:
		return
	for e: Dictionary in (g.call("actor_info", String(piece.get_meta("actor", ""))) as Dictionary).get("events", []):
		if int(e["message"]) == message and int(e["attach"]) == 3 and String(e["file"]).ends_with(".snd"):
			sfx.call("play_at", String(e["file"]), piece.global_position)


## A lying body moved down (or up) so its lowest bone is BODY_REST above the ground; then it lives as
## _corpse_life says.
func _settle_dead(piece: Node3D) -> void:
	if not is_instance_valid(piece) or piece.get_meta("falls", false):
		return
	_actor_sounds(piece, MESSAGE_BODY_FALL)
	var low := _lowest_bone(piece)
	if absf(low - BODY_REST) > 0.05 and not piece.get_meta("ragdolled", false):  # a ragdoll lies where it fell
		var settle := create_tween()
		settle.tween_property(piece, "position:z", piece.position.z - (low - BODY_REST), 0.15)
	_corpse_life(piece)


## How long a corpse is drawn (braki 66), from its actor's tags: Fade Corpse On Dead (0x14021) gives
## a time until it fades (0x14100, seconds) and a fade time (0x14180, seconds), else both 0. A monster
## with a time until fade and Respects Monster Corpse Limit (0x14022) goes on the corpse list and stays
## (the game's "life before fading" is -1, never) until more than CORPSE_LIMIT lie on the list: the
## oldest then starts fading at once. Else one with Removes Corpse On Dead (0x100B0) fades after its
## time until fade; any other stays as long as the game's server keeps a dead actor, CORPSE_KEPT
## (18000 ticks), and is then removed. A fade takes the model's alpha from 1 to 0 linearly; a fade
## time of 0 removes it at once. Sinking is not part of an ordinary death.
const TAG_FADE_CORPSE := 0x14021
const TAG_CORPSE_LIMITED := 0x14022
const TAG_REMOVES_CORPSE := 0x100B0
const TAG_UNTIL_FADE := 0x14100
const TAG_CORPSE_FADE_TIME := 0x14180
const CORPSE_LIMIT := 10
const CORPSE_KEPT := 300.0
var corpses: Array = []  # the corpse list, oldest first


func _corpse_life(piece: Node3D) -> void:
	var g := _native_game()
	var info: Dictionary = g.call("actor_info", String(piece.get_meta("actor", ""))) if g != null else {}
	var tags: Dictionary = info.get("tags", {})
	var fades := int(tags.get(TAG_FADE_CORPSE, 0)) != 0
	var until: float = float(tags.get(TAG_UNTIL_FADE, 0.0)) if fades else 0.0
	var fade: float = float(tags.get(TAG_CORPSE_FADE_TIME, 0.0)) if fades else 0.0
	piece.set_meta("corpse_fade", fade)
	if until > 0.0 and int(tags.get(TAG_CORPSE_LIMITED, 0)) != 0 and not String(info.get("monster", "")).is_empty():
		corpses = corpses.filter(func(c: Variant) -> bool:
			return is_instance_valid(c) and not (c as Node3D).get_meta("sunk", false) and not (c as Node3D).get_meta("fading", false))
		corpses.append(piece)
		while corpses.size() > CORPSE_LIMIT:
			var oldest: Node3D = corpses.pop_front()
			_fade_corpse(oldest, float(oldest.get_meta("corpse_fade", 0.0)) if oldest.has_meta("corpse_fade") else 0.0)
	elif int(tags.get(TAG_REMOVES_CORPSE, 0)) != 0:
		get_tree().create_timer(until).timeout.connect(_fade_corpse.bind(piece, fade))
	else:
		get_tree().create_timer(CORPSE_KEPT).timeout.connect(_fade_corpse.bind(piece, 0.0))


## A corpse fades away over `seconds` (its alpha 1 to 0), then is gone (at once with 0).
func _fade_corpse(piece: Node3D, seconds: float) -> void:
	if not is_instance_valid(piece) or piece.get_meta("sunk", false) or piece.get_meta("fading", false):
		return
	piece.set_meta("fading", true)
	if seconds <= 0.0:
		_corpse_gone(piece)
		return
	var tween := piece.create_tween().set_parallel(true)  # bound to the piece: gone with it
	for m: Node in piece.find_children("*", "GeometryInstance3D", true, false):
		tween.tween_property(m, "transparency", 1.0, seconds).from(0.0)
	tween.chain().tween_callback(_corpse_gone.bind(piece))


## Hidden, not freed: the lists of players and lights keep it.
func _corpse_gone(piece: Node3D) -> void:
	if not is_instance_valid(piece):  # its world was left meanwhile
		return
	piece.visible = false
	piece.set_meta("sunk", true)  # gone for good: a script's ranges do not show it again
	var player := _actor_player(piece)
	if player != null:
		player.active = false
	piece.process_mode = Node.PROCESS_MODE_DISABLED


## A blow landing on a creature, as the game shows it (braki 65):
## 1. the target actor's hit effect group for the blow's damage kind (physical 0x12135; fire 0x12108,
##    crit 0x12163; lightning 0x1210A / 0x12164; poison 0x12020 / 0x12162; cold 0x12000 / 0x12161;
##    arcane 0x12160 / 0x12165; holy 0x12166 / 0x12167), then the hit flash group (the globals' slot
##    462, not read: g_hitFlash.efg by name, ours);
## 2. message 4 (hit) to the target, at most once a frame: its own sounds and hit flash events;
## 3. the hit sound: the kind of the hero's blow (its main-hand weapon actor's tag 0x10079, no weapon
##    3 hand to hand; 1 blade .. 8 poison) plays the target's actor tag 0x16000 + kind - 1; an immune
##    target plays Combat_Immune_Woosh (the globals' slot 303, by name);
## 4. a critical physical blow of the hero's on a target without the tag 0x13600: its critical-hit group
##    (0x12134).
## Our generic Combat_ sound (sfx.play_hit) is heard only when none of these gave a sound.
const HIT_GROUP_TAGS := {"physical": [0x12135, 0x12135], "fire": [0x12108, 0x12163], "lightning": [0x1210A, 0x12164],
		"poison": [0x12020, 0x12162], "cold": [0x12000, 0x12161], "arcane": [0x12160, 0x12165], "holy": [0x12166, 0x12167]}
const HIT_FLASH_GROUP := "EffectGroup\\g_hitFlash.efg"
const IMMUNE_SOUND := "Sound\\Combat_Immune_Woosh.snd"
const MESSAGE_HIT := 4
const TRIGGER_HIT_FLASH := 32
const TAG_HIT_SOUNDS := 0x16000
const TAG_WEAPON_HIT_SOUND := 0x10079
const TAG_CRIT_BLOOD := 0x12134
const TAG_NO_CRIT_BLOOD := 0x13600
const HAND_TO_HAND := 3
var hit_flash_events := {}  # effect group or actor -> its hit flash events' "flash" arrays


func _hit_shown(g: Object, piece: Node3D, kind: String, crit: bool, by_hero: bool, immune: bool) -> void:
	if g == null or sfx == null or not is_instance_valid(piece):
		return
	var at := piece.global_position
	if immune:
		sfx.call("play_at", IMMUNE_SOUND, at)
		sfx.call("hit_heard", at)
		return
	var actor := String(piece.get_meta("actor", ""))
	var info: Dictionary = g.call("actor_info", actor)
	var sno: Dictionary = info.get("sno_tags", {})
	var heard := false
	var pair: Array = HIT_GROUP_TAGS.get(kind, HIT_GROUP_TAGS["physical"])
	var tag: int = pair[1] if crit else pair[0]
	if effect_groups != null and sno.has(tag):
		heard = int(effect_groups.call("play", String(g.call("sno_name", 14, int(sno[tag]))), piece, piece.position)) != 0
	for f: Array in _flash_events(g, HIT_FLASH_GROUP, []):
		_hit_flash(piece, f)
	if int(piece.get_meta("hit_frame", -1)) != Engine.get_process_frames():  # message 4, once a frame
		piece.set_meta("hit_frame", Engine.get_process_frames())
		for e: Dictionary in info.get("events", []):
			if int(e["message"]) == MESSAGE_HIT and int(e["attach"]) == 3 and String(e["file"]).ends_with(".snd"):
				heard = true
		_actor_sounds(piece, MESSAGE_HIT)
		for f: Array in _flash_events(g, actor, info.get("events", [])):
			_hit_flash(piece, f)
	var sound_kind := 0
	if by_hero:
		sound_kind = HAND_TO_HAND
		if equipped.has(SLOT_RIGHT_HAND):
			var weapon: Dictionary = g.call("actor_info", String((equipped[SLOT_RIGHT_HAND] as Dictionary).get("actor", "")))
			sound_kind = int((weapon.get("tags", {}) as Dictionary).get(TAG_WEAPON_HIT_SOUND, HAND_TO_HAND))
	if sound_kind > 0 and sno.has(TAG_HIT_SOUNDS + sound_kind - 1):
		var name := String(g.call("sno_name", 40, int(sno[TAG_HIT_SOUNDS + sound_kind - 1])))
		if not name.is_empty():
			sfx.call("play_at", "Sound" + char(92) + name + ".snd", at)
			heard = true
	if crit and by_hero and kind == "physical" and int((info.get("tags", {}) as Dictionary).get(TAG_NO_CRIT_BLOOD, 0)) == 0 \
			and sno.has(TAG_CRIT_BLOOD) and effect_groups != null:
		effect_groups.call("play", String(g.call("sno_name", 14, int(sno[TAG_CRIT_BLOOD]))), piece, piece.position)
	if heard:
		sfx.call("hit_heard", at)


## The hit flash events (trigger 32) of an effect group (`events` empty) or of an actor's events with
## message 4: their [add colour, seconds, multiply colour, seconds] (cached by `key`).
func _flash_events(g: Object, key: String, events: Array) -> Array:
	if not hit_flash_events.has(key):
		var found := []
		var list: Array = events
		if key.ends_with(".efg"):
			list = (g.call("effect_group_info", key) as Dictionary).get("items", []) if bool(g.call("has", key)) else []
		for e: Dictionary in list:
			if int(e.get("trigger", -1)) == TRIGGER_HIT_FLASH and e.has("flash") \
					and (key.ends_with(".efg") or int(e.get("message", -1)) == MESSAGE_HIT):
				found.append(e["flash"])
		hit_flash_events[key] = found
	return hit_flash_events[key]


## A hit flash on a creature (and what it carries): full at once, then eased out by a smoothstep of
## the time left: added colour × s, multiplied colour × s + (1 - s), each over its own seconds. Drawn
## as an overlay pass (additive, then multiplicative) on its meshes; an overlay already there (the
## pointer's glow) returns after it.
func _hit_flash(piece: Node3D, flash: Array) -> void:
	var add: Color = flash[0]
	var add_time: float = flash[1]
	var mul: Color = flash[2]
	var mul_time: float = flash[3]
	var total := maxf(add_time, mul_time)
	if total <= 0.0:
		return
	var add_mat := StandardMaterial3D.new()
	add_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	add_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	add_mat.albedo_color = Color(0, 0, 0)
	var mul_mat := StandardMaterial3D.new()
	mul_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mul_mat.blend_mode = BaseMaterial3D.BLEND_MODE_MUL
	mul_mat.albedo_color = Color(1, 1, 1)
	add_mat.next_pass = mul_mat
	var before := {}
	for mi: Node in piece.find_children("*", "MeshInstance3D", true, false):
		before[mi] = (mi as MeshInstance3D).material_overlay
		(mi as MeshInstance3D).material_overlay = add_mat
	var shade := func(t: float) -> void:
		var sa := smoothstep(0.0, 1.0, clampf((add_time - t) / add_time, 0.0, 1.0)) if add_time > 0.0 else 0.0
		var sm := smoothstep(0.0, 1.0, clampf((mul_time - t) / mul_time, 0.0, 1.0)) if mul_time > 0.0 else 0.0
		add_mat.albedo_color = Color(add.r * sa, add.g * sa, add.b * sa)
		mul_mat.albedo_color = Color(mul.r * sm + 1.0 - sm, mul.g * sm + 1.0 - sm, mul.b * sm + 1.0 - sm)
	shade.call(0.0)
	var tween := piece.create_tween()
	tween.tween_method(shade, 0.0, total, total)
	tween.tween_callback(func() -> void:
		for mi: Variant in before:
			if is_instance_valid(mi) and (mi as MeshInstance3D).material_overlay == add_mat:
				(mi as MeshInstance3D).material_overlay = before[mi])


## Plays a creature's Get Hit once (it stops walking and turns to the hero). False when it has none.
func _flinch(g: Object, piece: Node3D) -> bool:
	return _act_once(g, piece, TAG_GET_HIT, false) >= 0.0


## Plays an anim tag once on a creature (turned to the hero when `turn`), cross-faded in over
## `blend` seconds; `hold` keeps its last pose. An animation shorter than the blend (a one-frame pose)
## is held that long, so the cross-fade is seen whole. Its length, or -1 when it has none.
## `falling`: a pose reached as a thing falls (gathering speed), not evenly.
func _act_once(g: Object, piece: Node3D, tag: int, hold: bool, blend := 0.05, turn := true, falling := false) -> float:
	var ani := _act_animation(g, piece, tag)
	var anim := _bound_animation(g, piece, piece.get_meta("app"), ani) if not ani.is_empty() else null
	if anim == null or anim.length < 0.0:
		return -1.0
	for w: Dictionary in wanderers:
		if w["piece"] == piece:
			w["path"] = PackedVector3Array()
			w["rest"] = 1.0 + randf()
	if turn:
		var d := walker.position - piece.position
		var s := piece.basis.x.length()
		_turn_to(piece, atan2(d.y, d.x))
	var player := _actor_player(piece)
	if not player.has_animation_library(&"act"):
		player.add_animation_library(&"act", AnimationLibrary.new())
		player.animation_finished.connect(_on_act_finished.bind(piece))
	var lib := player.get_animation_library(&"act")
	var key := StringName(("%s_0" % ani).validate_node_name())
	if anim.length < blend:  # a pose: reached from the pose shown now, over `blend` seconds
		key = StringName("pose_%x" % tag)
		piece.set_meta("posed", true)
		if lib.has_animation(key):
			lib.remove_animation(key)
		lib.add_animation(key, _from_current_pose(player, anim, blend, falling))
	elif not lib.has_animation(key):
		var once := anim.duplicate() as Animation
		once.loop_mode = Animation.LOOP_NONE
		lib.add_animation(key, once)
	piece.set_meta("acting", true)
	piece.set_meta("holds", hold)
	player.active = true
	if piece.get_meta("posed", false) and String(key).begins_with("pose_"):
		player.stop()  # a pose animation starts from the pose shown now by itself
		player.play(StringName("act/" + key))
	else:
		_play_blended(player, StringName("act/" + key), ACT_BLEND)
	_watch_looks(piece, ani)
	if piece != walker:  # (the hero's skills draw their own)
		_watch_sprays(g, piece, ani)
	return lib.get_animation(key).length


## When a creature's one-off animation (`length` seconds, just started by _act_once) hits: its first
## contact keyframe (_first_contact), else HIT_AT of it (ours).
func _contact_of(piece: Node3D, length: float) -> float:
	var player := _actor_player(piece)
	if player == null or player.current_animation_length <= 0.0:
		return maxf(length, 0.0) * HIT_AT
	return clampf(_first_contact(player), 0.0, maxf(length, 0.0))


## A creature's one-off animation's particles, each at its time at its hardpoint (the blacksmith's wife
## retching: the spray, the splatter and the steam as she starts, the burst that hides her turning as
## she ends). One of attach type 1 follows its hardpoint as the bone moves (her mouth as she bends
## over: the spray goes down before her) while its actor is shown (our reading of the type; d3sno names
## the field only). Each is in the world, not on the actor, so it outlives the one who made it (she is
## gone as her zombie comes), and is gone after ANIM_SPRAY_LASTS (ours).
const ATTACH_FOLLOWS := 1
const ANIM_SPRAY_LASTS := 4.0


## Where a hardpoint of an actor is now and how it is turned (world space): on its bone as the bone
## is posed (the wife's mouth as she bends over), else as the appearance puts it on the actor.
func _hardpoint_now(g: Object, piece: Node3D, app: String, hash: int) -> Transform3D:
	if app.is_empty():
		return Transform3D(piece.global_transform.basis.orthonormalized(), piece.global_position)
	var at := _hardpoint_position(g, app, hash)
	var hp: Dictionary = app_hardpoints[app].get(hash, {})
	var own := Transform3D(Basis(hp.get("rotation", Quaternion.IDENTITY) as Quaternion), at)
	var bone := int(hp.get("bone", -1))
	var skels := ModelLoader.find_all(piece, "Skeleton3D")
	var out := piece.global_transform * own
	if bone >= 0 and not skels.is_empty() and bone < (skels[0] as Skeleton3D).get_bone_count():
		var skel := skels[0] as Skeleton3D
		var on_bone := skel.get_bone_global_rest(bone).affine_inverse() * own
		out = skel.global_transform * skel.get_bone_global_pose(bone) * on_bone
	return Transform3D(out.basis.orthonormalized(), out.origin)


## Puts `node` on an actor's hardpoint so that it moves with it: on the hardpoint's bone, turned as the
## hardpoint is, when it has one (Tempest Rush's glowing staff in the monk's twirling hand), else where
## the appearance puts it on the actor.
func _mount_on_hardpoint(g: Object, piece: Node3D, app: String, hash: int, node: Node3D) -> void:
	var at := _hardpoint_position(g, app, hash) if not app.is_empty() else Vector3.ZERO
	var hp: Dictionary = app_hardpoints.get(app, {}).get(hash, {})
	var bone := int(hp.get("bone", -1))
	var skels := ModelLoader.find_all(piece, "Skeleton3D") if bone >= 0 else []
	if skels.is_empty() or bone >= (skels[0] as Skeleton3D).get_bone_count():
		node.position = at
		piece.add_child(node)
		return
	var skel := skels[0] as Skeleton3D
	var mount := BoneAttachment3D.new()
	mount.bone_idx = bone
	skel.add_child(mount)
	node.transform = skel.get_bone_global_rest(bone).affine_inverse() \
			* Transform3D(Basis(hp.get("rotation", Quaternion.IDENTITY) as Quaternion), at)
	mount.add_child(node)
	node.tree_exited.connect(mount.queue_free, CONNECT_ONE_SHOT)  # gone with what it holds


func _watch_sprays(g: Object, piece: Node3D, ani: String) -> void:
	var app := String(piece.get_meta("app", ""))
	for s: Array in _ani_looks(ani)[5]:
		var put := func() -> void:
			if not is_instance_valid(piece) or not piece.is_inside_tree() or not piece.visible:
				return
			var node := _particle_node(g, String(s[1]), 1.0)
			if node == null:
				return
			var at := _hardpoint_now(g, piece, app, int(s[2]))
			piece.get_parent().add_child(node)
			node.global_transform = at
			if node.get_script() == ParticleSystem:
				node.start()
				if int(s[3]) == ATTACH_FOLLOWS:
					node.follow = func() -> Variant:
						if not is_instance_valid(piece) or not piece.is_inside_tree() or not piece.visible:
							return null
						return _hardpoint_now(g, piece, app, int(s[2]))
			get_tree().create_timer(ANIM_SPRAY_LASTS).timeout.connect(func() -> void:
				if is_instance_valid(node):
					node.queue_free())
		if float(s[0]) <= 0.0:
			put.call()
		else:
			get_tree().create_timer(float(s[0])).timeout.connect(put)


## An animation from the bones' pose shown now (key at 0) to `pose`'s first frame (key at `length`),
## for the tracks of `pose` (a one-frame death, the dead pose).
func _from_current_pose(player: AnimationPlayer, pose: Animation, length: float, falling := false) -> Animation:
	var out := Animation.new()
	out.length = length
	out.set_meta("events", pose.get_meta("events", []))
	var base := player.get_node(player.root_node)
	for t in pose.get_track_count():
		var kind := pose.track_get_type(t)
		if kind not in [Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D, Animation.TYPE_SCALE_3D] \
				or pose.track_get_key_count(t) == 0:
			continue
		var path := pose.track_get_path(t)
		var skeleton := base.get_node_or_null(NodePath(String(path.get_concatenated_names()))) as Skeleton3D
		var bone := skeleton.find_bone(String(path.get_concatenated_subnames())) if skeleton != null else -1
		var end: Variant = pose.track_get_key_value(t, 0)
		var now: Variant = end
		if bone >= 0:
			now = skeleton.get_bone_pose_position(bone) if kind == Animation.TYPE_POSITION_3D \
					else skeleton.get_bone_pose_rotation(bone) if kind == Animation.TYPE_ROTATION_3D \
					else skeleton.get_bone_pose_scale(bone)
		var k := out.add_track(kind)
		out.track_set_path(k, path)
		out.track_insert_key(k, 0.0, now)
		if falling:  # under gravity: the way covered grows as the time squared
			for f: float in [0.25, 0.5, 0.7, 0.85]:
				var w := f * f
				var mid: Variant = (now as Quaternion).slerp(end, w) if kind == Animation.TYPE_ROTATION_3D \
						else (now as Vector3).lerp(end, w)
				out.track_insert_key(k, length * f, mid)
		out.track_insert_key(k, length, end)
	return out


## Holding the left button down in the view walks the hero
## toward the pointer and keeps following it while held, as action RPGs are played: the path is found
## again every HOLD_REPATH seconds. While the camera is free a drag pans it instead.
const HOLD_DELAY := 0.2    # seconds held before it counts as holding, not a click
const HOLD_REPATH := 0.15  # seconds between new paths to the pointer
var hold_time := 0.0
var hold_repath := 0.0


func _hold_to_walk(delta: float) -> void:
	if hero_dead or (script_view != null and script_view.call("scripted")):
		return
	if walker == null or walk_map == null or not camera.iso or not camera.following \
			or camera._drag != MOUSE_BUTTON_LEFT or get_viewport().gui_get_hovered_control() != null:
		hold_time = 0.0
		return
	hold_time += delta
	if hold_time < HOLD_DELAY:
		return
	hold_repath -= delta
	if hold_repath > 0.0:
		return
	hold_repath = HOLD_REPATH
	var p := _ground_under(get_viewport().get_mouse_position())
	if is_nan(p.x):
		return
	use_target = null
	way_target = {}
	var path := walk_map.find_path(walker.position, p)
	if path.size() > 0:
		path.remove_at(0)
	walk_path = path


## The walkable ground under a screen point, in game space (the walker's parent), or NAN when the ray
## runs along the ground.
func _ground_under(at: Vector2) -> Vector3:
	var to_game := (walker.get_parent() as Node3D).global_transform.affine_inverse()
	var origin := to_game * camera.project_ray_origin(at)
	var dir := (to_game.basis * camera.project_ray_normal(at)).normalized()
	if absf(dir.z) < 1e-4:
		return Vector3(NAN, NAN, NAN)
	var z := walker.position.z
	var p := origin
	for i in 4:
		p = origin + dir * ((z - origin.z) / dir.z)
		var h := walk_map.height_at(p)
		if is_nan(h):
			break
		z = h
	return p


const FACE_RATE := 10.0  # per second, of the remaining turn (the hero after the pointer)
# Smooth turns (ours): an actor told to face a way turns there at SMOOTH_TURN of the remaining turn a
# second (about a sixth of a second for most of a half turn), the hero and every other actor alike.
const SMOOTH_TURN := 14.0
var turn_targets := {}  # actor -> the yaw it turns to


func _turn_to(piece: Node3D, yaw: float) -> void:
	if piece != null and is_instance_valid(piece):
		turn_targets[piece] = yaw


func _step_turns(delta: float) -> void:
	for key: Variant in turn_targets.keys():  # untyped: a piece of a world left is freed
		if not is_instance_valid(key):
			turn_targets.erase(key)
			continue
		var piece := key as Node3D
		var want: float = turn_targets[piece]
		var yaw := atan2(piece.basis.x.y, piece.basis.x.x)
		var left := angle_difference(yaw, want)
		yaw = want if absf(left) < 0.005 else lerp_angle(yaw, want, 1.0 - exp(-delta * SMOOTH_TURN))
		piece.basis = Basis(Vector3(0, 0, 1), yaw).scaled(piece.basis.get_scale())
		if absf(left) < 0.005:
			turn_targets.erase(piece)


## Plays an animation with a cross-fade from the one shown (the same one again starts over).
const ACT_BLEND := 0.15
static func _play_blended(player: AnimationPlayer, key: StringName, blend: float) -> void:
	if player.current_animation == String(key):
		player.stop()
		player.play(key)
	else:
		player.play(key, blend)


## A standing hero turns, smoothly, toward the ground under the mouse pointer while the left or right
## button is held there (our own choice: a pointer only moved does not turn him). Not over the side
## panels, not while it uses something.
func _face_pointer(delta: float) -> void:
	if hero_dead:
		return
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and not Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		return
	if walker == null or walk_map == null or walker_player == null or not walk_path.is_empty() or use_target != null \
			or attack_target != null:
		return
	if String(walker_player.current_animation).begins_with("hero/"):
		return  # a swing or a cast keeps the direction it started in
	var mouse := get_viewport().get_mouse_position()
	if get_viewport().gui_get_hovered_control() != null:
		return
	var p := _ground_under(mouse)
	var d := p - walker.position
	if is_nan(p.x) or Vector2(d.x, d.y).length() < 1.0:
		return
	turn_targets.erase(walker)  # turning after the pointer itself
	walker.rotation.z = lerp_angle(walker.rotation.z, atan2(d.y, d.x), 1.0 - exp(-delta * FACE_RATE))


## The hero's own line when a game begins (Player_EnteredGame_Float, one per class): said at his
## first step in his first game only (heard, it is not said again).
const OPENING_LINE := "Conversation\\Player_EnteredGame_Float.cnv"
var opening_due := false


func _step_walker(delta: float) -> void:
	if _rolling():
		return  # the evade roll carries the hero (_evade)
	_face_pointer(delta)
	if attack_target != null:
		_step_attack()
	if walker == null or walk_path.is_empty():
		return
	if opening_due and talk != null and String(talk.get("current")).is_empty():
		opening_due = false
		var g := _native_game()
		if g != null and g.call("has", OPENING_LINE) and not _read_lore(OPENING_LINE):
			talk.call("say", OPENING_LINE, walker, player_choice, world_actors)
	if affix_powers != null and affix_powers.call("holds_hero"):  # Jailer, Frozen: it stands
		if walker_player != null and walker_player.current_animation == &"walk":
			walker_player.play(&"idle", BLEND_TIME)
		return
	if walker_player != null and walker_player.current_animation != &"walk":
		walker_player.play(&"walk", BLEND_TIME)
	var left := _move_speed(walker_player, WALK_SPEED) * delta * movement_scalar()
	var detoured := false
	if use_target != null and _in_act_reach(use_target):
		walk_path = PackedVector3Array()  # near enough: act from here
	while left > 0.0 and not walk_path.is_empty():
		var to := walk_path[0]
		var d := walker.position.distance_to(to)
		var next := to if d <= left else walker.position + (to - walker.position) / d * left
		if walker_player != null and Vector2(to.x - walker.position.x, to.y - walker.position.y).length() > 0.001:
			_turn_to(walker, atan2(to.y - walker.position.y, to.x - walker.position.x))  # the model's +x forward
		if _bumps(walker, walker.position, next):
			var way_round := _detour(walker, walk_path[walk_path.size() - 1]) if not detoured else PackedVector3Array()
			detoured = true
			if not way_round.is_empty():
				walk_path = way_round  # someone in the way: round them
				continue
			walk_path = PackedVector3Array()  # no way round: stop there
			_viewer_status("stopped: someone is in the way")
			break
		if d <= left:
			walker.position = to
			walk_path.remove_at(0)
			left -= d
		else:
			walker.position = next
			left = 0.0
		_move_body(walker)
		_squish_under_hero()
	if walk_path.is_empty() and walker_player != null:
		walker_player.play(&"idle", BLEND_TIME)
	if walk_path.is_empty() and use_target != null:
		_arrive_to_use()
	if walk_path.is_empty() and attack_target != null:
		_step_attack()


## Using an object: the first of these tags its anim set has plays on it, and holds its last pose
## (an object's chosen animation does); a click on it again closes it. Which tag means "use" is our
## own reading of the tag names (an opening chest or door, a falling log or a breaking barrel).
const USE_TAGS := ["Opening", "Open", "Death 1", "Death"]
const USE_REACH := 14.0  # game units from the hero to the object's place, to use it from there
const USE_STOP := 5.0    # the hero stops this far from the object's place (our own choice)
# The hero acts as soon as the thing is this near (ours): it takes an item, talks to someone or uses
# an object from there, without walking up to touch it; a thing already that near is used at once.
const TAKE_REACH := 7.0
const TALK_REACH := 13.0
const ACT_REACH := 9.0


func _act_reach(piece: Node3D) -> float:
	if piece.has_meta("loot"):
		return TAKE_REACH
	if _breakable(piece):
		return HIT_REACH * 0.8 + _thing_radius(piece)
	if _talker(piece):
		return TALK_REACH
	return ACT_REACH + _thing_radius(piece)


func _in_act_reach(piece: Node3D) -> bool:
	return piece != null and is_instance_valid(piece) and walker != null \
			and _flat_distance(walker.position, piece.position) <= minf(_act_reach(piece), USE_REACH + _thing_radius(piece))


static func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.y - b.y).length()
var use_target: Node3D = null


## The animation item an object plays when used, or {} for an actor that is not an object (a monster,
## a critter, a hero) or has none of USE_TAGS.
## A shrine, a pylon or a health well (shrines.gd): the hero walks up to it and uses it.
func _is_shrine(piece: Node3D) -> bool:
	return shrines != null and bool(shrines.call("is_shrine", piece))


func _use_item(piece: Node3D) -> Dictionary:
	var g := _native_game()
	if g == null or not piece.has_meta("actor"):
		return {}
	var actor: String = piece.get_meta("actor")
	var info: Dictionary = g.call("actor_info", actor)
	if int(info.get("type", 0)) in [ACTOR_MONSTER, ACTOR_CRITTER, ACTOR_PLAYER]:
		return {}
	var items := _native_anim_items(actor, info).filter(func(i: Dictionary) -> bool: return i["map"] == "default")
	for tag: String in USE_TAGS:
		for item: Dictionary in items:
			if String(item["tag"]).to_lower() == tag.to_lower():
				return item
	return {}


## Whether a placed actor is a living friendly creature the hero can talk to (townsfolk, vendors).
func _talker(piece: Node3D) -> bool:
	return piece.get_meta("creature", false) and not piece.get_meta("dead", false) and not _foe(piece) \
			and talk != null and talk.get("g") != null and not bool(_critter(piece)[0])  # (a critter: no one to talk to)


## Turns an actor to face a point (its own z turn, as the hero's).
func _face_actor_to(piece: Node3D, p: Vector3) -> void:
	var d := p - piece.position
	if Vector2(d.x, d.y).length() > 0.01:
		_turn_to(piece, atan2(d.y, d.x))


## The world's music and ambience start; the talk module gets the game, the text locale and its
## conversation index (built once, here, while the world is loading).
var world_sound_on := false  # the shown world's music started (the menus' music then waits)
func _start_world_sound(g: Object, w: Dictionary) -> void:
	_while_loading(func() -> void: audio.call("prepare_world", g, w), 0.96)
	audio.call("start_world", g, w)
	world_sound_on = true
	sfx.set("g", g)
	sfx.set("players", world_players)
	sfx.set("surface_at", surface_at)
	sfx.set("step_particles", _step_particle)
	# the sounds' falloff is measured from the hero (braki 62), not from the camera
	sfx.set("hero_at", func() -> Vector3:
		return walker.global_position if is_instance_valid(walker) else camera.global_position)
	talk.set("g", g)
	talk.set("locale", name_locale)
	talk.set("allowed", func(c: Dictionary, piece: Node3D) -> bool:
		return scripting.get("g") == null or bool(scripting.call("conversation_allowed", c, piece)))
	talk.set("npc_talk", func(piece: Node3D) -> Dictionary:
		return {} if scripting.get("g") == null else scripting.call("npc_talk", piece))
	_take_conversation_index(g)
	_while_loading(func() -> void: g.call("conversations_with", ""), 0.97)
	_loading_tick(0.98)
	if scripting.get("g") != g:
		quests.call("setup", g)
		scripting.call("setup", self, g, quests)
		quests.connect("step_completed", _quest_reward)
		quests.connect("step_entered", _quest_step_entered)
		quests.connect("bonus_completed", _bonus_reward)
		quests.connect("act_reached", func(act: int) -> void: _on_act_reached.call_deferred(act))
		quests.connect("act_end_due", _act_end_due)
		quests.connect("quest_done", _story_over)
		quests.connect("quest_done", _bounty_done)
		quests.connect("quest_done", _save_point_cleared)
	if journal != null:
		journal.call("setup", g, name_locale, quests)
		journal.set("talk_node", talk)
		# the console's button in the tips, as our key (the potion's, R1 in its texts)
		journal.set("icon_keys", {"r1": OS.get_keycode_string(key_of("potion"))})
		journal.set("listen", func(name: String) -> void:
			var cnv := String(journal.call("lore_conversation", name))
			if not cnv.is_empty() and walker != null:
				talk.call("say", cnv, walker, player_choice, world_actors))
	if quest_tracker != null:
		quest_tracker.set("g", g)
		quest_tracker.set("quests", quests)
		quest_tracker.set("locale", name_locale)
		quest_tracker.set("female", player_choice.to_lower().contains("female"))
		quest_tracker.set("shown", "")


# --- loot, experience and levels (loot.gd) --------------------------------------------------------

## The game's loot tables, read once per game folder.
func _read_loot(g: Object) -> void:
	if loot == null or loot.get("g") != g:
		loot = LootLib.new(g)
		loot.set("difficulty", difficulty)


## The hero's attributes and life at its level (`full`: life refilled), and the bar's level, experience
## and gold. Loot is read once per game folder.
func _hero_progress(g: Object, full: bool) -> void:
	if g == null:
		return
	_read_loot(g)
	_apply_passives()  # the passives (182) and item powers (185) when they changed: their stats count below
	if _bonus_game != g:  # the paragon and set tables, the account's paragon and cube files
		_bonus_game = g
		paragon.read_game(g)
		paragon.set("reset_gold", maxi(0, int(game_globals().get("paragon_reset_cost", 0))))
		paragon.load_file()
		set_bonuses.read_game(g, name_locale)
		legendary_powers.read_game(g, name_locale)
		cube_panel.call("load_file")
	# the account's paragon points count at any hero level (the game's paragon buff has no level test)
	_paragon_stats = paragon.stats(hero_hardcore(), paragon_class())
	hero_stats = loot.call("hero_stats", player_choice, hero_level, attribute_bonus(true))
	var cls: Dictionary = loot.call("hero_class", player_choice)
	# the class's caps: Crit_Percent_Cap (HeroData 0xB0) and Crit_Damage_Cap (0xA8)
	hero_stats["crit_cap"] = maxf(float(cls.get("crit_percent_cap", 1.0)), 0.0) if cls.has("crit_percent_cap") else 1.0
	hero_stats["crit_damage_cap"] = float(cls.get("crit_damage_cap", 0.0))
	loot.set("rift_best", int(current_hero.get("rift_best", 0)))  # primal ancients from its tier on
	loot.set("hardcore", hero_hardcore())  # hardcore-only legendaries
	# smart loot's Targeted_Legendary_Chance, kept with the hero (-1: none yet; _drop_treasure keeps it)
	loot.set("targeted_legendary", int(current_hero.get("targeted_legendary", -1)))
	loot.set("player", {"class": (loot.get("heroes") as Array).find(cls), "level": hero_level,
			"female": player_choice.to_lower().contains("female")})
	life_max = float(hero_stats.get("life", 100.0)) * (1.0 + float(gear_stats().get("life_percent", 0.0)))
	pickup_bonus = float(gear_stats().get("pickup_radius", 0.0))  # Gold_PickUp_Radius (_take_gold_near)
	if full:
		life = life_max
	life = minf(life, life_max)
	_show_progress()


func _show_progress() -> void:
	if loot == null:
		return
	var stats := "%s, level %d\nStrength %d\nDexterity %d\nIntelligence %d\nVitality %d\nLife %d\nDamage x%.2f (%s)" % [
			String(hero_stats.get("class", "")), hero_level, int(hero_stats.get("strength", 0)),
			int(hero_stats.get("dexterity", 0)), int(hero_stats.get("intelligence", 0)),
			int(hero_stats.get("vitality", 0)), int(life_max), _damage_scale(), String(hero_stats.get("primary", ""))]
	if inventory_panel != null:
		inventory_panel.call("refresh")
	if attributes_panel != null:
		attributes_panel.call("refresh")
	hud.call("set_progress", hero_level, hero_xp, int(loot.call("level_xp", hero_level)), gold, stats)


## The hero's damage scale: one plus its primary attribute / 100 (loot.gd, our reading).
func _damage_scale() -> float:
	return 1.0 + float(hero_stats.get(String(hero_stats.get("primary", "")), 0)) / 100.0


func _difficulty_row() -> Dictionary:
	if in_greater_rift():  # a greater rift's tier stands for the difficulty
		return rift_tiers[int(rift["tier"]) - 1]
	return handicaps[difficulty] if difficulty >= 0 and difficulty < handicaps.size() else {}


## A foe the hero killed: its experience (with the difficulty's bonus), levels gained, and its loot
## falling DROP_DELAY seconds later.
func _reward(g: Object, piece: Node3D) -> void:
	if piece.get_meta("illusion", false):
		return  # an Illusionist's copy gives nothing
	if loot == null:
		_hero_progress(g, false)
	if loot == null:
		return
	loot.call("note_kill")  # a kill that gives experience: the legendary pity time runs (loot.gd)
	var rank := _rank(piece)
	var xp := _kill_xp(piece, rank) if not hero_dead else 0  # a dead hero gets none (its loot still falls)
	if not hero_dead:
		_massacre_kill(g)  # the kill streak
	if xp > 0:
		_gain_xp(g, xp)
	var gem_xp := int(_gem("killed", [piece], 0))  # Gem of Ease's experience
	if gem_xp > 0:
		_gain_xp(g, gem_xp)
	if shrines != null:
		shrines.call("killed", piece)  # Hoarder
	_health_drop(g, piece, rank)
	var mon := String((g.call("actor_info", String(piece.get_meta("actor", ""))) as Dictionary).get("monster", ""))
	var m: Dictionary = g.call("monster_info", mon) if not mon.is_empty() and g.call("has", mon) else {}
	var treasure: Array = m.get("treasure", [])
	# the treasure class: a rare's, a champion's (its light one while others of its pack live), the
	# normal one for the rest (a rare's minion, a unique, a boss)
	var which := int(ElitesLib.TREASURE.get(rank, 1))
	if rank == ElitesLib.CHAMPION and not _last_champion(piece):
		which = ElitesLib.TREASURE_CHAMPION_LIGHT
	# a story boss's first kill on this difficulty, in story mode: its First Kill treasure instead
	# (kept with the hero as "<monster>@<difficulty>"; an older hero's plain entries say no difficulty
	# and are not counted: ours)
	if not adventure_mode and _first_kill_boss(mon) and not treasure.is_empty() and not String(treasure[0]).is_empty():
		var firsts: Dictionary = current_hero.get("first_kills", {})
		var key := "%s@%d" % [mon, difficulty]
		if not firsts.has(key):
			firsts[key] = true
			current_hero["first_kills"] = firsts
			which = 0
			if not current_hero.is_empty():
				_save_hero()
	if rank in [ElitesLib.BOSS, ElitesLib.UNIQUE]:
		_viewer_status("%s: killed" % _creature_name(piece))
	if rank in [ElitesLib.BOSS, ElitesLib.UNIQUE, ElitesLib.CHAMPION, ElitesLib.RARE] and audio != null:
		audio.call("play_sound", ELITE_KILLED)  # the game's sound for an elite killed
	if treasure.size() <= which or String(treasure[which]).is_empty():
		which = 1
	if treasure.size() < 2 or String(treasure[which]).is_empty():
		return
	var no_drop := float(_monster_spawns(g, String(piece.get_meta("actor", ""))).get("no_drop_scale", 1.0))
	_drop_treasure(g, String(treasure[which]), piece.position, no_drop,
			not (rank in [ElitesLib.CHAMPION, ElitesLib.RARE, ElitesLib.UNIQUE, ElitesLib.BOSS]))


## The story bosses whose first kill drops their monster file's First Kill treasure class (the game's
## list: the Skeleton King, the Butcher, Belial, Azmodan, Diablo, the Wretched Queen, the Spider Queen,
## Maghda, Zoltun Kulle, Gluttony, the Siegebreaker, Cydaea, Despair, Izual, the Unburied, Malthael,
## Greed, Adria, Urzael), as words in their monster files' names (ours: the names read as the files').
const FIRST_KILL_BOSSES := ["skeletonking", "butcher", "belial", "azmodan", "diablo", "wretchedqueen",
		"spiderqueen", "maghda", "zoltunkulle", "gluttony", "siegebreaker", "mistressofpain", "cydaea",
		"despair", "izual", "unburied", "malthael", "greed", "adria", "urzael"]


func _first_kill_boss(mon: String) -> bool:
	var name := mon.get_file().get_basename().to_lower()
	return FIRST_KILL_BOSSES.any(func(w: String) -> bool: return name.contains(w))


## The experience a kill gives the hero, in the game's order: the monster level table's experience at
## the monster's level times its monster file's Experience modifier (none at all when that is 0 or
## less: Grants_No_XP), x3 a champion, x5 a rare; a monster above the hero's level brought down to one
## of the hero's level (the table's experience at the hero's over at the monster's); times the level
## difference's factor; plus the gear's experience per kill (Experience_Bonus) unless the monster is
## more than 5 levels below; times 1 + the experience table's gear scalar at the hero's level times
## the gear's experience bonus, and 1 + the difficulty's experience bonus (in a greater rift the tier's
## instead); at least 1. Ours: the Enlightened shrine's bonus as one more factor (which attribute its
## buff raises is not read).
const XP_ABOVE := [1.0, 1.15, 1.2, 1.25]  # the monster 0, 1, 2, 3 or more levels above the hero
const XP_BELOW := [1.0, 0.9, 0.8, 0.7, 0.6, 0.45, 0.3, 0.15, 0.05, 0.02, 0.0]  # 0 to 10 or more below


func _kill_xp(piece: Node3D, rank: String) -> int:
	_foe(piece)  # the monster's numbers, read once
	var spec: Array = monster_specs.get(String(piece.get_meta("actor", "")), [])
	var worth := float(spec[6]) if spec.size() > 6 else 1.0
	if worth <= 0.0 or loot == null:
		return 0
	var v := monster_level()
	var p := hero_level
	var at_v := float(loot.call("monster_xp_at", v))
	var xp := at_v * worth * float((ElitesLib.SCALES.get(rank, [1.0, 1.0]) as Array)[1])
	if v > p and at_v > 0.0:
		xp *= float(loot.call("monster_xp_at", p)) / at_v
	var d := v - p
	xp *= float(XP_ABOVE[mini(d, XP_ABOVE.size() - 1)]) if d >= 0 else float(XP_BELOW[mini(-d, XP_BELOW.size() - 1)])
	var gear := gear_stats()
	if d >= -5:
		xp += float(gear.get("xp_flat", 0.0))
	xp *= 1.0 + float(loot.call("gear_xp_scalar", p)) * float(gear.get("xp_bonus", 0.0))
	xp *= 1.0 + maxf(float(_difficulty_row().get("xp_bonus", 0.0)), 0.0)
	xp *= 1.0 + (float(shrines.call("xp_bonus")) if shrines != null else 0.0)  # Enlightened
	return maxi(1, int(xp))


## The game's level-up effect groups (player_levelUp_<n>): the one with the highest n at or below the
## level reached is played on the hero (which level each is for is ours). Its explosion (g_levelUp.xpl)
## is a blast: the foes within its radius, when it goes off, take LEVEL_UP_BLOW of the hero's blow
## (ours; the push is the explosion's).
const LEVEL_UP_BLOW := 3.0
const LEVEL_UP_REACH := 20.0  # when the explosion gives no radius (game units)
const LEVEL_UP_GROUPS := [[80, "player_levelUp_80"], [50, "player_levelUp_50"], [20, "player_levelUp_20"],
		[10, "player_levelUp_10"], [5, "player_levelUp_05"], [0, "player_levelUp_0"]]


func _level_up_effect() -> void:
	if effect_groups == null or walker == null or not is_instance_valid(walker):
		return
	for pair: Array in LEVEL_UP_GROUPS:
		var file := String(effect_groups.call("file_of", pair[1]))
		if hero_level >= int(pair[0]) and not file.is_empty():
			effect_groups.call("play", pair[1], walker, walker.position)
			var wait := 0.0
			var reach := LEVEL_UP_REACH
			var g := _native_game()
			for item: Dictionary in ((effect_groups.get("infos") as Dictionary).get(file, {}) as Dictionary).get("items", []):
				if String(item.get("file", "")).ends_with(".xpl"):
					wait = float(item.get("delay", 0.0))
					var xpl := String(item["file"])
					if not explosion_infos.has(xpl) and g != null:
						explosion_infos[xpl] = g.call("explosion_info", xpl)
					var r := float((explosion_infos.get(xpl, {}) as Dictionary).get("radius", 0.0))
					reach = r if r > 0.0 else LEVEL_UP_REACH
			get_tree().create_timer(maxf(wait, 0.01)).timeout.connect(_level_up_blast.bind(reach))
			return


## The level-up blast: the foes within `reach` of the hero take LEVEL_UP_BLOW of its blow.
func _level_up_blast(reach: float) -> void:
	if walker == null or not is_instance_valid(walker):
		return
	var damage := _weapon_hit() * LEVEL_UP_BLOW * _damage_scale()
	for piece: Node3D in world_actors.duplicate():  # a foe dying leaves the list
		if not is_instance_valid(piece) or not _foe(piece) or not piece.visible:
			continue
		var d := piece.position - walker.position
		if Vector2(d.x, d.y).length() <= reach * maxf(1.0, piece.basis.x.length()):
			hurt_foe(piece, damage, true)


## Experience gained: levels reached, the hero's new attributes, the level-up line and effect; past
## the top level, what is left of it goes on into paragon levels.
func _gain_xp(g: Object, amount: int) -> void:
	if loot != null and hero_level >= top_level():  # past the top level: paragon levels (paragon.gd)
		var up := int(paragon.gain(hero_hardcore(), amount))
		if up > 0:
			_status("%s %d" % [_paragon_word(), paragon.level(hero_hardcore())])
			_level_up_effect()
			paragon_changed()
		_show_progress()
		return
	hero_xp += amount
	var gained := 0
	while hero_level < top_level() and int(loot.call("level_xp", hero_level)) > 0 and hero_xp >= int(loot.call("level_xp", hero_level)):
		hero_xp -= int(loot.call("level_xp", hero_level))
		hero_level += 1
		gained += 1
	if hero_level >= top_level() and hero_xp > 0:  # the rest of the grant goes on into paragon levels
		var rest := hero_xp
		hero_xp = 0
		if int(paragon.gain(hero_hardcore(), rest)) > 0:
			_status("%s %d" % [_paragon_word(), paragon.level(hero_hardcore())])
			paragon_changed()
	if gained > 0:
		# the game's level-up: the attributes of the rows reached, every skill's cooldown reset, the
		# effect (alive only), the new skills; then, alive, life and resource refilled
		_hero_progress(g, not hero_dead)
		skill_ready.clear()
		_unlock_skills(hero_level - gained)
		_viewer_status("level %d: %s" % [hero_level, ", ".join(["strength %d" % int(hero_stats.get("strength", 0)),
				"dexterity %d" % int(hero_stats.get("dexterity", 0)), "intelligence %d" % int(hero_stats.get("intelligence", 0)),
				"vitality %d" % int(hero_stats.get("vitality", 0)), "life %d" % int(life_max)])])
		_hero_line("D_Hero_LevelUp_")
		if not hero_dead:
			_level_up_effect()
			resource = _resource_top()
		_gem("leveled", [], null)
		if attributes_panel != null:
			attributes_panel.call("refresh")
	else:
		_show_progress()


## A treasure class rolled (with the hero's gold find) and dropped around `at` DROP_DELAY later.
## `no_drop`: the monster file's no-drop scale (loot.gd roll); `trash`: a kill that is no elite, unique
## or boss, whose white, blue and yellow wearables may turn to gold (_trash_gold). Every gold pile is
## then times the globals' gold reduction scalar (when below 1), one of 0 left out.
func _drop_treasure(g: Object, tc: String, at: Vector3, no_drop := 1.0, trash := false) -> void:
	var hard := _difficulty_row()
	# Magic_Find_Total: the difficulty's (a greater rift's tier's) plus gear and paragon at most 3.0
	loot.set("magic_find", float(hard.get("magic_find", 0.0)) + minf(float(gear_stats().get("magic_find", 0.0)), 3.0))
	# the legendary entries' factors: x2 in any rift; a greater rift's tier bonus (loot.gd legendary_scale)
	loot.set("in_rift", not rift.is_empty() and String(current_hero.get("world", "")) == String(rift.get("world", "")))
	loot.set("rift_legendary_bonus", float(hard.get("legendary_bonus", 0.0)) if in_greater_rift() else -1.0)
	loot.set("rift_ancient_chance", float(hard.get("ancient_chance", 0.0)) if in_greater_rift() else -1.0)
	# Gold_Find_Total: ((1 + the gear's and paragon's + Fortune's) x (1 + the difficulty's)) - 1; in a
	# greater rift its tier's added instead
	var own_find := float(gear_stats().get("gold_find", 0.0)) + (float(shrines.call("gold_find")) if shrines != null else 0.0)
	var find: float = own_find + float(hard.get("gold_find", 0.0)) if in_greater_rift() \
			else (1.0 + own_find) * (1.0 + float(hard.get("gold_find", 0.0))) - 1.0
	var found: Array = loot.call("roll", tc, monster_level(), find, no_drop)
	if not current_hero.is_empty() and int(loot.get("targeted_legendary")) >= 0:  # smart loot's chance, saved
		current_hero["targeted_legendary"] = int(loot.get("targeted_legendary"))
	for d: Dictionary in found:  # a wearable item's quality and affixes rolled (loot.gd enchant)
		if d.has("item"):
			d["item"] = loot.call("enchant", d["item"], monster_level(), int(d.get("quality_class", -1)))
			if int(d["item"].get("quality", 0)) == 3:  # a legendary falls unidentified
				d["item"] = (d["item"] as Dictionary).duplicate()
				d["item"]["unidentified"] = 1
			var worth := _trash_gold(d["item"]) if trash else 0
			if worth > 0:
				d.erase("item")
				d["gold"] = worth
	var gold_scalar := float(game_globals().get("gold_reduction_scalar", 1.0))
	for d: Dictionary in found:
		if d.has("gold") and gold_scalar > 0.0 and gold_scalar < 1.0:
			d["gold"] = int(round(int(d["gold"]) * gold_scalar))
	found = found.filter(func(d: Dictionary) -> bool: return not d.has("gold") or int(d["gold"]) > 0)
	get_tree().create_timer(DROP_DELAY).timeout.connect(func() -> void:
		for d: Dictionary in found:
			_drop(g, d, at))


## Trash to gold: a white, magic or rare wearable from a kill that is no elite (not legendary, not
## flagged CannotBeSold, item flag 6) turns into a gold pile worth its Cost, at the globals' chance for
## the difficulty and its quality (white 0: the grey-to-gold chance); 0 when it stays an item. Ours:
## wearables stand for the game's list (not a gem, potion, utility, crafting material, plan or ornament).
const ITEM_CANNOT_BE_SOLD := 1 << 6


func _trash_gold(item: Dictionary) -> int:
	if loot == null or LootLib.is_legendary(item) or not loot.call("wearable", item) \
			or int(item.get("flags", 0)) & ITEM_CANNOT_BE_SOLD:
		return 0
	var params := _tuning_params()
	var quality := clampi(int(item.get("quality", 0)), 0, 2)
	var chance := float(params.get(["trash_white", "trash_magic", "trash_rare"][quality], 0.0))
	if quality == 0 and chance <= 0.0:
		chance = float(game_globals().get("grey_to_gold_chance", 0.0))
	return maxi(0, int(item.get("cost", 0))) if randf() < chance else 0


## The class's own line (`stem` + class + M/F: D_Hero_LevelUp_BarbM), when the game has it.
func _hero_line(stem: String) -> void:
	var cls := int((loot.get("player") as Dictionary).get("class", -1))
	if cls < 0 or sfx == null or walker == null:
		return
	var sound := "Sound" + char(92) + stem + String(TalkLib.CLASSES[cls]) + \
			("F" if player_choice.to_lower().contains("female") else "M") + ".snd"
	if _native_game().call("has", sound):
		sfx.call("play_at", sound, walker.global_position)


## An item row's name in the viewer's locale (Items.stl, without its leading grammar tag), else its
## row name.
var item_names := {}
func _item_name(it: Dictionary) -> String:
	var g := _native_game()
	if item_names.is_empty() and g != null:
		var list := "StringList" + char(92) + "Items.stl|" + name_locale
		if not g.call("has", list):
			list = "StringList" + char(92) + "Items.stl|" + NAME_LOCALE
		item_names = g.call("string_list", list) if g.call("has", list) else {"": ""}
	var key: int = ClassDB.class_call_static("D3Game", "hash33", String(it.get("mystery", it["name"])))
	if it.has("mystery") and not item_names.has(key):
		return _type_name(it)  # Kadala's mystery item: its type
	var text := String(item_names.get(key, it["name"]))
	if text.begins_with("[") and text.contains("]"):
		text = text.substr(text.find("]") + 1)
	if LegendaryGemsLib.is_legendary_gem(it) and legendary_gems != null:  # its rank (kept by the hero)
		text += " (%d)" % int(legendary_gems.call("rank_of", it))
	# some languages' lists keep a name in lower case (plPL "szeroki topór"): the first letter raised,
	# as names are shown
	return text.left(1).to_upper() + text.substr(1) if not text.is_empty() else text


## The item's type in the game's words (StringList\ItemTypeNames.stl by the type's name, or by its
## nearest parent type's, the grammar tag in front dropped and the first letter raised), else the
## type's own name.
var type_names := {}


func _type_name(item: Dictionary) -> String:
	var g := _native_game()
	if type_names.is_empty() and g != null:
		var list := "StringList" + char(92) + "ItemTypeNames.stl|" + name_locale
		if not g.call("has", list):
			list = "StringList" + char(92) + "ItemTypeNames.stl|" + NAME_LOCALE
		type_names = g.call("string_list", list) if g.call("has", list) else {"": ""}
	var own := String(_item_type(item).get("name", ""))
	var types: Dictionary = loot.get("item_types") if loot != null else {}
	for t: int in (loot.call("type_chain", int(item.get("type", -1))) if loot != null else []):
		var key: int = ClassDB.class_call_static("D3Game", "hash33", String((types[t] as Dictionary)["name"]))
		if type_names.has(key):
			var text := String(type_names[key])
			if text.begins_with("[") and text.contains("]"):
				text = text.substr(text.find("]") + 1)
			return text.left(1).to_upper() + text.substr(1)
	return own


## A drop lying near `at` (0.5 to `spread` away; 0: at it): the item's (or gold's) actor, with its
## name over it.
func _drop(g: Object, d: Dictionary, at: Vector3, spread := DROP_SPREAD) -> void:
	if walker == null or not is_instance_valid(walker):
		return
	var it: Dictionary = d.get("item", {})
	var actor := String(it.get("actor", ""))
	var name := ""
	if d.has("gold"):
		var pile: Array = (loot.get("items") as Array).filter(func(r: Dictionary) -> bool: return String(r["name"]) == ("Gold3" if int(d["gold"]) < 20 else "Gold4"))
		actor = String(pile[0]["actor"]) if not pile.is_empty() else ""
		name = "%d %s" % [int(d["gold"]), _item_name({"name": "Gold1"})]
	elif d.has("shards"):
		name = "%d %s" % [int(d["shards"]), _item_name(it)]
	else:
		name = _item_name(it)
	var info: Dictionary = g.call("actor_info", actor) if not actor.is_empty() and g.call("has", actor) else {}
	var app := String(info.get("appearance", ""))
	var piece := _world_piece(g, app, info.get("looks", []), actor) if not app.is_empty() and g.call("has", app) else null
	if piece == null:
		piece = Node3D.new()
		var box := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(0.6, 0.6, 0.3)
		box.mesh = mesh
		piece.add_child(box)
	var turn := randf() * TAU
	var spot := at + Vector3(cos(turn), sin(turn), 0.0) * (randf_range(0.5, spread) if spread > 0.0 else 0.0)
	var z := at.z
	if walk_map != null and not walk_map.is_empty():  # on open ground the hero can walk to
		var hero_cell: Vector2i = walk_map.nearest_walkable(walker.position)
		var area := int(walk_map.component.get(hero_cell, -1))
		var cell: Vector2i = walk_map.cell_of(spot)
		if not walk_map.is_open(cell) or int(walk_map.component.get(cell, -2)) != area:
			spot = walk_map.centre_of(walk_map.nearest_walkable(spot, 40, area))
		z = walk_map.height_at(spot)
		if is_nan(z):
			z = at.z
	piece.position = Vector3(spot.x, spot.y, z)
	piece.rotation.z = randf() * TAU
	piece.name = "Drop"
	piece.set_meta("actor", actor)
	piece.set_meta("app", app)
	piece.set_meta("loot", d)
	piece.set_meta("loot_name", name)
	var label := Label3D.new()
	label.text = name
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.fixed_size = true
	label.pixel_size = 0.0008  # about as small as the game's names on the ground (ours)
	label.font_size = DROP_NAME_SIZE
	label.outline_size = 6
	if journal != null:  # the game's own font (SansSerif, its tooltips' text)
		var font: FontFile = journal.get("fonts").call("font", g, "SansSerif", float(DROP_NAME_SIZE))
		if font != null:
			label.font = font
	label.modulate = Color(0.95, 0.85, 0.4) if d.has("gold") else quality_colour(it)
	label.position = Vector3(0, 0, DROP_NAME_HEIGHT)
	# where it shows is laid out on the screen with the other names (_layout_drop_names)
	label.name = "Label"
	label.visible = bool(_setting("item_labels", true)) and not d.has("globe")  # a globe has no name shown
	piece.add_child(label)
	walker.get_parent().add_child(piece)
	world_actors.append(piece)
	drops.append(piece)
	if d.has("globe") and effect_groups != null:  # its red ball: the actor's effect group (its heart is not drawn)
		piece.set_meta("globe_fx", effect_groups.call("play", GLOBE_EFFECT, piece, piece.position))
		_globe_orb(g, piece, app)
	_fly_drop(piece, at)


## The names of the drops on the ground, laid out on the screen so none covers another (ours: the game
## sorts its names into a column too): from the lowest up, a name that would cover one already placed
## goes up above it. A name's offset is in its own pixels, so the layout holds at any zoom until the
## next one, DROP_NAME_EVERY seconds later.
var drop_layout_left := 0.0


func _layout_drop_names() -> void:
	if camera == null or drops.is_empty():
		return
	var names: Array = []
	for piece: Variant in drops:
		if not is_instance_valid(piece) or not (piece as Node3D).is_inside_tree():
			continue
		var label := (piece as Node3D).get_node_or_null("Label") as Label3D
		if label == null or not label.is_visible_in_tree() or camera.is_position_behind(label.global_position):
			continue
		var k := _label_pixels(label)
		var font: Font = label.font if label.font != null else ThemeDB.fallback_font
		var wide := font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.font_size).x * k
		names.append([label, camera.unproject_position(label.global_position), wide, k])
	names.sort_custom(func(a: Array, b: Array) -> bool: return (a[1] as Vector2).y > (b[1] as Vector2).y)
	var placed: Array = []  # [left, right, y, line height]
	for n: Array in names:
		var at: Vector2 = n[1]
		var half: float = float(n[2]) * 0.5
		var line: float = DROP_NAME_STEP * float(n[3])
		var y := at.y
		var moved := true
		var guard := 0
		while moved and guard < 64:
			moved = false
			guard += 1
			for r: Array in placed:
				if at.x - half < float(r[1]) and at.x + half > float(r[0]) and absf(y - float(r[2])) < minf(line, float(r[3])):
					y = float(r[2]) - minf(line, float(r[3]))
					moved = true
		placed.append([at.x - half, at.x + half, y, line])
		(n[0] as Label3D).offset = Vector2(0, (at.y - y) / float(n[3]))


## Screen pixels for one of a fixed-size label's own pixels (its pixel size at the camera's scale).
func _label_pixels(label: Label3D) -> float:
	var high := get_viewport().get_visible_rect().size.y
	if camera.projection == Camera3D.PROJECTION_ORTHOGONAL:
		return label.pixel_size * high / maxf(camera.size, 0.001)
	return label.pixel_size * high / (2.0 * tan(deg_to_rad(camera.fov) * 0.5))


## A drop flies from where it fell from (a lectern's top, a rack, a foe) in an arc to its place on the
## ground, turning as it goes, then lies there to be taken (the game's loot "flippy"; the arc, its
## height and time are ours). Its name shows once it lands.
const DROP_FLY_TIME := 0.55
const DROP_FLY_HEIGHT := 6.0
const DROP_FROM_HEIGHT := 3.0
func _fly_drop(piece: Node3D, from: Vector3) -> void:
	var land := piece.position
	var start := Vector3(from.x, from.y, maxf(from.z, land.z) + DROP_FROM_HEIGHT)
	var spin := piece.rotation.z
	var label := piece.get_node_or_null("Label") as Node3D
	var shown := label != null and label.visible
	if label != null:
		label.visible = false
	piece.position = start
	var fly := create_tween()
	fly.tween_method(func(t: float) -> void:
		if not is_instance_valid(piece):
			return
		var p := start.lerp(land, t)
		p.z += DROP_FLY_HEIGHT * 4.0 * t * (1.0 - t)
		piece.position = p
		piece.rotation = Vector3(TAU * (1.0 - t), 0.0, spin), 0.0, 1.0, DROP_FLY_TIME)
	fly.tween_callback(func() -> void:
		if is_instance_valid(piece):
			piece.position = land
			piece.rotation = Vector3(0, 0, spin)
			if label != null and shown:
				label.visible = true
			if sfx != null:
				sfx.call("play_at", "Sound" + char(92) + "INV_Gold.snd" if (piece.get_meta("loot") as Dictionary).has("gold") else "", piece.global_position))


## Auto pickup: what is walked over is taken (_auto_pick) within the globals' base gold pickup radius
## (GOLD_REACH when not read) plus the gear's Gold_PickUp_Radius. A pickup that fails (a full bag, a
## currency at its limit) says so once, until the hero has gone out of reach of it. Ours: no pickup
## along a dash's path, no pets taking gold, no glyph ignoring the bonus radius.
var pickup_bonus := 0.0  # the gear's Gold_PickUp_Radius (_hero_progress)


func _take_gold_near() -> void:
	if walker == null or hero_dead or drops.is_empty():
		return
	var reach := global_value("base_gold_pickup_radius", GOLD_REACH) + pickup_bonus
	for piece: Node3D in drops.duplicate():
		if not is_instance_valid(piece):
			continue
		var d: Dictionary = piece.get_meta("loot")
		if not (_auto_pick(d) or (d.has("power_globe") and not hero_is_ghost())):
			continue
		if _flat_distance(piece.position, walker.position) < reach:
			_take(piece, true)
		elif piece.has_meta("pick_failed"):
			piece.remove_meta("pick_failed")


## Whether walking over a drop takes it: gold, a health globe, a currency item whose CurrencyConversions
## row has its auto pickup flag (Blood Shards too when the table is not read), a health potion that is
## not legendary; never one the hero dropped from its bag (No_AutoPickup: "no_auto").
func _auto_pick(d: Dictionary) -> bool:
	if d.get("no_auto", false):
		return false
	if d.has("gold") or d.has("globe"):
		return true
	var it: Dictionary = d.get("item", {})
	if it.is_empty() or loot == null:
		return false
	var currency := int(loot.call("currency_pickup", int(it.get("gbid", -1))))
	if currency >= 0:
		return currency == 1
	if d.has("shards"):
		return true
	return _item_type_named(it, "HealthPotion") and not LootLib.is_legendary(it)


## Vacuum pickup: an item whose Items row has VacuumPickup 1 (the same row) or 2 (any gem), taken by
## hand, takes the items of that kind lying within the globals' vacuum pickup radius (VACUUM_REACH
## when not read) of it too. Ours: no effects on the hero or the pulled items.
const VACUUM_REACH := 40.0


func _vacuum(item: Dictionary, at: Vector3, taken: Node3D) -> void:
	if loot == null:
		return
	loot.call("_read_item_extras")
	var kind := int(((loot.get("by_gbid") as Dictionary).get(int(item.get("gbid", -1)), {}) as Dictionary).get("vacuum", 0))
	if kind != 1 and kind != 2:
		return
	var reach := global_value("vacuum_pickup_radius", VACUUM_REACH)
	for piece: Node3D in drops.duplicate():
		if not is_instance_valid(piece) or piece == taken or _flat_distance(piece.position, at) > reach:
			continue
		var d: Dictionary = piece.get_meta("loot")
		var other: Dictionary = d.get("item", {})
		if other.is_empty() or d.has("gold") or d.has("globe") or d.has("shards") or d.has("lore"):
			continue
		var pulled := int(other.get("gbid", -1)) == int(item.get("gbid", -2)) if kind == 1 else bool(loot.call("is_gem", other))
		if pulled:
			_take(piece, true)


## A health globe (the game's HealthGlobe1 item and its HealthGlobe actor) falling near a foe that
## died, DROP_DELAY later (_health_drop); walked over, it heals GLOBE_HEAL of the hero's life. The
## healing is ours, and GLOBE_CHANCE and GLOBE_DISTANCE when the globals are not read.
const GLOBE_CHANCE := 0.12
const GLOBE_DISTANCE := 2.0
const GLOBE_CROWD := 3        # no globe falls where this many lie within GLOBE_CROWD_REACH
const GLOBE_CROWD_REACH := 20.0
const GLOBE_HEAL := 0.2
const GLOBE_EFFECT := "HealthBall"  # the effect group HealthGlobe's events play (group 14, handle 18852)
## The ball itself: HealthBall's first particle system (glyphOfHealing_healthOrb) emits this actor (a
## particle system of kind 1, which particle_system.gd does not draw), at hardpoint ORB_HARDPOINT.
const GLOBE_ORB := "Actor\\GlyphOfHealing_main.acr"
const ORB_HARDPOINT := 757125148


## The globe's ball put on it: one copy of the emitted actor, standing at the hardpoint, its standing
## animation played (ours: the system's own emission is not read).
func _globe_orb(g: Object, piece: Node3D, app: String) -> void:
	var info: Dictionary = g.call("actor_info", GLOBE_ORB) if g.call("has", GLOBE_ORB) else {}
	var orb_app := String(info.get("appearance", ""))
	if orb_app.is_empty() or not g.call("has", orb_app):
		return
	var orb := _world_piece(g, orb_app, info.get("looks", []), GLOBE_ORB)
	if orb == null:
		return
	orb.position = _hardpoint_position(g, app, ORB_HARDPOINT)  # solid, not as added light (ours)
	orb.name = "Orb"
	piece.add_child(orb)
	var ani := _tagged_animation(info, STANDING_TAGS)
	if ani.is_empty() and not (info.get("animations", []) as Array).is_empty():
		ani = String(info["animations"][0]["name"])
	if _play_world_animation(g, orb, orb_app, ani):
		world_players.pop_back()  # its own: freed with the globe
var globe_row := {}


## A kill's health globe, as the game drops one: the monster file's health drop record for its rarity
## (normal, champion, rare, minion; a unique's and a boss's the normal one): style 0 none, style 6 none
## while others of its elite pack live (a monster with no pack: as on death, ours), the other styles as
## on death. Only one globe per power use (blow_cast). The chance: the globals' base chance, at least
## the spender one for a blow that costs and the special one for any but a normal monster (the
## overkill chance not used), plus the gear's Health_Globe_Bonus_Chance, times 1 + its
## Health_Globe_Bonus_Mult_Chance. The record's item falls (none when its chance is about 0 or it has
## no item; a monster file not read: HealthGlobe1, ours).
func _health_drop(g: Object, piece: Node3D, rank: String) -> void:
	if globe_cast == blow_cast:
		return
	var records: Array = _monster_spawns(g, String(piece.get_meta("actor", ""))).get("health_drops", [])
	var row := {}
	if records.size() == 4:
		var slot := {ElitesLib.CHAMPION: 1, ElitesLib.RARE: 2, ElitesLib.MINION: 3}.get(rank, 0) as int
		var rec: Dictionary = records[slot]
		var style := int(rec["style"])
		if style == 0 or float(rec["chance"]) < 0.0001 or loot == null:
			return
		if style == 6 and piece.has_meta("pack") and not _pack_of(piece).is_empty():
			return
		row = (loot.get("by_gbid") as Dictionary).get(int(rec["item"]), {})
		if row.is_empty():
			return
	var chance := global_value("base_globe_drop_chance", GLOBE_CHANCE)
	if blow_spends:
		chance = maxf(chance, global_value("spender_globe_drop_chance", 0.0))
	if not rank.is_empty():
		chance = maxf(chance, global_value("special_monster_globe_drop_chance", 0.0))
	var gear := gear_stats()
	chance = (chance + float(gear.get("globe_chance", 0.0))) * (1.0 + float(gear.get("globe_chance_mult", 0.0)))
	if randf() < chance:
		globe_cast = blow_cast
		_drop_globe(g, piece.position, row)


## A health globe (`row`; {}: HealthGlobe1) falling the globals' health globe drop distance from `at`
## in a random direction, DROP_DELAY later, unless GLOBE_CROWD globes lie within GLOBE_CROWD_REACH of
## that spot then.
func _drop_globe(g: Object, at: Vector3, row := {}) -> void:
	if globe_row.is_empty() and loot != null:
		for r: Dictionary in (loot.get("by_gbid") as Dictionary).values():
			if String(r.get("name", "")) == "HealthGlobe1":
				globe_row = r
				break
	var item: Dictionary = row if not row.is_empty() else globe_row
	if item.is_empty():
		return
	var turn := randf() * TAU
	var spot := at + Vector3(cos(turn), sin(turn), 0.0) * global_value("health_globe_drop_distance", GLOBE_DISTANCE)
	get_tree().create_timer(DROP_DELAY).timeout.connect(func() -> void:
		var near := drops.filter(func(p: Variant) -> bool:
			return is_instance_valid(p) and ((p as Node3D).get_meta("loot", {}) as Dictionary).has("globe") \
					and _flat_distance((p as Node3D).position, spot) < GLOBE_CROWD_REACH)
		if near.size() < GLOBE_CROWD:
			_drop(g, {"globe": 1, "item": item}, spot, 0.0))


## --- Nephalem Glory (the console game's): the power globe and its buff ---
## A power globe is the Items row PowerGlobe_v2_x1 (a shrine glyph), dropped by the hero's kill streak
## (_massacre_kill) the globals' health globe drop distance from the hero. It lies GLORY_GLOBE_LIFE (600
## ticks) and is then gone; it is taken walked over as gold is (not by a dead or ghost hero), and
## GLORY_AUTO_AFTER (90 ticks) after it lands it goes once to the hero when within GLORY_AUTO_REACH and
## its pickup radius. Taken, it starts the power Console_PowerGlobe_v2_x1 on the hero (one player: the
## heroes within 50 units are the hero alone): Nephalem Glory, GLORY_TIME long (ours: the power's
## formula for it is not identified; the PS4 port saw about 3 minutes); a glory already running is
## lengthened by the power's Script Formula 27 (seconds, its "extra time" callout) instead. While it
## runs the hero's skill damage is x Damage_Bonus_From_Nephalem_Glory: GLORY_DAMAGE (ours, the formula
## that sets it is not identified). It ends at death and when the hero is ported into a greater rift.
## Callouts: X1_ConsoleCallouts:NephalemGlory_Damage, then NephalemGlory_ExtraTime with the seconds.
const POWER_GLOBE_ITEM := "PowerGlobe_v2_x1"
const GLORY_POWER := "Console_PowerGlobe_v2_x1"
const GLORY_GLOBE_LIFE := 10.0      # 600 ticks
const GLORY_AUTO_AFTER := 1.5       # 90 ticks
const GLORY_AUTO_REACH := 20.0
const GLORY_TIME := 180.0           # seconds (ours)
const GLORY_DAMAGE := 1.5           # Damage_Bonus_From_Nephalem_Glory (ours)
const GLORY_EXTRA_FORMULA := 27
var glory_until := 0.0              # Nephalem Glory runs until then (_now), 0 none
var power_globe_row := {}


func _drop_power_globe(g: Object) -> void:
	if walker == null or not is_instance_valid(walker) or loot == null:
		return
	if power_globe_row.is_empty():
		for row: Dictionary in (loot.get("by_gbid") as Dictionary).values():
			if String(row.get("name", "")) == POWER_GLOBE_ITEM:
				power_globe_row = row
				break
	if power_globe_row.is_empty():
		return
	var turn := randf() * TAU
	var at := walker.position + Vector3(cos(turn), sin(turn), 0.0) * global_value("health_globe_drop_distance", 3.0)
	var before := drops.size()
	_drop(g, {"power_globe": 1, "item": power_globe_row}, at)
	if drops.size() <= before:
		return
	var piece: Node3D = drops.back()
	get_tree().create_timer(GLORY_AUTO_AFTER).timeout.connect(_glory_globe_auto.bind(piece))
	get_tree().create_timer(GLORY_GLOBE_LIFE).timeout.connect(func() -> void:
		if is_instance_valid(piece) and drops.has(piece):  # not taken in time: gone
			drops.erase(piece)
			world_actors.erase(piece)
			piece.queue_free())


## GLORY_AUTO_AFTER after it lands, a power globe still lying goes to a living hero within reach.
func _glory_globe_auto(piece: Node3D) -> void:
	if not is_instance_valid(piece) or not drops.has(piece) or walker == null or hero_dead or hero_is_ghost():
		return
	var reach := minf(GLORY_AUTO_REACH, global_value("base_gold_pickup_radius", GOLD_REACH))
	if _flat_distance(piece.position, walker.position) <= reach:
		_take(piece)


## A power globe taken: Nephalem Glory started on the hero, or a running one lengthened.
func _nephalem_glory() -> void:
	var g := _native_game()
	var now := _now()
	if glory_until > now:
		var power := SkillsLib.power_named(g, GLORY_POWER) if g != null else ""
		var extra := SkillsLib.value(g, power, SkillsLib.formula_tag(GLORY_EXTRA_FORMULA), 1, []) \
				if not power.is_empty() else 0.0
		glory_until = maxf(now, glory_until + extra)
		var words := UiDialogLib.text_of_key("X1_ConsoleCallouts:NephalemGlory_ExtraTime")
		_status("%s +%d" % [words if not words.is_empty() else "Nephalem Glory", roundi(extra)])
	else:
		glory_until = now + GLORY_TIME
		var words := UiDialogLib.text_of_key("X1_ConsoleCallouts:NephalemGlory_Damage")
		_status(words if not words.is_empty() else "Nephalem Glory")


## Damage_Bonus_From_Nephalem_Glory while the glory runs, else 1 (it counts only above 1).
func glory_factor() -> float:
	return maxf(GLORY_DAMAGE, 1.0) if glory_until > _now() else 1.0


## The hero's kill streak ("Massacre"): every kill it is rewarded for counts (_reward). The streak breaks
## when no kill comes within the tolerance after the last one: the globals' flMassacreStreakTimerMelee
## or ...Ranged by the class's HeroData IsRanged (one player: never the co-op one). Once the count reaches
## nMassacreMinCountSolo, flMassacreStartingTimer runs, in which it cannot break; the tolerance then counts
## from its end. A streak of at least the minimum, broken, shows the Massacre callout and gives its tier's
## flMassacreXPBonusLevel0..9 (ours: as that many kills of the monster level's experience a kill, the
## value's unit not traced). Tiers by the count reached (MASSACRE_TIERS); on a counted kill, when the
## monster level is at least the globals' nMinMonsterLevelForShrineGlobe and the streak has just reached
## a higher tier than the one recorded (or the minimum exactly), a power globe drops (every tier's
## chance is 1.0), and the tier is recorded.
const MASSACRE_TIERS := [10, 20, 30, 40, 50, 75, 100, 150, 200, 300]
var streak := 0
var streak_last := 0.0       # the last counted kill (_now)
var streak_grace_until := 0.0  # the starting timer's end (_now), 0 none
var streak_tier := -1        # the tier the globe roll last recorded
const HERO_IS_RANGED := (0x50 - 0x18) / 4  # HeroData IsRanged, in loot.gd's hero row "columns"


func _massacre_min() -> int:
	return int(global_value("massacre_min_solo", 10.0))


func _massacre_tolerance() -> float:
	var cls: Dictionary = loot.call("hero_class", player_choice) if loot != null else {}
	var cols: PackedFloat32Array = cls.get("columns", PackedFloat32Array())
	var ranged := cols.size() > HERO_IS_RANGED and cols[HERO_IS_RANGED] != 0.0
	return global_value("massacre_timer_ranged", 2.0) if ranged else global_value("massacre_timer_melee", 2.5)


## The streak's tier for `count` (-1 below the first).
static func massacre_tier(count: int) -> int:
	var tier := -1
	for i in MASSACRE_TIERS.size():
		if count >= int(MASSACRE_TIERS[i]):
			tier = i
	return tier


func _massacre_kill(g: Object) -> void:
	_massacre_tick()  # a streak whose time ran out ends first
	var now := _now()
	streak += 1
	streak_last = now
	var least := _massacre_min()
	if streak == least:
		streak_grace_until = now + global_value("massacre_starting_timer", 5.0)
	if monster_level() < int(global_value("min_monster_level_shrine_globe", 1.0)):
		return
	var tier := massacre_tier(streak)
	if tier >= 0 and (tier > streak_tier or streak == least):
		_drop_power_globe(g)
		streak_tier = tier


## Every frame: a streak past its time ends (its Massacre callout and experience when long enough).
func _massacre_tick() -> void:
	if streak <= 0 or _now() <= maxf(streak_last, streak_grace_until) + _massacre_tolerance():
		return
	var count := streak
	streak = 0
	streak_grace_until = 0.0
	streak_tier = -1
	if count < _massacre_min() or hero_dead or loot == null:
		return
	var tier := clampi(massacre_tier(count), 0, MASSACRE_TIERS.size() - 1)
	var bonus := global_value("massacre_xp_bonus_%d" % tier, 0.0)
	var xp := roundi(bonus * float(loot.call("monster_xp_at", monster_level())))
	_status("Massacre! %d%s" % [count, ("  +%d XP" % xp) if xp > 0 else ""])  # the callout's words (ours)
	if xp > 0:
		_gain_xp(_native_game(), xp)


## The hero takes a drop: gold to its purse, a health globe to its life, an item to what it carries
## (`auto`: walked over, _take_gold_near; by hand, the items of its kind are pulled in too: _vacuum).
func _take(piece: Node3D, auto := false) -> void:
	var d: Dictionary = piece.get_meta("loot")
	if d.has("power_globe"):  # used at once, never carried
		_nephalem_glory()
	elif d.has("globe"):
		heal_hero(life_max * GLOBE_HEAL)
		if effect_groups != null and piece.has_meta("globe_fx"):
			effect_groups.call("remove", int(piece.get_meta("globe_fx")))
	elif d.has("shards"):
		if blood_shards + int(d["shards"]) > shard_cap():  # the whole pile or nothing
			_pickup_refused(piece, auto, _item_name(d["item"]), blood_shards, shard_cap())
			return
		add_shards(int(d["shards"]))
	elif d.has("gold"):
		if gold_cap() > 0 and gold + int(d["gold"]) > gold_cap():
			_pickup_refused(piece, auto, _word("Gold"), gold, gold_cap())
			return
		gold += int(d["gold"])
		_gem("picked_gold", [], null)
		if float(power_totals().get("gold_heals", 0.0)) > 0.0:  # a power: gold heals as much
			heal_hero(float(d["gold"]))
		if sfx != null:
			sfx.call("play_at", "Sound" + char(92) + "INV_Gold.snd", piece.global_position)
		_status("+%d %s" % [int(d["gold"]), _word("Gold")])
	elif d.has("lore"):  # a page of lore: read aloud as it is taken (the game keeps it in a journal)
		var cnv := String(d["lore"])
		if quests != null:
			(quests.get("heard") as Dictionary)[cnv] = true
		talk.call("say", cnv, walker, player_choice, world_actors)
		_status(String(piece.get_meta("loot_name", "")))
		learn_lore(String(d.get("lore_name", "")))
	else:
		if not add_carried(d["item"]):
			if not auto or not piece.has_meta("pick_failed"):
				_status(_word("Not enough Inventory space to complete this operation."))
			piece.set_meta("pick_failed", true)
			return
		_status(String(piece.get_meta("loot_name", "")))
		if not auto:
			_vacuum(d["item"], piece.position, piece)
		if quests != null and d["item"] is Dictionary and not String(d["item"].get("name", "")).is_empty():
			quests.call("happened", "item", String(d["item"]["name"]))  # objective 1, Possess Item (by GBID)
	drops.erase(piece)
	world_actors.erase(piece)
	piece.queue_free()
	_show_progress()


## --- The game: the menus first, a hero chosen or created, then its place (heroes.gd) ---

## Started with nothing to show (no world, actor or mesh named) and a game folder chosen: the game,
## not the viewer.
func _game_mode() -> bool:
	for key: String in ["actor", "mesh", "export", "native-actor", "app", "attach", "load-list", "fetch", "native-world"]:
		if args.has(key):
			return false
	return not game.game_dir.is_empty() and ClassDB.class_exists("D3Game")


func _game_start() -> void:
	var g := _native_game()
	if g == null:
		dev_window.visible = true
		return
	_dress_menus()
	menus.call("set_hero_classes", _hero_classes(g))
	menus.call("start_screen")


## The game's menu scene in a view of its own (its own world: no weather, no fog, no hero), for the
## start screen's background; null without it. Parts with no material known (a mist plane drawn
## by a shader of the game's, the platform's ground planes) are not drawn; a skybox_opaque plane is
## opaque whatever its diffuse's alpha holds (its sky is alpha 0).
func _menu_backdrop() -> Control:
	var g := _native_game()
	if g == null:
		return null
	var w: Dictionary = g.call("world_info", "Worlds" + char(92) + MENU_WORLD + ".wrl")
	var scenes: Array = w.get("scenes", [])
	if scenes.is_empty():
		return null
	var root := Node3D.new()  # the game's z up, as the worlds' root
	root.transform.basis = Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))
	for s: Dictionary in scenes:
		var piece := _native_dressed(g, String(s.get("appearance", "")), [], true)
		if piece == null:
			continue
		piece.transform = Transform3D(_basis_of(s["rotation"]), s["position"])
		root.add_child(piece)
	if root.get_child_count() == 0:
		root.free()
		return null
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		var shader := String(mi.get_meta("shader", ""))
		if mi.name == MENU_MIST:
			var mist := ShaderMaterial.new()
			mist.shader = Shader.new()
			mist.shader.code = MIST_SHADER
			mist.set_shader_parameter("color_tex", _game_texture(g, MIST_COLOR))
			mist.set_shader_parameter("alpha_tex", _game_texture(g, MIST_ALPHA))
			mi.material_override = mist
			mi.visible = true
			continue
		if shader.is_empty():
			mi.visible = false
			continue
		for i in mi.mesh.get_surface_count():  # painted: lit as painted, no light of ours
			var m := mi.get_surface_override_material(i) as BaseMaterial3D
			if m == null:
				continue
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			if shader.to_lower().begins_with("scene_skybox_opaque"):
				m.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
	for a: Array in MENU_ACTORS:
		var info: Dictionary = g.call("actor_info", "Actor" + char(92) + String(a[0]) + ".acr")
		var app := String(info.get("appearance", ""))
		var piece := _world_piece(g, app, info.get("looks", []))
		if piece == null:
			continue
		piece.name = String(a[0])
		piece.transform = Transform3D(Basis.from_euler(a[2]).scaled(a[3]), a[1])
		root.add_child(piece)
		for mi: MeshInstance3D in piece.find_children("*", "MeshInstance3D", true, false):
			if String(mi.get_meta("shader", "")).contains("additive"):  # the beams: light added
				for i in mi.mesh.get_surface_count():
					var m := mi.get_surface_override_material(i) as BaseMaterial3D
					if m != null:
						m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
						m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
						m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
						m.cull_mode = BaseMaterial3D.CULL_DISABLED
						m.albedo_color = MENU_BEAMS
		var tags: Array = a[4]
		if not tags.is_empty() and _play_world_animation(g, piece, app, _tagged_animation(info, [tags[0]])):
			world_players.pop_back()  # the menu's, not the world's
			if tags.size() > 1:
				_menu_fly_off(g, piece, app, _tagged_animation(info, [tags[1]]))
		for e: Dictionary in info.get("events", []):  # its effects (the beams' dust)
			var file := String(e.get("file", ""))
			if file.ends_with(".prt"):
				var fx := _particle_node(g, file, 1.0)
				if fx != null:
					piece.add_child(fx)
	var view := SubViewport.new()
	view.own_world_3d = true
	view.add_child(root)
	var eye := Camera3D.new()
	eye.keep_aspect = Camera3D.KEEP_WIDTH
	eye.fov = MENU_FOV
	eye.near = 1.0
	eye.far = 1000.0
	eye.transform = Transform3D(Basis.looking_at(Vector3(0, 0, 1)), MENU_EYE)
	view.add_child(eye)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color.BLACK
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = MENU_AMBIENT
	view.add_child(env)
	var moon := DirectionalLight3D.new()  # the actors' (the painted planes are unlit)
	moon.light_color = MENU_MOON
	moon.light_energy = 1.5
	moon.rotation_degrees = Vector3(-35, 200, 0)
	view.add_child(moon)
	var box := SubViewportContainer.new()
	box.name = "MenuScene"
	box.stretch = true
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.add_child(view)
	return box


## After MENU_PECK seconds `piece` plays `ani` once and is gone.
func _menu_fly_off(g: Object, piece: Node3D, app: String, ani: String) -> void:
	var bound := _bound_animation(g, piece, app, ani) if not ani.is_empty() else null
	if bound == null:
		return
	var once := bound.duplicate() as Animation  # the bound one is looped and shared
	once.loop_mode = Animation.LOOP_NONE
	var player := piece.get_node("Idle") as AnimationPlayer
	player.get_animation_library("").add_animation(&"fly", once)
	player.animation_finished.connect(func(_n: StringName) -> void: piece.visible = false)
	var wait := [MENU_PECK]
	var tick := func(delta: float) -> void:  # counted while the scene is on screen
		if wait[0] > 0.0 and piece.is_visible_in_tree() and menu_backdrop != null and menu_backdrop.is_visible_in_tree():
			wait[0] -= delta
			if wait[0] <= 0.0:
				player.play(&"fly")
	player.set_meta("tick", tick)
	get_tree().process_frame.connect(func() -> void: tick.call(get_process_delta_time()))


## The menus' hero stage, made once the game folder is open.
func _menus_stage() -> void:
	if preview_view == null:
		menus.call("set_preview", _build_preview())
		menus.preview_wanted.connect(_preview_hero)


## The menus in the game's art and words (once the game folder is open).
func _dress_menus() -> void:
	if native == null:
		return
	UiDialogLib.setup(native, name_locale)  # the game's dialogs and fonts (ui_dialog.gd)
	menus.call("skin", native)  # the game's own menu art, when the game folder has it
	hud.call("use_game")  # the game's bar under ours
	if quest_tracker != null:
		quest_tracker.call("use_game")  # the game's quest tracker (EventText.ui)
	dev_window.theme = menus.theme_art
	words = GameTextLib.new(native, name_locale)  # the menus in the chosen language, in the game's words
	menus.call("localize", words)
	hud.set("word", _word)
	var frame: StyleBox = MenusLib._style(native, "options", 0.5)
	for panel: PanelContainer in [inventory_panel, skills_panel, shop_panel, stash_panel, artisan_panel, follower_panel]:
		panel.theme = menus.theme_art
		if frame != null and not panel.has_meta("game_dialog"):  # a game dialog draws its own
			panel.add_theme_stylebox_override("panel", frame)
	shop_panel.call("dress", native)  # the vendor's and the artisans' own windows
	artisan_panel.call("dress", native)
	if menus.get("hero_classes").is_empty():
		menus.call("set_hero_classes", _hero_classes(native))
	if loot == null:  # after the art above: the indexer reads the balance tables meanwhile
		loot = LootLib.new(native, _read_balances())
		loot.set("difficulty", difficulty)
	HeroesLib.use_game(native, loot.get("heroes"), Callable(loot, "level_xp"))  # heroes in the game's records
	_menus_stage()
	if menu_backdrop == null:  # after the hero stage: under it
		menu_backdrop = _menu_backdrop()
		if menu_backdrop != null:
			menus.call("set_backdrop", menu_backdrop)


## The hero classes for Create New Hero: [game word, male actor, female actor], in the game's order.
const CLASS_WORDS := [["barbarian", "Barbarian"], ["crusader", "Crusader"], ["demonhunter", "Demon Hunter"],
		["monk", "Monk"], ["necro", "Necromancer"], ["witchdoctor", "Witch Doctor"], ["wizard", "Wizard"]]


func _hero_classes(g: Object) -> Array:
	var out := []
	var actors := _player_actors(g)
	for spec: Array in CLASS_WORDS:
		var male := ""
		var female := ""
		for a: String in actors:
			var base := a.get_file().get_basename().to_lower()
			if base.get_slice("_", 0) == spec[0] or base.begins_with("x1_" + spec[0]) or base.begins_with("p6_" + spec[0]):
				if base.ends_with("_female"):
					female = a
				else:
					male = a
		if not male.is_empty() or not female.is_empty():
			out.append([spec[1], male if not male.is_empty() else female, female])
	return out


## Start Game with a hero: its world (the first place, or --native-world) at its start location, the
## hero's level, items, skills and difficulty as saved.
func _play_hero(hero: Dictionary) -> void:
	var new_game := not is_same(hero, current_hero)  # (a world changed in the game plays the same hero)
	_save_hero()
	if not is_same(hero, current_hero):  # another game: no town portal under way, no encounter run or won
		recall = {}
		hero_hidden_until = 0.0
		boss_run = {}
		bosses_won = {}
		hero_pets = []  # no pets come from another game
		pets_travelling = []
		game_difficulty = int(hero.get("difficulty", 0))  # the difficulty the game starts with
		# Corpse_Resurrection_Charges: the globals' nCorpseResurrectionMaxCharges when it enters the game
		corpse_charges = int(global_value("corpse_charges_max", 3.0))
	if String(hero.get("mode", "")) == "adventure" and not hero.has("campaign"):
		var kept := {}  # the campaign as saved, written back by _save_hero
		for k: String in CAMPAIGN_KEYS:
			if hero.has(k):
				kept[k] = hero[k].duplicate(true) if (hero[k] is Array or hero[k] is Dictionary) else hero[k]
		hero["campaign"] = kept
		hero["world"] = String(hero.get("adventure_world", "")) if not String(hero.get("adventure_world", "")).is_empty() \
				else ADVENTURE_HUB
		hero["quests"] = [{"quest": OPEN_WORLD_QUEST, "step": OPEN_WORLD_STEP}]
		hero["flags"] = []
		hero["heard"] = []
		hero["started"] = true
		hero.erase("save_point")
		hero.erase("came_from")
	adventure_mode = hero.has("campaign")
	if not rift.is_empty() and (not adventure_mode or String(hero.get("world", "")) != String(rift["world"])):
		rift = {}  # out of the rift: it closes (ours)
	current_hero = hero
	_account_rift = {}  # the account's best solo greater rift read again (shard_cap)
	# a new game: the generated worlds are laid out afresh (new seeds, so their encounters and
	# population roll again too) and their maps are unexplored; within one game a layout stays
	var explored: Dictionary = current_hero.get("explored", {})
	for w: String in (current_hero.get("dungeons", {}) as Dictionary):
		explored.erase(w)
	current_hero["dungeons"] = {}
	_status("")  # a viewer note left from before (click an actor...) has no place in the game
	resource_kind = ""  # another hero: its resource starts afresh (_reset_bar)
	opening_due = true
	if scripting != null:
		scripting.set("said_this_game", {})
	player_choice = String(hero.get("actor", ""))
	hero_level = int(hero.get("level", 1))
	hero_xp = int(hero.get("xp", 0))
	gold = int(hero.get("gold", 0))
	blood_shards = int(hero.get("blood_shards", 0))
	difficulty = int(hero.get("difficulty", 0))
	weapon_choice = 0
	carried.clear()
	equipped.clear()
	reached_waypoints = (hero.get("waypoints", []) as Array).duplicate()
	spent_points = (hero.get("attributes", {}) as Dictionary).duplicate()
	follower_kind = String(hero.get("follower", ""))
	follower_gear = {}
	for kind: String in (hero.get("follower_gear", {}) as Dictionary):
		follower_gear[kind] = {}
		for place: String in (hero["follower_gear"][kind] as Dictionary):
			var it := _saved_item(hero["follower_gear"][kind][place])
			if not it.is_empty():
				follower_gear[kind][place] = it
	if is_instance_valid(follower_piece):
		follower_piece.queue_free()
	follower_piece = null
	var world := FIRST_WORLD
	if bool(hero.get("started", false)) and not String(hero.get("world", "")).is_empty():
		world = String(hero["world"])  # where the hero was saved
	elif args.has("native-world"):
		var named := String(args["native-world"])
		world = named if named.contains(char(92)) else "Worlds" + char(92) + named + ".wrl"
	current_hero["world"] = world
	# the hero's things before its world: it is built once, wearing them (not built bare, then again)
	var g0 := _native_game()
	if g0 != null:
		_read_loot(g0)
		for e: Dictionary in hero.get("carried", []):
			var it := _saved_item(e)
			if not it.is_empty():
				carried.append({"item": it, "x": int(e["x"]), "y": int(e["y"]),
						"tall": bool(e.get("tall", false)) and inventory_panel.call("is_tall", it),  # only ever shorter: nothing in its way
						"count": maxi(1, int(e.get("count", 1)))})
		var worn: Dictionary = hero.get("equipped", {})
		for slot: String in worn:
			var it := _saved_item(worn[slot])
			if not it.is_empty():
				equipped[int(slot)] = it
		if not equipped.is_empty():
			_equipment_look(g0)  # the weapon class and armour set the hero is built with
	if shrines != null:
		shrines.call("new_game")  # shrines and wells are fresh in a new game
	_show_native_world(world)
	menus.call("set_place", world.get_file().get_basename())
	_dress_menus()
	var g := _native_game()
	if g == null or loot == null:
		menus.call("close_all")
		return
	skill_runes.clear()
	var runes: Dictionary = hero.get("skill_runes", {})
	for p: String in runes:
		skill_runes[p] = int(runes[p])
	SkillsLib.runes = skill_runes
	var skills: Array = hero.get("skills", [])
	for i in mini(skills.size(), skill_slots.size()):
		if not String(skills[i]).is_empty() and skill_unlocked(String(skills[i])):
			_put_skill(i, String(skills[i]))  # a save from before kept no skill twice
	passive_slots = ["", "", "", ""]  # a hero saved before the passives: none chosen
	var chosen: Array = hero.get("passives", [])
	for i in mini(chosen.size(), passive_slots.size()):
		var p := String(chosen[i])
		if not p.is_empty() and not passive_slots.has(p):
			passive_slots[i] = p
	_show_slots(g)
	_hero_progress(g, true)
	dev_window.visible = false
	menus.call("close_all")
	save_clock = 0.0
	used_things = (current_hero.get("used", {}) as Dictionary).duplicate()
	var done := {}
	for n: Variant in current_hero.get("scenes_done", []):
		done[String(n)] = true
	scripting.set("conductors_done", done)
	if bool(current_hero.get("started", false)) and not (current_hero.get("quests", []) as Array).is_empty():
		quests.call("restore", current_hero["quests"], current_hero.get("flags", []), new_game)
		if not current_hero.has("crafters") and not adventure_mode:
			current_hero["crafters"] = _crafters_from_story()  # a hero saved before the key: by its story
		for e: String in quests.call("act_ends_waiting"):  # a hero saved after Diablo's death: sent now
			_act_end_due(e)
		for c: Variant in current_hero.get("heard", []):
			(quests.get("heard") as Dictionary)[String(c)] = true
	elif not bool(current_hero.get("started", false)):
		quests.call("begin")
	if adventure_mode:  # the bounties and the event quests their steps wait on (objective 8)
		var waiting: Array = _bounties_of_game(g).values().reduce(func(a: Array, b: Array) -> Array: return a + b, [])
		for q: String in waiting.duplicate():
			for st: Dictionary in (quests.call("info", q) as Dictionary).get("steps", []):
				for set: Dictionary in st.get("sets", []):
					for o: Dictionary in set.get("objectives", []):
						var event := String((o.get("targets", [""]) as Array)[0])
						if int(o.get("kind", -1)) == 8 and not event.is_empty() and not waiting.has(event):
							waiting.append(event)
		quests.call("use_bounties", waiting)
	scripting.call("world_ready", script_entries)
	quests.call("happened", "world", String(current_hero.get("world", "")))  # objective 6, Enter World
	if current_hero.has("act_change_due"):  # an act change still due: its object, else at once (ours)
		get_tree().create_timer(ACT_OBJECT_WAIT).timeout.connect(_act_change_unless_object)
	current_hero["started"] = true
	_save_hero()


## --- The developer view of markers: each marker near the hero named, with its tags ---

const MarkerInfo := preload("res://viewer/marker_info.gd")
var marker_list: Array = []          # the world's markers, as world_info gives them
var marker_view: Node3D = null       # their labels, near the hero, while shown
var marker_clock := 0.0
const MARKER_VIEW_REACH := 45.0      # how far from the hero (or the view's centre) markers are named
const MARKER_VIEW_MOST := 80


## The check box (World panel) that names the markers around the hero, and F9 the same in play.
func _marker_view_row(root: Node3D, markers: Array) -> void:
	marker_list = markers
	marker_view = Node3D.new()
	marker_view.name = "MarkerView"
	marker_view.visible = false
	root.add_child(marker_view)
	var box := CheckBox.new()
	box.name = "MarkerViewBox"
	box.text = "Marker labels: every marker near the hero, its type and tags (F9)"
	box.toggled.connect(_show_marker_view)
	world_box.add_child(box)


func _show_marker_view(on: bool) -> void:
	if marker_view == null:
		return
	marker_view.visible = on
	marker_clock = 0.0
	var box := world_box.find_child("MarkerViewBox", false, false) as CheckBox
	if box != null:
		box.set_pressed_no_signal(on)
	if not on:
		for c in marker_view.get_children():
			c.queue_free()


## Twice a second while shown: the labels of the markers within reach, nearest first, and the hero's
## own place.
func _refresh_marker_view(delta: float) -> void:
	if marker_view == null or not marker_view.visible:
		return
	marker_clock -= delta
	if marker_clock > 0.0:
		return
	marker_clock = 0.5
	for c in marker_view.get_children():
		c.queue_free()
	var centre: Vector3 = walker.position if walker != null else Vector3.ZERO
	var near: Array = []
	for m: Dictionary in marker_list:
		var p: Vector3 = m["position"]
		var d := Vector2(p.x, p.y).distance_to(Vector2(centre.x, centre.y))
		if d < MARKER_VIEW_REACH:
			near.append([d, m])
	near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var stacked := {}  # markers on one spot: their labels one above another
	for pair: Array in near.slice(0, MARKER_VIEW_MOST):
		var m: Dictionary = pair[1]
		var p: Vector3 = m["position"]
		var spot := Vector2i(roundi(p.x), roundi(p.y))
		var level: int = stacked.get(spot, 0)
		stacked[spot] = level + 1
		var tag := Label3D.new()
		tag.text = MarkerInfo.describe(m)
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		tag.no_depth_test = true
		tag.fixed_size = true
		tag.pixel_size = 0.0007
		tag.font_size = 22
		tag.outline_size = 6
		tag.modulate = Color(1.0, 0.85, 0.4) if bool(m.get("conditional", false)) else Color(0.75, 0.95, 1.0)
		tag.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		tag.position = p + Vector3(0, 0, 1.0 + 4.0 * level)
		marker_view.add_child(tag)
		var dot := MeshInstance3D.new()
		var sphere := SphereMesh.new()
		sphere.radius = 0.4
		sphere.height = 0.8
		dot.mesh = sphere
		dot.position = p
		marker_view.add_child(dot)
	var me := Label3D.new()
	me.text = "hero (%.1f, %.1f, %.1f)" % [centre.x, centre.y, centre.z]
	me.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	me.no_depth_test = true
	me.fixed_size = true
	me.pixel_size = 0.0008
	me.font_size = 26
	me.outline_size = 8
	me.modulate = Color(0.6, 1.0, 0.6)
	me.position = centre + Vector3(0, 0, -1.0)
	marker_view.add_child(me)


## While a world is built (one long call), the loading screen's diamonds show how far it got: a
## frame drawn at once every tenth of a second (the build gives the screen no other chance).
var loading_drawn := 0
func _loading_tick(done: float) -> void:
	if not menus.call("is_loading"):
		return
	var now := Time.get_ticks_msec()
	if now - loading_drawn < 50:
		return
	loading_drawn = now
	_menu_music()
	menus.call("set_loading_progress", maxf(done, float(menus.get("loading_done"))))
	# the window's messages answered too: without them the system takes the window for hung after a few
	# seconds and shows a frozen copy of it (the diamonds stop); input waits (loading_input_off)
	loading_input_off = true
	DisplayServer.process_events()
	RenderingServer.force_draw(true)


## --- Reading ahead: a world's meshes and textures prepared on other threads ---
## While the world is built on the main thread, AHEAD_THREADS helpers (each with a D3Game of its own on
## the game folder, so that no two threads share one) build the meshes of the scenes and actors to come
## and decode their textures with mipmaps; the main thread takes what is ready and waits only for what
## a helper is doing at that moment (anything not started it reads itself).

const AHEAD_THREADS := 3
var helpers: Array = []          # D3Game per helper thread, opened with the game folder, kept
var helpers_dir := ""
var helper_state: Array = []     # per helper: "opening", "open" or "failed" (under ahead_lock)
var helper_openers: Array = []   # the threads opening them (_open_helpers)
var ahead := {}                  # "glb:app", "info:app", "tex:name" -> result; "busy" while a helper works
var ahead_lock := Mutex.new()
var ahead_threads: Array = []
var ahead_queue: Array = []      # ["app", name] or ["actor", name]
var ahead_next := 0
var ahead_stop := false
const AHEAD_BUSY := "busy"


func _start_ahead(scenes: Array, markers: Array) -> void:
	_stop_ahead()
	if game.game_dir.is_empty():
		return
	_open_helpers()
	var queue: Array = []
	var seen := {}
	for s: Dictionary in scenes:
		var app := String(s.get("appearance", ""))
		if not app.is_empty() and not seen.has(app) and not world_pieces.has(app):
			seen[app] = true
			queue.append(["app", app])
	for m: Dictionary in markers:
		var actor := String(m.get("actor", ""))
		if not actor.is_empty() and not seen.has(actor):
			seen[actor] = true
			queue.append(["actor", actor])
	ahead_lock.lock()
	ahead = {}
	ahead_queue = queue
	ahead_next = 0
	ahead_stop = false
	ahead_lock.unlock()
	for i in AHEAD_THREADS:
		var thread := Thread.new()
		thread.start(_ahead_work.bind(i))
		ahead_threads.append(thread)


## The helpers' own D3Game on the game folder, opened on threads of their own as soon as the folder
## is known (each took about a second, which the first world's helpers spent opening, not reading).
func _open_helpers() -> void:
	_join_openers(false)
	if helpers_dir == game.game_dir and helpers.size() == AHEAD_THREADS:
		return
	_stop_ahead()  # another folder: the helpers at work on the last one stop first
	_join_openers(true)
	helpers = []
	helper_state = []
	helpers_dir = game.game_dir
	_open_side_game()
	for i in AHEAD_THREADS:
		var h: Object = ClassDB.instantiate("D3Game")
		helpers.append(h)
		helper_state.append("opening")
		var dir := helpers_dir
		var thread := Thread.new()
		thread.start(func() -> void:
			var opened: bool = h.call("open", dir)
			ahead_lock.lock()
			helper_state[i] = "open" if opened else "failed"
			ahead_lock.unlock())
		helper_openers.append(thread)


## The conversation index (D3Game.conversations_with: every conversation's head read, seconds) built
## on a D3Game of its own on a thread as soon as the game folder is known, while the menus show; the
## world's loading then takes it (_take_conversation_index) instead of reading it there.
var indexer: Object = null
var indexer_thread: Thread = null
var indexer_dir := ""
var indexer_quests := {}  # quest path -> quest_info, read by the indexer's thread for quests.gd
var indexer_atlases := {}  # icon atlas -> texture_info, read by the indexer's thread (SkillsLib.atlas_infos)
var atlases_ready := false  # under ahead_lock
var atlases_taken := false
var indexer_balances := {}  # balance file -> balance_info, read first by the indexer's thread (loot.gd)
var balances_ready := false  # under ahead_lock


## The balance tables the indexer read (waiting for them), for LootLib; empty without the indexer.
func _read_balances() -> Dictionary:
	if indexer_thread == null or indexer_dir != native_dir:
		return {}
	while true:
		ahead_lock.lock()
		var ready := balances_ready
		ahead_lock.unlock()
		if ready or not indexer_thread.is_alive():
			break
		OS.delay_msec(5)
	var read := indexer_balances
	indexer_balances = {}
	return read


func _start_indexer() -> void:
	if indexer_dir == game.game_dir or not ClassDB.class_has_method(&"D3Game", &"adopt_conversation_index"):
		return
	_join_indexer()
	indexer_dir = game.game_dir
	var dir := indexer_dir
	var h: Object = ClassDB.instantiate("D3Game")
	indexer = h
	indexer_quests = {}
	var read := indexer_quests
	indexer_atlases = {}
	atlases_ready = false
	atlases_taken = false
	var atlases := indexer_atlases
	indexer_thread = Thread.new()
	indexer_balances = {}
	balances_ready = false
	var tables := indexer_balances
	indexer_thread.start(func() -> void:
		var opened: bool = h.call("open", dir)
		if opened:  # the balance tables first: the menus' dressing waits for them (_read_balances)
			for f: Variant in h.call("list", "GameBalance" + char(92) + "*.gam"):
				tables[String(f)] = h.call("balance_info", String(f))
		ahead_lock.lock()
		balances_ready = true
		ahead_lock.unlock()
		if opened:  # the icon atlases' infos (the skill bar's and the potion's icons, placing the hero)
			for pattern: String in SkillsLib.ICON_ATLASES:
				for n: Variant in h.call("list", "Textures" + char(92) + pattern):
					atlases[String(n)] = h.call("texture_info", String(n))
		ahead_lock.lock()
		atlases_ready = true
		ahead_lock.unlock()
		if opened:
			h.call("build_conversation_index")
			# every quest's info too (quests.gd reads them all at its setup, the first world's loading)
			for q: Variant in h.call("list", "Quest" + char(92) + "*"):
				read[String(q)] = h.call("quest_info", String(q)))


## The icon atlases' infos the indexer read, for SkillsLib (waiting for them while it reads them);
## nothing without the indexer.
func _adopt_atlases() -> void:
	if indexer_thread == null or indexer_dir != native_dir or atlases_taken:
		return
	atlases_taken = true
	while true:
		ahead_lock.lock()
		var ready := atlases_ready
		ahead_lock.unlock()
		if ready or not indexer_thread.is_alive():
			break
		OS.delay_msec(5)
	if not indexer_atlases.is_empty():
		SkillsLib.atlas_infos = indexer_atlases
	indexer_atlases = {}


## The indexer's thread done and the indexer let go.
func _join_indexer() -> void:
	if indexer_thread != null:
		indexer_thread.wait_to_finish()
		indexer_thread = null
	indexer = null


## The game `g` takes the indexer's conversation index when it was built on g's folder (waiting for
## it while the loading screen shows); the indexer is let go.
func _take_conversation_index(g: Object) -> void:
	if indexer == null or indexer_dir != native_dir or g != native:
		return
	_adopt_atlases()
	while indexer_thread != null and indexer_thread.is_alive():
		OS.delay_msec(15)
		_loading_tick(0.97)
	var built := indexer
	_join_indexer()
	g.call("adopt_conversation_index", built)
	if quests != null and (quests.get("infos") as Dictionary).is_empty():
		quests.set("infos", indexer_quests)
	indexer_quests = {}


## The opening threads done (all of them when `wait`, else those finished).
func _join_openers(wait: bool) -> void:
	for thread: Thread in helper_openers.duplicate():
		if wait or not thread.is_alive():
			thread.wait_to_finish()
			helper_openers.erase(thread)


func _stop_ahead() -> void:
	ahead_lock.lock()
	ahead_stop = true
	ahead_lock.unlock()
	for thread: Thread in ahead_threads:
		thread.wait_to_finish()
	ahead_threads = []
	_join_openers(false)
	ahead_lock.lock()
	for v: Variant in ahead.values():  # prepared and not taken: their nodes freed
		if v is Array and not (v as Array).is_empty() and v[0] is Node:
			v[0].free()
		elif v is Node:
			v.free()
	ahead = {}
	ahead_queue = []
	ahead_lock.unlock()


func _ahead_work(i: int) -> void:
	var h: Object = helpers[i]
	while true:  # opening still (_open_helpers): waits for it
		ahead_lock.lock()
		var state := String(helper_state[i])
		var stop := ahead_stop
		ahead_lock.unlock()
		if state == "failed" or stop:
			return  # the folder cannot be opened: the main thread reads everything itself
		if state == "open":
			break
		OS.delay_msec(5)
	while true:
		ahead_lock.lock()
		if ahead_stop or ahead_next >= ahead_queue.size():
			ahead_lock.unlock()
			return
		var job: Array = ahead_queue[ahead_next]
		ahead_next += 1
		ahead_lock.unlock()
		var app := String(job[1])
		var anis: Array = []
		var actor_info: Dictionary = {}
		if job[0] == "actor":
			actor_info = h.call("actor_info", app) if h.call("has", app) else {}
			app = String(actor_info.get("appearance", ""))
			anis.append(_tagged_animation(actor_info, STANDING_TAGS))
			if int(actor_info.get("type", 0)) in [ACTOR_MONSTER, ACTOR_CRITTER]:
				anis.append(_tagged_animation(actor_info, MOVING_TAGS))
			# its Death too (a monster struck, a script's falling rocks): read at its first death it
			# held the frame up
			anis.append(_tagged_animation(actor_info, [TAG_DEATH]))
		if app.is_empty():
			continue
		if job[0] == "actor":
			for e: Array in _standing_particles(actor_info):
				if _ahead_claim("prt:" + String(e[0])):
					var prt: Dictionary = h.call("particle_info", String(e[0]))
					ahead_lock.lock()
					ahead["prt:" + String(e[0])] = prt
					ahead_lock.unlock()
		# Only data is made here (the files parsed, infos, decoded images): the meshes and animations
		# are built from them on the main thread. Building them here (GLTF scenes, their meshes) used
		# the rendering server from several threads at once, which now and then froze the loading of a
		# world for good or crashed it (a wrong RID); parsing the glTF (ModelLoader.parse_glb_buffer)
		# touches no server.
		var own: Variant = null
		if _ahead_claim("glb:" + app):
			own = _ahead_appearance(h, app, i)
		for ani: String in anis:  # its standing (and walking) animation, as _bound_animation makes them
			if ani.is_empty() or not _ahead_claim("ani:%s|%s" % [ani, app]):
				continue
			var made: Variant = [ModelLoader.parse_glb_buffer(h.call("animation_glb", ani, app)), h.call("animation_info", ani)]
			ahead_lock.lock()
			ahead["ani:%s|%s" % [ani, app]] = made
			ahead_lock.unlock()
		if own != null:
			ahead_lock.lock()
			ahead["glb:" + app] = own
			ahead_lock.unlock()


## A helper's reading of an appearance: its info and textures published at once, the bytes of its
## mesh returned (published by the caller, built into a scene on the main thread).
func _ahead_appearance(h: Object, app: String, _i: int) -> Array:
	ahead_lock.lock()
	ahead["info:" + app] = AHEAD_BUSY
	ahead_lock.unlock()
	var scene := ModelLoader.parse_glb_buffer(h.call("appearance_glb", app, false))
	var info: Dictionary = h.call("appearance_info", app)
	ahead_lock.lock()
	ahead["info:" + app] = info
	ahead_lock.unlock()
	var lightmaps := {}  # their texture_info too (its lightmap_v_scale, _lightmapped_material)
	for part: Dictionary in info.get("parts", []):
		for look_slots: Variant in part.get("slots", []):
			if look_slots is Dictionary and (look_slots as Dictionary).has(LIGHTMAP_SLOT):
				lightmaps[String(look_slots[LIGHTMAP_SLOT])] = true
	for name: String in lightmaps:
		if _ahead_claim("tinfo:" + name):
			var tinfo: Dictionary = h.call("texture_info", name) if h.call("has", name) else {}
			ahead_lock.lock()
			ahead["tinfo:" + name] = tinfo
			ahead_lock.unlock()
	for name: String in _textures_of(info):
		if not _ahead_claim("tex:" + name):
			continue
		var image: Image = h.call("texture", name) if h.call("has", name) else null
		var ready: Variant = null
		if image != null:
			var alpha := image.detect_alpha() != Image.ALPHA_NONE
			var grey: Variant = null if image.is_compressed() else _image_grey(image)
			image.generate_mipmaps()
			ready = [image, alpha, grey]
		ahead_lock.lock()
		ahead["tex:" + name] = ready
		ahead_lock.unlock()
	return scene


## Marks a key as being prepared; false when it is ready, being prepared or not to be prepared.
func _ahead_claim(key: String) -> bool:
	ahead_lock.lock()
	var free := not ahead.has(key) and not ahead_stop
	if free:
		ahead[key] = AHEAD_BUSY
	ahead_lock.unlock()
	return free


## The textures an appearance's parts name in any look (diffuse and every slot).
static func _textures_of(info: Dictionary) -> Array:
	var names := {}
	for part: Dictionary in info.get("parts", []):
		for d: String in part.get("diffuse", PackedStringArray()):
			if not d.is_empty():
				names[d] = true
		for look_slots: Variant in part.get("slots", []):
			if look_slots is Dictionary:
				for v: Variant in (look_slots as Dictionary).values():
					if v is String and not String(v).is_empty():
						names[v] = true
	return names.keys()


## What a helper prepared under `key`: waits while it is at work on it; null when no helper took it
## (the caller reads it itself). The key is taken out: it is used once (the caller caches it).
func _ahead_take(key: String) -> Variant:
	while true:
		ahead_lock.lock()
		var has := ahead.has(key)
		var v: Variant = ahead.get(key)
		if has and not (v is String and v == AHEAD_BUSY):
			ahead.erase(key)
		ahead_lock.unlock()
		if not has:
			return null
		if not (v is String and v == AHEAD_BUSY):
			return v
		OS.delay_msec(2)
		_loading_tick(float(menus.get("loading_done")))
	return null


## A texture of the game folder ready to draw: as a helper prepared it, else decoded here.
func _texture_ready(g: Object, name: String) -> Texture2D:
	var made: Variant = _ahead_take("tex:" + name)
	if made is Array:
		var texture := ImageTexture.create_from_image(made[0])
		texture.set_meta("alpha", made[1])
		if made[2] != null:
			texture.set_meta("grey", made[2])
		return texture
	var image: Image = g.call("texture", name) if g.call("has", name) else null
	return null if image == null else _uploaded(image)


## Work that would stop the frames for a second or more (reading a world, building the walkable
## map, decoding sound), run on a thread of its own while the loading screen goes on drawing. The work
## touches no node; the game folder (D3Game) is used by that thread alone meanwhile.
func _while_loading(work: Callable, done: float) -> Variant:
	if not menus.call("is_loading"):
		return work.call()
	var thread := Thread.new()
	if thread.start(work) != OK:
		return work.call()
	while thread.is_alive():
		OS.delay_msec(15)
		_loading_tick(done)
	return thread.wait_to_finish()


## --- Save points: the hero's progress through a world ---

var save_points: Array[Dictionary] = []  # {"position", "number" (tag 0x80a80), "quest_range"}
const SAVE_POINT_REACH := 8.0


## Each frame of play: a hero over a Savepoint marker it has not reached yet records it (the world and
## the number go to the hero's save, which places it there when it comes back) and is saved. Save
## points the game ties to a quest's state (a quest range: the end of a quest, an act's change) wait
## for the quests, which are not run yet.
func _check_save_points() -> void:
	if walker == null or save_points.is_empty() or current_hero.is_empty():
		return
	var world := String(current_hero.get("world", ""))
	var saved: Dictionary = current_hero.get("save_point", {})
	for sp: Dictionary in save_points:
		if not String(sp["quest_range"]).is_empty():
			continue
		var at: Vector3 = sp["position"]
		if Vector2(at.x, at.y).distance_to(Vector2(walker.position.x, walker.position.y)) > SAVE_POINT_REACH \
				or absf(at.z - walker.position.z) > 8.0:
			continue
		if String(saved.get("world", "")) == world and int(saved.get("number", -1)) == int(sp["number"]):
			return
		current_hero["save_point"] = {"world": world, "number": int(sp["number"])}
		_save_hero()
		_status(_word("Checkpoint Reached."))
		return


## A main quest complete: the hero's save point is cleared, as the game clears every hero's (the next
## game starts at the act's or the quest's start, not at a checkpoint inside the finished quest).
func _save_point_cleared(quest: String) -> void:
	if quests != null and (quests.get("act_of") as Dictionary).has(quest) and not current_hero.is_empty():
		current_hero.erase("save_point")


## --- Waypoints (waypoints.gd): reached by walking up to them, used to travel to any reached one ---

const WaypointsLib := preload("res://viewer/waypoints.gd")
var waypoint_panel: PanelContainer = null
var reached_waypoints: Array = []   # the level areas whose waypoint the hero has reached (saved)
var here_waypoints := {}            # level area -> the place of its waypoint in the world shown
var waypoints_all := false          # the developer tools' switch: every waypoint can be chosen
var arrival_waypoint := ""          # the level area the hero travels to, while its world is built
const WAYPOINT_REACH := 14.0        # how near the hero must come to a waypoint to reach it (ours)
## The game (D3_opis braki 48): in the campaign only the current act's waypoints can be chosen; the menu
## opens only with at least two of them found, the clicked one among them (else "no other
## waypoints"); a use locks portals and waypoints for PORTAL_LOCK (Portal Next Time, 30 ticks); the
## hero arrives on the waypoint marker, facing as it faces; a waypoint found in the level area the
## hero stands in becomes its last waypoint level area (kept with the hero).
const PORTAL_LOCK := 0.5
var here_waypoint_turns := {}       # level area -> the facing (Quaternion) of its waypoint marker
var portal_next_time := 0.0          # Portal Next Time: no portal or waypoint before it


## Whether a placed actor is a waypoint (Waypoint, Waypoint_Town, Waypoint_OldTristram and the like).
static func _is_waypoint(piece: Node3D) -> bool:
	return String(piece.get_meta("actor", "")).get_file().begins_with("Waypoint")


## The waypoints of the world being built: each campaign waypoint of an act that lies in this world,
## at the waypoint actor whose scene belongs to its level area (the scene's first level area that,
## else any of them). A town's waypoint (Waypoint_Town) counts as reached at once.
func _find_waypoints(g: Object, world: String, scenes: Array, marks: Array) -> void:
	if waypoint_panel.places.is_empty():
		waypoint_panel.places = WaypointsLib.read_places(g)
	var found: Array = []  # [position, level areas of its scene, is the town's]
	for m: Dictionary in marks:
		var actor := String(m.get("actor", "")).get_file()
		if not actor.begins_with("Waypoint") or int(m.get("scene", -1)) < 0 or int(m["scene"]) >= scenes.size():
			continue
		found.append([m["position"], (scenes[int(m["scene"])] as Dictionary).get("level_areas", []),
				actor.begins_with(TOWN_WAYPOINT), m.get("rotation", Quaternion.IDENTITY)])
	for p: Dictionary in waypoint_panel.places:
		if String(p["world"]) != world:
			continue
		var best: Array = []
		for f: Array in found:
			var areas: Array = f[1]
			if not areas.is_empty() and areas[0] == p["area"]:
				best = f
				break
			if best.is_empty() and areas.has(p["area"]):
				best = f
		if best.is_empty():
			continue
		here_waypoints[p["area"]] = best[0]  # a town's too: reached when the hero comes up to it
		here_waypoint_turns[p["area"]] = best[3]


## The level area and scene the hero stands in: the placed scene whose bounds hold it (the first, when
## bounds overlap). A change is said to the story (objectives 4 and 5) and the scripts (Player Entered
## Level Area), a few times a second.
var area_boxes: Array = []  # [AABB, level area path, scene path] of the world shown
var hero_area := ""
var hero_scene := ""
var _area_wait := 0.0


func _scene_box_at(at: Vector3) -> Array:
	for e: Array in area_boxes:
		var b: AABB = e[0]
		if at.x >= b.position.x and at.x <= b.end.x and at.y >= b.position.y and at.y <= b.end.y:
			return e
	return []


func area_at(at: Vector3) -> String:
	var e := _scene_box_at(at)
	return String(e[1]) if not e.is_empty() else ""


func _check_area(delta: float) -> void:
	_minimap_frame(false, delta)
	_area_wait -= delta
	if _area_wait > 0.0 or walker == null:
		return
	_area_wait = 0.25
	var e := _scene_box_at(walker.position)
	if e.is_empty():
		return
	# the music and ambience follow the scene the hero stands in (braki 67): its scene specification's,
	# else the world's (audio.gd scene_sound)
	if e.size() > 4 and world_sound_on:
		audio.call("scene_sound", String(e[3]), String(e[4]))
	if current_hero.is_empty() or scripting.get("g") == null:
		return
	if String(e[2]) != hero_scene:
		hero_scene = String(e[2])
		scripting.call("entered_scene", hero_scene)
	if not String(e[1]).is_empty() and String(e[1]) != hero_area:
		hero_area = String(e[1])
		scripting.call("entered_area", hero_area)


## The story has gone on into another act (D3_opis braki 49): the act does not change by itself. The
## change is due (kept with the hero) until the hero operates an Act Transition Object (gizmo type
## 62, the one the story places at the act's end); a solo hero has opted in at once, so the change
## follows without the globals' countdown (act_transition_time, for games of more players). Then the
## hero goes to the act's current start location: the first of the Act record's start overrides whose
## quest range holds now and which names a start world, else its default start location. Ours: when
## no such object stands in the hero's world ACT_OBJECT_WAIT seconds after the change fell due (one
## the scripts place, our build may lack), the change happens as before, at once. ACT_START_WORLDS
## (ours, the quest audit's reading: Act V begins on the overlook, the only way into x1_westm_intro)
## is used only when no override holds.
const ACT_START_WORLDS := {4: "Worlds\\X1_Westmarch_Overlook_D.wrl"}
const GIZMO_ACT_TRANSITION := 62
const ACT_OBJECT_WAIT := 3.0
var act_object_used_at := -INF  # when the hero last operated an Act Transition Object


## An act's end the game sends itself (Act4Done once Diablo is dead, Act5Done once Malthael is):
## sent ACT_END_WAIT seconds later (his death plays; ours), unless the story has moved on meanwhile.
const ACT_END_WAIT := 8.0


func _act_end_due(event: String) -> void:
	get_tree().create_timer(ACT_END_WAIT).timeout.connect(func() -> void:
		if quests != null and (quests.call("act_ends_waiting") as Array).has(event):
			quests.call("happened", "event", event))


## The story's last quest done (Malthael's, no act after it): the hero goes to that act's town.
func _story_over(quest: String) -> void:
	var story: Array = quests.get("story")
	if story.is_empty() or quest != String(story[-1]) or current_hero.is_empty():
		return
	var town := String(_town_of_act(int((quests.get("act_of") as Dictionary).get(quest, _hero_act()))).get("world", ""))
	if not town.is_empty() and town != String(current_hero.get("world", "")):
		_take_way.call_deferred({"worlds": [town], "entrance": -1, "position": Vector3.ZERO})


func _on_act_reached(act: int) -> void:
	if current_hero.is_empty() or act < 0 or act >= (quests.get("act_starts") as Array).size():
		return
	current_hero["act_change_due"] = act
	if _now() - act_object_used_at < ACT_OBJECT_WAIT:  # the object's use ended the act's last quest
		_change_act(act)
		return
	_save_hero()
	get_tree().create_timer(ACT_OBJECT_WAIT).timeout.connect(_act_change_unless_object)


## An Act Transition Object operated: the act change due happens (solo: at once).
func _act_object_used() -> void:
	act_object_used_at = _now()
	if current_hero.has("act_change_due"):
		_change_act.call_deferred(int(current_hero["act_change_due"]))


## Ours: a due act change with no Act Transition Object in the hero's world happens at once.
func _act_change_unless_object() -> void:
	if current_hero.is_empty() or not current_hero.has("act_change_due"):
		return
	for piece: Variant in world_actors:
		if is_instance_valid(piece) and _gizmo_of(piece) == GIZMO_ACT_TRANSITION:
			_status(_word("Act complete"))
			return  # the hero goes to it
	_change_act(int(current_hero["act_change_due"]))


## The act change: the hero taken to the act's current start location.
func _change_act(act: int) -> void:
	if current_hero.is_empty() or int(current_hero.get("act_change_due", -1)) != act:
		return
	current_hero.erase("act_change_due")
	if int(current_hero.get("act", -1)) != act:  # a campaign act change: the new act's films (_act_films)
		act_films_due = act + 1
	current_hero["act"] = act
	var start := _act_start(act)
	_status("%s" % WaypointsLib.ACT_WORDS[act])
	if String(start["world"]).is_empty():
		return
	_take_way({"worlds": [String(start["world"])], "entrance": int(start["entrance"]), "position": Vector3.ZERO})


## An act's current start location: {"world", "entrance"} (act_info start_overrides, else the default).
func _act_start(act: int) -> Dictionary:
	var g := _native_game()
	if g != null and act >= 0 and act < QuestsLib.ACTS.size():
		var info: Dictionary = g.call("act_info", QuestsLib.ACTS[act])
		for o: Dictionary in info.get("start_overrides", []):
			if not String(o["world"]).is_empty() and _range_holds(String(o["quest_range"])):
				return {"world": String(o["world"]), "entrance": int(o["entrance"])}
	if ACT_START_WORLDS.has(act):
		return {"world": String(ACT_START_WORLDS[act]), "entrance": -1}
	var starts: Array = quests.get("act_starts")
	var start: Dictionary = starts[act] if act >= 0 and act < starts.size() else {}
	return {"world": String(start.get("world", "")), "entrance": int(start.get("entrance", -1))}


## Each frame of play: a waypoint the hero comes up to is reached.
func _check_waypoints() -> void:
	if walker == null or here_waypoints.is_empty() or current_hero.is_empty():
		return
	_reach_waypoints(walker.position)


## The waypoints near `at` become reached (said on the status line and saved).
func _reach_waypoints(at: Vector3) -> void:
	for area: String in here_waypoints:
		var w: Vector3 = here_waypoints[area]
		if reached_waypoints.has(area) or _flat_distance(w, at) > WAYPOINT_REACH or absf(w.z - at.z) > 20.0:
			continue
		reached_waypoints.append(area)
		if hero_area == area:
			current_hero["last_waypoint_area"] = area  # where a death or a town portal falls back to
		_status(_word_filled("Waypoint {s1} found!", [waypoint_panel.call("area_name", area)]))
		if not current_hero.is_empty():
			_save_hero()


## The level area of the waypoint the hero stands nearest to in this world ("" far from any).
func _waypoint_here() -> String:
	var best := ""
	var near := WAYPOINT_REACH * 2.0
	for area: String in here_waypoints:
		if walker != null and _flat_distance(here_waypoints[area], walker.position) < near:
			near = _flat_distance(here_waypoints[area], walker.position)
			best = area
	return best


func _open_waypoints() -> void:
	var g := _native_game()
	if g == null:
		return
	var free := waypoints_all or adventure_mode
	var act := -1 if free else _hero_act()
	if not free:  # the campaign: this act's waypoints, two found at least, the one used among them
		var found := 0
		var here := _waypoint_here()
		for p: Dictionary in waypoint_panel.places:
			if int(p["act"]) == act and reached_waypoints.has(p["area"]):
				found += 1
		if found < 2 or (not here.is_empty() and not reached_waypoints.has(here)):
			_status(_word("There are no other waypoints."))
			return
	waypoint_panel.set("only_act", act)
	waypoint_panel.set("notes", _bounty_notes(g) if adventure_mode else {})
	waypoint_panel.call("open", g, name_locale, reached_waypoints, waypoints_all or adventure_mode, _waypoint_here())


## Travels to a waypoint: in this world the hero is moved there; another world is built and the hero
## appears beside its waypoint (or at the world's start when our build has no such waypoint actor).
func _travel_to_waypoint(place: Dictionary) -> void:
	var world := _mode_world(String(place["world"]))
	var area := String(place["area"])
	if current_hero.is_empty() or walker == null:
		_status("waypoints are used by a hero being played")
		return
	if _now() < portal_next_time:
		return
	portal_next_time = _now() + PORTAL_LOCK
	if world == String(current_hero.get("world", "")) and here_waypoints.has(area):
		walker.position = walk_map.centre_of(walk_map.nearest_walkable(here_waypoints[area], 60))
		var q: Variant = here_waypoint_turns.get(area, null)
		if q is Quaternion or q is Vector4:
			walker.rotation.z = 2.0 * atan2(float(q.z), float(q.w))
		walk_path = PackedVector3Array()
		use_target = null
		attack_target = null
		_status(String(waypoint_panel.call("area_name", area)))
		return
	if _buildable([world]).is_empty():
		_status("%s: this world cannot be built yet" % world.get_file().get_basename())
		return
	menus.call("show_loading", "", _loading_act(world))
	await get_tree().process_frame
	await get_tree().process_frame
	_save_hero()
	current_hero["came_from"] = String(current_hero.get("world", ""))
	current_hero["world"] = world
	current_hero["started"] = true
	arrival_waypoint = area
	_play_hero(current_hero)
	arrival_waypoint = ""
	ways_armed = false


## --- Ways between worlds: portals, gates, doors and cellar entrances leading to another world ---

var ways: Array[Dictionary] = []    # {"position", "worlds" (the destinations, in marker order), "entrance"}
var arrival_entrance := -1          # the entrance the hero comes through, while the next world is built
const TAG_PORTAL_TAKEN_ANIM := 0x80e00  # marker tag Portal Taken Anim Tag (d3sno cov_tags)
var arrive_tag := 0                 # that anim tag, played on the hero once the world is shown
var ways_armed := true              # false after arriving, until the hero steps away from every way
var world_builds := {}              # world -> whether it has scenes to build (generated worlds have none)
const WAY_REACH := 6.0              # how near the hero must come to a way to take it


## The markers the campaign has: a labelled marker set (conditional, made only while its label is
## active) that holds an adventure mode actor (x1_OpenWorld, AdventureMode, the rifts' X1_LR_) is the
## adventure mode's, and all of it is left out (in New Tristram: Tyrael of Heaven, Lorath Nahr, the
## random item NPC, the rift obelisks). Our reading: the label's name is not in the game balance's
## label table, so the set is known by what it holds.
const ADVENTURE_ACTOR_WORDS := ["openworld", "adventuremode", "x1_lr_"]


func _campaign_marks(marks: Array) -> Array:
	if adventure_mode:  # Adventure Mode: its own actors stay
		return marks
	var adventure := {}
	for m: Dictionary in marks:
		var label := int(m.get("label", -1))
		if label == -1 or adventure.has(label):
			continue
		var actor := String(m.get("actor", "")).get_file().to_lower()
		if ADVENTURE_ACTOR_WORDS.any(func(word: String) -> bool: return actor.contains(word)):
			adventure[label] = true
	if adventure.is_empty():
		return marks
	# a way to another world stays: the label of Bastion's Keep holds its campaign exits (the
	# ramparts, the inn) beside the adventure mode's actors (the quest audit's finding)
	return marks.filter(func(m: Dictionary) -> bool:
		return not adventure.has(int(m.get("label", -1))) or not String(m.get("dest_world", "")).is_empty())


## A marker with a destination world (tags Specified World, Entrance Name To Find): its destination
## added to the way at its place (some places stack several, one per quest state). Left out: those
## tagged Disabled in Story Mode Games (0x806) and those of the adventure mode's quest range
## (x1_OpenWorld), the campaign being what is played.
func _add_way(m: Dictionary) -> void:
	var tags: Dictionary = m.get("tags", {})
	if not adventure_mode and (int(tags.get(0x806, 0)) != 0 or String(m.get("quest_range", "")).contains("OpenWorld")):
		return
	var at: Vector3 = m["position"]
	var area := _way_area(m)
	for w: Dictionary in ways:
		if (w["position"] as Vector3).distance_to(at) < 1.0:
			if not (w["worlds"] as Array).has(m["dest_world"]):
				w["worlds"].append(m["dest_world"])
			w["area"] = maxf(float(w.get("area", WAY_CLICK)), area)
			return
	ways.append({"position": at, "worlds": [m["dest_world"]], "entrance": int(m.get("entrance", -1)),
			"area": area, "actor": String(m.get("actor", "")), "encounter": String(m.get("encounter", ""))})


## How far from a way's place a click on the ground takes it: the size of its marker's actor (the
## portal's box or cylinder, by the marker's scale: a gate's opening, a cave mouth, a stair's
## landing) and WAY_MARGIN more, at least WAY_CLICK and at most WAY_AREA_MAX (ours).
const WAY_AREA_MAX := 14.0
const WAY_MARGIN := 2.0
const WAY_HEIGHT := 10.0  # game units: how high a way's opening reaches on the screen (ours)


## The way whose opening is under the pointer: on the screen, a column from its place up WAY_HEIGHT
## and as wide as its area (a click on an arch lands on the ground behind it); the nearest such.
func _way_on_screen(at: Vector2) -> Dictionary:
	if camera == null or walker == null or walker.get_parent() == null:
		return {}
	var space := (walker.get_parent() as Node3D).global_transform
	var best := {}
	var best_d := INF
	for w: Dictionary in ways:
		if _way_shut(w):
			continue
		var foot: Vector3 = space * (w["position"] as Vector3)
		if camera.is_position_behind(foot):
			continue
		var p := w["position"] as Vector3
		var a := camera.unproject_position(foot)
		var b := camera.unproject_position(space * (p + Vector3(0, 0, WAY_HEIGHT)))
		var side := camera.unproject_position(space * (p + Vector3(float(w.get("area", WAY_CLICK)), 0, 0)))
		var d := Geometry2D.get_closest_point_to_segment(at, a, b).distance_to(at)
		if d < maxf(a.distance_to(side), PICK_PIXELS) and d < best_d:
			best = w
			best_d = d
	return best


func _way_area(m: Dictionary) -> float:
	var g := _native_game()
	var actor := String(m.get("actor", ""))
	if g == null or actor.is_empty() or not g.call("has", actor):
		return WAY_CLICK
	var info: Dictionary = g.call("actor_info", actor)
	var ext: Vector3 = info.get("box_extent", Vector3.ZERO)
	var r := maxf(float(info.get("cylinder_radius", 0.0)), maxf(absf(ext.x), absf(ext.y)))
	return clampf(r * float(m.get("scale", 1.0)) + WAY_MARGIN, WAY_CLICK, WAY_AREA_MAX)


## Each frame of play: a hero sent to a way (a click close to it) goes through it when it gets there.
func _check_ways() -> void:
	if walker == null or ways.is_empty() or current_hero.is_empty() or menus.call("is_open"):
		return
	if way_target.is_empty() or not ways.has(way_target):
		way_target = {}
		return
	var near := way_target
	if _way_shut(near):  # its door closed again (or not opened yet): not taken
		way_target = {}
		return
	var at: Vector3 = near["position"]
	if Vector2(at.x, at.y).distance_to(Vector2(walker.position.x, walker.position.y)) >= _way_reach(near) \
			or absf(at.z - walker.position.z) >= 20.0:  # a ladder's way stands at its top
		return
	way_target = {}
	var falls := _collapse_near(near)
	if falls > 0.0:  # the floor gives way first: the hero is taken when it has fallen in
		walk_path = PackedVector3Array()
		get_tree().create_timer(falls).timeout.connect(func() -> void:
			if walker != null and is_instance_valid(walker) and ways.has(near):
				_take_way(near))
		return
	_take_way(near)


## The hero come through a way whose start location has a Portal Taken Anim Tag: that animation of its
## anim set played once when the loading screen has gone (Jump Down Land: it drops into the cathedral).
## Level areas (LevelArea .lvl, level_areas.gd): read once by name, an override followed (a level
## area may take its spawns or its gizmo spawns from another).
const LevelAreas := preload("res://viewer/level_areas.gd")
var level_area_cache := {}
var population_due := {}  # {"world", "areas"} of a world not yet peopled
var gizmo_spawned := 0     # gizmo location markers the world's level areas made into actors
const DENSITY_SQUARES := 1600.0  # spawnable navigation squares of a scene a density of 1.0 is one pack in
const NAV_SQUARE := 2.5          # game units: the side of those squares (a scene's navigation grid)
const SCENE_SQUARES_MOST := 45000  # a scene's squares counted, at most
const DENSITY_MOST := 10.0       # a group's density, its farming multiplier taken in, at most
const FARMING_LEVEL := 24        # the monster level from which the farming multipliers count
const SPOT_TRIES := 60           # tries at a pack's spot before the pack is dropped
const SPOT_EASY_OUTS := 40       # of which, at most, a square too near the scene's edge tried again
const SPOT_ROOM := 1.25          # game units: the room a pack's spot needs (the spawn-area test's radius)
const SPOT_REACH := 25.0         # game units: a free spot looked for this far from the square tried
const PACK_HUDDLE := 3.0         # game units: champions, and minions with no spread, stand this near their spot (ours)
const GIZMO_LOCATION_LAST := 101


func _level_area(g: Object, name: String, follow := "") -> Dictionary:
	if not level_area_cache.has(name):
		var path := "LevelArea\\" + name + ".lvl"
		level_area_cache[name] = LevelAreas.parse(g.call("read", path)) if g.call("has", path) else {}
	var v: Dictionary = level_area_cache[name]
	if not follow.is_empty() and int(v.get(follow, 0)) > 0:
		var other := String(g.call("sno_name", LevelAreas.GROUP_AREA, int(v[follow])))
		if not other.is_empty() and other != name:
			return _level_area(g, other)
	return v


## The menus' music (audio.gd menu_music) while a start screen or the loading screen is up.
func _menu_music() -> void:
	if audio == null or bool(audio.get("menu_on")) or game.game_dir.is_empty():
		return
	if menus.call("is_loading"):  # (over the start screens while a hero's world is built)
		if not world_sound_on:  # not once the new world's sound has started
			audio.call("menu_music", _native_game())
	elif menus.start.is_visible_in_tree() or menus.heroes_screen.is_visible_in_tree() or menus.create_screen.is_visible_in_tree():
		world_sound_on = false
		audio.call("menu_music", _native_game())


## A button's sounds (audio.gd): a click when pressed (the start screens' own click in the menus),
## and in the menus a light sound when the pointer comes onto it.
func _sound_button(n: Node) -> void:
	if not n is BaseButton or n.has_meta("sounded"):
		return
	var b := n as BaseButton
	b.set_meta("sounded", true)
	b.pressed.connect(func() -> void:
		_ui_sound(AudioLib.MENU_CLICK if menus != null and menus.is_ancestor_of(b) else AudioLib.CLICK))
	b.mouse_entered.connect(func() -> void:
		if menus != null and menus.is_ancestor_of(b) and not b.disabled:
			_ui_sound(AudioLib.HOVER))


func _ui_sound(sound: String) -> void:
	if audio == null:
		return
	if audio.get("g") == null:
		if game.game_dir.is_empty():
			return
		audio.set("g", _native_game())
	audio.call("play_sound", sound)


## The rank of a foe: what the population made it (champion, rare, minion), else what its monster file
## says (boss, unique), else "".
func _rank(piece: Node3D) -> String:
	if piece.has_meta("rank"):
		return String(piece.get_meta("rank"))
	var actor := String(piece.get_meta("actor", ""))
	if not monster_specs.has(actor) and not _foe(piece):  # _foe reads the monster's file once
		return ""
	var spec: Array = monster_specs.get(actor, [])
	return ElitesLib.rank_of_flags(int(spec[4])) if spec.size() > 4 and bool(spec[0]) else ""


## A foe's life maximum: its monster's (by level and Health modifier 4, plus its roll over the level's
## life spread times its HP range modifier 7; a champion's, a rare's and a minion's by its monster
## file's life factor for the rank instead, and its spread over the level's life spread, where its
## roll falls; the roll, meta "life_roll", made once), the difficulty's (a greater rift's tier's), the
## console health scalar at the monsters' level, its rank's (life_scale: the elite scalar).
const MOD_HP_RANGE := 7
func _life_top(piece: Node3D) -> float:
	_foe(piece)  # the monster's numbers, read once
	var scale := float(piece.get_meta("life_scale", 1.0))
	if not piece.has_meta("life_scale") and _rank(piece) in [ElitesLib.UNIQUE, ElitesLib.BOSS]:
		var params := _tuning_params(true)
		scale = float(params.get("unique_boss_hp", 0.0)) if float(params.get("unique_boss_hp", 0.0)) > 0.0 else 1.0
	var lv := monster_level() - 1
	if not piece.has_meta("life_roll"):
		piece.set_meta("life_roll", randf())
	var spec: Array = monster_specs[piece.get_meta("actor")]
	var mods: PackedFloat32Array = spec[5]
	var range_mod: float = maxf(mods[MOD_HP_RANGE], 0.0) if mods.size() > MOD_HP_RANGE else 0.0
	var base := monster_health[lv] * float(spec[1])
	if lv < monster_health_delta.size():
		base += monster_health_delta[lv] * range_mod * float(piece.get_meta("life_roll"))
	if piece.has_meta("rank_life"):
		var rl: Array = piece.get_meta("rank_life")
		var spread := monster_health_delta[lv] * float(rl[1]) if lv < monster_health_delta.size() else 0.0
		base = monster_health[lv] * float(rl[0]) + spread * float(piece.get_meta("life_roll", 0.0))
	return maxf(1.0, base) * _scalar("health") * _console_scalar(monster_console_health) * scale


## The bar at the top for a creature hit: its name, life, and (elites, uniques, bosses) colour, affixes.
## A blow's life change on `piece`: the top bar shows the targeted monster, not the one last hit (braki
## 53, _target_bar); a shown monster that dies leaves the bar at once.
func _show_target(piece: Node3D, life: float, top: float) -> void:
	if life <= 0.0 and piece == bar_piece:
		bar_piece = null
		hud.set_target("", 0.0, top)


## The monster bar at the top (braki 53): it shows the monster the hero targets (with the mouse: the
## hostile creature under the pointer, set when it is highlighted, cleared when the highlight leaves),
## else the boss slot (ours: a boss within BOSS_NEAR stands in for the game's Using_Bossbar); none while
## a full-screen menu is open. The frame: normal monsters the normal bar; champions and rare minions the
## "minion" bar; rares, uniques and bosses the "special" bar. The fill is life / maximum, never below 1 %
## while alive. The name: white for normal monsters and rare minions, the rank's colour for champions,
## plain yellow for rares, the unique/boss colour (ElitesLib.COLOURS, ours: the font colour table's
## "bonus" and "epic" colours are not in the data) for uniques and bosses. The line under it: _bar_line.
var bar_piece: Node3D = null   # the monster the bar shows
var boss_piece: Node3D = null  # the boss slot's monster (_watch_boss)
const BAR_MIN := 0.01
const BAR_FRAMES := {"": "normal", "champion": "minion", "minion": "minion", "rare": "special",
		"unique": "special", "boss": "special"}
func _target_bar() -> void:
	if hud == null:
		return
	var piece: Node3D = null
	if _bar_worthy(hovered):
		piece = hovered
	elif _bar_worthy(boss_piece):
		piece = boss_piece
	if menus != null and bool(menus.call("is_open")):
		piece = null
	if piece == null:
		if bar_piece != null:
			hud.set_target("", 0.0, 1.0)
		bar_piece = null
		return
	bar_piece = piece
	var top := _life_top(piece)
	var life := float(piece.get_meta("life", top))
	var rank := _rank(piece)
	var colour: Color = Color.YELLOW if rank == ElitesLib.RARE else Color.WHITE if rank in ["", ElitesLib.MINION] \
			else ElitesLib.COLOURS.get(rank, Color.WHITE)
	hud.set_target(_creature_name(piece), maxf(life, top * BAR_MIN), top, colour, _bar_line(piece, rank),
			rank == ElitesLib.BOSS, rank, String(BAR_FRAMES.get(rank, "special")))


## Floating health bars over actors (braki 83): the console's Gameplay options "Monster Health Bars"
## (monster_health_bars), "Player Health Bars" (player_health_bars) and "Player Names" (player_names),
## all off by default; the numbers on the bars (health_bar_numbers) are a fourth preference, off, with
## no checkbox. Each frame, in this order (hud.gd set_health_bars hands the slots out so): every hostile
## monster (_foe: alive, hostile), shown, in line of sight (_in_sight), its life above 0; then the hero
## when not hidden, its bar with player bars on, its name with player names on (the hero's name: the
## account's is not ours). The hero's pets with the console flag "show health bar with owner": none of
## the engine's. The point: the actor's hp_aura hardpoint, else its place raised by its collision
## cylinder's height + 1; off screen, no bar. Fill: current / maximum life. Text: the name, then with
## the numbers "(current / maximum)", thousands grouped (by commas: ours), the current at least 1.
const HEALTH_BAR_OPTIONS := {"monster_health_bars": false, "player_health_bars": false, "player_names": false,
		"health_bar_numbers": false}
const HEALTH_BAR_MOST := 256
const HEALTH_LIFE_LEAST := 0.000001
var health_bar_options := {}   # option -> on, read once (cleared when one changes)
var bar_heights := {}          # actor -> its collision cylinder's height (actor_info), read once


func _health_bars() -> void:
	if hud == null:
		return
	if health_bar_options.is_empty():
		for k: String in HEALTH_BAR_OPTIONS:
			health_bar_options[k] = bool(_setting(k, HEALTH_BAR_OPTIONS[k]))
	var bars: Array = []
	var monsters := bool(health_bar_options["monster_health_bars"])
	var players := bool(health_bar_options["player_health_bars"])
	var names := bool(health_bar_options["player_names"])
	var numbers := bool(health_bar_options["health_bar_numbers"])
	var hero := walker != null and is_instance_valid(walker) and walker.is_inside_tree() and camera != null
	if hero and monsters:
		for p: Variant in world_actors:
			if bars.size() >= HEALTH_BAR_MOST:
				break
			if not is_instance_valid(p):
				continue
			var piece := p as Node3D
			if piece == walker or not piece.is_inside_tree() or not piece.is_visible_in_tree() or not _foe(piece):
				continue
			var top := _life_top(piece)
			var now_life := float(piece.get_meta("life")) if piece.has_meta("life") else top
			if now_life < HEALTH_LIFE_LEAST or top <= 0.0:
				continue
			var at: Variant = _health_point(piece)
			if at == null or not _in_sight(piece):
				continue
			bars.append([at, now_life / top, false, true, _health_numbers(now_life, top) if numbers else ""])
	if hero and (players or names) and _now() >= hero_hidden_until and life >= HEALTH_LIFE_LEAST:
		var at: Variant = _health_point(walker)
		if at != null:
			var said := PackedStringArray()
			if names:
				said.append(String(current_hero.get("name", "")))
			if numbers and players:
				said.append(_health_numbers(life, life_max))
			bars.append([at, life / life_max if life_max > 0.0 else 0.0, true, players,
					" ".join(said).strip_edges()])
	hud.call("set_health_bars", bars)


## Where an actor's floating bar is centred on the screen (null: off the screen or behind the camera).
func _health_point(piece: Node3D) -> Variant:
	var app := String(hero_info.get("appearance", "")) if piece == walker else String(piece.get_meta("app", ""))
	var g := _native_game()
	var world := Vector3.ZERO
	var aura := false
	if not app.is_empty() and g != null and (app_hardpoints.has(app) or bool(g.call("has", app))):
		var local := _hardpoint_position(g, app, AURA_HARDPOINT)
		if (app_hardpoints[app] as Dictionary).has(AURA_HARDPOINT):
			world = piece.to_global(local)
			aura = true
	if not aura:
		var height := FLOAT_NO_AURA - 1.0  # (no actor read: ours)
		if piece == walker:
			height = float(hero_info.get("cylinder_height", height))
		else:
			var actor := String(piece.get_meta("actor", ""))
			if not bar_heights.has(actor):
				bar_heights[actor] = float((g.call("actor_info", actor) as Dictionary).get("cylinder_height", height)) \
						if g != null and not actor.is_empty() else height
			height = float(bar_heights[actor])
		world = piece.to_global(Vector3(0, 0, height + 1.0))
	if camera.is_position_behind(world):
		return null
	var at := camera.unproject_position(world)
	if not get_viewport().get_visible_rect().has_point(at):
		return null
	return at


## "(current / maximum)" with the thousands grouped, the current at least 1.
static func _health_numbers(now_life: float, top: float) -> String:
	var parts: Array = []
	for v: int in [maxi(1, int(now_life)), int(top)]:
		var digits := "%d" % v
		var out := ""
		while digits.length() > 3:
			out = "," + digits.right(3) + out
			digits = digits.left(-3)
		parts.append(digits + out)
	return "(%s / %s)" % parts


func _bar_worthy(piece: Node3D) -> bool:
	return piece != null and is_instance_valid(piece) and piece.visible and piece.get_meta("creature", false) \
			and not piece.get_meta("dead", false) and _foe(piece)


## The line under a monster's name on the bar (braki 53): a normal monster's type (Undead, Demon, Beast,
## Human...: the MonsterTypes string list under the type's name, ours); an elite's shown affixes by
## their MonsterAffixNames labels, a rare minion's "<affix>_Minion" label first and then the word
## "Minion"; uniques and bosses their flavor text (not read: none). Two spaces apart. When that is empty:
## its resistances, "Resistance_<kind>" of the General list for each kind its resistance is above 0
## (immunities are not read).
const MONSTER_TYPE_NAMES := ["Undead", "Demon", "Beast", "Human", "Breakable", "Scenery", "Ally", "Team", "Helper",
		"CorruptedAngel", "Pandemonium", "Adria", "Blood Golem"]
var bar_lists := {}   # string list name -> its texts by label hash
var bar_types := {}   # actor -> its monster type (-1 none)
func _bar_text(list: String, label: String) -> String:
	var g := _native_game()
	if g == null:
		return ""
	if not bar_lists.has(list):
		bar_lists[list] = ElitesLib._list(g, list, name_locale)
	return String((bar_lists[list] as Dictionary).get(ElitesLib._hash(label), ""))


func _bar_line(piece: Node3D, rank: String) -> String:
	var parts: Array = []
	if rank.is_empty():
		var actor := String(piece.get_meta("actor", ""))
		if not bar_types.has(actor):
			var g := _native_game()
			var mon := String((g.call("actor_info", actor) as Dictionary).get("monster", "")) if g != null else ""
			bar_types[actor] = int((g.call("monster_info", mon) as Dictionary).get("type", -1)) if not mon.is_empty() else -1
		var t := int(bar_types[actor])
		if t >= 0 and t < MONSTER_TYPE_NAMES.size():
			var word := _bar_text("MonsterTypes", MONSTER_TYPE_NAMES[t])
			if not word.is_empty():
				parts.append(word)
	elif rank not in [ElitesLib.UNIQUE, ElitesLib.BOSS]:
		var keys: Array = piece.get_meta("affix_keys", [])
		var texts: Array = piece.get_meta("affixes", [])
		for i in texts.size():
			var text := String(texts[i])
			if rank == ElitesLib.MINION and i < keys.size():
				var own := _bar_text("MonsterAffixNames", String(keys[i]) + "_Minion")
				text = own if not own.is_empty() else text
			parts.append(text)
		if rank == ElitesLib.MINION and not parts.is_empty():
			var word := _bar_text("MonsterAffixNames", "Minion")
			parts.append(word if not word.is_empty() else "Minion")
	var line := "  ".join(parts)
	if line.is_empty():
		for k: String in RESIST_KINDS:
			if monster_resistance(piece, k) > 0.0:
				var word := _bar_text("General", "Resistance_" + k.capitalize())
				if not word.is_empty():
					parts.append(word)
		line = "  ".join(parts)
	return line


const ELITE_KILLED := "Sound\\UI_Elite_Killed.snd"


## A boss near the hero, alive and in sight: its bar stays at the top (a big one) while it is near.
const BOSS_NEAR := 70.0  # game units (ours)
var boss_clock := 0.0
func _watch_boss(delta: float) -> void:
	boss_clock -= delta
	if boss_clock > 0.0 or walker == null or hud == null or menus.call("is_loading"):
		return
	boss_clock = 0.25
	var near := walker.position
	for piece: Node3D in world_actors:
		if not is_instance_valid(piece):
			continue
		var at := piece.position  # the distance first: the cheapest test
		if Vector2(at.x - near.x, at.y - near.y).length_squared() > BOSS_NEAR * BOSS_NEAR:
			continue
		if not piece.visible or piece.get_meta("dead", false) or not piece.get_meta("creature", false):
			continue
		if not _foe(piece) or _rank(piece) != ElitesLib.BOSS:
			continue
		boss_piece = piece  # the boss slot (_target_bar)
		return
	boss_piece = null


## A monster of a pack made an elite: its rank, name and affixes; its life (its monster file's for the
## rank, times the elite scalar) scaled; the attributes its affixes and its rank's base row set at the
## monster level (ElitesLib attributes_of, meta "affix_attributes"; a rare minion's from their minion
## lists): Movement_Scalar its speed (1 + it, at least 0.1; ours: the monster's own taken as 1),
## Attacks_Per_Second_Bonus its attack speed (_monster_attack_speed), Minion_Count_Bonus_Percent a
## rare's minion count (_populate), the rest kept. No rank damage multiplier (the game has none). Ours:
## Fast's speed and Juggernaut's life (their on-spawn powers are not run); a light of its rank's colour
## at its feet (as the game's glow). The affixes' on-spawn powers are not started.
func _make_elite(piece: Node3D, rank: String, rolled: Array, name := "") -> void:
	var scale: Array = (ElitesLib.SCALES[rank] as Array).duplicate()
	var params := _tuning_params(true)
	var elite_hp := float(params.get("elite_hp", 0.0))  # the globals' elite life scalar of the difficulty
	var g := _native_game()
	var life: Array = (_monster_spawns(g, String(piece.get_meta("actor", ""))).get("rank_life", []) as Array) if g != null else []
	var at := int(ElitesLib.RANK_LIFE.get(rank, -1))
	if at >= 0 and at + 1 < life.size() and float(life[at]) > 0.0:  # the monster file's life for the rank
		piece.set_meta("rank_life", [float(life[at]), maxf(float(life[at + 1]), 0.0)])
		piece.set_meta("life_roll", randf())
		scale[0] = elite_hp if elite_hp > 0.0 else 1.0
	elif rank in [ElitesLib.CHAMPION, ElitesLib.RARE] and elite_hp > 0.0:
		scale[0] = elite_hp
	piece.set_meta("rank", rank)
	piece.set_meta("affixes", ElitesLib.shown_names(rolled))  # the Shown ones (a hidden one has no name)
	piece.set_meta("life_scale", float(scale[0]))
	piece.set_meta("pack", pack_count)
	piece.set_meta("affix_keys", rolled.map(func(a: Dictionary) -> String: return String(a["key"])))
	var rows: Array = rolled.duplicate()
	var base: Dictionary = elites.call("base_row", rank) if elites != null else {}
	if not base.is_empty():
		rows.push_front(base)
	var attrs := ElitesLib.attributes_of(g, rows, monster_level(), rank == ElitesLib.MINION)
	piece.set_meta("affix_attributes", attrs)
	piece.set_meta("speed", maxf(0.1, 1.0 + float(attrs.get("Movement_Scalar", 0.0))))
	for a: Dictionary in rolled:
		if String(a["key"]) == ElitesLib.FAST:
			piece.set_meta("speed", float(piece.get_meta("speed", 1.0)) * ElitesLib.FAST_SPEED)
		if String(a["key"]) == ElitesLib.JUGGERNAUT:
			piece.set_meta("life_scale", float(scale[0]) * ElitesLib.JUGGERNAUT_LIFE)
	if not name.is_empty():
		piece.set_meta("elite_name", name)
	if affix_powers != null:
		affix_powers.call("register", piece)
	if rank != ElitesLib.MINION:
		var glow := OmniLight3D.new()
		glow.light_color = ElitesLib.COLOURS[rank]
		glow.light_energy = 2.0
		glow.omni_range = 7.0
		glow.shadow_enabled = false
		glow.position = Vector3(0, 0, 2.0) / maxf(piece.basis.x.length(), 0.01)
		piece.add_child(glow)


## A world's monsters, by its level areas' spawn populations (LevelArea .lvl): each area picks one
## population by weight, that its spawn groups by type (pick counts) among those whose condition is met
## (_spawn_condition_met). Then each placed scene, for the level area its ground is in: every density
## group, by its chance (rolled again in each scene), spawns its density (times the population's
## farming density multiplier from monster level 24, at most 10) times the scene's spawnable squares
## over 1600 packs (the whole part, and one more by the fraction); an exact group spawns its count of
## packs once a world, each in a scene of its level area (the next scenes tried when one has no room).
## A pack stands at a spot picked in its scene (_pack_spot), or is dropped; it is the group's monsters
## in order, each a count between its fewest and most (normal ones times the farming multipliers from
## level 24), spread around the spot: a champion item is instead one of its monster file's champion
## groups by weight (champions sharing their affixes), and ends the group's walk; a rare item is one
## rare, followed by one of its monster file's minion groups and the group's rare minion items (those
## spawn only so); a unique once a world. Ours: only the monster teams' groups; only the ground the
## hero can reach (the largest walkable area) counted, in a scene's first level area (the squares' own
## level areas are not read), with no spawn mask beyond the walk flag; the distribution by experience
## density counted as by density; where a pack's members stand; the seed (the hero, the world and its
## layout: the same packs each time it is built).
func _populate() -> void:
	if population_due.is_empty() or walker == null or walk_map == null or menus.call("is_loading"):
		return
	var due := population_due
	population_due = {}
	var g := _native_game()
	if g == null:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(String(current_hero.get("id", "")) + String(due["world"]) + "population") \
			^ int((current_hero.get("dungeons", {}) as Dictionary).get(due["world"], 0))
	var by_area := {}  # level area name -> {"population", "groups"}
	var in_rift := not rift.is_empty() and String(due["world"]) == String(rift["world"])
	for area: String in ([RIFT_POPULATION_AREA] if in_rift else due["areas"]):
		var pops: Array = _level_area(g, area, "spawn_override").get("populations", [])
		if in_rift:  # the dungeon finder's population for this level, by name
			pops = pops.filter(func(p: Dictionary) -> bool: return String(p["name"]) == String(rift["population"]))
		if pops.is_empty():
			continue
		var pop := LevelAreas.weighted(rng, pops).duplicate()
		pop["groups"] = (pop.get("groups", []) as Array).filter(func(gr: Dictionary) -> bool:  # before the draw
				return int(gr["team"]) in LevelAreas.TEAM_MONSTERS and _spawn_condition_met(g, int(gr["condition"])))
		var groups := LevelAreas.pick_groups(rng, pop)
		if groups.is_empty():
			continue
		groups.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["type"]) > int(b["type"]))  # uniques, rares, champions first
		by_area[area] = {"population": pop, "groups": groups}
	if by_area.is_empty():
		return
	var squares: Array = []
	for key: Vector2i in walk_map.component:
		if walk_map.component[key] == walk_map.largest:
			squares.append(key)
	if squares.is_empty():
		return
	var scenes := _spawn_scenes(squares, String(by_area.keys()[0]), RIFT_POPULATION_AREA if in_rift else "")
	var farming := monster_level() >= FARMING_LEVEL
	var share := pow(float(walk_map.square) / NAV_SQUARE, 2.0)  # a walk square in navigation squares
	var dense := maxf(float(rift.get("density", 1.0)), 1.0) if in_rift else 1.0  # the rift level's spawn density multiplier (ours: on the packs)
	var spot_rng := RandomNumberGenerator.new()  # the spots' own: picking one does not move the other rolls
	spot_rng.seed = rng.seed ^ 0x5bd1e995
	var used := {}  # squares a pack stands on
	var placed := [0]  # counted from the lambda below (it copies a plain number)
	if elites == null:
		elites = ElitesLib.new(g, name_locale)
	var made := {ElitesLib.CHAMPION: 0, ElitesLib.RARE: 0}
	var uniques := {}
	var packs := [0]
	var group_team := [TEAM_MONSTERS]  # the team of the group being spawned (a level area group's)
	var one := func(actor: String, at: Vector3, spread: float) -> Node3D:  # a monster within `spread` of `at`
		var off := Vector3.ZERO
		if spread > 0.0:
			var turn := rng.randf() * TAU
			off = Vector3(cos(turn), sin(turn), 0.0) * rng.randf_range(0.0, spread)
		var piece := spawn_monster(actor, walk_map.centre_of(walk_map.nearest_walkable(at + off, 8)), false)
		if piece != null:
			placed[0] += 1
			piece.set_meta("spawn_group", pack_count)  # the group it was spawned with (warnings, flee)
			piece.set_meta("team", int(group_team[0]))  # the spawn group's team
		return piece
	# a spawn item of a pack at `at`; true when the group's walk stops there (after a champion item)
	var put := func(at: Vector3, item: Dictionary, gr: Dictionary, pop: Dictionary) -> bool:
		var actor := _spawn_item_actor(g, rng, item)
		if actor.is_empty():
			return false
		var rarity := int(item["rarity"])
		if rarity in [LevelAreas.RARITY_UNIQUE, LevelAreas.RARITY_BOSS]:
			if uniques.has(actor):
				return false
			uniques[actor] = true
		var fewest := maxi(int(item["min"]), 0)  # a negative count or spread is none; a most below the fewest, the fewest
		var count := rng.randi_range(fewest, maxi(int(item["max"]), fewest))
		var near := maxi(int(item["spread_min"]), 0)
		var spread := float(rng.randi_range(near, maxi(int(item["spread_max"]), near)))
		if rarity == LevelAreas.RARITY_CHAMPION:  # the monster file's champion pack: one of its groups by weight
			var spawns := _monster_spawns(g, actor)
			var members: Array = []  # [actor, count]
			if spawns.is_empty():  # its file not read (ours): the item's own actor and count
				members.append([actor, count])
			for e: Dictionary in ElitesLib.pick_group(rng, spawns.get("champion_groups", [])).get("items", []):
				members.append([String(e["actor"]) if not String(e["actor"]).is_empty() else actor, maxi(int(e["count"]), 0)])
			# the first champion's affixes (its monster file's and the rolled ones), the others copy them
			var shared: Array = _elite_roll(g, rng, ElitesLib.CHAMPION, String(members[0][0]) if not members.is_empty() else actor)
			for m: Array in members:
				for k in int(m[1]):
					var piece: Node3D = one.call(String(m[0]), at, PACK_HUDDLE)
					if piece != null:
						_make_elite(piece, ElitesLib.CHAMPION, shared)
			made[ElitesLib.CHAMPION] += 1
			return true
		if rarity == LevelAreas.RARITY_RARE:  # one rare (the data's count is not used), its minions round it
			var lead: Node3D = one.call(actor, at, spread)
			if lead == null:
				return false
			var rolled: Array = _elite_roll(g, rng, ElitesLib.RARE, actor)
			var shared_down := ElitesLib.for_minions(rolled)  # what its minions take from it
			_foe(lead)
			var female := (int(monster_specs[lead.get_meta("actor")][4]) & ElitesLib.FLAG_FEMALE) != 0
			_make_elite(lead, ElitesLib.RARE, rolled, String(elites.call("rare_name", rng, rolled, female)))
			made[ElitesLib.RARE] += 1
			# its monster file's minions: one of its minion groups by weight, each item its fewest to most
			# times 1 + the rare's Minion_Count_Bonus_Percent (never below 0; ours: the whole part), of
			# its actor or else the rare's
			var more_minions := maxf(0.0, 1.0 + float((lead.get_meta("affix_attributes", {}) as Dictionary)
					.get("Minion_Count_Bonus_Percent", 0.0)))
			for e: Dictionary in ElitesLib.pick_group(rng, _monster_spawns(g, actor).get("minion_groups", [])).get("items", []):
				var low := maxi(int(e["min"]), 0)
				var who := String(e["actor"]) if not String(e["actor"]).is_empty() else actor
				for k in int(rng.randi_range(low, maxi(int(e["max"]), low)) * more_minions):
					var m: Node3D = one.call(who, lead.position, maxf(float(e["spread_max"]), PACK_HUDDLE))
					if m != null:
						_make_elite(m, ElitesLib.MINION, shared_down)
			# and the group's rare minion items, each its own count and actor
			for it: Dictionary in gr["items"]:
				if int(it["rarity"]) != LevelAreas.RARITY_MINION:
					continue
				var who := _spawn_item_actor(g, rng, it)
				if who.is_empty():
					continue
				var low := maxi(int(it["min"]), 0)
				var wide := maxi(int(it["spread_min"]), 0)
				var around := maxf(float(rng.randi_range(wide, maxi(int(it["spread_max"]), wide))), PACK_HUDDLE)
				for k in int(rng.randi_range(low, maxi(int(it["max"]), low)) * more_minions):
					var m: Node3D = one.call(who, lead.position, around)
					if m != null:
						_make_elite(m, ElitesLib.MINION, shared_down)
			return false
		if farming and rarity == LevelAreas.RARITY_NORMAL and int(item["group"]) == LevelAreas.GROUP_ACTOR:
			var more := count * _farming(item, "farming_units") * _farming(pop, "farming_units")
			count = int(more) + (1 if rng.randf() < more - floorf(more) else 0)
		for k in count:
			one.call(actor, at, spread)
		return false
	var pack := func(at: Vector3, gr: Dictionary, pop: Dictionary) -> void:
		packs[0] += 1
		pack_count += 1
		group_team[0] = int(gr["team"]) if int(gr["team"]) > 0 else TEAM_MONSTERS
		for item: Dictionary in gr["items"]:
			if int(item["rarity"]) == LevelAreas.RARITY_MINION:
				continue  # spawned only with the group's rare
			if put.call(at, item, gr, pop):
				break  # a champion item ends the group's walk
	for scene: Dictionary in scenes:  # the density groups, scene by scene
		var area: Dictionary = by_area.get(String(scene["area"]), {})
		if area.is_empty():
			continue
		var pop: Dictionary = area["population"]
		var ground := mini((scene["squares"] as Array).size(), SCENE_SQUARES_MOST) * share
		for gr: Dictionary in area["groups"]:
			if int(gr["distribution"]) == LevelAreas.DISTRIBUTION_EXACT or float(gr["density"]) <= 0.0:
				continue
			if float(gr["chance"]) < 1.0 and rng.randf() >= float(gr["chance"]):
				continue
			var density := minf(float(gr["density"]) * (_farming(pop, "farming_density") if farming else 1.0), DENSITY_MOST)
			var want := density * ground / DENSITY_SQUARES * dense
			for k in int(want) + (1 if rng.randf() < want - floorf(want) else 0):
				var at := _pack_spot(spot_rng, scene, used)
				if at != Vector3.INF:  # no room: the pack is dropped
					pack.call(at, gr, pop)
	for area_name: String in by_area:  # the exact groups, once a world
		var mine := scenes.filter(func(sc: Dictionary) -> bool: return String(sc["area"]) == area_name)
		if mine.is_empty():
			continue
		var pop: Dictionary = by_area[area_name]["population"]
		for gr: Dictionary in by_area[area_name]["groups"]:
			if int(gr["distribution"]) != LevelAreas.DISTRIBUTION_EXACT:
				continue
			if float(gr["chance"]) < 1.0 and rng.randf() >= float(gr["chance"]):
				continue
			for k in maxi(int(gr["exact"]), 0):
				var first := rng.randi_range(0, mine.size() - 1)
				for j in mine.size():  # a scene with no room: the next ones of its level area
					var at := _pack_spot(spot_rng, mine[(first + j) % mine.size()], used)
					if at != Vector3.INF:
						pack.call(at, gr, pop)
						break
	_place_shrines_unless_gizmos(rng, squares)
	if OS.has_environment("PROBE_POPULATION"):
		print("POPULATION squares=%d scenes=%d areas=%d packs=%d" % [squares.size(), scenes.size(), by_area.size(), packs[0]])
	_viewer_status("%d monsters in %d packs (%d champion, %d rare; the level areas' populations)" % [placed[0], packs[0],
			made[ElitesLib.CHAMPION], made[ElitesLib.RARE]])


## An elite's affixes (elites.gd roll) for a monster of `actor`: its monster file's own and
## disallowed affixes, the monster level's four affix weights (MonsterLevels 0xDC..0xE8). Ours: no
## monster counts as ranged (the ranged-only affixes never come; the monster's category is not read).
func _elite_roll(g: Object, rng: RandomNumberGenerator, rank: String, actor: String) -> Array:
	_monster_levels(g)
	var level := monster_level()
	var weights: Array = []
	for k in 4:
		weights.append(_level_column(ElitesLib.AFFIX_WEIGHT_COLUMN + k, level))
	return elites.call("roll", rng, rank, level, weights, _monster_spawns(g, actor), false)


## A monster's own packs (elites.gd monster_spawns), by its actor, each item's actor named ("" for
## none); {} when its monster file cannot be read.
var monster_spawn_cache := {}
func _monster_spawns(g: Object, actor: String) -> Dictionary:
	if not monster_spawn_cache.has(actor):
		var mon := String((g.call("actor_info", actor) as Dictionary).get("monster", ""))
		var d: Dictionary = ElitesLib.monster_spawns(g.call("read", mon)) if not mon.is_empty() and g.call("has", mon) else {}
		for key: String in ["champion_groups", "minion_groups"]:
			for gr: Dictionary in d.get(key, []):
				for it: Dictionary in gr["items"]:
					var n := String(g.call("sno_name", LevelAreas.GROUP_ACTOR, int(it["handle"]))) if int(it["handle"]) > 0 else ""
					it["actor"] = "Actor\\" + n + ".acr" if not n.is_empty() and g.call("has", "Actor\\" + n + ".acr") else ""
		monster_spawn_cache[actor] = d
	return monster_spawn_cache[actor]


## A population's or a spawn item's farming multiplier (`key`); 1 when the data gives none (ours).
static func _farming(d: Dictionary, key: String) -> float:
	var v := float(d.get(key, 1.0))
	return v if v > 0.0 else 1.0


## The ground each placed scene gives its level area's packs: the squares of `squares` (the walkable
## ground counted) within the scene's bounds, a square in the first scene's whose bounds hold it (as
## area_at), and the scene's first level area (`only` instead, when given). [{"area", "box",
## "squares"}]; one scene of all the squares, of `fallback`'s area, when no scene has bounds.
func _spawn_scenes(squares: Array, fallback: String, only := "") -> Array:
	var walkable := {}
	for key: Vector2i in squares:
		walkable[key] = true
	var claimed := {}
	var out: Array = []
	for e: Array in area_boxes:
		var b: AABB = e[0]
		var lo := walk_map.cell_of(b.position)
		var hi := walk_map.cell_of(b.end)
		var mine: Array = []
		for y in range(lo.y, hi.y + 1):
			for x in range(lo.x, hi.x + 1):
				var key := Vector2i(x, y)
				if not walkable.has(key) or claimed.has(key):
					continue
				var c := walk_map.centre_of(key)
				if c.x >= b.position.x and c.x <= b.end.x and c.y >= b.position.y and c.y <= b.end.y:
					claimed[key] = true
					mine.append(key)
		if not mine.is_empty():
			out.append({"area": only if not only.is_empty() else String(e[1]).get_file().get_basename(),
					"box": b, "squares": mine})
	if out.is_empty():
		out.append({"area": only if not only.is_empty() else fallback, "box": AABB(), "squares": squares})
	return out


## A pack's spot in a scene, as the game picks it: up to SPOT_TRIES tries, each a spawnable square
## of the scene at random; one whose centre has not SPOT_ROOM of room inside the scene's bounds is an
## easy out, tried again (SPOT_EASY_OUTS of them at most); else a free walkable square within
## SPOT_REACH of it (ours: of the walk grid, not one another pack stands on) is the spot.
## Vector3.INF when none is found.
func _pack_spot(rng: RandomNumberGenerator, scene: Dictionary, used: Dictionary) -> Vector3:
	var list: Array = scene["squares"]
	var b: AABB = scene["box"]
	var bounded := b.size.x > 0.0 and b.size.y > 0.0
	var reach := maxi(1, ceili(SPOT_REACH / float(walk_map.square)))
	var easy := 0
	var tries := 0
	while tries < SPOT_TRIES and not list.is_empty():
		var at := walk_map.centre_of(list[rng.randi_range(0, list.size() - 1)])
		if bounded and (at.x - SPOT_ROOM < b.position.x or at.x + SPOT_ROOM > b.end.x
				or at.y - SPOT_ROOM < b.position.y or at.y + SPOT_ROOM > b.end.y):
			if easy < SPOT_EASY_OUTS:
				easy += 1
				continue
		tries += 1
		var key := walk_map.nearest_walkable(at, reach)
		if walk_map.is_open(key) and not used.has(key):
			used[key] = true
			return walk_map.centre_of(key)
	return Vector3.INF


## Whether a level area's spawn condition (Condition .cnd; 0 or -1: none) holds: the game is in story
## mode, so its act range must hold the hero's act (0, 100 ... 400), and the game flags it needs must be
## set (quests.gd flags); any other test it sets (lore, quest, item ...: loot.gd's list) is not met (ours:
## not evaluated) unless it is only the act's or the flags'.
var spawn_conditions := {}
func _spawn_condition_met(g: Object, handle: int) -> bool:
	if handle <= 0:
		return true
	if not spawn_conditions.has(handle):
		var path := "Condition\\" + String(g.call("sno_name", 51, handle)) + ".cnd"
		var c: Dictionary = LevelAreas.spawn_condition(g.call("read", path)) if g.call("has", path) else {}
		if not c.is_empty():
			var info: Dictionary = g.call("condition_info", path)
			c["others"] = Array(info.get("others", PackedStringArray())).filter(func(o: String) -> bool:
					return o not in ["act", "game_flag"])
			c["adventure"] = bool(info.get("adventure", false))
		spawn_conditions[handle] = c
	var c: Dictionary = spawn_conditions[handle]
	if c.is_empty() or (bool(c["adventure"]) and not adventure_mode) or not (c["others"] as Array).is_empty():
		return false
	var acts: Array = c["acts"]
	var act := OPEN_WORLD_ACT if adventure_mode else _hero_act() * 100
	if not acts.is_empty() and (act < int(acts[0]) or act > int(acts[1])):
		return false
	return (c["game_flags"] as Array).all(func(f: String) -> bool: return quests != null and quests.flags.has(f))


## The random shrines (shrines.gd) only where the level areas place none at their gizmo locations.
func _place_shrines_unless_gizmos(rng: RandomNumberGenerator, squares: Array) -> void:
	if shrines != null and gizmo_spawned == 0 and not squares.is_empty():
		shrines.call("place", rng, squares)


## A spawn item's actor: a monster actor, or one an encounter rolls; "" when it is neither.
func _spawn_item_actor(g: Object, rng: RandomNumberGenerator, item: Dictionary) -> String:
	var group := int(item["group"])
	var handle := int(item["handle"])
	var actor := ""
	if group == LevelAreas.GROUP_ACTOR:
		var n := String(g.call("sno_name", group, handle))
		actor = "Actor\\" + n + ".acr" if not n.is_empty() else ""
	elif group == LevelAreas.GROUP_ENCOUNTER:
		var options: Array = _encounter_options(g, handle).map(func(o: Array) -> Dictionary:
				return {"actor": o[0], "weight": o[1]})
		actor = String(LevelAreas.weighted(rng, options).get("actor", ""))
	if actor.is_empty() or not g.call("has", actor):
		return ""
	return actor if int((g.call("actor_info", actor) as Dictionary).get("type", 0)) == ACTOR_MONSTER else ""


## The world's gizmo location markers (types 50 to 101: locations 0 to 51) made what their scene's level
## area spawns there (its gizmo spawns, or another area's it names): each entry of a location takes a
## count of its markers between its fewest and most (none when both are 0), each kept by its
## no-spawn chance, and puts one of its choices there by weight (a choice at most its times picked); an
## entry for a quest only while the quest is under way or done, and under its condition. An actor stands at the marker; an
## encounter is rolled as the world's own (_resolve_encounters). An adventure (.adv) puts its
## marker set there (_adventure_markers). Ours: the seed, as the encounters'.
func _resolve_gizmo_locations(g: Object, world: String, scenes: Array, marks: Array) -> Array:
	gizmo_spawned = 0
	adventures_placed = 0
	adventure_spots.clear()
	var by_place := {}  # "area|location" -> [index into out]
	var out: Array = []
	for m: Dictionary in marks:
		var t := int(m.get("type", -1))
		var sc := int(m.get("scene", -1))
		if t >= LevelAreas.MARKER_FIRST_LOCATION and t <= GIZMO_LOCATION_LAST and String(m.get("actor", "")).is_empty() \
				and sc >= 0 and sc < scenes.size():
			var areas: Array = (scenes[sc] as Dictionary).get("level_areas", [])
			if not areas.is_empty():
				var key := "%s|%d" % [String(areas[0]).get_file().get_basename(), t - LevelAreas.MARKER_FIRST_LOCATION]
				if not by_place.has(key):
					by_place[key] = []
				by_place[key].append(out.size())
		out.append(m)
	if by_place.is_empty():
		return out
	var base := hash(String(current_hero.get("id", "")) + world + "gizmos") ^ int((current_hero.get("dungeons", {}) as Dictionary).get(world, 0))
	var keys: Array = by_place.keys()
	keys.sort()
	for key: String in keys:
		var area := key.get_slice("|", 0)
		var loc := int(key.get_slice("|", 1))
		var entries: Array = (_level_area(g, area, "gizmo_override").get("gizmos", {}) as Dictionary).get(loc, [])
		if entries.is_empty():
			continue
		var rng := RandomNumberGenerator.new()
		rng.seed = base ^ hash(key)
		var free: Array = (by_place[key] as Array).duplicate()
		for e: Dictionary in entries:
			if not _spawn_condition_met(g, int(e["condition"])):
				continue
			var q := int(e["quest"])
			if q > 0 and quests != null:
				var qpath := "Quest\\" + String(g.call("sno_name", 31, q)) + ".qst"
				if not quests.state.has(qpath):
					continue
			var n := rng.randi_range(maxi(int(e["min"]), 0), maxi(int(e["max"]), int(e["min"])))
			var picked := {}
			for k in mini(n, free.size()):
				var i: int = free.pop_at(rng.randi_range(0, free.size() - 1))
				if rng.randf() < float(e["no_spawn"]):
					continue
				var options: Array = (e["choices"] as Array).filter(func(c: Dictionary) -> bool:
						return int(c["max_picks"]) <= 0 or int(picked.get(c, 0)) < int(c["max_picks"]))
				var c := LevelAreas.weighted(rng, options)
				if c.is_empty():
					continue
				picked[c] = int(picked.get(c, 0)) + 1
				var a: Dictionary = (out[i] as Dictionary).duplicate()
				var group := int(c["group"])
				if group == LevelAreas.GROUP_ACTOR:
					var name := String(g.call("sno_name", group, int(c["handle"])))
					if name.is_empty():
						continue
					a["actor"] = "Actor\\" + name + ".acr"
					a["type"] = 0
				elif group == LevelAreas.GROUP_ENCOUNTER:
					a["type"] = MARKER_ENCOUNTER
					a["group"] = group
					a["handle"] = int(c["handle"])
				elif group == LevelAreas.GROUP_ADVENTURE:  # its marker set, turned, where the location is
					var placed := _adventure_markers(g, int(c["handle"]), a, rng)
					if placed.is_empty():
						continue
					for p: Dictionary in placed:
						p["gizmo_location"] = loc
					adventure_spots.append([int(c["handle"]), a.get("position", Vector3.ZERO)])
					out[i] = placed[0]
					out.append_array(placed.slice(1))
					gizmo_spawned += 1
					adventures_placed += 1
					continue
				else:
					continue
				a["gizmo_location"] = loc
				out[i] = a
				gizmo_spawned += 1
	return out


## An adventure put at a gizmo location marker `at` (.adv: its marker set, d3sno stage 45): every marker
## of the set (.mrk, the native marker_set_info) moved from the adventure's origin to the location, turned
## as the location's marker and then by the adventure's turn (LevelAreas.adventure_turn), in the location's
## scene. Its actors stand there and its encounters are rolled as the world's own. [] for none.
var adventure_cache := {}  # handle -> [adventure, its marker set's markers]
var adventures_placed := 0
var adventure_spots: Array = []  # [adventure handle, where it stands] of the world's gizmo locations


func _adventure_markers(g: Object, handle: int, at: Dictionary, rng: RandomNumberGenerator) -> Array:
	if not adventure_cache.has(handle):
		var entry: Array = [{}, []]
		var name := String(g.call("sno_name", LevelAreas.GROUP_ADVENTURE, handle))
		if not name.is_empty():
			var adv := LevelAreas.adventure(g.call("file_bytes", "Adventure\\" + name + ".adv"))
			var set_name := String(g.call("sno_name", LevelAreas.GROUP_MARKER_SET, int(adv.get("marker_set", -1)))) \
					if not adv.is_empty() else ""
			if not set_name.is_empty():
				entry = [adv, (g.call("marker_set_info", "MarkerSet\\" + set_name + ".mrk") as Dictionary).get("markers", [])]
		adventure_cache[handle] = entry
	var adv: Dictionary = adventure_cache[handle][0]
	var marks: Array = adventure_cache[handle][1]
	if marks.is_empty():
		return []
	var turn := LevelAreas.adventure_turn(rng, adv)
	var origin: Vector3 = at.get("position", Vector3.ZERO)
	var base: Quaternion = at.get("rotation", Quaternion.IDENTITY)
	var out: Array = []
	for m: Dictionary in marks:
		var p := LevelAreas.adventure_place(m, origin, base, turn)
		p["scene"] = at.get("scene", -1)
		p["label"] = -1  # the sets' labels are all -1, always active (d3sno stage 45)
		p["conditional"] = false
		p["adventure"] = handle
		out.append(p)
	return out


func _arrive_landing() -> void:
	if arrive_tag == 0 or walker == null or walker_player == null or menus.call("is_loading"):
		return
	var g := _native_game()
	var key := _hero_tagged(g, [arrive_tag]) if g != null else &""
	arrive_tag = 0
	if key != &"":
		walk_path = PackedVector3Array()
		walker_player.play(key, 0.0)


## A click right on a way: on the portal itself (`on_actor`), on the ground within its area (_way_area), or
## for a way off the walkable ground (the cathedral's hole) anywhere off that ground within its reach.
## The hero walks to it and is taken through when it gets there (_check_ways). A way the hero passes
## on its path, or a click beside one, does not take it (the user's rule).
const WAY_CLICK := 5.0  # game units: the least area of a way (a house's door)
var way_target := {}
func _go_to_way(p: Vector3, on_actor := false) -> bool:
	var best := {}
	var best_d := INF
	var off_ground := not walk_map.is_open(walk_map.cell_of(p))
	for w: Dictionary in ways:
		if _way_shut(w):
			continue
		var at: Vector3 = w["position"]
		var d := Vector2(at.x, at.y).distance_to(Vector2(p.x, p.y))
		var reach := _way_reach(w) if on_actor or (off_ground and _way_reach(w) > WAY_REACH) \
				else float(w.get("area", WAY_CLICK))
		if d < reach and absf(at.z - p.z) < 20.0 and d < best_d:
			best = w
			best_d = d
	if best.is_empty():
		return false
	use_target = null
	attack_target = null
	_clear_pick()
	way_target = best
	var to: Vector3 = best["position"]
	walk_path = walk_map.find_path(walker.position, walk_map.centre_of(walk_map.nearest_walkable(to, 40)))
	if walk_path.size() > 0:
		walk_path.remove_at(0)
	_viewer_status("walking to the way to %s" % String(best["worlds"][0]).get_file().get_basename())
	return true


## How near the hero comes to a way to take it: WAY_REACH, and for a way off the walkable ground (the
## portal at the bottom of the hole in Old Tristram's cathedral floor) as far again as the nearest
## walkable square is from it, so the hero takes it at the edge (our own rule).
func _way_reach(w: Dictionary) -> float:
	if not w.has("reach"):
		var r := WAY_REACH
		var at: Vector3 = w["position"]
		if walk_map != null and not walk_map.is_open(walk_map.cell_of(at)):
			var c: Vector2i = walk_map.nearest_walkable(at, 40)
			if walk_map.is_open(c):
				var e: Vector3 = walk_map.centre_of(c)
				r += Vector2(at.x, at.y).distance_to(Vector2(e.x, e.y))
		w["reach"] = r
	return float(w["reach"])


## Gizmos of type Destroy Self When Near (the collapsing floor of Old Tristram's cathedral) about a way
## the hero comes to: they play their Death once and keep their Dead pose (kept with the hero as
## "collapsed"). The seconds until the way is taken (the Death's length, at most FALL_WAIT), 0 when none.
const GIZMO_DESTROY_NEAR := 60
const FALL_WAIT := 2.5
func _collapse_near(way: Dictionary) -> float:
	var g := _native_game()
	if g == null:
		return 0.0
	var at: Vector3 = way["position"]
	var longest := 0.0
	for piece: Node3D in world_actors:
		if not is_instance_valid(piece) or not piece.visible or piece.get_meta("collapsed", false) \
				or piece.position.distance_to(at) > _way_reach(way):
			continue
		var info: Dictionary = g.call("actor_info", String(piece.get_meta("actor", "")))
		if int(info.get("type", 0)) != ACTOR_GIZMO or int(info.get("gizmo_type", -1)) != GIZMO_DESTROY_NEAR:
			continue
		piece.set_meta("collapsed", true)
		_mark_used(piece, "collapsed")
		longest = maxf(longest, _act_once(g, piece, TAG_DEATH, true, 0.05, false))
	return minf(longest, FALL_WAIT)


## The first destination of a way that can be built (not a generated dungeon), or "".
func _buildable(worlds: Array) -> String:
	var g := _native_game()
	for w: String in worlds:
		if not world_builds.has(w):
			var info: Dictionary = g.call("world_info", w) if bool(g.call("has", w)) else {}
			world_builds[w] = not (info.get("scenes", []) as Array).is_empty() \
					or not (info.get("drlg", []) as Array).is_empty()
		if world_builds[w]:
			return w
	return ""


## A world's scenes and markers (D3Game.world_info). A generated world (no scene list, a generator)
## is laid out by our generator (dungeon.gd), the same each time the hero comes back within one game
## (the seed is kept with the hero, per world, and dropped when a game is loaded: _play_hero); the portal of the exit tile leads where the exit command says
## (tags Next Portal World and Next Portal Entrance).
var loose_cache := {}  # scene -> its loose sides (Dungeon.loose_sides)


func _world_layout(g: Object, name: String) -> Dictionary:
	var w: Dictionary = _while_loading(func() -> Dictionary: return g.call("world_info", name), 0.0)
	var drlg: Array = w.get("drlg", [])
	if w.is_empty() or not (w.get("scenes", []) as Array).is_empty() or drlg.is_empty():
		return w
	var seeds: Dictionary = current_hero.get("dungeons", {})
	var seed_value := int(seeds.get(name, 0))
	if seed_value == 0:
		seed_value = randi() % 1000000 + 1 if not current_hero.is_empty() else hash(name) % 1000000 + 1
		if not current_hero.is_empty():
			seeds[name] = seed_value
			current_hero["dungeons"] = seeds
	var gen: Dictionary = (drlg[0] as Dictionary).duplicate(true)
	for t: Dictionary in gen.get("tiles", []):  # each tile's loose sides (Dungeon.loose_sides), read once
		var scene := String(t.get("scene", ""))
		if not loose_cache.has(scene):
			loose_cache[scene] = Dungeon.loose_sides(g.call("scene_navigation", scene), int(t.get("exits", 0))) \
					if not scene.is_empty() else 0
		t["loose"] = loose_cache[scene]
	var made: Dictionary = Dungeon.generate(gen, seed_value)
	if not (made.get("failed", []) as Array).is_empty():
		push_warning("%s: generated without %s" % [name, made["failed"]])
	var laid: Dictionary = _while_loading(func() -> Dictionary: return g.call("world_info", name, made["placed"]), 0.0)
	if laid.is_empty():
		return w
	laid["dungeon"] = made
	var next_world := ""
	var next_entrance := -1
	for c: Dictionary in drlg[0].get("commands", []):  # the exit's, else (an open world's) its group's
		var exit_kind := int(c.get("kind", -1)) in [Dungeon.KIND_EXIT, Dungeon.KIND_SUB_ENTRANCE_EXIT]
		if (exit_kind or next_world.is_empty() and int(c.get("kind", -1)) == Dungeon.KIND_GROUP) \
				and (c.get("tags", {}) as Dictionary).has(0xd0010):
			var stem := String(g.call("sno_name", 48, int(c["tags"][0xd0010])))
			next_world = "" if stem.is_empty() else "Worlds\\%s.wrl" % stem
			next_entrance = int(c["tags"].get(0xd0053, -1))
	var exit_scenes := {}
	for i in (made["placed"] as Array).size():
		if Dungeon.KIND_EXIT == int(made["placed"][i].get("kind", -1)):
			exit_scenes[i] = true
	for m: Dictionary in laid.get("markers", []):
		if not exit_scenes.has(int(m.get("scene", -1))) or next_world.is_empty():
			continue
		if String(m.get("dest_world", "")).is_empty() and (m.get("tags", {}) as Dictionary).has(0x80a01):
			m["dest_world"] = next_world
		if String(m.get("dest_world", "")) == next_world and next_entrance >= 0 and not m.has("entrance"):
			m["entrance"] = next_entrance
	return laid


## Through a way: the loading screen, the hero saved, the next world built and the hero standing at
## the entrance the way names. A way into a generated dungeon (its scenes laid out by the game at
## play) only says so: those are not built yet.
func _take_way(way: Dictionary) -> void:
	if not rift.is_empty() and String(current_hero.get("world", "")) == String(rift["world"]) and not way.has("rift"):
		_rift_next_level()  # in a rift every way out leads one level on
		return
	var encounter := BossLib.named(_native_game(), String(way.get("encounter", "")))  # a boss portal
	var use := _boss_portal_use(encounter) if not encounter.is_empty() else ""
	if use == "none":
		return
	var world := _buildable(way["worlds"])
	if world == String(current_hero.get("world", "")):  # another place of the same world
		for m: Dictionary in start_points:
			if int(m.get("dest_entrance", -2)) == int(way["entrance"]):
				walker.position = walk_map.centre_of(walk_map.nearest_walkable(m["position"], 60))
				walk_path = PackedVector3Array()
				ways_armed = false
				return
	if world.is_empty():
		_status("this way leads to %s, laid out by the game at play: not built yet" %
				String(way["worlds"][0]).get_file().get_basename())
		return
	if use == "start":
		_boss_begin(encounter)
	menus.call("show_loading", "", _loading_act(world))
	await get_tree().process_frame
	await get_tree().process_frame
	_save_hero()
	current_hero["came_from"] = String(current_hero.get("world", ""))
	current_hero["world"] = world
	current_hero["started"] = true
	arrival_entrance = int(way["entrance"])
	_play_hero(current_hero)
	arrival_entrance = -1
	ways_armed = false  # the hero arrives beside the way back: taken only after stepping away
	if use == "start":
		_boss_started()


## --- The hero on the menus: a turning stage of its own (Select Hero, Create New Hero) ---

var preview_view: SubViewport = null
var menu_backdrop: Control = null  # the game's menu scene behind the start screen (_menu_backdrop)
## The game's menu scene (Worlds\BattleNet_Act1Screen: Scene\BattleNet_MainScreen, the dead tree,
## the moon, the rocky platform): painted planes for one camera, which the data does not hold. Ours,
## found by looking: in the world's frame, at MENU_EYE looking along +z, MENU_FOV degrees wide (the
## picture's width kept: a narrower window shows more of it above and below).
const MENU_WORLD := "BattleNet_Act1Screen"
const MENU_EYE := Vector3(68, 6.5, -200)
const MENU_FOV := 28.0
## What moves in it, placed by looking (the game's code places them; the data does not say where), in the
## world's frame: [actor, position, turn (radians about x, y, z), scale, animation tags]. One tag: looped; two: the first
## looped for MENU_PECK seconds, then the second once, and the actor is gone (the flock flies off).
const MENU_ACTORS := [
	["BattleNet_ravenFlock", Vector3(66, 125, 0.5), Vector3.ZERO, Vector3(0.7, 0.7, 0.7), [69968, 131072]],
	["Raven_Perched_frontend", Vector3(76, 84, 12.6), Vector3(0, 0, 1.2), Vector3.ONE, [69968]],
	["BattleNet_MainScreen_Lightbeams", Vector3(48, 66, 2), Vector3(0, -0.45, 0), Vector3(1.6, 2, 3.2), []],
]
const MENU_PECK := 8.0             # seconds on screen (ours)
const MENU_BEAMS := Color(0.6, 0.78, 1.0, 1.0)  # the beams' light, cooler than their texture (ours)
const MENU_MOON := Color(0.7, 0.8, 1.0)          # the light the actors are lit by (ours)
const MENU_AMBIENT := Color(0.35, 0.45, 0.55)
const MENU_MIST := "subobject_0"  # the mist plane: no material known to us, drawn by MIST_SHADER
const MIST_COLOR := "Textures\\Battlenet_Main_Mistplane_Color.tex"
const MIST_ALPHA := "Textures\\Battlenet_Main_Mistplane_Alpha.tex"
const MIST_SHADER := """shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;
uniform sampler2D color_tex : source_color, repeat_enable, filter_linear;
uniform sampler2D alpha_tex : repeat_enable, filter_linear;
uniform vec2 drift = vec2(0.01, 0.0);
uniform float strength = 0.75;
void fragment() {  // the colour's alpha is where the mist lies; the alpha texture, drifting, its wisps
	vec4 c = texture(color_tex, UV);
	float n = texture(alpha_tex, UV * vec2(2.0, 1.0) + TIME * drift).r
			* texture(alpha_tex, UV * vec2(1.5, 0.8) - TIME * drift * 0.6).r;
	ALBEDO = c.rgb;
	ALPHA = clamp(c.a * n * 1.6 * strength, 0.0, 1.0);
}
"""
var preview_stage: Node3D = null


func _build_preview() -> Control:
	var holder := Control.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := SubViewportContainer.new()
	box.stretch = true
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.mouse_filter = Control.MOUSE_FILTER_STOP
	box.gui_input.connect(_preview_input)  # dragged left or right, the stage turns
	holder.add_child(box)
	var row := HBoxContainer.new()  # or held turning buttons under it
	row.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	row.offset_top = -70
	row.offset_bottom = -24
	row.offset_left = -180
	row.offset_right = 180
	row.add_theme_constant_override("separation", 268)  # either side of the feet
	for way: int in [-1, 1]:
		var b := Button.new()
		b.text = "<" if way < 0 else ">"
		b.custom_minimum_size = Vector2(46, 46)
		b.focus_mode = Control.FOCUS_NONE
		b.button_down.connect(func() -> void: preview_spin = way)
		b.button_up.connect(func() -> void: preview_spin = 0)
		row.add_child(b)
	holder.add_child(row)
	preview_view = SubViewport.new()
	preview_view.own_world_3d = true
	preview_view.transparent_bg = true
	preview_view.msaa_3d = Viewport.MSAA_4X
	box.add_child(preview_view)
	var world := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.5, 0.45)
	env.ambient_light_energy = 0.8
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	world.environment = env
	preview_view.add_child(world)
	var key := DirectionalLight3D.new()  # warm from the front and above, cold from behind
	key.light_energy = 1.6
	key.light_color = Color(1.0, 0.9, 0.75)
	key.look_at_from_position(Vector3(10, -6, 12), Vector3.ZERO, Vector3.UP)
	preview_view.add_child(key)
	var rim := DirectionalLight3D.new()
	rim.light_energy = 1.2
	rim.light_color = Color(0.5, 0.65, 1.0)
	rim.look_at_from_position(Vector3(-10, 8, 8), Vector3.ZERO, Vector3.UP)
	preview_view.add_child(rim)
	var cam := Camera3D.new()
	cam.name = "Camera"
	cam.fov = 30
	preview_view.add_child(cam)
	preview_stage = Node3D.new()
	preview_view.add_child(preview_stage)
	return holder


var preview_spin := 0  # -1 or 1 while a turning button is held


func _preview_input(e: InputEvent) -> void:
	var m := e as InputEventMouseMotion
	if m != null and (m.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		preview_stage.rotation.z += m.relative.x * 0.01


## Turns the stage while a turning button is held (a turn in about three seconds).
func _spin_preview(delta: float) -> void:
	if preview_spin != 0 and preview_stage != null:
		preview_stage.rotation.z += preview_spin * delta * TAU / 3.0


## Shows a hero (or a class to create) on the stage: its model in the items it wears (heroes.gd),
## standing and breathing.
func _preview_hero(actor: String, hero: Dictionary) -> void:
	var g := _native_game()
	if g == null or preview_stage == null:
		return
	var creating: Control = menus.get("create_screen")
	if cutscene != null and creating != null and creating.visible and hero.is_empty():
		# the class's film (Hero_Create_Barb ...): in the game's window, in its square at the top right
		# under the square's frame; else behind Create New Hero, over the background art
		var film := "Hero_Create_" + String(_film_hero(actor)[0])
		var dialog: Control = menus.get("create_dialog")
		var square: Control = dialog.call("node", "classskillvideo") if dialog != null else null
		if square != null:
			cutscene.call("loop_behind", square, 0, film, creating)
		else:
			cutscene.call("loop_behind", menus.get("start"), 2, film, creating)
	for c in preview_stage.get_children():
		c.queue_free()
	preview_stage.rotation = Vector3.ZERO
	if actor.is_empty() or not bool(g.call("has", actor)):
		return
	if loot == null:
		loot = LootLib.new(g)
		loot.set("difficulty", difficulty)
	var kept := [player_choice, equipped, weapon_choice, armour_choice, walker]
	player_choice = actor
	equipped = {}
	var worn: Dictionary = hero.get("equipped", {})
	for slot: String in worn:
		var it := _saved_item(worn[slot])
		if not it.is_empty():
			equipped[int(slot)] = it
	weapon_choice = 0
	armour_choice = 0
	_equipment_look(g)
	var info: Dictionary = g.call("actor_info", actor)
	var app := String(info.get("appearance", ""))
	var idle := _hero_animation(info, TAG_NEUTRAL, weapon_choice)
	var gear := _hero_gear()
	var hair := 1 if _has_helm(gear) else -1
	var piece := _world_piece(g, app, info.get("looks", []), "%s|%d|%d" % [actor, armour_choice, hair], armour_choice,
			hair)
	if piece != null:
		preview_stage.add_child(piece)
		piece.rotation = Vector3(0, 0, PREVIEW_TURN)
		if _play_world_animation(g, piece, app, idle):
			world_players.pop_back()  # the stage's, not the world's
		_arm_hero(g, piece, app)
		_frame_preview(piece)
	player_choice = kept[0]
	equipped = kept[1]
	weapon_choice = kept[2]
	armour_choice = kept[3]


const PREVIEW_TURN := -PI / 2.0  # the model turned to face the stage's camera (our reading of its axes)


## The stage's camera on the hero: in front of it, a little above, its whole height in view.
func _frame_preview(piece: Node3D) -> void:
	var box := AABB()
	var first := true
	for mi: MeshInstance3D in ModelLoader.find_all(piece, "MeshInstance3D"):
		var b: AABB = mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	var height := maxf(box.size.z, 1.0)
	var centre := box.get_center()
	var cam := preview_view.get_node("Camera") as Camera3D
	var dist := height * 2.1
	cam.look_at_from_position(centre + Vector3(0, -dist, height * 0.12), centre, Vector3(0, 0, 1))


## Writes the hero being played (nothing in the viewer).
func _save_hero() -> void:
	if current_hero.is_empty():
		return
	current_hero["actor"] = player_choice
	current_hero["level"] = hero_level
	current_hero["xp"] = hero_xp
	if _bonus_game != null:
		paragon.save_file()
	current_hero["gold"] = gold
	current_hero["blood_shards"] = blood_shards
	current_hero["difficulty"] = difficulty
	current_hero["skills"] = skill_slots.duplicate()
	current_hero["skill_runes"] = skill_runes.duplicate()
	current_hero["passives"] = passive_slots.duplicate()
	current_hero["waypoints"] = reached_waypoints.duplicate()
	current_hero["carried"] = carried.map(func(e: Dictionary) -> Dictionary:
		var out := {"gbid": int(e["item"].get("gbid", 0)), "x": e["x"], "y": e["y"], "tall": e["tall"]}
		if int(e.get("count", 1)) > 1:  # a stack: how many
			out["count"] = int(e["count"])
		if e["item"].has("affixes"):  # an item with affixes: their gbids and the seed of their values
			out["affixes"] = e["item"]["affixes"]
			out["seed"] = int(e["item"].get("seed", 0))
		if e["item"].has("gems"):  # the gems set in it
			out["gems"] = e["item"]["gems"]
		for k: String in ITEM_STATE_KEYS:  # the artisans' work on it, its wear
			if e["item"].has(k):
				out[k] = int(e["item"][k])
		return out)
	var worn := {}
	for slot: int in equipped:
		var it: Dictionary = equipped[slot]
		worn[str(slot)] = int(it.get("gbid", 0)) if not it.has("affixes") and not it.has("gems") else \
				{"gbid": int(it.get("gbid", 0)), "affixes": it.get("affixes", []), "seed": int(it.get("seed", 0)),
				"gems": it.get("gems", [])}
		for k: String in ITEM_STATE_KEYS:
			if it.has(k):
				if not worn[str(slot)] is Dictionary:
					worn[str(slot)] = {"gbid": int(it.get("gbid", 0))}
				worn[str(slot)][k] = int(it[k])
	current_hero["equipped"] = worn
	current_hero["attributes"] = spent_points.duplicate()
	current_hero["follower"] = follower_kind
	var kept_gear := {}  # each follower's gear, as a worn item is kept (our side data)
	for kind: String in follower_gear:
		kept_gear[kind] = {}
		for place: String in follower_gear[kind]:
			var it: Dictionary = follower_gear[kind][place]
			var out := {"gbid": int(it.get("gbid", 0)), "affixes": it.get("affixes", []),
					"seed": int(it.get("seed", 0)), "gems": it.get("gems", [])}
			for k: String in ITEM_STATE_KEYS:
				if it.has(k):
					out[k] = int(it[k])
			kept_gear[kind][place] = out
	current_hero["follower_gear"] = kept_gear
	if quests != null and not (quests.get("state") as Dictionary).is_empty():
		current_hero["quests"] = quests.call("saved")
		current_hero["flags"] = (quests.get("flags") as Dictionary).keys()
		current_hero["heard"] = (quests.get("heard") as Dictionary).keys()
	current_hero["used"] = used_things
	if minimap != null:
		minimap.call("store")  # the squares explored, per world
	if scripting != null:
		current_hero.erase("spawned")  # spawners start afresh with the world, as its monsters do
		current_hero["scenes_done"] = (scripting.get("conductors_done") as Dictionary).keys()
	current_hero["played"] = int(Time.get_unix_time_from_system())
	if current_hero.has("campaign"):  # Adventure Mode: the campaign written back as it was
		var out := current_hero.duplicate()
		out["adventure_world"] = String(current_hero.get("world", ""))
		var kept: Dictionary = current_hero["campaign"]
		for k: String in CAMPAIGN_KEYS:
			if kept.has(k):
				out[k] = kept[k]
			else:
				out.erase(k)
		out.erase("campaign")
		out.erase("mode")
		HeroesLib.write(out)
		return
	HeroesLib.write(current_hero)


const POTION_HEAL := 0.6  # without the globals: the share of life a health potion gives back (the globals' value)
const POTION_COOLDOWN := 30.0  # seconds before a potion can be drunk again (ours)
var potion_drunk := 0  # when the last potion was drunk (ticks ms), 0 never


## --- Attributes: the items' and the points' share (attributes_panel.gd) ---

const AttributesLib := preload("res://viewer/attributes_panel.gd")
var attributes_panel: PanelContainer = null
## Points an older engine let the player put in attributes (attribute name -> points): still read and
## written back with the hero so its save is unchanged, but they count for nothing. The game gives no
## attribute points on hero levels (the experience table raises the attributes by itself); the only
## points to spend are paragon points.
var spent_points := {}


func unspent_points() -> int:
	return 0


func spend_point(name: String) -> void:
	if unspent_points() <= 0 or not name in LootLib.STAT_NAMES:
		return
	spent_points[name] = int(spent_points.get(name, 0)) + 1
	_hero_progress(_native_game(), false)
	_save_hero()


## What the hero has above its class's growth: the worn items' attributes (attribute name -> amount;
## `_points` is kept for the callers: no points are spent on hero levels).
func attribute_bonus(_points := false) -> Dictionary:
	var out := {}
	var gear := gear_stats()
	for k: String in gear:
		if k in LootLib.STAT_NAMES:
			out[k] = int(gear[k])
	return out


## The game's word for each stat (loot.gd AFFIX_STATS names).
const STAT_WORDS := {"strength": "Strength", "dexterity": "Dexterity", "intelligence": "Intelligence",
		"vitality": "Vitality", "armor": "Armor", "damage_bonus": "Damage", "life_on_hit": "Life per Hit",
		"life_percent": "Life", "xp_bonus": "Experience", "gold_find": "Gold Find",
		"resist_all": "Resistance To All Elements", "resist_physical": "Physical Resistance",
		"resist_fire": "Fire Resistance", "resist_cold": "Cold Resistance",
		"resist_lightning": "Lightning Resistance", "resist_poison": "Poison Resistance",
		"resist_arcane": "Arcane Resistance"}


## The gbid of the item type named `name` (-1 when none).
func _type_gbid(name: String) -> int:
	for t: Dictionary in (loot.get("item_types") as Dictionary).values():
		if String(t["name"]) == name:
			return int(t["gbid"])
	return -1


## What the worn items and the gems in them give together (stat name -> amount, loot.gd item_stats).
## With them, what the sets worn together give (set_bonuses.gd), the paragon points (paragon.gd) and the
## skills' buffs on the hero (skill_buff_stats).
func gear_stats() -> Dictionary:
	var out := {}
	if loot == null:
		return out
	var worn: Array = []
	for it: Dictionary in equipped.values():
		if broken(it):
			continue  # a broken item gives nothing until it is repaired
		worn.append(it)
		var s: Dictionary = loot.call("item_stats", it)
		for k: String in s:
			out[k] = _add_stat(out, k, float(s[k]))
	var sets: Dictionary = set_bonuses.earned(worn)["stats"]
	for k: String in sets:
		out[k] = _add_stat(out, k, float(sets[k]))
	for k: String in _paragon_stats:
		out[k] = _add_stat(out, k, float(_paragon_stats[k]))
	var buffed := skill_buff_stats()
	for k: String in buffed:
		out[k] = _add_stat(out, k, float(buffed[k]))
	var scripted: Dictionary = power_scripts.call("hero_stats") if power_scripts != null else {}
	for k: String in scripted:  # the power scripts' buffs on the hero (power_scripts.gd)
		out[k] = _add_stat(out, k, float(scripted[k]))
	return out


## A source's stat summed into the gear's (LootLib.add_stat), the damage group shares (skills_damage:
## Damage_Percent_All_From_Skills; damage_dealt_<type>: Damage_Dealt_Percent_Bonus) and life_steal
## (Steal_Health_Percent) kept as shares; the cost and cooldown reductions (Resource_Cost_Reduction_
## Percent_All, Power_Cooldown_Reduction_Percent_All) combined between sources as 1 - (1 - a)(1 - b).
static func _add_stat(stats: Dictionary, name: String, value: float) -> Variant:
	if name in ["skills_damage", "life_steal"] or name.begins_with("damage_dealt_"):
		return float(stats.get(name, 0.0)) + value
	if name in ["cost_reduction", "cooldown_reduction"]:  # aggregation 7: 1 - (1 - a)(1 - b)
		return 1.0 - (1.0 - float(stats.get(name, 0.0))) * (1.0 - value)
	return LootLib.add_stat(stats, name, value)


## --- Paragon levels, set bonuses and Kanai's Cube (paragon.gd, set_bonuses.gd, kanai_cube.gd) ---

func hero_hardcore() -> bool:
	return bool(current_hero.get("hardcore", false))


func paragon_class() -> int:
	return ParagonLib.class_of(player_choice)


## The top hero level: the game's 70 (loot.gd TOP_LEVEL), or one past a shorter experience table.
func top_level() -> int:
	return mini((loot.get("experience") as Array).size() + 1, LootLib.TOP_LEVEL) if loot != null else LootLib.TOP_LEVEL


func paragon_changed() -> void:
	paragon.save_file()
	_hero_progress(_native_game(), false)
	if attributes_panel != null:
		attributes_panel.call("refresh")
	if paragon_panel != null:
		paragon_panel.call("refresh")


## Takes back a paragon category's points for the globals' nParagonCategoryResetCost in gold
## (paragon.reset_gold): false, and nothing done, when the hero has less gold or none is spent there.
func paragon_reset(hardcore: bool, category: int) -> bool:
	var cost := int(paragon.get("reset_gold"))
	if int(paragon.spent_in(hardcore, category, paragon_class())) <= 0 or gold < cost:
		return false
	gold -= cost
	paragon.reset(hardcore, category)
	paragon_changed()
	_save_hero()
	return true


func _paragon_word() -> String:
	return String(paragon_panel.call("_text", 10, "Paragon Level")) if paragon_panel != null else "Paragon"


## The cube's stand in camp: its window once the account has the cube (else a word of where it is).
func _open_cube(piece: Node3D) -> bool:
	if not KanaiCubeLib.is_stand(String(piece.get_meta("actor", ""))) or cube_panel == null:
		return false
	if not bool(cube_panel.call("owned", hero_hardcore())):
		_status("%s: Ruiny Sescheronu (akt III)" % String(cube_panel.call("_cube_word", 0, "Kanai's Cube")))  # ours
		return true
	cube_panel.call("open_cube")
	return true


## --- Legendary powers (legendary_powers.gd): the worn legendaries' own, the sets', the cube's ---

## The powers in effect: [handle, value] for each worn legendary's power (its value rolled with its
## seed), each earned set power, and the cube's three (at their best value, once the account has it).
func worn_powers() -> Array:
	var out: Array = []
	var worn: Array = []
	for it: Dictionary in equipped.values():
		if broken(it):
			continue
		worn.append(it)
		var p: Array = legendary_powers.item_power(it)
		if int(p[0]) >= 0:
			out.append(p)
	out.append_array(set_bonuses.earned(worn)["powers"])
	if cube_panel != null and loot != null and bool(cube_panel.call("owned", hero_hardcore())):
		var by: Dictionary = loot.get("by_gbid")
		for gb: Variant in current_hero.get("cube_slots", []):
			if by.has(int(gb)):
				var q: Array = legendary_powers.item_power(by[int(gb)], true)
				if int(q[0]) >= 0:
					out.append(q)
	return out


func power_totals() -> Dictionary:
	# a power that runs from its script (power_scripts.gd, 185) is not guessed from its words as well;
	# the words stay for the others
	var list := worn_powers().filter(func(p: Array) -> bool:
		return power_scripts == null or not bool(power_scripts.call("runs_handle", int(p[0]))))
	var key := str(list)
	if key != _power_key:
		_power_key = key
		_powers = legendary_powers.total(list)
	return _powers


## An item's power in words (the chosen language), "" when it has none.
func power_text(item: Dictionary, best := false) -> String:
	var p: Array = legendary_powers.item_power(item, best)
	return legendary_powers.describe(int(p[0]), float(p[1])) if int(p[0]) >= 0 else ""


## A skill's English name (Powers.stl enUS, <base>_name), as the powers' words name it.
func _skill_en(power: String) -> String:
	if not _skill_english.has(power):
		var g := _native_game()
		var list := "StringList" + char(92) + "Powers.stl|enUS"
		var texts: Dictionary = g.call("string_list", list) if g != null and g.call("has", list) else {}
		_skill_english[power] = String(texts.get(SkillsLib.label_hash(power.get_file().get_basename() + "_name"), ""))
	return String(_skill_english[power])


## Bare hands: a fist that grows with the monsters' level (BARE_SHARE of the table's life there), so
## an unarmed hero still fells what it meets (ours).
const BARE_SHARE := 0.25
func _bare_hands() -> float:
	_monster_levels(_native_game())
	var i := monster_level() - 1
	# before the hero's attribute scale (_damage_scale), so the blow lands at BARE_SHARE of the life
	var fist := monster_health[i] * BARE_SHARE * randf_range(0.8, 1.2) / _damage_scale() if i < monster_health.size() else 0.0
	return maxf(randf_range(WEAPON_DAMAGE.x, WEAPON_DAMAGE.y), fist)


## A weapon's blow as it rolls, nothing worn or healed (for the powers' own blows).
func _weapon_roll() -> float:
	var w: Dictionary = equipped.get(3, {})
	var extra := float(gear_stats().get("damage_bonus", 0))
	if not broken(w) and float(w.get("damage_min", 0.0)) > 0.0:
		return maxf(randf_range(float(w["damage_min"]), float(w["damage_min"]) + float(w.get("damage_delta", 0.0))), _bare_hands()) + extra  # never below the fist
	return _bare_hands() + extra


## The foes within `radius` of `at` (but `except`) take `damage` of the hero's, counted as no blow
## of its own (no crits, gems or powers again).
func _hurt_near(at: Vector3, radius: float, damage: float, kind: String, except: Node3D = null) -> int:
	var n := 0
	for other: Node3D in world_actors.duplicate():
		if other != except and is_instance_valid(other) and other.visible and other.get_meta("creature", false) \
				and not other.get_meta("dead", false) and _foe(other) and other.position.distance_to(at) <= radius:
			hurt_foe(other, damage, true, kind, true)
			n += 1
	return n


## A blow's powers: its procs ("N% chance to ... when attacking"), each a weapon blow times its share
## of the element named, on the foe and those within PROC_RADIUS of it (ours: the game's own spells
## are not cast).
const PROC_RADIUS := 8.0
func _power_procs(piece: Node3D, totals: Dictionary) -> void:
	for p: Dictionary in totals.get("procs", []):
		if randf() < float(p["amount"]):
			_hurt_near(piece.position, PROC_RADIUS, _weapon_roll() * float(p.get("share", 1.0)) * _damage_scale(),
					String(p.get("element", "")))


## The burning ground (Fire Walkers): each second, the foes within BURN_RADIUS of the hero take its
## share of a weapon blow as fire (ours: around the hero, walking or not).
const BURN_RADIUS := 5.0
func _power_burn(totals: Dictionary) -> void:
	var share := float(totals.get("burn", 0.0))
	if share <= 0.0 or walker == null or hero_dead or _now() < _burn_next:
		return
	_burn_next = _now() + 1.0
	_hurt_near(walker.position, BURN_RADIUS, _weapon_roll() * share * _damage_scale(), "fire")


## Area Damage: a blow of the hero's now and then (AREA_CHANCE) hurts the other foes near the one hit
## by that share of it (the commonly described rule: 20% within 10 yards; ours in units).
const AREA_CHANCE := 0.2
const AREA_RADIUS := 10.0


func _area_damage(piece: Node3D, damage: float, kind: String) -> void:
	var share := float(gear_stats().get("area_damage", 0.0))
	if share <= 0.0 or randf() >= AREA_CHANCE:
		return
	for other: Node3D in world_actors:
		if other != piece and is_instance_valid(other) and other.visible and other.get_meta("creature", false) \
				and not other.get_meta("dead", false) and _foe(other) and other.position.distance_to(piece.position) <= AREA_RADIUS:
			hurt_foe(other, damage * share, true, kind, true)


## --- Setting gems in sockets: a right click on a gem picks it up, a left click on an item with a free
## socket sets one there (the item worn or carried); a right click or Esc puts the gem back. A gem
## stays in its socket until the jeweler takes them all out (artisan.gd remove_gems). ---

var socket_gem := {}  # the gem being set, {} when none


func begin_socket(gem: Dictionary) -> void:
	socket_gem = gem
	_status("%s -> %s ?" % [_item_name(gem), _word("Socket")])  # which item: the next left click says


## Sets the gem being set in `item` (a carried entry's item or a worn one): false when it has no free
## socket. One gem of the stack is used.
func socket_into(item: Dictionary) -> bool:
	if socket_gem.is_empty():
		return false
	var gem := socket_gem
	if LegendaryGemsLib.is_legendary_gem(gem) and not _is_jewelry(item):  # a legendary gem: a ring or an amulet only
		_status("%s: %s" % [_item_name(gem), _item_name(item)])
		return true
	var total := int((item.get("stats", {}) as Dictionary).get("sockets", 0))
	var gems: Array = item.get("gems", [])
	if gems.size() >= total:
		_status("%s: %s %d / %d" % [_item_name(item), _word("Socket"), gems.size(), total])
		return true  # the click is taken: no equipping
	var made := item.duplicate()  # a copy: a plain row is shared by every item of its kind
	made["gems"] = gems + [int(gem["gbid"])]
	var worn := false
	for slot: int in equipped:
		if equipped[slot] == item:
			equipped[slot] = made
			worn = true
			break
	if not worn:
		for e: Dictionary in carried:
			if e["item"] == item:
				e["item"] = made
				break
	_take_from_bag(gem, false)
	socket_gem = {}
	_status("%s -> %s" % [_item_name(gem), _item_name(made)])
	if worn:
		_hero_progress(_native_game(), false)
	elif inventory_panel != null:
		inventory_panel.call("refresh")
	return true


## A saved item (a gbid, or {"gbid", "affixes", "seed"}) as its row, with its affixes rolled again
## from its seed (loot.gd restore); {} for an unknown gbid.
func _saved_item(saved: Variant) -> Dictionary:
	var gbid := int(saved.get("gbid", 0)) if saved is Dictionary else int(saved)
	var row: Dictionary = (loot.get("by_gbid") as Dictionary).get(gbid, {})
	if row.is_empty() or not saved is Dictionary:
		return row
	var it := row
	if not (saved.get("affixes", []) as Array).is_empty() or LootLib.is_legendary(row):
		it = loot.call("restore", row, saved.get("affixes", []), int(saved.get("seed", 0)), int(saved.get("ancient", 0)),
				int(saved.get("item_level", 0)))
	if not (saved.get("gems", []) as Array).is_empty():  # the gems set in it
		it = it.duplicate()
		it["gems"] = (saved["gems"] as Array).map(func(x: Variant) -> int: return int(x))
	for k: String in ITEM_STATE_KEYS:  # the artisans' work on it, its wear
		if saved.has(k):
			it = it.duplicate() if it == row else it
			it[k] = int(saved[k])
	return it


## --- Inventory, equipment and skills (inventory.gd, skills_panel.gd) ---

## Item type names that hold a weapon class (HERO_WEAPONS: the anim set's weapon maps), found up
## an item's type and its parents. Our reading of the type names.
const WEAPON_CLASSES := {"Sword": 1, "Axe": 1, "Mace": 1, "FistWeapon": 1, "MightyWeapon1H": 1, "Flail1H": 1,
		"Dagger": 1, "CeremonialDagger": 1, "Scythe1H": 1, "Spear": 2, "Sword2H": 3, "Axe2H": 3, "Mace2H": 3,
		"MightyWeapon2H": 3, "Flail2H": 3, "Scythe2H": 3, "Polearm": 4, "Staff": 5, "CombatStaff": 5,
		"Bow": 6, "Crossbow": 7, "Wand": 8, "HandXbow": 17}
const TWO_HANDED := [3, 4, 5, 6, 7]
const BODY_SLOTS := [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13]


func _word(english: String) -> String:
	return String(words.call("text", english)) if words != null else english


## A line of the game's with places ({s1}, {s2}, ...) in the chosen language, the places filled and
## the colour marks ({c_white} ... {/c}) dropped.
static var _colour_mark := RegEx.create_from_string("\\{/?c[^}]*\\}")


func _word_filled(english: String, values: Array) -> String:
	var out := _word(english)
	for i in values.size():
		out = out.replace("{s%d}" % (i + 1), str(values[i]))
	return _colour_mark.sub(out, "", true)


func _item_type(item: Dictionary) -> Dictionary:
	return (loot.get("item_types") as Dictionary).get(int(item.get("type", -1)), {}) if loot != null else {}


## The weapon class of an item (0 when it is not a weapon), from its type and the type's parents.
func _weapon_class(item: Dictionary) -> int:
	var t := _item_type(item)
	var guard := 0
	while not t.is_empty() and guard < 16:
		if WEAPON_CLASSES.has(String(t["name"])):
			return WEAPON_CLASSES[String(t["name"])]
		t = (loot.get("item_types") as Dictionary).get(int(t["parent"]), {})
		guard += 1
	return 0


## The body slots an item fits, best first.
func _slots_for(item: Dictionary) -> Array:
	if loot != null and not bool(loot.call("usable_by", int(item.get("type", -1)), String(hero_stats.get("class", "")))):
		return []  # another class's (a Demon Hunter's cloak on a Monk)
	var slots: Array = (_item_type(item).get("body_slots", []) as Array).filter(func(v: int) -> bool: return v in BODY_SLOTS)
	if slots.is_empty():
		return []
	var cls := _weapon_class(item)
	if cls == 0 and slots.has(3):
		return [4]  # shields, orbs, quivers, mojos: the off hand
	if cls != 0:
		return [3, 4] if slots.has(4) and not cls in TWO_HANDED else [3]
	return slots


## Shops (shop.gd). A vendor's goods come from its Monster record: its Inventory treasure class
## (unlimited goods: buying one leaves it) and its Secondary Inventory (special goods, each sold once
## until the next reroll), rolled at the vendor's level (the monster level, at least VENDOR_LEVEL_MIN)
## with the vendor's own seed; each treasure entry of them is a tab. A vendor whose record names none:
## the treasure class named as its actor (A1_UniqueVendor_Fence_InTown: A1_GenericVendor_Fence_InTown;
## a trailing _01 dropped when only the shorter name exists; ours). The goods are rolled anew (a new
## seed, the special goods back) once the globals' minutes to reroll vendor inventory have passed
## (VENDOR_REROLL_MINUTES when not read), never within VENDOR_REROLL_HOLD seconds of the hero leaving it.
## A sold item goes to the hero's buyback row (BUYBACK_PLACES, the oldest dropped), bought back for
## what it sold for; an item bought is marked vendor_bought (it cannot be salvaged).
const TAG_PRICE_MARKUP := 0x41000
const SELL_SHARE := 0.2   # ours, without the globals: a sold item's share of its price (the game's: 6%)
const VENDOR_LEVEL_MIN := 4
const VENDOR_REROLL_MINUTES := 15.0  # the game's built-in default
const VENDOR_REROLL_HOLD := 60.0
const BUYBACK_PLACES := 12
const FLAG_CANNOT_BE_SOLD := 1 << 6  # ItemDefinition flags (d3sno order: CannotBeSold)
var vendor_stocks := {}   # vendor's place key -> {"tabs": [{"name", "goods", "once"}], "seed", "reroll_at"}
var buyback: Array = []   # the hero's sold items, oldest first (ours: not saved)


## Vendors with no treasure class of their own name (ours, by their trade): Westmarch's as act 4's,
## act 3's alchemist as act 1's. The innkeepers and New Tristram's barkeep sell nothing: their tables
## are empty here (A1's Innkeeper_Misc, the others' Vendor_HealthPotion: the potion is never used up),
## so they talk instead (_open_shop: no goods, no shop).
const NAMED_VENDORS := {"X1_A5_UniqueVendor_Collector": "A4_UniqueVendor_Collector_InTown",
		"X1_A5_UniqueVendor_Fence": "A4_UniqueVendor_Fence_InTown",
		"X1_A5_UniqueVendor_Miner": "A4_UniqueVendor_Miner_InTown",
		"X1_A5_UniqueVendor_WarehouseMiner": "A4_UniqueVendor_Miner_InTown",
		"A3_UniqueVendor_Alchemist": "A1_GenericVendor_Alchemist"}


func _vendor_treasure(actor: String) -> String:
	var g := _native_game()
	var own: String = NAMED_VENDORS.get(actor.get_file().get_basename(), "")
	if g != null and not own.is_empty() and g.call("has", "TreasureClass" + char(92) + own + ".trs"):
		return "TreasureClass" + char(92) + own + ".trs"
	if g == null or not actor.containsn("Vendor"):
		return ""
	var stem := actor.get_file().get_basename()
	var names: Array = [stem, stem.replace("UniqueVendor", "GenericVendor")]
	var plain := stem.trim_suffix("_" + stem.get_slice("_", stem.get_slice_count("_") - 1)) \
			if stem.get_slice("_", stem.get_slice_count("_") - 1).is_valid_int() else stem
	names.append_array([plain, plain.replace("UniqueVendor", "GenericVendor")])
	for n: String in names:
		var tc := "TreasureClass" + char(92) + n + ".trs"
		if g.call("has", tc):
			return tc
	return ""


## Followers (ours): spoken to in town, the Templar, the Scoundrel and the Enchantress join the hero
## as their hireling actors (Hireling_*, one at a time), which follow and fight as a script's companion
## does (meta "follow"); spoken to again in town they leave. The hireling spoken to opens its gear
## (follower_panel.gd), where it can be sent away too. The one hired and each follower's gear are kept
## with the hero; the hired one comes along into every world. Its blows: its own weapon's damage
## (with the gear's flat bonus) when it has one, scaled by its main attribute as the hero's damage is;
## else COMPANION_SHARE of the hero's.
## The game's rules (D3_opis braki 50): a follower is hired only by a hero alone, not in a greater
## rift, not in a boss encounter. Its level is the hero's; its attributes are the Hirelings table's
## base Str/Dex/Int/Vit of its class (GameBalance type 4) plus the Experience rows' follower awards of
## each level reached (row offset 0x12C, by class 1 Templar, 2 Scoundrel, 3 Enchantress), plus its
## gear's attributes times the globals' hireling core attribute bonus multiplier; its main attribute is
## the table's primary damage attribute (as the heroes': 0 Str, 1 Dex, 2 Int). Ours: the award row
## is the level reached (2 .. the hero's); no crit, no skills, no damage absorb (it is never hit), no
## headstone or revive, no Magic Find or experience share to the hero.
const FOLLOWERS := {"Templar": "Hireling_Templar", "Scoundrel": "Hireling_Scoundrel",
		"Enchantress": "Hireling_Enchantress"}
const FOLLOWER_CLASS := {"Templar": 1, "Scoundrel": 2, "Enchantress": 3}  # gHirelingClass
const HIRELINGS_TABLE := "GameBalance\\Hirelings.gam"
var hireling_rows: Array = []  # the Hirelings table's rows, read once
var follower_kind := ""         # the FOLLOWERS key hired, "" for none (saved: hero "follower")
var follower_piece: Node3D = null


func _hire_by(piece: Node3D) -> bool:
	var who := String(piece.get_meta("actor", "")).get_file().get_basename()
	if piece == follower_piece and follower_panel != null and not follower_panel.visible:
		follower_panel.call("open_follower", piece, follower_kind)  # its gear, the backpack beside it
		if not inventory_panel.visible:
			inventory_panel.call("toggle")
		return true
	if piece == follower_piece or (who == follower_kind and not follower_kind.is_empty()):
		_status("%s: %s" % [_follower_name(follower_kind), _word("Dismiss")])
		follower_kind = ""
		if is_instance_valid(follower_piece):
			_gone_follower()
		return true
	if not FOLLOWERS.has(who):
		return false
	if in_greater_rift() or boss_encounter_running():  # the game hires none there
		_status(_word("You cannot hire a follower right now."))
		return true
	if is_instance_valid(follower_piece):
		_gone_follower()
	follower_kind = who
	_status("%s: %s" % [_follower_name(who), _word("Hire")])
	_keep_follower()
	return true


func _follower_armed() -> bool:
	return float((follower_gear.get(follower_kind, {}) as Dictionary).get("weapon", {}).get("damage_min", 0.0)) > 0.0


func _follower_hit() -> float:
	var g: Dictionary = follower_gear.get(follower_kind, {})
	var w: Dictionary = g.get("weapon", {})
	var stats := {}
	for it: Dictionary in g.values():
		var s: Dictionary = loot.call("item_stats", it) if loot != null else {}
		for k: String in s:
			stats[k] = LootLib.add_stat(stats, k, float(s[k]))
	var own := _follower_attributes(stats)
	var main_stat := float(own.get(String(own.get("primary", "")), 0.0))
	var hit := randf_range(float(w["damage_min"]), float(w["damage_min"]) + float(w.get("damage_delta", 0.0)))
	return (hit + float(stats.get("damage_bonus", 0.0))) * (1.0 + main_stat / 100.0)


## The hired follower's attributes: {strength, dexterity, intelligence, vitality, primary}, from the
## Hirelings table, the level awards up to the hero's level and `gear` (its items' stats) times the
## globals' core attribute multiplier (1 when the globals are not read; ours).
func _follower_attributes(gear: Dictionary) -> Dictionary:
	var cls := int(FOLLOWER_CLASS.get(follower_kind, 0))
	var row := _hireling_row(cls)
	var base: PackedFloat32Array = row.get("stats", PackedFloat32Array([0.0, 0.0, 0.0, 0.0]))
	var share := global_value("hireling_core_attribute_multiplier", 1.0)
	var out := {"primary": LootLib.STAT_NAMES[clampi(int(row.get("primary_attribute", 0)), 0, 2)]}
	var table: Array = loot.get("experience") if loot != null else []
	for k in 4:
		var v: float = base[k] if k < base.size() else 0.0
		for level in range(2, mini(hero_level, table.size()) + 1):  # each level-up's award
			var awards: Array = (table[level - 1] as Dictionary).get("hireling_stats", [])
			if cls < awards.size():
				v += float((awards[cls] as PackedInt32Array)[k])
		out[LootLib.STAT_NAMES[k]] = v + float(gear.get(LootLib.STAT_NAMES[k], 0.0)) * share
	return out


## A follower class's Hirelings row (1 Templar, 2 Scoundrel, 3 Enchantress; by the table's order
## after its "none" row, else by name), {} without the table.
func _hireling_row(cls: int) -> Dictionary:
	var g := _native_game()
	if hireling_rows.is_empty() and g != null:
		var files: Array = [HIRELINGS_TABLE] if g.call("has", HIRELINGS_TABLE) \
				else Array(g.call("list", "GameBalance" + char(92) + "*Hireling*.gam"))
		for f: String in files:
			hireling_rows = (g.call("balance_info", f) as Dictionary).get("hirelings", [])
			if not hireling_rows.is_empty():
				break
	for r: Dictionary in hireling_rows:
		if String(r.get("name", "")).to_lower().contains(follower_kind.to_lower()) and not follower_kind.is_empty():
			return r
	return hireling_rows[cls] if cls >= 0 and cls < hireling_rows.size() else {}


func _follower_name(kind: String) -> String:
	return _word(kind)


func _gone_follower() -> void:
	_take_out_piece(follower_piece)
	follower_piece = null


## A put-out actor taken out of the world (a follower sent away, a pet dismissed): off the wanderers,
## the pickable actors, the animated ones, the bodies in the way, then freed.
func _take_out_piece(piece: Node3D) -> void:
	for w: Dictionary in wanderers.duplicate():
		if w["piece"] == piece:
			wanderers.erase(w)
	world_actors.erase(piece)
	for p: AnimationPlayer in world_players.duplicate():  # its animations, its sounds' players
		if p.get_parent() == piece:
			world_players.erase(p)
	var sq: Variant = body_square.get(piece)  # no longer in anyone's way
	if sq != null:
		bodies[sq].erase(piece)
		body_square.erase(piece)
	turn_targets.erase(piece)
	piece.queue_free()


## The hired follower is put out beside the hero once a world stands (and again when it is gone).
func _keep_follower() -> void:
	if follower_kind.is_empty() or is_instance_valid(follower_piece) or walker == null \
			or not is_instance_valid(walker) or walk_map == null or walk_map.is_empty() or hero_dead:
		return
	var at := walk_map.centre_of(walk_map.nearest_walkable(walker.position - Vector3(FOLLOW_GAP, 0, 0), 20))
	follower_piece = spawn_monster("Actor\\%s.acr" % FOLLOWERS[follower_kind], at, false)
	if follower_piece != null:
		follower_piece.set_meta("follow", true)
		follower_piece.set_meta("hireling", follower_kind)
	else:
		follower_kind = ""  # its actor is missing: no follower


## --- The hero's pets (braki2 184). One way in, spawn_hero_pet(owner, actor, power, kind, ...), for the
## summoning powers' scripts and, until those run, for the summoning skills (SUMMON_SKILLS). A pet is
## registered under its pet type (`kind`, PETTYPE_* of script_constants.tsv, -1 .. 68) with a maximum
## for that type: when the type is full one of it is dismissed first, the one the caller's compare
## rule puts first (compare.call(a, b): a goes before b), else the oldest. hero_pet_added (the owner's
## buffs' OnPetAddEffect: owner, pet, pet type, actor) and hero_pet_dismissed (OnPetDismissEffect) are
## sent for the powers' scripts. Stats: every 20 game ticks (PET_UPDATE_EVERY) a pet copies its
## owner's (meta "owner_attributes": Str, Dex, Int, Vit and the primary one, crit chance, its cap and
## crit damage, dodge, damage vs elites, resistances, armour, life, life on hit / per kill / steal /
## regen, Damage_Percent_All_From_Skills plus the summoning skill's own bonus, Damage_Dealt_Percent
## _Bonus by type); its blow is the owner's weapon hit raised by the primary attribute, times the pet
## damage scalar (by default the summoning skill's description's share of a weapon's blow, per pet),
## then crit, elites, skills, damage type, the monster's resistance and armour and the gems' pet
## factor, dealt as the hero's (the kill counts as the hero's). Target: among the foes within the
## power's Pet Search Radius (0x58800; PET_SEARCH_RANGE without it) of the owner, the lowest score of
## 0.75 x its distance to the owner + 0.25 x its distance to the pet + 10 x the pets (and the hero)
## already on it, -10 for the pet's current target. With none a pet follows its owner (FOLLOW_GAP, put
## beside it past FOLLOW_WARP). Travel: when the world changes every pet that may travel (all but
## the static types and the ones without a walk) comes along beside the owner, its time left kept.
## Ours: one owner, the hero; the pets are not struck by the monsters (their life and the copied
## defences are kept for when they are); the swing every FIGHT_EVERY and the reach of a melee one
## (FIGHT_CLOSE), PET_STATIC_REACH of one that stands, PET_RETARGET_EVERY, PET_SPAWN_*; the pet procs
## (buff events "for pets") wait for the powers' scripts; Actor_Updates_Attributes_From_Owner is not
## read (every pet copies).
signal hero_pet_added(pet_owner: Node3D, pet: Node3D, kind: int, actor: String)
signal hero_pet_dismissed(pet_owner: Node3D, pet: Node3D)
const PET_UPDATE_EVERY := 20.0 / 60.0
const PET_RETARGET_EVERY := 0.25
const PET_SEARCH_RANGE := 35.0
const PET_STATIC_REACH := 40.0
const PET_SPAWN_NEAR := 4.0
const PET_SPAWN_FAR := 9.0
const TAG_PET_SEARCH_RADIUS := 0x58800  # Pet Search Radius (d3sno cov_tags power_tuning)
## The pet types that stand where they are put and do not travel: the Witch Doctor's statue totems (3,
## 4) and the generic static pets (17 .. 23).
const PET_STATIC_KINDS := [3, 4, 17, 18, 19, 20, 21, 22, 23]
## The summoning skills until their scripts run (ours: the actors by their names in Actor\*, the pet
## types by name where one fits, else a generic pet type per skill): power -> {"actors" (one cast puts
## out the description's count, these in turn; their number when it gives none), "female" (the
## heroine's), "kind", "count" (when the description gives none: Command Skeletons' 7, its Script
## Formula 0)}. The count, the time they last and how many may be out come from the description
## (SkillsLib.summon_words). Not here: the Necromancer's Skeletal Mages and Golem and the Crusader's
## Phalanx (their pets' actors were not found by name).
const SUMMON_SKILLS := {
	"Witchdoctor_SummonZombieDog": {"actors": ["WD_ZombieDog"], "kind": 5},  # PETTYPE_WITCHDOCTOR_ZOMBIE
	"Witchdoctor_Gargantuan": {"actors": ["WD_Gargantuan"], "kind": 10},
	"Witchdoctor_FetishArmy": {"actors": ["Fetish_Melee_A"], "kind": 11},
	"Wizard_MirrorImage": {"actors": ["Wizard_MirrorImage_Male"], "female": ["Wizard_MirrorImage_Female"],
			"kind": 1},  # PETTYPE_WIZARDMIRRORIMAGE
	"Wizard_Hydra": {"actors": ["Wizard_HydraHead_Default_1", "Wizard_HydraHead_Default_2",
			"Wizard_HydraHead_Default_3"], "kind": 17},
	"X1_Monk_MysticAlly_v2": {"actors": ["Monk_male_mysticAlly"], "female": ["Monk_female_mysticAlly"], "kind": 12},
	"Barbarian_CallOfTheAncients": {"actors": ["Barbarian_CallOfTheAncients_1", "Barbarian_CallOfTheAncients_2",
			"Barbarian_CallOfTheAncients_3"], "kind": 13},
	"P6_Necro_CommandSkeletons": {"actors": ["p6_necro_commandSkeletons_A"], "kind": 14, "count": 7},
	"P6_Necro_Simulacrum": {"actors": ["p6_Necro_simulacrum_male"], "kind": 6},  # PETTYPE_NECROMANCER_SIMULACRUM
	"DemonHunter_Sentry": {"actors": ["DH_sentry"], "kind": 18},
	"X1_DemonHunter_Companion": {"actors": ["DH_Companion"], "kind": 25},  # PETTYPE_COMPANION
}
## The pets out: [{"piece", "owner", "kind", "power", "actor", "born", "until" (_now; INF: until
## dismissed), "max", "scalar", "damage" (its damage type), "search", "w" (its wanderer, {} for one that
## stands), "travels", "target", "retarget"}].
var hero_pets: Array = []
var pets_travelling: Array = []  # the pets that come along into the next world (the entries' numbers)
var pet_update_left := 0.0


func spawn_hero_pet(pet_owner: Node3D, actor_sno: Variant, power: String, kind: int, max_count := -1,
		seconds := 0.0, scalar := -1.0, compare := Callable()) -> Node3D:
	return _put_out_pet(pet_owner, actor_sno, power, kind, max_count, seconds, scalar, compare, true)


## The hero's pets (pieces) of pet type `kind`, every type for -2.
func hero_pets_of(kind := -2) -> Array:
	var out := []
	for e: Dictionary in hero_pets:
		if is_instance_valid(e["piece"]) and (kind == -2 or int(e["kind"]) == kind):
			out.append(e["piece"])
	return out


## An actor named by path, by name or by SNO handle as its path ("" when none).
func _pet_actor_path(g: Object, actor_sno: Variant) -> String:
	if actor_sno is int or actor_sno is float:
		var n := String(g.call("sno_name", 1, int(actor_sno)))
		return "" if n.is_empty() else "Actor" + char(92) + n + ".acr"
	var text := String(actor_sno)
	if text.is_empty() or text.contains(char(92)):
		return text
	return "Actor" + char(92) + text + ".acr"


func _put_out_pet(pet_owner: Node3D, actor_sno: Variant, power: String, kind: int, max_count: int, seconds: float,
		scalar: float, compare: Callable, announce: bool) -> Node3D:
	var g := _native_game()
	if g == null or walker == null or not is_instance_valid(walker) or walk_map == null or walk_map.is_empty():
		return null
	if pet_owner == null or not is_instance_valid(pet_owner):
		pet_owner = walker
	if pet_owner != walker:
		return null  # only the hero has pets (one player)
	var actor := _pet_actor_path(g, actor_sno)
	if actor.is_empty() or not bool(g.call("has", actor)):
		return null
	if max_count > 0:  # the type full: one of it goes first (the compare rule's first, else the oldest)
		var same := hero_pets.filter(func(o: Dictionary) -> bool: return int(o["kind"]) == kind)
		while same.size() >= max_count:
			var out: Dictionary = same[0]
			for o: Dictionary in same:
				if compare.is_valid():
					if is_instance_valid(o["piece"]) and is_instance_valid(out["piece"]) and bool(compare.call(o["piece"], out["piece"])):
						out = o
				elif float(o["born"]) < float(out["born"]):
					out = o
			same.erase(out)
			_dismiss_hero_pet(out)
	var turn := randf() * TAU
	var near := pet_owner.position + Vector3(cos(turn), sin(turn), 0.0) * randf_range(PET_SPAWN_NEAR, PET_SPAWN_FAR)
	var piece := spawn_monster(actor, walk_map.centre_of(walk_map.nearest_walkable(near, 20)))
	if piece == null:
		return null
	piece.set_meta("hero_pet", kind)
	piece.set_meta("pet_owner", pet_owner)
	piece.set_meta("team", TEAM_PLAYERS)
	piece.set_meta("team_override", TEAM_PLAYERS)
	var w: Dictionary = {}
	if not wanderers.is_empty() and (wanderers.back() as Dictionary)["piece"] == piece:
		w = wanderers.back()
	var fixed: bool = kind in PET_STATIC_KINDS or w.is_empty()
	if fixed:
		w = {}  # it stands where it was put (stepped by _step_hero_pets, never walked)
	var known := not power.is_empty() and bool(g.call("has", power))
	var search := SkillsLib.value_or(g, power, TAG_PET_SEARCH_RADIUS, 0.0) if known else 0.0
	var now := _now()
	var e := {"piece": piece, "owner": pet_owner, "kind": kind, "power": power, "actor": actor, "born": now,
			"until": now + seconds if seconds > 0.0 else INF, "max": max_count,
			"scalar": scalar if scalar >= 0.0 else (_skill_share(g, power) if known else COMPANION_SHARE),
			"damage": _skill_kind(g, power) if known else "", "search": search if search > 0.0 else PET_SEARCH_RANGE,
			"w": w, "travels": not fixed, "target": null, "retarget": 0.0}
	hero_pets.append(e)
	_pet_attributes(e, _pet_owner_attributes(), power_totals())
	if scripting != null and scripting.has_method("adopt_piece"):
		scripting.call("adopt_piece", piece)
	if announce:
		hero_pet_added.emit(pet_owner, piece, kind, actor)
	return piece


func _dismiss_hero_pet(e: Dictionary) -> void:
	hero_pets.erase(e)
	if not is_instance_valid(e["piece"]):
		return
	var piece: Node3D = e["piece"]
	hero_pet_dismissed.emit(e["owner"] if is_instance_valid(e["owner"]) else null, piece)
	if scripting != null and piece.has_meta("script_id"):
		var a: Dictionary = (scripting.get("actors") as Dictionary).get(float(piece.get_meta("script_id")), {})
		if not a.is_empty():
			a["alive"] = false
			a["deleted"] = true
	_take_out_piece(piece)


## The owner's numbers a pet copies (the hero's totals now).
func _pet_owner_attributes() -> Dictionary:
	var gear := gear_stats()
	var primary := String(hero_stats.get("primary", ""))
	var out := {"primary": primary, "primary_value": float(hero_stats.get(primary, 0.0)),
			"crit_chance": float(hero_stats.get("crit_chance", 0.0)) + float(gear.get("crit_chance", 0.0)),
			"crit_cap": float(hero_stats.get("crit_cap", 1.0)), "crit_damage": _crit_multiplier(gear),
			"dodge": float(gear.get("dodge_chance", 0.0)), "elite_damage": float(gear.get("elite_damage", 0.0)),
			"armor": _armour(), "life_max": life_max, "life_percent": float(gear.get("life_percent", 0.0)),
			"life_on_hit": float(gear.get("life_on_hit", 0.0)), "life_per_kill": float(gear.get("life_per_kill", 0.0)),
			"life_steal": float(gear.get("life_steal", 0.0)),
			"life_regen": float(hero_stats.get("base_life_regen", 0.0)) + float(gear.get("life_regen", 0.0)),
			"resist_all": float(gear.get("resist_all", 0.0)), "skills_damage": float(gear.get("skills_damage", 0.0))}
	for k: String in LootLib.STAT_NAMES:
		out[k] = float(hero_stats.get(k, 0.0))
	for k: String in RESIST_KINDS:
		out["resist_" + k] = float(gear.get("resist_" + k, 0.0))
		out["damage_dealt_" + k] = float(gear.get("damage_dealt_" + k, 0.0))
	return out


## A pet's copy of its owner's numbers, its summoning skill's own damage bonus added to the skills'.
func _pet_attributes(e: Dictionary, base: Dictionary, powers: Dictionary) -> void:
	if not is_instance_valid(e["piece"]):
		return
	var a := base.duplicate()
	if not String(e["power"]).is_empty():
		a["skills_damage"] = float(a["skills_damage"]) + LegendaryPowersLib.for_skill(powers, "skill_damage",
				_skill_en(String(e["power"])))
	(e["piece"] as Node3D).set_meta("owner_attributes", a)


## Each frame: the pets' times, their copied numbers, their targets, their blows and their following.
func _step_hero_pets(delta: float) -> void:
	if hero_pets.is_empty():
		return
	var now := _now()
	pet_update_left -= delta
	var base := {}
	var powers := {}
	if pet_update_left <= 0.0:
		pet_update_left = PET_UPDATE_EVERY
		base = _pet_owner_attributes()
		powers = power_totals()
	for e: Dictionary in hero_pets.duplicate():
		if not is_instance_valid(e["piece"]) or (e["piece"] as Node3D).get_meta("dead", false) or float(e["until"]) <= now:
			_dismiss_hero_pet(e)
			continue
		var piece: Node3D = e["piece"]
		if not base.is_empty():
			_pet_attributes(e, base, powers)
		if walker == null or not is_instance_valid(walker) or hero_dead or piece.get_meta("acting", false) \
				or float(piece.get_meta("stunned_until", -INF)) > now:
			continue
		e["retarget"] = float(e["retarget"]) - delta
		if float(e["retarget"]) <= 0.0 or not _pet_target_ok(e["target"]):
			e["retarget"] = PET_RETARGET_EVERY
			e["target"] = _pet_target(e)
		var w: Dictionary = e["w"]
		if not _pet_target_ok(e["target"]):
			if not w.is_empty():
				_step_follower(w, piece, w["player"], delta)  # none to fight: after its owner
			continue
		var foe: Node3D = e["target"]
		var d := _flat_distance(piece.position, foe.position)
		if not w.is_empty() and d > FIGHT_CLOSE + _pad_radius(foe):
			_pet_walk(w, piece, delta, foe.position)
			continue
		if not w.is_empty() and not (w["path"] as PackedVector3Array).is_empty():
			w["path"] = PackedVector3Array()
			(w["player"] as AnimationPlayer).play(&"idle", BLEND_TIME)
		_turn_to(piece, atan2(foe.position.y - piece.position.y, foe.position.x - piece.position.x))
		if now < float(piece.get_meta("next_swing", 0.0)):
			continue
		piece.set_meta("next_swing", now + FIGHT_EVERY * randf_range(0.85, 1.15))
		var length := _act_once(_native_game(), piece, TAG_ATTACK, false, 0.05, false)
		get_tree().create_timer(_contact_of(piece, length)).timeout.connect(_pet_blow.bind(e, foe))


func _pet_target_ok(t: Variant) -> bool:
	return is_instance_valid(t) and not (t as Node3D).get_meta("dead", false) and _foe(t as Node3D)


## The foe a pet goes for: the lowest score (see above); null when none is in reach.
func _pet_target(e: Dictionary) -> Node3D:
	var piece: Node3D = e["piece"]
	var fixed := (e["w"] as Dictionary).is_empty()
	var best: Node3D = null
	var best_score := INF
	for foe: Node3D in world_actors:
		if not is_instance_valid(foe) or foe == piece or not foe.get_meta("creature", false) or not foe.visible \
				or foe.get_meta("dead", false) or absf(foe.position.z - piece.position.z) > 12.0 or not _foe(foe):
			continue
		var to_pet := _flat_distance(foe.position, piece.position)
		var to_owner := _flat_distance(foe.position, walker.position)
		if (fixed and to_pet > PET_STATIC_REACH) or (not fixed and to_owner > float(e["search"])):
			continue
		var busy := 1 if is_same(attack_target, foe) else 0
		for o: Dictionary in hero_pets:
			if not is_same(o, e) and is_same(o["target"], foe):
				busy += 1
		var score := 0.75 * to_owner + 0.25 * to_pet + 10.0 * busy - (10.0 if is_same(e["target"], foe) else 0.0)
		if score < best_score:
			best_score = score
			best = foe
	return best


## A walking pet goes toward `to` (a path, made again now and then).
func _pet_walk(w: Dictionary, piece: Node3D, delta: float, to: Vector3) -> void:
	var player: AnimationPlayer = w["player"]
	w["replan"] = float(w.get("replan", 0.0)) - delta
	var path: PackedVector3Array = w["path"]
	if path.is_empty() or float(w["replan"]) <= 0.0:
		w["replan"] = 0.4
		path = walk_map.find_path(piece.position, to) if walk_map != null and not walk_map.is_empty() else PackedVector3Array()
		if path.size() > 1:
			path.remove_at(0)
		else:
			path = PackedVector3Array([to])
		w["path"] = path
		if player.current_animation != &"walk":
			player.play(&"walk", BLEND_TIME)
	_advance(w, piece, player, maxf(_move_speed(player, WANDER_SPEED), WALK_SPEED) * float(w["scale"]) * delta)


## A pet's blow landing on `foe` (see above).
func _pet_blow(e: Dictionary, foe: Node3D) -> void:
	if not is_instance_valid(e["piece"]) or not _pet_target_ok(foe) or not hero_pets.has(e):
		return
	var piece: Node3D = e["piece"]
	var a: Dictionary = piece.get_meta("owner_attributes") if piece.has_meta("owner_attributes") else {}
	var kind := String(e["damage"])
	var damage := _weapon_hit() * (1.0 + float(a.get("primary_value", 0.0)) / 100.0) * float(e["scalar"])
	if randf() < minf(float(a.get("crit_chance", 0.0)), float(a.get("crit_cap", 1.0))):
		damage *= float(a.get("crit_damage", 1.0))
	if not _rank(foe).is_empty():
		damage *= 1.0 + float(a.get("elite_damage", 0.0))
	damage *= 1.0 + float(a.get("skills_damage", 0.0))
	damage *= 1.0 + float(a.get("damage_dealt_" + (kind if not kind.is_empty() else "physical"), 0.0))
	var k := kind if kind in RESIST_KINDS else "physical"
	damage *= (1.0 - resist_share(monster_resistance(foe, k), hero_level)) \
			* (1.0 - armour_share(monster_armour(foe), hero_level))
	hurt_foe(foe, damage * float(_gem("pet_factor", [], 1.0)), false, kind)


## The world is left: the pets that travel are kept to come along (_pets_arrive); the others go.
func _pets_leave_world() -> void:
	var now := _now()
	for e: Dictionary in hero_pets:
		if not is_instance_valid(e["piece"]):
			continue
		if bool(e["travels"]) and float(e["until"]) > now and not (e["piece"] as Node3D).get_meta("dead", false):
			pets_travelling.append({"actor": e["actor"], "power": e["power"], "kind": e["kind"], "until": e["until"],
					"max": e["max"], "scalar": e["scalar"]})
		else:
			hero_pet_dismissed.emit(e["owner"] if is_instance_valid(e["owner"]) else null, e["piece"])
	hero_pets = []


## Once the next world stands, the travelling pets are put out beside the hero, their time left kept.
func _pets_arrive() -> void:
	if pets_travelling.is_empty() or walker == null or not is_instance_valid(walker) or walk_map == null \
			or walk_map.is_empty() or hero_dead:
		return
	var going := pets_travelling
	pets_travelling = []
	var now := _now()
	for t: Dictionary in going:
		var until := float(t["until"])
		if until <= now:
			continue
		_put_out_pet(walker, t["actor"], String(t["power"]), int(t["kind"]), int(t["max"]),
				until - now if until != INF else 0.0, float(t["scalar"]), Callable(), false)


## A summoning skill's moment of contact (SUMMON_SKILLS): its pets put out (spawn_hero_pet). False when
## the skill is none of them or none could be put out (it then strikes as any skill).
func _summon_skill(g: Object, power: String) -> bool:
	var stem := power.get_file().get_basename()
	if g == null or walker == null or not SUMMON_SKILLS.has(stem):
		return false
	var spec: Dictionary = SUMMON_SKILLS[stem]
	var actors: Array = spec["female"] if _hero_female() and spec.has("female") else spec["actors"]
	var list := "StringList" + char(92) + "Powers.stl|enUS"
	var texts: Dictionary = g.call("string_list", list) if g.call("has", list) else {}
	var words: Dictionary = SkillsLib.summon_words(g, power, texts) if not texts.is_empty() else {"count": 0, "seconds": 0.0, "max": 0}
	var count := int(words["count"]) if int(words["count"]) > 0 else int(spec.get("count", actors.size()))
	var most := (int(words["max"]) if int(words["max"]) > 0 else 1) * count
	var made := 0
	for i in count:
		var actor := "Actor" + char(92) + String(actors[i % actors.size()]) + ".acr"
		if spawn_hero_pet(walker, actor, power, int(spec["kind"]), most, float(words["seconds"])) != null:
			made += 1
	return made > 0


## Healers: the actors tagged 0x70003 (Brother Malachi in New Tristram, the keep's, Caldeum's and
## Westmarch's priests). Spoken to, they give the hero's life back in full (the tag's meaning and the
## healing are our reading).
const TAG_HEALER := 0x70003


func _heal_by(piece: Node3D) -> bool:
	var g := _native_game()
	if g == null or hero_dead or not ((g.call("actor_info", String(piece.get_meta("actor", ""))) as Dictionary) \
			.get("tags", {}) as Dictionary).has(TAG_HEALER):
		return false
	life = life_max
	_status("%s: %d / %d" % [_creature_name(piece), int(life), int(life_max)])
	_show_progress()
	return true


func _open_shop(piece: Node3D) -> bool:
	if shop_panel == null or loot == null:
		return false
	var actor := String(piece.get_meta("actor", ""))
	if actor.get_file().get_basename() == KADALA:
		return _open_kadala(piece)
	var goods := _vendor_goods(piece, actor)
	if goods.is_empty():
		return false  # nothing to sell (an innkeeper): it talks
	var info: Dictionary = _native_game().call("actor_info", actor)
	var markup := float((info.get("tags", {}) as Dictionary).get(TAG_PRICE_MARKUP, 1.0))
	if markup <= 0.0:
		markup = 1.0
	shop_panel.call("open_shop", piece, _creature_name(piece), goods, markup)
	serve(piece, "open")
	if not inventory_panel.visible:
		inventory_panel.call("toggle")
	return true


## --- Blood Shards, Kadala and the keystones ---
## Blood Shards (the HoradricRelic item, kept as a count: the hero's "blood_shards") fall from a rift's
## guardian (RIFT_SHARDS; a greater rift's GREATER_RIFT_SHARDS times its tier's Blood Shard bonus,
## x1_TieredLootRunLevels.gam) and from a Horadric Cache (CACHE_SHARDS); the hero holds at most its
## stack's size (500) plus SHARD_CAP_PER_TIER for each tier of the account's Highest_Solo_Rift_Level
## (account_rift_best; the game's words: "Increase your maximum Blood Shard count by successfully
## completing solo Greater Rifts"). A currency pile (Blood Shards, gold: the Gold1 row's maximum stack,
## 0 none) that would take the hero above its limit is not taken at all: it stays whole on the ground
## and the hero is told (_pickup_refused). Kadala
## (X1_RandomItemNPC) sells her treasure class's mystery items (PH_Helm ... PH_Phylactery) for them,
## each at its item definition's CostAlt (the special currency's price; MYSTERIES' own when the data
## has none, ours): bought, it is its RandomItemTreasureClass rolled at max(hero level, its required
## level), with Magic Find and the pity bonus suppressed and the crafter's ancient chance; the Blood
## Shards are taken only when the roll gave an item. She buys nothing. A Nephalem Rift's guardian drops
## a Greater Rift Keystone (GreaterLootRunKey); opening a greater rift takes one. The counts are ours.
const KADALA := "X1_RandomItemNPC"
const KEYSTONE := "GreaterLootRunKey"
const SHARD_ITEM := "HoradricRelic"
const RIFT_SHARDS := Vector2i(5, 10)
const GREATER_RIFT_SHARDS := 10.0
const CACHE_SHARDS := Vector2i(10, 20)
const SHARD_CAP_PER_TIER := 10
## Kadala's mystery items: [item, its item type, the tab, the price in Blood Shards (ours: used only
## when the item's CostAlt is not read)].
const MYSTERIES := [["PH_Helm", "Helm", "Armor", 25], ["PH_Shoulders", "Shoulders", "Armor", 25],
		["PH_ChestArmor", "ChestArmor", "Armor", 25], ["PH_Gloves", "Gloves", "Armor", 25],
		["PH_Bracers", "Bracers", "Armor", 25], ["PH_Belt", "Belt", "Armor", 25], ["PH_Pants", "Legs", "Armor", 25],
		["PH_Boots", "Boots", "Armor", 25], ["PH_1HWeapon", "MysteryWeapon1H", "Weapons", 75],
		["PH_2HWeapon", "MysteryWeapon2H", "Weapons", 75], ["PH_Shield", "Shield", "Weapons", 25],
		["PH_Orb", "Orb", "Weapons", 25], ["PH_Mojo", "Mojo", "Weapons", 25], ["PH_Quiver", "Quiver", "Weapons", 25],
		["PH_Phylactery", "NecromancerOffhand", "Weapons", 25], ["PH_Ring", "Ring", "Jewelry", 50], ["PH_Amulet", "Amulet", "Jewelry", 100]]


func shard_cap() -> int:
	var row := _row_named(SHARD_ITEM)
	return maxi(1, int(row.get("max_stack", 500))) + SHARD_CAP_PER_TIER * account_rift_best()


## Highest_Solo_Rift_Level: the account's best greater rift tier cleared (any of its heroes, of the
## hero's partition: hardcore or not; ours: no seasons), read from the heroes once per hero played,
## with the hero's own best now.
var _account_rift := {}


func account_rift_best() -> int:
	var hard := hero_hardcore()
	if not _account_rift.has(hard):
		var best := 0
		for h: Dictionary in HeroesLib.list():
			if bool(h.get("hardcore", false)) == hard and String(h.get("id", "")) != String(current_hero.get("id", "?")):
				best = maxi(best, int(h.get("rift_best", 0)))
		_account_rift[hard] = best
	return maxi(int(_account_rift[hard]), int(current_hero.get("rift_best", 0)))


## The gold limit: the Gold1 row's maximum stack (0: none, as the game's data has it).
func gold_cap() -> int:
	var top := int(_row_named("Gold1").get("max_stack", 0))
	return top if top > 1 else 0


## A currency pile not taken (the hero's count plus the whole pile above its limit): said once while
## the hero stays near it (_take_gold_near).
func _pickup_refused(piece: Node3D, auto: bool, name: String, have: int, top: int) -> void:
	if not auto or not piece.has_meta("pick_failed"):
		_status("%s %d / %d" % [name, have, top])  # (ours: the game's message and sound are not read)
	piece.set_meta("pick_failed", true)


func add_shards(count: int) -> void:
	var before := blood_shards
	blood_shards = clampi(blood_shards + count, 0, shard_cap())
	if count > 0:
		_status("+%d %s%s" % [blood_shards - before, _item_name({"name": SHARD_ITEM}),
				"" if blood_shards - before == count else " (%d / %d)" % [blood_shards, shard_cap()]])
	_show_progress()


var _rows_named := {}


func _row_named(name: String) -> Dictionary:
	if not _rows_named.has(name) and loot != null:
		var found: Array = (loot.get("items") as Array).filter(func(r: Dictionary) -> bool: return String(r["name"]) == name)
		_rows_named[name] = found[0] if not found.is_empty() else {}
	return _rows_named.get(name, {})


func _drop_shards(g: Object, count: int, at: Vector3) -> void:
	var row := _row_named(SHARD_ITEM)
	if count > 0 and not row.is_empty():
		get_tree().create_timer(DROP_DELAY).timeout.connect(func() -> void: _drop(g, {"shards": count, "item": row}, at))


func _drop_named(g: Object, name: String, at: Vector3) -> void:
	var row := _row_named(name)
	if not row.is_empty():
		get_tree().create_timer(DROP_DELAY).timeout.connect(func() -> void:
			_drop(g, {"item": row}, at + Vector3(randf_range(-2, 2), randf_range(-2, 2), 0)))


## The Greater Rift Keystones the hero carries.
func keystones() -> int:
	var n := 0
	for e: Dictionary in carried:
		if String(e["item"].get("name", "")) == KEYSTONE:
			n += int(e.get("count", 1))
	return n


func _use_keystone() -> bool:
	for e: Dictionary in carried:
		if String(e["item"].get("name", "")) == KEYSTONE:
			_take_from_bag(e["item"], false)
			return true
	return false


func _open_kadala(piece: Node3D) -> bool:
	var tabs := {}
	var order: Array = []
	for m: Array in MYSTERIES:
		if _mystery_rows(String(m[1])).is_empty():
			continue  # a type the data has no items of
		var shown: Dictionary = (_mystery_rows(String(m[1]))[0] as Dictionary).duplicate()
		shown["mystery"] = String(m[0])
		shown["mystery_type"] = String(m[1])
		var ph := _row_named(String(m[0]))
		shown["shard_cost"] = int(ph["cost_alt"]) if int(ph.get("cost_alt", 0)) > 0 else int(m[3])
		shown.erase("affixes")
		if not tabs.has(m[2]):
			tabs[m[2]] = []
			order.append(m[2])
		(tabs[m[2]] as Array).append(shown)
	var stock: Array = order.map(func(t: String) -> Dictionary: return {"name": t, "goods": tabs[t]})
	if stock.is_empty():
		return false
	shop_panel.call("open_shop", piece, _creature_name(piece), stock, 1.0, "shards")
	serve(piece, "open")
	if not inventory_panel.visible:
		inventory_panel.call("toggle")
	return true


var _mysteries := {}


## The wearable items of a type (its name anywhere in their type chain), lowest level first.
func _mystery_rows(type_name: String) -> Array:
	if not _mysteries.has(type_name) and loot != null:
		var types: Dictionary = loot.get("item_types")
		var rows: Array = (loot.get("items") as Array).filter(func(r: Dictionary) -> bool:
			if not loot.call("wearable", r) or loot.call("is_quest", r) or String(r["name"]).begins_with("PH_") \
					or String(r["name"]).containsn("promo") or String(r["name"]).begins_with("Transmog") \
					or String(r["name"]).containsn("_Retro"):  # looks only, promotions
				return false
			var chain: Array = (loot.call("type_chain", int(r.get("type", -1))) as Array).map(func(t: int) -> String:
				return String((types.get(t, {}) as Dictionary).get("name", "")))
			return is_mystery_kind(type_name, chain))
		rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["level"]) < int(b["level"]))
		_mysteries[type_name] = rows
	return _mysteries.get(type_name, [])


## Is an item of the type chain `chain` (names, its own type first) one of Kadala's `kind`: the type
## itself up the chain, or MysteryWeapon1H / 2H for a weapon of one or two hands (WEAPON_CLASSES).
static func is_mystery_kind(kind: String, chain: Array) -> bool:
	if kind == "MysteryWeapon1H" or kind == "MysteryWeapon2H":
		if not chain.has("Weapon"):
			return false
		for n: String in chain:
			if WEAPON_CLASSES.has(n):
				return TWO_HANDED.has(int(WEAPON_CLASSES[n])) == (kind == "MysteryWeapon2H")
		return false
	return chain.has(kind)


## A mystery item bought from Kadala: its RandomItemTreasureClass rolled (mystery_roll); without
## one (older data), a random item of its type for the hero's level, rolled as a drop is (ours).
func reveal_mystery(item: Dictionary) -> Dictionary:
	var ph := _row_named(String(item.get("mystery", "")))
	if not String(ph.get("random_item_treasure", "")).is_empty():
		return mystery_roll(ph)
	var rows := _mystery_rows(String(item.get("mystery_type", "")))
	if randf() < float(loot.call("legendary_chance")):
		var names := {}
		for r: Dictionary in rows:
			names[String(r["name"])] = true
		var leg: Dictionary = loot.call("legendary", hero_level, func(r: Dictionary) -> bool: return names.has(String(r["name"])))
		if not leg.is_empty():
			leg = leg.duplicate()
			leg["unidentified"] = 1
			return leg
	var plain := rows.filter(func(r: Dictionary) -> bool: return not LootLib.is_legendary(r))
	var fit := plain.filter(func(r: Dictionary) -> bool: return int(r["level"]) <= hero_level)
	if fit.is_empty():
		fit = plain.slice(0, 1)
	if fit.is_empty():
		return {}
	var it: Dictionary = loot.call("enchant", fit.pick_random(), hero_level)
	if int(it.get("quality", 0)) == 3:
		it = it.duplicate()
		it["unidentified"] = 1
	return it


## A mystery item's treasure class rolled for the hero: at max(hero level, its required level), Magic
## Find and the pity bonus suppressed, the crafter's ancient chance; the first item is returned (a
## legendary unidentified), any others go to the backpack or the ground; {} when it gave none.
func mystery_roll(ph: Dictionary) -> Dictionary:
	var kept := [loot.get("magic_find"), loot.get("unlucky_per_hour"), loot.get("rift_ancient_chance")]
	loot.set("magic_find", 0.0)
	loot.set("unlucky_per_hour", 0.0)
	loot.set("rift_ancient_chance", float(loot.get("crafter_ancient_chance")))
	var at_level := maxi(hero_level, int(ph.get("required_level", 1)))
	var rolled: Array = loot.call("roll", String(ph["random_item_treasure"]), at_level)
	var got: Array = rolled.filter(func(d: Dictionary) -> bool: return d.has("item"))
	var out: Array = got.map(func(d: Dictionary) -> Dictionary:
		var it: Dictionary = loot.call("enchant", d["item"], at_level, int(d.get("quality_class", -1)))
		if int(it.get("quality", 0)) == 3:
			it = it.duplicate()
			it["unidentified"] = 1
		return it)
	loot.set("magic_find", kept[0])
	loot.set("unlucky_per_hour", kept[1])
	loot.set("rift_ancient_chance", kept[2])
	if out.is_empty():
		return {}
	for k in range(1, out.size()):
		if not add_carried(out[k]):
			drop_item(out[k])
	return out[0]


## The artisans a hero's story has reached, for a hero saved before the "crafters" key (ours, by the
## quest ranges the unlocking scripts stand in): the blacksmith once his quest (Blacksmith.qst) is
## complete, the jeweler in A2_JewelerUnlock (Zoltun Kulle's blood, step 44 on), the mystic in
## A1_MysticUnlock (Rescue Cain complete on) or X1_WestmHub_MysticUnlock.
func _crafters_from_story() -> Array:
	var out: Array = []
	if bool(quests.call("is_complete", "Quest" + char(92) + "Blacksmith.qst")):
		out.append(0)
	if bool(quests.call("range_active", "QuestRange" + char(92) + "A2_JewelerUnlock.qsr")):
		out.append(1)
	if bool(quests.call("range_active", "QuestRange" + char(92) + "A1_MysticUnlock.qsr")) \
			or bool(quests.call("range_active", "QuestRange" + char(92) + "X1_WestmHub_MysticUnlock.qsr")):
		out.append(2)
	return out


## The artisans the game's scripts unlock (Hydra UnlockCrafter: Blacksmith_SKCrownGrant once the
## Skeleton King's crown is given, Blacksmith_GrantItems' failsafe, Jeweler_Upgrade_1 in the quest range
## A2_JewelerUnlock, Mystic_Upgrade_Automatic in A1_MysticUnlock, Mystic_Unlock_Automatic in
## X1_WestmHub_MysticUnlock), kept by the hero ("crafters"; a hero saved before the key gets them by
## its story, _crafters_from_story). In Adventure Mode all are there: the game's *_Unlock_Automatic scripts unlock each in
## the open world (ours: at once, as their actors are not in the adventure town).
func crafter_unlocked(kind: int) -> bool:
	return adventure_mode or not current_hero.has("crafters") or (current_hero["crafters"] as Array).has(kind)


## The artisans and followers stand in a town only once unlocked: their town markers (PT_Blacksmith,
## PT_Jeweler, PT_Mystic and their station shortcuts; Templar, Scoundrel, Enchantress) have no quest
## range, so the game keeps them by its unlocks. PT_Blacksmith_NonVendor, the blacksmith before his
## quest, has its own range and stays.
func actor_unlocked(actor: String) -> bool:
	var base := actor.get_file().get_basename()
	if FOLLOWERS.has(base):
		return follower_unlocked(base)
	if base.containsn("NonVendor"):
		return true
	for prefix: String in CRAFTER_PREFIXES:
		if base.begins_with(prefix):
			return crafter_unlocked(int(CRAFTER_PREFIXES[prefix]))
	return true


const CRAFTER_PREFIXES := {"PT_Blacksmith": 0, "PT_Jeweler": 1, "PT_Mystic": 2}
## The followers' unlocks by the story, for a hero who has no script's word (the Templar has no
## script that makes him a hireling; heroes saved before the key): the step the quest range that
## brings each in ends or starts on (TemplarIntro ends at SkeletonKing 56, Scoundrel_Intro at
## Nephalem_Power 26, EnchantressFollow starts at CanyonBridge 61). Ours, after the ranges' data.
const FOLLOWER_STORY := {"Templar": ["Quest\\SkeletonKing.qst", 56], "Scoundrel": ["Quest\\Nephalem_Power.qst", 26],
		"Enchantress": ["Quest\\CanyonBridge.qst", 61]}
const HIRELING_CLASSES := {"HC_TEMPLAR": "Templar", "HC_SCOUNDREL": "Scoundrel", "HC_ENCHANTRESS": "Enchantress"}


## A follower is unlocked once a script makes it a hireling (ActorMakeHireling, kept by the hero as
## "followers") or the story has passed its introduction; in Adventure Mode all are.
func follower_unlocked(name: String) -> bool:
	if adventure_mode or quests == null or (quests.get("state") as Dictionary).is_empty():
		return true
	if (current_hero.get("followers", []) as Array).has(name):
		return true
	var story: Array = FOLLOWER_STORY.get(name, [])
	if story.is_empty():
		return true
	var quest := String(story[0])
	return bool(quests.call("is_complete", quest)) or bool(quests.call("step_is_done", quest, int(story[1]))) \
			or bool(quests.call("step_is_current", quest, int(story[1])))


func unlock_follower(name: String) -> void:
	if name.is_empty() or (current_hero.get("followers", []) as Array).has(name):
		return
	if not current_hero.has("followers"):
		current_hero["followers"] = []
	(current_hero["followers"] as Array).append(name)
	_save_hero()
	if scripting != null:
		scripting.call("apply_ranges")


func unlock_crafter(kind: int) -> void:
	if kind < 0 or crafter_unlocked(kind):
		return
	(current_hero["crafters"] as Array).append(kind)
	_save_hero()
	if scripting != null:
		scripting.call("apply_ranges")
	var name: String = ArtisanLib.CRAFTERS.get(kind, "")
	if not name.is_empty():
		_status("%s: %s" % [_word(name), _word("Unlocked")])


## An artisan's window (artisan.gd) for the blacksmith, jeweler or mystic clicked, or for the artisan
## standing nearest a station of theirs (PT_Blacksmith_RepairShortcut and the like): false for others.
func _open_artisan(piece: Node3D) -> bool:
	if artisan_panel == null or loot == null:
		return false
	var kind := ArtisanLib.crafter_of(String(piece.get_meta("actor", "")))
	if kind < 0 or not crafter_unlocked(kind):
		return false  # not unlocked yet by the game's scripts: the artisan only talks
	var who := piece
	if String(piece.get_meta("actor", "")).containsn("shortcut"):
		var near := INF
		for a: Node3D in world_actors:
			var actor := String(a.get_meta("actor", "")) if is_instance_valid(a) else ""
			if not actor.is_empty() and not actor.containsn("shortcut") and ArtisanLib.crafter_of(actor) == kind \
					and a.is_visible_in_tree() and a.position.distance_to(piece.position) < near:
				near = a.position.distance_to(piece.position)
				who = a
	shop_panel.call("close_shop")
	artisan_panel.call("open_artisan", who, kind, _creature_name(who))
	if not inventory_panel.visible:
		inventory_panel.call("toggle")
	return true


## A vendor or artisan serving the hero (the anim tags of their anim set): "open" steps up to the
## counter (Selling Idle Intro) and holds Selling Idle while the window is open; "work" plays the
## service (the blacksmith's hammer, the others' Use emote, a vendor's Use emote) and goes back to
## Selling Idle; "close" steps back (Selling Idle Outro, else Selling Idle to Idle) to its own standing
## animation. An actor without one of them skips it. The length played, or -1.
const TAG_SELLING_IDLE := 0x90000
const TAG_SELLING_INTRO := 0x90001
const TAG_SELLING_TO_IDLE := 0x90002
const TAG_SELLING_OUTRO := 0x90003
const TAG_BLACKSMITH_HAMMER := 0x115f0
const TAG_EMOTE_USE := 0x64209


func serve(piece: Node3D, phase: String) -> float:
	var g := _native_game()
	if g == null or piece == null or not is_instance_valid(piece) or _actor_player(piece) == null:
		return -1.0
	match phase:
		"open":
			piece.set_meta("serving", true)
			var t := _act_once(g, piece, TAG_SELLING_INTRO, false, 0.15)
			return t if t >= 0.0 else _act_once(g, piece, TAG_SELLING_IDLE, false, 0.15)
		"work":
			var t := -1.0
			if ArtisanLib.crafter_of(String(piece.get_meta("actor", ""))) == 0:
				t = _act_once(g, piece, TAG_BLACKSMITH_HAMMER, false, 0.15, false)
			if t < 0.0:
				t = _act_once(g, piece, TAG_EMOTE_USE, false, 0.15, false)
			return t
		"close":
			piece.set_meta("serving", false)
			var t := _act_once(g, piece, TAG_SELLING_OUTRO, false, 0.15, false)
			return t if t >= 0.0 else _act_once(g, piece, TAG_SELLING_TO_IDLE, false, 0.15, false)
	return -1.0


## Puts `made` where `item` is (worn or carried): an artisan's work on an item.
func replace_item(item: Dictionary, made: Dictionary) -> void:
	for slot: int in equipped:
		if equipped[slot] == item:
			equipped[slot] = made
			_hero_progress(_native_game(), false)
			return
	for e: Dictionary in carried:
		if e["item"] == item:
			e["item"] = made
			return


## --- Durability, plans and looks (the artisans' side of the items) ---
## An item's durability is its Base Durability (item +0x64) times the globals' nDurabilityScaleFactor
## (globals.glo +0x58, 10; shown as the raw points integer-divided by it); "worn" counts the points it
## has lost. Wear in combat (_combat_wear): when the hero deals or takes damage, at most once per the
## globals' durability loss frequency (DURABILITY_LOSS_SECONDS by default), every worn item loses 1
## raw point; never below hero level DURABILITY_MIN_LEVEL. Dying costs each worn item the experience table's DurabilityLossPct of the
## hero's level (_death_wear; DEATH_WEAR without the table). At 0 it is broken and gives nothing (no armour, no stats; a weapon strikes as bare
## hands) until the blacksmith repairs it. An item can be repaired when its shown durability is below
## its shown maximum; the cost (repair_cost): its buy price without markup or sockets, times the share
## lost, times the globals' RepairCostScalar (+0x50), blended towards RepairCostScalarHighLevel (+0x54)
## from item level 50 to 58. Below flItemsDamagedThresh (+0x5C) of its durability it is damaged.
## A plan (RecipeToGrant, TransmogsToGrant) used from the backpack teaches its recipes and looks.
## An item worn unlocks its look (unless flagged CannotUnlockTransmog, bit 13); the mystic gives an
## item ("look": a gbid) another unlocked look of the same kind (not one flagged CannotBeTransmogged,
## bit 12), for its TransmogCost.
const ITEM_STATE_KEYS := ["enchants", "enchanted_slot", "worn", "look", "unidentified", "no_level", "ancient",
		"augment", "augment_stat", "item_level", "vendor_bought", "crafted"]  # no_level, augment: Kanai's Cube;
		# ancient: 1 ancient, 2 primal; item_level: a legendary's legendary item level (loot.gd restore);
		# vendor_bought: Is_Vendor_Bought (never salvaged); crafted: made by an artisan
const DEATH_WEAR := 0.1
const REPAIR_BLEND_FROM := 50     # the high-level repair scalar blends in from this item level ...
const REPAIR_BLEND_LEVELS := 8.0  # ... over these levels (complete at 58)
const DURABILITY_LOSS_SECONDS := 60.0  # the globals' built-in default
const DURABILITY_MIN_LEVEL := 10
var durability_last_loss := -INF  # Durability_Last_Damage: the hero's last combat wear (_now)
const FLAG_CANNOT_TRANSMOG := 1 << 12
const FLAG_CANNOT_UNLOCK_LOOK := 1 << 13
var _globals_read := {}


func item_globals() -> Dictionary:
	if _globals_read.is_empty():
		_globals_read = {"scale": 10, "repair": 1.0, "repair_high": 1.0, "damaged": 0.3}  # the built-in defaults
		var gl := game_globals()
		if not gl.is_empty():
			_globals_read = {"scale": int(gl["durability_scale"]), "repair": float(gl["repair_cost"]),
					"repair_high": float(gl["repair_cost_high_level"]), "damaged": float(gl["items_damaged_threshold"])}
	return _globals_read


## The game's globals (globals.gd: globals.glo by d3sno stage 43's names), read once; {} without them.
const GlobalsLib := preload("res://viewer/globals.gd")
var _game_globals: Variant = null
func game_globals() -> Dictionary:
	if _game_globals == null:
		var g := _native_game()
		_game_globals = GlobalsLib.read(g.call("file_bytes", GlobalsLib.PATH)) if g != null and g.call("has", GlobalsLib.PATH) else {}
	return _game_globals


## A global's value, or `fallback` (ours) when the globals are not read.
func global_value(key: String, fallback: float) -> float:
	var v: Variant = game_globals().get(key)
	return float(v) if v != null and float(v) > 0.0 else fallback


func durability_max(item: Dictionary) -> int:
	return int(item.get("durability", 0)) * int(item_globals()["scale"])


## Durability as shown: the raw points integer-divided by the scale factor (1 when it is 0).
func durability_shown(item: Dictionary) -> Vector2i:
	var scale := maxi(1, int(item_globals()["scale"]))
	return Vector2i(durability_now(item) / scale, durability_max(item) / scale)


## Whether the blacksmith can repair an item: its shown durability differs from its shown maximum.
func repairable(item: Dictionary) -> bool:
	var shown := durability_shown(item)
	return durability_max(item) > 0 and shown.x != shown.y


func durability_now(item: Dictionary) -> int:
	return maxi(0, durability_max(item) - int(item.get("worn", 0)))


func broken(item: Dictionary) -> bool:
	return not item.is_empty() and durability_max(item) > 0 and durability_now(item) <= 0


func damaged(item: Dictionary) -> bool:
	return durability_max(item) > 0 and durability_now(item) < durability_max(item) * float(item_globals()["damaged"])


## Wears a worn item by `points`: the item in its slot is replaced by its copy (a plain row is shared).
func wear_item(item: Dictionary, points: int) -> void:
	if durability_max(item) <= 0 or points <= 0:
		return
	var was := broken(item)
	var made := item.duplicate()
	made["worn"] = mini(durability_max(item), int(item.get("worn", 0)) + points)
	for slot: int in equipped:
		if equipped[slot] == item:
			equipped[slot] = made
	if broken(made) and not was:
		_status("%s: %s" % [_item_name(made), _word("Broken")])
		_hero_progress(_native_game(), false)


## Combat wear (the hero dealt or took damage): at most once per the globals' durability loss
## frequency, every worn item loses 1 raw point; nothing below hero level DURABILITY_MIN_LEVEL.
func _combat_wear() -> void:
	if hero_level < DURABILITY_MIN_LEVEL:
		return
	if _now() - durability_last_loss < global_value("durability_loss_frequency", DURABILITY_LOSS_SECONDS):
		return
	durability_last_loss = _now()
	for it: Dictionary in equipped.values():
		wear_item(it, 1)


## The gold to repair an item: floor(0.5 + its buy price (no markup, sockets ignored) x the share of
## its shown durability lost x the repair scalar (blended to the high-level one from item level 50 to
## 58)), at least 1 (Repair_Discount_Percent: the engine has none); 0 when it cannot be repaired.
func repair_cost(item: Dictionary) -> int:
	if not repairable(item):
		return 0
	var shown := durability_shown(item)
	var fraction := float(shown.x) / float(maxi(shown.y, 1))
	var scalar := float(item_globals()["repair"])
	var t := clampf(float(int(item.get("level", 1)) - REPAIR_BLEND_FROM) / REPAIR_BLEND_LEVELS, 0.0, 1.0)
	scalar += maxf(0.0, float(item_globals()["repair_high"]) - scalar) * t
	var price := gold_price(item, "buy", 1.0, true)
	return maxi(1, floori(0.5 + price * (1.0 - fraction) * scalar))


## The look an item shows: the item its transmogrification names, else itself.
func look_of(item: Dictionary) -> Dictionary:
	if item.has("look") and loot != null:
		var row: Dictionary = (loot.get("by_gbid") as Dictionary).get(int(item["look"]), {})
		if not row.is_empty():
			return row
	return item


func unlock_look(item: Dictionary) -> void:
	if current_hero.is_empty() or item.is_empty() or int(item.get("flags", 0)) & FLAG_CANNOT_UNLOCK_LOOK:
		return
	var looks: Array = current_hero.get("looks", [])
	if not looks.has(int(item.get("gbid", -1))):
		looks.append(int(item.get("gbid", -1)))
		current_hero["looks"] = looks
	_account_learn("looks", [int(item.get("gbid", -1))])


## --- The account's artisans ---
## The artisans' data is the account's, per game mode (the account partition's crafter data, kept in
## the stash file: stash.gd partition "crafters"): {"levels": {crafter: level}, "recipes": [recipe
## gbids learned], "looks": [item gbids unlocked], "merged": [hero ids]}. Each hero's own data of the
## earlier form (its "artisans", "recipes", "looks") is merged in once (levels: the higher; lists:
## joined), so nothing a hero had is lost; the hero's keys are still written.
func account_crafters() -> Dictionary:
	if stash_panel == null or current_hero.is_empty() or loot == null:  # the stash's items need the loot tables
		return {"levels": current_hero.get("artisans", {}), "recipes": current_hero.get("recipes", []),
				"looks": current_hero.get("looks", [])}
	var c: Dictionary = stash_panel.call("partition", hero_hardcore())["crafters"]
	for k: String in ["recipes", "looks", "merged"]:
		if not c.get(k) is Array:
			c[k] = []
		c[k] = (c[k] as Array).map(func(x: Variant) -> Variant: return String(x) if k == "merged" else int(x))
	if not c.get("levels") is Dictionary:
		c["levels"] = {}
	var id := String(current_hero.get("id", ""))
	if id.is_empty() or not (c["merged"] as Array).has(id):
		var levels: Dictionary = c["levels"]
		var own: Dictionary = current_hero.get("artisans", {})
		for k: Variant in own:
			levels[str(k)] = maxi(int(levels.get(str(k), 0)), int(own[k]))
		for k: String in ["recipes", "looks"]:
			for x: Variant in current_hero.get(k, []):
				if not (c[k] as Array).has(int(x)):
					(c[k] as Array).append(int(x))
		if not id.is_empty():  # a hero not yet written (no id) is merged again until it has one
			(c["merged"] as Array).append(id)
			stash_panel.call("save_stash")
	return c


## Adds `gbids` to the account's crafter list `key` ("recipes" or "looks"), saved.
func _account_learn(key: String, gbids: Array) -> void:
	var c := account_crafters()
	var list: Array = c.get(key, [])
	var added := false
	for x: Variant in gbids:
		if int(x) != -1 and not list.has(int(x)):
			list.append(int(x))
			added = true
	c[key] = list
	if added and stash_panel != null:
		stash_panel.call("save_stash")


## Uses a plan: its recipes learned (the hero's "recipes"), its looks unlocked; the plan is used up.
func learn_plan(item: Dictionary) -> void:
	var known: Array = current_hero.get("recipes", [])
	var new := 0
	for r: int in item.get("recipes_granted", PackedInt32Array()):
		if not known.has(r):
			known.append(r)
			new += 1
	current_hero["recipes"] = known
	var looks: Array = current_hero.get("looks", [])
	for t: int in item.get("transmogs_granted", PackedInt32Array()):
		if not looks.has(t):
			looks.append(t)
	current_hero["looks"] = looks
	_account_learn("recipes", Array(item.get("recipes_granted", PackedInt32Array())))
	_account_learn("looks", Array(item.get("transmogs_granted", PackedInt32Array())))
	_take_from_bag(item, false)
	var kind := String(_item_type(item).get("name", ""))
	var sound := "INV_CraftingPlan_Jeweler" if kind.containsn("Jeweler") else \
			("INV_CraftingPlan_Mystic" if kind.containsn("Mystic") else "INV_CraftingPlan_Smith")
	_ui_sound("Sound" + char(92) + sound + ".snd")
	_status("%s: %s (%d)" % [_item_name(item), _word("Learned"), new])
	if inventory_panel != null:
		inventory_panel.call("refresh")


## After an artisan's service: the gold and the inventory shown again.
func artisan_done() -> void:
	_show_progress()
	if inventory_panel != null:
		inventory_panel.call("refresh")


## A vendor's tabs: its Inventory and Secondary Inventory treasure classes (its Monster record's; else
## the one named as its actor), rolled with its seed when first seen and again past its reroll time.
func _vendor_goods(piece: Node3D, actor: String) -> Array:
	var key := _thing_key(piece)
	var kept: Dictionary = vendor_stocks.get(key, {})
	if not kept.is_empty() and _now() < float(kept["reroll_at"]):
		return kept["tabs"]
	var g := _native_game()
	if g == null or not (actor.containsn("Vendor") or NAMED_VENDORS.has(actor.get_file().get_basename())):
		return []  # not a vendor (ours, by the actor's name: other monsters' Inventory is their equipment)
	var mon := String((g.call("actor_info", actor) as Dictionary).get("monster", ""))
	var m: Dictionary = g.call("monster_info", mon) if not mon.is_empty() and g.call("has", mon) else {}
	var primary := String(m.get("inventory", ""))
	var secondary := String(m.get("secondary_inventory", ""))
	if primary.is_empty() and secondary.is_empty():
		primary = _vendor_treasure(actor)
	if primary.is_empty() and secondary.is_empty():
		return []
	var vendor_seed := randi()
	seed(vendor_seed)  # the vendor's own seed: the same goods until a reroll
	var level := maxi(VENDOR_LEVEL_MIN, monster_level())
	var tabs: Array = _roll_stock(primary, level, false) if not primary.is_empty() else []
	if not secondary.is_empty():
		for t: Dictionary in _roll_stock(secondary, level, true):
			var same: Array = tabs.filter(func(x: Dictionary) -> bool: return String(x["name"]) == String(t["name"]))
			if same.is_empty():
				tabs.append(t)
			else:
				(same[0]["goods"] as Array).append_array(t["goods"])
				(same[0]["once"] as Array).append_array(t["once"])
	randomize()
	var minutes := global_value("minutes_to_reroll_vendor", VENDOR_REROLL_MINUTES)
	if minutes > 24.0 * 60.0:
		minutes = VENDOR_REROLL_MINUTES  # not a time (the globals' offset is uncertain; ours)
	vendor_stocks[key] = {"tabs": tabs, "seed": vendor_seed, "reroll_at": _now() + minutes * 60.0}
	return tabs


## A vendor's treasure class rolled at `level`: a tab per treasure entry (named by its last word);
## `special`: every good sold once (the tab's "once").
func _roll_stock(tc: String, level: int, special: bool) -> Array:
	var tabs: Array = []
	var info: Dictionary = _native_game().call("treasure_class_info", tc)
	for m: Dictionary in info.get("modifiers", []):
		var sub := String(m.get("treasure", ""))
		if sub.is_empty():
			continue
		var goods: Array = []
		for d: Dictionary in loot.call("roll", sub, maxi(1, level)):
			if d.has("item"):
				goods.append(d["item"])
		if goods.is_empty():
			continue
		var last := sub.get_file().get_basename().get_slice("_", sub.get_file().get_basename().get_slice_count("_") - 1)
		tabs.append({"name": ShopLib.TAB_WORDS.get(last.to_lower(), "Items"), "goods": goods,
				"once": goods.duplicate() if special else []})
	return tabs


## The hero left a vendor: its reroll never within VENDOR_REROLL_HOLD seconds of that.
func _hold_vendor_reroll(piece: Node3D) -> void:
	if piece == null or not is_instance_valid(piece):
		return
	var kept: Dictionary = vendor_stocks.get(_thing_key(piece), {})
	if not kept.is_empty():
		kept["reroll_at"] = maxf(float(kept["reroll_at"]), _now() + VENDOR_REROLL_HOLD)


## An item's gold price, one formula for buying ("buy", times the vendor's `markup`), selling and
## buying back ("sell": the globals' SellPricePercent, or the item's SellOverrideCost): its Cost; with
## sockets (unless `ignore_sockets`) x (1.1 + 0.05 x sockets) and, for at most 3, each gem's price
## added; its affixes' Cost added; at least 1; x `stack`. The game's x 0.75 for an inferior and
## x 1.25 for a superior item and Item_Cost_Percent_Bonus are left out: the engine's items keep
## neither their rolled quality level nor that attribute.
func gold_price(item: Dictionary, kind := "buy", markup := 1.0, ignore_sockets := false, stack := 1) -> int:
	var price := float(item.get("cost", 0))
	var sockets := int((item.get("stats", {}) as Dictionary).get("sockets", 0))
	if sockets > 0 and not ignore_sockets:
		price = roundf(price * (1.1 + 0.05 * sockets))
		if sockets <= 3 and loot != null:
			for gem: Variant in item.get("gems", []):
				var gem_row: Dictionary = (loot.get("by_gbid") as Dictionary).get(int(gem), {})
				if not gem_row.is_empty():
					price += gold_price(gem_row, kind, markup)
	if loot != null:
		var by: Dictionary = loot.get("affix_by_gbid")
		for a: Variant in item.get("affixes", []):
			price += int((by.get(int(a), {}) as Dictionary).get("cost", 0))
	if kind == "sell":
		price = roundf(price * global_value("sell_price_percent", SELL_SHARE))
		if int(item.get("sell_override", 0)) > 0:
			price = int(item["sell_override"])
	else:
		price = roundf(price * markup)
	return maxi(1, int(price)) * maxi(1, stack)


## What an item costs at a vendor (Kadala's mystery items: their Blood Shard cost).
func item_price(item: Dictionary, markup := 1.0) -> int:
	if item.has("shard_cost"):  # Kadala's, in Blood Shards
		return int(item["shard_cost"])
	return gold_price(item, "buy", markup)


## What a vendor gives for an item (and what buying it back costs); 0 when it cannot be sold
## (can_sell).
func sell_price(item: Dictionary, _markup := 1.0, stack := 1) -> int:
	return gold_price(item, "sell", 1.0, false, stack) if can_sell(item).is_empty() else 0


## Why an item cannot be sold ("" when it can): unidentified, a quest item, flagged CannotBeSold.
func can_sell(item: Dictionary) -> String:
	if int(item.get("unidentified", 0)) > 0:
		return "Unidentified"
	if loot != null and bool(loot.call("is_quest", item)):
		return "Quest Items"
	if int(item.get("flags", 0)) & FLAG_CANNOT_BE_SOLD:
		return "Cannot sell this item"
	return ""


## An item sold: into the buyback row, the oldest dropped when it is full.
func to_buyback(item: Dictionary, count: int) -> void:
	buyback.append({"item": item, "count": maxi(1, count)})
	while buyback.size() > BUYBACK_PLACES:
		buyback.pop_front()


func shop_traded(_item: Dictionary, gold_change: int) -> void:
	if sfx != null and walker != null:
		sfx.call("play_at", "Sound" + char(92) + "INV_Gold.snd", walker.global_position)
	_ui_sound("Sound" + char(92) + ("UI_BuyItem" if gold_change < 0 else "UI_Sell") + ".snd")  # the game's own trade sounds
	var vendor: Node3D = shop_panel.get("vendor")
	if vendor != null:
		serve(vendor, "work")
	_show_progress()
	if inventory_panel != null:
		inventory_panel.call("refresh")


func shop_closed() -> void:
	var vendor: Node3D = shop_panel.get("vendor_left")
	if vendor != null and is_instance_valid(vendor):
		serve(vendor, "close")
		_hold_vendor_reroll(vendor)


## Puts an item in the backpack's first free place. False when there is none.
func add_carried(item: Dictionary, count := 1) -> bool:
	var most := int(item.get("max_stack", 0))
	if most > 1 and not item.has("affixes"):  # a stackable item: onto a stack of its kind with room
		for e: Dictionary in carried:
			if int(e["item"].get("gbid", 0)) == int(item.get("gbid", -1)) and int(e.get("count", 1)) + count <= most:
				e["count"] = int(e.get("count", 1)) + count
				if inventory_panel != null:
					inventory_panel.call("refresh")
				return true
	var tall: bool = inventory_panel.call("is_tall", item)
	for x in InventoryLib.COLUMNS:
		for y in InventoryLib.ROWS - (1 if tall else 0):
			if _bag_free(x, y) and (not tall or _bag_free(x, y + 1)):
				carried.append({"item": item, "x": x, "y": y, "tall": tall, "count": count})
				if inventory_panel != null:
					inventory_panel.call("refresh")
				return true
	return false


func _bag_free(x: int, y: int) -> bool:
	for e: Dictionary in carried:
		if int(e["x"]) == x and (int(e["y"]) == y or (bool(e["tall"]) and int(e["y"]) + 1 == y)):
			return false
	return true


## Takes an item out of the backpack: one of a stack, or (`whole`) the whole place.
func _take_from_bag(item: Dictionary, whole := true) -> void:
	for i in carried.size():
		if carried[i]["item"] == item:
			if not whole and int(carried[i].get("count", 1)) > 1:
				carried[i]["count"] = int(carried[i]["count"]) - 1
			else:
				carried.remove_at(i)
			if inventory_panel != null:
				inventory_panel.call("refresh")
			return


## Equips a carried item: its slot's old item (and, for a two-handed weapon, the other hand's)
## goes back to the backpack.
## A carried legendary that fell unidentified made known: its attributes shown, it can be worn. The
## game takes a moment of casting for it; ours is at once.
func identify(item: Dictionary) -> void:
	for e: Dictionary in carried:
		if e["item"] == item:
			var made := item.duplicate()
			made.erase("unidentified")
			e["item"] = made
			_status("%s: %s" % [_word("Identify"), _item_name(made)])
			_save_hero()
			return


func equip(item: Dictionary, want_slot := -1) -> void:
	if int(item.get("unidentified", 0)) == 1:
		_status(_word("You cannot equip unidentified items."))
		return
	var slots := _slots_for(item)
	if slots.is_empty():
		_status(_word("You do not meet the requirements to equip that item."))
		return
	if int(item.get("required_level", 0)) > hero_level and not bool(_gem("no_level_requirement", [item], false)) \
			and int(item.get("no_level", 0)) == 0:
		_status(_word("You do not meet the required level to equip that item."))
		return
	var slot: int = slots[0]
	for s: int in slots:
		if not equipped.has(s):
			slot = s
			break
	if want_slot in slots:
		slot = want_slot  # dragged onto that slot
	_take_from_bag(item)
	var back: Array = []
	if equipped.has(slot):
		back.append(equipped[slot])
	var cls := _weapon_class(item)
	if slot == 3 and cls in TWO_HANDED and equipped.has(4):
		back.append(equipped[4])
		equipped.erase(4)
	if slot == 4 and equipped.has(3) and _weapon_class(equipped[3]) in TWO_HANDED:
		back.append(equipped[3])
		equipped.erase(3)
	equipped[slot] = item
	unlock_look(item)
	for old: Dictionary in back:
		if not add_carried(old):
			drop_item(old)
	_equipment_changed()


func unequip(slot: int, x := -1, y := -1) -> void:
	if not equipped.has(slot):
		return
	var item: Dictionary = equipped[slot]
	if not add_carried(item):
		_status(_word("Not enough Inventory space to complete this operation."))
		return
	equipped.erase(slot)
	if x >= 0:
		move_carried(item, x, y)  # dragged to that place of the backpack
	_equipment_changed()


## Moves a carried item to a place of the backpack (dragged there): false when it does not fit
## there; an item lying in the way swaps places with it when it fits where the moved one was.
func move_carried(item: Dictionary, x: int, y: int) -> bool:
	var entry: Dictionary = {}
	for e: Dictionary in carried:
		if e["item"] == item:
			entry = e
	if entry.is_empty():
		return false
	var tall := bool(entry.get("tall", false))
	if x < 0 or y < 0 or x >= InventoryLib.COLUMNS or y + (1 if tall else 0) >= InventoryLib.ROWS:
		return false
	var cells: Array = [Vector2i(x, y)] + ([Vector2i(x, y + 1)] if tall else [])
	var in_way: Array = []
	for e: Dictionary in carried:
		if e == entry:
			continue
		var theirs: Array = [Vector2i(int(e["x"]), int(e["y"]))] + ([Vector2i(int(e["x"]), int(e["y"]) + 1)] if bool(e.get("tall", false)) else [])
		if theirs.any(func(c: Vector2i) -> bool: return c in cells):
			in_way.append(e)
	if in_way.size() > 1:
		return false
	if in_way.size() == 1:  # swap: the other goes where this one was, if it fits there
		var other: Dictionary = in_way[0]
		var ox := int(entry["x"])
		var oy := int(entry["y"])
		var other_tall := bool(other.get("tall", false))
		if oy + (1 if other_tall else 0) >= InventoryLib.ROWS:
			return false
		var old := [entry["x"], entry["y"]]
		entry["x"] = x
		entry["y"] = y
		other["x"] = ox
		other["y"] = oy
		for e: Dictionary in carried:  # undo when the swap overlaps a third item
			if e == entry or e == other:
				continue
			if not _bag_place_clear(other, e) or not _bag_place_clear(entry, e):
				entry["x"] = old[0]
				entry["y"] = old[1]
				other["x"] = x
				other["y"] = y
				return false
	else:
		entry["x"] = x
		entry["y"] = y
	if inventory_panel != null:
		inventory_panel.call("refresh")
	return true


func _bag_place_clear(a: Dictionary, b: Dictionary) -> bool:
	var ca: Array = [Vector2i(int(a["x"]), int(a["y"]))] + ([Vector2i(int(a["x"]), int(a["y"]) + 1)] if bool(a.get("tall", false)) else [])
	var cb: Array = [Vector2i(int(b["x"]), int(b["y"]))] + ([Vector2i(int(b["x"]), int(b["y"]) + 1)] if bool(b.get("tall", false)) else [])
	return not ca.any(func(c: Vector2i) -> bool: return c in cb)


## Drops a carried item at the hero's feet.
func drop_carried(item: Dictionary) -> void:
	if loot != null and loot.call("is_quest", item):
		_status("%s: %s" % [_item_name(item), _word("Quest Items")])  # kept: the quest needs it
		return
	_take_from_bag(item, true)
	drop_item(item)


## A right click on a carried item: a health potion is drunk, a gem picked up to be set in a socket
## (a second right click puts it back), anything else dropped.
func use_carried(item: Dictionary) -> void:
	if stash_panel != null and stash_panel.visible:
		stash_panel.call("put", item)  # the stash open: a right click puts it there
		return
	if follower_panel != null and follower_panel.visible:  # the follower's gear open: worn by it
		var place := String(follower_panel.call("place_for", item))
		if place.is_empty() or not follower_panel.call("wear", item, place):
			_status("%s: %s" % [_item_name(item), _word("Cannot equip this item")])
		return
	if shop_panel != null and shop_panel.visible:
		if loot != null and loot.call("is_quest", item):
			_status("%s: %s" % [_item_name(item), _word("Cannot sell this item")])
			return
		shop_panel.call("sell", item)  # a shop open: a right click sells
		return
	if not socket_gem.is_empty():
		socket_gem = {}
		_status(_word("Cancel"))
		return
	if int(item.get("unidentified", 0)) == 1:
		identify(item)
		return
	if loot != null and (loot.call("is_gem", item) or LegendaryGemsLib.is_legendary_gem(item)):
		begin_socket(item)
		return
	if not (item.get("recipes_granted", PackedInt32Array()) as PackedInt32Array).is_empty() \
			or not (item.get("transmogs_granted", PackedInt32Array()) as PackedInt32Array).is_empty():
		learn_plan(item)
		return
	if loot != null and _item_type_named(item, "HealthPotion"):
		# the game's potions are not used up: drunk again after POTION_COOLDOWN (ours: its length)
		var wait := POTION_COOLDOWN - (Time.get_ticks_msec() - potion_drunk) / 1000.0
		if potion_drunk > 0 and wait > 0.0:
			_status("%s: %d s" % [_item_name(item), ceili(wait)])
			return
		potion_drunk = Time.get_ticks_msec()
		heal_hero(global_value("health_potion_heal_percent", POTION_HEAL) * life_max)
		_status("%s: %d / %d" % [_item_name(item), int(life), int(life_max)])
		_show_progress()
		return
	drop_carried(item)


## The potion belt: the bar's potion slot (its key, default R) drinks the first health potion the
## hero carries; the slot shows its icon, how many are carried and the potion's cooldown.
var potion_shown := 0.0
func _carried_potions() -> Array:
	if loot == null:
		return []
	return carried.filter(func(e: Dictionary) -> bool: return _item_type_named(e["item"], "HealthPotion"))


func _drink_potion() -> void:
	var potions := _carried_potions()
	if potions.is_empty():
		_status("%s: 0" % _word("Health Potion"))
		return
	use_carried(potions[0]["item"])
	_show_potion()


func _show_potion() -> void:
	if hud == null:
		return
	var potions := _carried_potions()
	var item: Dictionary = potions[0]["item"] if not potions.is_empty() else {}
	var icon: Texture2D = inventory_panel.call("icon", item) if not item.is_empty() and inventory_panel != null else null
	hud.set_potion(icon, potions.size(), _item_name(item) if not item.is_empty() else _word("Health Potion"))


## Whether an item's type or a parent type is named `type_name`.
func _item_type_named(item: Dictionary, type_name: String) -> bool:
	var types: Dictionary = loot.get("item_types")
	return (loot.call("type_chain", int(item.get("type", -1))) as Array).any(func(t: int) -> bool:
		return String(types[t]["name"]) == type_name)


## The colour an item's name is shown in: the game's quality colours as players know them (ours):
## white normal, blue magic, yellow rare, orange legendary, green a quest item.
func quality_colour(item: Dictionary) -> Color:
	if loot != null and loot.call("is_quest", item):
		return Color(0.45, 0.95, 0.45)
	match int(item.get("quality", 3 if LootLib.is_legendary(item) else 0)):
		1: return Color(0.45, 0.6, 1.0)
		2: return Color(1.0, 1.0, 0.3)
		3: return Color(1.0, 0.55, 0.12)
	return Color(0.92, 0.92, 0.92)


## A quest item a quest script gives (ItemGiveQuestItem, by the item's name): put in the backpack.
func give_quest_item(name: String) -> void:
	if loot == null:
		return
	for row: Dictionary in loot.get("items"):
		if String(row["name"]).to_lower() == name.to_lower():
			if carried.any(func(e: Dictionary) -> bool: return int(e["item"].get("gbid", 0)) == int(row["gbid"])):
				return  # held already
			if add_carried(row):
				_status("%s: %s" % [_word("Quest Items"), _item_name(row)])
			else:
				_status(_word("Not enough Inventory space to complete this operation."))
			return


## An item put down from the bag: not taken again by walking over it (No_AutoPickup), only by hand.
func drop_item(item: Dictionary) -> void:
	var g := _native_game()
	if g != null and walker != null and is_instance_valid(walker):
		_drop(g, {"item": item, "no_auto": true}, walker.position)


## The hero's look and numbers after its equipment changed: the weapons in its hands (the weapon
## class's animations when the hero has them) and its details.
func _equipment_changed() -> void:
	_equipment_look(_native_game())
	_replace_hero()
	_hero_progress(_native_game(), false)  # the worn items' attributes added, the taken off ones gone


## The look the equipped items give: the weapon class the hands hold (its animations when the hero
## has them) and the armour set worn, from the chest item's required level (our rule: below 10 Light
## A, then a set every ten levels up to Heavy B; nothing on the chest: none; the helm and shoulders
## come with the sets from Light B up, Outfit.COMPONENT_NAMES).
func _equipment_look(g: Object) -> void:
	var cls := 0
	if equipped.has(3):
		cls = _weapon_class(equipped[3])
		if cls == 1 and equipped.has(4) and _weapon_class(equipped[4]) == 1:
			cls = 9
	elif equipped.has(4) and _weapon_class(equipped[4]) != 0:
		cls = _weapon_class(equipped[4])
	if g != null and not _has_weapon_map(g, cls):
		cls = 1 if _has_weapon_map(g, 1) and cls != 0 else 0
	weapon_choice = cls
	gear_from_items = true
	var chest: Dictionary = look_of(equipped.get(2, {}))
	armour_choice = 0 if chest.is_empty() else clampi(1 + int(chest.get("required_level", 0)) / 10, 1, 6)


func _has_weapon_map(g: Object, cls: int) -> bool:
	if cls == 0:
		return true
	for a: Dictionary in (g.call("actor_info", player_choice) as Dictionary).get("animations", []):
		if String(a["map"]) == "weapon%d" % cls and not String(a["name"]).is_empty():
			return true
	return false


## [right-hand actor, left-hand actor] of the equipped items: a weapon whose type's first body slot
## is the left hand (a bow) goes to the left, the off hand's item to the left.
func _equipped_hands() -> Array:
	var right := ""
	var left := ""
	if equipped.has(3):
		var first: Array = _item_type(equipped[3]).get("body_slots", [])
		if not first.is_empty() and int(first[0]) == 4:
			left = String(look_of(equipped[3]).get("actor", ""))
		else:
			right = String(look_of(equipped[3]).get("actor", ""))
	if equipped.has(4):
		left = String(look_of(equipped[4]).get("actor", ""))
	return [right, left]


func _replace_hero() -> void:
	var g := _native_game()
	if g == null or walker == null or not is_instance_valid(walker):
		return
	var root := walker.get_parent() as Node3D
	var at := walker.position
	var turn := walker.rotation.z
	_remove_walker()
	if not _place_hero(g, root, at, turn):
		_place_capsule(root, at)
	if camera.following:
		camera.follow_node(walker)
	else:
		camera.follow = walker


## A blow's damage: the equipped weapon's range (the item's damage minimum and range), or bare hands.
func _weapon_hit() -> float:
	var w: Dictionary = equipped.get(3, {})
	if broken(w):
		w = {}  # a broken weapon: bare hands
	elif not w.is_empty():
		_combat_wear()  # damage dealt: the timed wear of every worn item
	var gear := gear_stats()
	var extra := float(gear.get("damage_bonus", 0))  # a weapon's flat bonus (a ruby set in it)
	if float(w.get("damage_min", 0.0)) > 0.0:
		return maxf(randf_range(float(w["damage_min"]), float(w["damage_min"]) + float(w.get("damage_delta", 0.0))), _bare_hands()) + extra  # never below the fist
	return _bare_hands() + extra


func _armour() -> float:
	var total := 0.0
	for it: Dictionary in equipped.values():
		if not broken(it):
			total += float(it.get("armor", 0.0))
	var gear := gear_stats()
	total += float(gear.get("armor", 0))
	# every point of strength and of dexterity is a point of armour, for every class (Armor_Total)
	total += float(hero_stats.get("strength", 0)) + float(hero_stats.get("dexterity", 0))
	return floorf(total * (1.0 + float(gear.get("armor_percent", 0.0))))  # paragon


## The hero's resistance to a kind of damage (physical, fire, cold, lightning, poison, arcane, holy):
## the worn items' and gems' resistance to it plus their resistance to all, plus a tenth of the
## intelligence (Resistance_From_Intelligence), for every class.
func resistance(kind: String) -> float:
	var gear := gear_stats()
	return float(gear.get("resist_" + kind, 0)) + float(gear.get("resist_all", 0)) \
			+ float(hero_stats.get("intelligence", 0)) * 0.1


## The share of a blow of that kind from an attacker of `level` the resistance takes.
func _resist_reduction(kind: String, level: int) -> float:
	return resist_share(resistance(kind) * float(_gem("resist_factor", [kind], 1.0)), level)


## The share of a blow from an attacker of `level` the hero's armour takes.
func _armour_reduction(level: int) -> float:
	return armour_share(_armour() * float(_gem("armour_factor", [], 1.0)), level)


## The character sheet's three numbers as the game computes them (braki 54).
## Damage (DPS): per hand, the weapon's average hit (min + delta / 2) plus the flat weapon damage bonus
## (Damage_Weapon_Bonus_Flat, our reading of "all flat bonuses"; bare hands' without a weapon) times
## (1 + primary attribute / 100) (_damage_scale) times the crit expectation (1 - c) + c x s, c the crit
## chance (base, capped, plus gear: hero_stats and gear_stats "crit_chance") within 0..1, s the globals'
## player crit damage scalar plus gear "crit_damage"; the hand's attacks a second (_hand_speed). One
## weapon: damage x attacks a second; two: (d1 + d2) / (t1 + t2), t = 1 / attacks a second (0: 1 s).
## Not read (taken as 0): the class's own damage bonus, Damage_Percent_All_From_Skills, the weapon's own
## crit chance, UI_Only_Percent_Damage_Increase.
func hero_dps() -> float:
	var gear := gear_stats()
	var c := clampf(float(hero_stats.get("crit_chance", 0.0)) + float(gear.get("crit_chance", 0.0)), 0.0, 1.0)
	var s := global_value("player_crit_damage", 1.0) + float(gear.get("crit_damage", 0.0))
	var scale := _damage_scale() * ((1.0 - c) + c * s)
	var hands: Array = []  # [average damage, attacks a second]
	for slot: int in [SLOT_RIGHT_HAND, SLOT_LEFT_HAND]:
		var w: Dictionary = equipped.get(slot, {})
		if not w.is_empty() and not broken(w) and float(w.get("damage_min", 0.0)) > 0.0:
			hands.append([(float(w["damage_min"]) + float(w.get("damage_delta", 0.0)) / 2.0
					+ float(gear.get("damage_bonus", 0.0))) * scale, _hand_speed(w)])
	if hands.is_empty():
		hands.append([((WEAPON_DAMAGE.x + WEAPON_DAMAGE.y) / 2.0 + float(gear.get("damage_bonus", 0.0))) * scale,
				_hand_speed({})])
	if hands.size() == 1:
		return float(hands[0][0]) * float(hands[0][1])
	var t1: float = 1.0 / float(hands[0][1]) if float(hands[0][1]) > 0.0 else 1.0
	var t2: float = 1.0 / float(hands[1][1]) if float(hands[1][1]) > 0.0 else 1.0
	return (float(hands[0][0]) + float(hands[1][0])) / (t1 + t2)


## A hand's attacks a second (Attacks_Per_Second_Total, as attacks_per_second): its weapon's (1 bare)
## times one plus every attack speed bonus, within 0.01 and 5.
func _hand_speed(w: Dictionary) -> float:
	var base := float(w.get("attacks_per_second", 0.0)) if float(w.get("attacks_per_second", 0.0)) > 0.0 else 1.0
	var bonus: float = ((shrines.call("attack_speed") if shrines != null else 1.0) - 1.0) \
			+ (float(_gem("attack_speed", [], 1.0)) - 1.0) + float(gear_stats().get("attack_speed", 0.0))
	return clampf(base * maxf(0.1, 1.0 + bonus), 0.01, 5.0)


## Toughness (effective life): maximum life / (1 - R), R = 1 - (1 - armour share)(1 - dodge)(1 - resist
## share)(1 - m)(1 - r) at the hero's own level: the armour share A / (A + 50 x level); the resist share
## of the average resistance over physical, fire, lightning, cold, poison and arcane (holy left out),
## R / (R + 5 x level); dodge the gear's dodge chance (the hero's own dodge from dexterity is not traced:
## ours); m the average of the melee, ranged and elite reductions; r the reductions by damage type (not
## read: 0). 0 when R >= 1.
func hero_toughness() -> float:
	var gear := gear_stats()
	var level := maxi(1, hero_level)
	var resist := 0.0
	for k: String in ["physical", "fire", "lightning", "cold", "poison", "arcane"]:
		resist += resistance(k)
	var kept := (1.0 - armour_share(_armour(), level)) * (1.0 - clampf(float(gear.get("dodge_chance", 0.0)), 0.0, 1.0)) \
			* (1.0 - resist_share(resist / 6.0, level)) * (1.0 - (float(gear.get("melee_reduction", 0.0))
			+ float(gear.get("ranged_reduction", 0.0)) + float(gear.get("elite_reduction", 0.0))) / 3.0)
	return life_max / kept if kept > 0.0 else 0.0


## Recovery (healing as effective healing): Toughness x H / maximum life, H = life regenerated a second
## (gear "life_regen", Hitpoints_Regen_Per_Second_Total) + life per hit x attacks a second. Not read
## (0): life per kill (x 0.16), life steal, resource spending heals, health globe bonuses.
func hero_recovery() -> float:
	if life_max <= 0.0:
		return 0.0
	var gear := gear_stats()
	var heal := float(gear.get("life_regen", 0.0)) + float(gear.get("life_on_hit", 0.0)) * attacks_per_second()
	return hero_toughness() * heal / life_max


func details_text() -> String:
	var lines := []
	for pair: Array in [["Strength", "strength"], ["Dexterity", "dexterity"], ["Intelligence", "intelligence"],
			["Vitality", "vitality"]]:
		lines.append("%s: [color=#f0c87a]%d[/color]" % [_word(pair[0]), int(hero_stats.get(pair[1], 0))])
	lines.append("%s: [color=#f0c87a]%s[/color]" % [_word("Damage"), SkillsLib.number(snappedf(hero_dps(), 0.1))])
	lines.append("%s: [color=#f0c87a]%d[/color]" % [_word("Armor"), int(_armour())])
	lines.append("%s: [color=#f0c87a]%d[/color]" % [_word("Life"), int(life_max)])
	lines.append("%s: [color=#f0c87a]%d[/color]" % [_word("Toughness"), roundi(hero_toughness())])
	lines.append("%s: [color=#f0c87a]%d[/color]" % [_word("Recovery"), roundi(hero_recovery())])
	lines.append("%s %d" % [_word("Level"), hero_level])
	return "\n".join(lines)


## An item's tooltip: its name, type, numbers and the level it needs.
func item_text(item: Dictionary) -> String:
	var lines := [_item_name(item), _type_name(item)]
	if float(item.get("damage_min", 0.0)) > 0.0:
		lines.append("%d-%d %s" % [int(item["damage_min"]), int(float(item["damage_min"]) + float(item.get("damage_delta", 0.0))),
				_word("Damage")])
	if float(item.get("attacks_per_second", 0.0)) > 0.0:
		lines.append("%s %s" % [SkillsLib.number(snappedf(float(item["attacks_per_second"]), 0.01)), _word("Attack Speed")])
	if float(item.get("armor", 0.0)) > 0.0:
		lines.append("%d %s" % [int(item["armor"]), _word("Armor")])
	if loot != null and loot.call("is_quest", item):
		lines.append(_word("Quest Items"))
	elif int(item.get("quality", 0)) > 0:  # its quality in the game's words
		lines.append(_word(["", "Magic", "Rare", "Legendary"][clampi(int(item["quality"]), 0, 3)]
				if int(item.get("ancient", 0)) == 0 else ["", "Ancient Legendary", "Primal Ancient Legendary"][clampi(int(item["ancient"]), 1, 2)]))
	if int(item.get("augment", 0)) > 0:  # Kanai's Cube's augment
		lines.append("+%d %s (%s)" % [int(item["augment"]), _word(["Strength", "Dexterity", "Intelligence", "Vitality"][
				clampi(int(item.get("augment_stat", 0)), 0, 3)]), String(cube_panel.call("_recipe_title", 13)) if cube_panel != null else ""])
	if int(item.get("unidentified", 0)) == 1:  # its attributes not known yet: a right click shows them
		lines.append(_word("Unidentified"))
		return "\n".join(lines)
	var bonus: Dictionary = loot.call("item_stats", item) if loot != null else item.get("stats", {})
	for pair: Array in [["Strength", "strength"], ["Dexterity", "dexterity"], ["Intelligence", "intelligence"],
			["Vitality", "vitality"], ["Armor", "armor"], ["Damage", "damage_bonus"], ["Life per Hit", "life_on_hit"]]:
		if int(bonus.get(pair[1], 0)) != 0:
			lines.append("+%d %s" % [int(bonus[pair[1]]), _word(pair[0])])
	for k: String in ["resist_all", "resist_physical", "resist_fire", "resist_cold", "resist_lightning",
			"resist_poison", "resist_arcane"]:
		if int(bonus.get(k, 0)) != 0:
			lines.append("+%d %s" % [int(bonus[k]), _word(STAT_WORDS[k])])
	for pair: Array in [["Life", "life_percent"], ["Experience", "xp_bonus"], ["Gold Find", "gold_find"]]:
		if float(bonus.get(pair[1], 0.0)) != 0.0:
			lines.append("+%d%% %s" % [roundi(float(bonus[pair[1]]) * 100.0), _word(pair[0])])
	if durability_max(item) > 0:  # its durability (broken at 0)
		var shown := durability_shown(item)
		lines.append(_word_filled("Durability: {c_white}{s1} / {s2}{/c}", [shown.x, shown.y]))
		if broken(item):
			lines.append(_word("Broken"))
	if item.has("look"):
		lines.append("%s: %s" % [_word("Transmogrify"), _item_name(look_of(item))])
	var sockets := int((item.get("stats", {}) as Dictionary).get("sockets", 0))
	if sockets > 0:  # its sockets and the gems set in them
		var gems: Array = item.get("gems", [])
		lines.append("%s: %d / %d" % [_word("Socket"), gems.size(), sockets])
		for gem: Variant in gems:
			lines.append("  ◆ " + _item_name((loot.get("by_gbid") as Dictionary).get(int(gem), {})))
	if LegendaryGemsLib.is_legendary_gem(item):  # a legendary gem: its power at its rank
		lines.append_array(_gem("describe", [item], []))
	if loot != null and loot.call("is_gem", item):  # a gem: what it gives in a helm, a weapon, the rest
		for kind: String in ["Helm", "Weapon", "ChestArmor", "Ring"]:
			var host := {"type": _type_gbid(kind)}
			var gives: Dictionary = loot.call("gem_stats", int(item.get("gbid", 0)), host)
			var said: Array = []
			for k: String in gives:
				said.append(("+%d%% " % roundi(float(gives[k]) * 100.0) if k in LootLib.SHARE_STATS else "+%d " % int(gives[k]))
						+ _word(STAT_WORDS.get(k, k)))
			if not said.is_empty():
				lines.append("%s: %s" % [_word(kind), ", ".join(said)])
	var power := power_text(item)
	if not power.is_empty():  # a legendary's power, its value rolled
		lines.append(power)
	lines.append_array(_set_lines(item))
	if int(item.get("required_level", 0)) > 0 and int(item.get("no_level", 0)) == 0:
		lines.append(_word_filled("Required Level {c_white}{s1}{/c}", [int(item["required_level"])]))
	return "\n".join(lines)


## A set item's set: its name, the pieces worn, each bonus with the pieces it needs (ItemSets.stl's
## "({s1}) Set: "), its stats, or that it is a legendary power (not run by the engine yet).
func _set_lines(item: Dictionary) -> Array:
	var s := int(item.get("set", -1))
	var bonuses: Array = set_bonuses.by_set.get(s, []) if set_bonuses != null else []
	if bonuses.is_empty():
		return []
	var worn := int(SetBonusesLib.count_sets(equipped.values()).get(s, 0))
	var out: Array = ["%s (%d)" % [String(set_bonuses.names.get(s, "")), worn]]
	var g := _native_game()
	var head := "({s1}) Set: "
	var list := "StringList" + char(92) + "ItemSets.stl|" + name_locale
	if g != null and g.call("has", list):
		for t: String in (g.call("string_list", list) as Dictionary).values():
			if t.contains("{s1}"):  # its one line with a place: the pieces a bonus needs
				head = t
				break
	for b: Dictionary in bonuses:
		var said: Array = []
		for k: String in b["stats"]:
			var v := float(b["stats"][k])
			var word := _word(STAT_WORDS.get(k, ParagonLib.WORDS.get(k, k)))
			if k == "resource_max":  # the class's resource (ours: Maks. and the game's word)
				word = "Maks. " + _word(String(resource_spec[0])).to_lower()
			said.append(("+%s%% " % str(snappedf(v * 100.0, 0.1)) if k in LootLib.SHARE_STATS else "+%d " % roundi(v)) + word)
		for p: Array in b["powers"]:  # a set power in its words
			said.append(legendary_powers.describe(int(p[0]), float(p[1])))
		var mark := "✓ " if worn >= int(b["required"]) else "  "
		out.append(mark + _colour_mark.sub(head.replace("{s1}", str(int(b["required"]))), "", true) + ", ".join(said))
	return out


func assign_skill(slot: int, power: String) -> void:
	var g := _native_game()
	if slot < 0 or slot >= skill_slots.size() or g == null:
		return
	if not skill_unlocked(power):
		_status("%s: %s" % [_skill_name(power), _word_filled("Required Level {c_white}{s1}{/c}", [skill_level(power)])])
		return
	_put_skill(slot, power)
	_show_slots(g)


## A skill goes in a slot; one already in another slot swaps places with what the slot held, so no
## skill is on the bar twice (as the game's skill bar does).
func _put_skill(slot: int, power: String) -> void:
	var was := skill_slots.find(power)
	if was >= 0 and was != slot:
		skill_slots[was] = skill_slots[slot]
	skill_slots[slot] = power


func skill_icon(power: String) -> Texture2D:
	var g := _native_game()
	return SkillsLib.icon(g, power, func(n: String) -> Texture2D: return _cached_texture(g, n)) if g != null else null


func skill_text(power: String) -> String:
	var g := _native_game()
	return SkillsLib.describe(g, power, _skill_texts(g)) if g != null else ""


## The hero has stopped on the way to `use_target`: near enough, it turns to it and uses it.
func _arrive_to_use() -> void:
	var piece := use_target
	use_target = null
	if piece == null or not is_instance_valid(piece) or walker == null:
		return
	var d := piece.position - walker.position
	if piece.has_meta("loot"):
		if Vector2(d.x, d.y).length() <= USE_REACH:
			_take(piece)
		else:
			_viewer_status("%s: cannot get close enough to take it" % String(piece.get_meta("loot_name", "")))
		return
	if _breakable(piece):  # a table, a barrel: a blow breaks it (at its nearest part)
		if Vector2(d.x, d.y).length() <= USE_REACH + _thing_radius(piece):
			_swing(_thing_nearest(piece, walker.position))
		else:
			_viewer_status("%s: cannot get close enough" % piece.name)
		return
	if Vector2(d.x, d.y).length() > USE_REACH:
		_viewer_status("%s: cannot get close enough to use it" % piece.name)
		return
	_turn_to(walker, atan2(d.y, d.x))
	if piece.has_meta("hero_portal"):  # the hero's town portal: to the town, or back and closed
		_through_town_portal(piece)
		return
	if shrines != null and shrines.call("use", piece):  # a shrine's buff, a health well
		return
	if _is_waypoint(piece):  # a waypoint: the places the hero can travel to
		_reach_waypoints(piece.position)
		_open_waypoints()
		return
	if _is_rift_obelisk(piece):
		_open_rift()  # the Nephalem obelisk: a rift
		return
	if KanaiCubeLib.is_altar(String(piece.get_meta("actor", ""))) and cube_panel != null \
			and bool(cube_panel.call("give", hero_hardcore())):  # Kanai's Cube found: the account's from now on
		_status("%s!" % String(cube_panel.call("_cube_word", 0, "Kanai's Cube")))
		_level_up_effect()
	if _talker(piece):
		_select_actor(piece)
		_face_actor_to(piece, walker.position)
		var listed: Array = []
		if scripting.get("g") != null:
			var offer: Dictionary = scripting.call("npc_talk", piece)
			if bool(offer["lists"]):  # its lists: their important conversation plays at once (the game's)
				listed = [] if String(offer["important"]).is_empty() else [String(offer["important"])]
			# (ours) an actor with no list, or whose lists give no important one: a quest waiting for its
			# conversation comes first (no step is left waiting on a test of ours that falls short)
			if listed.is_empty():
				listed = scripting.call("quest_conversations", String(piece.get_meta("actor", "")))
		if listed.is_empty() and _hire_by(piece):
			return  # a follower in town (or the one hired, at the hero's side): hired, or sent away
		if listed.is_empty() and _heal_by(piece):
			return  # a healer with no quest talk waiting: the hero's life back in full
		if listed.is_empty() and _open_shop(piece):
			return  # a vendor with no quest talk waiting: its shop
		if listed.is_empty() and _open_cube(piece):
			return  # Kanai's Cube at its stand
		if listed.is_empty() and _open_artisan(piece):
			return  # an artisan (or its station) with no quest talk waiting: its services
		if not listed.is_empty():
			talk.call("say", String(listed.pick_random()), walker, player_choice, world_actors, piece, 0, true)
		# else what the progress and the conversations heard offer (its list's, talk.offers)
		elif not talk.call("talk", piece, walker, player_choice, world_actors):
			_viewer_status("%s has nothing to say" % _creature_name(piece))
		return
	if _gizmo_of(piece) == GIZMO_STASH and stash_panel != null:  # the stash: opened, every time
		var opening := _use_item(piece)
		if not opening.is_empty():  # its opening, when its actor has one
			picked = piece
			_play_on_picked(opening)
		_change_look(piece, MESSAGE_USED)
		stash_panel.call("open_stash", piece)
		if not inventory_panel.visible:
			inventory_panel.call("toggle")
		return
	if _gizmo_of(piece) == GIZMO_ACT_TRANSITION:
		_act_object_used()  # the act change (its use is still told to the quests and the scripts)
	if piece.get_meta("looted", false) and not _is_door(piece):
		return  # used once already: no second drop, no second opening
	for twin in _twins(piece):
		picked = twin
		_play_on_picked(_use_item(twin))
		_set_passage(twin, true)
		_change_look(twin, MESSAGE_USED)
	_select_actor(piece)
	var use_anim := _use_item(piece)
	_play_on_picked(use_anim)
	_set_passage(piece, true)
	piece.set_meta("opened", true)
	_change_look(piece, MESSAGE_USED)
	if not _open_chest(piece, use_anim):
		_open_treasure(piece)
	_spill(piece)
	if not _is_door(piece) and not (_gizmo_of(piece) in [GIZMO_IDENTIFY_ALL, GIZMO_ACT_TRANSITION]):
		piece.set_meta("looted", true)  # used up (ours): no second use, the pointer passes over it
		if not used_things.has(_thing_key(piece)):
			_mark_used(piece, "opened")
	traps.switch_used(piece)  # a trap's switch: its trap comes down
	if scripting.get("g") != null:  # objective 3 (Use Actor) and the scripts' Gizmo Operate
		scripting.call("operated", piece)


## A thing the hero opens or breaks the first time (a weapon rack, a chest, a log, a lore book) gives
## what its treasure class holds (actor tag 0x10350, a TreasureClass SNO): dropped beside it, as a
## monster's drops are. A lore book (gizmo Lore Chest) is read instead: its conversation, of the
## treasure class's name, is said (Lore_NewTristram). Our reading of the tag.
const TAG_TREASURE := 0x10350
const GIZMO_DOOR := 0
const GIZMO_LORE := 65
const GIZMO_IDENTIFY_ALL := 71  # Cain's book: used again and again


## Whether a thing is used up: opened, looted or broken once, and not a door or the stash (those open
## every time). The pointer passes over it, as over scenery (ours).
func _spent(piece: Node3D) -> bool:
	return piece.get_meta("looted", false) and not piece.has_meta("loot") and not piece.get_meta("creature", false) \
			and not _is_door(piece) and _gizmo_of(piece) != GIZMO_STASH


## What falls out of a thing opened: the actors named as it with "_Books" or "_Paper.." after (a
## bookcase's trDun_Cath_BookcaseShelves_A_Books and _A_Paper, _Wide_Paper_A to C), each playing its
## one animation (the books tumbling out of the shelves, the pages drifting down) once where the thing
## stands, then lying in its last pose; the thing's own opening shows its shelves emptied (its look
## "b"). Which actors the game spawns there is our reading of their names. `settled`: shown at their
## end at once (the world built again).
const SPILL_SUFFIXES := ["_Books", "_Paper", "_Paper_A", "_Paper_B", "_Paper_C"]


func _spill(piece: Node3D, settled := false) -> void:
	var g := _native_game()
	var actor := String(piece.get_meta("actor", ""))
	if g == null or not actor.ends_with(".acr") or not is_instance_valid(piece) or piece.get_parent() == null:
		return
	for suffix: String in SPILL_SUFFIXES:
		var name := actor.get_basename() + suffix + ".acr"
		if not g.call("has", name):
			continue
		var info: Dictionary = g.call("actor_info", name)
		var app := String(info.get("appearance", ""))
		var spilled := _world_piece(g, app, info.get("looks", []), name) if g.call("has", app) else null
		if spilled == null:
			continue
		spilled.name = "Spill"
		spilled.transform = piece.transform
		spilled.set_meta("actor", name)
		spilled.set_meta("app", app)
		piece.get_parent().add_child(spilled)
		if _act_once(g, spilled, TAG_NEUTRAL, true, 0.0, false) >= 0.0 and settled:
			_settle_pose.call_deferred(spilled)


func _gizmo_of(piece: Node3D) -> int:
	var g := _native_game()
	return int((g.call("actor_info", String(piece.get_meta("actor", ""))) as Dictionary).get("gizmo_type", -1)) if g != null else -1


## A lootable body: a chest kind with a corpse's animation set (Adventurer_A_Corpse_01: OmniNPC_male_corpse_01).
func _is_corpse(piece: Node3D) -> bool:
	var g := _native_game()
	return g != null and String((g.call("actor_info", String(piece.get_meta("actor", ""))) as Dictionary) \
			.get("anim_set", "")).get_file().to_lower().contains("corpse")


func _is_door(piece: Node3D) -> bool:
	var g := _native_game()
	return g != null and int((g.call("actor_info", String(piece.get_meta("actor", ""))) as Dictionary).get("gizmo_type", -1)) == GIZMO_DOOR


## Things opened or broken stay so: saved with the hero by place (world, actor, where it stands), so
## a book, a rack or a corpse gives its treasure once, also after the world is built again. Ours: the
## game keeps them for one game.
var used_things := {}


func _thing_key(piece: Node3D) -> String:
	var p := piece.position
	return "%s|%s|%d,%d,%d" % [String(current_hero.get("world", "")), String(piece.get_meta("actor", "")),
			roundi(p.x), roundi(p.y), roundi(p.z)]


func _mark_used(piece: Node3D, how: String) -> void:
	used_things[_thing_key(piece)] = how


## On a world built: what was opened stands open (its use animation at its end), what was broken is gone.
func _restore_used() -> void:
	if shrines != null:
		shrines.call("restore", world_actors)  # used shrines and empty wells stay dark
	if used_things.is_empty():
		return
	for piece: Node3D in world_actors:
		if not is_instance_valid(piece) or not piece.has_meta("actor") or piece.has_meta("loot"):
			continue
		var how := String(used_things.get(_thing_key(piece), ""))
		if how.is_empty():
			continue
		piece.set_meta("looted", true)
		if how == "collapsed":  # a floor that gave way: in its Dead pose
			piece.set_meta("collapsed", true)
			_settle_collapsed.call_deferred(piece)
			continue
		if how == "broken":
			piece.set_meta("broken", true)
			piece.set_meta("sunk", true)  # gone for good: a quest range holding it (the blacksmith's
			piece.visible = false  # cellar door, 41..51) does not show it whole again
			piece.process_mode = Node.PROCESS_MODE_DISABLED
			for b: Dictionary in blockers:
				if b["piece"] == piece:
					b["gone"] = true
			continue
		piece.set_meta("opened", true)
		_spill(piece, true)
		var item := _use_item(piece)
		if item.is_empty():
			continue
		picked = piece
		_play_on_picked(item)
		_settle_pose.call_deferred(piece)
		_set_passage(piece, true)
		_change_look(piece, MESSAGE_USED)
		_watch_looks(piece, String(item.get("path", "")), true)
	picked = null


## A collapsed floor shown as it fell: its Dead pose held, once the piece is in the scene.
func _settle_collapsed(piece: Node3D) -> void:
	if not is_instance_valid(piece):
		return
	if not piece.is_inside_tree():
		await piece.tree_entered
		await get_tree().process_frame
	var g := _native_game()
	if g != null and is_instance_valid(piece):
		_act_once(g, piece, TAG_DEAD, true, 0.05, false)


## A used thing shown as it was left (an opened chest, a searched body lying where it fell): its use
## animation jumped to its end once the piece is in the scene (before that the pose is not applied, the
## animation ends unseen and its bones stay in the bind pose, a body standing up in a T).
func _settle_pose(piece: Node3D) -> void:
	if not is_instance_valid(piece):
		return
	if not piece.is_inside_tree():
		await piece.tree_entered
		await get_tree().process_frame
	var player := _actor_player(piece)
	if player != null and is_instance_valid(piece) and player.is_playing():
		player.active = true
		player.seek(player.current_animation_length, true)


## A thing's treasure class (tag 0x10350) drops at it; `wait`: seconds after the use (a chest's
## contact moment, _open_chest), the thing counted as looted at once.
func _open_treasure(piece: Node3D, wait := 0.0) -> void:
	var g := _native_game()
	if g == null or piece.get_meta("looted", false):
		return
	var info: Dictionary = g.call("actor_info", String(piece.get_meta("actor", "")))
	var sno := int((info.get("sno_tags", {}) as Dictionary).get(TAG_TREASURE, -1))
	if sno < 0:
		return
	var stem := String(g.call("sno_name", 52, sno))
	if stem.is_empty():
		return
	piece.set_meta("looted", true)
	_mark_used(piece, "opened")
	var tc := "TreasureClass" + char(92) + stem + ".trs"
	if int(info.get("gizmo_type", -1)) == GIZMO_LORE:
		if _drop_lore_page(g, tc, piece.position, _quest_range_of(piece)):
			return
		var lore := "Conversation" + char(92) + stem + ".cnv"
		if g.call("has", lore):
			talk.call("say", lore, walker, player_choice, world_actors)
			return
	if not g.call("has", tc):
		return
	if wait <= 0.0:
		_drop_treasure(g, tc, piece.position)
		return
	get_tree().create_timer(wait).timeout.connect(func() -> void:
		if is_instance_valid(piece):
			_drop_treasure(g, tc, piece.position))


## A gizmo of the Chest kind (gizmo type 1: chests, corpses, weapon racks) opened (braki 37). Its
## treasure drops at its opening's first contact keyframe (animation_info "contacts"), not at the
## click; in a tiered (greater) rift nothing drops. Below its Gizmo Chance To Spawn Monster (0x10375)
## a roll spawns one of its Spawned Encounter's (0x10318) actors at it, with the chest's Spawned
## Monster Anim (0x10340) as its entrance: at that contact moment when Synchronize Spawn To Anim
## (0x10362, default 1) is set, else at once. With Chest Removes Collision On Operation (0x103C7) its
## blocker goes. Not done: the trap (Chest Chance To Trigger Trap 0x1030F: which power the chest
## casts, its "first power slot", is not traced), the Nephalem Valor stack (0x103C9: no Valor here),
## the drop toward the camera at its radius + 7. The monster stands at the chest's place, in a random
## facing (ours: its contact point and Spawn Exact Location are not read). False for another gizmo.
const GIZMO_CHEST := 1
const TAG_SPAWNED_MONSTER_ANIM := 0x10340
const TAG_SYNC_SPAWN_TO_ANIM := 0x10362
const TAG_CHEST_REMOVES_COLLISION := 0x103C7
func _open_chest(piece: Node3D, opening: Dictionary) -> bool:
	var g := _native_game()
	if g == null or piece.get_meta("looted", false) or _gizmo_of(piece) != GIZMO_CHEST:
		return false
	var info: Dictionary = g.call("actor_info", String(piece.get_meta("actor", "")))
	var tags: Dictionary = info.get("tags", {})
	var contact := 0.0
	if opening.has("path"):
		var perms: Array = g.call("animation_info", String(opening["path"]))
		var hits: PackedFloat32Array = (perms[0] as Dictionary).get("contacts", PackedFloat32Array()) \
				if not perms.is_empty() else PackedFloat32Array()
		contact = hits[0] if not hits.is_empty() else 0.0
	if int(rift.get("tier", 0)) > 0:  # a tiered run: no chest treasure
		piece.set_meta("looted", true)
		_mark_used(piece, "opened")
	else:
		_open_treasure(piece, contact)
	var chance := float(tags.get(TAG_CHANCE_TO_SPAWN, 0.0))
	var encounter := int((info.get("sno_tags", {}) as Dictionary).get(TAG_SPAWNED_ENCOUNTER,
			tags.get(TAG_SPAWNED_ENCOUNTER, -1)))
	if chance > 0.0 and encounter >= 0 and randf() < chance:
		var entrance := int(tags.get(TAG_SPAWNED_MONSTER_ANIM, -1))
		var wait := contact if int(tags.get(TAG_SYNC_SPAWN_TO_ANIM, 1)) != 0 else 0.0
		get_tree().create_timer(maxf(wait, 0.01)).timeout.connect(func() -> void:
			if is_instance_valid(piece):
				_wreck_spawn(g, piece, 1.0, encounter, entrance))
	if int(tags.get(TAG_CHEST_REMOVES_COLLISION, 0)) != 0:
		for b: Dictionary in blockers:
			if b["piece"] == piece:
				b["gone"] = true
				_sync_blocker(b)
	return true


## A lore chest (a diary on a lectern, a book stand): its treasure class lists the pages it holds, in
## order (items whose actor names a Lore SNO, tag 0x10703, group 59, read as the conversation of the
## same name). The first page the hero has not read yet falls out (its condition, "not read yet", is
## ours to judge: Leah's room gives her journal's first part, the next visit the second); false when
## the chest holds no page or all are read.
const TAG_LORE := 0x10703


func _drop_lore_page(g: Object, tc: String, at: Vector3, quest_range := "") -> bool:
	if loot == null or not g.call("has", tc):
		return false
	var info: Dictionary = g.call("treasure_class_info", tc)
	var by_gbid: Dictionary = loot.get("by_gbid")
	var pages: Array = (info.get("modifiers", []) as Array).filter(func(m: Dictionary) -> bool: return int(m.get("kind", -1)) == 2)
	# a lectern of a quest range (Leah's room: LeahJournal_One .. _Seven, one shown at a time) gives the
	# page whose condition ends in the same word (Leah_Lore_One): each condition tests "this range, not
	# read" (d3sno condition others: lore, quest_range), the range's own name ours to match
	var word := quest_range.get_file().get_basename().get_slice("_", quest_range.get_file().get_basename().get_slice_count("_") - 1)
	if not quest_range.is_empty():
		var mine := pages.filter(func(m: Dictionary) -> bool:
				return String(m.get("condition", "")).get_file().get_basename().ends_with("_" + word))
		if not mine.is_empty():
			pages = mine
	for m: Dictionary in pages:
		var it: Dictionary = by_gbid.get(int(m["item"]), {})
		if it.is_empty():
			it = _item_by_actor_hash(g, int(m["item"]))
		var lore := _lore_of(g, it)
		if lore.is_empty() or _read_lore(lore):
			continue
		var lore_name := lore.get_file().get_basename()
		var tag := int(((g.call("actor_info", String(it.get("actor", ""))) as Dictionary).get("sno_tags", {}) as Dictionary).get(TAG_LORE, -1))
		if tag >= 0:
			lore_name = String(g.call("sno_name", 59, tag))
		get_tree().create_timer(DROP_DELAY).timeout.connect(func() -> void:
			_drop(g, {"item": it, "lore": lore, "lore_name": lore_name}, at))
		return true
	return false


## An item the items table lacks (Leah's journal, parts one to three) but whose actor the game has: an
## item's gbid is the hash33 of its lower-case name, which is its actor's name. Found by hashing the
## actors' names once; {} when none matches.
var actor_hashes := {}


func _item_by_actor_hash(g: Object, gbid: int) -> Dictionary:
	if actor_hashes.is_empty():
		for path: String in g.call("list", "Actor" + char(92) + "*"):
			var h := int(g.call("hash33", path.get_file().get_basename().to_lower())) & 0xFFFFFFFF
			actor_hashes[h] = path
	var path := String(actor_hashes.get(gbid & 0xFFFFFFFF, ""))
	if path.is_empty():
		return {}
	return {"name": path.get_file().get_basename(), "actor": path, "gbid": gbid, "flags": 0, "type": -1,
			"level": 1, "labels": [0, 0, 0, 0, 0]}


## The quest range of a placed actor's marker ("" for none).
func _quest_range_of(piece: Node3D) -> String:
	for e: Dictionary in script_entries:
		if e["piece"] == piece:
			return String((e["m"] as Dictionary).get("quest_range", ""))
	return ""


## The conversation a lore item reads ("" when it is no lore page).
func _lore_of(g: Object, it: Dictionary) -> String:
	var actor := String(it.get("actor", ""))
	if actor.is_empty() or not g.call("has", actor):
		return ""
	var sno := int(((g.call("actor_info", actor) as Dictionary).get("sno_tags", {}) as Dictionary).get(TAG_LORE, -1))
	var stem := String(g.call("sno_name", 59, sno)) if sno >= 0 else ""
	var cnv := "Conversation" + char(92) + stem + ".cnv"
	return cnv if not stem.is_empty() and g.call("has", cnv) else ""


## What a node stands on: the surface (.srf, D3Game.surface_info) of the scene part under it ({} none
## known). The parts are those of the shown world with a surface (their meshes' meta "surface"),
## listed by SURFACE_CELL squares of their bounds as the world is loaded, and again when the world
## changed or when a node stands where none is listed, at most every SURFACE_RELIST seconds (a world
## is built in steps; the listing takes a moment). Of the parts whose bounds hold the node's feet
## (from SURFACE_BELOW under to SURFACE_ABOVE over them), the one of the smallest ground area is taken:
## a rug before the floor it lies on (ours: bounds, not the triangles).
const SURFACE_CELL := 16.0
const SURFACE_RELIST := 5.0
const SURFACE_BELOW := 1.5
const SURFACE_ABOVE := 0.5
var surface_cells := {}   # Vector2i -> [[AABB, surface file], ...] (global space)
var surface_root: Node = null
var surface_listed := -100.0
var surface_infos := {}   # surface file -> surface_info
func surface_at(node: Node3D) -> Dictionary:
	var g := _native_game()
	if g == null or model == null or not is_instance_valid(node):
		return {}
	var now := Time.get_ticks_msec() / 1000.0
	var at := node.global_position
	var cell := Vector2i(floori(at.x / SURFACE_CELL), floori(at.z / SURFACE_CELL))
	if surface_root != model or not surface_cells.has(cell) and now - surface_listed > SURFACE_RELIST:
		surface_root = model
		surface_listed = now
		surface_cells.clear()
		for mi: MeshInstance3D in ModelLoader.find_all(model, "MeshInstance3D"):
			if not mi.has_meta("surface") or not mi.is_visible_in_tree():
				continue
			var box := mi.global_transform * mi.get_aabb()
			for x in range(floori(box.position.x / SURFACE_CELL), floori(box.end.x / SURFACE_CELL) + 1):
				for z in range(floori(box.position.z / SURFACE_CELL), floori(box.end.z / SURFACE_CELL) + 1):
					var key := Vector2i(x, z)
					if not surface_cells.has(key):
						surface_cells[key] = []
					surface_cells[key].append([box, String(mi.get_meta("surface"))])
	var best := ""
	var area := INF
	for e: Array in surface_cells.get(cell, []):
		var box: AABB = e[0]
		if at.x < box.position.x or at.x > box.end.x or at.z < box.position.z or at.z > box.end.z \
				or box.position.y > at.y + SURFACE_ABOVE or box.end.y < at.y - SURFACE_BELOW:
			continue
		var a := box.size.x * box.size.z
		if a < area:
			area = a
			best = e[1]
	if best.is_empty():
		return {}
	if not surface_infos.has(best):
		surface_infos[best] = g.call("surface_info", best)
	return surface_infos[best]


## A footstep's particle (a surface's footstep or footprint) at a node's feet, gone after STEP_LASTS.
const STEP_LASTS := 4.0
func _step_particle(file: String, node: Node3D) -> void:
	if walker == null or not is_instance_valid(node) or node.get_parent() != walker.get_parent():
		return
	var fx := effect_at(file, node.position, node.rotation.z)
	if fx != null:
		get_tree().create_timer(STEP_LASTS).timeout.connect(func() -> void:
			if is_instance_valid(fx):
				fx.queue_free())


## The game's camera (Observer\<name>.obs) for the isometric view: its field of view, its angle above
## the ground and its distance (the yaw stays ours, 45 degrees as the game's). Clip planes are set per
## framing (orbit_camera.gd).
## The play camera's Observers (braki 52): the console game plays with its "console default" Observer,
## consoleObserver.obs (35 degrees, the offset vector 80 units out at 38 degrees; consoleObserverRetro
## in the Darkening of Tristram's worlds, ours: a world named "retro"), not the PC default observer.obs,
## and blends toward its "console wide" one (console_wide.obs, console_wide_retro.obs). A viewer.cfg
## "camera_observer" of "pc" keeps the PC ones (read only, never written).
var observer_world := ""  # the world whose play Observers are set (a script's camera reset goes back)
func _play_observer(g: Object, world: String) -> void:
	observer_world = world
	var retro := world.containsn("retro")
	var pc := String(_setting("camera_observer", "console")) == "pc"
	var play := ("observerRetro" if retro else "observer") if pc else ("consoleObserverRetro" if retro else "consoleObserver")
	if not _use_observer(g, play) and not _use_observer(g, "observer"):
		camera.observer = {}
	var wide := ("wide" if pc else "console_wide_retro" if retro else "console_wide")
	var wide_path := "Observer" + char(92) + wide + ".obs"
	camera.wide = g.call("observer_info", wide_path) if g != null and bool(g.call("has", wide_path)) else {}


func _use_observer(g: Object, name: String) -> bool:
	var path := "Observer" + char(92) + name + ".obs"
	if g == null or not bool(g.call("has", path)):
		return false
	var o: Dictionary = g.call("observer_info", path)
	if float(o.get("distance", 0.0)) <= 0.0 or float(o.get("fov", 0.0)) <= 0.0:
		return false
	camera.observer = o  # its offsets, lens and spring (orbit_camera.gd)
	camera.fov = rad_to_deg(float(o["fov"]))
	camera.iso_pitch = -float(o["pitch"])
	camera.follow_distance = float(o["distance"])
	if shakes != null:
		shakes.set("scale", o.get("shake_scale", Vector3.ONE))
	if camera.iso:
		camera.pitch = camera.iso_pitch
		if camera.following:
			camera.distance = camera.follow_distance
		camera._apply()
	return true


## An explosion (.xpl: physics.explode) or a camera shake (.shk: shakes.gd) at `piece` (else at `at`,
## game space), as an animation's or an effect group's event sets one off.
var explosion_infos := {}


func jolt(file: String, piece: Node3D, at := Vector3.ZERO) -> void:
	var place: Vector3 = piece.position if piece != null and is_instance_valid(piece) else at
	if file.ends_with(".shk"):
		if shakes != null:
			shakes.call("play", file, place, piece)
	elif file.ends_with(".xpl"):
		var g := _native_game()
		if g == null:
			return
		if not explosion_infos.has(file):
			explosion_infos[file] = g.call("explosion_info", file)
		physics.space = walker.get_parent() as Node3D if physics.space == null else physics.space
		physics.explode(place + Vector3(0, 0, 1), explosion_infos[file],
				piece.basis.orthonormalized() if piece != null and is_instance_valid(piece) else Basis.IDENTITY)


## A lore entry learnt (journal.gd): its title said on the status line; `voiced`: its conversation
## read aloud too (a bestiary entry at a first kill, one a script teaches).
func learn_lore(name: String, voiced := false) -> void:
	if journal == null or name.is_empty():
		return
	var title := String(journal.call("learn_lore", name))
	if title.is_empty():
		return
	_status(_word("New Lore") + ": " + title)
	if voiced:
		var cnv := String(journal.call("lore_conversation", name))
		if not cnv.is_empty() and walker != null:
			if quests != null:
				(quests.get("heard") as Dictionary)[cnv] = true
			talk.call("say", cnv, walker, player_choice, world_actors)


## A tutorial tip by name (journal.gd: shown when not learnt and allowed now).
func show_tutorial(name: String) -> void:
	if journal != null:
		journal.call("show_tutorial", name)


func _read_lore(cnv: String) -> bool:
	return quests != null and (quests.get("heard") as Dictionary).has(cnv)


## The icon over an NPC (the game's rules, D3_opis braki 41: scripting.npc_talk): its conversation's
## icon field (1 "!", 2 "?", 3 "*", 4 gossip, 5 bonus "!"), as the globals' quest-info particles
## (ours: by their files' names), shown while the NPC can be talked to and is not talking with the hero.
## Ours: an actor with no conversation list, or whose lists give no icon, gets the "!" when a quest
## step waits for its conversation (scripting.quest_talkers); the NPCs looked at are those within MARK_REACH of the hero, every
## MARK_EVERY seconds and as a conversation starts or ends; a text mark when the effects cannot be read.
const MARK_EVERY := 0.5
const MARK_HEIGHT := 10.0  # game units above the feet
const MARK_REACH := 150.0  # game units from the hero (ours)
const MARK_PARTS := {1: ["Particle\\NPC_ExclamationPoint.prt", "Particle\\NPC_ExclamationPoint_embers.prt"],
		2: ["Particle\\NPC_QuestionMark.prt", "Particle\\NPC_QuestionMark_glow.prt"],
		3: ["Particle\\NPC_Asterisk.prt", "Particle\\NPC_Asterisk_glow.prt"],
		5: ["Particle\\NPC_bonusObjective_ExclamationPoint.prt", "Particle\\NPC_bonusObjective_ExclamationPoint_embers.prt"]}
const MARK_TEXT := {1: "!", 2: "?", 3: "*", 4: "...", 5: "!"}
var mark_wait := 0.0
var marked: Array = []      # the world actors with a QuestMark
var by_actor := {}          # actor name -> its world actors (made again when the count changes)
var by_actor_of: Variant = null


func _step_quest_marks(delta: float) -> void:
	mark_wait -= delta
	if mark_wait > 0.0 or scripting == null or scripting.get("g") == null or current_hero.is_empty() or walker == null:
		return
	mark_wait = MARK_EVERY
	var talkers: Dictionary = scripting.call("quest_talkers")  # once for all (Tristram has hundreds of folk)
	# only the talkers' pieces, the NPCs near and those with a mark (a bog's thousands of critters are neither)
	if _actors_mark() != by_actor_of:
		by_actor_of = _actors_mark()
		by_actor = {}
		for piece: Node3D in world_actors:
			if is_instance_valid(piece):
				var actor := String(piece.get_meta("actor", ""))
				if not by_actor.has(actor):
					by_actor[actor] = []
				by_actor[actor].append(piece)
	var icons := {}  # piece -> its icon
	for actor: Variant in talkers:
		for piece: Variant in by_actor.get(String(actor), []):
			icons[piece] = 1
	var hero_at := Vector2(walker.position.x, walker.position.y)
	for piece: Node3D in world_actors:
		if not is_instance_valid(piece) or not piece.visible or not piece.get_meta("creature", false) \
				or piece.get_meta("dead", false) \
				or Vector2(piece.position.x, piece.position.y).distance_to(hero_at) > MARK_REACH or not _talker(piece):
			continue
		var t: Dictionary = scripting.call("npc_talk", piece)
		if bool(t["lists"]) and (int(t["icon"]) > 0 or not icons.has(piece)):
			icons[piece] = int(t["icon"])  # (a quest's "!" stays when its lists give no icon)
	var tried := {}
	for piece: Variant in marked:
		tried[piece] = true
	for piece: Variant in icons:
		tried[piece] = true
	marked = []
	for one: Variant in tried:  # (untyped: a piece freed since is skipped)
		if not is_instance_valid(one):
			continue
		var piece := one as Node3D
		var icon := int(icons.get(piece, 0))
		if piece == talk.get("listener") and not String(talk.get("current")).is_empty():
			icon = 0  # talking with the hero
		if icon > 0 and not (piece.visible and _talker(piece)):
			icon = 0
		var mark := piece.get_node_or_null("QuestMark") as Node3D
		if mark != null and int(mark.get_meta("icon", 0)) != icon and icon > 0:
			piece.remove_child(mark)
			mark.queue_free()
			mark = null
		if icon > 0 and mark == null:
			mark = _game_quest_mark(piece, icon)
		if icon > 0 and mark == null:
			var s := maxf(piece.basis.x.length(), 0.001)
			var text := Label3D.new()
			mark = text
			text.name = "QuestMark"
			text.text = String(MARK_TEXT.get(icon, "!"))
			text.font_size = 160
			text.outline_size = 36
			text.modulate = Color(1.0, 0.82, 0.15)
			text.outline_modulate = Color(0.15, 0.08, 0.0)
			text.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			text.no_depth_test = true
			text.pixel_size = 0.035
			text.scale = Vector3.ONE / s
			text.position = Vector3(0, 0, MARK_HEIGHT / s)
			text.set_meta("icon", icon)
			piece.add_child(text)
		if mark != null:
			mark.visible = icon > 0
			marked.append(piece)


## The game's icon over `piece` (its effects, MARK_HEIGHT above the feet), or null when none is read.
func _game_quest_mark(piece: Node3D, icon: int) -> Node3D:
	var g := _native_game()
	if g == null or not MARK_PARTS.has(icon):
		return null
	var s := maxf(piece.basis.x.length(), 0.001)
	var mark := Node3D.new()
	mark.name = "QuestMark"
	mark.set_meta("icon", icon)
	mark.scale = Vector3.ONE / s
	mark.position = Vector3(0, 0, MARK_HEIGHT / s)
	for file: String in MARK_PARTS[icon]:
		if not bool(g.call("has", file)):
			continue
		var part := _particle_node(g, file, 1.0)
		if part == null or part.get_script() != ParticleSystem:
			if part != null:
				part.free()
			continue
		mark.add_child(part)
	if mark.get_child_count() == 0:
		mark.free()
		return null
	piece.add_child(mark)
	for part in mark.get_children():
		part.call("start")
	return mark


## A quest step done: its reward (quest_step reward fields, d3sno layouts): the experience and gold of
## its tiers at the hero's level (ExperienceTable QuestRewardTier1..7, QuestRewardGoldTier1..6) and,
## for reward kind 3, its treasure class dropped beside the hero. Said on the status line.
## Quest step rewards (D3_opis braki 45): when a quest leaves a step, the step's reward. Main quests
## (type 0) pay the first-time fields (+0x18..+0x40) the first time a step is rewarded on the current
## difficulty, then the replay fields (+0x44..+0x6C); every other quest type always the replay fields.
## The Experience row: min(monster level, hero level). XP = its quest tier column [tier - 1] (tiers
## 1..7), gold its gold tier column [tier - 1] (1..6); a bounty: its bounty XP / gold column at the
## bounty's reward tier (0..4) when the tier is above 0, paid only in the bounty's level area or one of
## its additional ones (or in town through a town portal opened there); a Horadric quest (6) and the
## other bounty kinds: none. Times 1 + the difficulty's XP bonus and gold find; for a main quest the
## lower of the current difficulty and the one recorded when it began or reached a selectable step.
## The item: 1 the first recipe, 2 the hero class's recipe (crafted into the bag), 3 the treasure
## class's first item, identified, into the bag (spilled at the hero's feet when full; Adventure Mode:
## every item of it). A step's inverse bonus sets still owed are paid with it. Ours: no rest XP, no
## Nephalem Valor stack (step flag bit 9), no granted power (+0x70) and no challenge columns (the
## engine has none of them); the gold the treasure class rolls is not given.
const QUEST_MAIN := 0
const QUEST_BOUNTY := 5
const QUEST_HORADRIC := 6
const BOUNTY_KINDS := 5             # kill unique, kill boss, event, clear dungeon, camps: the others pay none
const STEP_SELECTABLE_FLAG := 64     # step flags bit 6


func _quest_reward(quest: String, step: int) -> void:
	var g := _native_game()
	if g == null or loot == null:
		return
	var info: Dictionary = quests.call("info", quest)
	var st: Dictionary = quests.call("step_info", quest, step)
	var kind := int(info.get("type", -1))
	var replay := kind != QUEST_MAIN
	if not replay:  # the hero's history: this step rewarded on this difficulty before
		var rewarded: Dictionary = current_hero.get("rewarded", {})
		var key := "%s|%d|%d" % [quest, step, difficulty]
		replay = rewarded.has(key)
		rewarded[key] = true
		current_hero["rewarded"] = rewarded
	var pre := "replay_" if replay else "reward_"
	var xp_tier := int(st.get(pre + "xp_tier", 0))
	var gold_tier := int(st.get(pre + "gold_tier", 0))
	var item_kind := int(st.get("replay_kind" if replay else "reward_kind", 0))
	var treasure := int(st.get(pre + "treasure", -1))
	var recipes: Array = st.get(pre + "recipes", [])
	if kind == QUEST_BOUNTY and not _in_bounty_area(info):
		return  # not where the bounty is: no reward
	var level := mini(monster_level(), hero_level)
	var row := _xp_row(level)
	var xp := 0
	var coins := 0
	if kind == QUEST_BOUNTY:
		var tier := clampi(int(info.get("bounty_reward_tier", 0)), 0, 4)
		var bounty_kind := int(info.get("bounty_kind", -1))
		if bounty_kind >= 0 and bounty_kind < BOUNTY_KINDS:
			if xp_tier > 0 and row.has("bounty_xp"):
				xp = int((row["bounty_xp"] as PackedInt32Array)[tier])
			if gold_tier > 0 and row.has("bounty_gold"):
				coins = int((row["bounty_gold"] as PackedInt32Array)[tier])
	elif kind != QUEST_HORADRIC:
		if xp_tier >= 1 and xp_tier <= 7 and row.has("quest_xp"):
			xp = int((row["quest_xp"] as PackedInt32Array)[xp_tier - 1])
		if gold_tier >= 1 and gold_tier <= 6 and row.has("quest_gold"):
			coins = int((row["quest_gold"] as PackedInt32Array)[gold_tier - 1])
	var hard := _quest_difficulty_row(kind)
	var xp_scale := 1.0 + maxf(float(hard.get("xp_bonus", 0.0)), 0.0)
	var gold_scale := 1.0 + maxf(float(hard.get("gold_find", 0.0)), 0.0)
	xp = int(xp * xp_scale)
	coins = int(coins * gold_scale)
	var owed := _inverse_bonus_owed(quest, step, row, xp_scale, gold_scale)  # inverse bonus sets still owed
	xp += int(owed.x)
	coins += int(owed.y)
	if item_kind == 1 or item_kind == 2:
		var cls := int((loot.get("player") as Dictionary).get("class", 0)) if item_kind == 2 else 0
		if cls >= 0 and cls < recipes.size():
			_reward_recipe(g, String(recipes[cls]))
	elif item_kind == 3 and treasure > 0:
		var stem := String(g.call("sno_name", 52, treasure))
		var tc := "TreasureClass" + char(92) + stem + ".trs"
		if not stem.is_empty() and g.call("has", tc):
			_reward_treasure(g, tc, level)
	if xp <= 0 and coins <= 0:
		return
	gold += coins
	_gain_xp(g, xp)
	var name := String(quest_tracker.call("_text", quest, "Name")) if quest_tracker != null else ""
	var said := "%s: +%d %s, +%d %s" % [name if not name.is_empty() else quest.get_file().get_basename(), xp,
			_word("Experience"), coins, _word("Gold")]
	_status(said)
	if quest_tracker != null:
		quest_tracker.call("announce", said)
	_show_progress()


## The Experience table's row of a level (from 1), {} without the table.
func _xp_row(level: int) -> Dictionary:
	var table: Array = loot.get("experience") if loot != null else []
	return table[clampi(level - 1, 0, table.size() - 1)] if not table.is_empty() else {}


## The difficulty a quest's reward is scaled by: a main quest's the lower of the current one and the
## one recorded when the main quest began or reached a selectable step (kept with the hero).
func _quest_difficulty_row(kind: int) -> Dictionary:
	if kind != QUEST_MAIN or in_greater_rift() or not current_hero.has("quest_difficulty"):
		return _difficulty_row()
	var d := mini(difficulty, int(current_hero["quest_difficulty"]))
	return handicaps[d] if d >= 0 and d < handicaps.size() else {}


## A quest moved on: a main quest that began, or reached a selectable step, records the difficulty.
func _quest_step_entered(quest: String, step: int, old: int) -> void:
	if int((quests.call("info", quest) as Dictionary).get("type", -1)) != QUEST_MAIN:
		return
	var flags := int((quests.call("step_info", quest, step) as Dictionary).get("flags", 0))
	if old < 0 or (flags & STEP_SELECTABLE_FLAG) != 0:
		current_hero["quest_difficulty"] = difficulty


## Whether the hero may take a bounty's reward: standing in its level area or one of its additional
## ones, or in town having opened its town portal in one.
func _in_bounty_area(info: Dictionary) -> bool:
	var areas: Array = [String(info.get("level_area", "")).to_lower()]
	for a: String in info.get("extra_areas", PackedStringArray()):
		areas.append(a.to_lower())
	var here := hero_area.to_lower()
	if here.is_empty() or areas.has(here):  # ours: where no scene names its area, the hero counts as there
		return true
	var tp: Dictionary = current_hero.get("town_portal", {})
	return not tp.is_empty() and String(current_hero.get("world", "")) == String(tp.get("hub", "")) \
			and areas.has(String(tp.get("area", "")).to_lower())


## A recipe's item made for the hero, into the bag (artisan.gd craft, with no cost).
func _reward_recipe(g: Object, recipe: String) -> void:
	if recipe.is_empty() or not g.call("has", recipe):
		return
	var info: Dictionary = g.call("recipe_info", recipe)
	var row: Dictionary = (loot.get("by_gbid") as Dictionary).get(int(info.get("item", -1)), {})
	if row.is_empty():
		return
	var fixed: Array = Array(info.get("affixes", [])).filter(func(a: int) -> bool:
		return (loot.get("affix_by_gbid") as Dictionary).has(a))
	var families := {}
	for a: int in fixed:
		families[int(loot.get("affix_by_gbid")[a]["family"])] = true
	var extra := int(info.get("random_affixes", 0)) + (randi() % (int(info.get("random_affixes_delta", 0)) + 1))
	var affixes: Array = fixed + (loot.call("_random_affixes", row, extra, families) if loot.call("wearable", row) else [])
	var item: Dictionary = loot.call("restore", row, affixes, randi() & 0x7FFFFFFF,
			int(loot.call("ancient_roll", int(row.get("level", 1)), true)))
	_reward_item(item)


## A treasure class's reward: its first item (Adventure Mode: every item), identified, into the bag.
func _reward_treasure(g: Object, tc: String, level: int) -> void:
	var hard := _difficulty_row()
	loot.set("magic_find", float(hard.get("magic_find", 0.0)) + minf(float(gear_stats().get("magic_find", 0.0)), 3.0))
	var found: Array = loot.call("roll", tc, level, 0.0)
	for d: Dictionary in found:
		if not d.has("item"):
			continue
		var item: Dictionary = loot.call("enchant", d["item"], level, int(d.get("quality_class", -1)))
		_reward_item(item)
		if not adventure_mode:
			return


func _reward_item(item: Dictionary) -> void:
	if item.is_empty():
		return
	if item.has("unidentified"):
		item = item.duplicate()
		item.erase("unidentified")
	if not add_carried(item):
		drop_carried(item)  # the bag full: at the hero's feet
	_status("%s: %s" % [_word("Reward"), _item_name(item)])


## A bonus objective set met (quests.gd bonus_completed): a plain or repeatable one pays at once,
## its tier columns / max(divisor, 1) times 1 + the difficulty's bonuses; an inverse one is lost.
## Ours: a repeatable set pays once (the game pays each new count), challenge quests' own columns
## are not used.
func _bonus_reward(quest: String, step: int, index: int) -> void:
	var g := _native_game()
	var sets: Array = (quests.call("step_info", quest, step) as Dictionary).get("bonus_sets", [])
	if g == null or loot == null or index < 0 or index >= sets.size():
		return
	var s: Dictionary = sets[index]
	if bool(s.get("inverse", false)):
		return
	var kind := int((quests.call("info", quest) as Dictionary).get("type", -1))
	var hard := _quest_difficulty_row(kind)
	var paid := _bonus_amount(s, _xp_row(mini(monster_level(), hero_level)),
			1.0 + maxf(float(hard.get("xp_bonus", 0.0)), 0.0), 1.0 + maxf(float(hard.get("gold_find", 0.0)), 0.0))
	if paid == Vector2i.ZERO:
		return
	gold += paid.y
	_gain_xp(g, paid.x)
	_status("%s: +%d %s, +%d %s" % [_word("Bonus"), paid.x, _word("Experience"), paid.y, _word("Gold")])
	_show_progress()


## A bonus set's amount: [XP, gold].
func _bonus_amount(s: Dictionary, row: Dictionary, xp_scale: float, gold_scale: float) -> Vector2i:
	var divisor := maxi(int(s.get("divisor", 0)), 1)
	var xp_tier := int(s.get("xp_tier", 0))
	var gold_tier := int(s.get("gold_tier", 0))
	var xp := 0
	var coins := 0
	if xp_tier >= 1 and xp_tier <= 7 and row.has("quest_xp"):
		xp = int(float((row["quest_xp"] as PackedInt32Array)[xp_tier - 1]) / divisor * xp_scale)
	if gold_tier >= 1 and gold_tier <= 6 and row.has("quest_gold"):
		coins = int(float((row["quest_gold"] as PackedInt32Array)[gold_tier - 1]) / divisor * gold_scale)
	return Vector2i(xp, coins)


## The inverse bonus sets of a step still owed when its reward is paid (their objectives never all
## happened): [XP, gold].
func _inverse_bonus_owed(quest: String, step: int, row: Dictionary, xp_scale: float, gold_scale: float) -> Vector2i:
	var out := Vector2i.ZERO
	var sets: Array = (quests.call("step_info", quest, step) as Dictionary).get("bonus_sets", [])
	var progress: Dictionary = quests.get("progress")
	for bi in sets.size():
		var s: Dictionary = sets[bi]
		if bool(s.get("inverse", false)) and not progress.has("%s|%d|b%d|done" % [quest, step, bi]):
			out += _bonus_amount(s, row, xp_scale, gold_scale)
	return out


## A conversation starts (D3_opis braki 46): it is marked heard now, and its player flag (+0x28) is
## set (objective 9). The quests' Had Conversation still comes at its end (talk.played).
func _conversation_begun(c: String) -> void:
	if quests == null:
		return
	(quests.get("heard") as Dictionary)[c] = true
	var g := _native_game()
	var flag := String((g.call("conversation_info", c) as Dictionary).get("player_flag", "")) if g != null else ""
	if not flag.is_empty():
		(quests.get("flags") as Dictionary)["player:" + flag] = true
		quests.call("happened", "player_flag", flag)


## A conversation with a boss encounter ended: the encounter starts (one at a time, not one won).
func _conversation_boss(encounter: String) -> void:
	var g := _native_game()
	if g == null or walker == null or current_hero.is_empty() or not boss_run.is_empty():
		return
	var e: Dictionary = BossLib.named(g, encounter.get_file().get_basename())
	if not e.is_empty() and not bosses_won.has(String(e["name"])):
		_boss_begin(e)


## A script's ActorGizmoOperate: the gizmo (Tristram's gate when Rumford calls to open it) is used as
## if the hero had clicked it, its copies too; it stays open ("opened"), kept with the used things.
func operate_scripted(piece: Node3D) -> void:
	var keep := picked
	for twin in _twins(piece) + [piece]:
		picked = twin
		_play_on_picked(_use_item(twin))
		_set_passage(twin, true)
		twin.set_meta("opened", true)
		_mark_used(twin, "opened")  # it stays open: the world built again, the game loaded
		_change_look(twin, MESSAGE_USED)
	picked = keep


## An actor's own change-look events (actor_info "events", trigger 13 TRIGGEREDEVENTTYPE_CHANGE_LOOK,
## d3sno cov_enums_records; the look by its hash, TriggerEvent tLookLink): on `message` the actor takes
## that look, its parts drawn as the look draws them (Appearance parts "drawn"). Message 22 is sent when
## a thing is used, opened or broken and when a creature dies (our reading: 998 of the game's 1316
## change-look events are on it, on doors, chests, lecterns, breakables and monsters). Only for an
## actor whose animations change no look: those do it at their own times (_watch_looks).
const MESSAGE_USED := 22
const TRIGGER_CHANGE_LOOK := 13
## Two events of this trigger mark a swing's stroke in the attack animations (Monk_Male_1HS_Attack_01:
## 0.26 s and 0.48 s, the sword's sweep; our reading): its weapon trail is laid between them.
const TRIGGER_TRAIL := 6
var look_events := {}  # actor path -> {message: look hash}
var app_parts := {}    # appearance path -> [looks (hashes), parts]


func _change_look(piece: Node3D, message: int) -> void:
	var g := _native_game()
	if g == null or not is_instance_valid(piece):
		return
	var actor := String(piece.get_meta("actor", ""))
	if not look_events.has(actor):
		var by_message := {}
		var info: Dictionary = g.call("actor_info", actor)
		for e: Dictionary in info.get("events", []):
			if int(e["trigger"]) == TRIGGER_CHANGE_LOOK and int(e.get("look", 0)) != 0:
				by_message[int(e["message"])] = int(e["look"])
		# an actor whose own animations change its look is left to them (their times: the gate's
		# padlock goes when its Open pose begins, after the opening)
		for an: Dictionary in info.get("animations", []):
			if not _ani_looks(String(an["name"]))[0].is_empty():
				by_message.clear()
				break
		look_events[actor] = by_message
	_set_look(piece, (look_events[actor] as Dictionary).get(message, 0))


## The piece's parts drawn as its appearance's look of hash `look` draws them (0 or a look the
## appearance lacks: nothing changes).
func _set_look(piece: Node3D, look: int) -> void:
	var g := _native_game()
	var app := String(piece.get_meta("app", "")) if is_instance_valid(piece) else ""
	if g == null or look == 0 or app.is_empty():
		return
	if not app_parts.has(app):
		var info: Dictionary = g.call("appearance_info", app) if g.call("has", app) else {}
		app_parts[app] = [Array(info.get("looks", [])), Array(info.get("parts", [])), info]
	var index: int = (app_parts[app][0] as Array).find(look)
	if index < 0:
		return
	for part: Dictionary in app_parts[app][1]:
		var drawn: Array = Array(part.get("drawn", []))
		if index >= drawn.size():
			continue
		for mi: Node in piece.find_children(String(part["node"]) + "*", "MeshInstance3D", true, false):
			(mi as MeshInstance3D).visible = int(drawn[index]) != 0
	# the parts this look shows that were hidden when the piece was made have no texture yet (they
	# were drawn white: a broken table's pieces, an opened chest's lid): textured now, as it was
	var info: Dictionary = app_parts[app][2]
	_texture_native_parts(g, info, index, piece, true, info.get("bones", []).size() > 1, true)


## An animation's change-look events ([[time (s), look hash]]), its length, its jolts (its
## explosions and camera shakes: [[time (s), file]]) and its trails, from animation_info.
var ani_looks := {}


func _ani_looks(ani: String) -> Array:
	if not ani_looks.has(ani):
		var g := _native_game()
		var events := []
		var length := 0.0
		var jolts := []
		var laid := []  # its trails: [[time (s), file, hardpoint hash, hardpoint hash]]
		var stroke := []  # its weapon's stroke: [start, end] (s), from the TRIGGER_TRAIL events
		var sprays := []  # its particles: [[time (s), file, hardpoint hash, attach type]]
		for perm: Dictionary in (g.call("animation_info", ani) if g != null and not ani.is_empty() else []):
			length = maxf(length, float(perm["keyframes"]) / maxf(float(perm["fps"]), 1.0))
			for e: Dictionary in perm["events"]:
				if int(e["trigger"]) == TRIGGER_CHANGE_LOOK and int(e.get("look", 0)) != 0:
					events.append([float(e["time"]), int(e["look"])])
				var file := String(e.get("file", ""))
				if file.ends_with(".shk") or file.ends_with(".xpl"):
					jolts.append([float(e["time"]), file])
				elif file.ends_with(".trl"):
					laid.append([float(e["time"]), file, int(e.get("hardpoint", 0)), int(e.get("hardpoint2", 0))])
				elif file.ends_with(".prt"):
					sprays.append([float(e["time"]), file, int(e.get("hardpoint", 0)), int(e.get("attach", 0))])
				if int(e["trigger"]) == TRIGGER_TRAIL:
					stroke.append(float(e["time"]))
			break  # the first permutation
		stroke.sort()
		ani_looks[ani] = [events, length, jolts, laid, [stroke[0], stroke[stroke.size() - 1]] if stroke.size() >= 2 else [],
				sprays]
	return ani_looks[ani]


## An animation begins on `piece`: its change-look events happen at their times (all at once when
## `at_end`, a used thing shown as left). After an opening (tag 0x11310) the Open pose's (0x11320)
## events follow at the opening's end: the game's gizmo goes from Opening to Open.
const TAG_OPENING := 0x11310
const TAG_OPENED := 0x11320


func _watch_looks(piece: Node3D, ani: String, at_end := false) -> void:
	var g := _native_game()
	if g == null or not is_instance_valid(piece) or ani.is_empty():
		return
	var info: Array = _ani_looks(ani)
	if not at_end:
		for j: Array in info[2]:
			if float(j[0]) <= 0.0:
				jolt(String(j[1]), piece)
			else:
				get_tree().create_timer(float(j[0])).timeout.connect(func() -> void:
					if is_instance_valid(piece) and piece.is_inside_tree():
						jolt(String(j[1]), piece))
		if not (info[3] as Array).is_empty() and piece.has_meta("app"):
			var points: Array = Attachments.native_json(g.call("appearance_info", String(piece.get_meta("app")))) \
					.get("hardpoints", [])
			for t: Array in info[3]:
				get_tree().create_timer(maxf(float(t[0]), 0.0)).timeout.connect(func() -> void:
					lay_trail(String(t[1]), piece, points, int(t[2]), int(t[3])))
	var steps: Array = (info[0] as Array).duplicate()
	var opening := _act_animation(g, piece, TAG_OPENING)
	if ani == opening:
		var opened := _act_animation(g, piece, TAG_OPENED)
		for e: Array in _ani_looks(opened)[0]:
			steps.append([float(info[1]) + float(e[0]), e[1]])
	for e: Array in steps:
		if at_end or float(e[0]) <= 0.0:
			_set_look(piece, int(e[1]))
		else:
			get_tree().create_timer(float(e[0])).timeout.connect(func() -> void:
				if is_instance_valid(piece):
					_set_look(piece, int(e[1])))


## Other copies of the same actor at the same place: a world can place one in its usual marker set and
## again in a conditional set (the town gate is), and both are drawn, so they are used together.
func _twins(piece: Node3D) -> Array[Node3D]:
	var out: Array[Node3D] = []
	for other in world_actors:
		if other != piece and other.get_meta("actor", "") == piece.get_meta("actor", "") \
				and other.position.distance_to(piece.position) < 0.5:
			out.append(other)
	return out


## The animation an actor's anim set gives the first of `tags` it has (default map; the set's own
## entries before its parents', as actor_info lists them), or "".
## The first of `tags` the actor has an animation for: in its default tag map, else (unless
## `default_only`) in any other (the walks of New Tristram's zombies are only in another map).
static func _tagged_animation(info: Dictionary, tags: Array, default_only := false) -> String:
	for any_map in ([false] if default_only else [false, true]):
		for tag: int in tags:
			for a: Dictionary in info.get("animations", []):
				if int(a["tag"]) == tag and (any_map or a["map"] == "default") and not String(a["name"]).is_empty():
					return a["name"]
	return ""


## Plays `ani` on a placed piece, looped, from a random point so that copies do not move in step;
## with `walk`, the library also holds that as "walk". Each animation is bound to `app`'s skeleton once
## and shared by every copy. False when `ani` cannot be bound.
func _play_world_animation(g: Object, piece: Node3D, app: String, ani: String, walk := "") -> bool:
	if ani.is_empty():
		return false
	var lib := _world_library(g, piece, app, ani, walk)
	if lib == null:
		return false
	_start_world_player(piece, lib)
	return true


## The library _play_world_animation plays `ani` from (its copies' one), made on `piece` (the model or
## its kept template) when first asked; null when `ani` cannot be bound.
func _world_library(g: Object, piece: Node3D, app: String, ani: String, walk := "") -> AnimationLibrary:
	if ani.is_empty():
		return null
	var key := app + "|" + ani + "|" + walk
	if not world_anims.has(key):
		world_anims[key] = null
		var idle := _bound_animation(g, piece, app, ani)
		if idle != null:
			var library := AnimationLibrary.new()
			library.add_animation(&"idle", idle)
			var walking := _bound_animation(g, piece, app, walk) if not walk.is_empty() else null
			if walking != null:
				library.add_animation(&"walk", walking)
			world_anims[key] = library
	return world_anims[key]


func _start_world_player(piece: Node3D, lib: AnimationLibrary) -> void:
	var player := AnimationPlayer.new()
	player.name = "Idle"
	piece.add_child(player)
	player.root_node = player.get_path_to(piece)
	player.add_animation_library("", lib)
	player.play(&"idle")
	player.seek(randf() * lib.get_animation(&"idle").length, true)
	world_players.append(player)


## `ani` bound to the skeleton of `piece` (a copy of `app`), looped; cached per mesh and animation.
func _bound_animation(g: Object, piece: Node3D, app: String, ani: String) -> Animation:
	var key := app + "|" + ani
	if world_bound.has(key):
		return world_bound[key]
	world_bound[key] = null
	var skeletons := ModelLoader.find_all(piece, "Skeleton3D")
	var ready: Variant = _ahead_take("ani:%s|%s" % [ani, app])
	if skeletons.is_empty():
		return null
	var source: Node3D = ModelLoader.scene_of_parsed(ready[0]) if ready is Array \
			else ModelLoader.load_glb_buffer(g.call("animation_glb", ani, app))
	if source == null:
		return null
	var animations: Dictionary = ModelLoader.bind_animations_from(source, piece, skeletons[0])["animations"]  # frees source
	var anim := _chosen_animation(animations, ani, ready[1] if ready is Array else g.call("animation_info", ani))
	world_bound[key] = anim
	return anim


## Of a file's bound permutations (the game picks among them) the main one: named as the file
## (zombie_male_skinny_idle_neutral among two taunts), else the first; looped, with its speed and
## sound events. Null when none.
static func _chosen_animation(animations: Dictionary, ani: String, perms: Array) -> Animation:
	if animations.is_empty():
		return null
	var chosen: String = animations.keys()[0]
	var stem := ani.get_file().get_basename().to_lower()
	for n: String in animations:
		if n.to_lower() == stem:
			chosen = n
	var anim: Animation = animations[chosen]
	anim.loop_mode = Animation.LOOP_LINEAR
	# How fast it moves: the permutation's average velocity per tick (60 a second), the root motion
	# the in-place animation stands for (d3sno export W19-5); 0 when it stands still.
	for perm: Dictionary in perms:
		if String(perm["name"]) == chosen:
			anim.set_meta("speed", (perm.get("average_velocity", Vector3.ZERO) as Vector3).length() * 60.0)
			anim.set_meta("events", SfxLib.sound_events(perm))  # its sounds and footsteps (sfx.gd)
			# its hit moments (contact keyframes, seconds at its own speed), when the reader gives them
			anim.set_meta("contacts", perm.get("contacts", PackedFloat32Array()))
			# a ragdoll started in it: its bone speed and momentum factors, and its enable-ragdoll
			# events (trigger kind 27, seconds at its own speed) (braki 69)
			anim.set_meta("ragdoll", Vector2(float(perm.get("ragdoll_velocity", 1.0)), float(perm.get("ragdoll_momentum", 1.0))))
			var starts := PackedFloat32Array()
			for e: Dictionary in perm.get("events", []):
				if int(e.get("trigger", -1)) == TRIGGER_RAGDOLL:
					starts.append(float(e.get("time", 0.0)))
			anim.set_meta("ragdoll_at", starts)
	return anim


## How fast a character moves: the speed its walk (or run) animation names, else `fallback`.
static func _move_speed(player: AnimationPlayer, fallback: float) -> float:
	if player == null or not player.has_animation(&"walk"):
		return fallback
	var speed := float(player.get_animation(&"walk").get_meta("speed", 0.0))
	return speed if speed > 0.0 else fallback


const FOE_SETTLE := 15
const FOE_SETTLE_BOSS := 40  # how far a boss's den may lie beside its arena (the Spider Queen's, 31 squares)
## Each wanderer's walkable area (from its home square); those standing on no walkable ground stay.
func _settle_wanderers() -> void:
	if walk_map == null or walk_map.is_empty():
		wanderers.clear()
		return
	var kept: Array = []
	for w: Dictionary in wanderers:
		var key: Vector2i = walk_map.nearest_walkable(w["home"], 2)
		if not walk_map.heights.has(key) and is_instance_valid(w["piece"]) and _foe(w["piece"]):
			# a foe placed off the walkable ground: a common one is set down on the nearest walkable
			# ground within FOE_SETTLE squares, so it still fights (ours); a boss (the Spider Queen in her
			# den beside the arena, waiting for her scene to drop her in) stays and waits, doing nothing,
			# until a script puts it on the ground (_off_ground_waits)
			var boss := _rank(w["piece"]) in [ElitesLib.UNIQUE, ElitesLib.BOSS]
			key = walk_map.nearest_walkable(w["home"], FOE_SETTLE_BOSS if boss else FOE_SETTLE)
			if boss and not w.get("rooted", false):
				w["off_ground"] = true
			elif walk_map.heights.has(key) and not w.get("rooted", false):  # a rooted one stays where it is
				var at := walk_map.centre_of(key)
				w["home"] = at
				(w["piece"] as Node3D).position = at
		if walk_map.heights.has(key):
			w["area"] = walk_map.component[key]
			kept.append(w)
	wanderers = kept


## A boss off the walkable ground waits until a script puts it on it (the Spider Queen warped to her
## drop point: then it is home there and fights) or wakes it there (Belial's true form, a giant beyond
## the platform: it fights from where it stands, rooted while off the ground).
func _off_ground_waits(w: Dictionary, piece: Node3D) -> bool:
	var key: Vector2i = walk_map.nearest_walkable(piece.position, 2)
	if walk_map.heights.has(key):
		w.erase("off_ground")
		if w.get("ground_rooted", false):
			w.erase("rooted")
			w.erase("ground_rooted")
		w["home"] = piece.position
		w.erase("wander_at")
		w["area"] = walk_map.component[key]
		return false
	if not piece.get_meta("script_ai", false):
		return true
	if not w.get("rooted", false):
		w["rooted"] = true
		w["ground_rooted"] = true
	return false


## The wanderers near the camera rest, then walk a step about their wander centre (_wander: the actor's
## wander tags), playing their walk animation and turned along the way (the model's +x forward).
const SLEEP_FAR := 130.0  # game units from the hero beyond which a wanderer sleeps (ours)
const WAKE_NEAR := 110.0  # and within which it wakes again
func _step_wanderers(delta: float) -> void:
	var now := _now()
	var hero_at := walker.position if walker != null and is_instance_valid(walker) else Vector3.INF
	_sync_awake()
	# far from the hero: no thinking, no animation; each is looked at about every SLEEP_CHECK seconds
	var n := wanderers.size()
	for k in mini(n, ceili(n * delta / SLEEP_CHECK)):
		sleep_cursor = (sleep_cursor + 1) % n
		var w: Dictionary = wanderers[sleep_cursor]
		var was := bool(w.get("asleep", false))
		_sleep_or_wake(w, w["piece"], w["player"], hero_at)
		if was and not w["asleep"]:
			awake_wanderers.append(w)
	awake_wanderers = awake_wanderers.filter(func(w: Dictionary) -> bool: return not w.get("asleep", false))
	for w: Dictionary in awake_wanderers.duplicate():  # (a step may add or take wanderers)
		var player: AnimationPlayer = w["player"]
		var piece: Node3D = w["piece"]
		if not player.active or piece.get_meta("acting", false):
			continue
		if not piece.is_visible_in_tree():
			continue  # hidden (another mode's copy, one a script has not enabled yet): it does nothing
		if piece.has_meta("hero_pet"):
			continue  # a hero's pet: _step_hero_pets
		if float(piece.get_meta("feared_until", -INF)) > now:
			w["feared"] = true
		elif w.has("feared"):  # a fear ended: its wander centre moves to where it stands
			w.erase("feared")
			w["wander_at"] = piece.position
		if w.get("off_ground", false) and _off_ground_waits(w, piece):
			continue
		if float(piece.get_meta("stunned_until", -INF)) > _now():
			continue  # stunned (a legendary gem's): it stands
		var path: PackedVector3Array = w["path"]
		if piece.get_meta("fights", false) and _step_fighter(w, piece, player, delta):
			continue
		if piece.get_meta("follow", false) and not piece.has_meta("go_to") and walker != null \
				and _step_fighter(w, piece, player, delta, walker.position, COMPANION_SHARE):
			continue  # a companion fights the foes near the hero, then follows again
		if piece.has_meta("go_to") or piece.get_meta("follow", false):
			_step_follower(w, piece, player, delta)
			continue
		if piece.get_meta("ai_off", false) or _held_for_talk(piece):
			continue  # its AI is off (the marker's AI Disabled, or ActorEnableAI): it stays as it stands
		if bool(_critter(piece)[0]):
			_step_critter(w, piece, player, delta)  # idle, wander, scared (braki 79)
			continue
		if _step_brain(w, piece, player, delta):
			continue
		if _hunts(w, piece):
			_step_skills(w, piece, player, delta)
			continue
		if _notices_hero(piece):
			# the hero is near: stop, stand and turn to face it (slowly, as a head would follow)
			if not path.is_empty():
				w["path"] = PackedVector3Array()
				player.play(&"idle", BLEND_TIME)
			var to_hero := walker.position - piece.position
			var s: float = w["scale"]
			var yaw := atan2(piece.basis.x.y, piece.basis.x.x)
			yaw = lerp_angle(yaw, atan2(to_hero.y, to_hero.x), 1.0 - exp(-delta * TURN_RATE))
			piece.basis = Basis(Vector3(0, 0, 1), yaw).scaled(Vector3(s, s, s))
			w["rest"] = 1.0 + randf() * 2.0  # once it leaves, a short pause before wandering on
			continue
		if w.get("stay", false) and path.is_empty():  # a script put it here (Cain after his jump): it stands
			continue
		_wander(w, piece, player, delta)


## A wanderer far from the hero (SLEEP_FAR) sleeps: its animation player stops processing and it
## neither thinks nor walks, as nothing there is seen; it wakes within WAKE_NEAR. Never one that
## follows the hero, goes somewhere for a script, fights for it, or hunts. Ours: the cost of hundreds
## of animated monsters in a big outdoor world (Tristram's 500 and more).
const SLEEP_CHECK := 1.0  # seconds between a wanderer's looks at how far the hero is
var awake_wanderers: Array = []  # the wanderers not asleep: only they are stepped each frame
var awake_of: Array = []         # the wanderers list they were taken from, its size and last one
var awake_size := 0
var awake_last: Variant = null
var sleep_cursor := 0


## The awake list kept with the wanderers: one added at the end is awake until looked at; when any is
## taken out (or the list is another), the list is made again.
func _sync_awake() -> void:
	var last: Variant = wanderers.back() if not wanderers.is_empty() else null
	if not is_same(awake_of, wanderers) or wanderers.size() < awake_size \
			or (wanderers.size() == awake_size and not is_same(last, awake_last)):
		awake_of = wanderers
		awake_wanderers = wanderers.filter(func(w: Dictionary) -> bool: return not w.get("asleep", false))
	else:
		for i in range(awake_size, wanderers.size()):
			if not wanderers[i].get("asleep", false):
				awake_wanderers.append(wanderers[i])
	awake_size = wanderers.size()
	awake_last = last


func _sleep_or_wake(w: Dictionary, piece: Node3D, player: AnimationPlayer, hero_at: Vector3) -> void:
	var reach := WAKE_NEAR if w.get("asleep", false) else SLEEP_FAR
	var far := hero_at != Vector3.INF and _flat_distance(piece.position, hero_at) > reach
	var sleep: bool = far and not (piece.get_meta("follow", false) or piece.has_meta("go_to") or piece.has_meta("hero_pet") \
			or piece.get_meta("fights", false) or bool(w.get("hunting", false)) or w.has("warn_due") \
			or piece.get_meta("acting", false))
	if sleep == bool(w.get("asleep", false)):
		return
	w["asleep"] = sleep
	player.process_mode = Node.PROCESS_MODE_DISABLED if sleep else Node.PROCESS_MODE_INHERIT


## A friend a script made aggressive (ActorSetAIState AISTATE_TYPE_AGGRESSIVE: Rumford at the gate)
## goes for the nearest foe within FIGHT_REACH and swings at it (_wound_foe). False when no foe is near:
## it does what it did before. Our own fighting, not the game's AI.
const FIGHT_REACH := 45.0   # game units (ours)
const FIGHT_CLOSE := 7.0
const FIGHT_EVERY := 1.4    # seconds between swings (ours)
const FIGHT_SHARE := 0.2    # of the foe's life maximum per swing (ours)
const COMPANION_REACH := 35.0  # game units from the hero a companion takes foes within (ours)
const COMPANION_SHARE := 0.5   # of the hero's swing per companion's swing (ours)


## A fighter goes to the nearest foe within FIGHT_REACH and swings at it. With `around` (a companion:
## the hero's place) only foes within COMPANION_REACH of it count, so it never strays from the hero,
## and its blows can kill (a scripted fighter's only wound).
func _step_fighter(w: Dictionary, piece: Node3D, player: AnimationPlayer, delta: float,
		around := Vector3.INF, share := FIGHT_SHARE) -> bool:
	var best: Node3D = null
	var near := FIGHT_REACH
	for foe: Node3D in world_actors:
		if foe == piece or not foe.get_meta("creature", false) or not foe.visible or not _foe(foe) \
				or float(foe.get_meta("life", 1.0)) <= 0.0 or foe.get_meta("dead", false):
			continue
		var d := foe.position - piece.position
		if absf(d.z) > 12.0:
			continue
		if around != Vector3.INF and _flat_distance(foe.position, around) > COMPANION_REACH:
			continue
		var far := Vector2(d.x, d.y).length()
		if far < near:
			near = far
			best = foe
	if best == null:
		return false
	if near > FIGHT_CLOSE:
		w["replan"] = float(w.get("replan", 0.0)) - delta
		var path: PackedVector3Array = w["path"]
		if path.is_empty() or float(w["replan"]) <= 0.0:
			w["replan"] = 0.4
			path = walk_map.find_path(piece.position, best.position) if walk_map != null and not walk_map.is_empty() else PackedVector3Array()
			if path.size() > 1:
				path.remove_at(0)
			else:
				path = PackedVector3Array([best.position])
			w["path"] = path
			if player.current_animation != &"walk":
				player.play(&"walk", BLEND_TIME)
		_advance(w, piece, player, maxf(_move_speed(player, WANDER_SPEED), WALK_SPEED * 0.8) * float(w["scale"]) * delta)
		return true
	if not (w["path"] as PackedVector3Array).is_empty():
		w["path"] = PackedVector3Array()
		player.play(&"idle", BLEND_TIME)
	_face(w, piece, best.position - piece.position)
	var now := _now()
	if now < float(piece.get_meta("next_swing", 0.0)):
		return true
	piece.set_meta("next_swing", now + FIGHT_EVERY * randf_range(0.85, 1.15))
	var length := _act_once(_native_game(), piece, TAG_ATTACK, false, 0.05, false)
	var foe := best
	get_tree().create_timer(_contact_of(piece, length)).timeout.connect(func() -> void:
		if is_instance_valid(foe) and is_instance_valid(piece) and _foe(foe):
			var damage: float = _life_top(foe) * share if around == Vector3.INF \
					else _follower_hit() if piece == follower_piece and _follower_armed() \
					else _weapon_hit() * _damage_scale() * share
			if around != Vector3.INF and not foe.get_meta("dead", false):
				_hurt_foe(foe, damage * float(_gem("pet_factor", [], 1.0)))  # a companion's blows kill, the kill counting as the hero's
			else:
				_wound_foe(foe, damage))
	return true


## An actor a script sent somewhere (meta "go_to": QActorWalkToLocation / RunToLocation) walks there
## and stops; one a script set to follow (meta "follow": AIBEHAVIOR_TYPE_ESCORT_FOLLOW, Leah on the
## way to Adria's hut) keeps within FOLLOW_GAP of the hero, at least as fast as the hero walks, and
## is put beside the hero when left more than FOLLOW_WARP behind. Our own movement, not the game's.
const FOLLOW_GAP := 9.0     # game units (ours)
const FOLLOW_WARP := 120.0  # game units (ours)
const CROWD_ARRIVE := 6.0  # game units: a scene's walk stopped by others this near its goal ends (ours)


## An actor coming into the story or leaving it (a script's ActorEnable / ActorDelete, a quest range
## starting or ending) fades in or out over FADE_TIME (ours: the game's own fades are kept in its
## animations' events, a fade's opacity we do not read yet); hidden at its end.
const FADE_TIME := 0.6


func fade_shown(piece: Node3D, on: bool) -> void:
	if bool(piece.get_meta("fading_to", piece.visible)) == on:
		return
	piece.set_meta("fading_to", on)
	if piece.has_meta("fade_tween"):  # (get_meta with a null default still reports a missing key)
		var old: Variant = piece.get_meta("fade_tween")
		if old is Tween and (old as Tween).is_valid():
			(old as Tween).kill()
	var meshes: Array[Node] = piece.find_children("*", "GeometryInstance3D", true, false)
	if on and not piece.visible:
		for m: Node in meshes:
			(m as GeometryInstance3D).transparency = 1.0
		piece.visible = true
	var tween := piece.create_tween().set_parallel(true)  # bound to the piece: gone with it
	for m: Node in meshes:
		tween.tween_property(m, "transparency", 0.0 if on else 1.0, FADE_TIME)
	tween.chain().tween_callback(func() -> void:
		if not is_instance_valid(piece):
			return
		if not on:
			piece.visible = false
		for m: Node in meshes:
			if is_instance_valid(m):
				(m as GeometryInstance3D).transparency = 0.0)
	piece.set_meta("fade_tween", tween)


## A script's ActorWarpToActor: `piece` stands on the free square nearest `to`, its walk dropped.
func warp_beside(piece: Node3D, to: Vector3) -> void:
	var spot := to
	if walk_map != null and not walk_map.is_empty():
		var cell := walk_map.nearest_walkable(spot, 10)
		if walk_map.is_open(cell):
			spot = walk_map.centre_of(cell)
	piece.position = spot
	_move_body(piece)
	for w: Dictionary in wanderers:
		if w["piece"] == piece:
			w["path"] = PackedVector3Array()


func _step_follower(w: Dictionary, piece: Node3D, player: AnimationPlayer, delta: float) -> void:
	var going := piece.has_meta("go_to")
	var target: Vector3 = piece.get_meta("go_to") if going else walker.position
	var d := Vector2(target.x - piece.position.x, target.y - piece.position.y).length()
	if not going and d > FOLLOW_WARP:
		piece.position = walker.position - walker.basis.x.normalized() * 4.0
		_move_body(piece)
		w["path"] = PackedVector3Array()
		return
	var path: PackedVector3Array = w["path"]
	if d <= (2.0 if going else FOLLOW_GAP):
		if not path.is_empty():
			w["path"] = PackedVector3Array()
			player.play(&"idle", BLEND_TIME)
		if going:
			_arrived(w, piece)
		return
	w["replan"] = float(w.get("replan", 0.0)) - delta
	if path.is_empty() or float(w["replan"]) <= 0.0:
		w["replan"] = 0.5
		if walk_map == null or walk_map.is_empty():
			path = PackedVector3Array()
		elif going:  # a script's walk: over the objects in its way (Cain's ledge and its walls)
			path = walk_map.find_path_over_objects(piece.position, target)
		else:
			path = walk_map.find_path(piece.position, target)
		if path.size() > 1:
			path.remove_at(0)
		else:
			path = PackedVector3Array([target])
		w["path"] = path
		if player.current_animation != &"walk":
			player.play(&"walk", BLEND_TIME)
	var speed := _move_speed(player, WANDER_SPEED) * float(w["scale"])
	if going and piece.has_meta("go_speed"):  # a script's run (or a walk in a given time)
		speed = float(piece.get_meta("go_speed"))
	if not going:
		speed = maxf(speed, WALK_SPEED)
	_advance(w, piece, player, speed * delta)
	if going and (w["path"] as PackedVector3Array).is_empty() and d <= CROWD_ARRIVE:
		_arrived(w, piece)  # others stand on its goal (Cain's skeletons round him): there


## A script's walk ended: the actor stays where it was sent and no longer wanders (Cain does not walk
## back over the fallen ledge; the script moves him on when it wants).
func _arrived(w: Dictionary, piece: Node3D) -> void:
	piece.remove_meta("go_to")
	w["home"] = piece.position
	w.erase("wander_at")  # its wander centre is home again
	w["stay"] = true
	if walk_map != null and not walk_map.is_empty():
		var key: Vector2i = walk_map.nearest_walkable(piece.position, 2)
		if walk_map.heights.has(key):
			w["area"] = walk_map.component[key]


## The slots of a foe's brain (brains.gd), [] when it has none we can read.
func _brain_slots(piece: Node3D) -> Array:
	var actor := String(piece.get_meta("actor", ""))
	if not monster_brains.has(actor):
		var g := _native_game()
		if g == null or not _foe(piece):
			monster_brains[actor] = []
			return []
		if brains == null:
			brains = BrainsLib.new(g)
		var mon := String((g.call("actor_info", actor) as Dictionary).get("monster", ""))
		var m: Dictionary = g.call("monster_info", mon) if not mon.is_empty() and g.call("has", mon) else {}
		monster_brains[actor] = brains.call("slots_of", m)
	return monster_brains[actor]


## A monster's skills (its .mon's list: the power, its use range min and max, weight and timer), those
## with a weight above 0 that are cast (brains.gd act_of: an attack, a shot or a summoning), read once
## per actor. Only a monster with no brain uses them; a brain's powers are its states' entries'.
var monster_skills := {}


func _monster_skills(piece: Node3D) -> Array:
	var actor := String(piece.get_meta("actor", ""))
	if not monster_skills.has(actor):
		var out: Array = []
		var g := _native_game()
		var mon := String((g.call("actor_info", actor) as Dictionary).get("monster", "")) if g != null else ""
		if not mon.is_empty() and g.call("has", mon):
			for k: Dictionary in (g.call("monster_info", mon) as Dictionary).get("skills", []):
				var kind := BrainsLib.act_of(g, String(k["power"]))
				if kind in ["attack", "ranged", "summon"] and int(k["weight"]) > 0:
					out.append({"power": String(k["power"]), "kind": kind, "min": float(k["range_min"]),
							"max": float(k["range_max"]), "weight": int(k["weight"])})
		monster_skills[actor] = out
	return monster_skills[actor]


## The skill a brainless monster uses next: by weight among those whose use range (when its min or
## max is not 0) holds the hero's distance, [min, max); none in range: by weight among all, closing in
## to it (ours). {} when it has none (its plain attack then).
func _pick_skill(w: Dictionary, piece: Node3D, distance: float) -> Dictionary:
	var options: Array = []
	var all: Array = []
	for k: Dictionary in _monster_skills(piece):
		if k["kind"] == "summon" and w.get("summons_spent", false):
			continue
		all.append(k)
		if (float(k["min"]) == 0.0 and float(k["max"]) == 0.0) \
				or (distance >= float(k["min"]) and distance < float(k["max"])):
			options.append(k)
	if options.is_empty():
		options = all
	var total := 0
	for k: Dictionary in options:
		total += int(k["weight"])
	if total <= 0:
		return {}
	var roll := randi() % total
	for k: Dictionary in options:
		roll -= int(k["weight"])
		if roll < 0:
			return k
	return {}


## A hunting monster with no brain: it takes a skill of its .mon (_pick_skill) and uses it once
## (_step_hunter, _brain_summon), then takes one again.
func _step_skills(w: Dictionary, piece: Node3D, player: AnimationPlayer, delta: float) -> void:
	var to_hero := walker.position - piece.position
	if not w.has("skill_taken"):
		var k := _pick_skill(w, piece, Vector2(to_hero.x, to_hero.y).length())
		w["skill_taken"] = true
		w["power"] = String(k.get("power", ""))
		w["act"] = String(k.get("kind", "attack"))
	if String(w["act"]) == "summon":
		var before := int(w.get("summon_total", 0))
		_brain_summon(w, piece, player, to_hero)
		if int(w.get("summon_total", 0)) == before:
			w["summons_spent"] = true  # no more to bring
		w.erase("skill_taken")
		return
	_step_hunter(w, piece, player, delta)


## A foe moved by its brain (brains.gd). At each think it takes an entry of its state and switches
## state when the entry says so; the entry's power is what it does next (brains.gd act_of):
## - a power with a Brain Action Type is an AI action, never cast: wander about home, stand (turned
##   to the hero), circle the hero (a way taken once at random; "strafe": facing it), run away from it
##   (to about AWAY_DISTANCE from it; "backpedal": facing it), close on it, run to a spot near it (Run
##   Nearby Distance Min + random up to its Delta), follow it (Follow Stop and Start Distance), run in
##   front of it (Run In Front Distance), go home; the next think comes after the think interval
##   (THINK_TICKS + random up to THINK_TICKS_DELTA) and the action's duration (AI Action Duration Min
##   + random up to its Delta, seconds);
## - an ordinary power is cast (_step_hunter: closing to its reach; a summoning, _brain_summon); the
##   next think comes after its use (_cast_done), or POWER_HOLD seconds if it was not used (ours).
## Its target is the hero, taken and lost by the monster's own idle and combat radii (`_hunts`).
## False when the piece has no brain (the older behaviour then).
const THINK_TICKS := 30.0
const THINK_TICKS_DELTA := 20.0
const AWAY_DISTANCE := 25.0
const CIRCLE_STEP := 0.8    # radians round the hero a circling step goes (ours)
const POWER_HOLD := 4.0     # seconds (ours)
const RANGED_REACH := 45.0  # game units a shooting foe shoots from when its power has no Attack Radius (ours)
const MOVE_ACTS := ["close", "away", "circle", "strafe", "backpedal", "nearby", "follow", "in_front"]
func _step_brain(w: Dictionary, piece: Node3D, player: AnimationPlayer, delta: float) -> bool:
	if not w.has("brain_slots"):
		var slots := _brain_slots(piece)
		w["brain_slots"] = slots
		if not slots.is_empty():
			brains.call("enter", w, BrainsLib.first_slot(slots), _now())
			for state: String in slots:  # a brain that throws a portal out: a treasure goblin's
				for e: Dictionary in (brains.call("entries_of", state) if not state.is_empty() else []):
					if BrainsLib.kind_of(String(e["power"])) == "portal":
						piece.set_meta("escapes", true)
	var slots: Array = w["brain_slots"]
	if slots.is_empty():
		return false
	var now := _now()
	var has := _hunts(w, piece)
	if has:
		w["seen_at"] = now
	var to_hero := walker.position - piece.position if walker != null else Vector3.ZERO
	var distance := Vector2(to_hero.x, to_hero.y).length()
	w["think"] = float(w.get("think", 0.0)) - delta
	if w["think"] <= 0.0 or not w.has("act"):
		w["think"] = (THINK_TICKS + randf() * THINK_TICKS_DELTA) / 60.0
		var seen := _brain_seen(w, piece, has, now)
		var e: Dictionary = {}
		for _attempt in BrainsLib.RECHOICES + 1:  # a switch with no power: chosen again in the new state
			var pick: Dictionary = brains.call("decide", w, seen, now)
			if pick.is_empty():
				break
			e = pick
			var to := int(pick["state_switch"])
			var switches := to >= 0 and to < slots.size() and not String(slots[to]).is_empty() and to != int(w["brain_slot"])
			if switches and int(w["brain_slot"]) == BrainsLib.IDLE_SLOT and has \
					and _rank(piece) in [ElitesLib.CHAMPION, ElitesLib.RARE, ElitesLib.MINION]:
				_send_warnings(piece, -1.0)  # an elite leaving its idle state alerts its whole pack
			if switches:
				brains.call("enter", w, to, now)
			if not switches or not String(pick["power"]).is_empty():
				break
		if not e.is_empty():
			var g := _native_game()
			var power := String(e["power"])
			var kind := BrainsLib.act_of(g, power)
			if kind not in ["attack", "ranged", "summon"]:
				brains.call("started", w, now)  # its cool-down from now (a cast's from its use: _cast_done)
			if not power.is_empty():
				_pack_cooldown(piece, power, float(BrainsLib.power_spec(g, power)["pack_cooldown"]), now)
			if kind != "":
				w["path"] = PackedVector3Array()
				w["act"] = kind
				w["moved"] = false
				w["power"] = power
				if kind in ["circle", "strafe"]:
					w["circle_way"] = 1.0 if randf() < 0.5 else -1.0
				if kind == "alert":
					w["alert_power"] = power
				var spec := BrainsLib.power_spec(g, power)
				if int(spec["action"]) >= 0:  # an AI action lasts its duration
					w["think"] = float(w["think"]) + float(spec["duration"]) + randf() * float(spec["duration_delta"])
				elif kind in ["attack", "ranged"]:
					w["think"] = POWER_HOLD
		elif not w.has("act"):
			w["act"] = "idle"
	var act := String(w.get("act", "idle"))
	if float(piece.get_meta("feared_until", -INF)) > now and has:  # afraid: it runs from the hero
		act = "away"
		w["act"] = "away"
	if act == "alert":  # its cry, once in a while (the entry's cool-down), then on as it was
		_alert(piece, String(w.get("alert_power", "")))
		w["act"] = "away"
		act = "away"
	if piece.get_meta("escapes", false) and has:
		act = "away" if act in ["attack", "close", "ranged", "portal"] else act  # it never fights
		if now - float(w.get("hunt_since", now)) > ESCAPE_AFTER or w.has("portal"):
			act = "portal"
	if (act in MOVE_ACTS or act in ["attack", "ranged", "summon", "portal"]) and not has:
		act = "idle"
	match act:
		"attack", "ranged":
			_step_hunter(w, piece, player, delta)
		"close":
			_go_near_hero(w, piece, player, delta, _monster_reach(piece, "", false))
		"follow":  # on past Follow Start Distance, until within Follow Stop Distance
			var spec := _power_spec(String(w.get("power", "")))
			if distance > float(spec["follow_start"]):
				w["following"] = true
			if w.get("following", false) and distance > float(spec["follow_stop"]):
				_go_near_hero(w, piece, player, delta, float(spec["follow_stop"]))
			else:
				w["following"] = false
				_stand(w, piece, player, to_hero)
		"away", "backpedal", "circle", "strafe", "nearby", "in_front":
			if not w.get("moved", false):
				w["moved"] = true
				var spot := _brain_spot(w, act, to_hero, distance)
				var path := walk_map.find_path(piece.position, spot) if walk_map != null else PackedVector3Array()
				if path.size() > 1:
					path.remove_at(0)
					w["path"] = path
					player.play(&"walk", BLEND_TIME)
			if (w["path"] as PackedVector3Array).is_empty():
				_stand(w, piece, player, to_hero)
			else:
				var pace := CHASE if act in ["away", "nearby", "in_front"] else 1.0  # a run (ours: CHASE)
				_advance(w, piece, player, _move_speed(player, WANDER_SPEED) * float(w["scale"]) * pace * delta)
				if act in ["backpedal", "strafe"]:
					_turn_to(piece, atan2(to_hero.y, to_hero.x))  # it keeps facing the hero
		"summon":
			_brain_summon(w, piece, player, to_hero)
		"portal":
			_escape(w, piece, player, delta)
		"wander":
			_wander(w, piece, player, delta)
		"home":
			if not w.get("moved", false):
				w["moved"] = true
				var path := walk_map.find_path(piece.position, w["home"]) if walk_map != null else PackedVector3Array()
				if path.size() > 1:
					path.remove_at(0)
					w["path"] = path
					player.play(&"walk", BLEND_TIME)
			if not (w["path"] as PackedVector3Array).is_empty():
				_advance(w, piece, player, _move_speed(player, WANDER_SPEED) * float(w["scale"]) * delta)
		_:
			_stand(w, piece, player, to_hero if has else Vector3.ZERO)
	return true


## A brain's monster stands, turned to `to` (not when zero).
func _stand(w: Dictionary, piece: Node3D, player: AnimationPlayer, to: Vector3) -> void:
	if not (w["path"] as PackedVector3Array).is_empty():
		w["path"] = PackedVector3Array()
		player.play(&"idle", BLEND_TIME)
	if not to.is_zero_approx():
		_face(w, piece, to)


## A brain's monster walks after the hero until within `stop` (its path found again every half
## second), then stands turned to it.
func _go_near_hero(w: Dictionary, piece: Node3D, player: AnimationPlayer, delta: float, stop: float) -> void:
	var to_hero := walker.position - piece.position
	if Vector2(to_hero.x, to_hero.y).length() <= stop:
		_stand(w, piece, player, to_hero)
		return
	w["repath"] = float(w.get("repath", 0.0)) - delta
	if w["repath"] <= 0.0:
		w["repath"] = 0.5
		var path := walk_map.find_path(piece.position, walker.position) if walk_map != null else PackedVector3Array()
		if path.size() > 0:
			path.remove_at(0)
		w["path"] = path
		if path.is_empty():
			return
		if player.current_animation != &"walk":
			player.play(&"walk", BLEND_TIME)
	_advance(w, piece, player, _move_speed(player, WANDER_SPEED) * float(w["scale"]) * CHASE * delta)


## Where a brain's move goes, by its act (`to_hero` from the monster to the hero): "away" and
## "backpedal" AWAY_DISTANCE from the hero on the monster's side; "circle" and "strafe" a CIRCLE_STEP
## round the hero the way taken; "nearby" a spot Run Nearby Distance (+ its Delta at random) from the
## hero, which way at random (ours); "in_front" Run In Front Distance before the hero's face.
func _brain_spot(w: Dictionary, act: String, to_hero: Vector3, distance: float) -> Vector3:
	var from := Vector2(-to_hero.x, -to_hero.y).normalized() if distance > 0.01 else Vector2.RIGHT
	var spec := _power_spec(String(w.get("power", "")))
	var off := from * AWAY_DISTANCE
	match act:
		"circle", "strafe":
			off = from.rotated(CIRCLE_STEP * float(w.get("circle_way", 1.0))) * maxf(distance, MONSTER_REACH)
		"nearby":
			off = Vector2.RIGHT.rotated(randf() * TAU) * (float(spec["nearby"]) + randf() * float(spec["nearby_delta"]))
		"in_front":
			var face := Vector2(walker.basis.x.x, walker.basis.x.y).normalized()
			off = face * float(spec["in_front"])
	return walker.position + Vector3(off.x, off.y, 0)


## What a brain's monster knows at a think (brains.gd decide): its targets by type (_brain_target),
## its awareness radius in its state (idle radius in the idle slot, else combat radius), how long ago
## an ally died near it, it was warned, hit or hit the hero, its summons and their caps, its .mon
## skills, its pack, the mode, since when it is aggressive.
func _brain_seen(w: Dictionary, piece: Node3D, has: bool, now: float) -> Dictionary:
	var spec: Array = monster_specs.get(String(piece.get_meta("actor", "")), [false, 1.0, 0.0, 0.0, 0])
	var facts := _brain_facts(piece)
	var aware := float(spec[2]) if int(w.get("brain_slot", 0)) == BrainsLib.IDLE_SLOT else float(spec[3])
	var near := 0
	for kid: Variant in w.get("summoned", []):  # (untyped: one may be freed)
		if is_instance_valid(kid) and not (kid as Node3D).get_meta("dead", false) \
				and (kid as Node3D).position.distance_to(piece.position) <= aware:
			near += 1
	return {"target": _brain_target.bind(w, piece), "has_target": has,
			"alone_for": now - float(w.get("seen_at", -INF)) if not has else 0.0,
			"aware": aware,
			"ago": {"ally_died": now - float(w.get("ally_died_at", -INF)), "warned": now - float(w.get("warned_at", -INF)),
				"hit": now - float(piece.get_meta("hit_at", -INF)), "hit_someone": now - float(piece.get_meta("hit_someone_at", -INF))},
			"summons": int(w.get("summon_total", 0)), "summons_near": near,
			"summon_cap": facts["summon_cap"], "summon_alive_cap": facts["summon_alive_cap"],
			"skills": facts["skills"], "pack_alive": _pack_of(piece).size() + 1,
			"adventure": adventure_mode,
			"aggressive_for": now - float(w["aggressive_at"]) if w.has("aggressive_at") else -1.0}


## A monster's .mon facts its brain's conditions read, once per actor: its skills' powers and its
## summoning caps (max total, max alive).
var brain_facts := {}
func _brain_facts(piece: Node3D) -> Dictionary:
	var actor := String(piece.get_meta("actor", ""))
	if not brain_facts.has(actor):
		var g := _native_game()
		var mon := String((g.call("actor_info", actor) as Dictionary).get("monster", "")) if g != null else ""
		var m: Dictionary = g.call("monster_info", mon) if not mon.is_empty() and g.call("has", mon) else {}
		var skills: Array = []
		for k: Dictionary in m.get("skills", []):
			skills.append(String(k["power"]))
		brain_facts[actor] = {"skills": skills, "summon_cap": int(m.get("summon_max_total", 0)),
				"summon_alive_cap": int(m.get("summon_max_alive", 0))}
	return brain_facts[actor]


## A brain condition's or power's target of type `type` (brains.gd's target types): {} when there is
## none, else {there, distance (3D), radius, life (a fraction), level, rooted}. Its enemy is the hero
## while the hero is on its target list (w "hunting"); a friend the nearest of its pack (_pack_of;
## the pack's centre read as that too, ours); a corpse the nearest fallen creature not yet sunk; a
## spot of ground is always there, where it stands (ours). The other types find nothing here.
func _brain_target(type: int, w: Dictionary, piece: Node3D) -> Dictionary:
	if type in BrainsLib.FOE_TARGETS:
		if not w.get("hunting", false) or walker == null or not is_instance_valid(walker) or hero_dead:
			return {}
		return {"there": true, "distance": walker.position.distance_to(piece.position), "radius": BODY_RADIUS,
				"life": life / maxf(life_max, 1.0), "level": hero_level, "rooted": false}
	if type == BrainsLib.SELF_TARGET:
		var top: float = _life_top(piece)
		return {"there": true, "distance": 0.0, "radius": _monster_times(piece)[7] * piece.basis.x.length(),
				"life": float(piece.get_meta("life", top)) / top, "level": monster_level(),
				"rooted": bool(w.get("rooted", false)) or float(piece.get_meta("rooted_until", -INF)) > _now()}
	if type in BrainsLib.GROUND_TARGETS:
		return {"there": true, "distance": 0.0}
	var best: Node3D = null
	var near := INF
	if type in BrainsLib.FRIEND_TARGETS:
		for o: Node3D in _pack_of(piece):
			var d := o.position.distance_to(piece.position)
			if d < near:
				near = d
				best = o
	elif type in BrainsLib.CORPSE_TARGETS:
		for o: Node3D in world_actors:
			if o.get_meta("creature", false) and o.get_meta("dead", false) and not o.get_meta("sunk", false):
				var d := o.position.distance_to(piece.position)
				if d < near:
					near = d
					best = o
	if best == null:
		return {}
	var dead := bool(best.get_meta("dead", false))
	var top: float = _life_top(best) if not dead else 1.0
	return {"there": true, "distance": near, "radius": _monster_times(best)[7] * best.basis.x.length(),
			"life": 0.0 if dead else float(best.get_meta("life", top)) / top, "level": monster_level(), "rooted": false}


## A monster's pack: the living foes of its elite pack (meta "pack"), else those within PACK_CALL
## (ours), itself left out.
func _pack_of(piece: Node3D) -> Array:
	var out: Array = []
	var pack: Variant = piece.get_meta("pack") if piece.has_meta("pack") else null
	for w: Dictionary in wanderers:
		var o: Node3D = w["piece"]
		if o == piece or not is_instance_valid(o) or o.get_meta("dead", false) or not _foe(o):
			continue
		if (pack != null and o.has_meta("pack") and o.get_meta("pack") == pack) \
				or (pack == null and o.position.distance_to(piece.position) <= PACK_CALL):
			out.append(o)
	return out


## A power with an AI Pack Cooldown Time (0x50059, seconds) taken by one monster: the rest of its
## pack may not take it for that long.
func _pack_cooldown(piece: Node3D, power: String, seconds: float, now: float) -> void:
	if seconds <= 0.0:
		return
	var pack := _pack_of(piece)
	for w: Dictionary in wanderers:
		if w["piece"] in pack:
			var cd: Dictionary = w.get("power_cd", {})
			cd[power] = now + seconds
			w["power_cd"] = cd


## The town's archers: friendly actors whose monster has a ranged skill (Monster_Ranged_Projectile
## and the like) shoot the nearest foe within GUARD_REACH, as their ranged brains say; a marker with
## Does Fake Damage (tag 0x8020d) only shows the shot. Reach, rate and damage are ours.
const GUARD_REACH := 60.0
const GUARD_EVERY := 1.6         # seconds between a guard's shots
const GUARD_DAMAGE_SHARE := 0.25  # of the target's life maximum per arrow
func _step_guards(delta: float) -> void:
	guard_think -= delta
	if guard_think > 0.0 or walker == null:
		return
	guard_think = 0.25
	var g := _native_game()
	if g == null:
		return
	if not guards_found and not world_actors.is_empty():
		guards_found = true
		_find_guards(g)
	if guards.is_empty():
		return
	var now := _now()
	for entry: Array in guards:
		var guard: Node3D = entry[0]
		if not is_instance_valid(guard) or not guard.visible or now < float(guard.get_meta("next_shot", 0.0)) \
				or guard.get_meta("acting", false):
			continue
		var best: Node3D = null
		var near := GUARD_REACH
		for foe: Node3D in world_actors:  # walking or not (a guard aims only when ready to shoot)
			if not foe.get_meta("creature", false) or not _foe(foe) or not foe.visible:
				continue
			var d := foe.position - guard.position
			if absf(d.z) > 12.0:
				continue
			var far := Vector2(d.x, d.y).length()
			if far < near:
				near = far
				best = foe
		if best == null:
			continue
		guard.set_meta("next_shot", now + GUARD_EVERY * randf_range(0.8, 1.2))
		var to := best.position - guard.position
		var s := guard.basis.x.length()
		_turn_to(guard, atan2(to.y, to.x))
		var length := _act_once(g, guard, TAG_ATTACK, false, 0.05, false)
		var fly_at := _contact_of(guard, length)
		get_tree().create_timer(fly_at).timeout.connect(_guard_arrow.bind(guard, best, bool(entry[1])))


## Finds the friendly shooters among the placed actors.
func _find_guards(g: Object) -> void:
	guards = []
	var shoots := {}
	for piece: Node3D in world_actors:
		var actor := String(piece.get_meta("actor", ""))
		if piece.get_meta("creature", false) and _foe(piece):
			continue
		if not shoots.has(actor):
			shoots[actor] = false
			var mon := String((g.call("actor_info", actor) as Dictionary).get("monster", ""))
			if not mon.is_empty() and g.call("has", mon):
				for k: Dictionary in (g.call("monster_info", mon) as Dictionary).get("skills", []):
					var power := String(k["power"]).to_lower()
					if power.contains("ranged") or power.contains("projectile"):
						shoots[actor] = true
		if shoots[actor]:
			var fake := false
			if scripting != null and piece.has_meta("script_id"):
				var a: Dictionary = scripting.actors.get(float(piece.get_meta("script_id")), {})
				fake = int(a.get("marker", {}).get("tags", {}).get(0x8020d, 0)) != 0
			guards.append([piece, fake])


## An arrow from a guard to its foe (a thin streak, ours), hurting it on arrival unless the shot is fake.
func _guard_arrow(guard: Node3D, foe: Node3D, fake: bool) -> void:
	if not is_instance_valid(guard) or not is_instance_valid(foe):
		return
	var from := guard.position + Vector3(0, 0, 5.0 * guard.basis.x.length())
	var to := foe.position + Vector3(0, 0, 3.0)
	var arrow := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(2.0, 0.08, 0.08)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.35, 0.25, 0.15)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	box.material = mat
	arrow.mesh = box
	walker.get_parent().add_child(arrow)
	arrow.position = from
	var dir := (to - from).normalized()  # the streak's long side along the flight
	if absf(dir.z) < 0.99:
		var side := Vector3(0, 0, 1).cross(dir).normalized()
		arrow.basis = Basis(dir, side, dir.cross(side))
	var fly := create_tween()
	fly.tween_property(arrow, "position", to, clampf(from.distance_to(to) / 120.0, 0.1, 0.6))
	fly.tween_callback(func() -> void:
		arrow.queue_free()
		if not fake and is_instance_valid(foe) and _foe(foe):
			_wound_foe(foe, _life_top(foe) * GUARD_DAMAGE_SHARE))


## A friend's hit (an archer's arrow, Rumford's sword): it hurts and the foe flinches, but never kills:
## the killing is the hero's (our choice, after the scenes' ActorSetNoDamage on the town's fighters).
func _wound_foe(piece: Node3D, damage: float) -> void:
	var top: float = _life_top(piece)
	var life := float(piece.get_meta("life", top))
	if life <= 1.0:
		return
	piece.set_meta("life", maxf(life - damage, 1.0))
	piece.set_meta("hit_at", _now())
	piece.set_meta("ai_off", false)
	piece.set_meta("woken", true)
	_flinch(_native_game(), piece)


## Takes `damage` off a foe's life: it flinches, or dies (and rewards as the hero's kills do).
func _hurt_foe(piece: Node3D, damage: float) -> void:
	var g := _native_game()
	var top: float = _life_top(piece)
	if affix_powers != null and damage != INF:
		damage = affix_powers.call("hurt", piece, damage, false)
	var life := float(piece.get_meta("life", top)) - damage
	piece.set_meta("life", life)
	piece.set_meta("hit_at", _now())
	piece.set_meta("ai_off", false)  # hit, it wakes (our choice)
	piece.set_meta("woken", true)  # even before a talk it waits for (_held_for_talk)
	if life <= 0.0:
		_die(g, piece)
		_reward(g, piece)
	else:
		_flinch(g, piece)
		_spill_gold(g, piece)


func _face(w: Dictionary, piece: Node3D, to: Vector3) -> void:
	_turn_to(piece, atan2(to.y, to.x))


## A shooting foe in range: it turns to the hero and plays its attack; the shot lands at the attack's
## contact moment wherever the hero then is within the range (no projectile drawn yet: ours).
## A summoning power (Summon_Zombie_Vomit): the monster plays its summoning (Summon Ghoul, else its
## attack) and brings its monster's summons (monster summon_actors, summon_per_cast each time, no more
## than summon_max_alive at once and summon_max_total in all: the Wretched Mother's skinny zombie, one
## at a time, three in all), which climb out of the ground beside it and hunt the hero. Then it closes
## in. Where they stand and when they come out are ours.
const TAG_SUMMON := 0x41000
const SUMMON_AT := 0.5     # of the summoning animation
const SUMMON_SPREAD := 6.0  # game units from the summoner
## However the monster's own caps read, one monster brings at most SUMMON_MOST monsters over its life
## (ours; the data leaves the total unset for many).
const SUMMON_MOST := 20
func _brain_summon(w: Dictionary, piece: Node3D, player: AnimationPlayer, to_hero: Vector3) -> void:
	w["act"] = "close"
	var g := _native_game()
	if g == null:
		return
	var mon := String((g.call("actor_info", String(piece.get_meta("actor", ""))) as Dictionary).get("monster", ""))
	var m: Dictionary = g.call("monster_info", mon) if not mon.is_empty() and g.call("has", mon) else {}
	var kinds: Array = m.get("summons", [])
	if kinds.is_empty():
		return
	var mine: Array = (w.get("summoned", []) as Array).filter(func(p: Node3D) -> bool:
			return is_instance_valid(p) and not p.get_meta("dead", false))
	w["summoned"] = mine
	var alive_cap := int(m.get("summon_max_alive", 0))
	var total_cap := int(m.get("summon_max_total", 0))
	var count := maxi(1, int(m.get("summon_per_cast", 1)))
	if alive_cap > 0:
		count = mini(count, alive_cap - mine.size())
	if total_cap > 0:
		count = mini(count, total_cap - int(w.get("summon_total", 0)))
	count = mini(count, SUMMON_MOST - int(w.get("summon_total", 0)))
	if count <= 0:
		return
	w["summon_total"] = int(w.get("summon_total", 0)) + count
	if brains != null:
		brains.call("started", w, _now())  # its brain entry's cool-down from now
	if not (w["path"] as PackedVector3Array).is_empty():
		w["path"] = PackedVector3Array()
	_face(w, piece, to_hero)
	var length := _power_act(g, piece, String(w.get("power", "")), TAG_SUMMON)
	if length <= 0.0:
		length = _act_once(g, piece, TAG_ATTACK, false)
	get_tree().create_timer(maxf(length, 0.4) * SUMMON_AT).timeout.connect(func() -> void:
		if not is_instance_valid(piece) or piece.get_meta("dead", false):
			return
		for i in count:
			var turn := randf() * TAU
			var at := piece.position + Vector3(cos(turn), sin(turn), 0) * SUMMON_SPREAD
			if walk_map != null and not walk_map.is_empty():
				var key: Vector2i = walk_map.cell_of(at)
				if walk_map.heights.has(key):
					at.z = float(walk_map.heights[key])
				else:
					at = piece.position
			var kid := spawn_monster(String(kinds[randi() % kinds.size()]), at)
			if kid != null:
				kid.set_meta("team", _natural_team(piece))  # a summon is on its summoner's natural team
				(w["summoned"] as Array).append(kid)
				for other: Dictionary in wanderers:
					if other["piece"] == kid:
						other["hunting"] = true)


## A wanderer's walk about its wander centre (w "wander_at": its spawn place, moved to where it stands
## when it loses its target or a fear ends: no leash, no walk back; _wander_spec): it rests
## idle timer min + random(0..delta) ticks, then walks one step:
## - with no max angle, to a random point at random(radius min, radius) in a random direction from
##   the centre, the step's length (from where it stands) clamped into [min distance, max distance];
## - with a max angle, along its facing turned by random(-max/2, +max), bent back toward the centre
##   the further it stands from it (at the wander radius straight back; the blend ours), a step of
##   random(min distance, min(2 × radius, max distance)).
## A wander radius of 0: it only stands. A rare's minion on a minion's wander (Brain Action Type 18)
## wanders about its leader, within the max distance (ours: the same rules round the leader).
## The goal is the nearest walkable square of its area (8 tries); walked with its walk animation.
const BRAIN_MINION_WANDER := 18
func _wander(w: Dictionary, piece: Node3D, player: AnimationPlayer, delta: float) -> void:
	var path: PackedVector3Array = w["path"]
	if not path.is_empty():
		_advance(w, piece, player, _move_speed(player, WANDER_SPEED) * float(w["scale"]) * delta)
		return
	w["rest"] = float(w.get("rest", 0.0)) - delta
	if float(w["rest"]) > 0.0 or walk_map == null or walk_map.is_empty():
		return
	var spec := _wander_spec(piece)
	w["rest"] = (float(spec[0]) + randf() * float(spec[1])) / 60.0
	var radius := float(spec[3])
	if radius <= 0.0:
		return
	var centre: Vector3 = w.get("wander_at", w["home"])
	var leader := _wander_leader(w, piece)
	if leader != null:
		centre = leader.position
		radius = minf(radius, float(spec[5]))
	var here := Vector2(piece.position.x, piece.position.y)
	var mid := Vector2(centre.x, centre.y)
	for attempt in 8:
		var goal: Vector2
		if float(spec[6]) != 0.0:
			var turn := randf_range(-0.5 * float(spec[6]), float(spec[6]))
			var dir := Vector2(piece.basis.x.x, piece.basis.x.y).normalized().rotated(turn)
			var out := here - mid
			if out.length() > 0.001:
				var back := clampf(out.length() / radius, 0.0, 1.0)
				dir = dir.lerp(-out.normalized(), back).normalized() if dir.dot(out) > 0.0 else dir
			goal = here + dir * randf_range(float(spec[4]), minf(2.0 * radius, float(spec[5])))
		else:
			goal = mid + Vector2.RIGHT.rotated(randf() * TAU) * randf_range(minf(float(spec[2]), radius), radius)
			var step := goal - here
			if step.length() > 0.001:
				goal = here + step.normalized() * clampf(step.length(), float(spec[4]), float(spec[5]))
		var key: Vector2i = walk_map.cell_of(Vector3(goal.x, goal.y, piece.position.z))
		if walk_map.heights.has(key) and walk_map.component[key] == w["area"]:
			path = walk_map.find_path(piece.position, walk_map.centre_of(key))
			break
	if path.size() > 1:
		path.remove_at(0)
		w["path"] = path
		player.play(&"walk", BLEND_TIME)


## A wandering actor's numbers from its actor tags, once per actor: [idle timer min (0x10110, ticks,
## default 79), its delta (0x10111, 199), wander radius min (0x10100, 0), wander radius (0x10112, 15),
## min distance (0x1014A, 0), max distance (0x1014B, 1000), max angle (0x10149, degrees, 0;
## kept in radians)].
const TAG_WANDER_IDLE_MIN := 0x10110
const TAG_WANDER_IDLE_DELTA := 0x10111
const TAG_WANDER_RADIUS_MIN := 0x10100
const TAG_WANDER_RADIUS := 0x10112
const TAG_WANDER_MIN_DISTANCE := 0x1014A
const TAG_WANDER_MAX_DISTANCE := 0x1014B
const TAG_WANDER_MAX_ANGLE := 0x10149
var wander_specs := {}
func _wander_spec(piece: Node3D) -> Array:
	var actor := String(piece.get_meta("actor", ""))
	if not wander_specs.has(actor):
		var g := _native_game()
		var info: Dictionary = g.call("actor_info", actor) if g != null and not actor.is_empty() and g.call("has", actor) else {}
		var tags: Dictionary = info.get("tags", {})
		wander_specs[actor] = [maxf(float(tags.get(TAG_WANDER_IDLE_MIN, 79)), 0.0),
				maxf(float(tags.get(TAG_WANDER_IDLE_DELTA, 199)), 0.0),
				maxf(float(tags.get(TAG_WANDER_RADIUS_MIN, 0.0)), 0.0),
				maxf(float(tags.get(TAG_WANDER_RADIUS, 15.0)), 0.0),
				maxf(float(tags.get(TAG_WANDER_MIN_DISTANCE, 0.0)), 0.0),
				maxf(float(tags.get(TAG_WANDER_MAX_DISTANCE, 1000.0)), 0.0),
				deg_to_rad(float(tags.get(TAG_WANDER_MAX_ANGLE, 0.0)))]
	return wander_specs[actor]


## A minion on its brain's minion wander (Brain Action Type 18): its living rare (the same spawn
## group), else null.
func _wander_leader(w: Dictionary, piece: Node3D) -> Node3D:
	if _rank(piece) != ElitesLib.MINION or not piece.has_meta("spawn_group") or String(w.get("power", "")).is_empty():
		return null
	if int(BrainsLib.power_spec(_native_game(), String(w["power"]))["action"]) != BRAIN_MINION_WANDER:
		return null
	for o: Dictionary in wanderers:
		var p: Node3D = o["piece"]
		if is_instance_valid(p) and not p.get_meta("dead", false) and _rank(p) == ElitesLib.RARE \
				and p.has_meta("spawn_group") and p.get_meta("spawn_group") == piece.get_meta("spawn_group"):
			return p
	return null


## Moves a wanderer `left` game units along its path, turned the way it goes; stops (and rests a
## moment) when someone is in the way, and stands when the path ends.
func _advance(w: Dictionary, piece: Node3D, player: AnimationPlayer, left: float) -> void:
	if w.get("rooted", false) or float(piece.get_meta("rooted_until", -INF)) > _now():  # it does not move
		w["path"] = PackedVector3Array()
		return
	left *= float(piece.get_meta("speed", 1.0)) * float(_gem("foe_slow", [piece], 1.0))  # an elite's Fast; a gem's aura
	if float(piece.get_meta("chill_until", 0.0)) > _now():  # chilled by a cold blow
		left *= 1.0 - float(piece.get_meta("chill", 0.0))
	var path: PackedVector3Array = w["path"]
	var blocked := false
	var detoured := false
	while left > 0.0 and not path.is_empty():
		var to := path[0]
		var step := Vector3(to.x - piece.position.x, to.y - piece.position.y, 0)
		var d := step.length()
		if d > 0.001:
			_turn_to(piece, atan2(step.y, step.x))
		var next := to if d <= left else piece.position + step / d * left
		if not piece.has_meta("go_to") and _bumps(piece, piece.position, next):  # (a script's walk goes through)
			var way_round := _detour(piece, path[path.size() - 1]) if not detoured else PackedVector3Array()
			detoured = true
			if not way_round.is_empty():
				path = way_round  # someone in the way: round them (a scene's walk too)
				continue
			blocked = true  # no way round: stop, and choose again after a short rest
			break
		if d <= left:
			piece.position = to
			path.remove_at(0)
			left -= d
		else:
			piece.position = next
			left = 0.0
		_move_body(piece)
	if blocked:
		path = PackedVector3Array()
		w["rest"] = 0.5 + randf()
	w["path"] = path
	if path.is_empty():
		player.play(&"idle", BLEND_TIME)


## Whether the hero is on a foe's target list (its .mon awareness block, d3sno monster +0x24..+0x37):
## - it scans every SCAN_TICKS + random(0..SCAN_TICKS_DELTA) ticks, within its idle radius (+0x24)
##   while in its idle state (a brain's idle slot; for a monster with no brain, while it hunts not),
##   else within its combat radius (+0x28; 20 when 0, at least the idle radius), measured in 3D from
##   its scan centre: SCAN_AHEAD of its idle radius before it along the world's screen-down
##   diagonal (+X +Y)/√2 (worlds flagged as rotated, +X: not read here); with its Require Line Of
##   Sight For All Targets (+0x34) only a hero in sight (walk_map.missile_reach) is seen;
## - a hero seen goes on its list; it leaves when dead, a ghost, out of sight (that flag set), or at
##   the combat radius or beyond from the scan centre more than its target abandon time (+0x2C,
##   seconds) after last seen. One put on by a hit, a warning or a script (w "forced") stays until
##   it is no longer valid.
## Not read: the server globals' crowd throttle (attackers per player), the .mon's target styles (the
## hero is the only target here).
const SCAN_TICKS := 50.0
const SCAN_TICKS_DELTA := 20.0
const SCAN_AHEAD := 0.15
const SCAN_DIAGONAL := Vector2(0.70710678, 0.70710678)
func _hunts(w: Dictionary, piece: Node3D) -> bool:
	if hero_dead or walker == null or not is_instance_valid(walker) or hero_is_ghost() or not _foe(piece):
		w["hunting"] = false
		w.erase("forced")
		return false
	var now := _now()
	if w.has("warn_due") and now >= float(w["warn_due"]):  # an ally's warning arrives (_warn_others)
		w.erase("warn_due")
		w["warned_at"] = now  # (its brain's condition 8)
		if not w.get("hunting", false):
			w["hunting"] = true
			w["hunt_since"] = now
	if w.get("hunting", false) and not w.has("aware_seen"):  # put on its list by a hit, a warning, a script
		w["aware_seen"] = now
		w["forced"] = true
	if now < float(w.get("scan_at", -INF)):
		return w.get("hunting", false)
	w["scan_at"] = now + (SCAN_TICKS + randf() * SCAN_TICKS_DELTA) / 60.0
	var spec: Array = monster_specs[piece.get_meta("actor")]
	var idle := float(spec[2])
	var combat := float(spec[3])
	var was: bool = w.get("hunting", false)
	var slots: Array = w.get("brain_slots", [])
	var idle_state: bool = int(w.get("brain_slot", 0)) == BrainsLib.IDLE_SLOT if not slots.is_empty() else not was
	var centre := piece.position + Vector3(SCAN_DIAGONAL.x, SCAN_DIAGONAL.y, 0.0) * SCAN_AHEAD * idle
	var far := walker.position.distance_to(centre)
	var sees := not bool(spec[8]) or _in_sight(piece)
	var hunting := was
	if sees and far < (idle if idle_state else combat):
		hunting = true
		w["aware_seen"] = now
	elif was:
		if not sees:
			hunting = false
		elif not w.get("forced", false) and far >= combat and now - float(w.get("aware_seen", now)) > float(spec[7]):
			hunting = false
	w["hunting"] = hunting
	if hunting and not was:
		w["hunt_since"] = now  # (noticing the hero warns nobody: only a hit, or an elite pack's alert)
	if not hunting:
		w.erase("forced")
		w.erase("aware_seen")
		if was:  # no leash: it wanders on about where its fight ended
			w["wander_at"] = piece.position
	return hunting


## Whether nothing that stops a missile stands between a monster and the hero (walk_map.missile_reach).
func _in_sight(piece: Node3D) -> bool:
	if walk_map == null:
		return true
	var from := piece.position + Vector3(0, 0, PROJECTILE_HEIGHT)
	var to := walker.position + Vector3(0, 0, PROJECTILE_HEIGHT)
	var whole := Vector2(to.x - from.x, to.y - from.y).length()
	return float(walk_map.missile_reach(from, to)) >= whole - walk_map.square


## A brain's friend target without a pack: the foes within PACK_CALL (ours, _pack_of).
const PACK_CALL := 30.0


## A monster hit warns others, at most once per WARN_EVERY ticks per victim (_send_warnings: those
## within its .mon warn-others radius, +0x30, and its whole spawn group).
const WARN_EVERY := 60.0        # ticks
const WARN_DELAY_MIN := 30.0    # ticks before a warning arrives
const WARN_DELAY_DELTA := 30.0  # and its random extra
func _warn_others(piece: Node3D) -> void:
	if not _foe(piece):
		return
	var now := _now()
	if now < float(piece.get_meta("warn_next", -INF)):
		return
	piece.set_meta("warn_next", now + WARN_EVERY / 60.0)
	_send_warnings(piece, float(monster_specs[String(piece.get_meta("actor"))][9]))


## Warnings from `piece`: every living foe on its side within `radius` of it (measured from it, no
## line of sight; none when negative) and every member of the group it was spawned with (meta
## "spawn_group", wherever they are) gets the hero put on its target list WARN_DELAY_MIN +
## random(0..WARN_DELAY_DELTA) ticks later (w "warn_due", _hunts), its "last warned" time set then.
## Not those whose AI a script turned off, nor friends; a warned one's brain decides what it does.
func _send_warnings(piece: Node3D, radius: float) -> void:
	var now := _now()
	var group: Variant = piece.get_meta("spawn_group") if piece.has_meta("spawn_group") else null
	for other: Dictionary in wanderers:
		var o: Node3D = other["piece"]
		if o == piece or not is_instance_valid(o) or o.get_meta("dead", false) or o.get_meta("ai_off", false) \
				or _held_for_talk(o) or not _foe(o) or not _pieces_friendly(piece, o):
			continue
		var kin: bool = group != null and o.has_meta("spawn_group") and o.get_meta("spawn_group") == group
		if not kin and (radius < 0.0 or o.position.distance_to(piece.position) > radius):
			continue
		var due := now + (WARN_DELAY_MIN + randf() * WARN_DELAY_DELTA) / 60.0
		other["warn_due"] = minf(due, float(other.get("warn_due", INF)))


## A monster died: every living foe on its side within its warn-others radius, and the rest of its
## spawn group, gets its "last ally death" time (its brain's condition 7) and tries to flee: unless
## Fear_Immune (.mon modifier 97) or its flee cool-down still runs, a roll of [0, 1] at most its flee
## chance (.mon +0x3B4) sends a brain with a fleeing state (slot 3) into it, and its next flee waits
## the flee cool-down (+0x3B8) + random(0..+0x3BC) seconds. One without a fleeing state stays as it is.
const FLEE_SLOT := 3
const MOD_FEAR_IMMUNE := 97
func _ally_died(piece: Node3D) -> void:
	var dead_spec: Array = monster_specs.get(String(piece.get_meta("actor", "")), [])
	if dead_spec.size() < 15 or not bool(dead_spec[14]):  # (it is dead now: its spec read while it lived)
		return
	var now := _now()
	var radius := float(dead_spec[9])
	var group: Variant = piece.get_meta("spawn_group") if piece.has_meta("spawn_group") else null
	for w: Dictionary in wanderers:
		var o: Node3D = w["piece"]
		if o == piece or not is_instance_valid(o) or o.get_meta("dead", false) or not _foe(o) \
				or not _pieces_friendly(piece, o):
			continue
		var kin: bool = group != null and o.has_meta("spawn_group") and o.get_meta("spawn_group") == group
		if not kin and o.position.distance_to(piece.position) > radius:
			continue
		w["ally_died_at"] = now
		var spec: Array = monster_specs[String(o.get_meta("actor"))]
		var mods: PackedFloat32Array = spec[5]
		if mods.size() > MOD_FEAR_IMMUNE and mods[MOD_FEAR_IMMUNE] > 0.0:
			continue
		if now < float(w.get("flee_ready_at", -INF)) or float(spec[10]) <= 0.0 or randf() > float(spec[10]):
			continue
		var slots: Array = w.get("brain_slots", [])
		if slots.size() > FLEE_SLOT and not String(slots[FLEE_SLOT]).is_empty() and int(w.get("brain_slot", -1)) != FLEE_SLOT:
			brains.call("enter", w, FLEE_SLOT, now)
			w["think"] = 0.0  # it thinks in its new state at once
			w["flee_ready_at"] = now + float(spec[11]) + randf() * float(spec[12])


## A hunting foe and its power (w "power", "" its plain Normal Attack 1; a shot when its act is
## "ranged"). Within the power's reach (_attack_reach) it stands turned to the hero and uses it:
## - after closing in, a warm-up first when the power has Uses Attack Warmup Time (0x5039e, default 1):
##   InitialCooldownMin + random(0..InitialCooldownDelta) (.mon modifiers 83, 84), over its attacks a
##   second;
## - an offensive power (IsOffensive 0x500a0) starts the general power cooldown: Attack_Cooldown_Min +
##   random(0..Attack_Cooldown_Delta) (modifiers 85, 86) over its attacks a second, during which it
##   stands turned to the hero;
## - an actor with a Server-Side Turning Speed (actor tag 0x14020) first faces the hero within 22.5°.
## Out of reach it walks after the hero, its path found again every half second; when its last power
## Causes Closing Cooldown (0x503b8), it first stands Closing_Cooldown_Min + random(0..Delta) (modifiers
## 87, 88; not over its attacks a second). All .mon values are ticks (60 a second), each times the
## difficulty's scale of that cool-down (the server globals' difficulty params, _cooldown_scale).
## After a use its brain chooses again (_cast_done).
const FACE_BEFORE_ATTACK := 0.3926991  # 22.5° (radians)
const MONSTER_ATTACKS_PER_SECOND := 1.0  # a monster's Attacks_Per_Second (no change of it is kept here)
const TAG_SERVER_TURNING_SPEED := 0x14020


## A monster's attacks a second (Attacks_Per_Second_Total without items): its Attacks_Per_Second
## (MONSTER_ATTACKS_PER_SECOND) plus its affixes' Attacks_Per_Second_Bonus, at least 0.01.
func _monster_attack_speed(piece: Node3D) -> float:
	var attrs: Dictionary = piece.get_meta("affix_attributes", {})
	return maxf(0.01, MONSTER_ATTACKS_PER_SECOND + float(attrs.get("Attacks_Per_Second_Bonus", 0.0)))


## The globals' difficulty tuning row of this game: row 3 for Master and every Torment, and with
## `hp_scalars` (the elite and unique-and-boss life scalars) row 3 in a greater rift whatever the
## difficulty (GlobalsLib.difficulty_params). The cool-downs and the trash conversion take the
## difficulty's row even in a greater rift (ours: the game's case for them was not traced).
func _tuning_params(hp_scalars := false) -> Dictionary:
	return GlobalsLib.difficulty_params(game_globals().get("difficulty_params", []), difficulty,
			hp_scalars and in_greater_rift())


## The difficulty's scale of a monster cool-down (`which`: initial_cooldown_scale,
## attack_cooldown_scale, closing_cooldown_scale; the server globals' difficulty params row), 1.0 when
## missing or not positive.
func _cooldown_scale(which: String) -> float:
	var params := _tuning_params()
	var v := float(params.get(which, 1.0))
	return v if v > 0.0 else 1.0


## A monster's attack timing, read once per actor: its .mon modifiers 83 to 88 in seconds
## (InitialCooldownMin, InitialCooldownDelta, Attack_Cooldown_Min, Attack_Cooldown_Delta,
## Closing_Cooldown_Min, Closing_Cooldown_Delta), its actor's Server-Side Turning Speed and its
## actor's cylinder radius (its own units).
var monster_times := {}
func _monster_times(piece: Node3D) -> PackedFloat32Array:
	var actor := String(piece.get_meta("actor", ""))
	if not monster_times.has(actor):
		var out := PackedFloat32Array([0, 0, 0, 0, 0, 0, 0, 0])
		var g := _native_game()
		var info: Dictionary = g.call("actor_info", actor) if g != null and not actor.is_empty() and bool(g.call("has", actor)) else {}
		var mon := String(info.get("monster", ""))
		var m: Dictionary = g.call("monster_info", mon) if not mon.is_empty() and g.call("has", mon) else {}
		var mods: PackedFloat32Array = m.get("modifiers", PackedFloat32Array())
		for k in 6:
			if mods.size() > 83 + k:
				out[k] = maxf(mods[83 + k], 0.0) / 60.0
		out[6] = float((info.get("tags", {}) as Dictionary).get(TAG_SERVER_TURNING_SPEED, 0.0))
		out[7] = float(info.get("cylinder_radius", 0.0))
		monster_times[actor] = out
	return monster_times[actor]


## How a monster uses a power (brains.gd power_spec), its formulas at the monster level.
func _power_spec(power: String) -> Dictionary:
	var g := _native_game()
	if g == null:
		return {"radius": 0.0, "warmup": true, "offensive": false, "closing": false}
	return BrainsLib.power_spec(g, power, monster_level())


## How near a monster comes to use a power: its Attack Radius (0x50850) + its own radius + the hero's
## − 0.5, never below 0 (the two cylinders' distance; the hero's radius BODY_RADIUS, ours). A power
## with no Attack Radius: MONSTER_REACH times its size, RANGED_REACH for a shot (ours).
func _monster_reach(piece: Node3D, power: String, shot: bool) -> float:
	var radius := float(_power_spec(power)["radius"])
	var s := piece.basis.x.length()
	if radius <= 0.0:
		return RANGED_REACH if shot else MONSTER_REACH * maxf(1.0, s)
	return maxf(radius + _monster_times(piece)[7] * s + BODY_RADIUS - 0.5, 0.0)


## After a monster used its power its brain chooses again at once; a boss (.mon flag 5) may keep
## using it. A monster with no brain takes a skill again.
func _cast_done(w: Dictionary, piece: Node3D) -> void:
	if (w.get("brain_slots", []) as Array).is_empty():
		w.erase("skill_taken")  # a brainless monster takes a skill again (_step_skills)
		return
	brains.call("started", w, _now())  # the entry's cool-down from its use
	_foe(piece)
	var spec: Array = monster_specs.get(String(piece.get_meta("actor", "")), [])
	if spec.size() > 4 and (int(spec[4]) & ElitesLib.FLAG_BOSS) != 0:
		return
	w["think"] = 0.0
func _step_hunter(w: Dictionary, piece: Node3D, player: AnimationPlayer, delta: float) -> void:
	var s: float = w["scale"]
	var to_hero := walker.position - piece.position
	var power := String(w.get("power", ""))
	var shot := String(w.get("act", "")) == "ranged"
	var reach := _monster_reach(piece, power, shot)
	var times := _monster_times(piece)
	var now := _now()
	if Vector2(to_hero.x, to_hero.y).length() <= reach:
		if not (w["path"] as PackedVector3Array).is_empty():
			w["path"] = PackedVector3Array()
			player.play(&"idle", BLEND_TIME)
		_turn_to(piece, atan2(to_hero.y, to_hero.x))
		var spec := _power_spec(power)
		if w.get("closed_in", false):
			w["closed_in"] = false
			if spec["warmup"]:
				w["warm_until"] = now + (times[0] + randf() * times[1]) * _cooldown_scale("initial_cooldown_scale") \
						/ _monster_attack_speed(piece)
		if now < float(w.get("warm_until", -INF)) or now < float(w.get("power_ready", -INF)):
			return  # warming up, or cooling: it stands turned to the hero
		if times[6] != 0.0 and absf(angle_difference(atan2(piece.basis.x.y, piece.basis.x.x),
				atan2(to_hero.y, to_hero.x))) > FACE_BEFORE_ATTACK:
			return
		if spec["offensive"] or power.is_empty():  # (the plain attack taken as offensive: ours)
			w["power_ready"] = now + (times[2] + randf() * times[3]) * _cooldown_scale("attack_cooldown_scale") \
					/ _monster_attack_speed(piece)
		if spec["closing"]:
			w["closing_due"] = true
		var g := _native_game()
		var length := _power_act(g, piece, power, TAG_ATTACK) if g != null else -1.0
		if length > 0.0:
			if shot:
				get_tree().create_timer(_contact_of(piece, length)).timeout.connect(_monster_shot.bind(piece, power, reach))
			else:
				get_tree().create_timer(_contact_of(piece, length)).timeout.connect(_monster_lands.bind(piece, reach, power))
		_cast_done(w, piece)
		return
	if w.get("closing_due", false):
		w["closing_due"] = false
		w["closing_until"] = now + (times[4] + randf() * times[5]) * _cooldown_scale("closing_cooldown_scale")
	if now < float(w.get("closing_until", -INF)):
		if not (w["path"] as PackedVector3Array).is_empty():
			w["path"] = PackedVector3Array()
			player.play(&"idle", BLEND_TIME)
		_turn_to(piece, atan2(to_hero.y, to_hero.x))
		return
	w["closed_in"] = true
	w["repath"] = float(w.get("repath", 0.0)) - delta
	var path: PackedVector3Array = w["path"]
	if w["repath"] <= 0.0:
		w["repath"] = 0.5
		path = walk_map.find_path(piece.position, walker.position)
		if path.size() > 0:
			path.remove_at(0)
		w["path"] = path
		if path.is_empty():
			return
		if player.current_animation != &"walk":
			player.play(&"walk", BLEND_TIME)
	_advance(w, piece, player, _move_speed(player, WANDER_SPEED) * s * CHASE * delta)


## A treasure goblin (a brain that throws a portal out): it never fights; hit, it spills gold
## (SPILL_GOLD, at most every SPILL_EVERY seconds); after ESCAPE_AFTER seconds hunted it opens its
## portal (treasureGoblin_Portal_Open) a few steps on, runs in and is gone, the portal closing behind
## it (treasureGoblin_portal_closing), with the game's goblin sounds. Times, amounts and the way it
## goes are ours (its brain's portal conditions are not read).
const ESCAPE_AFTER := 15.0
const SPILL_EVERY := 0.6
const SPILL_GOLD := Vector2i(8, 30)
const GOBLIN_PORTAL_AHEAD := 9.0
const GOBLIN := "Sound\\Monster_TreasureGoblin_"
func _spill_gold(g: Object, piece: Node3D) -> void:
	if not piece.get_meta("escapes", false) or _now() < float(piece.get_meta("spilled_at", -INF)) + SPILL_EVERY:
		return
	piece.set_meta("spilled_at", _now())
	_drop(g, {"gold": randi_range(SPILL_GOLD.x, SPILL_GOLD.y)}, piece.position)
	if sfx != null:
		sfx.call("play_at", GOBLIN + "BackPack_Foley.snd", piece.global_position)


## The cry of an alert power (TreasureGoblin_PlayAlertSound: Monster_TreasureGoblin_Alert), by its name.
func _alert(piece: Node3D, power: String) -> void:
	var who := power.get_file().get_basename().get_slice("_PlayAlertSound", 0)
	if sfx != null and not who.is_empty():
		sfx.call("play_at", "Sound\\Monster_%s_Alert.snd" % who, piece.global_position)


func _escape(w: Dictionary, piece: Node3D, player: AnimationPlayer, delta: float) -> void:
	if not w.has("portal"):
		var away := Vector2(piece.position.x - walker.position.x, piece.position.y - walker.position.y).normalized()
		var key: Vector2i = walk_map.nearest_walkable(piece.position + Vector3(away.x, away.y, 0) * GOBLIN_PORTAL_AHEAD, 8)
		var spot: Vector3 = walk_map.centre_of(key) if walk_map.heights.has(key) else piece.position
		w["portal"] = effect_at("Actor\\treasureGoblin_Portal_Open.acr", spot, atan2(away.y, away.x))
		w["portal_at"] = spot
		if sfx != null:
			sfx.call("play_at", GOBLIN + "Portal_Whooshes.snd", walker.get_parent().to_global(spot))
		var path := walk_map.find_path(piece.position, spot)
		if path.size() > 1:
			path.remove_at(0)
		w["path"] = path
		player.play(&"walk", BLEND_TIME)
	var at: Vector3 = w["portal_at"]
	if Vector2(at.x - piece.position.x, at.y - piece.position.y).length() > 2.5 and not (w["path"] as PackedVector3Array).is_empty():
		_advance(w, piece, player, _move_speed(player, WANDER_SPEED) * float(w["scale"]) * CHASE * delta)
		return
	# in: gone, the portal closing behind it
	if sfx != null:
		sfx.call("play_at", GOBLIN + "Portal_Used_Vocal.snd", piece.global_position)
		sfx.call("play_at", GOBLIN + "Portal_Closed.snd", piece.global_position)
	var open: Variant = w.get("portal")
	if open is Node3D and is_instance_valid(open):
		(open as Node3D).queue_free()
	var closing := effect_at("Actor\\treasureGoblin_portal_closing.acr", at)
	if closing != null:
		get_tree().create_timer(2.5).timeout.connect(closing.queue_free)
	piece.visible = false
	piece.set_meta("ai_off", true)
	wanderers.erase(w)
	world_actors.erase(piece)
	_status("%s: escaped" % _creature_name(piece))


## A monster power's looks, from its tags (d3sno's names): Projectile Actor (0x40100), Explosion Actor
## (0x40101), Ground Impact Actor (0x40102), Target Impact Particle (0x40105), read once per power. How
## they are used (the projectile flies straight at PROJECTILE_SPEED, the rest at the hero hit) is ours.
const POWER_LOOKS := {0x40100: ["projectile", 1, "Actor\\%s.acr"], 0x40101: ["explosion", 1, "Actor\\%s.acr"],
		0x40102: ["ground", 1, "Actor\\%s.acr"], 0x40105: ["impact", 27, "Particle\\%s.prt"]}
const PROJECTILE_SPEED := 60.0  # game units per second (ours)
const PROJECTILE_HEIGHT := 4.0  # above the feet it leaves from and flies at (ours)
var power_looks := {}
func _power_looks(power: String) -> Dictionary:
	if power_looks.has(power):
		return power_looks[power]
	var out := {}
	var g := _native_game()
	if g != null and not power.is_empty() and g.call("has", power):
		var maps: Dictionary = (g.call("power_info", power) as Dictionary).get("maps", {})
		for records: Array in maps.values():
			for r: Dictionary in records:
				var look: Array = POWER_LOOKS.get(int(r["tag"]), [])
				if look.is_empty() or out.has(look[0]) or not (r["value"] is int) or int(r["value"]) < 0:
					continue
				var name := String(g.call("sno_name", look[1], int(r["value"])))
				if not name.is_empty() and g.call("has", look[2] % name):
					out[look[0]] = look[2] % name
	power_looks[power] = out
	return out


## A power's effect shown a moment at `at` (freed after `linger` seconds).
func _power_effect(file: String, at: Vector3, yaw := 0.0, linger := 2.0) -> void:
	var node := effect_at(file, at, yaw)
	if node != null:
		get_tree().create_timer(linger).timeout.connect(func() -> void:
			if is_instance_valid(node):
				node.queue_free())


## A shooting foe's shot at its contact moment: its power's projectile flies to where the hero stands
## and the shot lands when it gets there (at once when the power has none); a wall on the way
## (walk_map.missile_reach) stops it there, the hero unhurt.
func _monster_shot(piece: Node3D, power: String, reach := RANGED_REACH) -> void:
	if hero_dead or not is_instance_valid(piece) or piece.get_meta("dead", false) or walker == null:
		return
	var looks := _power_looks(power)
	var from := piece.position + Vector3(0, 0, PROJECTILE_HEIGHT)
	var to := walker.position + Vector3(0, 0, PROJECTILE_HEIGHT)
	var walled := false
	if walk_map != null:
		var clear: float = walk_map.missile_reach(from, to)
		var whole := Vector2(to.x - from.x, to.y - from.y).length()
		if clear < whole - walk_map.square:
			to = from.lerp(to, clear / whole)
			walled = true
	var node: Node3D = effect_at(String(looks["projectile"]), from, atan2(to.y - from.y, to.x - from.x)) \
			if looks.has("projectile") else null
	if walled:
		var stop := func() -> void:
			if node != null and is_instance_valid(node):
				node.queue_free()
			for kind: String in ["explosion", "ground"]:
				if looks.has(kind):
					_power_effect(String(looks[kind]), to)
		if node == null:
			stop.call()
			return
		var hit_wall := create_tween()
		hit_wall.tween_property(node, "position", to, clampf(from.distance_to(to) / PROJECTILE_SPEED, 0.05, 2.0))
		hit_wall.tween_callback(stop)
		return
	if node == null:
		_monster_lands(piece, reach, power)
		return
	var fly := create_tween()
	fly.tween_property(node, "position", to, clampf(from.distance_to(to) / PROJECTILE_SPEED, 0.1, 2.0))
	fly.tween_callback(func() -> void:
		node.queue_free()
		_monster_lands(piece, reach, power, true))


## A foe's attack at its contact moment: the hero, still in reach and alive, loses life; its power's
## impact shows on the hero (and a projectile's explosion where it struck).
func _monster_lands(target: Variant, reach: float, power := "", shot := false) -> void:
	# untyped: the timer may fire after the world was built again and the monster freed
	if hero_dead or not is_instance_valid(target) or walker == null:
		return
	var piece: Node3D = target
	if piece.get_meta("dead", false):
		return
	var d := walker.position - piece.position
	var looks := _power_looks(power)
	if shot:
		for kind: String in ["explosion", "ground"]:
			if looks.has(kind):
				_power_effect(String(looks[kind]), walker.position)
	if Vector2(d.x, d.y).length() > reach * 1.3:
		return
	var gear := gear_stats()
	# dodge first: a dodged blow does nothing, but the hero's thorns still answer it
	var dodge := 1.0 - (1.0 - float(gear.get("dodge_chance", 0.0))) \
			* (1.0 - float(gear.get("dodge_ranged" if shot else "dodge_melee", 0.0)))
	dodge = minf(1.0, dodge + float(gear.get("dodge_additive", 0.0)))
	if dodge > 0.0 and randf() < dodge:
		float_number(walker, FLOAT_DODGE)
		_thorns(piece, 0.0, gear)
		return
	if looks.has("impact"):
		_power_effect(String(looks["impact"]), walker.position + Vector3(0, 0, PROJECTILE_HEIGHT * 0.5))
	if effect_groups != null and not power.is_empty():  # the power's contact groups and harmful buffs on the hero
		effect_groups.call("hero_contact", power, walker)
	# the game's order: each kind of the blow taken down by the hero's resistance to it; then the melee
	# or ranged reduction (by the blow's delivery), the elites' reduction, the armour, the absorbs and
	# the class's reduction, each multiplied (no caps); then a block takes a flat amount off
	var level := monster_level()
	var blow := monster_blow(piece)
	var total := 0.0
	var kind := "physical"
	for k: String in blow:
		var part := float(blow[k]) * (1.0 - _resist_reduction(k, level))
		if k == "physical":
			part *= 1.0 - float(gear.get("absorb_physical", 0.0))
		total += part
		if float(blow[k]) > float(blow.get(kind, 0.0)):
			kind = k
	total *= _monster_damage_scalar() * float(piece.get_meta("damage_scale", 1.0)) * _taken()  # (an Avenger's)
	total *= 1.0 - float(gear.get("ranged_reduction" if shot else "melee_reduction", 0.0))
	if not _rank(piece).is_empty():
		total *= 1.0 - float(gear.get("elite_reduction", 0.0))
	total *= (1.0 - _armour_reduction(level)) * (1.0 - float(gear.get("absorb_all", 0.0))) \
			* (1.0 - float(hero_stats.get("class_reduction", 0.0)))
	var block := minf(1.0, minf(1.0, float(gear.get("block_chance", 0.0))) + float(gear.get("block_uncapped", 0.0)))
	if block > 0.0 and randf() < block:
		float_number(walker, FLOAT_BLOCK)
		total = maxf(0.0, total - (float(gear.get("block_min", 0.0)) + randf() * float(gear.get("block_delta", 0.0)))
				* (1.0 + float(gear.get("block_percent", 0.0))))
	_hero_loses(total, kind, piece)
	_thorns(piece, total, gear)
	if sfx != null:
		sfx.call("play_hit", "blunt", walker.global_position)
	piece.set_meta("hit_someone_at", _now())  # (its brain's condition 10)
	if hero_dead:
		return
	elif affix_powers != null:
		affix_powers.call("landed", piece)  # Knockback, Nightmarish


## Life lost to something other than a blow (an elite's affix: a pool, a burst, a beam): the
## difficulty's damage and the hero's armour count as for a blow.
func _taken() -> float:
	return shrines.call("taken") if shrines != null else 1.0  # a Blessed shrine's buff


func hurt_hero(damage: float, kind := "physical") -> void:
	if hero_dead or walker == null or hero_is_ghost():
		return
	if kind == "cold" and not bool(_gem("control_immune", [], false)):
		hero_chill_until = _now() + global_value("chill_duration_player", 0.0)
	_combat_wear()  # damage taken: the timed wear of every worn item
	_hero_loses(damage * _monster_damage_scalar() * (1.0 - _armour_reduction(monster_level()))
			* (1.0 - _resist_reduction(kind, monster_level())) * _taken()
			* (1.0 - float(hero_stats.get("class_reduction", 0.0))), kind, null)


## Life lost to a blow, `amount` after armour and resistances, of `kind`, from the foe `by` (or null):
## the legendary gems' share of it first (legendary_gems.gd incoming: a dodge, a shield, a stagger).
func _hero_loses(amount: float, kind: String, by: Variant) -> void:
	if dev_god:
		return
	last_hurt = _now()
	last_hurt_kind = kind
	amount *= 1.0 - minf(float(power_totals().get("taken", 0.0)), 0.75)  # a power: all damage taken down
	drain_life(float(_gem("incoming", [amount, kind, by], amount)), FLOAT_TAKEN)
	if power_scripts != null:  # the script buffs' OnGetHitEffect
		power_scripts.call("hero_hit", amount, by)


## The hero's thorns answering a monster's blow (dodged too): its share of the damage just taken plus
## its fixed thorns, raised by a quarter of the primary attribute's hundredths (the globals' thorns
## primary stat multiplier, 0.25 by default). Never blocked, dodged or flinched at.
const THORNS_PRIMARY := 0.25


func _thorns(foe: Node3D, taken: float, gear: Dictionary) -> void:
	var amount := float(gear.get("thorns_percent", 0.0)) * taken + float(gear.get("thorns", 0.0))
	if amount <= 0.0 or not is_instance_valid(foe) or foe.get_meta("dead", false):
		return
	var primary := float(hero_stats.get(String(hero_stats.get("primary", "strength")), 0))
	hurt_foe(foe, amount * (1.0 + primary / 100.0 * THORNS_PRIMARY), true, "thorns", true)


## Life lost with nothing in between (a staggered blow's later part), shown as floating type `what`
## (a stagger's parts as damage over time taken, summed).
func drain_life(amount: float, what := FLOAT_DOT_TAKEN) -> void:
	if hero_dead or amount <= 0.0:
		return
	float_number(walker, what, amount)
	life -= amount
	if life <= 0.0 and hero_cannot_die_until > _now():
		life = 1.0  # a power's Cannot Die During (the evade roll)
	if life <= 0.0:
		_hero_dies()


## Life gained (a globe, a potion, regeneration, life on hit, a gem's): times the gems' healing factor.
## Its floating number counts the life actually gained (ours: none at full life).
func heal_hero(amount: float) -> void:
	if hero_dead or amount <= 0.0:
		return
	var before := life
	life = minf(life_max, life + amount * float(_gem("heal_factor", [], 1.0)))
	if life > before:
		float_number(walker, FLOAT_HEAL, life - before)


## Floating combat text: a number (or a callout word) over an actor for each blow, heal, dodge or
## block, as the game shows its floating numbers: the type's particle system (the global Damage
## Numbers systems, Particle\g_damageNumbers_*.prt) started at the actor's aura hardpoint, the text
## drawn where the system's one particle is, at its scale, alpha and colour, until it dies. Those
## systems have no texture (text only): their curves (D3Game.particle_info) are played here for the
## one particle as d3_particles.cpp moves one (cartesian position, velocity and acceleration, the
## cylinder's radial velocity along a level way drawn at birth), on a Label3D from a pool (ours: at
## most FLOAT_MOST at once, the oldest reused past it; none made while hits keep coming).
const FLOAT_DONE := 0          # damage done
const FLOAT_DOT_DONE := 1      # damage over time done (a bleed's ticks)
const FLOAT_CRIT_DONE := 2     # a critical hit done
const FLOAT_TAKEN := 3         # damage taken
const FLOAT_DOT_TAKEN := 4     # damage over time taken
const FLOAT_CRIT_TAKEN := 5    # a critical hit taken
const FLOAT_DODGE := 6
const FLOAT_BLOCK := 8
const FLOAT_HEAL := 10         # "+N"
const FLOAT_IMMUNE := 27
## Each type's system (g_damageNumbers_<name>.prt); the callout words' system is not read (ours: done's).
const FLOAT_SYSTEMS := {0: "done", 1: "done", 2: "crit_done", 3: "taken", 4: "taken", 5: "crit_taken", 10: "heal"}
const FLOAT_WORD_SYSTEM := "done"
const FLOAT_VERY_LARGE := "veryLarge"
## The words of types 6-9 and 11-28: their labels in the Callouts string list.
const FLOAT_CALLOUTS := {6: "Dodge", 7: "Dodged", 8: "Block", 9: "Parry", 11: "Absorb", 12: "Root", 13: "Stun",
		14: "Blind", 15: "Frozen", 16: "Fear", 17: "Charm", 18: "Taunt", 19: "Snare", 20: "AttackSpeedSlow",
		21: "BrokeFreeze", 22: "BrokeBlind", 23: "BrokeStun", 24: "BrokeRoot", 25: "BrokeSnare", 26: "BrokeFear",
		27: "Immune", 28: "CrushingBlow"}
## Aggregated for FLOAT_WINDOW (30 ticks): these summed per actor and type, shown once at the end ...
const FLOAT_SUMMED := [1, 4, 10]
## ... these shown once, a second one in the window dropped.
const FLOAT_ONCE := [11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 27, 28]
const FLOAT_WINDOW := 0.5
const FLOAT_HEAL_RESET := 2.0  # a heal's fraction kept this long (120 ticks), shown once whole
## A "very large" hit (types 0-2): over FLOAT_LARGE_OVER and FLOAT_LARGE_SHARE times the record of the
## largest, which decays by FLOAT_LARGE_DECAY a whole second since the last hit and resets to 0 after
## FLOAT_LARGE_RESET seconds without a new record; the next FLOAT_LARGE_QUIET numbers after a reset never are.
const FLOAT_LARGE_OVER := 10000.0
const FLOAT_LARGE_SHARE := 1.1
const FLOAT_LARGE_DECAY := 0.97
const FLOAT_LARGE_RESET := 10.0
const FLOAT_LARGE_QUIET := 10
## The options (menus.gd, Gameplay) and their defaults as the game's preference table has them.
const FLOAT_OPTIONS := {"damage_numbers": false, "crit_numbers": true, "heal_numbers": false,
		"defensive_numbers": true, "long_numbers": false}
## The short forms: [unit, label in the General string list, its form if the list lacks it].
const FLOAT_SHORT := [[1e3, "StatAbbr", "{s1}K"], [1e6, "StatAbbrMillions", "{s1}M"],
		[1e9, "StatAbbrBillions", "{s1}B"], [1e12, "StatAbbrTrillions", "{s1}T"]]
const AURA_HARDPOINT := 1373158976  # hp_aura's name hash: where the numbers' systems start
const FLOAT_NO_AURA := 8.0     # an actor without it: this high over its feet (ours)
const FLOAT_MOST := 40         # numbers shown at once (ours)
const FLOAT_FONT_SIZE := 30    # in the label's pixels (ours; the game's font for them was not found)
const FLOAT_PIXEL := 0.0009    # the label's pixel size at particle scale 1 (ours)
var float_options := {}        # option -> on, read once (cleared when one changes)
var float_live: Array = []     # the numbers shown: {label, piece, curves, age, life, r, across, anchor, move, gained}
var float_pool: Array = []     # their hidden labels, to reuse
var float_holder: Node3D = null  # their labels' parent, in the world (game space)
var float_pending := {}        # "actor id|type" -> [piece, type, amount, until] (FLOAT_SUMMED)
var float_seen := {}           # "actor id|type" -> until (FLOAT_ONCE)
var float_heal_parts := {}     # actor id -> [fraction of a heal not shown, when]
var float_record := 0.0
var float_record_at := 0.0
var float_last_hit := 0.0
var float_quiet := FLOAT_LARGE_QUIET  # (ours: the start counted as a reset)
var float_lists := {}          # "list|locale" -> the string list
var float_font: Font = null
var float_font_read := false


## Whether the options show floating type `what`.
func _float_option(what: int) -> bool:
	if float_options.is_empty():
		for k: String in FLOAT_OPTIONS:
			float_options[k] = bool(_setting(k, FLOAT_OPTIONS[k]))
	var key := ""
	if what in [0, 1, 3, 4]:
		key = "damage_numbers"
	elif what in [2, 5, 28]:
		key = "crit_numbers"
	elif what == FLOAT_HEAL:
		key = "heal_numbers"
	elif what >= 6 and what <= 27:
		key = "defensive_numbers"
	return key.is_empty() or bool(float_options.get(key, false))


## Shows floating type `what` over `piece` (the hero: walker): `amount` (types 0-5 below 1 dropped), or
## its callout word. Nothing for an actor not shown.
func float_number(piece: Node3D, what: int, amount := 0.0) -> void:
	if piece == null or not is_instance_valid(piece) or not piece.is_inside_tree() or not piece.is_visible_in_tree():
		return
	if not _float_option(what):
		return
	var key := "%d|%d" % [piece.get_instance_id(), what]
	var now := _now()
	if what in FLOAT_SUMMED:
		if float_pending.has(key):
			var p: Array = float_pending[key]
			p[2] = float(p[2]) + amount
		else:
			float_pending[key] = [piece, what, amount, now + FLOAT_WINDOW]
		return
	if what <= FLOAT_CRIT_TAKEN and amount < 1.0:
		return
	if what in FLOAT_ONCE:
		if now < float(float_seen.get(key, 0.0)):
			return
		float_seen[key] = now + FLOAT_WINDOW
	_float_show(piece, what, amount)


## A heal's whole part, its fraction kept for the actor's next (FLOAT_HEAL_RESET).
func _float_heal_whole(piece: Node3D, amount: float) -> float:
	var id := piece.get_instance_id()
	var now := _now()
	var part: Array = float_heal_parts.get(id, [0.0, -INF])
	var sum := amount + (float(part[0]) if now - float(part[1]) < FLOAT_HEAL_RESET else 0.0)
	var whole := floorf(sum)
	float_heal_parts[id] = [sum - whole, now]
	return whole


## Whether a number of types 0-2 is "very large" (the record kept as FLOAT_LARGE_* says).
func _float_very_large(amount: float) -> bool:
	var now := _now()
	if float_record > 0.0:
		if now - float_record_at >= FLOAT_LARGE_RESET:
			float_record = 0.0
			float_quiet = FLOAT_LARGE_QUIET
		else:
			float_record *= pow(FLOAT_LARGE_DECAY, floorf(now - float_last_hit))
	float_last_hit = now
	var large := float_quiet <= 0 and amount > FLOAT_LARGE_OVER and amount > float_record * FLOAT_LARGE_SHARE
	if float_quiet > 0:
		float_quiet -= 1
	if amount > float_record:
		float_record = amount
		float_record_at = now
	return large


## A string list of the game in the chosen language (else enUS), by label hash; {} when absent.
func _float_list(g: Object, list: String) -> Dictionary:
	var key := list + "|" + name_locale
	if not float_lists.has(key):
		float_lists[key] = {}
		for loc: String in [name_locale, "enUS"]:
			var path := "StringList" + char(92) + list + ".stl|" + loc
			if bool(g.call("has", path)):
				float_lists[key] = g.call("string_list", path)
				break
	return float_lists[key]


## An amount as the game writes it: short (the General list's StatAbbr forms) unless the long
## numbers are chosen, then whole with its thousands grouped (ours: by commas).
func _float_text(g: Object, amount: float) -> String:
	var n := floorf(amount)
	if bool(float_options.get("long_numbers", false)):
		var digits := "%d" % int(n)
		var out := ""
		while digits.length() > 3:
			out = "," + digits.right(3) + out
			digits = digits.left(-3)
		return digits + out
	if n <= 10000.0:
		return "%d" % int(n)
	var i := 0  # thousands from 10 000, millions from 10^7, billions from 10^10, trillions from 10^13
	while i < FLOAT_SHORT.size() - 1 and n >= float(FLOAT_SHORT[i + 1][0]) * 10.0:
		i += 1
	var unit := float(FLOAT_SHORT[i][0])
	var shown := ""
	if n <= unit * 100.0:  # one decimal (ours: cut, not rounded), else whole units
		shown = "%.1f" % (floorf(n / unit * 10.0) / 10.0)
	else:
		shown = "%d" % int(floorf(n / unit))
	var form := String(_float_list(g, "General").get(int(g.call("hash33", String(FLOAT_SHORT[i][1]))),
			FLOAT_SHORT[i][2]))
	return form.replace("{s1}", shown)


## Where an actor's numbers start, in the world's space: its aura hardpoint (FLOAT_NO_AURA over its
## feet when its appearance has none).
func _float_anchor(piece: Node3D) -> Vector3:
	var app := String(hero_info.get("appearance", "")) if piece == walker else String(piece.get_meta("app", ""))
	var local := Vector3(0, 0, FLOAT_NO_AURA)
	var g := _native_game()
	if not app.is_empty() and (app_hardpoints.has(app) or (g != null and bool(g.call("has", app)))):
		var at := _hardpoint_position(g, app, AURA_HARDPOINT)
		if (app_hardpoints[app] as Dictionary).has(AURA_HARDPOINT):
			local = at
	var world: Node3D = null
	if float_holder != null and is_instance_valid(float_holder):
		world = float_holder.get_parent() as Node3D
	return world.to_local(piece.to_global(local)) if world != null else piece.global_position + local


## One number shown: its system's curves played on a label (FLOAT_MOST at most, the oldest reused).
func _float_show(piece: Node3D, what: int, amount: float) -> void:
	var g := _native_game()
	if g == null or walker == null or not is_instance_valid(walker) or walker.get_parent() == null:
		return
	var system: String = FLOAT_SYSTEMS.get(what, FLOAT_WORD_SYSTEM)
	var text := ""
	if FLOAT_CALLOUTS.has(what):
		text = String(_float_list(g, "Callouts").get(int(g.call("hash33", String(FLOAT_CALLOUTS[what]))), "")).strip_edges()
	else:
		if what <= FLOAT_CRIT_DONE and _float_very_large(amount):
			system = FLOAT_VERY_LARGE
		text = ("+" if what == FLOAT_HEAL else "") + _float_text(g, amount)
	var curves := _float_curves(g, system)
	if curves.is_empty() and system == FLOAT_VERY_LARGE:  # a build without it (PS3): the type's own
		curves = _float_curves(g, String(FLOAT_SYSTEMS.get(what, FLOAT_WORD_SYSTEM)))
	if text.is_empty() or curves.is_empty():
		return
	if float_holder == null or not is_instance_valid(float_holder) or float_holder.get_parent() != walker.get_parent():
		if float_holder != null and is_instance_valid(float_holder):
			float_holder.queue_free()
		float_holder = Node3D.new()  # (a world built again: the old one went with it)
		float_holder.name = "FloatingNumbers"
		walker.get_parent().add_child(float_holder)
		float_live.clear()
		float_pool.clear()
	var label: Label3D = null
	if not float_pool.is_empty():
		label = float_pool.pop_back()
	elif float_holder.get_child_count() >= FLOAT_MOST and not float_live.is_empty():
		var oldest: Dictionary = float_live.pop_front()
		label = oldest["label"]
	else:
		label = Label3D.new()
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		label.fixed_size = true
		label.font_size = FLOAT_FONT_SIZE
		label.outline_size = 8
		if not float_font_read and journal != null:  # the game's SansSerif, as the names on the ground (ours)
			float_font_read = true
			var font: Variant = journal.get("fonts").call("font", g, "SansSerif", float(FLOAT_FONT_SIZE))
			if font is Font:
				float_font = font
		if float_font != null:
			label.font = float_font
		float_holder.add_child(label)
	label.text = text
	label.visible = true
	var way := randf() * TAU
	var n := {"label": label, "piece": piece, "curves": curves, "age": 0.0,
			"life": maxf(float(ParticleSystem.sample(curves.get("particle_duration"), 0.0, randf(), 1.0)), 0.05),
			"r": [randf(), randf(), randf(), randf(), randf()], "across": Vector3(cos(way), sin(way), 0.0),
			"anchor": _float_anchor(piece), "move": Vector3.ZERO, "gained": Vector3.ZERO}
	float_live.append(n)
	_float_place(n, 0.0)


## A numbers' system's curves (D3Game.particle_info), read once; {} when the build lacks it.
func _float_curves(g: Object, system: String) -> Dictionary:
	var file := "Particle" + char(92) + "g_damageNumbers_" + system + ".prt"
	if not particle_infos.has(file):
		particle_infos[file] = g.call("particle_info", file) if bool(g.call("has", file)) else {}
	return (particle_infos[file] as Dictionary).get("curves", {})


static func _float_vec(v: Variant) -> Vector3:
	return v if v is Vector3 else Vector3.ZERO


## A number's particle `dt` seconds on: moved as d3_particles.cpp moves one, scaled, faded, coloured.
func _float_place(n: Dictionary, dt: float) -> void:
	var curves: Dictionary = n["curves"]
	var u := clampf(float(n["age"]) / float(n["life"]), 0.0, 1.0)
	var r: Array = n["r"]
	var piece: Variant = n["piece"]
	if is_instance_valid(piece) and (piece as Node3D).is_inside_tree():  # its system on the hardpoint, as it moves
		n["anchor"] = _float_anchor(piece)
	var anchor: Vector3 = n["anchor"]
	var across: Vector3 = n["across"]
	var gained: Vector3 = n["gained"]  # what the acceleration added to its velocity
	var velocity := gained + _float_vec(ParticleSystem.sample(curves.get("motion_cartesian_vel"), u, float(r[1]), Vector3.ZERO))
	n["gained"] = gained + _float_vec(ParticleSystem.sample(curves.get("motion_cartesian_acc"), u, float(r[2]), Vector3.ZERO)) * dt
	var radial := float(ParticleSystem.sample(curves.get("motion_cylinder_radial_vel"), u, float(r[3]), 0.0))
	var move: Vector3 = n["move"]
	move += (velocity + across * radial) * dt
	n["move"] = move
	var start := _float_vec(ParticleSystem.sample(curves.get("motion_cartesian_pos"), u, float(r[0]), Vector3.ZERO))
	var label: Label3D = n["label"]
	label.position = anchor + start + move
	label.pixel_size = FLOAT_PIXEL * maxf(float(ParticleSystem.sample(curves.get("particle_scale"), u, 0.5, 1.0)), 0.0)
	var c: Variant = ParticleSystem.sample(curves.get("particle_color"), u, float(r[4]), Color.WHITE)
	var colour: Color = c if c is Color else Color.WHITE
	colour.a *= clampf(float(ParticleSystem.sample(curves.get("particle_alpha"), u, 0.5, 1.0)), 0.0, 1.0)
	label.modulate = colour
	label.outline_modulate = Color(0, 0, 0, colour.a)


## Each frame: the summed numbers whose window ended shown, the shown ones moved, the dead hidden for reuse.
func _float_tick(delta: float) -> void:
	if not float_pending.is_empty():
		var now := _now()
		for key: String in float_pending.keys():
			var p: Array = float_pending[key]
			if now < float(p[3]):
				continue
			float_pending.erase(key)
			var piece: Variant = p[0]
			if not is_instance_valid(piece) or not (piece as Node3D).is_inside_tree():
				continue
			var amount := float(p[2])
			if int(p[1]) == FLOAT_HEAL:
				amount = _float_heal_whole(piece, amount)
			if amount >= 1.0:
				_float_show(piece, int(p[1]), amount)
	if float_seen.size() > 64:
		var now := _now()
		for key: String in float_seen.keys():
			if now >= float(float_seen[key]):
				float_seen.erase(key)
	if float_live.is_empty():
		return
	if float_holder == null or not is_instance_valid(float_holder):  # gone with its world
		float_live.clear()
		float_pool.clear()
		return
	for i in range(float_live.size() - 1, -1, -1):
		var n: Dictionary = float_live[i]
		n["age"] = float(n["age"]) + delta
		if float(n["age"]) >= float(n["life"]):
			var label: Label3D = n["label"]
			label.visible = false
			float_pool.append(label)
			float_live.remove_at(i)
			continue
		_float_place(n, delta)


## A primary skill (legendary gem 013): the kit's category of its level 1 skill (Bash, Magic Missile, ...).
const TAG_IS_CHANNELLED := 0x502d0  # TAG_POWER_IS_CHANNELLED (d3sno's tags): a channelled skill


func _is_primary(power: String) -> bool:
	var first := {}
	var mine := {}
	for s: Dictionary in hero_powers:
		if first.is_empty() or int(s["unlock_level"]) < int(first["unlock_level"]):
			first = s
		if String(s["power"]) == power:
			mine = s
	return not mine.is_empty() and int(mine["category"]) == int(first["category"])


## Life at 0: the hero plays Death 1 and holds it; nothing it does counts until it stands again. Each
## worn item loses the experience table's DurabilityLossPct (row of the hero's level) of its
## durability. The hero is not raised by itself: the death window offers Revive at Checkpoint and in
## Town after the globals' flPlayerBaseResurrectionDelay (0 in a boss encounter, the hero alone), and
## at the Corpse after flPlayerDelayBeforeCorpseRevival while corpse charges are left (the globals'
## nCorpseResurrectionMaxCharges each game; none in a boss encounter, no other player being alive).
## Without the game's death window (the viewer, no hero) it stands again at its start by itself.
func _hero_dies() -> void:
	life = 0.0
	hero_dead = true
	glory_until = 0.0  # Nephalem Glory goes at death
	skill_buffs.clear()  # the skills' buffs too (removed on death)
	if power_scripts != null:
		power_scripts.call("hero_died")  # the script buffs not kept after death
	if quests != null:
		quests.call("happened", "hero_died", "")  # a quest's failure condition (Player Died)
	var share := _death_wear()
	for it: Dictionary in equipped.values():  # dying costs every worn item its share of durability
		wear_item(it, ceili(durability_max(it) * share))
	walk_path = PackedVector3Array()
	attack_target = null
	use_target = null
	var g := _native_game()
	# the fall of the blow's kind (Death - Cold, - Fire, ...) when the hero has it, else Death 1
	var key := _hero_tagged(g, [DEATH_BY_KIND.get(last_hurt_kind, TAG_DEATH), TAG_DEATH]) if g != null else &""
	hero_fall = key
	if key != &"":
		_play_blended(walker_player, key, ACT_BLEND)
	# in a game the death window's own title says it (DeathMenu.ui, "You have died."), the line is cleared
	var in_boss := _in_boss_fight()
	var after := 0.0 if in_boss else global_value("player_base_resurrection_delay", 5.0)
	if in_greater_rift():  # each death in a greater rift lies longer: by the deaths before it, up to the most
		after += minf(float(rift.get("deaths", 0)) * global_value("tiered_loot_run_death_delay", 5.0),
				global_value("tiered_loot_run_death_delay_max", 30.0))
		rift["deaths"] = int(rift.get("deaths", 0)) + 1  # Tiered_Loot_Run_Death_Count
	_status("the hero has died: it stands again at its start in %d s" % int(after)
			if current_hero.is_empty() else "")
	deaths += 1
	if bool(current_hero.get("hardcore", false)):  # one life: the hero is dead for good
		_hardcore_death()
		return
	death_left = after
	corpse_left = 0.0 if in_boss else global_value("corpse_revival_delay", 5.0)
	_show_death()
	if death_dialog == null or current_hero.is_empty():  # no window to choose in: it stands again by itself
		var this_death := deaths
		get_tree().create_timer(after).timeout.connect(func() -> void:
			if this_death == deaths:
				_hero_respawns())


var deaths := 0                  # counts the deaths: a later one's timer is not an earlier one's
var death_left := 0.0            # seconds until Revive at Checkpoint and in Town can be chosen
var corpse_left := 0.0           # seconds until Revive at Corpse can be chosen
var corpse_charges := 3          # Corpse_Resurrection_Charges: set to the globals' most each game
var death_dialog: Control = null  # the game's death window (DeathMenu.ui)
var _death_wear_table := PackedFloat32Array()  # per hero level from 1: DurabilityLossPct as a share
const EXPERIENCE_DURABILITY_AT := 0x10  # ExperienceLevel DurabilityLossPct (cov_gam_row_fields_switch)


## The share of its durability every worn item loses at the hero's death: the experience table's
## (ExperienceTable.gam) DurabilityLossPct of the hero's level row; a value above 1 read as a percent
## (ours); DEATH_WEAR without the table.
func _death_wear() -> float:
	if _death_wear_table.is_empty():
		var g := _native_game()
		var path := "GameBalance" + char(92) + "ExperienceTable.gam"
		var b: PackedByteArray = g.call("read", path) if g != null and bool(g.call("has", path)) else PackedByteArray()
		if b.size() >= LootLib.EXPERIENCE_SLOT + 8 and b.decode_u32(0) == 0xDEADBEEF:
			var at := b.decode_u32(LootLib.EXPERIENCE_SLOT) + 0x10
			var size := b.decode_u32(LootLib.EXPERIENCE_SLOT + 4)
			if size > 0 and size % LootLib.EXPERIENCE_ROW == 0 and at + size <= b.size():
				for k in size / LootLib.EXPERIENCE_ROW:
					var v := b.decode_float(at + k * LootLib.EXPERIENCE_ROW + EXPERIENCE_DURABILITY_AT)
					_death_wear_table.append(v / 100.0 if v > 1.0 else v)
		if _death_wear_table.is_empty():
			_death_wear_table.append(DEATH_WEAR)
	return clampf(_death_wear_table[clampi(hero_level, 1, _death_wear_table.size()) - 1], 0.0, 1.0)


## Whether the hero is in a running boss encounter's worlds.
func _in_boss_fight() -> bool:
	return not boss_run.is_empty() and _in_boss_worlds(boss_run["e"])


## The game's death window: its title, the seconds left, and the three revives: at Checkpoint and in
## Town once death_left has run out, at the Corpse once corpse_left has and while charges are left.
## Resurrection by another player is left out (one player).
func _show_death() -> void:
	if death_dialog == null:
		death_dialog = UiDialogLib.build("DeathMenu", "", ["button_accept_resurrection", "dueling_ondeath",
				"rest_xp_message_text"])
		if death_dialog == null:
			return
		menus.add_child(death_dialog)
		for pair: Array in [["button_revive_at_checkpoint", "checkpoint"], ["button_revive_at_corpse", "corpse"],
				["button_revive_in_town", "town"]]:
			death_dialog.show_node(String(pair[0]), true)
			var how := String(pair[1])
			death_dialog.on(String(pair[0]), func() -> void:
				if hero_dead and _revive_open(how):
					deaths += 1  # an earlier timer no longer counts
					_hero_respawns(how))
	death_dialog.set_text("message_text", "")
	death_dialog.visible = true
	_death_buttons()


## Whether a revive (checkpoint, corpse, town) can be chosen now.
func _revive_open(how: String) -> bool:
	if how == "corpse":
		return corpse_charges > 0 and corpse_left <= 0.0 and not _in_boss_fight()
	return death_left <= 0.0


## The death window's buttons greyed while their revive cannot be chosen.
func _death_buttons() -> void:
	if death_dialog == null:
		return
	for pair: Array in [["button_revive_at_checkpoint", "checkpoint"], ["button_revive_at_corpse", "corpse"],
			["button_revive_in_town", "town"]]:
		var b: Control = death_dialog.call("node", String(pair[0]))
		if b is BaseButton:
			(b as BaseButton).disabled = not _revive_open(String(pair[1]))


## A Hardcore hero's death: it is saved as dead (player_flags Deceased), the game's Permanent Death
## words show, and after the fall the game goes back to Select Hero, where it is listed Dead.
func _hardcore_death() -> void:
	current_hero["dead"] = true
	_save_hero()
	var title := UiDialogLib.text_of_key("Bnet_HeroCreate:HardCoreHeroWarningTitle2")
	_status(title if not title.is_empty() else "Permanent Death")
	get_tree().create_timer(RESPAWN_AFTER).timeout.connect(func() -> void:
		if not hero_dead:
			return
		var words := "%s: %s" % [String(current_hero.get("name", "")), UiDialogLib.text_of_key("Bnet_HeroSelect:HardcoreDead")]
		menus.leaving.emit()
		menus.call("open_heroes")
		menus.call("notice", words))


## The hero stands again (`how`): "checkpoint" at the last checkpoint of the world shown (_checkpoint_spot;
## out of a boss encounter's world to its save point), "corpse" where it fell (a corpse charge spent),
## "town" at the checkpoint, then at once through a town portal to its act's town (the portal left at
## the checkpoint to come back by).
func _hero_respawns(how := "checkpoint") -> void:
	if death_dialog != null:
		death_dialog.visible = false
	if walker == null or not is_instance_valid(walker):
		return
	if how != "corpse" and _boss_checkpoint():  # out of a boss encounter's world, to the checkpoint
		return
	for w: Dictionary in wanderers:
		w["hunting"] = false
		w.erase("act")
	if how == "corpse":
		corpse_charges = maxi(0, corpse_charges - 1)
		if in_greater_rift() and death_left > 0.0:  # before the wait is over: the clock jumps by the rest,
			rift["added"] = float(rift.get("added", 0.0)) + death_left  # every cooldown shortened as much
			for power: String in skill_ready.keys():
				skill_ready[power] = float(skill_ready[power]) - death_left
			death_left = 0.0
	else:
		walker.position = _checkpoint_spot()
	_move_body(walker)
	life = life_max
	if not resource_spec[3]:  # the gained ones (Fury, Wrath) are kept as they were
		resource = _resource_top()
	hero_dead = false
	_apply_passives(true)  # at the revive the passives start again (their buffs ended at the death)
	var g := _native_game()
	var rise := _hero_tagged(g, [TAG_RESURRECTION]) if g != null else &""
	if rise != &"":  # it rises (Resurrection), then stands
		walker_player.play(rise, 0.0)
		walker_player.queue(&"idle")
	elif hero_fall != &"" and walker_player.has_animation(hero_fall):  # its fall backwards: it gets up (ours)
		walker_player.play_backwards(hero_fall)
		walker_player.queue(&"idle")
	else:
		walker_player.play(&"idle", 0.1)
	_hero_ghost(global_value("player_ghost_duration", 3.0))
	_viewer_status("the hero stands again (%s)" % how)
	if how == "town" and not current_hero.is_empty() and recall.is_empty():
		recall = {"stage": "enter", "wait": 0.0}  # the town portal's move, from the checkpoint (_recall_move)


## Where Revive at Checkpoint puts the hero in the world shown: the save point it last reached here,
## else the last waypoint it reached here, else its start (which of the two was reached last is not
## kept: the save point first, ours).
func _checkpoint_spot() -> Vector3:
	var saved: Dictionary = current_hero.get("save_point", {})
	if String(saved.get("world", "")) == String(current_hero.get("world", "")):
		for sp: Dictionary in save_points:
			if int(sp["number"]) == int(saved.get("number", -1)):
				return sp["position"]
	for i in range(reached_waypoints.size() - 1, -1, -1):
		var area := String(reached_waypoints[i])
		if here_waypoints.has(area):
			return here_waypoints[area]  # on its marker (P2 48)
	return hero_spawn


## For `seconds` after rising the hero is a ghost (the globals' player ghost duration, 3 s): drawn
## faint, foes neither hurt nor notice it; then it is solid again. The look is ours.
func _hero_ghost(seconds: float) -> void:
	if walker == null or seconds <= 0.0:
		return
	hero_ghost_until = _now() + seconds
	_ghost_look(walker, 1.0 - GHOST_SEEN)
	var until := hero_ghost_until
	get_tree().create_timer(seconds).timeout.connect(func() -> void:
		if until == hero_ghost_until and walker != null and is_instance_valid(walker):
			hero_ghost_until = 0.0
			_ghost_look(walker, 0.0))


func hero_is_ghost() -> bool:
	return hero_ghost_until > _now() or hero_hidden()  # the town portal's hiding too


func _ghost_look(node: Node, transparency: float) -> void:
	for n: Node in node.find_children("*", "GeometryInstance3D", true, false):
		(n as GeometryInstance3D).transparency = transparency


## Whether a wandering monster or critter sees the hero: within NOTICE_REACH on the ground and not
## far above or below (another level of the town). The reach and the turning are our own: what the
## game's monsters notice is decided by their AI, which is not read.
const NOTICE_REACH := 22.0  # game units
const TURN_RATE := 4.0      # per second, of the remaining turn
func _notices_hero(piece: Node3D) -> bool:
	if walker == null or not is_instance_valid(walker) or hero_is_ghost():
		return false
	var d := walker.position - piece.position
	return Vector2(d.x, d.y).length() < NOTICE_REACH and absf(d.z) < 8.0


## Puts `body` in the square of its position (characters only: props and the ground do not move).
func _move_body(body: Node3D) -> void:
	var sq := Vector2i(floori(body.position.x / 2.5), floori(body.position.y / 2.5))
	var old: Variant = body_square.get(body)
	if old == sq:
		return
	if old != null:
		bodies[old].erase(body)
	if not bodies.has(sq):
		bodies[sq] = []
	bodies[sq].append(body)
	body_square[body] = sq


## A placed actor's critter kind, once per actor (braki 79): [a critter (actor type 6), it can be
## squished (actor tag 0x14016 Critter Can Be Squished), its cylinder radius, Scared Of Players
## (0x14005), Critter Scared Radius (0x14013, default 10), its wander speed (0x14006, game units a
## tick, kept a second; -1 untagged: its walk's, ours), wander delay min and max (0x14008, 0x14009;
## 30, 420 ticks, kept in seconds), Wander Too Long Time (0x14010; 600 ticks, kept in seconds),
## wander radius min and max (0x14011, 0x14012; 5, 30), Lethal Explosion Magnitude (0x1401A; 0.2),
## its actor's explosion factor].
const TAG_CAN_BE_SQUISHED := 0x14016
const TAG_SCARED_OF_PLAYERS := 0x14005
const TAG_SCARED_RADIUS := 0x14013
const TAG_CRITTER_WANDER_SPEED := 0x14006
const TAG_CRITTER_WANDER_DELAY := [0x14008, 0x14009]
const TAG_CRITTER_TOO_LONG := 0x14010
const TAG_CRITTER_WANDER_RADIUS := [0x14011, 0x14012]
const TAG_LETHAL_EXPLOSION := 0x1401A
var critter_kinds := {}
func _critter(piece: Node3D) -> Array:
	var actor := String(piece.get_meta("actor", ""))
	if not critter_kinds.has(actor):
		var g := _native_game()
		var info: Dictionary = g.call("actor_info", actor) if g != null and not actor.is_empty() and bool(g.call("has", actor)) else {}
		var tags: Dictionary = info.get("tags", {})
		var critter := int(info.get("type", 0)) == ACTOR_CRITTER
		critter_kinds[actor] = [critter, critter and int(tags.get(TAG_CAN_BE_SQUISHED, 0)) != 0,
				float(info.get("cylinder_radius", 0.5)),
				int(tags.get(TAG_SCARED_OF_PLAYERS, 0)) != 0,
				float(tags.get(TAG_SCARED_RADIUS, 10.0)),
				float(tags.get(TAG_CRITTER_WANDER_SPEED, 0.0)) * 60.0 if tags.has(TAG_CRITTER_WANDER_SPEED) else -1.0,
				float(tags.get(TAG_CRITTER_WANDER_DELAY[0], 30)) / 60.0,
				float(tags.get(TAG_CRITTER_WANDER_DELAY[1], 420)) / 60.0,
				float(tags.get(TAG_CRITTER_TOO_LONG, 600)) / 60.0,
				float(tags.get(TAG_CRITTER_WANDER_RADIUS[0], 5.0)),
				float(tags.get(TAG_CRITTER_WANDER_RADIUS[1], 30.0)),
				float(tags.get(TAG_LETHAL_EXPLOSION, 0.2)),
				float(info.get("explosion_factor", 1.0))]
	return critter_kinds[actor]


## The hero, moving, steps on a critter that can be squished: within SQUISH_REACH of the hero's
## place it dies (_critter_dies). Called as the hero moves only: one standing on it does not squish it.
const SQUISH_REACH := 2.0  # game units
func _squish_under_hero() -> void:
	var g := _native_game()
	if g == null:
		return
	var at := Vector2(walker.position.x, walker.position.y)
	var sq := Vector2i(floori(at.x / 2.5), floori(at.y / 2.5))
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			for other: Node3D in (bodies.get(sq + Vector2i(dx, dy), []) as Array).duplicate():
				if other == walker or not is_instance_valid(other) or not other.is_visible_in_tree() \
						or other.get_meta("dead", false):
					continue
				if bool(_critter(other)[1]) and Vector2(other.position.x, other.position.y).distance_to(at) <= SQUISH_REACH:
					_critter_dies(g, other)


## A critter's frame (braki 79), in three states: idle, wander, dead (_critter_dies). Scared Of
## Players (0x14005) with the hero within its Critter Scared Radius (0x14013) scares it (_scare): it
## runs, and is not scared again nor wanders until its scared time is over. Idle: after a random
## delay between its wander delays (0x14008..0x14009) it wanders (_critter_wander); a wander ends at
## its goal or after its Wander Too Long Time (0x14010), and a new wait starts.
func _step_critter(w: Dictionary, piece: Node3D, player: AnimationPlayer, delta: float) -> void:
	var kind := _critter(piece)
	var path: PackedVector3Array = w["path"]
	var wait := randf_range(float(kind[6]), maxf(float(kind[6]), float(kind[7])))
	if w.has("scared"):
		w["scared"] = float(w["scared"]) - delta
		if not path.is_empty():
			_advance(w, piece, player, float(w["run_speed"]) * delta)
		elif float(w["scared"]) <= 0.0:
			w.erase("scared")
			w["rest"] = wait
		return
	var g := _native_game()
	if bool(kind[3]) and g != null and walker != null and is_instance_valid(walker) \
			and _flat_distance(walker.position, piece.position) <= float(kind[4]):
		_scare(g, piece, w)
		if w.has("scared"):
			return
	if not path.is_empty():
		w["wander_left"] = float(w.get("wander_left", 0.0)) - delta
		if float(w["wander_left"]) <= 0.0:  # walked too long: it stops and waits again
			w["path"] = PackedVector3Array()
			player.play(&"idle", BLEND_TIME)
			w["rest"] = wait
			return
		var speed := float(kind[5]) if float(kind[5]) > 0.0 else _move_speed(player, WANDER_SPEED) * float(w["scale"])
		_advance(w, piece, player, speed * delta)
		if (w["path"] as PackedVector3Array).is_empty():
			w["rest"] = wait
		return
	w["rest"] = float(w.get("rest", 0.0)) - delta
	if float(w["rest"]) > 0.0 or walk_map == null or walk_map.is_empty():
		return
	w["rest"] = wait  # (no goal found: it waits again)
	_critter_wander(w, piece, player, kind)


## A critter's wander goal: up to CRITTER_TRIES random spots, each `min + rand * max(max - min - 1,
## 2.5)` (its wander radii, 0x14011, 0x14012) from where it stands, on open walkable ground of its
## area (the 1-unit body's room: an open square, ours); one within the hero's Scared Radius is passed
## over when it can be scared. It walks there with its Walk.
const CRITTER_TRIES := 32
func _critter_wander(w: Dictionary, piece: Node3D, player: AnimationPlayer, kind: Array) -> void:
	var low := float(kind[9])
	var span := maxf(float(kind[10]) - low - 1.0, 2.5)
	var hero_at := walker.position if walker != null and is_instance_valid(walker) else Vector3.INF
	for attempt in CRITTER_TRIES:
		var d := Vector2.RIGHT.rotated(randf() * TAU) * (low + randf() * span)
		var goal := piece.position + Vector3(d.x, d.y, 0.0)
		var key: Vector2i = walk_map.cell_of(goal)
		if not walk_map.heights.has(key) or not walk_map.is_open(key) \
				or (int(w["area"]) >= 0 and walk_map.component[key] != w["area"]):
			continue
		if bool(kind[3]) and hero_at != Vector3.INF and _flat_distance(hero_at, goal) <= float(kind[4]):
			continue
		var path: PackedVector3Array = walk_map.find_path(piece.position, walk_map.centre_of(key))
		if path.size() > 1:
			path.remove_at(0)
			w["path"] = path
			w["wander_left"] = float(kind[8])
			player.play(&"walk", BLEND_TIME)
			return


## A scared critter (_step_critter) runs off: to a point on the line from the hero through it, a random
## distance between its Scared Run Away Distance min and max (0x14017, 0x14018; SCARED_RUN) from the
## hero, on walkable ground of its area (else turned aside, ours), at its Critter Run Speed (0x14007,
## game units a tick) with its Run animation when 0x14019 Use Run Anim When Scared is set (else its
## walk). It stays scared for its Scared Time (0x14014..0x14015 ticks; SCARED_TIME) from now.
const SCARED_RUN := [20.0, 30.0]    # game units, the defaults
const SCARED_TIME := [120.0, 180.0]  # ticks, the defaults
const TAG_RUN_SPEED := 0x14007
const TAG_SCARED_TIME := [0x14014, 0x14015]
const TAG_RUN_AWAY := [0x14017, 0x14018]
const TAG_RUN_WHEN_SCARED := 0x14019
func _scare(g: Object, piece: Node3D, w: Dictionary) -> void:
	if walk_map == null or walk_map.is_empty():
		return
	var tags: Dictionary = (g.call("actor_info", String(piece.get_meta("actor", ""))) as Dictionary).get("tags", {})
	var run_min := float(tags.get(TAG_RUN_AWAY[0], SCARED_RUN[0]))
	var far := randf_range(run_min, maxf(run_min, float(tags.get(TAG_RUN_AWAY[1], SCARED_RUN[1]))))
	var from := Vector2(walker.position.x, walker.position.y)
	var away := Vector2(piece.position.x, piece.position.y) - from
	away = away.normalized() if away.length() > 0.01 else Vector2.RIGHT.rotated(randf() * TAU)
	var path := PackedVector3Array()
	for turn: float in [0.0, 0.5, -0.5, 1.0, -1.0, 1.5, -1.5]:  # straight away first, then aside
		for part: float in [1.0, 0.75]:
			var goal := from + away.rotated(turn) * far * part
			var key: Vector2i = walk_map.cell_of(Vector3(goal.x, goal.y, piece.position.z))
			if walk_map.heights.has(key) and (int(w["area"]) < 0 or walk_map.component[key] == w["area"]):
				path = walk_map.find_path(piece.position, walk_map.centre_of(key))
				if path.size() > 1:
					break
		if path.size() > 1:
			break
	if path.size() < 2:
		return
	path.remove_at(0)
	var player: AnimationPlayer = w["player"]
	var run := &"walk"
	if int(tags.get(TAG_RUN_WHEN_SCARED, 0)) != 0:
		if not player.has_animation(&"run"):
			var ani := _tagged_animation(g.call("actor_info", String(piece.get_meta("actor", ""))), [TAG_RUN])
			var bound := _bound_animation(g, piece, String(piece.get_meta("app", "")), ani) if not ani.is_empty() else null
			if bound != null:
				bound.loop_mode = Animation.LOOP_LINEAR
				player.get_animation_library("").add_animation(&"run", bound)
		if player.has_animation(&"run"):
			run = &"run"
	var calm_min := float(tags.get(TAG_SCARED_TIME[0], SCARED_TIME[0]))
	w["path"] = path
	w["scared"] = randf_range(calm_min, maxf(calm_min, float(tags.get(TAG_SCARED_TIME[1], SCARED_TIME[1])))) / 60.0
	w["run_speed"] = float(tags.get(TAG_RUN_SPEED, 0.0)) * 60.0 if tags.has(TAG_RUN_SPEED) \
			else _move_speed(player, WANDER_SPEED) * 2.0
	player.play(run, BLEND_TIME)


## An explosion's blast (Physics.blasted, each tick it pushes) kills the critters it reaches hard
## enough (braki 79): never a melee one; its impulse at the critter (Physics.impulse, the one ragdolls
## take, times the critter's explosion factor, ours), per tick, at least its Critter Lethal Explosion
## Magnitude (0x1401A). Each critter with the blast's chance. Looked at within BLAST_LOOK of its centre.
const BLAST_LOOK := 60.0  # game units (ours)
func _blast_critters(x: Dictionary) -> void:
	var info: Dictionary = x["info"]
	var g := _native_game()
	if g == null or bool(info.get("melee", false)):
		return
	var centre: Vector3 = x["centre"]
	var reach := minf(float(info.get("radius", 0.0)) + float(info.get("falloff", 0.0)), BLAST_LOOK)
	var low := Vector2i(floori((centre.x - reach) / 2.5), floori((centre.y - reach) / 2.5))
	var high := Vector2i(floori((centre.x + reach) / 2.5), floori((centre.y + reach) / 2.5))
	for sy in range(low.y, high.y + 1):
		for sx in range(low.x, high.x + 1):
			for other: Node3D in (bodies.get(Vector2i(sx, sy), []) as Array).duplicate():
				if not is_instance_valid(other) or other.get_meta("dead", false) or not other.is_visible_in_tree():
					continue
				var kind := _critter(other)
				if not bool(kind[0]) or randf() > float(info.get("chance", 1.0)):
					continue
				var push := physics.impulse(x, other.position + Vector3(0, 0, 1)) * float(kind[12])
				if push.length() / 60.0 >= float(kind[11]):
					_critter_dies(g, other)


## A critter dies (squished, or a blast's): no XP, no loot, nothing counted (it lives on the client
## alone). All its behaviour stops; its Death 1 plays and holds, with the effect groups its death
## animation names (the splat and its sound); then it fades as its corpse tags say (_corpse_life).
func _critter_dies(g: Object, piece: Node3D) -> void:
	piece.set_meta("dead", true)
	for w: Dictionary in wanderers.duplicate():
		if w["piece"] == piece:
			wanderers.erase(w)
	var sq: Variant = body_square.get(piece)
	if sq != null:
		bodies[sq].erase(piece)
		body_square.erase(piece)
	world_actors.erase(piece)
	_change_look(piece, MESSAGE_DEAD)
	_actor_sounds(piece, MESSAGE_DEAD)
	var length := _act_once(g, piece, TAG_DEATH, true, 0.05, false)
	get_tree().create_timer(maxf(length, 0.0) + 0.05).timeout.connect(func() -> void:
		if is_instance_valid(piece):
			_corpse_life(piece))
	var death := _act_animation(g, piece, TAG_DEATH)
	if death.is_empty() or effect_groups == null:
		return
	for perm: Dictionary in g.call("animation_info", death):
		for e: Dictionary in perm.get("events", []):
			var file := String(e.get("file", ""))
			if not file.ends_with(".efg"):
				continue
			var wait := float(e.get("time", 0.0))
			if wait <= 0.0:
				effect_groups.call("play", file, piece, piece.position)
			else:
				get_tree().create_timer(wait).timeout.connect(func() -> void:
					if is_instance_valid(piece):
						effect_groups.call("play", file, piece, piece.position))
		break  # the first permutation


## Whether `body` moving from `from` to `to` comes nearer than two body radii to another character
## (walking away from one it already touches is allowed, so none gets stuck).
## A way round the bodies in `body`'s way to `goal`: a path that keeps clear of every body near it
## (walk_map.find_path_around), from its next square on; empty when there is none, when the goal is
## at someone's side (a foe to strike, someone to talk to) or when its first step is still blocked.
const DETOUR_LOOK := 8.0  # game units: the bodies this near are walked round (ours)


func _detour(body: Node3D, goal: Vector3) -> PackedVector3Array:
	if walk_map == null or walk_map.is_empty():
		return PackedVector3Array()
	var around := []
	var sq := Vector2i(floori(body.position.x / 2.5), floori(body.position.y / 2.5))
	var reach := ceili(DETOUR_LOOK / 2.5)
	for dy in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			for other: Node3D in bodies.get(sq + Vector2i(dx, dy), []):
				if other == body or not is_instance_valid(other) or not other.is_visible_in_tree() or bool(_critter(other)[0]):
					continue
				if _flat_distance(other.position, goal) < 3.0 * BODY_RADIUS:
					return PackedVector3Array()  # the goal is beside it: it is the one sought
				if _flat_distance(other.position, body.position) <= DETOUR_LOOK:
					around.append(other.position)
	if around.is_empty():
		return PackedVector3Array()
	var path: PackedVector3Array = walk_map.find_path_around(body.position, goal, around, 2.0 * BODY_RADIUS)
	if path.size() > 1:
		path.remove_at(0)
	if path.is_empty():
		return path
	var first := path[0]
	var step := Vector3(first.x - body.position.x, first.y - body.position.y, 0.0)
	if step.length() > 0.01 and _bumps(body, body.position, body.position + step.normalized() * minf(step.length(), 0.6)):
		return PackedVector3Array()
	return path


func _bumps(body: Node3D, from: Vector3, to: Vector3) -> bool:
	var sq := Vector2i(floori(to.x / 2.5), floori(to.y / 2.5))
	var limit := 2.0 * BODY_RADIUS
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			for other: Node3D in bodies.get(sq + Vector2i(dx, dy), []):
				if other == body or not is_instance_valid(other) or not other.is_visible_in_tree():
					continue  # someone absent at this point of the story stops no one
				if bool(_critter(other)[0]) or bool(_critter(body)[0]):
					continue  # a critter (a rat, a beetle) is walked over, and walks round no one
				var o := Vector2(other.position.x, other.position.y)
				var d_to := o.distance_to(Vector2(to.x, to.y))
				if d_to < limit and d_to < o.distance_to(Vector2(from.x, from.y)):
					return true
	return false


## The placed actor whose feet-to-head line passes nearest the clicked point on screen (within
## PICK_PIXELS; what stands in front is not considered), or null.
## The game's mouse rules (braki 51): a portal under the pointer is remembered but does not stop the
## search (a monster before a portal's face wins); while "stand still" (Shift, as the game's PC key) is
## held, objects (not creatures) are passed over. Which of the rest wins is ours: the one nearest the
## pointer (a thing on the ground before the lectern beside it).
const PICK_PORTAL_GIZMOS := [2, 11, 12, 20, 33]  # Portal, TownPortal, HearthPortal, Portal Destination, Page Of Fate Portal
func _pick_actor(at: Vector2, fresh := true) -> Node3D:
	var best: Node3D = null
	var best_d := PICK_PIXELS
	var portal: Node3D = null
	var portal_d := PICK_PIXELS
	var still := Input.is_key_pressed(KEY_SHIFT)
	for one: Variant in _actors_on_screen(fresh):  # (untyped: a piece freed since is skipped)
		if not is_instance_valid(one):
			continue
		var piece := one as Node3D
		if not piece.is_visible_in_tree():
			continue
		if still and not piece.get_meta("creature", false):
			continue
		if walker != null and piece.get_meta("looted", false) and _spent(piece):
			continue  # used up: clicked through, to the ground behind it
		if _never_operable(piece):
			continue  # a barrel, a reforming bone pile: not pointed at; a click walks past it
		if bool(_critter(piece)[0]):
			continue  # a critter (braki 79): no target for clicks
		var feet := piece.global_position
		if camera.is_position_behind(feet):
			continue
		var head := piece.global_transform * Vector3(0, 0, 5.0)  # game up, in the piece's own units
		var a := camera.unproject_position(feet)
		var b := camera.unproject_position(head)
		var d := Geometry2D.get_closest_point_to_segment(at, a, b).distance_to(at)
		if piece.has_meta("loot"):  # a thing on the ground goes before the lectern or rack beside it
			var named := piece.get_node_or_null("Label") as Label3D
			var spot := camera.unproject_position(piece.global_transform * Vector3(0, 0, DROP_NAME_HEIGHT / maxf(piece.basis.x.length(), 0.001)))
			if named != null:  # its name where the layout put it
				spot.y -= named.offset.y * _label_pixels(named)
			d = minf(d, spot.distance_to(at)) * 0.4
		if piece.has_meta("hero_portal") or (piece.has_meta("actor") and _gizmo_of(piece) in PICK_PORTAL_GIZMOS):
			if d < portal_d:
				portal_d = d
				portal = piece
			continue
		if d < best_d:
			best_d = d
			best = piece
	return best if best != null else portal


## Target selection with a gamepad (braki 51). The left stick's direction (game space, from the view;
## at rest the hero's facing) and the shapes: a close circle (full while the stick rests, else
## PAD_CLOSE_ANGLE wide), a cone of PAD_SEARCH_RANGE and PAD_SEARCH_ANGLE whose apex is pushed back
## behind the hero by (near width / 2) / tan(half angle) (with the stick more than 90 degrees from the
## facing: the secondary angle and near width), the secondary search. A candidate lies within the
## radius plus its own radius, inside the shape from its apex and not behind the hero (the full circle
## aside), and on the screen (the view grown by 15 %); one behind the hero counts its squared distance
## doubled. Objects and items lie within PAD_WRECK_RANGE on the ground and PAD_WRECK_HEIGHT in height.
## The order of one press (first match wins): objects that beat monsters in the close circle (shrines,
## pylons, wells: _is_shrine); the hostiles: the close circle's nearest (radial), else the cone's (those
## inside its preferred narrower angle first); unless a radial hostile was found, objects near the hero:
## items on the ground (the highest quality, then the nearest), NPCs with something to say, the town
## portal, waypoints, doors, other usable objects; the hostile; the sticky target (the last one fought);
## breakable things (close circle, then cone), NPCs in the cone; the secondary search's hostile. Else the
## ground in front (hero + direction). Objects only when the press may operate them (the attack button).
## Ours, as the globals' numbers and the powers' flag bits are not read: every PAD_ value, a power both
## radial and cone, radial winning, no growth while killing, no aim mode, no locked target, no trapped
## chests before monsters, no inventory check for items, line of sight not tested.
const PAD_CLOSE_RANGE := 12.0
const PAD_CLOSE_ANGLE := 120.0
const PAD_SEARCH_RANGE := 40.0
const PAD_SEARCH_ANGLE := 60.0
const PAD_NEAR_WIDTH := 6.0
const PAD_SECOND_ANGLE := 120.0
const PAD_SECOND_NEAR_WIDTH := 10.0
const PAD_SECOND_RANGE := 50.0
const PAD_PREFERRED := 0.5       # of the cone's angle
const PAD_WRECK_RANGE := 12.0
const PAD_WRECK_HEIGHT := 6.0
const PAD_DEAD_ZONE := 0.3
const PAD_SCREEN_GROW := 0.15
const PAD_STEP := 8.0            # game units a stick walk aims ahead (ours)
const PAD_WALK_EVERY := 0.2      # seconds between a stick walk's new paths (ours)
var pad_used := false            # the gamepad gave the last order (the mouse's hover waits)
var pad_walk_wait := 0.0


## The left stick as a direction over the ground (game space, as the view shows it), or zero at rest.
func _pad_direction() -> Vector2:
	if pad_device < 0 or camera == null:
		return Vector2.ZERO
	var stick := Vector2(Input.get_joy_axis(pad_device, JOY_AXIS_LEFT_X), Input.get_joy_axis(pad_device, JOY_AXIS_LEFT_Y))
	if stick.length() < PAD_DEAD_ZONE:
		return Vector2.ZERO
	var right := camera.global_transform.basis.x
	var ahead := -camera.global_transform.basis.z
	var d := right * stick.x - ahead * stick.y  # our space (y up): game (x, y) = (x, -z)
	var flat := Vector2(d.x, -d.z)
	return flat.normalized() if flat.length() > 0.001 else Vector2.ZERO


## Whether a candidate lies in a search shape: within `radius` (+ its own `extra`) of the hero, inside
## the shape of `angle` degrees round `dir` seen from its apex (pushed back by the near width), and not
## behind the hero (unless the shape is the full circle).
static func _pad_in_shape(hero: Vector2, dir: Vector2, at: Vector2, radius: float, angle: float, near_width: float,
		extra: float) -> bool:
	var d := at - hero
	if d.length() > radius + extra:
		return false
	if angle >= 360.0:
		return true
	if d.dot(dir) <= 0.0:
		return false
	var half := deg_to_rad(angle) / 2.0
	var apex := hero
	if near_width > 0.0 and half > 0.0 and half < PI:
		apex = hero - dir * (near_width / 2.0) / tan(half)
	var v := at - apex
	return v.length() < 0.001 or absf(v.angle_to(dir)) <= half


## Of `pieces`, those passing `test` in the shape: the nearest (squared distance, doubled behind the
## hero); with `preferred` > 0 those within that narrower angle first.
func _pad_nearest(pieces: Array, dir: Vector2, radius: float, angle: float, near_width: float, test: Callable,
		preferred := 0.0) -> Node3D:
	var hero := Vector2(walker.position.x, walker.position.y)
	var best: Node3D = null
	var best_score := INF
	var best_in := false
	for one: Variant in pieces:
		if not is_instance_valid(one):
			continue
		var piece := one as Node3D
		if piece == walker or not piece.is_visible_in_tree() or not test.call(piece):
			continue
		var at := Vector2(piece.position.x, piece.position.y)
		if not _pad_in_shape(hero, dir, at, radius, angle, near_width, _pad_radius(piece)):
			continue
		var score := hero.distance_squared_to(at) * (2.0 if (at - hero).dot(dir) < 0.0 else 1.0)
		var inside := preferred > 0.0 and _pad_in_shape(hero, dir, at, radius, preferred, near_width, _pad_radius(piece))
		if (inside and not best_in) or (inside == best_in and score < best_score):
			best = piece
			best_score = score
			best_in = inside
	return best


func _pad_radius(piece: Node3D) -> float:
	var g := _native_game()
	if g == null or not piece.has_meta("actor"):
		return 0.0
	return float((g.call("actor_info", String(piece.get_meta("actor"))) as Dictionary).get("cylinder_radius", 0.0)) \
			* piece.basis.x.length()


## The candidates: the actors the camera sees, within the view grown by PAD_SCREEN_GROW.
func _pad_candidates() -> Array:
	var view := get_viewport().get_visible_rect()
	view = view.grow_individual(view.size.x * PAD_SCREEN_GROW / 2.0, view.size.y * PAD_SCREEN_GROW / 2.0,
			view.size.x * PAD_SCREEN_GROW / 2.0, view.size.y * PAD_SCREEN_GROW / 2.0)
	return _actors_on_screen(false).filter(func(one: Variant) -> bool:
		if not is_instance_valid(one):
			return false
		var feet := (one as Node3D).global_position
		return not camera.is_position_behind(feet) and view.has_point(camera.unproject_position(feet)))


func _pad_hostile(piece: Node3D) -> bool:
	return _bar_worthy(piece) and not _breakable(piece)


## An object or item near enough to the hero (flat and in height).
func _pad_near_object(piece: Node3D) -> bool:
	var d := piece.position - walker.position
	return Vector2(d.x, d.y).length() <= PAD_WRECK_RANGE + _pad_radius(piece) and absf(d.z) <= PAD_WRECK_HEIGHT


## What one press acts on (null: the ground in front), `operate` when it may use objects.
func _pad_target(dir: Vector2, operate: bool) -> Node3D:
	if walker == null:
		return null
	var facing := Vector2(cos(walker.rotation.z), sin(walker.rotation.z))
	var resting := dir == Vector2.ZERO
	var aim := facing if resting else dir
	var close := 360.0 if resting else PAD_CLOSE_ANGLE
	var cone := PAD_SEARCH_ANGLE
	var near_width := PAD_NEAR_WIDTH
	if not resting and dir.dot(facing) < 0.0:
		cone = PAD_SECOND_ANGLE
		near_width = PAD_SECOND_NEAR_WIDTH
	var pieces := _pad_candidates()
	var near_object := func(rule: Callable) -> Callable:
		return func(p: Node3D) -> bool: return not p.get_meta("dead", false) and _pad_near_object(p) and bool(rule.call(p))
	if operate:  # objects that beat monsters, in the close circle only (any direction)
		var first := _pad_nearest(pieces, aim, PAD_CLOSE_RANGE, 360.0, 0.0, near_object.call(_is_shrine))
		if first != null:
			return first
	var radial := _pad_nearest(pieces, aim, PAD_CLOSE_RANGE, close, 0.0, _pad_hostile)
	var hostile := radial if radial != null \
			else _pad_nearest(pieces, aim, PAD_SEARCH_RANGE, cone, near_width, _pad_hostile, cone * PAD_PREFERRED)
	if operate and radial == null:  # objects near the hero
		var item := _pad_best_item(pieces)
		if item != null:
			return item
		for kind: Callable in [_talker, func(p: Node3D) -> bool: return p.has_meta("hero_portal"),
				func(p: Node3D) -> bool: return _is_waypoint(p), _is_door,
				func(p: Node3D) -> bool: return not _use_item(p).is_empty() and not _breakable(p)]:
			var near := _pad_nearest(pieces, aim, PAD_WRECK_RANGE, 360.0, 0.0, near_object.call(kind))
			if near != null and not (near.get_meta("looted", false) and _spent(near)):
				return near
	if hostile != null:
		return hostile
	if attack_target != null and is_instance_valid(attack_target) and _pad_hostile(attack_target):
		return attack_target  # the sticky target
	if operate:
		var wreck := _pad_nearest(pieces, aim, PAD_CLOSE_RANGE, close, 0.0, near_object.call(_breakable))
		if wreck == null:
			wreck = _pad_nearest(pieces, aim, PAD_SEARCH_RANGE, cone, near_width, near_object.call(_breakable))
		if wreck != null:
			return wreck
		var npc := _pad_nearest(pieces, aim, PAD_SEARCH_RANGE, cone, near_width, _talker)
		if npc != null:
			return npc
	return _pad_nearest(pieces, aim, PAD_SECOND_RANGE, PAD_SECOND_ANGLE, PAD_SECOND_NEAR_WIDTH, _pad_hostile)


## Of the items on the ground near the hero, the one of the highest shown quality, then the nearest.
func _pad_best_item(pieces: Array) -> Node3D:
	var best: Node3D = null
	var best_q := -1
	var best_d := INF
	for one: Variant in pieces:
		if not is_instance_valid(one) or not (one as Node3D).has_meta("loot"):
			continue
		var piece := one as Node3D
		if not piece.is_visible_in_tree() or not _pad_near_object(piece):
			continue
		var q := int((piece.get_meta("loot") as Dictionary).get("quality", 0))
		var d := _flat_distance(piece.position, walker.position)
		if q > best_q or (q == best_q and d < best_d):
			best = piece
			best_q = q
			best_d = d
	return best


## The gamepad each frame: the highlight (and the top bar) is the basic attack's choice; the stick,
## pushed while no order is under way, walks the hero that way (ours).
func _pad_step(delta: float) -> void:
	if walker == null or walk_map == null or hero_dead or pad_device < 0:
		return
	_evade_step()
	var dir := _pad_direction()
	if dir != Vector2.ZERO:
		pad_used = true
	if not pad_used or (menus != null and bool(menus.call("is_open"))):
		return
	_set_hovered(pad_locked if _pad_lock_alive() else _pad_target(dir, false))
	if hovered != null:
		var head := hovered.global_transform * Vector3(0, 0, 7.0)
		hover_label.position = camera.unproject_position(head) - Vector2(hover_label.size.x / 2, hover_label.size.y)
	pad_walk_wait -= delta
	if dir == Vector2.ZERO or attack_target != null or use_target != null or pad_walk_wait > 0.0 or _rolling() \
			or not is_nan(pad_reticle_at.x):  # a held reticle takes the left stick
		return
	pad_walk_wait = PAD_WALK_EVERY
	var to := walker.position + Vector3(dir.x, dir.y, 0.0) * PAD_STEP
	walk_path = walk_map.find_path(walker.position, to)
	if walk_path.size() > 0:
		walk_path.remove_at(0)


## The gamepad's attack button (Cross, the game's button1): the locked target, else the press's
## target, else the ground in front. `again` (the button held, braki2 193): only a blow repeats.
func _pad_press(again := false) -> void:
	if walker == null or hero_dead or (script_view != null and script_view.call("scripted")) or model == null:
		return
	pad_used = true
	var dir := _pad_direction()
	var target: Node3D = pad_locked if _pad_lock_alive() else _pad_target(dir, not again)
	if again and (target == null or not _foe(target)):
		return
	if target != null:
		_order(target, Vector2(-1, -1), target.position)
		return
	var aim := dir if dir != Vector2.ZERO else Vector2(cos(walker.rotation.z), sin(walker.rotation.z))
	_order(null, Vector2(-1, -1), walker.position + Vector3(aim.x, aim.y, 0.0))


## --- The gamepad in play (braki2 193). The pad played with: the first connected one Godot knows
## (Input.is_joy_known), else the first connected (ours); chosen again whenever one comes or goes
## (joy_connection_changed). Its kind (pad_kind): Sony's vendor 054C with the DualShock 4's products
## 05C4 and 09CC, the DualSense's 0CE6 and the DualSense Edge's 0DF2, else by its name. Its buttons
## are read by their logical names, by position as the game names them (PAD_BUTTONS: Cross button1,
## Circle button2, Square button3, Triangle button4, L1 l1, R1 r1, the d-pad up / down / left /
## right, the touchpad's click back, Options start, L3 l3, R3 r3; Share / Create also back: ours),
## the triggers l2 / r2 as buttons above PAD_TRIGGER_SLACK, then through the game's default control
## scheme (PAD_SCHEME; the game has no remapping, only the choice of the skill on each button, made
## on the skills panel and the bar): button1 the left button's blow (and it uses objects), button3 /
## button4 / button2 / l2 the bar's keys 1 to 4 (the HUD's Skill 2 to 5), r2 the right button's slot
## (Skill 6), r1 a potion, l1 held the target lock, right the town portal, up the fast equip, down
## the map, back closes every screen or opens the inventory, start the game menu, r3 held the player
## indicator beam. The season journey (left) is not ours: left out. A skill button held is pressed
## again every PAD_REPEAT (6 game ticks) while the hero is free; its power's tags change that:
## Controller Fires On Button Up (0xae204) casts on the release; Controller Uses Target Reticle When
## Held (0xae205), held past the globals' holdTime (784, 135 ms), shows a reticle on the ground that
## the left stick moves, the cast goes there on the release; Fires At Max Range When Held (0xae206)
## held past holdTime casts at the ground at Controller Max Range When Held (0x98004; 80 when 0) along
## the stick or the facing. The lock: held, the press's target (the basic attack's choice) stays the
## one every skill button aims at, until it dies or the button is let go.
## Ours: an unknown pad used when none is known, the reticle's speed (PAD_RETICLE_SPEED) and look, the
## beam's look, the fast equip's candidates (the backpack's items that fit a slot, newest first, not
## compared with what is worn) and its box.
const PAD_BUTTONS := {JOY_BUTTON_A: "button1", JOY_BUTTON_B: "button2", JOY_BUTTON_X: "button3",
		JOY_BUTTON_Y: "button4", JOY_BUTTON_LEFT_SHOULDER: "l1", JOY_BUTTON_RIGHT_SHOULDER: "r1",
		JOY_BUTTON_DPAD_UP: "up", JOY_BUTTON_DPAD_DOWN: "down", JOY_BUTTON_DPAD_LEFT: "left",
		JOY_BUTTON_DPAD_RIGHT: "right", JOY_BUTTON_TOUCHPAD: "back", JOY_BUTTON_BACK: "back",
		JOY_BUTTON_START: "start", JOY_BUTTON_LEFT_STICK: "l3", JOY_BUTTON_RIGHT_STICK: "r3"}
const PAD_SCHEME := {"button1": "attack", "button3": "slot1", "button4": "slot2", "button2": "slot3",
		"l2": "slot4", "r2": "slot0", "r1": "potion", "l1": "lock", "right": "portal", "up": "fast_equip",
		"down": "map", "back": "close_all", "start": "pause", "r3": "beam"}
const PAD_TRIGGER_SLACK := 10.0 / 255.0  # the Switch's trigger slack (10 of 255; the PS4's is not in the data)
const PAD_REPEAT := 6.0 / 60.0   # a held skill button's repeat: 6 game ticks
const PAD_HOLD_TIME := 135.0     # holdTime (ms) when the globals give none
const PAD_MAX_RANGE_HELD := 80.0 # Controller Max Range When Held's default formula
const PAD_RETICLE_SPEED := 40.0  # game units a second at full stick (ours)
const TAG_FIRES_ON_BUTTON_UP := 0xae204    # Controller Fires On Button Up (d3sno cov_tags)
const TAG_RETICLE_WHEN_HELD := 0xae205     # Controller Uses Target Reticle When Held
const TAG_MAX_RANGE_WHEN_HELD := 0xae206   # Fires At Max Range When Held
const TAG_CONTROLLER_MAX_RANGE := 0x98004  # Controller Max Range When Held
var pad_device := -1             # the gamepad played with (-1: none)
var pad_kind_now := ""           # its kind (pad_kind): "ps5", "ps4" or ""
var pad_triggers := {"l2": false, "r2": false}  # the triggers pressed (above the slack)
var pad_held := {}               # logical button -> {"at", "next", "slot", "on_release", "reticle", "max_range"}
var pad_locked: Node3D = null    # the target lock (l1 held)
var pad_reticle: MeshInstance3D = null
var pad_reticle_at := Vector3(NAN, 0, 0)  # the held reticle's place (game space), NAN when none
var pad_beam: MeshInstance3D = null
var fast_equip: PanelContainer = null
var fast_equip_items: Array = []  # the candidates (items), the shown one at fast_equip_index
var fast_equip_index := 0


## Godot's pad id (vendor_id, product_id: decimal, or 0x hex) as a number, -1 when unreadable.
static func _pad_id(v: Variant) -> int:
	var s := str(v).strip_edges().to_lower()
	if s.begins_with("0x"):
		return s.substr(2).hex_to_int()
	return s.to_int() if s.is_valid_int() else -1


## A pad's kind from Godot's joy info and name: "ps5" (DualSense, DualSense Edge), "ps4" (DualShock
## 4, another Sony pad), "" for any other.
static func pad_kind(info: Dictionary, name: String) -> String:
	var vendor := _pad_id(info.get("vendor_id", ""))
	var product := _pad_id(info.get("product_id", ""))
	if vendor == 0x054C:
		if product == 0x0CE6 or product == 0x0DF2:
			return "ps5"
		if product == 0x05C4 or product == 0x09CC:
			return "ps4"
	var n := name.to_lower()
	if n.contains("dualsense") or n.contains("ps5"):
		return "ps5"
	if n.contains("dualshock") or n.contains("ps4") or n.contains("playstation") or vendor == 0x054C:
		return "ps4"
	return ""


## A Godot pad button's logical name ("" for one the game does not use).
static func pad_logical(button: int) -> String:
	return String(PAD_BUTTONS.get(button, ""))


## The default scheme's action of a logical button ("" none): attack, slot0..slot4, potion, lock,
## portal, fast_equip, map, close_all, pause, beam.
static func pad_action(logical: String) -> String:
	return String(PAD_SCHEME.get(logical, ""))


func _pick_pad() -> void:
	var pads := Input.get_connected_joypads()
	pad_device = -1
	for d: int in pads:
		if Input.is_joy_known(d):
			pad_device = d
			break
	if pad_device < 0 and not pads.is_empty():
		pad_device = int(pads[0])
	pad_kind_now = pad_kind(Input.get_joy_info(pad_device), Input.get_joy_name(pad_device)) if pad_device >= 0 else ""


func _on_joy_connection_changed(device: int, connected: bool) -> void:
	var was := pad_device
	_pick_pad()
	if pad_device != was or (not connected and device == was):
		for name: String in pad_held.keys():  # what the old pad held is let go
			_pad_release(name)
		pad_held.clear()
		pad_triggers = {"l2": false, "r2": false}


## Whether a screen (the menus, a side panel, the map, the lore, the fast equip) takes the pad.
func _screen_open() -> bool:
	if menus != null and bool(menus.call("is_open")):
		return true
	for p: Control in [inventory_panel, skills_panel, waypoint_panel, attributes_panel, stash_panel, shop_panel,
			artisan_panel, follower_panel, paragon_panel, cube_panel, map_dialog, fast_equip]:
		if p != null and p.visible:
			return true
	var lore: Control = journal.get("lore_dialog") if journal != null else null
	return lore != null and lore.visible


## Each frame: the triggers as buttons, the held buttons.
func _pad_poll(delta: float) -> void:
	if pad_device < 0:
		return
	for t: String in ["l2", "r2"]:
		var v := Input.get_joy_axis(pad_device, JOY_AXIS_TRIGGER_LEFT if t == "l2" else JOY_AXIS_TRIGGER_RIGHT)
		var down := v > PAD_TRIGGER_SLACK
		if down != bool(pad_triggers[t]):
			pad_triggers[t] = down
			_pad_button(t, down)
	_pad_hold_step(delta)


## A logical button pressed or let go; true when it was used.
func _pad_button(name: String, pressed: bool) -> bool:
	if not pressed:
		return _pad_release(name)
	pad_used = true
	var action := pad_action(name)
	if fast_equip != null and fast_equip.visible:
		return _fast_equip_button(name)
	if action == "pause" and menus != null:
		menus.call("toggle_game_menu")
		return true
	if action == "close_all" and hud != null and hud.visible:
		var closed := _close_panels()
		if map_dialog != null and map_dialog.visible:
			toggle_map()
			closed = true
		var lore: Control = journal.get("lore_dialog") if journal != null else null
		if lore != null and lore.visible:
			journal.call("toggle_lore")
			closed = true
		if not closed and not bool(menus.call("is_open")):
			inventory_panel.call("toggle")
		return true
	if _screen_open() or model == null or walker == null or current_hero.is_empty() or hud == null or not hud.visible:
		return false
	match action:
		"attack":
			pad_held[name] = {"at": _now(), "next": _now() + PAD_REPEAT}
			_pad_press()
		"slot0", "slot1", "slot2", "slot3", "slot4":
			_pad_skill_down(name, int(action.substr(4)))
		"potion":
			_drink_potion()
		"lock":
			pad_held[name] = {"at": _now()}
			var t := _pad_target(_pad_direction(), false)
			pad_locked = t if t != null and _foe(t) else null
		"portal":
			_open_portal()
		"fast_equip":
			_fast_equip_open()
		"map":
			toggle_map()
		"beam":
			pad_held[name] = {"at": _now()}
			_pad_show_beam(true)
		_:
			return false
	return true


func _pad_release(name: String) -> bool:
	if not pad_held.has(name):
		return false
	var held: Dictionary = pad_held[name]
	pad_held.erase(name)
	var action := pad_action(name)
	if action == "lock":
		pad_locked = null
	elif action == "beam":
		_pad_show_beam(false)
	elif action.begins_with("slot"):
		var slot := int(held.get("slot", 0))
		if not is_nan(pad_reticle_at.x):  # the reticle held: the cast goes there
			var at := pad_reticle_at
			_pad_reticle_hide()
			_pad_skill(slot, at)
		elif bool(held.get("on_release", false)):
			_pad_skill(slot)
	return true


## Whether a skill slot's button is held on the pad (a channel goes on while it is).
func _pad_slot_held(slot: int) -> bool:
	for name: String in pad_held:
		if pad_action(name) == "slot%d" % slot:
			return true
	return false


func _pad_lock_alive() -> bool:
	if pad_locked != null and (not is_instance_valid(pad_locked) or pad_locked.get_meta("dead", false)):
		pad_locked = null
	return pad_locked != null


## The hero is free for a held button's repeat: no cast, roll, walk to a target or channel under way.
func _pad_free() -> bool:
	return walker_player != null and not String(walker_player.current_animation).begins_with("hero/") \
			and not _rolling() and attack_target == null and use_target == null and channel.is_empty()


func _pad_skill_down(name: String, slot: int) -> void:
	var g := _native_game()
	var power: String = skill_slots[slot]
	var tagged := func(tag: int) -> bool:
		return g != null and not power.is_empty() and SkillsLib.value(g, power, tag, 1, []) > 0.0
	var held := {"at": _now(), "next": _now() + PAD_REPEAT, "slot": slot,
			"on_release": bool(tagged.call(TAG_FIRES_ON_BUTTON_UP)), "reticle": bool(tagged.call(TAG_RETICLE_WHEN_HELD)),
			"max_range": bool(tagged.call(TAG_MAX_RANGE_WHEN_HELD))}
	pad_held[name] = held
	if not bool(held["on_release"]) and not bool(held["reticle"]):
		_pad_skill(slot)


## The held buttons each frame: the repeats, the reticle, the max range.
func _pad_hold_step(delta: float) -> void:
	if pad_held.is_empty() or walker == null:
		return
	var now := _now()
	var hold := global_value("hold_time", PAD_HOLD_TIME) / 1000.0
	for name: String in pad_held.keys():
		var h: Dictionary = pad_held[name]
		var action := pad_action(name)
		if action == "attack":
			if now >= float(h["next"]) and _pad_free():
				h["next"] = now + PAD_REPEAT
				_pad_press(true)
			continue
		if not action.begins_with("slot"):
			continue
		var slot := int(h["slot"])
		var long := now - float(h["at"]) >= hold
		if bool(h["reticle"]):
			if long:
				_pad_reticle_move(slot, delta)
			continue
		if bool(h["on_release"]) or now < float(h["next"]) or not _pad_free():
			continue
		h["next"] = now + PAD_REPEAT
		_pad_skill(slot, _pad_max_range_point(slot) if bool(h["max_range"]) and long else Vector3(NAN, 0, 0))


## A skill slot's power from the pad: at the locked target, else the press's target (walked up to
## when out of its range), else on the ground ahead (along the stick, else the facing) within its
## Attack Radius; at `point` when one is given (the reticle, the max range).
func _pad_skill(slot: int, point := Vector3(NAN, 0, 0)) -> void:
	if walker == null or hero_dead or slot < 0 or slot >= skill_slots.size() or String(skill_slots[slot]).is_empty() \
			or (script_view != null and script_view.call("scripted")):
		return
	pad_used = true
	var dir := _pad_direction()
	if is_nan(point.x):
		var target: Node3D = pad_locked if _pad_lock_alive() else _pad_target(dir, false)
		if target != null:
			if _foe(target) and walk_map != null and walker_player != null and not _in_use_range(target, slot):
				_go_attack(target, slot)
			else:
				_cast(slot, Vector2.ZERO, target)
			return
		var aim := dir if dir != Vector2.ZERO else Vector2(cos(walker.rotation.z), sin(walker.rotation.z))
		var g := _native_game()
		var reach := SkillsLib.value(g, String(skill_slots[slot]), SkillsLib.TAG_ATTACK_RADIUS, 1, []) if g != null else 0.0
		point = walker.position + Vector3(aim.x, aim.y, 0.0) * maxf(reach, HIT_REACH)
	_cast(slot, _pad_screen_point(point))


## Where a game-space point is on the screen.
func _pad_screen_point(p: Vector3) -> Vector2:
	var holder := walker.get_parent() as Node3D
	var seen: Vector3 = holder.to_global(p) if holder != null else p
	return camera.unproject_position(seen) if camera != null else Vector2.ZERO


## The power's Controller Max Range When Held, along the stick (else the facing).
func _pad_max_range(slot: int) -> float:
	var g := _native_game()
	var r := SkillsLib.value(g, String(skill_slots[slot]), TAG_CONTROLLER_MAX_RANGE, 1, []) if g != null else 0.0
	return r if r > 0.0 else PAD_MAX_RANGE_HELD


func _pad_max_range_point(slot: int) -> Vector3:
	var dir := _pad_direction()
	if dir == Vector2.ZERO:
		dir = Vector2(cos(walker.rotation.z), sin(walker.rotation.z))
	return walker.position + Vector3(dir.x, dir.y, 0.0) * _pad_max_range(slot)


## The held reticle: put ahead of the hero at first, then moved by the left stick within the power's
## max range; a ring on the ground (ours).
func _pad_reticle_move(slot: int, delta: float) -> void:
	if is_nan(pad_reticle_at.x):
		var facing := Vector2(cos(walker.rotation.z), sin(walker.rotation.z))
		pad_reticle_at = walker.position + Vector3(facing.x, facing.y, 0.0) * HIT_REACH
	var stick := Vector2(Input.get_joy_axis(pad_device, JOY_AXIS_LEFT_X), Input.get_joy_axis(pad_device, JOY_AXIS_LEFT_Y))
	var push := minf(stick.length(), 1.0) if stick.length() >= PAD_DEAD_ZONE else 0.0
	var way := _pad_world_direction(stick) * push * PAD_RETICLE_SPEED * delta
	var off := pad_reticle_at + Vector3(way.x, way.y, 0.0) - walker.position
	var most := _pad_max_range(slot)
	if Vector2(off.x, off.y).length() > most:
		off = Vector3(off.x, off.y, 0.0).normalized() * most
	pad_reticle_at = walker.position + Vector3(off.x, off.y, 0.0)
	if walk_map != null:
		var z: float = walk_map.height_at(pad_reticle_at)
		if not is_nan(z):
			pad_reticle_at.z = z
	if pad_reticle == null or not is_instance_valid(pad_reticle):
		var ring := TorusMesh.new()
		ring.inner_radius = 2.6
		ring.outer_radius = 3.0
		var look := StandardMaterial3D.new()
		look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		look.albedo_color = Color(1.0, 0.85, 0.4)
		ring.material = look
		pad_reticle = MeshInstance3D.new()
		pad_reticle.mesh = ring
		pad_reticle.rotation.x = PI / 2.0  # the ring's plane on the game's ground (z up)
	if pad_reticle.get_parent() != walker.get_parent():
		if pad_reticle.get_parent() != null:
			pad_reticle.get_parent().remove_child(pad_reticle)
		walker.get_parent().add_child(pad_reticle)
	pad_reticle.position = pad_reticle_at + Vector3(0, 0, 0.3)
	pad_reticle.visible = true


func _pad_reticle_hide() -> void:
	pad_reticle_at = Vector3(NAN, 0, 0)
	if pad_reticle != null and is_instance_valid(pad_reticle):
		pad_reticle.visible = false


## The player indicator beam (r3 held): a column of light over the hero (its look ours).
func _pad_show_beam(on: bool) -> void:
	if not on or walker == null:
		if pad_beam != null and is_instance_valid(pad_beam):
			pad_beam.visible = false
		return
	if pad_beam == null or not is_instance_valid(pad_beam):
		var column := CylinderMesh.new()
		column.top_radius = 1.2
		column.bottom_radius = 1.2
		column.height = 60.0
		var look := StandardMaterial3D.new()
		look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		look.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		look.albedo_color = Color(0.5, 0.75, 1.0, 0.5)
		column.material = look
		pad_beam = MeshInstance3D.new()
		pad_beam.mesh = column
		pad_beam.rotation.x = PI / 2.0  # upright in the game's space (z up)
	if pad_beam.get_parent() != walker.get_parent():
		if pad_beam.get_parent() != null:
			pad_beam.get_parent().remove_child(pad_beam)
		walker.get_parent().add_child(pad_beam)
	pad_beam.position = walker.position + Vector3(0, 0, 30.0)
	pad_beam.visible = true


## The fast equip (d-pad up): a box with the newest backpack item that fits a slot, its card; button1
## puts it on, button2 closes the box, up / down show the next candidate.
func _fast_equip_open() -> void:
	fast_equip_items = []
	for i in range(carried.size() - 1, -1, -1):
		var item: Dictionary = carried[i]["item"]
		if not (_slots_for(item) as Array).is_empty():
			fast_equip_items.append(item)
	if fast_equip_items.is_empty():
		_status(_word("You cannot do that right now."))
		return
	fast_equip_index = 0
	if fast_equip == null:
		fast_equip = PanelContainer.new()
		fast_equip.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
		fast_equip.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		fast_equip.custom_minimum_size = Vector2(320, 0)
		var text := Label.new()
		text.name = "Text"
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		fast_equip.add_child(text)
		hud.add_child(fast_equip)
	_fast_equip_show()
	fast_equip.visible = true


func _fast_equip_show() -> void:
	var item: Dictionary = fast_equip_items[fast_equip_index]
	(fast_equip.get_node("Text") as Label).text = "%s\n\n[%s] %s   [%s] %s   [%s/%s] %d/%d" % [item_text(item),
			pad_button_name("button1"), _word("Equip"), pad_button_name("button2"), _word("Close"),
			pad_button_name("up"), pad_button_name("down"), fast_equip_index + 1, fast_equip_items.size()]


func _fast_equip_button(name: String) -> bool:
	match name:
		"button1":
			var item: Dictionary = fast_equip_items[fast_equip_index]
			fast_equip.visible = false
			equip(item)
			if inventory_panel != null:
				inventory_panel.call("refresh")
		"button2", "back":
			fast_equip.visible = false
		"up", "down":
			fast_equip_index = posmod(fast_equip_index + (1 if name == "down" else -1), fast_equip_items.size())
			_fast_equip_show()
	return true


## A logical button's name as the pad shows it (ours, braki2 195 draws glyphs).
func pad_button_name(logical: String) -> String:
	return logical.to_upper()


## --- The console evade roll (braki2 183). Every hero rolls in any direction, outside the skill bar:
## the power Console_Prototype_Evade (found by its name among Power\*; the global SNO list's slot 1385
## that names it is filled in code and not read), used as a power: its Attack Radius (Script Formula 3,
## 16) is the roll's length, its Cooldown Time its cooldown (0), its Animation Tag (0x8000E Evade) and
## Attack Speed (1.3) the move, its Cannot Die During (0x530AE) keeps the hero alive while it rolls.
## Input: the right stick crossing the globals' flControllerEvadeZone (GlobalDefinition 740, 0.35 in
## the Switch data) outward (a push, not a held stick) rolls toward the stick's direction in the world;
## a flick of the left stick rolls along it, backwards (against the facing) when no direction is left.
## The aim point is hero + direction x EVADE_AIM, the destination hero + direction x the range, stopped
## at the first closed cell. Refused with the generic "You cannot do that right now." (Errors list):
## the hero's Skill_Override_Active or Prevent_Evade_During (kept as metas of those names on the hero,
## set by the powers' scripts), a destination the camera does not show, the power's cooldown. During a
## cast the roll is queued and done when the cast ends (the queued one skips the cancel checks); a
## channel ends. After the roll the attack target is kept (the hero goes on with it). A roll more than
## the globals' flEvadeBackAngle (852, 45 degrees) from the facing keeps the facing and plays Evade
## Back (0x80100) when the hero has it (our reading of that angle), else it turns and rolls forward.
## Ours: the flick's detection (EVADE_FLICK_*: a push past EVADE_FLICK_ZONE from rest and back within
## EVADE_FLICK_TIME; the game's gesture input was not read), the roll's length when the power gives
## none (EVADE_RANGE), its time without an animation (EVADE_SPEED), no soft-lock direction kept.
const EVADE_POWER := "Console_Prototype_Evade"
const EVADE_AIM := 100.0
const EVADE_ZONE := 0.35         # flControllerEvadeZone when the globals give none
const EVADE_BACK_ANGLE := 45.0   # flEvadeBackAngle (degrees) when the globals give none
const EVADE_RANGE := 16.0
const EVADE_SPEED := 40.0        # game units a second without an animation (ours)
const EVADE_FLICK_ZONE := 0.9
const EVADE_FLICK_TIME := 0.15
const TAG_EVADE_BACK := 0x80100  # anim tag Evade Back (d3sno cov_tags)
const TAG_CANNOT_DIE_DURING := 0x530AE
var evade_stick_out := false     # the right stick is beyond the evade zone (a roll waits for it to come back)
var evade_queued := Vector2.ZERO # a roll pressed during a cast, done when the cast ends
var evade_until := 0.0           # the roll under way ends then (_now)
var evade_kept: Node3D = null    # the attack target kept through the roll
var evade_flick := {}            # the left stick's swing: {"start" (_now), "peak": Vector2}
var hero_cannot_die_until := 0.0 # a power's Cannot Die During holds the hero at 1 life until then


## The game-space direction (as the view shows it) of a stick's raw axes, zero when (nearly) still.
func _pad_world_direction(stick: Vector2) -> Vector2:
	if camera == null or stick.length() < 0.001:
		return Vector2.ZERO
	var right := camera.global_transform.basis.x
	var ahead := -camera.global_transform.basis.z
	var d := right * stick.x - ahead * stick.y  # our space (y up): game (x, y) = (x, -z)
	var flat := Vector2(d.x, -d.z)
	return flat.normalized() if flat.length() > 0.001 else Vector2.ZERO


func _rolling() -> bool:
	return evade_until > _now()


## Each frame with a gamepad: the right stick's push, the left stick's flick, a queued roll.
func _evade_step() -> void:
	var right := Vector2(Input.get_joy_axis(pad_device, JOY_AXIS_RIGHT_X), Input.get_joy_axis(pad_device, JOY_AXIS_RIGHT_Y))
	var zone := global_value("controller_evade_zone", EVADE_ZONE)
	var out := right.length() >= zone
	if out and not evade_stick_out:  # crossed outward: one roll
		pad_used = true
		_evade(_pad_world_direction(right), false)
	evade_stick_out = out
	var left := Vector2(Input.get_joy_axis(pad_device, JOY_AXIS_LEFT_X), Input.get_joy_axis(pad_device, JOY_AXIS_LEFT_Y))
	var now := _now()
	if left.length() < PAD_DEAD_ZONE:
		if not evade_flick.is_empty() and now - float(evade_flick["start"]) <= EVADE_FLICK_TIME \
				and (evade_flick["peak"] as Vector2).length() >= EVADE_FLICK_ZONE:
			_evade(_pad_world_direction(evade_flick["peak"]), false)
		evade_flick = {"start": now, "peak": Vector2.ZERO}  # at rest: a swing may start
	elif not evade_flick.is_empty():
		if now - float(evade_flick["start"]) > EVADE_FLICK_TIME:
			evade_flick = {}  # held: a walk, not a flick (until it rests again)
		elif left.length() > (evade_flick["peak"] as Vector2).length():
			evade_flick["peak"] = left
	if evade_queued != Vector2.ZERO and walker_player != null \
			and not String(walker_player.current_animation).begins_with("hero/"):
		var dir := evade_queued
		evade_queued = Vector2.ZERO
		_evade(dir, true)


## A roll toward `dir` (game space; zero: backwards); `queued` skips the cancel checks. False when
## refused or put off.
func _evade(dir: Vector2, queued: bool) -> bool:
	var g := _native_game()
	if g == null or walker == null or walker_player == null or walk_map == null or hero_dead or hero_hidden() \
			or not recall.is_empty() or (script_view != null and script_view.call("scripted")) \
			or (menus != null and bool(menus.call("is_open"))):
		return false
	var power := "Power" + char(92) + EVADE_POWER + ".pow"
	if not bool(g.call("has", power)):
		return false
	var facing := Vector2(cos(walker.rotation.z), sin(walker.rotation.z))
	if dir == Vector2.ZERO:
		dir = -facing  # the left stick rests: backwards
	if not queued:
		for attribute: String in ["Skill_Override_Active", "Prevent_Evade_During"]:
			if walker.has_meta(attribute) and bool(walker.get_meta(attribute)):
				_status(_word("You cannot do that right now."))
				return false
		if _rolling():
			return false
		if String(walker_player.current_animation).begins_with("hero/") and channel.is_empty():
			evade_queued = dir  # a cast plays to its end; the roll follows it
			return false
	var now := _now()
	if float(skill_ready.get(power, 0.0)) > now:
		_status(_word("You cannot do that right now."))
		return false
	var reach := SkillsLib.value(g, power, SkillsLib.TAG_ATTACK_RADIUS, 1, [])
	if reach <= 0.0:
		reach = EVADE_RANGE
	var goal := walker.position + Vector3(dir.x, dir.y, 0.0) * reach
	var holder := walker.get_parent() as Node3D
	var seen: Vector3 = holder.to_global(goal) if holder != null else goal  # game space -> the view's
	if camera == null or camera.is_position_behind(seen) \
			or not get_viewport().get_visible_rect().has_point(camera.unproject_position(seen)):
		_status(_word("You cannot do that right now."))  # no rolling off the screen
		return false
	# the way along the ground, stopped before the first closed cell or step
	var to := walker.position
	var steps := maxi(1, ceili(reach / 2.0))
	for i in range(1, steps + 1):
		var next := walker.position + Vector3(dir.x, dir.y, 0.0) * reach * float(i) / float(steps)
		var z: float = walk_map.height_at(next)
		if is_nan(z) or not walk_map.is_open(walk_map.cell_of(next)) or absf(z - to.z) > 4.0:
			break
		to = Vector3(next.x, next.y, z)
	_end_channel()  # a channel ends
	# the target lock kept through the roll (aim point: hero + direction x EVADE_AIM)
	if attack_target != null and is_instance_valid(attack_target):
		evade_kept = attack_target
	attack_target = null
	use_target = null
	walk_path = PackedVector3Array()
	var cooldown := _skill_cooldown_time(g, power, power_totals())
	skill_cooldown[power] = cooldown
	skill_ready[power] = now + cooldown
	var back := rad_to_deg(absf(facing.angle_to(dir))) > global_value("evade_back_angle", EVADE_BACK_ANGLE)
	var key: StringName = _hero_tagged(g, [TAG_EVADE_BACK]) if back else &""
	if key == &"":
		turn_targets.erase(walker)
		walker.rotation.z = atan2(dir.y, dir.x)
		key = _skill_animation(g, power, false)
	var seconds := walker.position.distance_to(to) / EVADE_SPEED
	if key != &"":
		_play_blended(walker_player, key, ACT_BLEND)
		var pace := _power_pace(g, power)
		_pace_player(walker_player, pace)
		seconds = walker_player.current_animation_length / pace
	seconds = maxf(seconds, 0.1)
	evade_until = now + seconds
	if SkillsLib.value(g, power, TAG_CANNOT_DIE_DURING, 1, []) > 0.0:
		hero_cannot_die_until = evade_until
	_leap(to, seconds)
	get_tree().create_timer(seconds).timeout.connect(_evade_done)
	return true


## The roll ended: the kept target is the attack's again.
func _evade_done() -> void:
	if evade_kept != null and is_instance_valid(evade_kept) and not evade_kept.get_meta("dead", false) \
			and attack_target == null and not hero_dead:
		attack_target = evade_kept
	evade_kept = null


var on_screen: Array = []        # world actors whose feet or head the camera sees (_actors_on_screen)
var on_screen_at := -1000000     # when they were found (ms)
var actor_cells := {}            # Vector2i cell (game space, ACTOR_CELL units) -> the world actors in it
var actor_cells_at := -1000000   # when they were sorted (ms)
var actor_cells_of: Variant = null  # the world actors they were sorted from (_actors_mark)


## What tells the world actors changed: their count and the last one (an actor added at the end, or
## one taken out; one taken and one added changes the last).
func _actors_mark() -> Array:
	return [world_actors.size(), world_actors.back() if not world_actors.is_empty() else null]
const ACTOR_CELL := 32.0
const ACTOR_CELLS_EVERY := 1000  # ms: a wanderer moves a few units meanwhile (ON_SCREEN_MARGIN)
const ON_SCREEN_EVERY := 200
const ON_SCREEN_MARGIN := 24.0   # game units round the ground the camera sees


## The world actors whose feet or head stand in the camera's view: found again for a click (`fresh`),
## else every ON_SCREEN_EVERY ms and whenever an actor comes or goes; only those in the cells under the
## ground the camera sees are tried. The pointer's name looked at all of a bog's 7000 actors each
## frame, about 14 ms.
func _actors_on_screen(fresh: bool) -> Array:
	var now := Time.get_ticks_msec()
	var changed: bool = _actors_mark() != actor_cells_of
	if not fresh and not changed and now - on_screen_at <= ON_SCREEN_EVERY:
		return on_screen
	on_screen_at = now
	var space: Node3D = walker.get_parent() as Node3D if walker != null and is_instance_valid(walker) else null
	var box := _seen_ground(space)
	if space == null or box.size == Vector2.ZERO:  # the ground's bounds unknown: every actor tried
		on_screen = world_actors.filter(func(piece: Variant) -> bool: return _in_view(piece))
		return on_screen
	_sort_actor_cells(space)
	on_screen = []
	box = box.grow(ON_SCREEN_MARGIN)
	for y in range(floori(box.position.y / ACTOR_CELL), floori(box.end.y / ACTOR_CELL) + 1):
		for x in range(floori(box.position.x / ACTOR_CELL), floori(box.end.x / ACTOR_CELL) + 1):
			for piece: Variant in actor_cells.get(Vector2i(x, y), []):
				if _in_view(piece):
					on_screen.append(piece)
	return on_screen


## The world actors in their cells (game space), sorted again every ACTOR_CELLS_EVERY ms and whenever
## an actor comes or goes.
func _sort_actor_cells(space: Node3D) -> void:
	var now := Time.get_ticks_msec()
	if _actors_mark() == actor_cells_of and now - actor_cells_at <= ACTOR_CELLS_EVERY:
		return
	actor_cells_at = now
	actor_cells_of = _actors_mark()
	actor_cells = {}
	for piece: Node3D in world_actors:
		if not is_instance_valid(piece):
			continue
		var at := piece.position if piece.get_parent() == space else space.to_local(piece.global_position)
		var cell := Vector2i(floori(at.x / ACTOR_CELL), floori(at.y / ACTOR_CELL))
		if not actor_cells.has(cell):
			actor_cells[cell] = []
		actor_cells[cell].append(piece)


## The world actors that may stand within `reach` game units of `at` (global): those of the cells
## round it, a cell's width more (they moved since they were sorted).
func _actors_near(at: Vector3, reach: float) -> Array:
	var space: Node3D = walker.get_parent() as Node3D if walker != null and is_instance_valid(walker) else null
	if space == null:
		return world_actors
	_sort_actor_cells(space)
	var c := space.to_local(at)
	var r := reach + ON_SCREEN_MARGIN
	var out: Array = []
	for y in range(floori((c.y - r) / ACTOR_CELL), floori((c.y + r) / ACTOR_CELL) + 1):
		for x in range(floori((c.x - r) / ACTOR_CELL), floori((c.x + r) / ACTOR_CELL) + 1):
			out.append_array(actor_cells.get(Vector2i(x, y), []))
	return out


func _in_view(piece: Variant) -> bool:
	return is_instance_valid(piece) and (camera.is_position_in_frustum((piece as Node3D).global_position)
			or camera.is_position_in_frustum((piece as Node3D).global_transform * Vector3(0, 0, 5.0)))


## The bounds (game space, x and y) of the ground the camera sees: its view's corners met with the level
## of the point it looks at; empty when a corner looks above that level, or too far off (the camera's
## far plane).
func _seen_ground(space: Node3D) -> Rect2:
	if space == null or camera == null:
		return Rect2()
	var rect := get_viewport().get_visible_rect()
	var level: float = camera.target.y
	var out := Rect2()
	var first := true
	for c: Vector2 in [rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)]:
		var o := camera.project_ray_origin(c)
		var n := camera.project_ray_normal(c)
		if n.y > -0.001:
			return Rect2()
		var t := (level - o.y) / n.y
		if t > camera.far:
			return Rect2()
		var p := space.to_local(o + n * t)
		if first:
			out = Rect2(Vector2(p.x, p.y), Vector2.ZERO)
			first = false
		else:
			out = out.expand(Vector2(p.x, p.y))
	return out if out.size != Vector2.ZERO else Rect2(out.position, Vector2(0.001, 0.001))


# --- the name under the pointer -------------------------------------------------------------------

## The string lists that name actors, as found in the game data (d3sno does not say which list names
## what): monsters, critters and people in Monsters.stl, objects in Gizmos.stl, each under the label
## that is its actor's name (TownAttack_Cultist "Dark Evoker", HealthWell_Global "Healing Well").
const NAME_LISTS := ["Monsters", "Gizmos"]
const NAME_LOCALE := "enUS"     # the names' language unless chosen (--locale= or the Names list)
## The game's locale codes, named in their own language for the Names list.
const LOCALE_NAMES := {"deDE": "Deutsch", "enUS": "English", "esES": "Español (España)",
		"esMX": "Español (México)", "frFR": "Français", "itIT": "Italiano", "jpJP": "日本語",
		"plPL": "Polski", "ptBR": "Português (Brasil)", "ruRU": "Русский"}
var name_locale := NAME_LOCALE
var game_names := true            # the game's names under the pointer; off: the actors' file names
const HOVER_CREATURE := Color(1.0, 0.25, 0.2)  # the outline-like glow and the name: a creature
const HOVER_OBJECT := Color(1.0, 0.85, 0.45)   # an object the hero can use
var name_lists: Array = []        # the texts of NAME_LISTS by label hash, read on first use
var name_monsters := {}           # actor -> its monster file's name ("" for none), read on first use
var hovered: Node3D = null        # the actor under the pointer, lit and named
var hover_label: Label
var hover_glow := {}              # colour -> its overlay material


## The game's name of an actor ("" when no list names it).
func _display_name(actor: String) -> String:
	var g := _native_game()
	if g == null:
		return ""
	if name_lists.is_empty():
		for list: String in NAME_LISTS:
			var name := "StringList" + char(92) + list + ".stl|" + name_locale
			name_lists.append(g.call("string_list", name) if g.call("has", name) else {})
	if not name_monsters.has(actor):
		var path := actor if actor.contains(char(92)) else "Actor" + char(92) + actor.get_file().get_basename() + ".acr"
		var info: Dictionary = g.call("actor_info", path) if bool(g.call("has", path)) else {}
		name_monsters[actor] = String(info.get("monster", "")).get_file().get_basename()
	# by the actor's own name (Lachdanan, Tyrael_Ritual "The Stranger"), else by its monster file's: the
	# blacksmith's wife turned, ZombieFemale_A_BlacksmithA, is ZombieFemale_A_Blacksmith_A, "Mira Eamon"
	for name: String in [actor.get_file().get_basename(), String(name_monsters[actor])]:
		if name.is_empty():
			continue
		var key: int = ClassDB.class_call_static("D3Game", "hash33", name)
		for by: Dictionary in name_lists:
			if by.has(key):
				return by[key]
	return ""


## The locales the game folder has names in (those of Monsters.stl), in code order.
static func _name_locales(g: Object, list: String = NAME_LISTS[0]) -> PackedStringArray:
	var out := PackedStringArray()
	for n: String in g.call("list", "StringList" + char(92) + list + ".stl*"):
		if n.contains("|"):
			out.append(n.get_slice("|", 1))
	out.sort()
	return out


## A Names list beside the check boxes: the language of the names under the pointer, kept in
## the settings for the next start.
func _language_row(g: Object) -> void:
	var locales := _name_locales(g)
	if locales.is_empty():
		return
	var row := HBoxContainer.new()  # Options, Gameplay: the game's "Text Language"
	var label := Label.new()
	label.text = "Text Language"
	label.custom_minimum_size.x = 220
	row.add_child(label)
	var pick := OptionButton.new()
	pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for code in locales:
		pick.add_item("%s (%s)" % [LOCALE_NAMES.get(code, code), code])
	pick.selected = locales.find(name_locale)
	pick.set_meta("no_tr", true)  # the languages' own names
	pick.disabled = not game_names
	pick.item_selected.connect(func(i: int) -> void:
		_set_name_locale(locales[i])
		_set_setting("locale", locales[i]))
	var shown := CheckButton.new()  # the game's names, or the file names (TownAttack_Cultist)
	shown.text = "Game names"
	shown.focus_mode = Control.FOCUS_NONE
	shown.button_pressed = game_names
	shown.toggled.connect(func(on: bool) -> void:
		game_names = on
		pick.disabled = not on
		_set_hovered(null)
		_set_setting("game_names", on))
	world_box.add_child(shown)  # a developer's switch: the developer tools
	row.add_child(pick)
	gameplay_box.add_child(row)


func _set_name_locale(code: String) -> void:
	name_locale = code
	if words != null:
		words.call("set_locale", code)
		menus.call("localize", words)
		_show_progress()
	name_lists.clear()  # read again in the new language
	skill_texts = {}
	_set_hovered(null)


## Lights and names the creature or usable object under the pointer (not over the panels, not while
## the view is dragged).
func _hover() -> void:
	if pad_used:  # the gamepad's highlight (_pad_step)
		return
	if world_actors.is_empty() or camera == null or camera._drag != MOUSE_BUTTON_NONE \
			or get_viewport().gui_get_hovered_control() != null:
		_set_hovered(null)
		return
	var hit := _pick_actor(get_viewport().get_mouse_position(), false)
	if hit != null and not hit.get_meta("creature", false) and _use_item(hit).is_empty() and not _is_waypoint(hit):
		hit = null  # scenery: not named
	_set_hovered(hit)
	if hovered != null:
		var head := hovered.global_transform * Vector3(0, 0, 7.0)
		hover_label.position = camera.unproject_position(head) - Vector2(hover_label.size.x / 2, hover_label.size.y)


func _set_hovered(piece: Node3D) -> void:
	if piece == hovered:
		return
	if is_instance_valid(hovered):
		for mi: MeshInstance3D in ModelLoader.find_all(hovered, "MeshInstance3D"):
			mi.material_overlay = null
		for n: Node3D in hovered.get_meta("hilight", []):
			n.visible = false
	hovered = piece
	if hover_label != null:
		hover_label.visible = false
	if piece == null:
		return
	var colour := HOVER_CREATURE if piece.get_meta("creature", false) else HOVER_OBJECT
	if not hover_glow.has(colour):
		var glow := StandardMaterial3D.new()  # added light on top of the part: our own highlight
		glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		glow.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		glow.albedo_color = Color(colour.r, colour.g, colour.b) * 0.35
		hover_glow[colour] = glow
	for n: Node3D in piece.get_meta("hilight", []):  # the game's own highlight (message 1001)
		n.visible = true
	if not piece.has_meta("hilight"):
		for mi: MeshInstance3D in ModelLoader.find_all(piece, "MeshInstance3D"):
			mi.material_overlay = hover_glow[colour]
	var actor := String(piece.get_meta("actor", ""))
	var name := _display_name(actor) if game_names else ""
	hover_label.text = name if not name.is_empty() else actor.get_file().get_basename()
	if piece.get_meta("creature", false) and _foe(piece):  # a hostile monster: the top bar names it (_target_bar)
		return
	var rank := _rank(piece) if piece.get_meta("creature", false) else ""
	if not rank.is_empty():  # an elite, a unique or a boss: its name, its affixes, its rank's colour
		colour = ElitesLib.COLOURS[rank]
		hover_label.text = _creature_name(piece)
		if not (piece.get_meta("affixes", []) as Array).is_empty():
			hover_label.text += "\n" + ", ".join(piece.get_meta("affixes"))
	hover_label.add_theme_color_override("font_color", colour)
	hover_label.reset_size()
	hover_label.visible = true


## Picks `piece`: a ring at its feet, its wandering stopped, and its anim set's animations (default
## map) in the Animations list, to play on it there.
func _select_actor(piece: Node3D) -> void:
	_clear_pick()
	picked = piece
	var g := _native_game()
	var actor: String = piece.get_meta("actor")
	var info: Dictionary = g.call("actor_info", actor) if g != null else {}
	var items := _native_anim_items(actor, info).filter(func(i: Dictionary) -> bool: return i["map"] == "default")
	for i: Dictionary in items:
		i["world"] = true
	items.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return String(x["tag"]).naturalnocasecmp_to(y["tag"]) < 0)
	_fill_anims(items)
	var ring := MeshInstance3D.new()
	ring.name = "PickRing"
	var torus := TorusMesh.new()
	torus.inner_radius = 1.5
	torus.outer_radius = 1.8
	ring.mesh = torus
	ring.rotation = Vector3(PI / 2, 0, 0)  # the torus lies in its x-z plane: turned into the game's x-y
	ring.position = Vector3(0, 0, 0.15)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.3, 0.9, 1.0)
	m.emission_enabled = true
	m.emission = Color(0.1, 0.5, 0.6)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring.material_override = m
	piece.add_child(ring)
	for w: Dictionary in wanderers:
		if w["piece"] == piece and not (w["path"] as PackedVector3Array).is_empty():
			w["path"] = PackedVector3Array()
			(w["player"] as AnimationPlayer).play(&"idle", BLEND_TIME)
	_status("%s: %d animations; pick one under Animations to play it here" % [actor.get_file().get_basename(),
			items.size()])


func _clear_pick() -> void:
	if picked != null and is_instance_valid(picked):
		var ring := picked.get_node_or_null("PickRing")
		if ring != null:
			ring.queue_free()
	picked = null


## Plays an animation of the picked actor on it. Movement and standing animations loop; the others
## play once and go back to standing, but a death holds its last pose, and so does any animation of
## an object (an actor that is not a monster, a critter or a hero: a chest stays open, a log stays
## fallen), until another is picked or the actor is clicked again, which sends it back to standing.
func _play_on_picked(item: Dictionary) -> void:
	if picked == null or not is_instance_valid(picked) or not item.has("path"):
		return  # nothing to play (an actor with no use animation, the Skeleton King's crown)
	var g := _native_game()
	var anim := _bound_animation(g, picked, picked.get_meta("app"), item["path"]) if g != null else null
	if anim == null or anim.length <= 0.0:
		_status("%s: %s" % [item["name"], "cannot be bound to this mesh" if anim == null else "has no frames"])
		return
	var group: String = anim_tag_groups.get(int(item.get("tag_id", 0)), "")
	var tag: String = item["tag"]
	var loops := group == "AXETAGGROUP_ANIMATION_MOVEMENT" or tag.contains("Neutral") or tag.contains("Idle")
	var holds := group == "AXETAGGROUP_ANIMATION_DEATH" and not tag.contains("Resurrection")
	var kind := int((g.call("actor_info", picked.get_meta("actor")) as Dictionary).get("type", 0))
	if not loops and kind not in [ACTOR_MONSTER, ACTOR_CRITTER, ACTOR_PLAYER]:
		holds = true
	var player := _actor_player(picked)
	if not player.has_animation_library(&"act"):
		player.add_animation_library(&"act", AnimationLibrary.new())
		player.animation_finished.connect(_on_act_finished.bind(picked))
	var lib := player.get_animation_library(&"act")
	var key := StringName(("%s_%d" % [String(item["name"]), int(loops)]).validate_node_name())
	if not lib.has_animation(key):
		var a := anim.duplicate() as Animation
		a.loop_mode = Animation.LOOP_LINEAR if loops else Animation.LOOP_NONE
		lib.add_animation(key, a)
	picked.set_meta("acting", true)
	picked.set_meta("holds", holds)
	player.active = true
	player.play(StringName("act/" + key), BLEND_TIME)
	_status("%s: %s (%s, %.1f s)" % [picked.name, tag, "looped" if loops else ("held" if holds else "once"),
			anim.length])
	_watch_looks(picked, String(item["path"]))


## The piece's animation player (the standing one), made when it has none.
## A script's idle (ActorSetIdleAnim): the piece stands playing its set's animation for `tag`, looped
## (a zombie eating a body); its walk stays. Its own library: the shared one is every copy's. False
## when the set has none.
func set_idle_animation(piece: Node3D, tag: int) -> bool:
	var g := _native_game()
	var ani := _act_animation(g, piece, tag) if g != null else ""
	var anim := _bound_animation(g, piece, piece.get_meta("app", ""), ani) if not ani.is_empty() else null
	var player := _actor_player(piece)
	if anim == null and tag == TAG_NEUTRAL and piece.has_meta("first_idle"):
		anim = piece.get_meta("first_idle")  # no Neutral of its own (Cain): back to how it stood
	if anim == null:
		return false
	if not piece.has_meta("first_idle") and player.has_animation(&"idle"):
		piece.set_meta("first_idle", player.get_animation(&"idle"))
	var lib := AnimationLibrary.new()
	var looped := anim.duplicate() as Animation
	looped.loop_mode = Animation.LOOP_LINEAR
	lib.add_animation(&"idle", looped)
	if player.has_animation_library(&""):
		var old := player.get_animation_library(&"")
		if old.has_animation(&"walk"):
			lib.add_animation(&"walk", old.get_animation(&"walk"))
		player.remove_animation_library(&"")
	player.add_animation_library(&"", lib)
	if not piece.get_meta("acting", false):
		player.play(&"idle", 0.2)
		player.seek(randf() * looped.length, true)  # copies not in step
	return true


## A script's ActorSetEnemyTarget on a monster: awake and after the hero (the only target we have).
func set_foe_hunting(piece: Node3D) -> void:
	piece.set_meta("ai_off", false)
	for w: Dictionary in wanderers:
		if w["piece"] == piece:
			w["hunting"] = true
			w["forced"] = true
			w["seen_at"] = _now()


## A script's ActorKill: a monster dies as if struck; anything else (the wagon barricade at the gate)
## plays its Death once and stays in its Dead pose. False when it has no death to play.
func kill_scripted(piece: Node3D) -> bool:
	var g := _native_game()
	if g == null or not is_instance_valid(piece):
		return false
	if monster_specs.has(piece.get_meta("actor", "")):
		_hurt_foe(piece, INF)
		return true
	if bool(piece.get_meta("blocks", false)):
		return true  # already being broken
	if piece.get_meta("let_go", false) or piece.get_meta("gave_way", false):
		return true  # a blow let it go, or a rock broke it, before the script's kill
	var z := _z_range(piece)
	var under := physics.floor_at(piece.position, z.x)
	if not is_nan(under) and z.x - under > ROCK_HIGH:  # a thing hanging up high (the rocks over the bridge)
		_let_go(piece, piece.position.z - z.x)
		return true
	if _blocks_way(piece):
		if _foes_free_near(piece):
			_break_when_reached(g, piece)
		elif _rock_over(piece) != null:  # a rock hangs over it (Cain's bridge): it gives way when that hits
			piece.set_meta("awaits_rock", true)
			get_tree().create_timer(ROCK_WAIT).timeout.connect(_give_way.bind(piece))
		else:  # none to beat on it, nothing over it: it falls now
			_give_way(piece)
		return true
	return _fall_apart(g, piece)


## A hanging thing a script kills is let go to the physics (Physics); a rock that lands near ground a
## script is breaking (its "awaits_rock") makes it give way.
const ROCK_HIGH := 4.0       # game units between its lowest point and the floor under it
const FLOOR_RISE := 1.5      # a blocking kind whose top is no higher over the floor is walked on
const ROCK_OVER := 14.0      # how near (flat) a hanging rock must be to the ground it falls on
const ROCK_WAIT := 3.0       # the longest broken ground waits for its rock
## A script's attack played next to broken-able ground with a rock hanging over it (Cain's stamp by
## his bridge) shakes the rock loose at the blow (ours: the game leaves this to its physics; its
## script lets the rock go a little later).
const ATTACK_TAGS := [0x11090, 0x110a0, 0x110b0]  # Normal Attack 1-3
const BLOW_REACH := 15.0  # game units from the ground
const BLOW_AT := 0.35     # seconds into the attack
func scripted_blow(piece: Node3D, tag: int) -> void:
	if not ATTACK_TAGS.has(tag):
		return
	for b: Dictionary in blockers:
		var ground: Node3D = b["piece"]
		if is_instance_valid(ground) and ground.visible and not physics.surface_of(ground).is_empty() \
				and _flat_distance(piece.position, ground.position) <= BLOW_REACH:
			var rock := _rock_over(ground)
			if rock != null:
				ground.set_meta("struck", true)  # the rock it shakes loose breaks it where it lands
				get_tree().create_timer(BLOW_AT).timeout.connect(func() -> void:
					if is_instance_valid(rock) and not rock.get_meta("let_go", false):
						_let_go(rock, rock.position.z - _z_range(rock).x))


## A rock over `ground`: hanging there, or let go and not landed yet.
func _rock_over(ground: Node3D) -> Node3D:
	for p: Node3D in world_actors:
		if is_instance_valid(p) and p.get_meta("falling", false) and _flat_distance(p.position, ground.position) <= ROCK_OVER:
			return p
	for p: Node3D in world_actors:
		if is_instance_valid(p) and p != ground and p.visible and not p.get_meta("dead", false) \
				and not p.get_meta("creature", false) and not monster_specs.has(p.get_meta("actor", "")) \
				and _z_range(p).x - ground.position.z > ROCK_HIGH \
				and _flat_distance(p.position, ground.position) <= ROCK_OVER:
			return p
	return null


func _let_go(piece: Node3D, low: float) -> void:
	piece.set_meta("dead", true)
	piece.set_meta("let_go", true)
	piece.set_meta("falling", true)
	_gone_from_way(piece)
	var landed := func(at: Vector3) -> void:
		piece.remove_meta("falling")
		for b: Dictionary in blockers:
			var under: Node3D = b["piece"]
			if is_instance_valid(under) and (under.get_meta("awaits_rock", false) or under.get_meta("struck", false)) \
					and _flat_distance(at, under.position) <= ROCK_OVER:
				_give_way(under)
	var g := _native_game()
	if g != null and _shatter(g, piece, false, false, landed):  # its ragdoll: each rock falls on its own
		_sink_later(piece, REMAINS_TIME + 2.0)
		return
	if g != null:
		_fall_apart(g, piece)
	var spin := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)).normalized() * randf_range(0.5, 1.5)
	physics.space = piece.get_parent() as Node3D
	physics.drop(piece, Vector3.ZERO, spin, low, Vector3.ZERO, landed, _hide_fallen.bind(piece),
			_sink_later.bind(piece, REMAINS_TIME), _physics_of(piece))


## Ground a script broke gives way: its remains break apart and fall into the pit under it, and
## whatever lies or stands on it with them.
## Its own Death animation is its collapse (the game's broken ground is animated, not a ragdoll).
func _give_way(piece: Node3D) -> void:
	if not is_instance_valid(piece) or piece.get_meta("gave_way", false):
		return
	piece.set_meta("gave_way", true)
	piece.remove_meta("awaits_rock")
	physics.give_way(piece)
	_gone_from_way(piece)
	var g := _native_game()
	if g != null:
		_fall_apart(g, piece)
	_scatter(piece)
	for p: Node3D in world_actors:
		if is_instance_valid(p) and p.visible and p.get_meta("creature", false) and p != walker \
				and (p.get_meta("dead", false) or _foe(p)) \
				and not p.get_meta("falls", false) and physics.gave_way_under(p.position):
			_body_falls(p)  # the bodies on it and the foes on it (Cain's skeletons; not Cain at its edge)


func _body_falls(piece: Node3D) -> void:
	piece.set_meta("falls", true)  # not settled nor sunk as bodies are: it is gone down the pit
	physics.space = piece.get_parent() as Node3D
	physics.drop(piece, Vector3.ZERO, Vector3.ZERO, 0.0, Vector3.ZERO, Callable(), _hide_fallen.bind(piece),
			_sink_later.bind(piece, REMAINS_TIME))  # with the remains it fell with


## It came to rest where it fell (the bottom of the pit): `wait` later it sinks and is hidden, as
## bodies and remains do.
func _sink_later(piece: Node3D, wait: float) -> void:
	if not is_instance_valid(piece):
		return
	var sink := create_tween()
	sink.tween_interval(wait)
	sink.tween_property(piece, "position:z", -SINK_DEPTH, SINK_TIME).as_relative()
	sink.tween_callback(_hide_fallen.bind(piece))


func _hide_fallen(piece: Node3D) -> void:
	if is_instance_valid(piece):
		piece.visible = false
		piece.set_meta("sunk", true)
		piece.process_mode = Node.PROCESS_MODE_DISABLED


## The lowest and highest points of a piece's meshes, in game space (z), as x and y.
func _z_range(piece: Node3D) -> Vector2:  # from local transforms: it may not be in the tree yet
	var lo := INF
	var hi := -INF
	for mesh: MeshInstance3D in piece.find_children("*", "MeshInstance3D", true, false):
		var box := mesh.get_aabb()
		var xf := mesh.transform
		var up := mesh.get_parent()
		while up != piece and up is Node3D:
			xf = (up as Node3D).transform * xf
			up = up.get_parent()
		xf = piece.transform * xf
		for i in 8:
			var z := (xf * box.get_endpoint(i)).z
			lo = minf(lo, z)
			hi = maxf(hi, z)
	return Vector2(lo, hi) if lo <= hi else Vector2(piece.position.z, piece.position.z)


## The top a blocking thing holds what falls on it at: its squares' ground, else its own top.
func _top_of(piece: Node3D, keys: Array) -> float:
	var top := -INF
	for k: Vector2i in keys:
		if walk_map.heights.has(k):
			top = maxf(top, float(walk_map.heights[k]))
	return top if top > -INF else _z_range(piece).y


## Whether a monster no script holds is near enough to be sent to break `piece`.
func _foes_free_near(piece: Node3D) -> bool:
	for foe: Node3D in world_actors:
		if is_instance_valid(foe) and foe.get_meta("creature", false) and foe.visible and _foe(foe) \
				and not foe.get_meta("dead", false) and not foe.get_meta("ai_off", false) \
				and _flat_distance(foe.position, piece.position) <= BREAK_CALL:
			return true
	return false


func _gone_from_way(piece: Node3D) -> void:
	for b: Dictionary in blockers:
		if b["piece"] == piece:
			b["gone"] = true
			_sync_blocker(b)


## Is `piece` one of the things that block the walk map (the wagon across Tristram's west road)?
func _blocks_way(piece: Node3D) -> bool:
	return blockers.any(func(b: Dictionary) -> bool: return b["piece"] == piece)


## A blocking thing a script kills (ActorKill "Barricade" as the summoner's wave comes): the foes near
## walk up to it and beat on it, and it breaks after BREAK_TIME of that (or BREAK_WAIT if none comes);
## then its squares are walkable. Our staging of the game's one call.
const BREAK_REACH := 14.0   # game units (ours)
const BREAK_CALL := 90.0    # foes this near are sent to it (ours)
const BREAK_TIME := 2.5     # seconds (ours)
const BREAK_WAIT := 15.0    # seconds (ours)


func _break_when_reached(g: Object, piece: Node3D) -> void:
	piece.set_meta("blocks", true)  # being broken: once
	var beaten := 0.0
	var waited := 0.0
	while is_instance_valid(piece) and waited < BREAK_WAIT and beaten < BREAK_TIME:
		await get_tree().create_timer(0.25).timeout
		if not is_instance_valid(piece):
			return
		waited += 0.25
		var at_it := 0
		for foe: Node3D in world_actors:
			if not foe.get_meta("creature", false) or not foe.visible or not _foe(foe) or foe.get_meta("dead", false):
				continue
			if foe.get_meta("ai_off", false):  # one a script holds (Cain's skeletons) waits for its orders
				continue
			var d := piece.position - foe.position
			var far := Vector2(d.x, d.y).length()
			if far <= BREAK_REACH:
				at_it += 1
				foe.remove_meta("go_to")
				if _now() >= float(foe.get_meta("next_swing", 0.0)):
					foe.set_meta("next_swing", _now() + 1.2)
					var s := foe.basis.x.length()
					_turn_to(foe, atan2(d.y, d.x))
					_act_once(g, foe, TAG_ATTACK, false, 0.05, false)
			elif far <= BREAK_CALL and not foe.has_meta("go_to"):
				foe.set_meta("go_to", piece.position - Vector3(d.x, d.y, 0).normalized() * (BREAK_REACH * 0.6))
		if at_it > 0:
			beaten += 0.25
	if not is_instance_valid(piece):
		return
	_gone_from_way(piece)
	_fall_apart(g, piece)
	_scatter(piece)


## A broken thing's pieces fly apart (ours: the game breaks it with physics, its death animation moves
## only a few bones): each mesh slides outward from the middle, tips over and drops, then after
## REMAINS_TIME the remains sink into the ground and are hidden.
const SCATTER_SPEED := Vector2(3.0, 6.0)   # sideways, game units a second (least, most)
const SCATTER_LIFT := Vector2(2.0, 6.0)    # upwards
const REMAINS_TIME := 6.0


## Its meshes fly apart (Physics): over ground they land and lie, REMAINS_TIME later the remains sink
## and are hidden; over nothing (a bridge that gave way) they fall away.
func _scatter(piece: Node3D) -> void:
	physics.space = piece.get_parent() as Node3D
	var to_game := physics.space.global_transform.affine_inverse()
	for mesh: MeshInstance3D in piece.find_children("*", "MeshInstance3D", true, false):
		var box := mesh.get_aabb()
		var centre := box.get_center()
		var at: Vector3 = to_game * (mesh.global_transform * centre)
		var out := Vector3(at.x - piece.position.x, at.y - piece.position.y, 0.0)
		out = out.normalized() if out.length() > 0.01 else Vector3(randf_range(-1, 1), randf_range(-1, 1), 0).normalized()
		var scale := (to_game.basis * mesh.global_transform.basis).get_scale()
		var size := box.size * scale
		physics.drop(mesh, out * randf_range(SCATTER_SPEED.x, SCATTER_SPEED.y) + Vector3(0, 0, randf_range(SCATTER_LIFT.x, SCATTER_LIFT.y)),
				Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)).normalized() * randf_range(1.0, 4.0),
				0.5 * minf(size.x, minf(size.y, size.z)), centre)
	var sink := create_tween()
	sink.tween_interval(REMAINS_TIME)
	sink.tween_property(piece, "position:z", -SINK_DEPTH, SINK_TIME).as_relative()
	sink.tween_callback(_hide_fallen.bind(piece))


## A thing broken: the game breaks it with physics (its Death is one frame, "_Ragdoll"), so its
## pieces (the bones under its root) fly from the blow, turn and fall to the ground (Physics). With
## fewer than two pieces it plays Death, then Dead.
const SHATTER_SPEED := Vector2(4.0, 9.0)   # sideways, game units a second (least, most)
const SHATTER_LIFT := Vector2(4.0, 10.0)   # upwards


## `as_it_stands`: from the pose it holds now (a trap at the end of its fall), not its Death's first.
## `throw`: its pieces fly from the blow; else they are let go as they are (rocks a script lets fall,
## ground that gives way). Its ragdoll (Appearance collision shapes, .phy) says which bones are pieces
## (those with a shape of some mass), where each piece's centre is and how it behaves; without one,
## every bone but the roots is a piece. `landed(at)` at each piece's first landing. False when it has
## no skeleton to break (it plays Death, then Dead).
func _shatter(g: Object, piece: Node3D, as_it_stands := false, throw := true, landed := Callable()) -> bool:
	var skel := piece.find_children("*", "Skeleton3D", true, false)
	var sk: Skeleton3D = skel[0] if not skel.is_empty() else null
	if sk == null or sk.get_bone_count() < 2:
		_fall_apart(g, piece)
		return false
	var rd := _ragdoll_of(piece)
	var shaped: Array = rd.get("bones", [])
	if shaped.size() != sk.get_bone_count():
		shaped = []
	var order: Array = []
	var depth := {}
	var roots := 0
	for b in sk.get_bone_count():
		if sk.get_bone_parent(b) < 0:
			roots += 1
	for b in sk.get_bone_count():
		var d := 0
		var p := sk.get_bone_parent(b)
		while p >= 0:
			d += 1
			p = sk.get_bone_parent(p)
		depth[b] = d
		if not shaped.is_empty():
			if bool((shaped[b] as Dictionary).get("piece", false)):
				order.append(b)
		elif d > 0 or roots > 1:  # many roots: each is a loose piece (the candle stands)
			order.append(b)
	if order.is_empty():
		_fall_apart(g, piece)
		return false
	order.sort_custom(func(x: int, y: int) -> bool: return int(depth[x]) < int(depth[y]))
	var player := _actor_player(piece)
	if not as_it_stands:
		_act_once(g, piece, TAG_DEATH, true, 0.05, false)  # the broken pose the game starts from
	get_tree().create_timer(0.0 if as_it_stands else 0.07).timeout.connect(func() -> void:
		if not is_instance_valid(piece) or not is_instance_valid(sk):
			return
		player.stop(true)
		player.active = false
		physics.space = piece.get_parent() as Node3D
		var to_game := physics.to_game_of(sk)
		var from_hero := piece.position - walker.position if walker != null else Vector3.ZERO
		from_hero.z = 0.0
		var parts: Array = []
		for b: int in order:
			var info: Dictionary = shaped[b] if not shaped.is_empty() else {}
			var centre: Vector3 = info.get("centre", Vector3.ZERO)
			var pose := sk.get_bone_global_pose(b)
			var at: Vector3 = to_game * (pose * centre)
			var out := Vector3(at.x - piece.position.x, at.y - piece.position.y, 0.0)
			out = out.normalized() if out.length() > 0.01 else Vector3(randf_range(-1, 1), randf_range(-1, 1), 0).normalized()
			var axis := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)).normalized()
			var part := {"bone": b, "centre": centre}
			if throw:
				if from_hero.length() > 0.01:
					out = (out + from_hero.normalized() * 0.8).normalized()  # away from the blow
				part["velocity"] = (out * randf_range(SHATTER_SPEED.x, SHATTER_SPEED.y)
						+ Vector3(0, 0, randf_range(SHATTER_LIFT.x, SHATTER_LIFT.y))) * float(info.get("velocity", 1.0))
				part["spin"] = axis * randf_range(2.0, 7.0)
			else:  # let go: a nudge apart, a slow turn
				part["velocity"] = out * randf_range(0.0, 1.5)
				part["spin"] = axis * randf_range(0.3, 1.2)
			if info.has("half"):
				var scale := (to_game.basis * pose.basis).get_scale().x
				part["low"] = float(info["half"]) * scale
				part["reach"] = float(info["reach"]) * scale
				part["mass"] = float(info["mass"])
			parts.append(part)
		physics.drop_bones(sk, parts, 0.25, landed, rd.get("mat", {}), rd.get("joints", []) if not shaped.is_empty() else []))
	return true


## An actor's ragdoll and physics, read once: per bone {piece (a shape with mass), centre (its main
## shape's, bone space), half (its height above its lowest point, bone units), reach (how far its
## mass spreads, bone units), mass (volume times density), velocity (factor)}, its joints (as
## Physics.drop_bones takes them) and its .phy's behaviour (Physics.material). Empty when the actor
## has neither.
var ragdolls := {}
const RAGDOLL_ALLOWED := 0x3
func _ragdoll_of(piece: Node3D) -> Dictionary:
	var actor := String(piece.get_meta("actor", ""))
	if actor.is_empty():
		return {}
	if ragdolls.has(actor):
		return ragdolls[actor]
	var out := {}
	var g := _native_game()
	if g != null:
		var info: Dictionary = g.call("actor_info", actor)
		var phy := String(info.get("physics", ""))
		if not phy.is_empty():
			out["mat"] = Physics.material(g.call("physics_info", phy))
		var app := String(info.get("appearance", ""))
		var rd: Dictionary = g.call("ragdoll", app) if not app.is_empty() else {}
		var bones: Array = []
		for bd: Dictionary in rd.get("bones", []):
			var best := {}
			for sh: Dictionary in bd["shapes"]:
				if float(sh["density"]) > 0.0 and (best.is_empty() or int(sh["degrade"]) < int(best["degrade"])):
					best = sh
			if best.is_empty():
				bones.append({"piece": false})
				continue
			var centre: Vector3
			var half: float
			var reach: float
			var volume: float
			match int(best["type"]):
				0:
					centre = best["p1"]
					half = float(best["radius"])
					reach = half
					volume = 4.0 / 3.0 * PI * pow(half, 3.0)
				1:
					centre = ((best["p1"] as Vector3) + (best["p2"] as Vector3)) * 0.5
					half = float(best["radius"])
					var length := (best["p1"] as Vector3).distance_to(best["p2"])
					reach = half + length * 0.5
					volume = PI * half * half * length + 4.0 / 3.0 * PI * pow(half, 3.0)
				_:
					centre = best["centroid"]
					var verts: PackedVector3Array = best["vertices"]
					var box := AABB(verts[0], Vector3.ZERO) if not verts.is_empty() else AABB()
					for v: Vector3 in verts:
						box = box.expand(v)
					half = 0.5 * minf(box.size.x, minf(box.size.y, box.size.z))
					reach = (box.size.x + box.size.y + box.size.z) / 6.0
					volume = float(best["volume"])
			var speeds := 0.0  # the bone's velocity factor: the mean of its shapes' (braki 69)
			for sh: Dictionary in bd["shapes"]:
				speeds += float(sh["velocity"])
			bones.append({"piece": true, "centre": centre, "half": half, "reach": reach,
					"velocity": speeds / float((bd["shapes"] as Array).size()),
					"mass": maxf(volume * float(best["density"]), 0.0001)})
		if bones.any(func(b: Dictionary) -> bool: return b["piece"]):
			out["bones"] = bones
			# whether its Appearance lets it ragdoll (braki 69: structure flag 2; the reader names bit 1
			# "can ragdoll" and 2 "partial", so either is taken, ours)
			out["allowed"] = (int(rd.get("flags", 0)) & RAGDOLL_ALLOWED) != 0
			var joints: Array = []  # each bone's joint to its other bone, then the loops'
			var given: Array = []
			for bd: Dictionary in rd.get("bones", []):
				given.append_array(bd["joints"])
			given.append_array(rd.get("loops", []))
			for c: Dictionary in given:
				var a := int(c["bone1"])
				var b := int(c["bone2"])
				if a < 0 or b < 0 or a >= bones.size() or b >= bones.size() or int(c["type"]) < 0 or int(c["type"]) > 4:
					continue
				var frame: Transform3D = c["frame"]
				var f1: Transform3D = c["frame1"]
				var f2: Transform3D = c["frame2"]
				joints.append({"type": int(c["type"]), "a": a, "b": b, "anchor_a": f1.origin, "anchor_b": f2.origin,
						"frame_a": f1.basis, "frame_b": f2.basis,
						"axis": (frame.basis.inverse() * (c["twist_axis"] as Vector3)).normalized(),  # model space to the joint's
						"cone": float(c["cone"]), "twist_low": float(c["twist_low"]), "twist_high": float(c["twist_high"]),
						"hinge_low": float(c["hinge_low"]), "hinge_high": float(c["hinge_high"]),
						"friction": float(c["friction"]), "strength": float(c["strength"])})
			out["joints"] = joints
	ragdolls[actor] = out
	return out


## The .phy behaviour of a piece's actor (Physics.material), the defaults when it has none.
func _physics_of(piece: Node3D) -> Dictionary:
	return _ragdoll_of(piece).get("mat", {})


## Plays a thing's Death, then rests it Dead. False when it has none.
func _fall_apart(g: Object, piece: Node3D) -> bool:
	var fall := _act_once(g, piece, TAG_DEATH, true, 0.05, false)
	if fall < 0.0:
		return false
	if piece.get_meta("creature", false) and piece.get_meta("posed", false) \
			and _act_animation(g, piece, TAG_DEAD).is_empty() and _ragdoll_falls(piece):
		return true  # a creature whose death the game leaves to its physics (as monsters')
	get_tree().create_timer(fall + 0.05).timeout.connect(func() -> void:
		if is_instance_valid(piece):
			_act_once(g, piece, TAG_DEAD, true, 0.1, false))
	return true


## A script's one-off animation (QActorAnim): played once, then the piece rests. False when none.
func play_scripted_once(piece: Node3D, tag: int) -> bool:
	var g := _native_game()
	if g == null:
		return false
	if _act_once(g, piece, tag, false, 0.1, false) >= 0.0:
		if piece.get_meta("in_place", false) and (tag in SPAWN_TAGS or tag >= TAG_SPAWN_FIRST and tag <= TAG_SPAWN_LAST):
			_enter_above_ground(piece)
		return true
	# a Spawn it has not: its Getting Summoned, else another way in (the blacksmith's wife's zombie,
	# the villagers', the inn's: asked for Spawn 1 as they turn, they have Getting Summoned, the skinny
	# zombies' plain rise rather than their crawl out of the ground)
	if tag in SPAWN_TAGS or tag >= TAG_SPAWN_FIRST and tag <= TAG_SPAWN_LAST:
		for other: int in [TAG_GETTING_SUMMONED] + SPAWN_TAGS:
			if other != tag and _act_once(g, piece, other, false, 0.1, false) >= 0.0:
				if piece.get_meta("in_place", false):
					_enter_above_ground(piece)
				return true
	return false


## A creature put out in another's place (one it turns into) does not come out of the ground, as the
## other stood there: its way in starts where its body is first half up (the blacksmith's wife's
## zombie rises from a crouch, as she was bent over; ours: the half is our choice).
const RISE_ENTRY := 0.5
const RISE_STEP := 0.1


func _enter_above_ground(piece: Node3D) -> void:
	var player := _actor_player(piece)
	var skels := ModelLoader.find_all(piece, "Skeleton3D")
	if skels.is_empty() or not player.is_playing():
		return
	var skel := skels[0] as Skeleton3D
	var anim := player.get_animation(player.current_animation)
	if anim == null:
		return
	var tops := PackedFloat32Array()
	var t := 0.0
	while t < anim.length:
		tops.append(_posed_height(piece, skel, anim, t))
		t += RISE_STEP
	var full := _posed_height(piece, skel, anim, anim.length)  # as it stands at the end
	for i: int in tops.size():
		if tops[i] >= full * RISE_ENTRY:
			if i > 0:
				player.seek(i * RISE_STEP, true)
			return


## How high a skeleton's body is over its piece's feet at `t` of `anim`: its bones' mean height (its
## highest may be a helper that never moves). The pose is set here; the player sets its own after.
func _posed_height(piece: Node3D, skel: Skeleton3D, anim: Animation, t: float) -> float:
	for tr: int in anim.get_track_count():
		var bone := skel.find_bone(String(anim.track_get_path(tr).get_concatenated_subnames()))
		if bone < 0:
			continue
		match anim.track_get_type(tr):
			Animation.TYPE_POSITION_3D:
				skel.set_bone_pose_position(bone, anim.position_track_interpolate(tr, t))
			Animation.TYPE_ROTATION_3D:
				skel.set_bone_pose_rotation(bone, anim.rotation_track_interpolate(tr, t))
			Animation.TYPE_SCALE_3D:
				skel.set_bone_pose_scale(bone, anim.scale_track_interpolate(tr, t))
	var to_piece := piece.global_transform.affine_inverse() * skel.global_transform
	var sum := 0.0
	for b: int in skel.get_bone_count():
		sum += (to_piece * skel.get_bone_global_pose(b).origin).z
	return sum / maxi(skel.get_bone_count(), 1)


func _actor_player(piece: Node3D) -> AnimationPlayer:
	var player := piece.get_node_or_null("Idle") as AnimationPlayer
	if player == null:
		player = AnimationPlayer.new()
		player.name = "Idle"
		piece.add_child(player)
		player.root_node = player.get_path_to(piece)
	return player


func _on_act_finished(anim_name: StringName, piece: Node3D) -> void:
	if not String(anim_name).begins_with("act/") or not is_instance_valid(piece) or piece.get_meta("holds", false):
		return
	if piece.get_meta("serving", false) and _act_once(_native_game(), piece, TAG_SELLING_IDLE, false, 0.15, false) >= 0.0:
		return  # serving the hero: back to Selling Idle, again and again while the window is open
	_rest(piece)


## Sends an actor back to its standing animation (or, with none, its bind pose).
func _rest(piece: Node3D) -> void:
	piece.set_meta("acting", false)
	piece.set_meta("holds", false)
	var player := _actor_player(piece)
	if player.has_animation(&"idle"):
		player.play(&"idle", BLEND_TIME)
	else:
		player.stop()
		var skel := ModelLoader.find_all(piece, "Skeleton3D")
		if not skel.is_empty():
			(skel[0] as Skeleton3D).reset_bone_poses()


## Only the actors near what the camera looks at are animated (the rest hold their pose), checked
## four times a second: a whole town has hundreds.
## The world runs (particles, standing animations, wandering, flickering lights) only while the camera is
## pinned to the hero, and only within LIVE_REACH of it; with the camera free it all waits where it is
## until the camera is pinned again. With no hero, it runs around the camera's target.
const LIVE_REACH := 120.0
var live := true


func _update_live() -> void:
	var now := walker == null or camera.following
	ParticleSystem.live = now
	ParticleSystem.centre = camera.target
	ParticleSystem.reach = LIVE_REACH
	if now == live:
		return
	live = now
	players_checked = 1.0  # the animations follow at once
	if model == null:
		return
	for n: Node in model.find_children("*", "", true, false):
		if n is GPUParticles3D:
			(n as GPUParticles3D).speed_scale = 1.0 if live else 0.0
		elif n is Light3D and n.get_script() != null:  # a flickering lantern
			n.set_process(live)


func _update_world_players(delta: float) -> void:
	players_checked += delta
	if world_players.is_empty() or players_checked < 0.25:
		return
	players_checked = 0.0
	var reach := minf(camera.distance * 1.2, LIVE_REACH)
	var reach2 := reach * reach
	var at := camera.target
	for p in world_players:
		var piece := p.get_parent() as Node3D
		# an actor playing a picked animation keeps playing it wherever the camera is
		var on := live and piece.global_position.distance_squared_to(at) < reach2
		if not on:
			on = piece.get_meta("acting", false)
		if p.active != on:
			p.active = on


## The minimum of a light path's first node, or `fallback` when the path has none.
static func _first_node(state: Dictionary, path: String, fallback: Variant) -> Variant:
	var nodes: Array = state.get(path, {}).get("nodes", [])
	return nodes[0]["min"] if not nodes.is_empty() else fallback


## A stored rotation as a basis (normalised; a zero quaternion as none).
static func _basis_of(q: Quaternion) -> Basis:
	return Basis.IDENTITY if q.length_squared() < 1e-12 else Basis(q.normalized())


## The placed actors whose models come when the camera comes near: [piece, appearance, actor (its
## template's key), its standing (and walking) animations' library or null, listed in world_actors,
## position (game space), scale]. Ours: a bog's or a forest's thousands of swaying plants and critters
## made at once took seconds of its loading; now only those about the hero are, the rest as the camera
## comes (FILL_BUDGET a frame).
var far_pieces: Array = []
var far_next := 0  # where the next frame's look along far_pieces starts
const FILL_REACH := 170.0  # game units from the camera's target (at least: 1.5 times its distance)
const FILL_LOOK := 400     # far pieces looked at a frame
const FILL_BUDGET := 3000  # microseconds of putting models in a frame


## Whether a placed actor's model may come later: one that only stands where it is placed or sways
## there (a plant, a rock, a cart) or a critter wandering about its place (a bog's thousands of flies,
## snakes and centipedes), and that nothing asks for by its model meanwhile: no monster, no portal or
## gizmo, no trap, nothing attached to it, no script, scene or group of its own.
func _filled_later(g: Object, actor: String, a: Array, m: Dictionary) -> bool:
	if a[4] and not a[13] or a[10] or a[11] or int(a[12]) >= 0 or not (a[7] as Array).is_empty() \
			or not (a[8] as Array).is_empty() or not (a[9] as Array).is_empty() or not (a[6] as Array).is_empty():
		return false
	var tags: Dictionary = m.get("tags", {})
	for t: int in [0x80208, 0x85000, 0x85001, 0x85002, 0x85003, 0x85004, 0x80f04, 0x8020e, 0x8020f]:
		if tags.has(t):  # its scripts, its scene (a conductor's), its groups (d3sno's tag names)
			return false
	var name := actor.get_file().to_lower()
	return not (name.contains("trap") or bool(traps.call("_spec", g, actor)[0]))


## Each frame: the far pieces within reach of the camera's target get their models, nearest first
## among those looked at, within FILL_BUDGET.
func _fill_far_step() -> void:
	if far_pieces.is_empty() or camera == null or not is_instance_valid(far_pieces[0][0]) \
			or not (far_pieces[0][0] as Node3D).is_inside_tree():
		return
	var root := (far_pieces[0][0] as Node3D).get_parent() as Node3D
	if root == null:
		return
	_fill_far(root.to_local(camera.target), maxf(FILL_REACH, camera.distance * 1.5), FILL_BUDGET)


## The far pieces within `reach` of `at` (game space) get their models: all of them with no
## `budget`, else as many as `budget` microseconds allow (FILL_LOOK of them looked at).
func _fill_far(at: Vector3, reach: float, budget := -1) -> void:
	var t0 := Time.get_ticks_usec()
	var reach2 := reach * reach
	var look := far_pieces.size() if budget < 0 else mini(FILL_LOOK, far_pieces.size())
	var g := _native_game()
	var i := far_next if budget >= 0 else 0
	while look > 0 and not far_pieces.is_empty():
		look -= 1
		if i >= far_pieces.size():
			i = 0
		var e: Array = far_pieces[i]
		if not is_instance_valid(e[0]):
			far_pieces[i] = far_pieces.back()
			far_pieces.pop_back()
			continue
		if (e[5] as Vector3).distance_squared_to(at) > reach2:
			i += 1
			continue
		far_pieces[i] = far_pieces.back()
		far_pieces.pop_back()
		_fill_piece(g, e)
		if budget >= 0 and Time.get_ticks_usec() - t0 > budget:
			break
	far_next = i


## `piece`'s model put in now when it is still to come (a script moving, hiding or speaking through
## it wherever the camera is).
func fill_piece(piece: Node3D) -> void:
	if piece == null or not piece.has_meta("far"):
		return
	for i in far_pieces.size():
		if far_pieces[i][0] == piece:
			var e: Array = far_pieces[i]
			far_pieces[i] = far_pieces.back()
			far_pieces.pop_back()
			_fill_piece(_native_game(), e)
			return


## A far piece's model put in: the template's copy's nodes moved under the piece (which stays the node
## all hold), its standing animation started.
func _fill_piece(g: Object, e: Array) -> void:
	var piece: Node3D = e[0]
	piece.remove_meta("far")
	var copy := _world_piece(g, String(e[1]), [], String(e[2]))
	if copy == null:
		return
	for n: Node in copy.find_children("*", "", true, false):
		n.owner = null  # (made from a pack, owned by the copy freed below)
	for c: Node in copy.get_children():
		copy.remove_child(c)
		piece.add_child(c)
	copy.free()
	if bool(piece.get_meta("creature", false)):
		_move_body(piece)
	if e[3] != null:
		_start_world_player(piece, e[3])
		var lib: AnimationLibrary = e[3]
		if lib.has_animation(&"walk"):  # a critter: it wanders about its place on the walkable ground
			var w := {"piece": piece, "player": world_players.back(), "home": e[5],
					"path": PackedVector3Array(), "rest": randf() * 4.0, "area": -1, "scale": e[6]}
			var key: Vector2i = walk_map.nearest_walkable(e[5], 2) if walk_map != null else Vector2i.ZERO
			if walk_map != null and walk_map.heights.has(key):
				w["area"] = walk_map.component[key]
				wanderers.append(w)
	if not bool(e[4]) and not ModelLoader.find_all(piece, "Skeleton3D").is_empty():
		world_actors.append(piece)


## The meshes kept for copying are outside the scene tree: freed by hand.
func _free_world_pieces() -> void:
	for piece in world_pieces.values():
		if piece != null:
			(piece as Node).free()
	world_pieces = {}
	world_packs = {}
	physics.clear()
	lightmapped.clear()
	below_veils.clear()
	below_height = INF


## A copy of the dressed mesh of an appearance (`key`: the actor, so each actor keeps its look), read
## once per world session; null when there is none or it cannot be read.
func _world_piece(g: Object, app: String, looks: Array, key := "", armour := -1, hair := -1) -> Node3D:
	if app.is_empty():
		return null
	key = app if key.is_empty() else key
	var template := _piece_template(g, app, looks, key, armour, hair)
	if template == null:
		return null
	# copied again and again (a bog's thousands of reeds): packed once, then made from the pack, about
	# three times quicker than duplicating the tree (the same nodes, properties and metadata)
	var pack: Variant = world_packs.get(key)
	if pack is PackedScene:
		return (pack as PackedScene).instantiate() as Node3D
	var copy := template.duplicate() as Node3D
	if pack == null:
		world_packs[key] = false  # copied once: packed if copied again
	elif pack is bool and not pack:
		for n: Node in copy.find_children("*", "", true, false):
			n.owner = copy
		var packed := PackedScene.new()
		world_packs[key] = packed if packed.pack(copy) == OK else true  # true: duplicated always
	return copy


## The kept model _world_piece copies (`key`: app when empty), made when first asked; null when unreadable.
func _piece_template(g: Object, app: String, looks: Array, key := "", armour := -1, hair := -1) -> Node3D:
	key = app if key.is_empty() else key
	if not world_pieces.has(key):
		world_pieces[key] = _native_dressed(g, app, looks, true, armour, hair)
	return world_pieces[key]


## Look `look` on a mesh read directly: each part gets its diffuse texture, decoded by the native
## module; a part whose material is not drawn in that look is hidden. Returns the parts textured.
## `alpha`: a texture with transparent pixels is drawn blended (the overlays of a location's ground).
func _texture_native_parts(g: Object, info: Dictionary, look: int, root: Node = null, alpha := false,
		depth_pre_pass := false, only_bare := false) -> int:
	var by_node := {}
	for part: Dictionary in info.get("parts", []):
		by_node[ModelLoader.joint_key(part["node"])] = part
	var done := 0
	# the model's own parts only: attached meshes hang under its skeleton and reuse node names
	var meshes: Array = part_nodes if root == null else ModelLoader.find_all(root, "MeshInstance3D")
	for mi: MeshInstance3D in meshes:
		if mi == null:
			continue
		var part: Dictionary = by_node.get(ModelLoader.joint_key(String(mi.name)), {})
		if not String(part.get("surface", "")).is_empty():
			mi.set_meta("surface", part["surface"])  # what is walked on it (surface_at)
		var diffuse: PackedStringArray = part.get("diffuse", PackedStringArray())
		if not mi.visible or look >= diffuse.size() or diffuse[look].is_empty() or mi.mesh == null:
			continue
		if only_bare and (mi.mesh.get_surface_count() == 0 or mi.get_surface_override_material(0) != null):
			continue  # textured already
		if _is_placeholder_texture(diffuse[look]):
			mi.visible = false  # an editor's stand-in, not drawn in the game
			continue
		var texture: Texture2D = texture_cache.get(diffuse[look])
		if texture == null:
			texture = _texture_ready(g, diffuse[look])
			if texture == null:
				continue
			texture_cache[diffuse[look]] = texture
		var slots: Array = part.get("slots", [])
		var look_slots: Dictionary = slots[look] if look < slots.size() else {}
		var shaders: PackedStringArray = part.get("shader", PackedStringArray())
		var shader := shaders[look] if look < shaders.size() else ""
		mi.set_meta("shader", shader)  # the game's shader map name, for looking into a location
		if shader.to_lower().begins_with("scene_invisible"):
			# scene_invisible_floor and the like are not drawn (our reading of the name): the moors'
			# fog tops, 200 m sheets 30 m up, stood as hard-edged white planes over the ground
			mi.visible = false
			continue
		mi.set_meta("diffuse", diffuse[look])
		mi.set_meta("slots", look_slots)
		var scrolling: Array = part.get("scrolling", [])
		mi.set_meta("scrolling", scrolling[look] if look < scrolling.size() else {})
		if look_slots.has(LIGHTMAP_SLOT):
			# a lightmapped part's shadows are in the lightmaps already, so only the actors cast them
			# live: the scene casting them again cost about 10 ms a frame of the town on an integrated
			# GPU (Intel UHD 620), 16 fps against 20 (ground only: no gain, the buildings cost it)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var tilings: Array = part.get("tiling", [])
		var look_tiling: Dictionary = tilings[look] if look < tilings.size() else {}
		mi.set_meta("tiling", look_tiling)
		# a shader map named scene_opaque... is opaque whatever the diffuse's alpha holds: on the
		# layered grounds (scene_opaque_5_layer_floor and the like) that alpha is not an opacity, and
		# reading it as one dropped the ground of trOUT_TownAttack (our reading of the names)
		var see_through := _has_alpha(diffuse[look], texture) and not shader.to_lower().begins_with("scene_opaque")
		var scrolls: Array = part.get("scrolling", [])
		var material: Material = _layered_material(g, look_slots, scrolls[look] if look < scrolls.size() else {}) 				if alpha and look_slots.has(LAYER_SLOTS[0][0]) and shader.to_lower().begins_with("actor_") 				and not shader.to_lower().contains("opaque") else null  # an opaque one (Cain's skin) is not light added
		if material == null and alpha and _is_blended_ground(shader):
			material = _ground_material(g, texture, look_slots, shader, true)
		if material == null and alpha:
			material = _location_material(g, shader, texture, look_slots)
		if material == null and alpha and _is_water(diffuse[look], look_slots):
			material = _water_shader_material(texture, false)
		if material == null and alpha and look_slots.has(LIGHTMAP_SLOT) and _is_layered_ground(shader, look_slots):
			material = _ground_material(g, texture, look_slots, shader)
		if material == null and alpha and look_slots.has(LIGHTMAP_SLOT):
			material = _lightmapped_material(g, texture, look_slots[LIGHTMAP_SLOT], see_through,
					shader.to_lower().begins_with("scene_foliage"))
			if material is ShaderMaterial and shader.to_lower().contains("weather_deform"):
				material.set_shader_parameter("sway", FOLIAGE_SWAY)  # our own size, see the shader
		if material == null:
			var plain := StandardMaterial3D.new()
			plain.albedo_texture = texture
			plain.metallic = 0.0
			if alpha and see_through:
				plain.transparency = (BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS if depth_pre_pass
						else BaseMaterial3D.TRANSPARENCY_ALPHA)
			material = plain
		for s in mi.mesh.get_surface_count():
			mi.set_surface_override_material(s, material)
		done += 1
	return done


## Water in a location: a material with a river mask in texture slot 55 (seen on every river of
## Tristram), or whose diffuse slot holds a water normal map (LargeWater_NM_trOut and the like),
## made for the game's own water shader: the test when the part's shader map has no name we know
## (`_location_material` goes by that name first). That shader is not described in d3sno, so this is
## a stand-in of our own (`viewer/water.gdshader`).
const LAYERED_SHADER := preload("res://viewer/layered.gdshader")
## ShaderTex (d3sno f58_enums): DIFFUSE_LAYER_1..4 with ALPHA_LAYER_1..4.
const LAYER_SLOTS := [[11, 12], [13, 14], [15, 16], [17, 42]]


## An actor's material in layers (shader map actor_..., a diffuse layer 1 in its slots: the town
## portal's frame and clouds; the layered grounds, scene_..., keep their own path), drawn by
## our own layered shader (viewer/layered.gdshader); null when no layer's textures can be read.
func _layered_material(g: Object, slots: Dictionary, scrolls: Dictionary) -> Material:
	var m := ShaderMaterial.new()
	m.shader = LAYERED_SHADER
	var diffuse: Array[Texture2D] = []
	var alphas: Array[Texture2D] = []
	var duv: Array[Vector4] = []
	var auv: Array[Vector4] = []
	var in_red: Array[bool] = []
	var greys: Array[bool] = []
	var uv_of := func(slot: int) -> Vector4:
		var s: Dictionary = scrolls.get(slot, {})
		var scale: Vector2 = s.get("scale", Vector2.ONE)
		var speed: Vector2 = s.get("speed", Vector2.ZERO) * 60.0  # per tick
		return Vector4(scale.x if scale.x != 0.0 else 1.0, scale.y if scale.y != 0.0 else 1.0, speed.x, speed.y)
	for pair: Array in LAYER_SLOTS:
		if not slots.has(pair[0]) or not slots.has(pair[1]):
			continue
		var d := _cached_texture(g, slots[pair[0]])
		var a := _cached_texture(g, slots[pair[1]])
		if d == null or a == null:
			continue
		diffuse.append(d)
		alphas.append(a)
		duv.append(uv_of.call(pair[0]))
		auv.append(uv_of.call(pair[1]))
		in_red.append(not _has_alpha(slots[pair[1]], a))
		greys.append(_is_grey(d))
	if diffuse.is_empty():
		return null
	while diffuse.size() < 4:
		diffuse.append(diffuse[0]); alphas.append(alphas[0]); duv.append(duv[0]); auv.append(auv[0]); in_red.append(in_red[0])
		greys.append(greys[0])
	m.set_shader_parameter("layers", LAYER_SLOTS.filter(func(p: Array) -> bool: return slots.has(p[0]) and slots.has(p[1])).size())
	m.set_shader_parameter("diffuse_tex", diffuse)
	m.set_shader_parameter("alpha_tex", alphas)
	m.set_shader_parameter("diffuse_uv", duv)
	m.set_shader_parameter("alpha_uv", auv)
	m.set_shader_parameter("alpha_in_red", in_red)
	m.set_shader_parameter("grey", greys)
	if slots.has(ALPHA_SLOT):
		var mask := _cached_texture(g, slots[ALPHA_SLOT])
		if mask != null:
			m.set_shader_parameter("mask_tex", mask)
			m.set_shader_parameter("use_mask", true)
			m.set_shader_parameter("mask_uv", uv_of.call(ALPHA_SLOT))
			m.set_shader_parameter("mask_in_red", not _has_alpha(slots[ALPHA_SLOT], mask))
	return m


## A texture with no colour: red, green and blue within 0.08 of each other (block compression shifts
## a grey by about 0.04) at 64 sampled points.
static func _is_grey(texture: Texture2D) -> bool:
	if texture.has_meta("grey"):
		return bool(texture.get_meta("grey"))
	return _image_grey(texture.get_image())


## A decoded texture made ready to draw (mipmaps), with what the materials ask of it (transparent
## pixels, no colour) read from the image in memory: reading a texture's image back from the GPU
## for that cost about 10 s of a town's 45 s build on an integrated GPU.
static func _uploaded(image: Image) -> ImageTexture:
	var alpha := image.detect_alpha() != Image.ALPHA_NONE
	var grey: Variant = null if image.is_compressed() else _image_grey(image)  # compressed: asked when needed
	image.generate_mipmaps()
	var texture := ImageTexture.create_from_image(image)
	texture.set_meta("alpha", alpha)
	if grey != null:
		texture.set_meta("grey", grey)
	return texture


static func _image_grey(image: Image) -> bool:
	if image == null:
		return false
	if image.is_compressed():
		image = image.duplicate()
		image.decompress()
	for i in 64:
		var c := image.get_pixel(int(i * 37) % image.get_width(), int(i * 53) % image.get_height())
		if maxf(absf(c.r - c.g), maxf(absf(c.g - c.b), absf(c.r - c.b))) > 0.08:
			return false
	return true


func _cached_texture(g: Object, name: String) -> Texture2D:
	if not texture_cache.has(name):
		texture_cache[name] = _texture_ready(g, name)
	return texture_cache[name]


const WATER_MASK_SLOT := 55
const ALPHA_SLOT := 19  # SHADERTEX_ALPHA
const LIGHTMAP_SLOT := 2  # SHADERTEX_LIGHTMAP
const LIGHTMAPPED_SHADER := preload("res://viewer/lightmapped.gdshader")
const LIGHTMAPPED_ALPHA_SHADER := preload("res://viewer/lightmapped_alpha.gdshader")
const FOLIAGE_SWAY := 3.0  # units of sway at a full weight (leaves reach about 0.4 to 1)
const LIGHTMAPPED_FOLIAGE_SHADER := preload("res://viewer/lightmapped_foliage.gdshader")
var lightmap_scales := {}         # lightmap texture name -> its V scale
var lightmapped: Array[ShaderMaterial] = []  # the location's materials with a lightmap
## The cloud banks of the chasms (scene_MistClouds, scene_SandStorm): seen below the ground the hero
## stands on, they fade out above it (from BELOW_CLEARANCE units over it, over 10 more), so a bank
## that hangs over the ground walked on does not cover it (ours: the game's shader is not described).
var below_veils: Array[ShaderMaterial] = []
const BELOW_CLEARANCE := 4.0
var below_height := INF
var lightmap_strength := 1.0
const WATER_SHADER := preload("res://viewer/water.gdshader")
const VEIL_SHADER := preload("res://viewer/veil.gdshader")
const SILHOUETTE_SHADER := preload("res://viewer/silhouette.gdshader")


## The hero's meshes get an overlay that shows them, whole and opaque in their own texture, through
## roofs, walls and branches (viewer/silhouette.gdshader).
## Its own body (an upright cylinder around it, from its meshes' bounds) does not hide it: kept up to
## date where it stands in `_process`.
var through: Array[ShaderMaterial] = []
var through_parts: Array[MeshInstance3D] = []  # the part each draws over


## The location's parts between the camera and the ground about the hero fade out, so a wall, an
## arch or a pillar on the camera's side does not hide where it walks (ours). A part is between when
## its bounds cut a line from the camera to the hero's chest or to the ground around it, and it does
## not hold that point itself (the floor under it), and it stands upright (a wall, an arch, a pillar:
## its height at least half its narrowest side, so ground on a slope does not) or lies wholly above
## the hero's head (a roof, an overhang); it fades in steps.
const FADE_EVERY := 0.1
const FADE_TO := 0.75           # the transparency of a part in the way
const FADE_STEP := 0.25         # per check
const FADE_NEAR := 140.0        # parts whose bounds lie farther than this from the hero are not tested
const FADE_RINGS := [12.0, 30.0]  # the ground around the hero: two rings of eight points
const FADE_UPRIGHT := 0.5       # only upright parts fade (walls, arches, pillars): height to narrowest side
const FADE_ABOVE := 6.0         # or parts whose bottom is this far above the hero's feet (roofs, overhangs)
var fade_left := 0.0
var fade_parts: Array[MeshInstance3D] = []
var fade_boxes: Array[AABB] = []
var fade_cells := {}  # Vector2i (global x and z, FADE_CELL units) -> the parts whose bounds reach in
const FADE_CELL := 32.0
var faded := {}  # MeshInstance3D -> its transparency now
## A part whose bounds hold the hero or a townsman near (a cellar's rock, a whole scene's dirt cap)
## is tested by its triangles: a ray from the camera to each, on a layer of their own (ours).
const FADE_LAYER := 1 << 18
const FADE_TALKERS := 40.0      # the townsfolk this near the hero are kept in sight too
const FADE_RAY_HITS := 6
var fade_bodies := {}  # MeshInstance3D -> its StaticBody3D (made the first time it is tested)


## The parts holding a target in their bounds that a ray from the camera to it meets (by their
## triangles): those hide it. Their collision is made the first time (seen from the next check on).
func _fade_by_rays(eye: Vector3, targets: Array[Vector3], holding: Array[MeshInstance3D], want: Dictionary) -> void:
	if holding.is_empty():
		return
	for mi: MeshInstance3D in holding:
		if not fade_bodies.has(mi) and mi.mesh != null:
			var shape := mi.mesh.create_trimesh_shape()
			var body := StaticBody3D.new()
			body.collision_layer = FADE_LAYER
			body.collision_mask = 0
			body.set_meta("fade_part", mi)
			if shape != null:
				shape.backface_collision = true
				var holder := CollisionShape3D.new()
				holder.shape = shape
				body.add_child(holder)
			mi.add_child(body)
			fade_bodies[mi] = body
	var space := camera.get_world_3d().direct_space_state
	for t: Vector3 in targets:
		var skip: Array[RID] = []
		for n in FADE_RAY_HITS:
			var q := PhysicsRayQueryParameters3D.create(eye, t, FADE_LAYER, skip)
			q.hit_back_faces = true
			var hit := space.intersect_ray(q)
			if hit.is_empty():
				break
			var body: Object = hit["collider"]
			if is_instance_valid(body) and body.has_meta("fade_part"):
				var part: Variant = body.get_meta("fade_part")  # not one of a world just left (freed)
				if is_instance_valid(part) and fade_bodies.has(part):
					want[part] = true
			skip.append(hit["rid"])


## A scene's grass and bushes (shader maps named scene_foliage*): one mesh for all of a scene's plants,
## spread over the whole scene, so it never fades: faded whole, the plants all over the scene went and
## came back as the hero walked (ours).
static func _is_foliage(mi: MeshInstance3D) -> bool:
	return String(mi.get_meta("shader", "")).to_lower().begins_with("scene_foliage")


## A part laid as layered ground (shader maps named *_layer*: the scene's floor and its banks).
static func _is_terrain(mi: MeshInstance3D) -> bool:
	return String(mi.get_meta("shader", "")).to_lower().contains("_layer")


func _fade_between() -> void:
	if walker == null or not is_instance_valid(walker) or not walker.is_inside_tree() or camera == null \
			or current_hero.is_empty() or fade_parts.is_empty():
		for mi: MeshInstance3D in faded.keys():
			if is_instance_valid(mi):
				mi.transparency = 0.0
		faded.clear()
		return
	if fade_boxes.size() != fade_parts.size():
		fade_boxes.clear()
		fade_cells.clear()
		for mi in fade_parts:
			var box := mi.global_transform * mi.get_aabb() if is_instance_valid(mi) and mi.is_inside_tree() else AABB()
			if box.size != Vector3.ZERO:  # in each cell (global x and z) its bounds cover
				for z in range(floori(box.position.z / FADE_CELL), floori(box.end.z / FADE_CELL) + 1):
					for x in range(floori(box.position.x / FADE_CELL), floori(box.end.x / FADE_CELL) + 1):
						if not fade_cells.has(Vector2i(x, z)):
							fade_cells[Vector2i(x, z)] = PackedInt32Array()
						fade_cells[Vector2i(x, z)].append(fade_boxes.size())
			fade_boxes.append(box)
	var eye := camera.global_position
	# the point the camera looks at, the middle of the screen: the hero while it follows him, what a
	# script turns it to otherwise (a scene's speaker, a boss coming); ours, the game's .obs files set
	# only the camera's distance and angles
	var at := camera.target
	var points: Array[Vector3] = [at + Vector3(0, 5, 0)]
	for r: float in FADE_RINGS:
		for k in 8:
			var a := TAU * k / 8.0
			points.append(at + Vector3(cos(a) * r, 2.0, sin(a) * r))
	var want := {}
	var targets: Array[Vector3] = [points[0]]  # the middle, and the townsfolk near it (one to talk to)
	for piece: Variant in _actors_near(at, FADE_TALKERS):  # (untyped: a piece freed since is skipped)
		if targets.size() > 6:
			break
		if is_instance_valid(piece) and (piece as Node3D).global_position.distance_squared_to(at) < FADE_TALKERS * FADE_TALKERS \
				and piece.is_visible_in_tree() and _talker(piece):
			targets.append((piece as Node3D).global_position + Vector3(0, 5, 0))
	var holding: Array[MeshInstance3D] = []
	# only the parts in the cells under the camera, the points and the targets: one that hides a point
	# or holds a target overlaps them (a bog's thousands of parts were each tested ten times a second)
	var area := AABB(eye, Vector3.ZERO)
	for p: Vector3 in points + targets:
		area = area.expand(p)
	var tried := {}
	for z in range(floori((area.position.z - 1.0) / FADE_CELL), floori((area.end.z + 1.0) / FADE_CELL) + 1):
		for x in range(floori((area.position.x - 1.0) / FADE_CELL), floori((area.end.x + 1.0) / FADE_CELL) + 1):
			for i: int in fade_cells.get(Vector2i(x, z), PackedInt32Array()):
				tried[i] = true
	var order: Array = tried.keys()
	order.sort()
	for i: int in order:
		var b: AABB = fade_boxes[i]
		if b.size == Vector3.ZERO or not is_instance_valid(fade_parts[i]):
			continue
		var c := b.get_center()
		if Vector2(c.x - at.x, c.z - at.z).length() - Vector2(b.size.x, b.size.z).length() * 0.5 > FADE_NEAR:
			continue
		if b.end.y < at.y + 4.0:  # floors and low things hide nothing
			continue
		var wide := b.grow(0.5)
		for t: Vector3 in targets:
			if wide.has_point(t):
				holding.append(fade_parts[i])
				break
		if b.size.y < FADE_UPRIGHT * minf(b.size.x, b.size.z) and b.position.y < at.y + FADE_ABOVE:
			continue  # ground, a slope, a bush: lies flat (a roof or an overhang, wholly above the hero, fades)
		if _is_terrain(fade_parts[i]) and b.position.y < at.y + FADE_ABOVE:
			continue  # a layered ground down a steep bank (the Highlands' river) is no wall: faded, the void showed
		for p: Vector3 in points:
			if not b.grow(0.5).has_point(p) and b.intersects_segment(eye, p) != null:
				want[fade_parts[i]] = true
				break
	_fade_by_rays(eye, targets, holding, want)
	for mi: MeshInstance3D in want:
		if not faded.has(mi):
			faded[mi] = 0.0
	for mi: MeshInstance3D in faded.keys():
		if not is_instance_valid(mi):
			faded.erase(mi)
			continue
		var t: float = move_toward(float(faded[mi]), FADE_TO if want.has(mi) else 0.0, FADE_STEP)
		mi.transparency = t
		if t <= 0.0:
			faded.erase(mi)
		else:
			faded[mi] = t


func _show_through(piece: Node3D) -> void:
	through = []
	through_parts = []
	# its own cylinder measured in the world (the shader's units; the model is z-up inside, scaled by
	# its class): from its feet to the top of its meshes' bounds
	var top := 0.0
	for mesh: Node in piece.find_children("*", "MeshInstance3D", true, false):
		var mi := mesh as MeshInstance3D
		var overlay := ShaderMaterial.new()  # one per part: each with the part's own texture
		overlay.shader = SILHOUETTE_SHADER
		var texture := _albedo_of(mi)
		if texture != null:
			overlay.set_shader_parameter("albedo_tex", texture)
			overlay.set_shader_parameter("use_albedo", true)
		mi.material_overlay = overlay
		through.append(overlay)
		through_parts.append(mi)
		if piece.is_inside_tree():
			top = maxf(top, (mi.global_transform * mi.get_aabb()).end.y - piece.global_position.y)
	var height := (top if top > 0.0 else 9.0) + 0.5
	for overlay: ShaderMaterial in through:
		overlay.set_shader_parameter("hero_reach", height * 0.35 + 0.5)  # its arms' span (ours)
		overlay.set_shader_parameter("hero_height", height)


## A part's colour texture, as its material holds it; null when none.
static func _albedo_of(mi: MeshInstance3D) -> Texture2D:
	var m: Material = mi.get_surface_override_material(0) if mi.mesh != null and mi.mesh.get_surface_count() > 0 else null
	if m == null:
		m = mi.material_override
	if m is BaseMaterial3D:
		return (m as BaseMaterial3D).albedo_texture
	if m is ShaderMaterial:
		for p in ["albedo_tex", "diffuse_tex"]:
			var v: Variant = (m as ShaderMaterial).get_shader_parameter(p)
			if v is Texture2D:
				return v
			if v is Array and not (v as Array).is_empty() and v[0] is Texture2D:
				return v[0]
	return null



## A check box for the mist, fog and cloud surfaces of a location (drawn by our own reading).
func _veil_box(root: Node3D) -> void:
	var veils: Array[MeshInstance3D] = []
	for mi: MeshInstance3D in ModelLoader.find_all(root, "MeshInstance3D"):
		var sh := String(mi.get_meta("shader", "")).to_lower()
		if sh.begins_with("scene_mistclouds") or sh.begins_with("scene_sandstorm") or sh.contains("fogplanes"):
			veils.append(mi)
	if veils.is_empty():
		return
	var box := CheckBox.new()
	box.text = "Mist, fog and clouds (%d)" % veils.size()
	box.button_pressed = true
	box.toggled.connect(func(on: bool) -> void:
		for mi in veils:
			mi.visible = on)
	world_box.add_child(box)


## The material of a location's part whose shader map (its name, as the game names it) draws water,
## mist, clouds or edges that fade out (`viewer/water.gdshader`, `viewer/veil.gdshader`), or null
## for the others. How the game draws them is not described: these are our own stand-ins.
func _location_material(g: Object, shader: String, texture: Texture2D, slots: Dictionary) -> Material:
	var name := shader.to_lower()
	if name.begins_with("scene_river_scum"):
		# the scum on a river or a bog's pools: its slot holds a colour (x1_Bog_Algae_02), not a water
		# normal map; read as one, it gave the bogs' pools black (our reading of the name)
		var scum := StandardMaterial3D.new()
		scum.albedo_texture = texture
		scum.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		scum.cull_mode = BaseMaterial3D.CULL_DISABLED
		scum.metallic = 0.0
		scum.roughness = 0.9
		return scum
	if name.begins_with("scene_river") or name.begins_with("scene_large_water"):
		return _water_shader_material(texture, true)
	var veil := ShaderMaterial.new()
	veil.shader = VEIL_SHADER
	veil.set_shader_parameter("albedo_tex", texture)
	if name.begins_with("scene_transparent_5_layer") and slots.has(ALPHA_SLOT):
		var mask := _game_texture(g, slots[ALPHA_SLOT])
		if mask == null:
			return null
		veil.set_shader_parameter("mask_tex", mask)
		veil.set_shader_parameter("use_mask", true)
		veil.set_shader_parameter("opacity", 0.9)
		veil.set_shader_parameter("drift", Vector2(0.0, -0.45))  # a waterfall's streaks fall
		veil.set_shader_parameter("soft", 1.0)
	elif name.begins_with("scene_fogplanes") or name.begins_with("scene_interactive_fogplanes"):
		# mist and spray (at the foot of the waterfalls): two samples drifting apart, so it boils
		veil.set_shader_parameter("drift", Vector2(0.04, 0.03))
		veil.set_shader_parameter("churn", Vector2(-0.035, 0.05))
		veil.set_shader_parameter("opacity", 0.35)  # several overlap
		veil.set_shader_parameter("soft", 4.0)
		veil.set_shader_parameter("near_fade", 15.0)
	elif name.begins_with("scene_mistclouds") or name.begins_with("scene_sandstorm"):
		# banks of cloud in the chasms, opaque in their middle: faint, so the ground shows through
		veil.set_shader_parameter("use_texture_alpha", false)
		veil.set_shader_parameter("opacity", 0.12 if name.begins_with("scene_sandstorm") else 0.25)
		veil.set_shader_parameter("drift", Vector2(0.006, 0.004))
		veil.set_shader_parameter("soft", 12.0)
		veil.set_shader_parameter("near_fade", 20.0)
		below_veils.append(veil)
	elif name.begins_with("scene_vertalpha"):
		pass  # the texture's alpha and the vertex alpha only
	else:
		return null
	return veil


func _water_shader_material(normal_map: Texture2D, vertex_alpha: bool) -> ShaderMaterial:
	var water := ShaderMaterial.new()
	water.shader = WATER_SHADER
	water.set_shader_parameter("normal_tex", normal_map)
	water.set_shader_parameter("vertex_alpha", vertex_alpha)
	return water


## A location's part with its lightmap (`viewer/lightmapped.gdshaderinc`), or null when the
## lightmap cannot be read.
func _lightmapped_material(g: Object, texture: Texture2D, lightmap_name: String, see_through: bool,
		foliage := false) -> Material:
	var lightmap := _game_texture(g, lightmap_name)
	if lightmap == null:
		return null
	if not lightmap_scales.has(lightmap_name):
		var read: Variant = _ahead_take("tinfo:" + lightmap_name)  # a helper's reading, else read here
		var tinfo: Dictionary = read if read is Dictionary and not (read as Dictionary).is_empty() \
				else g.call("texture_info", lightmap_name)
		var scale := float(tinfo.get("lightmap_v_scale", 0.0))
		lightmap_scales[lightmap_name] = scale if scale != 0.0 else 1.0  # d3sno Draw.uv2: 0 means 1
	var m := ShaderMaterial.new()
	m.shader = LIGHTMAPPED_FOLIAGE_SHADER if foliage and see_through else (
			LIGHTMAPPED_ALPHA_SHADER if see_through else LIGHTMAPPED_SHADER)
	m.set_shader_parameter("albedo_tex", texture)
	m.set_shader_parameter("lightmap_tex", lightmap)
	m.set_shader_parameter("lightmap_v_scale", lightmap_scales[lightmap_name])
	m.set_shader_parameter("lightmap_strength", lightmap_strength)
	lightmapped.append(m)
	return m


const GROUND_LAYERS_SHADER := preload("res://viewer/ground_layers.gdshader")
const GROUND_LAYERS_BLEND_SHADER := preload("res://viewer/ground_layers_blend.gdshader")


## pink.tex: the editor's stand-in colour (the gizmos' rings, a posed WoodWraith left in the Highlands'
## river scenes as a solid magenta tree): a part drawn only with it is not shown (our reading of it).
static func _is_placeholder_texture(name: String) -> bool:
	return String(name).get_file().get_basename().to_lower() == "pink"


## A specular map ("..._spec" by its name) put in a ground's layer or side slot (the Highlands' rivers
## have RockWall_*_spec in slots 12 to 15): not a colour, so the layer is left out and the base shows
## there; drawn as one it laid near-black patches on the grass (our reading of the names).
static func _is_spec_map(name: String) -> bool:
	return String(name).get_file().get_basename().to_lower().ends_with("_spec")


## A layered ground that fades into what is around it by its vertex alpha (scene_vertalpha*_5_layer*,
## a sub-scene's patch of ground): drawn as one (ground_layers_blend.gdshader), not as a veil of its
## base texture alone, which left a dark square on the Highlands.
static func _is_blended_ground(shader: String) -> bool:
	var name := shader.to_lower()
	return name.begins_with("scene_vertalpha") and name.contains("_layer")
const GROUND_LAYER_SLOTS := [11, 13, 15, 17]  # SHADERTEX_DIFFUSE_LAYER_1..4
## How often the layered ground's textures repeat over a scene (ours: the game's shader constants are
## not in the data; 16 puts a 512 texel ground texture over about 15 units, near the texel size of the
## props beside it).
const GROUND_TILING := 16.0
const GROUND_SIDE_SLOTS := [12, 14]  # the side textures of the first two layers on the _sideproj grounds
const SCENE_UV_SIZE := 120.0  # world units over which a ground part's first coordinate runs 0 to 1 (measured on Tristram's scenes)


## A location's ground laid in layers by its world mask (the shader map's name says 5_layer and the
## part has the mask and a layer); not a see-through one (the waterfalls' scene_transparent_5_layer).
static func _is_layered_ground(shader: String, slots: Dictionary) -> bool:
	var name := shader.to_lower()
	return (name.contains("5_layer") and not name.begins_with("scene_transparent") and slots.has(ALPHA_SLOT)
			and GROUND_LAYER_SLOTS.any(func(s: int) -> bool: return slots.has(s)))


## The layered ground (`viewer/ground_layers.gdshader`), or null when its mask or lightmap cannot be read.
func _ground_material(g: Object, texture: Texture2D, slots: Dictionary, shader := "", blend := false) -> Material:
	var m: ShaderMaterial = null
	if slots.has(LIGHTMAP_SLOT):
		m = _lightmapped_material(g, texture, slots[LIGHTMAP_SLOT], false) as ShaderMaterial
	elif blend:  # a patch with no lightmap of its own: unlit by one
		m = ShaderMaterial.new()
		m.set_shader_parameter("albedo_tex", texture)
		m.set_shader_parameter("lightmap_strength", 0.0)
	var mask := _game_texture(g, slots[ALPHA_SLOT]) if slots.has(ALPHA_SLOT) else null
	if m == null or (mask == null and not blend):
		return m
	m.shader = GROUND_LAYERS_BLEND_SHADER if blend else GROUND_LAYERS_SHADER
	if mask != null:  # none: the base alone (the mask's default is black)
		m.set_shader_parameter("mask_tex", mask)
	var layers: Array[Texture2D] = []
	var has: Array[bool] = []
	for s: int in GROUND_LAYER_SLOTS:
		var t := _game_texture(g, slots[s]) if slots.has(s) and not _is_spec_map(slots[s]) else null
		layers.append(t if t != null else texture)
		has.append(t != null)
	m.set_shader_parameter("layer_tex", layers)
	m.set_shader_parameter("has_layer", has)
	m.set_shader_parameter("tiling", GROUND_TILING)
	if shader.to_lower().contains("sideproj"):
		var sides: Array[Texture2D] = []
		var has_side: Array[bool] = []
		for s: int in GROUND_SIDE_SLOTS:
			var t := _game_texture(g, slots[s]) if slots.has(s) and not _is_spec_map(slots[s]) else null
			sides.append(t if t != null else texture)
			has_side.append(t != null)
		m.set_shader_parameter("side_projection", true)
		m.set_shader_parameter("side_tex", sides)
		m.set_shader_parameter("has_side", has_side)
		m.set_shader_parameter("world_tiling", GROUND_TILING / SCENE_UV_SIZE)
	return m


## A texture of the game folder, decoded once.
func _game_texture(g: Object, name: String) -> Texture2D:
	if not texture_cache.has(name):
		var texture := _texture_ready(g, name)
		if texture == null:
			return null
		texture_cache[name] = texture
	return texture_cache[name]


static func _is_water(diffuse: String, slots: Dictionary) -> bool:
	var file := diffuse.get_file().to_lower()
	return slots.has(WATER_MASK_SLOT) or (file.contains("water") and file.contains("_nm"))


## Whether a decoded texture has transparent pixels (kept per name).
func _has_alpha(name: String, texture: Texture2D) -> bool:
	if not texture_alpha.has(name):
		texture_alpha[name] = bool(texture.get_meta("alpha")) if texture.has_meta("alpha") \
				else texture.get_image().detect_alpha() != Image.ALPHA_NONE
	return texture_alpha[name]


func _show_native_texture(name: String) -> void:
	var g := _native_game()
	if g == null:
		return
	var t0 := Time.get_ticks_msec()
	var image: Image = g.call("texture", name)
	if image == null:
		_status("%s: %s" % [name, g.call("get_error")])
		return
	var info: Dictionary = g.call("texture_info", name)
	_clear_model()
	tex_view.texture = ImageTexture.create_from_image(image)
	tex_view.visible = true
	info_label.text = "Texture %s
%d x %d, format %d, %d levels, %d faces
read and decoded in %d ms" % [
			name, image.get_width(), image.get_height(), int(info.get("format", -1)), int(info.get("levels", 0)),
			int(info.get("faces", 0)), Time.get_ticks_msec() - t0]
	_status(name)


func _fill_game_list() -> void:
	var needle := filter_edit.text.strip_edges().to_lower()
	var exported := {}
	if index != null:
		for entry: Dictionary in index.entries("acr"):
			exported[String(entry.get("name", ""))] = true
	for name: String in game.actors:
		if needle.is_empty() or name.to_lower().contains(needle):
			var row := item_list.add_item(("\u2713 " if exported.has(name) else "    ") + name)
			if exported.has(name):
				item_list.set_item_tooltip(row, "in the open export folder")
			shown.append(["game", name])
	if game.actors.is_empty():
		_status("press Load actor list (once per game folder; a few minutes)")
	else:
		_status("%d of %d game actors (\u2713 = exported). Double-click one to export and show it." % [shown.size(), game.actors.size()])


func _exported_handle(name: String) -> int:
	if index == null:
		return -1
	for entry: Dictionary in index.entries("acr"):
		if String(entry.get("name", "")) == name:
			return int(entry["handle"])
	return -1


func _start_work(label: String, job: Callable) -> bool:
	if worker != null:
		_status("busy: " + work_label)
		return false
	if not game.is_ready():
		_status("choose the game folder and the d3sno folder first")
		return false
	work_label = label
	work_started = Time.get_ticks_msec()
	worker = Thread.new()
	worker.start(job)
	return true


func _load_game_list() -> void:
	game.actors = []
	_start_work("listing the actors of the game folder", func() -> void:
		var answer := _server_request({"cmd": "list", "pattern": "*.acr"})
		if answer.get("ok", false):
			var listed: Array = []
			for n: String in answer["result"].get("names", []):
				listed.append(n.replace("/", "\\").get_slice("\\", n.replace("/", "\\").get_slice_count("\\") - 1).trim_suffix(".acr"))
			_list_done.call_deferred(listed, [])
			return
		var archives := game.archives()
		var names: Array = []
		var failed: Array = []
		for i in archives.size():
			var cmd := game.command(game.list_args(archives[i]))
			var out: Array = []
			var code := OS.execute(cmd[0], cmd[1], out, false)
			if code != 0:
				failed.append(String(archives[i]).get_file())
			names.append_array(GameCatalog.parse_list("".join(out)))
		_list_done.call_deferred(names, failed))


func _list_done(names: Array, failed: Array) -> void:
	worker.wait_to_finish()
	worker = null
	game.add_names(names)
	game.save_cache()
	_update_game_label()
	_fill_list()
	if not failed.is_empty():
		_status("listed %d actors; d3sno failed on %s" % [game.actors.size(), ", ".join(failed)])
	if args.has("load-list") and args.has("screenshot"):
		_screenshot.call_deferred(String(args["screenshot"]))


func _fetch_selected() -> void:
	var rows := item_list.get_selected_items()
	if rows.is_empty() or shown[rows[0]][0] != "game":
		_status("choose a game actor in the list first")
		return
	_fetch_actor(shown[rows[0]][1])


func _fetch_actor(name: String) -> void:
	var out_dir: String = index.root if index != null else String(_setting("export_dir", ""))
	if out_dir.is_empty():
		_status("open an export folder first (it may be an empty folder): the actor is added to it")
		return
	_start_work("exporting %s" % name, func() -> void:
		var answer := _server_request({"cmd": "export", "out": out_dir, "select": ["acr:" + name]})
		if answer.get("ok", false):
			_fetch_done.call_deferred(name, out_dir, 0, JSON.stringify(answer["result"]))
			return
		if answer.has("error") and use_server:
			_fetch_done.call_deferred(name, out_dir, 1, String(answer["error"]))
			return
		var cmd := game.command(game.export_args(name, out_dir))
		var out: Array = []
		var code := OS.execute(cmd[0], cmd[1], out, false)
		_fetch_done.call_deferred(name, out_dir, code, "".join(out)))


func _fetch_done(name: String, out_dir: String, code: int, text: String) -> void:
	worker.wait_to_finish()
	worker = null
	var result := GameCatalog.parse_export(text)
	if code != 0 or result.is_empty():
		_status("export of %s failed (d3sno exit code %d): %s" % [name, code, text.strip_edges().right(300)])
		if args.has("screenshot") and args.get("fetch") == name:
			_screenshot.call_deferred(String(args["screenshot"]))
		return
	var mode := mode_button.selected
	_open_export(out_dir, out_dir != String(args.get("export", "")))
	mode_button.select(mode)
	_fill_list()
	var handle := GameCatalog.exported_actor(result)
	if handle >= 0 and not attach_target.is_empty():
		_attach(attach_target, handle, name)
	elif handle >= 0:
		_show_actor(handle)
	_status("%s: %d files, %d unresolved links, %d skipped" % [name, result.get("files", []).size(),
			int(result.get("unresolved", 0)), int(result.get("skipped", 0))])
	if args.has("screenshot") and args.get("fetch") == name:
		_screenshot.call_deferred(String(args["screenshot"]))
	if args.has("attach"):
		_next_attach.call_deferred()


## A request to the long-running d3sno (on the worker thread). {} when the server cannot be used, so
## the caller runs d3sno once for this request instead (d3sno before 0.31 has no serve).
func _server_request(body: Dictionary) -> Dictionary:
	if not use_server:
		return {}
	if server == null:
		server = D3snoServer.new(game, ProjectSettings.globalize_path("user://d3sno_cache"))
	if not server.ready and not server.start():
		push_warning("d3sno serve unavailable, running d3sno once per request: " + server.failed)
		use_server = false
		return {}
	return server.request(body)


func _stop_server() -> void:
	if server != null:
		server.stop()
		server = null
	use_server = true


func _exit_tree() -> void:
	if worker != null:
		worker.wait_to_finish()
	_join_openers(true)
	_join_indexer()
	_join_navigation()
	if side_opener != null:
		side_opener.wait_to_finish()
	_stop_server()
	_free_world_pieces()


# --- attachments: helmets, shoulder pads, weapons, shields -----------------------------------------

## Pick what to attach at a hardpoint: the list switches to the game actors, filtered by a hint;
## the next actor picked there (exported first when needed) is attached instead of shown.
func _choose_attachment(hardpoint: String, hint: String) -> void:
	attach_target = hardpoint
	var mode := 2 if native_mesh.is_empty() else 5
	mode_button.select(mode)
	_on_mode_changed(mode)
	filter_edit.text = hint
	_fill_list()
	if mode == 5:
		_status("choose what to attach at %s: click an actor" % hardpoint)
	else:
		_status("choose what to attach at %s: click an exported actor, or double-click one to export it" % hardpoint)


func _attach(hardpoint: String, actor_handle: int, actor_name: String) -> void:
	attach_target = ""
	if model == null:
		_status("show a character first")
		return
	var hp := attachments.find(hardpoint)
	if hp.is_empty():
		_status("this appearance has no %s" % hardpoint)
		return
	var actor: Variant = index.read_json("acr", actor_handle)
	var app := ExportIndex.link(actor.get("links", {}).get("appearance")) if actor is Dictionary else []
	if app.is_empty() or not index.has("app", app[1]):
		_status("%s has no exported appearance" % actor_name)
		return
	var scene := ModelLoader.load_glb(index.path_of("app", app[1]))
	if scene == null:
		_status("the mesh of %s could not be read" % actor_name)
		return
	_place_attached(hardpoint, hp, scene, actor_name)


## An .app read directly in the look of highest weight among `looks` (an actor's [{"hash", "weight"}];
## look 0 when none matches): parts not drawn in it hidden, the rest textured. null when unreadable.
func _native_dressed(g: Object, app: String, looks: Array, alpha := false, armour := -1, hair := -1) -> Node3D:
	var made: Variant = _ahead_take("glb:" + app)
	var scene: Node3D = ModelLoader.scene_of_parsed(made) if made is Array \
			else ModelLoader.load_glb_buffer(g.call("appearance_glb", app, false))
	if scene == null:
		return null
	var ready_info: Variant = _ahead_take("info:" + app)
	var info: Dictionary = ready_info if ready_info is Dictionary else g.call("appearance_info", app)
	if not app_hardpoints.has(app):  # kept for the particles put on its hardpoints (_hardpoint_position)
		var by := {}
		for hp: Dictionary in info.get("hardpoints", []):
			by[int(hp["hash"])] = hp
		app_hardpoints[app] = by
	# A mesh with a skeleton (a character or a creature) blends with a depth pre-pass: blending one
	# mesh's triangles unsorted drew the hair at the back of a head over the face, and drawing it
	# opaque showed its fully clear parts (effect domes) as solid shapes.
	var skinned: bool = info.get("bones", []).size() > 1
	var look := Outfit.new()
	look.setup(_native_outfit_nodes(info), _native_outfit_json(info))
	var best_weight := -1
	for l: Dictionary in looks:
		var i := look.look_index(int(l.get("hash", -1)))
		if i >= 0 and int(l.get("weight", 0)) > best_weight:
			look.look_choice = i
			best_weight = int(l.get("weight", 0))
	if armour >= 0:  # each body slot in the highest component up to `armour` it has
		for slot: int in look.slots:
			for c: int in look.slots[slot]:
				if c <= armour:
					look.slot_choice[slot] = c
	if hair >= 0 and hair in look.hair_styles:
		look.hair_choice = hair
	var by_name := {}
	for mi: MeshInstance3D in ModelLoader.find_all(scene, "MeshInstance3D"):
		by_name[String(mi.name)] = mi
	for i in look.parts.size():
		var mi: MeshInstance3D = by_name.get(look.parts[i]["name"])
		if mi != null:
			mi.visible = look.is_drawn(i)
	_texture_native_parts(g, info, look.look_choice, scene, alpha, skinned)
	return scene


## An actor read directly, attached at `hardpoint`: its appearance in the actor's default look.
func _attach_native(hardpoint: String, actor: String) -> void:
	attach_target = ""
	var g := _native_game()
	if model == null or g == null:
		_status("show a character first")
		return
	var hp := attachments.find(hardpoint)
	if hp.is_empty():
		_status("this appearance has no %s" % hardpoint)
		return
	if not actor.contains(char(92)):
		actor = "Actor" + char(92) + actor + ".acr"
	var actor_info: Dictionary = g.call("actor_info", actor)
	var app := String(actor_info.get("appearance", ""))
	var label := actor.get_file().get_basename()
	if app.is_empty():
		_status("%s has no appearance" % label)
		return
	var scene := _native_dressed(g, app, actor_info.get("looks", []))
	if scene == null:
		_status("the mesh of %s could not be read: %s" % [label, g.call("get_error")])
		return
	_place_attached(hardpoint, hp, scene, label)


## Puts an attached mesh at its hardpoint: under the hardpoint's bone (following it) or the model.
func _place_attached(hardpoint: String, hp: Dictionary, scene: Node3D, actor_name: String) -> void:
	_detach(hardpoint)
	var holder_node := Node3D.new()
	holder_node.name = "Attached_" + hardpoint
	var b := Attachments.bone_of(skeleton, int(hp.get("bone", -1)))
	if b >= 0:
		var follow := BoneAttachment3D.new()
		follow.bone_idx = b
		skeleton.add_child(follow)
		follow.add_child(holder_node)
		holder_node.transform = Attachments.offset(skeleton, hp)
		attached[hardpoint] = {"name": actor_name, "node": follow}
	else:
		model.add_child(holder_node)
		holder_node.transform = Attachments.transform_of(hp)
		attached[hardpoint] = {"name": actor_name, "node": holder_node}
	holder_node.add_child(scene)
	if hardpoint == "hp_helm" and 1 in outfit.hair_styles:
		outfit.hair_choice = 1  # the hair as cut under a helmet
		_apply_outfit()
		_fill_outfit_ui()
	_fill_attach_ui()
	_status("attached %s at %s" % [actor_name, hardpoint])


func _detach(hardpoint: String) -> void:
	if attached.has(hardpoint):
		(attached[hardpoint]["node"] as Node).queue_free()
		attached.erase(hardpoint)


func _next_attach() -> void:
	if attach_queue.is_empty():
		if args.has("screenshot") and args.has("attach"):
			_screenshot.call_deferred(String(args["screenshot"]))
		return
	var job: Array = attach_queue.pop_front()
	attach_target = job[0]
	if not native_mesh.is_empty():
		_attach_native(job[0], job[1])
		_next_attach.call_deferred()
		return
	var handle := _exported_handle(job[1])
	if handle >= 0:
		_attach(job[0], handle, job[1])
		_next_attach.call_deferred()
	else:
		_fetch_actor(job[1])


func _fill_attach_ui() -> void:
	if attach_box == null:
		return
	for child in attach_box.get_children():
		child.queue_free()
	var slots := attachments.offered()
	if slots.is_empty():
		return
	var title := Label.new()
	title.text = "Attached"
	attach_box.add_child(title)
	for slot: Array in slots:
		var hardpoint: String = slot[0]
		var row := HBoxContainer.new()
		attach_box.add_child(row)
		var l := Label.new()
		l.text = slot[1]
		l.custom_minimum_size.x = 100
		row.add_child(l)
		var choose := Button.new()
		choose.text = attached[hardpoint]["name"] if attached.has(hardpoint) else "(none) choose..."
		choose.clip_text = true
		choose.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var hint: String = {"hp_helm": "helm_", "hp_left_shoulderpad": "shoulderpad", "hp_right_shoulderpad": "shoulderpad",
				"hp_shield": "shield_", "hp_quiver": "quiver"}.get(hardpoint, "")
		choose.pressed.connect(func() -> void: _choose_attachment(hardpoint, hint))
		row.add_child(choose)
		if attached.has(hardpoint):
			var clear := Button.new()
			clear.text = "x"
			clear.pressed.connect(func() -> void:
				_detach(hardpoint)
				_fill_attach_ui())
			row.add_child(clear)


# --- outfit --------------------------------------------------------------------------------------

func _setup_outfit(app_handle: int, meshes: Array) -> void:
	var glb := ExportIndex.read_glb_json(index.path_of("app", app_handle))
	var nodes: Array = []
	for node: Dictionary in glb.get("nodes", []):
		if node.has("mesh"):
			nodes.append(node)
	outfit = Outfit.new()
	outfit.setup(nodes, index.read_json("app", app_handle))
	var by_name := {}
	for mi: MeshInstance3D in meshes:
		by_name[String(mi.name)] = mi
	part_nodes.clear()
	for p: Dictionary in outfit.parts:
		part_nodes.append(by_name.get(p["name"]))
	if outfit.has_choices():
		_apply_outfit()
	_fill_outfit_ui()
	attachments = Attachments.new()
	attachments.setup(index.read_json("app", app_handle))
	_fill_attach_ui()


## The actor's look with the highest weight, when the export lists the actor's looks.
func _default_look(actor: Dictionary) -> void:
	var best := -1
	var best_weight := -1
	for look: Variant in actor.get("looks", []):
		if look is Dictionary and int(look.get("weight", 0)) > best_weight:
			var i := outfit.look_index(int(look.get("hash", -1)))
			if i >= 0:
				best = i
				best_weight = int(look.get("weight", 0))
	if best >= 0:
		outfit.look_choice = best
		_apply_outfit()
		_fill_outfit_ui()


func _apply_outfit() -> void:
	var top := parts_tree.get_root()
	var rows: Dictionary = {}
	if top != null:
		for row in top.get_children():
			rows[row.get_metadata(0)] = row
	for i in outfit.parts.size():
		var mi: MeshInstance3D = part_nodes[i] if i < part_nodes.size() else null
		if mi == null:
			continue
		mi.visible = outfit.is_drawn(i)
		if rows.has(mi):
			rows[mi].set_checked(0, mi.visible)
		if native_mesh.is_empty():
			_set_diffuse(mi, outfit.diffuse(i))
	if not native_mesh.is_empty() and _native_game() != null:
		native_textured = _texture_native_parts(_native_game(), native_info, outfit.look_choice)


func _set_diffuse(mi: MeshInstance3D, tex: Array) -> void:
	if mi.mesh == null or tex.is_empty() or not index.has("tex", tex[1]):
		return
	var texture: Texture2D = texture_cache.get(tex[1])
	if texture == null:
		var image := Image.load_from_file(index.path_of("tex", tex[1]))
		if image == null:
			return
		image.generate_mipmaps()
		texture = ImageTexture.create_from_image(image)
		texture_cache[tex[1]] = texture
	for s in mi.mesh.get_surface_count():
		var base := mi.mesh.surface_get_material(s) as BaseMaterial3D
		if base == null:
			continue
		var override := mi.get_surface_override_material(s) as BaseMaterial3D
		if override == null:
			override = base.duplicate() as BaseMaterial3D
			mi.set_surface_override_material(s, override)
		override.albedo_texture = texture


func _fill_outfit_ui() -> void:
	if outfit_box == null:
		return
	for child in outfit_box.get_children():
		child.queue_free()
	if not outfit.has_choices():
		return
	var title := Label.new()
	title.text = "Outfit"
	outfit_box.add_child(title)
	if outfit.looks.size() > 1:
		var names: Array = []
		for look: Dictionary in outfit.looks:
			names.append("%d  %s" % [int(look["index"]), Outfit.look_name(int(look["hash"]))])
		_outfit_option("Look", names, outfit.look_choice,
				func(i: int) -> void: outfit.look_choice = i)
	for slot: int in outfit.slots:
		var choices: Array = outfit.slots[slot]
		var names: Array = []
		for c: int in choices:
			names.append(Outfit.COMPONENT_NAMES.get(c, "component %d" % c))
		_outfit_option(Outfit.SLOT_NAMES.get(slot, "slot %d" % slot), names, choices.find(outfit.slot_choice[slot]),
				func(i: int) -> void: outfit.slot_choice[slot] = choices[i])
	if not outfit.hair_styles.is_empty():
		var names: Array = []
		for h: int in outfit.hair_styles:
			names.append(Outfit.HAIR_NAMES.get(h, "hair %d" % h))
		_outfit_option("Hair", names, outfit.hair_styles.find(outfit.hair_choice),
				func(i: int) -> void: outfit.hair_choice = outfit.hair_styles[i])


func _outfit_option(label: String, names: Array, selected: int, on_pick: Callable) -> void:
	var row := HBoxContainer.new()
	outfit_box.add_child(row)
	var l := Label.new()
	l.text = label
	l.custom_minimum_size.x = 60
	row.add_child(l)
	var option := OptionButton.new()
	option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	option.fit_to_longest_item = false
	for n: String in names:
		option.add_item(n)
	option.select(selected)
	option.item_selected.connect(func(i: int) -> void:
		on_pick.call(i)
		_apply_outfit())
	row.add_child(option)


# --- animation -----------------------------------------------------------------------------------

func _fill_anims(items: Array) -> void:
	anim_list.clear()
	anim_items = items
	for item: Dictionary in items:
		var label: String = item["name"]
		if not String(item["tag"]).is_empty():
			label = "%s: %s" % [item["tag"], label]
		if not String(item["map"]).is_empty() and item["map"] != "default":
			label += "  [%s]" % item["map"]
		var row := anim_list.add_item(label)
		if not item["exported"] or (skeleton == null and not item.get("world", false)):
			anim_list.set_item_disabled(row, true)
	if skeleton == null and not items.is_empty() and not items[0].get("world", false):
		_status("this mesh has no skeleton: animations cannot play")


func _play_anim(row: int) -> void:
	if row < 0 or row >= anim_items.size():
		return
	var item: Dictionary = anim_items[row]
	if item.get("world", false):
		_play_on_picked(item)
		return
	if skeleton == null:
		return
	if not item["exported"]:
		return
	if item.get("search", false):
		_search_native_actors()
		return
	if player != null:
		player.queue_free()
		player = null
	skeleton.reset_bone_poses()
	var bound: Dictionary
	var t0 := Time.get_ticks_msec()
	if item.get("native", false):
		var g := _native_game()
		var glb: PackedByteArray = g.call("animation_glb", item["path"], native_mesh) if g != null else PackedByteArray()
		if glb.is_empty():
			_status("%s: %s" % [item["name"], g.call("get_error") if g != null else "no game folder"])
			return
		bound = ModelLoader.bind_animations_from(ModelLoader.load_glb_buffer(glb), model, skeleton)
	else:
		bound = ModelLoader.bind_animations(index.path_of("ani", item["handle"]), model, skeleton)
	var animations: Dictionary = bound["animations"]
	if animations.is_empty():
		_status("animation %s has no track" % item.get("handle", item["name"]))
		return
	var library := AnimationLibrary.new()
	for anim_name: String in animations:
		library.add_animation(StringName(anim_name.validate_node_name().replace(",", "_").replace("[", "_")), animations[anim_name])
	player = AnimationPlayer.new()
	model.add_child(player)
	player.root_node = player.get_path_to(model)
	player.add_animation_library("", library)
	player.speed_scale = speed_slider.value
	player.play(library.get_animation_list()[0])
	play_button.text = "Pause"
	var note := "playing %s: %d tracks bound in %d ms" % [item["name"], bound["bound"], Time.get_ticks_msec() - t0]
	if not bound["unbound"].is_empty():
		note += ", %d joints without a bone" % bound["unbound"].size()
	if not bound["reparented"].is_empty():
		note += ", re-parented: %s" % ", ".join(bound["reparented"])
	_status(note)


func _toggle_play() -> void:
	if player == null:
		return
	if player.is_playing():
		player.pause()
		play_button.text = "Play"
	else:
		player.play()
		play_button.text = "Pause"


# --- scene and UI --------------------------------------------------------------------------------

func _build_scene() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.16, 0.17, 0.19)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(1, 1, 1)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)
	scene_env = env
	var sun := DirectionalLight3D.new()
	scene_sun = sun
	sun.rotation_degrees = Vector3(-50, 35, 0)
	sun.light_energy = 1.2
	sun.shadow_enabled = true
	# two cascades, not four: on an integrated GPU (Intel UHD 620) the town took about 5 ms less a frame
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-20, -145, 0)
	fill.light_energy = 0.35
	add_child(fill)
	holder = Node3D.new()
	holder.name = "Models"
	add_child(holder)
	camera = OrbitCamera.new()
	add_child(camera)
	camera.clicked.connect(_on_world_click)
	camera.right_clicked.connect(_on_world_right_click)
	camera.follow_changed.connect(func(on: bool) -> void:
		if is_instance_valid(follow_button):
			follow_button.set_pressed_no_signal(on)
		_status("camera pinned to the hero (C or the button unpins it)" if on
				else "camera free: drag or W/A/S/D to move it; C or the button pins it to the hero again"))
	camera.current = true


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	hover_label = Label.new()
	hover_label.visible = false
	hover_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hover_label.add_theme_font_size_override("font_size", 18)
	hover_label.add_theme_color_override("font_outline_color", Color.BLACK)
	hover_label.add_theme_constant_override("outline_size", 6)
	layer.add_child(hover_label)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)
	var hud_layer := CanvasLayer.new()  # above the side panels
	hud_layer.layer = 2
	add_child(hud_layer)
	hud = HudScript.new()
	hud.visible = false
	hud.slot_clicked.connect(func(i: int) -> void:
		if i == hud.POTION_SLOT:
			_drink_potion()
		else:
			_pick_slot_skill(i))
	hud.portal_clicked.connect(_open_portal)
	hud.panel_clicked.connect(func(which: String) -> void:  # the game bar's buttons
		if which == "skills":
			skills_panel.call("toggle")
		elif which == "inventory":
			inventory_panel.call("toggle")
		elif which == "quests":  # the game's journal button: the lore journal (journal.gd)
			journal.call("toggle_lore")
		elif which == "menu":
			menus.call("toggle_game_menu"))
	hud_layer.add_child(hud)
	quest_tracker = QuestTracker.new()
	hud.add_child(quest_tracker)
	journal = JournalScript.new()
	hud.add_child(journal)
	minimap = Minimap.new()
	minimap.set("main", self)
	hud.add_child(minimap)
	cutscene = Cutscene.new()
	cutscene.set("main", self)
	add_child(cutscene)
	videos_on = videos_on and DisplayServer.get_name() != "headless"
	_place_tracker()
	var menu_layer := CanvasLayer.new()  # above the bar
	menu_layer.layer = 3
	add_child(menu_layer)
	menus = MenusLib.new()
	menus.set("difficulty_names", DIFFICULTY_NAMES)  # for Select Hero's summary, before the levels are read
	menus.main = self
	menus.dev_tools_requested.connect(_toggle_dev_tools)
	menus.films_requested.connect(func() -> void:
		if cutscene != null:
			var endings := []
			for word: String in ["Barb", "Crusader", "DHunter", "Monk", "Necromancer", "WitchDoc", "Wiz"]:
				for sex: String in ["M", "F"]:
					endings.append("Cinematic_7_Outro_%s_%s" % [word, sex])
			cutscene.call("open_list", endings + ["D1_Outro_Warrior", "D1_Outro_Rogue"]))
	menus.quit_requested.connect(func() -> void:
		_save_hero()
		get_tree().quit())
	menus.hero_chosen.connect(_play_hero)
	menus.leaving.connect(_save_hero)
	menus.setting_changed.connect(_on_setting_changed)
	menus.env = scene_env
	menus.sun = scene_sun
	menu_layer.add_child(menus)
	# the game menu's settings and the options at the right are not hidden by the minimap and tracker
	var over: Array = [menus.get("game_menu"), menus.get("options")]
	for menu: Control in over:
		if menu != null:
			menu.visibility_changed.connect(func() -> void:
				var a := 1.0
				for m: Control in over:
					if m != null and m.visible:
						a = 0.0
				var game_tracker: Variant = quest_tracker.get("dialog") if quest_tracker != null else null
				for c: Variant in [minimap, minimap_frame, quest_tracker, game_tracker]:
					if c is CanvasItem and is_instance_valid(c):
						(c as CanvasItem).modulate.a = a)
	gameplay_box = menus.gameplay_box
	inventory_panel = InventoryLib.new()
	inventory_panel.main = self
	menu_layer.add_child(inventory_panel)
	shop_panel = ShopLib.new()
	shop_panel.main = self
	menu_layer.add_child(shop_panel)
	artisan_panel = ArtisanLib.new()
	artisan_panel.main = self
	menu_layer.add_child(artisan_panel)
	stash_panel = StashLib.new()
	stash_panel.main = self
	menu_layer.add_child(stash_panel)
	follower_panel = FollowerPanelLib.new()
	follower_panel.main = self
	menu_layer.add_child(follower_panel)
	skills_panel = SkillsPanelLib.new()
	skills_panel.main = self
	menu_layer.add_child(skills_panel)
	attributes_panel = AttributesLib.new()
	attributes_panel.main = self
	menu_layer.add_child(attributes_panel)
	paragon_panel = ParagonPanelLib.new()
	paragon_panel.main = self
	menu_layer.add_child(paragon_panel)
	cube_panel = KanaiCubeLib.new()
	cube_panel.main = self
	menu_layer.add_child(cube_panel)
	waypoint_panel = WaypointsLib.new()
	waypoint_panel.main = self
	waypoint_panel.chosen.connect(_travel_to_waypoint)
	menu_layer.add_child(waypoint_panel)

	tex_view = TextureRect.new()
	tex_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	tex_view.offset_left = 10
	tex_view.offset_right = -10
	tex_view.offset_top = 10
	tex_view.offset_bottom = -40
	tex_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex_view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tex_view.visible = false
	root.add_child(tex_view)

	dev_window = Window.new()
	dev_window.title = "Developer Tools (F10)"
	dev_window.size = Vector2i(1000, 760)
	dev_window.position = Vector2i(40, 60)
	dev_window.visible = false
	dev_window.close_requested.connect(func() -> void: dev_window.visible = false)
	layer.add_child(dev_window)
	var dev_back := ColorRect.new()  # the window's ground under the panels
	dev_back.color = Color(0.06, 0.045, 0.035)
	dev_back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dev_window.add_child(dev_back)
	dev_tabs = TabContainer.new()  # Browser, Info, World, Hero, Model
	dev_tabs.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dev_window.add_child(dev_tabs)
	var left := _panel(dev_tabs, true)
	left.get_parent().name = "Browser"
	var open_button := Button.new()
	open_button.text = "Open export folder…"
	open_button.pressed.connect(func() -> void: dir_dialog.popup_centered_ratio(0.6))
	left.add_child(open_button)
	export_label = Label.new()
	export_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	export_label.text = "No export folder open."
	left.add_child(export_label)
	mode_button = OptionButton.new()
	mode_button.add_item("Actors")
	mode_button.add_item("Meshes")
	mode_button.add_item("Game actors (export on demand)")
	mode_button.add_item("Game textures (read directly)")
	mode_button.add_item("Game meshes (read directly)")
	mode_button.add_item("Game actors (read directly)")
	mode_button.add_item("Game worlds (read directly)")
	mode_button.item_selected.connect(_on_mode_changed)
	left.add_child(mode_button)
	game_box = VBoxContainer.new()
	game_box.visible = false
	left.add_child(game_box)
	game_label = Label.new()
	game_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	game_box.add_child(game_label)
	var folders := HBoxContainer.new()
	game_box.add_child(folders)
	for spec: Array in [["Game folder...", func() -> void: game_dialog.popup_centered_ratio(0.6)],
			["d3sno folder...", func() -> void: d3sno_dialog.popup_centered_ratio(0.6)]]:
		var b := Button.new()
		b.text = spec[0]
		b.pressed.connect(spec[1])
		folders.add_child(b)
	build_button = OptionButton.new()
	for b: String in BUILDS:
		build_button.add_item(b)
	build_button.item_selected.connect(func(i: int) -> void:
		game.build = BUILDS[i]
		_set_setting("build", game.build)
		_stop_server()
		game.load_cache()
		_update_game_label()
		_fill_list())
	folders.add_child(build_button)
	var actions := HBoxContainer.new()
	game_box.add_child(actions)
	var load_button := Button.new()
	load_button.text = "Load actor list"
	load_button.pressed.connect(_load_game_list)
	actions.add_child(load_button)
	var fetch_button := Button.new()
	fetch_button.text = "Export and show"
	fetch_button.pressed.connect(_fetch_selected)
	actions.add_child(fetch_button)
	filter_edit = LineEdit.new()
	filter_edit.placeholder_text = "Filter by name or handle"
	filter_edit.text_changed.connect(func(_t: String) -> void: _fill_list())
	left.add_child(filter_edit)
	item_list = ItemList.new()
	item_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	item_list.item_selected.connect(_on_item_selected)
	item_list.item_activated.connect(func(row: int) -> void:
		if shown[row][0] == "game":
			_fetch_actor(shown[row][1]))
	left.add_child(item_list)

	var info := _dev_tab("Info")
	info_label = Label.new()
	info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(info_label)
	world_box = VBoxContainer.new()
	_dev_tab("World").add_child(world_box)
	hero_box = VBoxContainer.new()
	_dev_tab("Hero").add_child(hero_box)
	var travel := HBoxContainer.new()  # the waypoints: every one open, and the menu from anywhere
	var all_box := CheckBox.new()
	all_box.text = "All waypoints"
	all_box.toggled.connect(func(on: bool) -> void: waypoints_all = on)
	travel.add_child(all_box)
	var menu_button := Button.new()
	menu_button.text = "Waypoint menu"
	menu_button.pressed.connect(_open_waypoints)
	travel.add_child(menu_button)
	_dev_tab("Hero").add_child(travel)
	portal_config.main = self
	portal_config.build_tab(_dev_tab("Portals"))
	dev_console.main = self
	dev_console.build_tab(_dev_tab("Console"))
	dev_quests.main = self
	dev_quests.build_tab(_dev_tab("Quests"))
	traps.main = self
	var right := _dev_tab("Model")
	outfit_box = VBoxContainer.new()
	right.add_child(outfit_box)
	attach_box = VBoxContainer.new()
	right.add_child(attach_box)
	var parts_row := HBoxContainer.new()
	right.add_child(parts_row)
	var parts_title := Label.new()
	parts_title.text = "Parts"
	parts_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parts_row.add_child(parts_title)
	for pair: Array in [["All", true], ["None", false]]:
		var b := Button.new()
		b.text = pair[0]
		var on: bool = pair[1]
		b.pressed.connect(func() -> void: _set_parts(func(_i: int) -> bool: return on))
		parts_row.add_child(b)
	parts_tree = Tree.new()
	parts_tree.hide_root = true
	parts_tree.custom_minimum_size.y = 160
	parts_tree.item_edited.connect(_on_part_edited)
	right.add_child(parts_tree)
	var anim_title := Label.new()
	anim_title.text = "Animations"
	right.add_child(anim_title)
	anim_list = ItemList.new()
	anim_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	anim_list.custom_minimum_size.y = 220  # stays usable when the panel scrolls
	anim_list.item_selected.connect(_play_anim)
	right.add_child(anim_list)
	var row := HBoxContainer.new()
	right.add_child(row)
	play_button = Button.new()
	play_button.text = "Play"
	play_button.pressed.connect(_toggle_play)
	row.add_child(play_button)
	speed_slider = HSlider.new()
	speed_slider.min_value = 0.05
	speed_slider.max_value = 2.0
	speed_slider.step = 0.05
	speed_slider.value = 1.0
	speed_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	speed_slider.value_changed.connect(func(v: float) -> void: if player != null: player.speed_scale = v)
	row.add_child(speed_slider)
	time_label = Label.new()
	right.add_child(time_label)

	status_label = Label.new()
	status_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	status_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	status_label.grow_vertical = Control.GROW_DIRECTION_BEGIN  # up from its bottom line
	status_label.offset_top = -STATUS_LIFT[0]
	status_label.offset_bottom = -STATUS_LIFT[0]
	root.add_child(status_label)

	dir_dialog = FileDialog.new()
	dir_dialog.access = FileDialog.ACCESS_FILESYSTEM
	dir_dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	dir_dialog.title = "Choose a d3sno export folder"
	dir_dialog.dir_selected.connect(_open_export)
	layer.add_child(dir_dialog)
	game_dialog = _folder_dialog(layer, "Choose the game folder (the .cpk files)", func(dir: String) -> void:
		game.game_dir = dir
		_set_setting("game_dir", dir)
		_stop_server()
		game.load_cache()
		_update_game_label()
		_fill_list())
	d3sno_dialog = _folder_dialog(layer, "Choose the folder that holds the d3sno package", func(dir: String) -> void:
		game.d3sno_dir = dir
		_set_setting("d3sno_dir", dir)
		_stop_server()
		_update_game_label())


func _folder_dialog(layer: CanvasLayer, title: String, on_pick: Callable) -> FileDialog:
	var d := FileDialog.new()
	d.access = FileDialog.ACCESS_FILESYSTEM
	d.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	d.title = title
	d.dir_selected.connect(on_pick)
	layer.add_child(d)
	return d


## A scrolling tab of the developer tools window.
func _dev_tab(title: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = title
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	dev_tabs.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)
	return box


## A panel of the developer tools window: the left one (lists) 360 wide, the right one (the shown
## thing's boxes) taking the rest.
func _panel(parent: Control, left: bool) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 360
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if not left:
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(panel)
	var box := VBoxContainer.new()
	if left:
		panel.add_child(box)
		return box
	# the right panel scrolls when the window is too short for all of it (outfit, attachments,
	# parts and animations); in a tall window it fills the height and the animation list grows
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)
	return box


# --- helpers -------------------------------------------------------------------------------------

## A note for the viewer's status line only: a game being played (a hero chosen) does not show it.
func _viewer_status(text: String) -> void:
	if current_hero.is_empty():
		_status(text)


## The status line's bottom above the window's: the viewer's, and in a game above the skill bar
## (ours). A game's message goes after STATUS_KEEP seconds (ours), unless another took its place or it
## asks something (a gem waiting for its item).
const STATUS_LIFT := [28.0, 78.0]
const STATUS_KEEP := 4.0
var status_serial := 0


func _status(text: String) -> void:
	status_label.text = text
	print(text)
	var game := not current_hero.is_empty()
	var lift: float = STATUS_LIFT[1] if game else STATUS_LIFT[0]
	status_label.offset_top = -lift
	status_label.offset_bottom = -lift
	status_serial += 1
	if game and not text.is_empty() and not text.ends_with("?") and is_inside_tree():  # a question waits
		var serial := status_serial
		get_tree().create_timer(STATUS_KEEP).timeout.connect(func() -> void:
			if status_serial == serial and not current_hero.is_empty():
				status_label.text = "")


func _setting(key: String, default: Variant) -> Variant:
	var cfg := ConfigFile.new()
	return cfg.get_value("viewer", key, default) if cfg.load(SETTINGS) == OK else default


func _set_setting(key: String, value: Variant) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	cfg.set_value("viewer", key, value)
	cfg.save(SETTINGS)


static func _parse_args(list: PackedStringArray) -> Dictionary:
	var out := {}
	for arg in list:
		if arg.begins_with("--") and arg.contains("="):
			out[arg.substr(2, arg.find("=") - 2)] = arg.substr(arg.find("=") + 1)
	return out


func _screenshot(path: String) -> void:
	for i in 8:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("screenshot: ", path)
	get_tree().quit()
