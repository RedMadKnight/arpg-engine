# ARPG Engine (working name)

> **This project is for people who have bought Diablo III: Reaper of Souls.** It contains no game files; to play, you need the files of your own copy. If you enjoy the game and want to support the people who made it, [buy the original](https://diablo3.blizzard.com): they earned it.

An action RPG engine written from scratch in [Godot 4](https://godotengine.org) for the files of
Diablo III: Reaper of Souls, with developer tools to make your own version of the game: a complete
environment for creating your own games. Pointed at your own game copy, it is already a small game: the game's start screen and menus,
heroes created, saved and chosen, Act I's places built from the game's worlds (New Tristram, the
inn, Leah's room, Adria's hut, the cathedral laid out by our own generator), the story's quests,
scripts and scripted scenes run by our own Lua interpreter, monsters that think by their own AI
data and use their skills, combat, loot, experience and levels, conversations with voices, music
and sound, and a quest panel with the quests' rewards. Under it is a **model viewer** for any
actor (outfits, attachments, every animation) and a reader of the game's files written for this
engine (see "Reading the game files directly" below). The milestones at the end say how far each
part has come.

This repository holds code only. It contains no game content, and it is not affiliated with or
endorsed by any game publisher.

The engine takes its input in two ways. The first is an **export folder** written by
[d3sno](https://github.com/RedMadKnight/D3CPKUnpack) `export` from the user's own game copy:
glTF 2.0 meshes and animations, PNG textures and JSON records, listed in `manifest.json`.
That folder is game content. It stays on the user's computer and never goes into this
repository. The second is the game folder itself: the native module reads the `.cpk` archives
directly, with readers ported from d3sno (see "Reading the game files directly" below); locations,
navigation and collision are read only this way. The tests use only a synthetic export made by
`tests/make_fixture.py` (programmer art) and a synthetic archive made by `tests/make_cpk_fixture.py`.

## How to start

You need the `.cpk` archives of a game copy you own (the folder with `Act1.cpk`, `Common.cpk`,
`CoreCommon.cpk` and so on). The setup script does the rest. A PC copy's folder is opened
too, whether it keeps its data in CASC storage (patch 2.2.0 and later) or in `.mpq` archives (before), but
the engine has not been tried on a real one yet (see "CASC storage" and "MPQ archives" below).

**Windows**: double-click `setup.cmd` (or run `setup.cmd -GameDir "D:\Games\Diablo III\CPKs"`)
and give it the folder of the `.cpk` files. It:

1. checks that the folder holds the game's archives;
2. downloads Godot 4.7.2 from its GitHub release into `tools/godot/` and checks its SHA-512;
3. fetches godot-cpp into `native/godot-cpp` (with git, or as an archive of the pinned commit);
4. finds Visual Studio's C++ tools and CMake, and offers to install them with `winget` when they are
   missing (Visual Studio 2022 Build Tools, about 6 GB; CMake);
5. builds the native module into `bin/`;
6. imports the project;
7. writes `start-game.cmd`, which starts the game with your folder, and starts it.

From then on, start the game with `start-game.cmd`. `setup.ps1 -Rebuild` builds the native module
again (after a pull that changes `native/`), and `-NoLaunch` leaves the game closed.

**Linux** (x86_64): install `curl unzip cmake g++ git` (Debian/Ubuntu: `sudo apt install curl unzip
cmake g++ git`; Fedora: `sudo dnf install curl unzip cmake gcc-c++ git`), then run `./setup.sh` (or `./setup.sh --game /path/to/CPKs`). It does the same
steps and writes `start-game.sh`. Its options are `--rebuild` and `--no-launch`.

The downloaded Godot and the launchers are not committed: the launchers hold your folder's path.
In the game, **Start Game**, **Create New Hero**, then play. F10 opens **Developer Tools**.

## Requirements

- [Godot 4.7](https://godotengine.org/download) (standard build, no .NET needed), on Windows or Linux.
- For your own game content: Python 3.10 or later and [d3sno](https://github.com/RedMadKnight/D3CPKUnpack)
  0.32 or later, with the `.cpk` archives of a game copy you own.

## Quick start

**The game.** Start `godot --path .`, open **Developer Tools** (F10), set the **Game folder** on the
Browser tab (the folder with your `.cpk` files) and close it; from then on the viewer starts as the
game: **Start Game**, **Create New Hero**, then play. The native module must be built (see
"Reading the game files directly").

**The model viewer** (an export folder written by d3sno):

1. Make an empty folder for the export, for example `~/arpg_export`.
2. Start the viewer: `godot --path . -- --export=<that folder>`.
3. In the list mode at the top left choose **Game actors (export on demand)**. Set the **Game
   folder** (your `.cpk` files) and the **d3sno folder** (the folder that holds the `d3sno` package),
   and press **Load actor list** once. For example:

   | Setting | Choose | Example |
   |---|---|---|
   | Game folder | the folder whose files are `Act1.cpk`, `Act2.cpk`, `Common.cpk` and so on | `D:\Games\Diablo III\romfs\CPKs` (a Switch copy) |
   | d3sno folder | the folder that **contains** the `d3sno` folder, not the `d3sno` folder itself | `C:\src\D3CPKUnpack` (a clone of the d3sno repository) |
   | Build | the console the `.cpk` files come from | `switch`, `ps3` or `x360` |

   The viewer saves these settings, so you set them only once.
4. Type a name in the filter and double-click an actor. The viewer exports it into your folder and
   shows it. Choose an animation on the right and press **Play**.

## Making an export

```
python -m d3sno export <folder with the .cpk files> --out <export folder> --select acr:Barbarian_Male
python -m d3sno export <folder with the .cpk files> --out <export folder> --archives 'Act1*' 'Common*'
```

`--select` (d3sno 0.27 or later) exports only the named actors and what they need, from whichever
archive holds each file, and adds them to the export folder: a monster takes under a minute.
`--archives` exports whole archives and takes hours.

Animation tag names (idle, walk, attack and so on) need d3sno 0.26 or later, which writes the
animation sets (`data/ans/`). With an older export the viewer lists each mesh's animations by
skeleton, without tag names.

## Viewer

```
godot --path .
godot --path . -- --export=<export folder> --actor=<handle> --anim=0
```

### The game

**Start** (`viewer/heroes.gd`, `viewer/menus.gd`). Started with nothing named (no world, actor,
mesh or export) and with the game folder chosen once (Developer Tools, Browser), the viewer is the
game: the start screen first, then **Start Game** opens **Select Hero**, the saved heroes at the
right (name, level, class), the chosen one's name at the left and the hero itself in the middle,
standing in the items it wears; dragged left or right, or with the arrows under it held, it turns
as on a pedestal. **Create New Hero** shows the class and gender being chosen the same way, of the
seven classes the game folder has (their player actors), and takes a name (letters, 2 to 12);
**Delete Hero** asks first. The hero has its class's own size (actor tag Scale Min: the barbarian
1.2, the monk 1.43), as the monsters a spawner puts out have theirs; placed actors keep their
marker's scale.

**Loading.** **Start Game** with a hero shows the game's Act I loading screen (its art, the sides
for a wide screen, the act's name; its five diamonds light one by one as the world is built) while
the campaign's first place is built: `trOUT_Town`, the Tristram outskirts with New Tristram. A frame
is drawn every twentieth of a second during the build and the window's messages are answered with
it, so the system does not take the window for hung; the screen is laid out by scale, which reaches
the renderer at once, so a window maximized during the build still fits the art and keeps the
diamonds on it. The longest steps (reading the world, the walkable map, the ambience) run on a
thread of their own, and three helper threads, each with a D3Game of its own on the game folder,
read the scenes' and actors' meshes ahead, decode their textures with mipmaps, bind the actors'
standing animations and read their particles, so that the main thread mostly assembles: Tristram
builds in about 29 s instead of 45 on a four-core laptop.

**Where the hero stands.** A new hero stands at the world's `Start_Location_Team_0` marker numbered
0 (tag Entrance Name): in trOUT_Town on the road at New Tristram's east side. A hero coming back
stands where it was saved: the world it was in, at the last save point it reached there, else near
the town waypoint or at the world's first start location. Walking over a `Savepoint` marker (tag
Save point Number) records the world and the number in the hero's save and saves it; save points
tied to a quest's state (a quest range) are not used yet. A start location `Start_Location_Team_0`
that bears an entrance is an arrival point too (the inn's front door).

**Smooth movement** (ours): every actor, the hero included, turns to a new direction over a moment
(SMOOTH_TURN, about a sixth of a second for most of a half turn) instead of at once, and a new
animation (a swing, a skill, a monster's attack or summoning, a scripted animation) cross-fades from
the one shown (0.15 s; standing and walking 0.25 s); one-frame poses (a death, a broken thing) blend
from the pose shown by themselves.

### Worlds, ways and waypoints

**Ways between worlds**: a portal, gate, door or cellar entrance whose marker names a destination
world (marker tags Specified World, Entrance Name To Find) takes the hero there when it steps onto
it: the loading screen, the hero saved, the next world built, the hero standing at the start
location numbered as the way's entrance (Entrance Name); a way into another place of the same world
moves the hero there at once; a portal with World To Choose set and no world leads back where the
hero came from. Left out in the campaign: ways tagged Disabled in Story Mode Games and those of the
adventure mode's quest range. A way into a world the game lays out at play (the generated dungeons:
the cathedral's levels, the crypts) leads into our own layout of it (below).

**Boss portals** (`viewer/boss_encounters.gd`): a boss portal (gizmo type 66: Boss_Portal_Diablo,
x1_Fortress_Malthael_Boss_Portal...) names no world; it leads to its boss encounter's
(BossEncounter\*.bos). A .bos is 120 bytes, our reading of the data: at 72 the entrance number the
hero arrives at, at 80 the fight's quest range, at 84/88/92 the boss's worlds (the arena first;
Diablo's shadow realm and last phase after it), at 100 the world's script, at 112 the level area the
portal stands in, at 116 the boss; -1 where unset. A portal's encounter is the one with the
marker's quest range, else the one whose name matches the actor's (Boss_Portal_Butcher ->
Butcher.bos; prefixes, "portal" and "fight" left out: ours). It is shown while its quest range holds.
A town portal the story opens (gizmo type 11 with a quest range: Adria's in the sewers) leads to the
town of the hero's act. **Act ends**: a step waiting for Act4Done or Act5Done (the game sends them
itself once Diablo or Malthael is dead; no script of the data does) gets it 8 seconds after it
began (ours), also after a load; the act's end then takes the hero on to the next act, and after
the story's last quest (Malthael's) to that act's town.

**Waypoints** (`viewer/waypoints.gd`): the acts' waypoint lists (D3Game.act_info `waypoints`:
world, level area, flags; the campaign's are flag 1) placed at the Waypoint actors whose scene
belongs to the level area; the hero reaches one by walking up to it (the town's at once), and the
reached ones are saved with the hero. In the campaign one is open only within its own quest range (the
list's `Waypoint_A1_...`), as well as the one the hero stands at. A click on a waypoint opens the menu of reached places, act
by act, in the game's words (Choose Destination, the level areas' names); a place in this world
moves the hero there, one in another world builds it and puts the hero beside its waypoint. The
developer tools' Hero tab opens the menu anywhere and, with All waypoints, lets every place be
chosen. `--native-world` names another place.

**What is drawn.** Server props (actor type 4) are drawn, as the game draws them: New Tristram's
corpse wagon by the gate, its blocking cart, the triage tents, bushes; left out are those that are
only the editor's markers or collision helpers (the MarkerLocation, ConductorMarker, test-cylinder
and chicken appearances, and the invisible walls: our reading). A blocking thing or person blocks the
way only while it is there: one hidden at this point of the story (its quest range does not hold,
or a script hid it) leaves its squares free and stops no one. One that rises no more than 1.5 over
the floor under it is that floor (the breakable bridge down to Cain): walked on, not gone round (ours).
An invisible wall a script puts out stays unseen too. Behind a roof or a wall the hero
shows as a pale silhouette (`viewer/silhouette.gdshader`, our own effect).

**Marker labels** (World panel, or F9 in play): every marker within 45 units of the hero named over
its place (an actor's name, else its marker type), with its conditional flag, quest range, a
portal's way and every tag by name (d3sno's marker tag table, `viewer/marker_info.gd`), conditional
ones in yellow; the hero's own coordinates under it.

### Quests, scripts and scenes

The act's quests in story order (`act_info`, the Act file's quest list) with their steps,
objectives and completion steps (`quest_info`), quest ranges (`quest_range_info`) and conversation
lists (`conversation_list_info`), all ported from d3sno's layouts, drive the story
(`viewer/quests.gd`): a marker's actor shows only while its quest range holds, unless a script
enables it (ActorEnable: a scene played again shows its actors, Cain_Intro's cinematic copy at a later
step), and a conversation a script plays is said every time, heard before or not; conversations heard,
monsters and groups killed, game flags and events move a quest from step to step, and the hero's
save keeps each quest's step and the flags.

The story is the five acts' quests one after the other (39). When an act's last quest is done, the
next act's first quest waits and the hero is taken to that act's start (its start_world and
entrance; Act V at the Westmarch overlook, the only way into its intro world). Objectives met as the
hero plays: an actor used (doors, levers, the crown: also the scripts' Gizmo Operate), a level area
and a scene entered (the placed scene whose bounds hold the hero; also Player Entered Level Area), a
monster killed in a level area, a timed event over (TimedEventStart; its length is its TimedEvent
`.tme` file's, ticks at 60 a second: Alcarnus' ritual 600 s, the Caldeum evacuation 180 s). The scripts also hear Quest
Completed, Actor Health Entered Range (a monster's share of life coming into a range: the bosses'
phases) and Timed Event Time Elapsed. Conductors run with the game's script library (HydraInit), as
scripts do. Every Hydra call the game's scripts and conductors make is now there
(`viewer/hydra_more.gd` holds the ones our quest audit found missing). What a call answers is read
from what the scripts compare it with: PlayerGetClass "Barb", "DHunter", "Monk", "WitchDoc", "Wiz",
"Crusader", "Necromancer" (Diablo's shadow clones compare with "Necro", the Spirit Well with
"Necromancer"; the well's is taken), PlayerGetGender and ActorGetGender "M"/"F", a hit point share
from 0 to 1, the teams, the level area and scene. Ours: one player, no hirelings, normal difficulty;
queued moves go at once; ActorSetInvulnerable stops blows. Achievements,
rifts and set dungeons do nothing yet (each said once in the script notes).
Monsters and gizmos some steps want that no marker places are not done yet.

**Side quests**: the quests of type 2 (the game's events: the dungeons' and roads' fights, the NPCs
met on the way, 282 of them) each wait for their unassigned set. That set is a trigger entered, a
script's event, a conversation (offered by its NPC as a story one is), or a world, level area or scene
entered. Once it is met, the quest starts and goes on as a story quest does, outside the story's
order. Its rewards are given as the story's are, the tracker shows it while it is under way in
the world it began in (elsewhere the act's quest: an event left in the cathedral does not hide the
story in town; ours), and only
the side quests started are kept in the save. The other kinds (bounties, set dungeons, challenges)
are left out (ours). Each world's quest triggers are found by their markers' name hashes.

The scripts' camera and effects. `viewer/script_view.gd` takes the view for the Camera calls as the
scripts make them (their arguments read from the bytecode): a scripted sequence (start and stop;
the hero takes no orders meanwhile), the focus on an actor or a camera marker, the zoom and the turn,
each with "at once" or the seconds it takes, and fades to and from black. Our readings: the zoom is
the share of the distance taken off (0.5 halves it, -0.2 moves out by a fifth), the turn is degrees
from the usual angle. Ours, as no data says: a fade lasts 1 s, a black screen lifts by itself after
10 s and a sequence ends by itself after 60 s or when the world changes (a script stopped half way
leaves the game playable), a camera shake is 0.4 s. `viewer/effect_groups.gd` plays the game's effect
groups (`.efg`, read natively by `D3Game.effect_group_info` after d3sno's EffectGroupDefinition and
EffectItem layout rows: each item a message-triggered event laid out as an actor's, after a weight
and a hash) for ActorPlayEffectGroup and its kin: each item after its delay, by its attach kind, a
particle system or a light on the actor's hardpoint (a system on a hardpoint of a bone moves with
the bone, turned as the hardpoint is: Tempest Rush's glowing staff twirls in the monk's hand; or at
the place, for a marker), a sound, an
effect actor, a camera shake, another effect group (an item of group 14, removed with it) or a rope
(group 32); explosions (.xpl) are only physics impulses (d3sno: direction, magnitude, radii) and push
nothing here; a group that picks (nMaxToPick) draws its
items by weight. A system that runs forever stays until ActorRemoveComplexEffect or its actor goes.
A rope effect group (ActorPlayEffectGroupRopeActorToActor) is played at the first actor with its ropes
to the second, an effect from one actor to another at the second with its ropes to the first, and
PowerPlayRopeActorToActor draws the rope it names. **Ropes** (`viewer/ropes.gd`, a .rop read by
`D3Game.rope_info` from d3sno's RopeDefinition rows; all 280 read): a strip turned to the camera
between the two points, its colour and alpha over time and over length, its width over time and over
length, its texture along it (Texture Repeat Count a unit), additive or alpha by the shader map's
name, for its System Duration and Outro (fading). Its ends move by their curves (a bolt shoots out and
draws back), its knots jitter (lightning) and wave, or hang as a string when it has a physics file, and its
events put sparks, glows and hums on its head, tail or knots. A group's item may also flash its actor, change
its look, leave a trail or draw a rope between two of its hardpoints. Ours: no stiffness, drag or wind,
a rope's own shader map taken as additive, slot 16's brightness as the texture's alpha, and
the heights of the ROPE_POSITION_* points.
Powers the scripts cast (ActorTriggerPowerAtFeet, AtTarget, AtTargetsFeet, QActorPower) are shown from
the power's tags (d3sno's names): the caster plays its Animation Tag, its casting and generic effect
groups play on it, its Contact Frame and Target Impact effect groups on the target 0.5 s later (ours),
its buffs' effect groups on the target for 8 s (ours), its Projectile Actor flies to the target and
its Explosion and Ground Impact actors show where it lands. What a power does (damage, a buff's
numbers) is not done: its formulas are not read.

**Weather** (`viewer/weather.gd`): a world's weather (WorldDefinition tEnvironment.snoWeather, a .wth
read by `D3Game.weather_info` from d3sno's WeatherDefinition rows) gives an intensity (its curve over
its duration), fog when not raining and when raining (colour, start and end; blended by the
intensity and at 0.3 strength: ours), a particle kept at the hero (rain, snow, spores, sand; its type,
9, is not described by d3sno and is drawn as a card system), a looped sound, and lightning: at the
Lightning Threshold or above, a flash (the .lit, a directional one from above, and the lightning
effect group) every Lightning Delay plus a random part of its Delta, the thunder up to Thunder Delay
Max after it. The scripts' WeatherOverride / ClearWeatherOverride put another weather on a world or
take it off, WeatherIntensityOverride holds the intensity for its seconds, WeatherTriggerLightning
strikes once. Ours: a weather shown stays at least 90 seconds (a script's change asked for sooner
waits, the last one asked wins, asking for the weather shown drops it; the same weather is not
restarted), so it does not flip from one to another. Not done: the sun's altitude and azimuth, the shadow colour, height fog, the skybox
actor, the random weathers a weather lists and a scene's own weather.

A marker's Script 1-6 tags name `.scr` files (`script_info`: the message map of events and
handlers, and the compiled Lua 5.1 chunk, after d3sno `scripts.py` and `luachunk.py`);
`viewer/lua_vm.gd` is our own Lua 5.1 interpreter that runs them, and `viewer/scripting.gd`
answers their events (a trigger or the hero in range, an actor activated, heart beats,
conversations started and finished, user events, kills) and their `Hydra` calls: quests, flags and
events, actors shown and hidden, conversations said, waits; the calls done as nothing are logged once.
Conductors (`.con`, `conductor_info`: phases of sequences, each with its message map, and the Lua
chunk, by d3sno's ConductorDefinition) run scripted scenes: phase 0's sequences listen the whole
run, the next phase starts its own and waits for its messages, `ConductorAdvancePhase` moves on; a
phase also moves on when its once-only sequences have run. An event sent to an actor
(`EventSend(name, actor)`) reaches that actor's scripts and the scenes, with that actor as the one it
is about: Blacksmith_Wife sends TRANSFORM to each villager and its phase 0 turns that one into a
zombie. A conductor's proxy starts its scene when
the story brings it into the world (its quest range starts to hold; a range holds from its start
step to its end step, both included); the scenes hear kills, steps completed, the hero entering a
trigger they name and an actor they wait for coming, and a scene that waits for a group killed or a
conversation finished earlier in the world hears it when it starts listening. A marker's links
(`Marker.ptMarkerLinks`) name the actors a script reaches through it. The scenes run to their end are
saved, so a loaded game does not replay them; the spawners start afresh each time their world is built,
as the placed monsters do.
A script's queued actions (QActorWalkToLocation, QActorRunToFrontOf, QActorAnim, QActorFaceActor,
QActorWait, QActorWaitForConversationFinished and the rest) wait in their actor's queue and run one
after another: a walk holds the queue until the actor arrives, an animation until it ends, so the
actors of a scene move in the order the script gives (Cain runs to the bridge, then looks up, then the
skeletons come); `QActorStopAllQueuedActions` empties it. `ConductorAdvancePhase` ends the sequence
that calls it, so the next phase listens for its own messages (the fight with the waves in Cain's
rescue, then his next lines) and is not left at once. The animations scripts name by tag
(`QActorAnim`, GESTURE_1, SCRIPTED_EVENT_1, TRANSFORM_02 and the rest) are found by the full table of
animation tags (`viewer/anim_tags.gd`, from d3sno's cov_tags). A spawner is a marker named Spawner_..
or one whose actor is a spawner gizmo (28) with a Spawn Actor tag (trDun_RescueCainSkelSpawner,
x1_Spawner_..), so the waves a scene waits for come out and their groups can be killed; a dormant
spawner (one waiting for a script's ActorEnableAI) does not hold back another wave. A marker with
Start Disabled (tag 0x80801) is unseen until a script's ActorEnable: Cain comes out of the door
first and the skeletons after him, and the Cain of the bridge comes when the first leaves (portals
keep theirs). A scene's walk that others block near its goal (within CROWD_ARRIVE) ends there.
A script's walk goes at its own pace: a run or sprint at a runner's, QActorMoveToLocationWithinTime
as fast as it takes to be there in its time (Cain reaches the bridge in 2 s and the jump in 1.4 s,
the skeletons start after him, as the script's waits have it); it goes over the objects standing on
the ground (the bridge's invisible walls) and through the actors in its way, as the game leads its
actors in a scene. Conductors hear heart beats (event 11, every Interval ticks): after his rescue
Cain cowers (EMOTE_01) while the undead are near him and stands again when they are gone; an actor
with no Neutral animation of its own goes back to how it stood. A conductor's trigger with an actor
filter fires on that actor too: Cain landing in CainTrigger starts the Skeleton King's taunt and a
skeleton reaching SkeletonKillNode brings the bridge down, so the scene runs on its own and gives the
hero back the camera and control only when its last sequence stops it. A blocking thing a script
kills with no free monster near to beat on it (the bridge, its skeletons held by the script) breaks
at once; script-held monsters are never sent to break things. A script's conversation plays out
however far the hero stands from its speaker; a sunk corpse stays hidden when the ranges change.
An actor a script walked somewhere stands there afterwards instead of wandering back to where it
was placed (Cain stays at the foot of the fallen ledge).
A script's run goes at the monster's Running_Rate (modifier 55 of its Monster file, read as game
units a tick at 30 ticks a second: Cain's skeletons reach the bridge as he stamps), else its Run
animation's own speed. What the game leaves to its physics goes through one small engine of ours
(viewer/physics.gd): bodies under one gravity, landing on the scenes' own collision meshes
(PhysMesh .phm: floor where they slope up, walls they bounce off; the walk map's ground where a world
has none) or on a standing blocking thing, bouncing a little and resting, then sinking as remains
do; where there is no floor at all they fall on and are gone. Each actor's own physics is read
(our clean-room description of the formats): its Physics .phy (gravity on or off, friction,
restitution, damping, air buoyancy) and its Appearance's ragdoll (each bone's collision shapes and
the joints between them; D3Game.ragdoll, physics_info, and actor_info's physics fields). A broken
or let-go thing breaks into the bones that have a shape of some mass, each moving about its shape's
centre; ground a rock breaks plays its own Death (its collapse) and drops what was on it. Its joints
(each with its anchor in both bones) hold the pieces: welds and breakables keep them as they stood,
ragdoll joints within their cone and twist, hinges about their axis between their limits; a
breakable joint breaks when it has to pull harder than its strength.
Broken things' pieces and bones fly apart through it, a hanging thing a script kills (the rocks over
Cain's bridge) is let go to it, ground a script breaks under a hanging rock gives way when the rock
lands (at most a few seconds later), and the bodies and foes on ground that gave way fall with it.
A script's attack next to such ground shakes its rock loose at the blow (Cain's stamp: the rock
falls, hits the bridge and the bridge gives way; the game's own script lets it go a little later). The actors a conductor's script
names and may put out later (the Skeleton King's ghost) are built when it starts, and every placed
actor's Death is read ahead, so that neither holds a frame up mid-scene.
Every script's machine first runs the game's own library, `Script\HydraInit.scr` (EscortWarp,
AllDead, CallOnTable and the rest), so the scripts find the global functions they call. A trigger
whose message names an actor SNO (filter 4: Leah at Old Tristram's gate) waits for that actor, not
the hero, to come in; `WaitForQEmpty` waits for the actor's queued walk to end, so Leah reaches the
gate before she opens it; actor variables (`Get/SetActorVariable`) are kept per actor; a name ending
in "Follower" finds the actor only while it follows the hero. A gizmo a script operates stays open
(kept with the used things, like a chest the hero opened; the gate's padlock gone with it), and a used thing shown again after a world
is built gets its end pose once it is in the scene (a searched body lies; before, it stood in its
bind pose).
**Ways are clicked**: walking over a way (a portal, a ladder, a cellar door) does not take it; a click
right on it (on the portal itself, on the ground within about a square of it, or into the hole of a
way off the walkable ground) sends the hero there, and it goes through when it arrives (the user's rule). A click beside it, a held
button, an attack or a use drops that aim.

**Summoning portals and the minimap**: an Actor Killed now also reaches the actors whose markers link
to the one killed, for the handlers that filter on the link's group (filter kind 21, our reading): the
cultists' portal (script A1_Highlands_LyceumPortal) hears its Summoners die, and when none is left it
kills its linked Spawner and is deleted 3 s later, as its script says. A spawner killed puts out no
more until its world is built again (its Summoners and portal are back then too), and a marker's links skip the monsters a spawner put out (they bear its
marker). The minimap (`viewer/minimap.gd`, Tab): the ground is the scenes' navigation (the walk map,
edges brighter), revealed as the hero explores (kept with the hero, per world); the icons are the
actors' Minimap Icon (actor tag 0x70000: Marker_DungeonEntrance, Marker_Vendor, ...) once explored and
the world's minimap markers (MARKERTYPE_MINIMAP, 28) while their Quest Range holds: Minimap Icon (marker
tag 0x86000, else MapIconMarkerDestination), Max Visible Range, at the edge when farther off unless
Disable Arrow, Initially Visible and Hide Until Explored. Ours: its size, the reveal radius (40), the
colours, the hero's arrow, the foes' dots and the waypoints' rings. Every way out of the world shows
the game's Marker_DungeonExit icon, or Marker_DungeonEntrance for the way back (to the world the hero
came from, else to a lower-numbered level), explored or not; in a dungeon level (three ways or fewer)
one off the map shows at its edge, toward it (ours: the game shows a dungeon's stairs once explored). The arrow keys move the minimap's view while the camera follows the hero (otherwise they move
the camera); the ⌖ button in its corner, or a new world, centres it on the hero again. The scripts'
Minimap calls change it (a marker named by the script or an actor): MinimapActivateMarker and
Deactivate show or hide a marker whatever its quest range, MinimapEnableMarkerArrow its arrow at the
edge, MinimapSetIcon an actor's icon (an actor activated without one gets the destination icon), and
MinimapAddPing / AddActorPing a swelling ring at an actor (6 s unless the script gives the time, or
until RemoveActorPing; ours: the ring and the 6 s). A new world clears them.
The quests mark things there too (`viewer/objectives.gd`): an objective whose flags say so marks the
actors it is about, the campaign's as well as the bounties' (a monster, a gizmo, the members of a group,
the last 15 foes of a world to be cleared), and a bounty pings its target or the way to it within 200
units, from any distance once the hero has been in its area for the bounty's ping time, a boss always.
Ours: looked over once a second.

**Companions and aim**: a companion (an actor a script set to follow the hero) fights the foes within
35 units of the hero, then follows again; its blows take 10% of a foe's life and can kill, the kill
counting as the hero's. A swing or a skill aimed at the ground turns the hero to the live foe within
30 units whose direction is nearest the pointer's, when within 50 degrees of it. Ours: the reaches, the
share, the arc.

**Champions, rares and bosses** (`viewer/elites.gd`): a generated level's packs may be champion packs
(3 or 4 champions sharing an affix, 8%) or a rare with 2 to 5 minions (two affixes, 6%; ours). The
affixes come from GameBalance\MonsterAffixes.gam (type 18, 664-byte rows: Frequency, ValidFor,
AffixType 9, Shown, the champion's and the rare's power; d3sno's row layout) with their names in
MonsterAffixNames.stl; a rare's name is a prefix and a suffix from MonsterNames.gam (type 19: prefix
or suffix, the affix the words go with) in MonsterNames.stl, in the monster's sex. The monster file's
flags give the rest (bit 0 unique, bit 5 boss, bit 4 female). Elites, uniques and bosses: their name
in their rank's colour with their affixes, a light at their feet (not the minions), a bigger dot on
the minimap; more life, damage and experience (ours: champion 3x life, rare 4x, minion 1.5x); their
treasure class by rank (rare, champion, champion minion of the monster file), a boss's or unique's
First Kill treasure once per hero (kept as `first_kills`), the game's Elite Killed sound. A boss
within 70 units keeps a wide bar at the top.

**Affix powers** (`viewer/affixes.gd`): what each affix does is ours, after its name (the game's
powers are not read): ground zones that burn, freeze or poison after a warning (Desecrator, Plagued,
Poison, Molten, Frozen, Mortar, Thunderstorm), beams and orbs (Arcane, Frozen Pulse, Orbiter), holds
and pulls (Jailer, Vortex, Wormhole, Teleporter), a wall across the hero's way (Waller: bone in the
cathedral, rock elsewhere; it rises and sinks), shields and reflection, Electrified sparks, Fire
Chains between pack mates, Health Link sharing hurt, Illusionist copies, Knockback, Nightmarish fear,
Molten's death blast, Avenger, Missile Dampening, Juggernaut's extra life. Each shows the game's own
effects and plays its sounds, found by the affix's name among the effect actors, particles and sounds
(the pairing is ours). Effect actors play their standing animation; glow meshes draw additive.
Monsters' ranged and melee powers show the projectile, explosion and impact their power names
(power tags 0x40100 to 0x40105, d3sno's tag names); a shot stops at a wall between the foe and the
hero, as the hero's missiles do (ours). The hero and spawned monsters wear the particles
their actor puts on from the start.

**Keener monsters and the treasure goblin** (ours): foes see the hero from 40 units (or their idle
radius if larger), keep after it to 90, and one that starts hunting or is hit wakes the foes within 30
(not those a script turned off; a brain that flees still flees). A brain that throws a portal out
(the treasure goblin's TreasureGoblin_ThrowPortal) never fights: it cries its alert, runs, spills
gold when hit, and after 15 seconds opens its portal (treasureGoblin_Portal_Open), runs in and is
gone, the portal closing behind it, with the game's goblin sounds.

**Shrines and the health well** (`viewer/shrines.gd`, ours after their names): a generated level
gets two global shrines and, most times, a health well; a click walks the hero up to one and uses it
(a shrine is never struck). A used shrine's light goes out (back on when it renews, 180 seconds later,
ours, to be used again, in another world meanwhile too; one an event's script waits for renews only as the
hero comes into a world), the game's activation effects and sound play, and the hero wears the shrine
buff effects for 120 seconds: Blessed (damage taken x0.75), Enlightened (+25% experience), Fortune (+25% gold find),
Frenzied (attack speed x1.25), Hoarder (kills spill gold), Reloaded (skills cost nothing). The well
fills the hero's life and fills again a minute later.

**Adventure Mode.** Three places choose it: the options' Gameplay page (Mode: Campaign or Adventure
Mode), the hero screen's Game Settings window (viewer/game_settings.gd, the game's
BattleNetGameSettings.ui: the mode, the difficulty the game starts with, Save & Close, Play) and the
start screen's second button, in place of Multiplayer, for that visit alone. The mode is remembered
(setting `game_mode`). Accepted in the options during a game, it asks, and the same hero goes on in
the other mode. The game menu names the mode played. The hero starts in the game's adventure town of
act 1 (X1_Tristram_Adventure_Mode_Hub: Tyrael, Lorath Nahr, the Nephalem obelisk). The waypoints are
the mode's own (the act lists' flag 2: more dungeon levels, the act 1 hub), and every one of every
act is open. The story's quests rest. The adventure mode's quest range (x1_OpenWorld, its quest
Assigned) holds, so its actors, portals and markers are placed, and the campaign's portals tagged
Disabled in Story Mode Games are open. Spawn conditions see the open world's act (3000), and the
scripts' GameIsOpenWorld is true. The hero's campaign (its world, quests, flags, waypoints, save point)
is saved untouched, and the adventure's world is kept apart (adventure_world).

**Bounties** (Adventure Mode). Each game picks five bounties per act at random, each from another of
the act's zones. They are the bounty quests (type 5, act 3000) named `<x>_Bounty_A<act>_<zone>_...`.
A bounty waits as a side quest does: it starts when the hero enters its level area. Its step gives
its own reward (the gold and experience tiers, the bounty's treasure class). Its set is decided by any
one of its deciding objectives: kill a monster, an event quest done (which then waits too), a group,
an actor used, a world cleared (objective 18, Kill All Monsters In World, when the last foe that can be targeted dies; traps do not count).
Entering an area and Kill Any Monster In Level Area only count towards it. The tracker lists the
act's bounties while none is under way, ticked when done. The waypoint window shows each at its level
area's waypoint, those still open first. A finished one opens the game's Bounty Complete window
(BountyReward.ui) with what it gave.

**Turning an act in** (viewer/bounties.gd). Each act has a turn-in quest (x1_AdventureMode_BountyTurnin_A1
to A5) that waits for the event `A<n>BountyTurnin` five times. Every bounty done sends it once, so the
last one starts the quest: go back to Tyrael in the act's town. His adventure lists then offer the
turn-in talk, and its reward is the act's Horadric Cache for the difficulty, into the bag. A right
click opens a cache (Use Item Type 61): what its item row's first salvage treasure class rolls, and
Blood Shards, fall at the hero's feet.

**A bounty's target is always there.** A level area picks about one unique group of a dozen or more:
the one an open bounty names is always among them (ours: the pick rule is not read). Of several
populations, one that has it is drawn. The scene a bounty needs is laid in a generated level and, in
an open world, taken first by its scene cluster, with the label the bounty names. The clusters use the
mode's own groups (GameIsStoryMode, GameIsOpenWorld).

Ours: the count, the zone rule, the deciding objectives, a wait of eight seconds before the window
closes by itself. Two shipped bounties still miss what they name: ReputationRestored's label is in no
rule of its world, and GigaPlagueBearer's scene is not in its world.

**Nephalem Rifts** (Adventure Mode, viewer/rifts.gd). The obelisk in the adventure town opens one.
The dungeon finder (DungeonFinder\X1_DungeonFinderEngine.dfn, d3sno's DungeonFinderDefinition) holds
150 level tables: a tileset world (X1_LR_Tileset_*), its weight, its ways on (transitions by weight),
its populations (of the level area X1_LR_DungeonFinder, by name and weight), its spawn density and its
boss encounter (the rift guardian, X1_LR_Boss_All). The first level is a table picked by weight; every
way out leads one level on, by the table's transitions. The level is peopled by its population at its
density. Each kill fills the rift's progress by the foe's rank; full, the guardian comes near the
hero, and its death opens a town portal there. Leaving the rift closes it. Ours: the guardian's
place and the closing.
**Greater Rifts.** The obelisk's menu offers a Nephalem Rift or a Greater Rift of any tier up to one
above the hero's best (kept in the hero's side file, rift_best). A greater rift's levels come from
X1_DungeonFinderEngine_GreaterRift.dfn (45 tables; tables, ways and populations marked out of tiered
rifts are left out). Its tier's row of GameBalance\x1_TieredLootRunLevels.gam (type 49, 150 tiers:
the monsters' health and damage scalars, gold find, experience bonus and more) stands for the
difficulty. Each death lies 5 s longer, 30 s at most (globals). The guardian killed within 15 minutes
makes the tier the hero's best and opens the next. The rift's progress, in both kinds, follows the
globals: kills count by their experience before bonuses (taken at the hero's level, the monsters'
level); a champion, a rare or a treasure goblin adds its progress globes (their
counts and the globe scalar); the rift needs 650% of the hero's level's experience. The scripts'
GameGetLootRunProgressPercent and DungeonFinderGetTieredLevel answer from the rift. Ours: the 15
minutes, one tier per clear, globes counted at once, the measure at the hero's level. Not done: the
keys, the legendary drop bonus, blood shards.

**Developer console** (viewer/dev_console.gd, the developer tools' Console tab). A line of commands
against the game being played; help lists them, Up and Down go through the lines typed before, Tab
completes a command's name. find (game files by name), spawn (an actor or monster in front of the
hero, by its path or a part of its name, a count of them), item (an item at the hero's feet, rolled
for its level), gold, xp, level, heal, god (no damage taken), actors (those near, nearest first),
kill (nearest, all, a name, or within a radius; rewards and quests count as for a blow), remove (the
same, hidden from the world and its lists; or the drops lying about), quest (the current quest, or
a quest set at a step: by its place, uid or name; the story's quests before it done, those after not
begun), steps, next (the current step done), flag (the scripts' game flags), world (travel), reload
(the world built again for the quest set), where, crafter (an artisan unlocked), paragon (the
account's paragon level, or set it), cube (Kanai's Cube given; open: its window anywhere). Names: a
part of one, or * and ? as wildcards; the first is taken when several answer, said so. Ours.

**Quests tab** (viewer/dev_quests.gd, ours). Every quest the loaded hero has, the story's in their
order first: its name, its step (or waiting, complete) and that step's objectives, each met or not with
its count of the needed (a step with several ways on shows each set). Refreshed twice a second while
shown; "Complete too" lists the finished ones. A quest picked lists its steps, the current one
marked; a step double-clicked (or "Set step") moves the quest there, as the console's quest command.

**Paragon levels** (viewer/paragon.gd, paragon_panel.gd). The top hero level is 70 (the experience
table runs on to 100, every row past 70 the same filler, so the cap is the game's rule; a hero no
longer climbs past it). From 70 on the experience goes to paragon levels (ExperienceTableAlt.gam,
DeltaXP per level, 20000 rows), one count for the account, normal and hardcore apart, kept in
paragon.json beside the heroes folder. Each paragon level gives a point to the next of the four
categories in turn, core first (ParagonBonuses.gam's Category; the order is the commonly described
one). A bonus takes points up to its PointsMax (50; the core's main attribute and vitality without
end) and gives its formula's value a point: +5 main attribute or vitality, +0.5% movement, +0.5 to 4
of the class's resource, +0.2% attack speed, cooldown and cost reduction, +0.1% critical chance, +1%
critical damage, +0.5% life and armour, +5 to all resistances, +1% area damage and gold find; the
class's bonuses only for its class. They count only at the top level. The window opens from the
hero window (its button names the paragon level); +, ++ (ten) and a category's reset (free, ours;
the game asks gold). Life Regeneration and Life per Hit read the game's formula tables
(PowerFormulaTables.gam: 23 rows of 76 values by level) at the top level.

**Set bonuses** (viewer/set_bonuses.gd). An item's Set (+0x80 of its row) and SetItemBonuses.gam (a
bonus per row: the set, the pieces it needs, eight attributes) give the sets worn together their
bonuses; ItemSets.stl names them (keyed by the case-sensitive hash33 of the set's row name). The
attributes become the hero's stats as the affixes' do, with more of them counted now: damage against
elites, less damage from elites, in melee (a foe within 10) and at range, thorns (back to a foe in
melee), resource and life regeneration, attack speed, cooldown and cost reduction, critical chance
and damage, movement (25% at most), area damage (a blow now and then, 20%, hurts the other foes within
10 by that share; the commonly described rule), magic find (kept, not used yet). An item's tooltip
shows its set, the pieces worn and each bonus, ticked when earned. A bonus that is a legendary power
(Item_Power_Passive, 117 of them) is shown in its words and runs as the legendaries' powers do (below).

**Kanai's Cube** (viewer/kanai_cube.gd). Found on its altar in the Ruins of Sescheron
(p4_Ruins_Frost_KanaiCube_Altar in a3dun_ruins_frost_city_A_02: a click, nothing to kill; the
KKG event beside it is another thing), it is the account's from then on (cube.json, normal and
hardcore apart); its stand in camp (KanaiCube_Stand) opens its window, or says where it lies. The
recipes are TransmuteRecipes.gam (action, ingredients [kind, value, quantity], page, hidden), the
materials counted from the backpack: Extract Legendary Power (the power kept for the account, the
item gone), Reforge Legendary (the same legendary rolled anew), Upgrade Rare Item (a legendary of its
type), Convert Set Item (another piece of its set), Remove Level Requirement (a Gem of Ease of rank
25 or more used up; kept on the item as no_level), Convert Crafting Materials (100 of the material
of the chosen item's quality), Convert Gems (nine of one kind into nine of another at the same
quality; a gem of the other kind names it and is kept, ours) and the hidden cow portal (the Bovine
Bardiche: p2_TotallyNotACowLevel). The ingredient kinds are our reading of the recipes' names and the
commonly described recipes. The window's three slots wear powers taken out (side key cube_slots), at
their best value (the formula's maximum), each named in words when chosen; they run as worn ones do. Not done:
Greed's portal (no world for it), the Blackrock ledger. The window's
words are the game's (Console_Kanais_Cube.stl); the recipes' titles are KanaisRecipes.stl's (found by
their English words, its keys not being the rows' names), ours for the Blackrock ledger.

**Using things** (viewer/operate.gd). The hero plays the animation the thing's actor names and the thing works
at its contact; one with a use time takes that long, with a bar if it asks for one, and walking off or losing
life stops it. Chests and lore books marked so open as the hero comes near (their reach is ours). Vendors'
goods are picked by the drop tables' vendor weights, a bag's contents fall at its own or its treasure class's
forced level without magic or gold find, and the Mystic enchants a kind of item from the level its type names.
A follower is dressed lightly, middling or heavily by the hero's level. Actors that name an effect for burning,
poison, frost or their rank (mostly bosses) wear it while the state lasts.

**An item's own damage and armour** (loot.gd vary). Rolled from the item's seed: the least damage plus 0 to its
variance, the spread plus 0 to its own, the armour plus 0 to its delta, each to the nearest whole; a crafted
weapon's damage is not varied and a primal has the whole armour. An item naming a base item (every legendary)
has its damage, attack speed and armour from that one; a legendary with an item level from the best ordinary
item of its type a hero of that level may wear. Learning a page of lore gives its tier's experience for the
hero's level.

**Ancient and primal items** (loot.gd ancient_roll, restore). A legendary rolled for a hero at the
top level is ancient at the globals' arAncientLegendaryChance (13 values, 2% rising to 10%; taken
by the difficulty, our reading), and an ancient is primal at flPrimalAncientLegendaryChance (2.5%)
once the hero's best greater rift tier reaches nMinimumAchievedRiftLevelToRollPrimalAncients (70).
An ancient's affix values, weapon damage and armour are 1.3 times a normal roll's, a primal's at
the formulas' maximum times that (the commonly described rule; 1.3 ours), and a primal's power at
its best. Drops, Kadala and the cube's rolls all roll so. The tooltip names it in the game's words
(ItemQuality.stl, its heading form). The item keeps "ancient" (1 or 2). Kanai's Cube's Augment
Ancient Item now runs: an ancient legendary, the legendary gem of the highest rank carried and
three Flawless Royal gems (item level 70) of one kind (ruby strength, emerald dexterity, topaz
intelligence, amethyst vitality) give the item 5 of that attribute per rank of the gem, both used
up (the commonly described rule). Crafted legendaries are not rolled ancient yet.

The states an item carries beyond the game's own record (enchanted affixes, wear, a look, no level
requirement, ancient, augment) are now kept in the hero's side file (item_states, by item id), as is
a legendary's seed when it has no random affixes; before, they were lost when a hero was read again.

**Legendary powers** (viewer/legendary_powers.gd). A legendary's power is its Item_Power_Passive
attribute (1288: the power as the parameter, the attribute's formula its value, rolled with the
item's seed as its other attributes are); a set's and the cube's are the same. Its words are
ItemPassivePowerDescriptions.stl (keyed by the hash33 of the power's file name; 805 of the 857
powers the items name have them), {VALUE1} filled in, shown on the item and the set lines. What a
power does is read from its English words by a few patterns (ours, not the game's power scripts):
a skill's damage up (the damage of Condemn is increased by N%, X deals N% increased damage, ...),
its cost or its cooldown down (a share or seconds), all damage taken down, every blow critical below
a share of life, gold picked up healing as much, the ground walked on burning (a weapon blow's share
each second within 5, around the hero) and a chance on a blow to cast something that hurts (a weapon
blow times the share named, or once, of the element named, on the foe and those within 8; a chance
named with no number counts 10%). A sentence that lasts a while or holds only at times (for N
seconds, while, after, when, during, for each, stacks) is not read, nor a chance that only summons,
pulls or charms. 91 item powers and 13 set powers are read so; the others are shown and do nothing
yet. The skill a blow comes from is the last one cast (a plain swing: none).

**Blood Shards, Kadala and the keystones.** Blood Shards (the HoradricRelic item, kept as a count,
side file blood_shards, shown beside the gold) fall from a rift's guardian (5 to 10), from a greater
rift's (10 times its tier's Blood Shard bonus, x1_TieredLootRunLevels.gam: 10 at tier 1, 129 at 50)
and from a Horadric Cache (10 to 20). The hero holds at most the item's stack (500) plus 10 for each
greater rift tier cleared (the game's words only say that solo greater rifts raise it). Kadala
(X1_RandomItemNPC, in the Adventure Mode town) sells the items of her treasure class, the mystery
items PH_Helm ... PH_Amulet (found by their gbids, as no balance file holds them; named by
Items.stl): bought, each is a random item of its type (MysteryWeapon1H and 2H: a weapon of one or two
hands) for the hero's level, a legendary of that type at the drops' chance, else rolled normal, magic
or rare. She buys nothing; her goods never run out. A Nephalem Rift's guardian drops a Greater Rift
Keystone (GreaterLootRunKey); a greater rift takes one to open (the obelisk's menu greys them out
without). In a greater rift the legendary chance of the drops is times its tier's legendary bonus
(3.96 at tier 1, 5.98 at 50). Ours: the counts, the cap's step, the prices (25 for armour and
off-hands, 75 a weapon, 50 a ring, 100 an amulet), the look-only and promotional items left out.

**Artisans unlocked by the game's scripts.** The blacksmith, the jeweler and the mystic open their
windows only once the game's scripts unlock them (Hydra UnlockCrafter: Blacksmith_SKCrownGrant when
the Skeleton King's crown is given, Blacksmith_GrantItems' failsafe, Jeweler_Upgrade_1 in the quest
range A2_JewelerUnlock, Mystic_Upgrade_Automatic in A1_MysticUnlock, Mystic_Unlock_Automatic in
X1_WestmHub_MysticUnlock); IsCrafterUnlocked answers from it, and the crafter types are d3sno's
(0 blacksmith, 1 jeweler, 2 mystic, 3 Horadrim, 4 jewel upgrade). Until then the artisan only talks.
The unlocks are kept by the hero (side file "crafters"; a hero saved before gets those its story has reached: the blacksmith once his quest is complete, the jeweler in A2_JewelerUnlock, the mystic in A1_MysticUnlock or X1_WestmHub_MysticUnlock), as are now
the artisans' levels, the recipes learned from plans and the looks unlocked, which were not saved
before. Ours: per hero (the game keeps its artisans by account), and in Adventure Mode all of them at
once (the game's *_Unlock_Automatic scripts unlock each in the open world).

**Legendary gems** (viewer/legendary_gems.gd). The 22 gems of Items_Legendary.gam (Unique_Gem_001_x1
... 022) are known by their upgrade attribute: Item_Power_Passive (1288), its param the gem's power.
The native module reads a gem's fields (ItemDefinition +0x260 the upgrade attribute and its formula,
+0x278 the secondary effect's, +0x290 the rank it holds from, 25, +0x294 the highest rank, -1 none).
A gem's value at rank r is its own attribute's value plus r times the upgrade's; from rank 25 its
secondary power holds too. A greater rift's guardian drops one, one the hero lacks first. A gem is set
like any gem (right click, then a left click on the item), in a ring or an amulet only; one of each
kind counts. Its tooltip gives the game's description of its power and of its secondary
(StringList\ItemPassivePowerDescriptions.stl, by the power's name, {VALUE1} its value worked out).
A greater rift cleared in time gives its tier's upgrade tries (GemUpgradeCharges, 3): a menu of the
hero's gems, each with its chance. What the gems do, by their descriptions, where the engine has the
like: Bane of the Powerful (20% damage for its seconds after an elite pack; secondary: versus elites),
Bane of the Trapped (versus chilled or stunned foes), Gem of Ease (experience per kill), Wreath of
Lightning (15% on hit, lightning about the hero for 3 s), Efficacious Toxin (poison over 10 s), Pain
Enhancer (critical hits bleed over 3 s), Mirinae (15% on hit, holy smite of a nearby foe and 3% life),
Zei's Stone (damage by distance, at most at 50), Boon of the Hoarder (gold on kill), Esoteric
Alteration (non-physical damage reduction), Molten Wildebeest (life per second), Bane of the Stricken
(each attack adds to the foe's damage taken; secondary: bosses and rift guardians), Mutilation Guard
(melee damage reduction, taken as physical), Boyarsky's Chip (thorns on the nearest foe in reach),
Iceblink (cold blows chill more; secondary: critical chance on chilled foes), Gogok of Swiftness
(each attack a stack, 4 s, up to 15: 1% attack speed and its dodge each; secondary: cooldowns),
Invigorating Gemstone (each hit a stack of healing received, 5 s, up to 10; secondary: no chill),
Enforcer (the companions' damage, the hero's pets in the engine), Moratorium (35% of the damage taken
comes over its seconds; secondary: a chance on kill to clear it), Simplicity's Strength (primary
skills: those of the kit's level 1 skill's category, and the plain swing; secondary: life on their
hits), Taeguk (a channelled skill's spending, TAG_POWER_IS_CHANNELLED: damage a stack, 1.5 s, up to
10; secondary: armour a stack), Red Soul Shard (a ring of fire about the hero; secondary: no costs and
75% shorter cooldowns for its seconds after a level gained). The secondaries too: a slowing aura
(002), no level needed for the item it is in (003), speed in the wreath (004) and after gold (014),
poisoned foes weaker and more hurt (005), attack speed per bleeding foe near (006), a smite every few
seconds (007), stuns (012), elemental resistances below half life (016), a shield of 200% of its life
per second after 4 s unhurt (017). Every blow on the hero, a foe's or an affix's, goes through them
now. Not done: the companions' damage taken (010; ours are not hurt), moving through foes (019; ours
are not in the way) and taunts (020; ours have only the hero to fight). Ours: a gem's rank kept per
hero and kind (side file gem_ranks; the engine's items carry none), the upgrade chance (sure at ten
tiers above the rank, 4 points less a tier below that, 1% at least), "nearby" and "in reach" as
distances, five piles of gold, the ring of fire every 6 s to 15 units, stagger ticking each frame.

**Death, rising and Hardcore.** A dead hero falls with the fall of the blow's kind when its anim set has
one (Death - Cold, - Fire, - Lightning, - Poison, - Arcane, - Holy; else Death 1). It rises at its
start: the heroes' sets have no Resurrection, so its fall plays backwards (ours). For the globals'
player ghost duration (3 s) it is then a ghost: drawn faint, neither hurt nor noticed by foes.
Create New Hero has the game's Hardcore Hero box. Ticking it shows the game's warning
(BattleNetHardCoreHeroWarning.ui, Permanent Death), and only Accept keeps it ticked. A Hardcore hero
(save player_flags bit 0) has one life. When it dies it is saved as deceased (bit 3) and the game goes
back to Select Hero, where it is listed as Hardcore or Dead in the game's words and cannot be played.

**Adventures** (`.adv`, d3sno stage 45): a gizmo location's choice can be an adventure: its marker set
(`.mrk`, read by the native `marker_set_info`) is put where the location's marker stands, turned as that
marker and then by the adventure's turn (fixed, in steps such as 0 to 270 by 90, or any angle in a range).
Its actors stand there (spawners, barrels, cultist groups, camps) and its encounters are rolled as the
world's own. The no-spawn radius and circles keep the random packs out; the symbol actor is read but not used yet.

**The game's globals** (`viewer/globals.gd`, `Globals\globals.glo` at d3sno stage 43's places, Switch
layout: the definition record at 0x10 and its server data, the pair at record 0x18) set what the
engine guessed before: a sold item's share of its price (6%), a health potion's heal (60% of life),
the health globe's drop chances (1% from a foe, 10% from an elite, a unique or a boss), a champion's
and a rare's life (the difficulty's elite life scalar, 2.0) and a unique's and a boss's (its unique and
boss scalar, 1.0 to 1.1), the legendary chance's multiplier by difficulty (1.0 to Master, 1.15 at
Torment I, up to 8.29 at XIII), the minimap's reveal radius (65), and the durability and repair
values. Also from them: a critical hit deals the player's crit damage (1.5) at the class's chance
(HeroData +0xAC, 5%, capped by +0xB0); a cold blow (the hero's cold weapon, a foe's cold power)
chills: a foe walks 60% slower for 3 s, the hero 40% for 2 s; no skill's cooldown is shorter than the
minimum (0.5 s); a kill by a skill that costs adds the spender's globe chance (7.5%); gold and globes
are taken within the gold pickup radius (3); a dead hero stands again after the ghost time (3 s).
Ours still: the base legendary chance, a globe's heal, the minions', uniques' and bosses' damage and
experience multipliers. A worn weapon's bleed affix (1xx_Bleed: Switch attributes 1143 chance, 1144
damage base, 1145 delta) makes a struck foe bleed its damage over the globals' bleed duration (2 s, in
ticks of 0.5 s, ours). A kill whose blow goes beyond the foe's life by its whole life (our measure
of overkill) adds the overkill globe chance (15%). Read but not used yet: the resurrection timers
(no follower dies yet).

**Skills by level, bound keys, the potion belt**: the bar holds only the skills the hero's level has
unlocked (each skill's unlock level from the class's kit); a level up puts newly unlocked ones in
empty slots, and a locked one cannot be cast or put on the bar. Options, Key Bindings: the bar's
skills, the potion, the town portal, sound and the panels are bound by the player (a click, then the
key; a key in use swaps), kept in the settings. The bar's last slot is the potion belt: its key
(R) drinks the first health potion carried; it shows how many and the potion's cooldown.

**The pinned camera keeps its distance** (C, `viewer/orbit_camera.gd`, ours): it stays at the chosen
distance and angle while following the hero, as the game's own camera does in recordings; the walls,
arches and pillars between it and the middle of the screen turn see-through instead (`_fade_between`;
the point the camera looks at: the hero while it follows him, what a script turns it to otherwise),
and so do roofs and overhangs: parts lying wholly above that point (their bottom 6 units over it).
A part whose bounds hold that point, or a townsman within 40 units of it (one to talk to), is tested by its
triangles instead: a ray from the camera to each meets it (a collision shape of its own, made the
first time, on a layer nothing else uses). The rock over the blacksmith's cellar stairs hid him and
the hero so.

**Items are held while the button is down** (`viewer/inventory.gd`, ours): a press on an item in the
backpack or on the doll picks it up at once; its image follows the pointer every frame and it goes
where the button is let go: a backpack cell (swapping with an item there), a slot of the doll, the
shop (sold), the window elsewhere (stays put) or the world (dropped on the ground). A short press
without moving is still a click (equip, take off). The hero's see-through overlay no longer marks
the hero's own limbs: what stands in front within the hero's own upright cylinder does not count
(measured in the world from the hero's meshes: a Monk 9.7 units high, 3.9 across its arms).

**The town's stash** (`viewer/stash.gd`, ours): New Tristram's chest (`Player_Shared_Stash`, gizmo
Shared Stash) opens a stash of 3 tabs of 7 x 10 cells beside the inventory. It is the account's,
shared by all its heroes, and kept in `user://stash.json` beside the heroes folder (the game keeps
it on its servers). Items are held and put as in the backpack; a short click sends one to the
backpack, a right click on a carried item sends it to the stash. It closes with Esc, its button, or
when the hero walks away.

**Portals** (`viewer/main.gd`, `viewer/portal_config.gd`, ours): the portals the game places that are
neither the story's nor the hero's are left out: the town's portal spot (hearthPortal), those tagged
Disabled in Story Mode, the adventure mode's (x1_OpenWorld: rifts, bounties) and those leading to the
Uber, event, QA and dev worlds; a portal drawn as such shows only while its quest range holds (the
doorways' stand-in slabs are not touched). **The hero's town portal** (T) opens once the hero has
reached the waypoint of its act's town (the act's first waypoint; a town's waypoint is now reached
by walking up to it, as the others), not in the town itself: the hero plays the recall animation, the
portal plays its Opening and stands open; through it the hero comes to the town's portal spot, where
its other side stands; through that one back to where it was opened, and both close. It is kept in
the hero's save. The developer tools' **Portals** tab lists the world's portals, each with a switch
and a destination, shows the left-out ones on request and adds portals before the hero; kept in
`user://portals.json`, shown when the world is built again (its button). The town's stash can be
clicked (it has no use animation, so it is listed among the things pointed at).

**Music and buttons**: the start screens and the loading screen play the game's title screen
playlist (music_titlescreen.mus), until the world's own music starts. Buttons click
(UI_Generic_Button_Click, in the menus UI_Console_mainMenu_click) and the menus' buttons sound when
the pointer comes onto them (UI_Console_mouseover_light). The choice of these is ours.

**Films**: the game's films (`Data_D3\Locale\enUS\Cutscenes\*.ogv`, Ogg Theora, with the `.sbt`
subtitles beside them) play over the game, which waits; Esc, Space, Enter or a click skips one
(`viewer/cutscene.gd`). The game's scripts start the interstitials (`PlayCutsceneForPlayer(n)`, e.g.
Crater_Interstitial, CainStrangerRescue_TriggerInterstitial; `PlayerFlagSet(player, flag, false)` clears
the flag that called the film, so it plays once): the act's `Interstitial_ActN_0n`, the
Crusader's or Necromancer's own cut when there is one. Ours, from the films' names: a new hero sees
`Cinematic_1_Intro` and the class's `Interstitial_Act1_00_<class>_<sex>`; the first time a hero reaches
an act, the films between the acts (2_DOC, 3_BlackSoulstone, 4_HeavensGate, 5_Outro with 6_Intro) and
the act's first interstitial; a world's act is read from its name. The scenes' films: Despair's
(Despair_Fight_PostFight, `PlayCutsceneForPlayer`, act IV's interstitial 1), the anniversary Diablo's
(`PlayAnniversaryCutsceneForPlayer`: ours, `D1_Outro_Rogue` for a heroine, `D1_Outro_Warrior` for a
hero) and the ending: after Tyrael's conversation of the list `X1_Cinematic_Outro`
(x1_fortress_MalthaelDead, given by x1_Malthael_Boss_Outro), the class's `Cinematic_7_Outro_<class>_<sex>`
(ours: when). Create New Hero loops the class's `Hero_Create_<class>` film behind the hero.
**Cinematics** on the main screen lists the story's films, the classes' endings and the anniversary's
two to watch again. Not used: `Campaign_Button`, `Adventure_Button` and their `Setting_` cuts, the
films of the game's buttons for choosing Campaign or Adventure Mode.

**Falling into the cathedral**: the portal under Old Tristram's cathedral floor stands at the bottom of
the hole, off the walkable ground; a way off that ground is taken from its edge (its reach grows by the
distance to the nearest walkable square: our own rule). A gizmo of type Destroy Self When Near (60, d3sno
gActorGizmoNames: the collapsing floor) by that way plays its Death once and is kept as "collapsed" (its
Dead pose after a load); the hero is taken when the Death is over (at most 2.5 s, ours). The start
location the hero arrives at may bear Portal Taken Anim Tag (marker tag 0x80e00): the cathedral's is Jump
Down Land, played on the hero once the loading screen has gone (come through the portal, or a game
loaded in the cathedral: the hero starts at that location). The world left is kept in the side file
(came_from), so a ladder that leads back (World To Choose, Adria's cellar) still works after a load.

**Looks that change**: the change-look events (trigger 13, the look's hash at TriggerEvent +0x5c,
after d3sno's layouts) run at their times in the animation being played: a breakable's debris at
the start of its death, Old Tristram's gate's look "b" (no padlock) when its Open pose begins after
the 1.7 s opening (an opening is followed by the Open pose's events). An actor whose animations
change no look uses its own events on message 22 instead (used, opened, broken or killed; our reading,
998 of the game's 1316 such actor events). Actors the story or a script shows or hides fade in or out
over 0.6 s (ours; the game's own fade events carry an opacity we do not read yet).

**Which way particles go** (native/src/d3_particles.cpp, viewer/actor_particles.gd). An emitter's shape, a
cylinder's axis, the world motion curves and "up" are the game world's, whatever way the bone or the actor
carrying the system is turned: a level-up, a massacre or a blinding flash goes out all round the hero, not to
the side he faces. Cards stand as their facing says each frame, and only one facing straight up or down
is turned by its system. Particles that are actors move by the same curves and stand by the same rules. Only
physics cards are launched (within their spread); an actor's launch is for one with a rigid body (not run).
A cylinder's motion goes outwards from where the particle is now, and a plain card with orientation curves
spins about axes of its own. The point a mesh particle spins about is the middle of its box (ours).

**Streaks** (viewer/streaks.gd). Kills close together make a massacre: the count, the bonus experience by the
globals' tiers and the word for each; the time allowed between kills is the globals' for ranged and melee
classes. Things smashed within 2 seconds of each other count too, and from the power's least number on they
give its speed bonus, longer with every further one up to its cap. Traps that kill give resource. Things that
can be smashed are neither lit nor named under the cursor.

**Callouts** (viewer/callouts.gd). The hero's and the hired follower's own scripts are told what happens (a
globe's healing, a kill streak's end, treasure, a quest's count), and say their lines by the scripts' own rules.

**In combat**: the hero is in combat from a blow given or taken until no awake foe is in sight within 40. A health
globe heals the follower and the pets within 50 as well, and so does a health well.

**Rings and mist on water** (viewer/ripple_maps.gd): rings on the water and the trail through the mist are drawn
from above into two maps around the hero, which the water and mist shaders read.

**Particles in animations**: a creature's one-off animation (a script's, a gesture, a blow) puts out
the particle systems its events name, each at its time at its hardpoint: the blacksmith's wife
retching sprays and splashes as she starts, and the burst and steam that hide her turning come as
she ends. One of attach type 1 follows its hardpoint as the bone moves (her mouth as she bends over;
our reading of the type, d3sno names the field only). Each is in the world, not on the actor, so it
outlives the one who made it, and is gone after 4 s (ours). The hero's skills draw their own.

**The first two quests play to their end.** The Fallen Star: Rumford's talk at the gate, the first
wave, his second line and the second wave, the guard's call and the third wave (spawners marked AI
Disabled wait for their scene, ActorEnableAI; the group a Kill Group objective names comes last),
the gate opening (ActorGizmoOperate), Leah at the inn, the villagers turning into zombies, Rumford
at the barricade, where the summoner's zombies beat on the wagon until it breaks (ActorKill; ours:
2.5 s of blows, 15 s at most; its pieces fly apart and the remains sink after 6 s, ours too: the
game breaks it with physics), the Wretched Mothers and the Queen, and Rumford's thanks. The scene's
starter at the gate waits for the hero within 100 of it, about 120 from the fight; when a wanted
group's spawners sleep and nothing lives near the hero for 3 s, the starters near him fire (ours).
The Legacy of Cain: the hero enters the triggers its steps name (objective 7, Enter Trigger, by the
marker's name), Leah follows the hero (`AIBEHAVIOR_TYPE_ESCORT_FOLLOW`) and walks where a script
sends her, through Adria's hut and cellar (the zombies, the journal, the key) up to the cathedral's
door and into the cathedral; a quest item given meets Possess Item. A Shattered Crown: after his
talk the blacksmith leads (`AISTATESET_GBID_TYPE_ESCORT_LEAD`, waiting while the hero is more than 35
away) along his `ActorSetNodePath` path, the markers PathBNode then PathBEndNode, to his cellar; at
each node his scripts hear Actor Reached Path Node (event 6, filter 7 the node's name hash), and at
the last he opens the cellar door and the way down. A node in a closed doorway counts as reached when
he has stopped within 25 of it (ours). A way whose opening a closed door stands in (within 10 of it)
cannot be taken until the door opens or is broken (ours).

**People.** An NPC offers first the conversation a quest step waits for; otherwise its talk menu
and its gossip hold only what the progress and the conversations heard offer
(`scripting.conversation_allowed`, ours after the data): a conversation another one unlocks
(snoConvUnlocks, read by `conversation_info` as `unlocks` and by `conversations_with` as
`locked_by`) waits until that one is heard; a quest's conversation (kinds 11 to 13) is heard once;
a conversation on a conversation list is offered while one of its entries holds (the list the NPC
has now; with none, the entries with a condition of every list naming it); a menu or quest
conversation on no list is not offered, an ambient line on no list is. The heard ones are saved. Friends' hits
never kill: the archers' arrows and Rumford's sword (ActorSetAIState aggressive: he goes for the
nearest foe within 45) wound and the hero finishes (ours). ActorSetIdleAnim and QActorAnim play the
tag given (the zombies on the road eat); a monster placed with AI Disabled stands as it is until a
script wakes it (ActorEnableAI, ActorAddAITarget) or it is hit. At his first step the hero says his
class's Player_EnteredGame_Float line. A line a trigger plays as the hero walks in (New Tristram's
Player_EnteredGame_Callout) is said once a game, not at each entry into the world (ours: we build
the world again at each entry). Text marks `|5he:she;` take the hero's gender, in
conversations and the quest panel.
A cursed chest's waves: its scene enables every spawner at first, but one with AI Disabled puts nothing
out before its own ActorEnableAI, and Group Killed gives its handler the group's name, by which the scene
knows its wave is dead and calls the next. A monster's power without a script that another
power's script starts (PowerStartPower) runs with its animation, built-in effects and contact: a rockworm's
PreBurst starts the BurstOut that brings it up from under ground.

### Things to break, open and read

The hero acts as soon as a thing is near enough, without walking up to touch it (ours): it takes an
item within 7 units, talks to someone or opens a shop within 13, uses an object within 9 (plus the
thing's size) and breaks a thing within its blow's reach; a thing already that near is used at once.

A thing the hero opens or breaks gives what its treasure class holds (actor tag 0x10350) the first
time, dropped as a monster's loot, and stays open or broken: a weapon rack weapons, a bookcase
mostly gold, a chest, a log. Things of gizmo type Destructible (48) or Breakable Chest (23) with a
death animation (tables, pews, chairs, candle stands, barrels) break under the hero's blows or a
click (the hero walks up and swings): the treasure drops and the thing flies apart. The game breaks
these with physics (their Death animation is one frame, named "_Ragdoll"), so we throw its pieces
(the bones of its skeleton, each on its own) from the blow under gravity, turning, to the floor in
about a second (ours); the remains sink away after 6 s. The parts a thing shows only when broken or
opened (its broken look's pieces, an opened chest's lid) are hidden when it is made, so they take their
textures when its look changes. An opened bookcase spills what the actors of its name with "_Books"
or "_Paper" after hold (trDun_Cath_BookcaseShelves_B_Books, _Wide_Paper_A to C): each plays its one
animation once where the bookcase stands (the books tumbling out, the pages drifting down) and lies
in its last pose, also when the world is built again (which actors the game spawns there is our
reading of their names). A thing used once (opened, looted, broken, a trap's chain pulled: all but
doors, the stash and Cain's book) is used up: it is not used again and the pointer passes over it,
as over scenery, so a click there walks to the ground behind it (ours).
A gate or portal is entered by a click anywhere on it: on the ground within its own size (the
marker actor's cylinder or box, scaled, plus a margin: 5 to 14 game units) or on the screen over it,
a column from its ground up as wide as it shows (ours). The hero and the other actors walk round
someone in their way when there is a way round (a path searched with the squares beside the bodies
near them held shut), also in a scene's walks; they stop only when there is none (ours). An actor
part whose shader map is an opaque one (actor_opaque_skin, Cain's) is drawn as an ordinary
material, not as the added light of the layered parts (the town portal's frame), so Cain is solid.
The helper threads that read a world ahead make only data (the meshes' and animations' bytes, the
infos, the decoded textures); the scenes are built from them on the main thread. Building them on the
helpers used the rendering server from several threads at once, which now and then froze a world's
loading for good (a saved game in Cain's dungeon) or crashed it.

The shop's goods are held under the pointer as the backpack's are: a click buys an item, a drag
buys it into the backpack cell or onto the doll slot it is let go over, and a release elsewhere
buys nothing.

Vendors with no treasure class of their own name sell by their trade (ours): Westmarch's as act 4's,
act 3's alchemist as act 1's. The innkeepers and New Tristram's barkeep have empty tables here
(A1_GenericVendor_Innkeeper_Misc, and Vendor_HealthPotion for the others: the potion is never used up),
so they talk instead of opening an empty shop. Healers, the actors tagged 0x70003 (Brother Malachi,
the keep's, Caldeum's and Westmarch's priests), give the hero's life back in full when spoken to.

**Who stands in town.** The artisans (PT_Blacksmith, PT_Jeweler, PT_Mystic and their station shortcuts)
and the followers (Templar, Scoundrel, Enchantress) have town markers with no quest range: they stand
there only once unlocked (`main.actor_unlocked`). An artisan by the game's UnlockCrafter (above); a
follower once a script makes it a hireling (ActorMakeHireling: the Scoundrel's and the Enchantress's
introductions; PlayerHasUnlockedHireling answers from it, kept by the hero as "followers") or the
story has passed its introduction (ours, after the quest ranges that bring each in: TemplarIntro's
end, Scoundrel_Intro's end, EnchantressFollow's start). In Adventure Mode all stand there.

**Followers** (ours): spoken to in town, the Templar, the Scoundrel and the Enchantress join the hero
as their hireling actors (Hireling_*, one at a time). They follow and fight as a script's companion
does, come along into every world, and are kept with the hero; spoken to again in town, they leave.
The hireling spoken to opens its gear (`viewer/follower_panel.gd`): a weapon, the off hand (the
Templar's shield), two rings, an amulet and its own special item (TemplarSpecial, ScoundrelSpecial,
EnchantressSpecial). Items go there from the backpack by a drag or a right click; a click on a
worn one takes it back. The Templar takes one-handed weapons and a shield, the Scoundrel bows and
crossbows, the Enchantress staves and one-handed weapons (the players' common knowledge). An armed
follower hits with its own weapon's damage, scaled by its gear's main attribute; an unarmed one
deals half of the hero's blow. Each follower's gear is kept in the hero's side data.

**Traps** (`viewer/traps.gd`, ours): actors named as traps (chandelier and brazier traps, log
stacks and dropping logs, falling stones, rocks and grates, punji and spike traps, censers) of gizmo
Destructible (48), Breakable Chest (23) or 60 are found in every world: a cathedral's chandeliers and
braziers, the Fields' punji traps, the log stacks of the Highlands and the goatmen's caves. Those of
gizmo 48 and 23, and the barricades (56: trDun_Cath_Barricade_A/B, their way opened) fall when the
hero strikes or clicks them (a blow reaches a thing's nearest part: its actor's box, box_min its centre
and box_extent its half size, turned with it, so a long balustrade breaks when struck at its end; a
hero's missile breaks the first such thing in its way); a trap's switch (gizmo 1 with "Switch"
in its name: the chandelier chains) brings down the trap its marker links to (a switch marker's link
names a trap marker's hash in the same scene; of two traps with that hash, the nearer one still
standing); those of gizmo 60 come down when the hero comes near. A trap plays its Death 1: a fall of
its own (a log stack's roll, a punji trap's snap), or for a chandelier only the broken pose where
it hangs (the game drops it by physics). Ours drops a hanging one (a chandelier, a brazier) at once
under gravity until its lowest bone meets the floor, its Death 1 played on the way down, so it lands
about a second after it is set off wherever the hero is (a brazier's 3.3 s Death used to hold it up
first). When it meets the floor (or halfway through the animation of one that stands on the
floor), its landing sounds play and every monster within its size (at least 11 units; a log's along
its length and 28 units across) is hurt: an ordinary one dies, an elite loses 30 % of its life; the
hero is not hurt. Its animation over, it shows its appearance's second look, "b" (the loose pieces:
a brazier's shards and coals, a chandelier's arms; "a" draws it whole), flies apart as a broken thing
does and its remains sink away; a fallen trap is not there when the world is built again.

A lore chest (gizmo Lore Chest, 65: a book stand, Leah's diary on its lectern)
drops a page as a book on the ground: its treasure class lists the pages (items whose actor names a
Lore SNO, tag 0x10703, read as the conversation of the same name) and the first one not read yet
falls; a lectern of a quest range (Leah's room: LeahJournal_One to _Seven, one shown at a time)
gives the page whose condition ends in the same word, so Leah's room gives her journal's first part
during the first quest. Taken, the page is read aloud and kept as read with the hero. Items missing
from the items table (the journal's first three parts) are found by their actor's name hash (an
item's gbid is the hash33 of its lower-case name). Transmog rows (item flag 27) never drop.
A drop flies in an arc from where it fell from and lands on open ground in the hero's own walkable
area (never inside a wall or on a ledge out of reach); its name shows once it lands (over the names
laid out on the screen ten times a second: from the lowest up, a name that would cover another goes
up above it: ours), and a click on
it goes before the lectern or rack beside it (ours). A page taken is read aloud: a page's line has
no length of its own, so its bank's samples go in order when they are as many as the lines (ours).
Whatever was opened or broken stays so, once only: a second click gives nothing, and the hero's save
keeps it by place (world, actor, where it stands), so a rebuilt world shows it open or gone.

### Shops

**Serving.** A vendor or artisan steps up to the counter when its window opens (anim tags Selling Idle
Intro 0x90001, then Selling Idle 0x90000 held), works when the hero trades or a service is done (the
blacksmith's hammer 0x115f0, the others' Use emote 0x64209) and steps back when it closes (Selling Idle
Outro 0x90003, else Selling Idle to Idle 0x90002); an actor without one of them skips it. Trades play
the game's UI_BuyItem and UI_Sell, a shop's tabs UI_Panel_Vendor_Tab_Generic.

**Artisans** (`viewer/artisan.gd`, the game balance's recipes, salvage levels and enchant cost
scalars, and the .rcp recipes, read by `balance_info` and `recipe_info`): a click on the blacksmith,
the jeweler or the mystic (PT_Blacksmith, PT_Jeweler, PT_Mystic, in every town; their stations,
the PT_*_Shortcut actors, open the nearest one's) opens its window beside the inventory, in the
panels' game art. The blacksmith crafts (RecipesBlacksmith.gam: a recipe's level, gold cost and
ingredients; its .rcp's item, fixed affixes and random affixes rolled), salvages (ItemSalvageLevels:
the row of the item's level, the treasure class of its quality) and trains; the jeweler combines gems
(RecipesJeweler.gam), takes gems out of items and trains; the mystic enchants (one affix of an item,
always the same one once chosen, replaced by one of two rolled for it or kept; the item's
EnchantAffixCostX1 times the use count's multiplier, and its X1 enchant ingredients) and trains. An
artisan's level starts at 1; each Train row (level 0, "..._Train_LevelN", its gold) adds one; a
recipe is offered from its level on, except those flagged 1 (our reading: 2 taught by training, 1 the
plans and designs learned from items, not read yet). Levels, enchant counts and the enchanted affix
are saved with the hero. Sounds: UI_Panel_Crafting_CraftItem and ..._ItemComplete, UI_Salvage,
UI_Panel_Crafting_Train, UI_Panel_Crafter_Jeweler_Button_RemoveGem, X1_UI_Panel_Mystic_Enchant,
UI_Panel_Crafter_Mystic_ItemComplete, the tabs' UI_Panel_Crafting_TabMenu and the blacksmith's
Object_A1_Blacksmith_Hammer at the anvil.

**Durability, repair, plans and transmogrification.** An item's durability is its Base Durability
(item +0x64) times the globals' nDurabilityScaleFactor (`Globals\globals.glo`, 10). When the hero
deals or takes damage, at most once per the globals' durability loss frequency (60 s by default),
every worn item loses one raw point (from hero level 10); dying costs every worn item a tenth (ours).
The tooltip and the repair list show the raw points integer-divided by the scale factor (Leoric's
Crown 250 / 250). A broken item gives nothing (no armour, no attributes; a
broken weapon strikes as bare hands) until the blacksmith's Repair tab mends it. An item is
repairable when its shown durability is below its shown maximum; the cost is floor(0.5 + its buy
price without markup or sockets x the shown share lost x flRepairCostScalar, blended towards
flRepairCostScalarHighLevel from item level 50 to 58), at least 1, one item (UI_Panel_Crafting_Repair)
or all (UI_Repair_All). A plan or design
(an item with RecipeToGrant or TransmogsToGrant) used from the backpack teaches its recipes (the
recipes flagged 1 are offered only once learned) and unlocks its looks (INV_CraftingPlan_* sounds).
An item worn unlocks its own look unless flagged CannotUnlockTransmog; the mystic's Transmogrify tab
gives a worn item (not flagged CannotBeTransmogged) another unlocked look of the same kind, from the
look's TransmogUnlockCrafterLevel, for the item's TransmogCost (X1_UI_Panel_Mystic_Transmog); the
hero is dressed in the looks. Wear is saved with the hero; the artisans' levels, the learned recipes and
the looks are the account's per game mode (kept in the stash file's partitions, each hero's earlier own data
merged in once). A legendary
that a monster drops falls unidentified. (An item's tooltip names its type in the game's words:
`StringList\ItemTypeNames.stl` by the type's name or its nearest parent's, "Hełm" for GenericHelm.)
Its tooltip shows its name, type, armour or damage and
"Unidentified" (the game's word), it cannot be worn, and a right click in the bag identifies it (the
game casts for a moment; ours is at once); the mark is saved with the item. Gems: a right click on
one picks it up and a click on an item with a free socket sets it; the jeweler takes them out again.

**The vendor's and artisans' windows** use the game's own art (`viewer/window_art.gd`): a vendor's
2DUIVendor_Shop window with its X, the goods' tabs as the 2DUITabs side tabs; the artisans in the
blacksmith's 2DUIVendor_Blacksmith_Default window, the services down its left side as its icons
(anvil, salvage, repair, training) or the 2DUITabs ones (gems, remove gem, enchant, transmogrify),
the jeweler's and the mystic's own 2DUIArtisan_* panel inside. A window keeps its frame's proportions.
With the game's UI files the artisans' window is the game's own at full size where the game puts
it: the vendor frame (Shop.ui; the artisan's name and level as its title, the services on its side
tabs, the gold) holding each service's page: Crafting.ui (the recipes as item images in its list,
the one picked showing its item, its ingredients with held/needed counts and the Craft button),
Salvage.ui (its anvil salvages every normal item carried; the items below one by one), the frame's
repair page, Enchant.ui and Transmogrify.ui (the item chosen in the page's item slot) and
VendorTraining.ui. Items are images in dark slots; name, stats, cost and materials are in the
tooltip, as in the game's windows.

**Loading screens** show the act of the world being entered (a campaign waypoint's act, else its
name's: a2/ca, a3, a4, x1): the game's 2DUI_Bnet_LoadingScreen_ActI..ActV and the act's name.

`viewer/shop.gd`: a click on a vendor (an NPC whose actor has a vendor treasure class, the class named
as the actor: A1_UniqueVendor_Fence_InTown_01 sells A1_GenericVendor_Fence_InTown) opens its shop
at the left and the inventory at the right, unless a quest wants a word with it first. Each of the
class's treasure entries is a tab (Weapons, Armor, Jewelry, Miscellaneous, in the game's words),
rolled at the hero's level once per built world (ours: the game rolls the goods anew every
nMinutesToRerollVendorInventory, a server value not read). An item costs its Cost (item +0x48) and
its affixes' Cost (affix +0x54) times the vendor's Price Markup (actor tag 0x41000); a left click
buys it when the gold and the backpack's room allow, a right click on a carried item sells it for its
SellOverrideCost (item +0x54) or else the globals' share of its price (flSellPricePercent, 6%), quest items excepted. Items
are dragged too: from the shop into the backpack or onto the doll (bought), from the backpack or
the doll onto the shop (sold); in the inventory, within the backpack (onto another item they swap
places), onto a slot of the doll (put on there), from the doll into the backpack (taken off there)
and out of the windows onto the world (dropped on the ground). The shop
closes with Esc, Close, or when the hero walks away. In New Tristram, Radek the Fence sells weapons,
jewellery and armour from the start; the other vendors come with the story.

### Quests on screen and their rewards

`viewer/quest_tracker.gd`: a panel at the top right names the quest the hero is on (StringList
Quest_<name>.stl, label Name) and lists its steps (Step<uid>Splash, an objective's
Objective<uid>Desc when it has text) in the chosen language, the last two done ticked and the
current one with its count. The game's "!" (its effects `NPC_ExclamationPoint` and
its embers) stands over the people a quest wants the hero to talk to now (a quest conversation of
theirs not heard yet); its height above them is ours. A step done gives its reward (quest step +0x18
reward kind, +0x38 treasure class, +0x3C experience tier, +0x40 gold tier; ExperienceTable
QuestRewardTier1..7 and QuestRewardGoldTier1..6 at the hero's level): The Fallen Star's last step
gives 140 experience and 580 gold at level 1 and its treasure class; the panel says so for a while.

### Lore, tutorial tips and the camera

`viewer/journal.gd`, from the game's own files (`native/src/d3/journal.*`: `lore_info`,
`tutorial_info`, `observer_info`):
- **Lore** (`Lore\*.lor`: category, flags, reward level and tier, its conversation, its signature
  in LoreSignatures.stl). An entry is learnt once, from three sources:
  - a lore page or book: its actor's lore tag;
  - a script: PlayerLearnLore;
  - the first kill of a monster type whose `.mon` names its bestiary entry (+0x3E8). This one is
    read aloud by its conversation, as a script's is.
  
  The status line says "New lore" with the title (Lore.stl at hash33 of the entry's name). It is kept
  as the quest flag `lore:<name>`.
- **Tips** (`Tutorial\*.tut`: flags, fade and recur times in ticks, showings until learnt, arrow,
  offset). A script's ShowTutorial shows one, and so does the first wound to half life (HealthPotions:
  ours, the game decides it in its code). Its title and text come from Tutorials.stl (hash33 of
  name + "_title" and of name), with the colour markup dropped and the button icons written as words.
  - It fades after its time (else after 20 s: ours) or with its x.
  - It counts as learnt after its showings (never when 0).
  - It may come again only after its recur time.
  - Where it stands and its arrow are ours: the game's code picks the control it points at.
- **Camera** (`Observer\*.obs`). The isometric view uses the game's `observer`:
  - field of view 35 degrees;
  - 42.2 degrees above the ground;
  - 98 units from the hero.
  
  Its yaw is not in the `.obs` files: it is read from the scenes' own cards. The bushes and tree
  crowns built of upright cards (Highlands_RedBushA, BushA_trOut_OldTristram, Bush_A_Wilderness and
  others), in every outdoor area, all face one way, leaning back 13 degrees, and so do the banners
  round New Tristram's waypoint; the view looks at them face on (from game (1, 1) toward (-1, -1)).
  At our earlier 45 degrees, a quarter turn off, they were seen edge on as flat strips.
  A script's SetCameraObserver switches to another
  camera, and SetCameraDefaults goes back to `observer`.

### Trails and cloth

`native/src/d3/cloth_trail.*` reads two kinds of files (our clean-room description):
- **What a particle file sets off** (`particle_info` "event_items", `viewer/particle_events.gd`): as its system is
  made, told to stop and gone, and as each of its particles is born and dies: sounds, systems of their own (a meteor's
  strike), explosions, shakes, lights, effect groups. No more than `max_systems` of a file run at once.
- **Trails** (`Trail\*.trl`, `trail_info`): a ribbon laid between two moving points. The file gives:
  - how many ticks of positions the ribbon spans;
  - how long it is laid and how long it fades;
  - its colour and opacity over its life and along its length;
  - its shader map and its scrolled, tiled textures.

  Its type makes it one ribbon, two crossed ones or a tube (`circle_segments`); with flag bit 3 it is fainter
  seen on its edge. It has no width: the ribbon spans the two hardpoints the ADD_TRAIL event (type 4) names.
  `actor_info`, `animation_info` and `effect_group_info` give that event's trail file and both
  hardpoints (`hardpoint`, `hardpoint2`).
- **Cloth** (`Cloth\*.clt`, `cloth_info`): the simulation's settings: stiffness, density, damping,
  wind, buoyancy and collision planes. The cloth's mesh, its links and pins are in the appearance
  (`cloth_data`). `native/src/d3_cloth.*` moves it at 60 steps a second and `viewer/cloth.gd` runs the
  nearest 24 pieces within 60 units; the wind's gusts and the solver's constants are ours.

### Skin overlays and ground plants

- `viewer/skin_overlays.gd` lays a creature's overlay textures (its material's slots 25 to 40) over its
  skin: blood, the burnt, frozen, electrocuted, arcane and poison deaths, and frost, chill and poison
  while they last. The zombified, sand, stoned and plague ones have no caller yet.
- The hero's weapon glows with the effect of its strongest elemental affix.
- `viewer/clutter.gd` grows grass and other plants from the scenes' ground samples (`sample_grids`),
  near the hero only, lit by the scene's lights.

`viewer/trails.gd` draws a trail:
- the two ends follow their bones;
- the ribbon is additive when the shader map says so;
- a "bloom" shader map's ribbon is drawn with colour and opacity doubled each (ours, for the game's
  glow: the textures keep their shape in the alpha, `Trail_phys_sharp` at most 0.45).

Trails come from:
- **The hero's swing.** A weapon uses its own actor's trail (the legendaries: the Zweihander's, a
  lightning sword's). Without one, it uses the game's `weapon_norm_trail_switcher.efg`, between
  `HP_Trail1` and `HP_Trail2`: its trail for the weapon's damage (physical, fire, cold, lightning,
  poison, arcane, holy), by the first affix named `<Kind>D` (FireD, HolyD; our reading), else the
  physical one. Melee weapons, bows, crossbows and wands have those two hardpoints; shields, orbs,
  mojos, quivers and armour have none. The trail is laid over the stroke the attack animation marks
  with two events of trigger 6 (Monk_Male_1HS_Attack_01: 0.26 s to 0.48 s; our reading), not from
  the swing's start, when the sword has hardly moved.
- **Monsters' strokes** come with their animations (below): the two-handed skeleton's attack keys
  `skeleton_axe_trail.trl` at 0.57 s. No monster of the Cathedral's first level has `HP_Trail1` and
  `HP_Trail2` of its own.
- **Animations.** Their keyed ADD_TRAIL events come at their times, for example the Ghoul's
  whirlwind and the Butcher's axe.

### Explosions and camera shakes

`native/src/d3/explosion.*` reads explosions (`Explosion\*.xpl`, `explosion_info`) and camera shakes
(`Shakes\*.shk`, `shake_info`). They are set off by events: an effect group's items, and the keyed
attachments of an actor's animations (a monster's attack, a death, the Cathedral bridge's fall).
- **An explosion** (`physics.gd` `explode`) pushes the bodies still falling or lying on something
  that may give way.
  - Its speed is in game units a second, and below zero it pulls in.
  - It pushes fully within its radius and fades to nothing over its falloff.
  - A radial one pushes away from its centre with its direction as a bias. The others push along
    their direction, in the source's frame or the world's.
  - Each body takes a random scale and is pushed with its chance. A lasting one pushes every tick.
  - Bodies already on the ground for good are let be (ours).
- **A shake** (`viewer/shakes.gd`) moves and turns the camera:
  - each curve is linear between its nodes over the shake's time;
  - its amplitudes swing as sines at their rates;
  - it is full within its min range of the hero, fading to nothing at its max range;
  - a looping one wraps between its loop points while its source stands (at most 10 s, ours), then
    fades over its outro.
  - The observer's shake scale applies.

### Interface files, fonts and Anim2D

`native/src/d3/ui.*` reads the game's 2-D interface files:
- **Dialogs** (`UI\*.ui`, `ui_info`): each control with its full dot path and type (window, button,
  text, stack panel ...), and its attributes by id.
  - Attributes include position and size on the 960 x 720 canvas, image frames, font, size, colour,
    case, and the string key of its text.
  - The named styles are read too.
  - `ui_key` gives a control's 64-bit key: FNV-1a 64 of the lower-cased path.
- **Fonts** (`Font\*.fnt`, `font_info`): the pre-rendered glyph atlases, one table of glyphs a point
  size (bearing, height, advance, atlas frame) and the kerning.
  - The atlases are decoded from the Switch texture layout (block-linear) into images.
- **Anim2D** (`Anim2D\*.an2`, `anim2d_info`): flip-books of named texture frames, or a solid colour,
  with the frame rate and whether it loops.

`viewer/game_fonts.gd` turns a font's 720-line size into a bitmap font, and reads a text control's
look from a dialog. The tutorial tip takes its title and body from the game's `Tutorial.ui`:
- the title in ExocetLight, orange, in capitals;
- the body in SansSerif.

The console sizes are for a television, so the tip never goes below 14 pixels (ours).

`viewer/ui_dialog.gd` builds a game dialog from its `.ui` file as Godot controls:
- windows with their images, buttons with their four state images, texts in the game's fonts and
  colours (their string keys in the hero's language), progress bars and stack panels (in a row, a
  window with no width and attribute 171 set is as wide as its text: our reading of the files, so a
  header stays between its two caps however long the language's words are);
- named styles, templates and child specs (`ui_info` returns those too) dress the controls;
- an image named `UI:<frame>` is found in the `Textures\2DUI*` atlases by the frame name's hash. The
  index takes about ten seconds to build, so it is kept in `user://ui_frames.json`;
- the 960 x 720 canvas is scaled to the window's height and kept to the dialog's anchor (left, right,
  centred); "Stretch" images span the window.

The game's own windows are used in place of ours once the game folder is open:
- **game menu** (`GameMenu.ui`). The buttons the engine has nothing behind are left out: achievements,
  credits, what's new, log out, open to public. Customer Service opens the developer tools (ours),
  and the difficulty emblem opens the difficulty window. Its current settings show the quest the
  hero is on (its title) and the difficulty's name; the minimap and the quest tracker fade out
  while it or the options are open;
- **death** (`DeathMenu.ui`): the title, the seconds left, and Revive at Last Checkpoint (the hero's
  start, at once);
- **questions** (`Confirmation.ui`), e.g. deleting a hero;
- **hero** (`Character.ui`, P): name, class, level, experience, the four attributes, the armour on
  the shield and the damage a second (the weapon's average hit times its attacks a second times
  the main attribute's share; the inventory's Damage row too) and the five resistances. The pluses
  and the unspent points are ours: the game has no points to spend.
- **inventory** (`Inventory.ui`, I):
  - our doll's items sit on its slots, the main hand at the left;
  - the backpack sits on its grid;
  - it shows the gold, and its attribute rows are filled in.
- **shop** (`Shop.ui`): our tabs sit on its side tabs, and the goods go two to a row in its goods'
  region (image, name in the quality's colour, price), with the gold below.
- **waypoints** (`WaypointDialog.ui`): its act tabs and one entry for each reached place. The file's
  entry button is a magenta stand-in (`Waypoint_Btn_TEMP`), so we draw it by its lightness in the
  window's brown.
- **stash** (`Stash.ui`): our three tabs on its first three, our cells on its grid of 7 by 10.
- **skills** (`SkillPane.ui`, K):
  - a plate for each slot of the bar (right mouse button, 1 to 4) with the skill's icon, name and key;
  - a click on a plate shows our list of the kit's skills over the plates; a double click puts the
    chosen skill on that slot;
  - under each skill its runes: one unlocked by the hero's level is chosen with a click (marked, and
    named on the skill's plate);
  - the game's own chooser (`ActiveSkillSelect`) and the passive skills are not used yet.
- **conversations** (`ConversationDialog.ui`): a conversation chosen in an NPC's talk menu shows
  each line in the game's box at the bottom (the speaker's name and the line; its X ends the
  conversation). Every other line (a scene's, a float, the hero's own) shows in a strip of ours
  at the bottom, over the hero's bar, with the speaker's portrait and name, not over the speaker's
  head (the user's choice; Quest Dialog Subtitles off hides it). The portrait is the speaker's
  own picture in the game's files (its actor's Portrait Image tag, a frame of the `2DUIPortraits`
  atlases); an actor that names none has no picture.
- **lore journal** (`Lore.ui`, J, and the bar's journal button): the entries learnt, by title; a
  click shows the entry's text (its conversation's lines) with List and Listen (read aloud). Ours:
  the order (as learnt); the game's sorting box is not used.
- **start screen** (`BattleNetLogin.ui`): its logo and its column (Options, Cinematics, Exit; Manage
  Account opens the developer tools). In place of the Battle.net login, two buttons: Single Player
  (the heroes) and Multi Player, which says "Not supported yet" in the game's message window.
- **select hero** (`BattleNetHeroSelect.ui`): our list of saved heroes in its frame, its Create,
  Select, Delete and Cancel buttons; in its summary the title of the quest the hero last played
  (Quest_<name>.stl "Name"; level and class for a hero with none), its difficulty and its name.
- **create hero** (`BattleNetHeroCreate.ui`): our class list and name box on its places, its
  male/female, Create and Back buttons. At the right the chosen class's title and emblem, its film
  (Hero_Create_<class>) in the square, and the game's words for it (Bnet_Classes: <Class>Summary and
  <Class>Description1-3 by the skill icons), their "|5his:her;" parts for the chosen gender.
- **options** (`Options.ui`, its controls window): our pages (video, sound, gameplay, keys) and
  buttons in its place; the game's own rows are not used. The window has no art of its own (it is
  the console layout), so our options frame is drawn behind the pages. Opened from the start
  screen, the start screen's art stays behind them.
- **menu scene** (`Worlds\BattleNet_Act1Screen`, `Scene\BattleNet_MainScreen`): behind the start
  screen and the hero screens, in a view of its own (no hero, no weather). Its painted planes line
  up for one camera, which the data does not hold: ours was found by looking. Parts with no material
  known are not drawn; `scene_skybox_opaque` planes are opaque whatever their alpha holds.
  What moves in it, placed by looking: the mist plane (`BattleNet_mainScreen_mistplane1`: the colour
  texture's alpha is where it lies, the alpha texture drifts across it as its wisps; our shader), the
  raven flock (`BattleNet_ravenFlock`) pecking on the rock, then flying off once, a raven perched on
  the tree (`Raven_Perched_frontend`), and the moon's light (`BattleNet_MainScreen_Lightbeams`, added,
  in a cooler colour than its texture, with its dust). The actors are lit by a moonlight of ours.
- **map window** (`Map.ui`): Tab, the game's key, opens and closes it (Esc closes it; Shift+Tab, ours,
  hides the minimap). The minimap is drawn in its place for the map, farther, with the same explored
  ground, icons and arrows; its zoom buttons bring it nearer or farther; its title is the level area's
  name (`LevelAreaNames`). Of its instructions only the line on closing it is kept, with our key.
- **minimap frame** (`Minimap.ui`): the minimap in its place, under its torn-edged frame; the level
  area's name above it and, while the options show a clock, the computer's time under the name (in
  place of ours). Its boosts, the PvP map and its map button are left out. Foes show as red dots
  (elites larger, in their rank's colour) only within 60 units of the hero, on the minimap and the
  map alike (ours), so the map does not give away the whole level's monsters.
- **resistances**: the affixes' attribute 93 (its parameter the damage type: 0 physical, 1 fire,
  2 lightning, 3 cold, 4 poison, 5 arcane) and 96 (all types) now roll on items and count with
  gems; the hero's resistance to a kind is the worn items' to it plus to all. A blow of that kind
  loses resistance / (resistance + 5 x level) (the commonly quoted reading, ours like the armour's);
  a monster's blow is of the kind its power's name says (Fire..., Cold/Frost/Ice..., else
  physical), an elite affix's of its affix's (Molten fire, Plagued poison, ...: ours);
- **Alt+Enter** (as on the game's PC build): windowed and back to the full screen mode last chosen
  (borderless at first), saved as the video options' Window Mode;
- **messages** (ours): in a game the status line stands above the skill bar and a message goes
  after 4 seconds; the viewer's own notes (walking, reach, populations) are not shown there;
- **creatures' bars** (`ConsoleHUD.ui`): the creature hit, in the game's bar for its rank: a normal
  one's (`hp_bar_normal`), an elite's minion's (`hp_bar_minion`), and the special one for champions,
  rares, uniques and bosses (`hp_bar_special`), its name in its rank's colour and its affixes under
  it, in place of ours. The bounty target's and the avenger's bars are not ours.
- **tutorial tips** (`Tutorial.ui`): in the game's frame (`2DUITutorial_Console`: its top with the
  shield and the line under the title, its bottom; `TutorialTooltip_Middle` between), as tall as the
  tip's text. The console's button in the tips' texts (`{icon:r1}`, the potion's) shows our key.
- **player frame** (`ConsoleHUD.ui`, player 1): at the bottom left, the game's frame and glass with
  our resource globe in its globe, the life in its bar (the fill ours: the game draws it with a shader),
  the experience and the level. The PC frame around the globes is a 3-D actor that the console
  builds have not. The shrines' buffs in its buff slots above the life bar: the game's icons
  (`2DUIBuffIcons`, `Buff_<name>`; Reloaded shows Skill's, Hoarder Fortune's: ours) with the time
  left. Its potion window is not shown: the potion is on our skill bar.
- **quest tracker** (`EventText.ui`): at the right under the minimap, the quest's name in its
  title font and our lines (steps done ticked, the current objectives with their counts) in its text
  font.
- **the bar** (`GameHUDPC.ui`):
  - our globes, skill slots, potion and portal sit on its places;
  - it supplies the experience bar and its skills, inventory, quests and menu buttons;
  - its stone frame is a 3-D interface actor and is not drawn.

The game's SansSerif is every other control's font.

### Monsters

Each monster's AI behaviour (`.aib`, its states by slot) and states (`.ais`, lists of decisions:
priority, weight, cool-downs, conditions, the power to use and the state to switch to) are read
natively (`native/src/d3/ai.*`, `ai_behavior_info`, `ai_state_info`, and the monster's skills in
`monster_info`); `viewer/brains.gd` picks a decision twice a second from the conditions it can read
(distance, life, having a target, time alone, may summon) and every monster uses the powers its
brain names: it walks, attacks, shoots, backs away, circles, stands, or summons. A summoning power
brings the monster's own summons (monster summon actors, so many per cast, at most so many alive
and in all: the Wretched Mother one skinny zombie at a time, three in all), which climb out of the
ground beside it and hunt the hero. An entry that only switches to an empty state slot is left out
(it would shadow the rest). The current script comes first: an actor playing a scripted animation,
sent somewhere (ActorMoveTo), following the hero, set fighting by its scene or with its AI off is
moved by that, not by its brain. Spawners
keep their tags' times and limits (first and next spawn, at most so many at once and in all), put
out their Spawn Actor, and the monster comes out of the ground with its spawn animation; the
town's archers shoot the nearest foe. A monster a script or spawner puts out faces as the marker it
comes at, so its entrance plays where it should (the Skeleton King rises off his throne and walks
down its steps). One put out at a creature, in its place, faces as that creature stands then: the
blacksmith's wife turned into her zombie, a villager into a skinny one. A script's Spawn 1 to 10 (as
the wife and the villagers turn) that the new one has no animation for plays its Getting Summoned
(`Zombie_Female_spawn`, the skinny zombies' plain rise), else the first of its ways in out of the
ground (ours: which tag stands in is not described). It does not come out of the ground where the
other stood: it fades in as the other fades out, and a way in that starts under the ground starts
where its body is first half up (its bones' mean height against the end's; the wife's zombie rises
from a crouch, as she was bent over; ours). A foe a script sets on the monsters' team or aggressive hunts the hero; a townsman
or ally set so takes on the foes (never itself). A laugh, a taunt or an emote is no blow. Townsfolk
whose brains look for the hero do not hunt him. Ours: one monster summons at most 20 in all,
whatever its own caps read.

**Boss fights.** A scene waiting for a gizmo used (the Skeleton King's crown: his fight's phase 1)
hears it when the hero uses one of that kind, and a gizmo with no use animation is still used. In a
world of a boss encounter (`BossEncounter`'s worlds) the ways out but the one the hero came by stay
shut, their portals hidden, while its boss lives: in the campaign while the encounter's quest range
holds, in Adventure Mode until the boss falls in that visit (the game's own throne portal starts
disabled and its scene enables it when the King dies; ours does the same for every boss).
A boss placed off the walkable ground waits there until its scene puts it on the ground (the Spider
Queen dropped from her web) or wakes its AI (Belial's true form fights from where it stands, rooted).
Creatures and things tagged for the other mode (Disabled in Story Mode Games 0x806, Disabled In Open
World Games 0x80805) are left out, so Gluttony's adventure copy no longer stands beside the story's.
While a boss fight is on, a conductor proxy with no quest range also starts its scene unless the
scene is an adventure or event one (Azmodan's fight). A scene's trigger message can name its trigger
by the proxy's link (filter 21: Azmodan's "trigger") as well as by marker name, and an in-range
message by actor (filter 4: Maghda's). Monsters use their own skill list (the `.mon`'s powers, by
weight, reach and timer) when their brain only moves them (Maghda's bolts and summons); shields and
auras are no blows.

### Saving

The hero's level, experience, gold, carried and worn items, skill bar, difficulty, place, quests,
heard conversations and read lore are saved every 20 seconds and on Leave Game (back to Select
Hero) and Exit Game, as the game keeps heroes (`viewer/heroes.gd` over the native save calls): one
hero record per hero, `user://heroes/<16 hex>.dat`, with the last save point, the quests and their
steps in it, `user://account.dat` beside the folder, and a small side file per hero for what the
record has no place for (the world path, experience, gold, heard conversations). Heroes of the
earlier JSON format are converted once; their old files stay as `*.json.old`.

Our choices where the data gives no rule are written in the files that make them.

**Menus** (`viewer/menus.gd`), laid out as the game's own on the computer (its string lists
`ConsolePause`, `GameOptions` and others give the words; only options the engine honours are
offered):

- **Esc** opens the **Game Menu** over the darkened world: at the left the logo, "Game Menu (Esc)",
  **Options**, **Developer Tools** (ours, where the game has its customer service), **Leave Game**
  (back to the start screen) and **Exit Game**; at the right the **Current Settings**: the place,
  **Lower Difficulty**, **Raise Difficulty**, **Change Difficulty** and the difficulty's emblem and
  name; **Return to Game** at the bottom. Esc again goes back one window.
- **Change Difficulty** opens the **Game Difficulty** window: the chosen difficulty's emblem, name
  and life and damage multipliers at the left, a stained glass window for each difficulty read
  from the game in a row that scrolls at the right, **OK** and **Cancel**.
- **Options** has its pages as a column of buttons, in the game's order. **Video**: Window Mode,
  Resolution (the 3D scene's, with FSR), Vertical Sync, Max Foreground FPS, Calibrate Gamma, Shadow
  Quality, Anti-Aliasing, SSAO, Reflections, Low FX (hides particles), Separate Drawing Thread
  (experimental, off at first: drawing on a thread of its own, from the next start on; kept in
  `override.cfg`, which can be deleted should the game not start with it). **Sound**: Master, Effects,
  Voice, Ambient and Music Volume, each with its share and a switch (Enable Sound, Enable Music; the other three switches are ours). **Gameplay**: Text Language (the
  names' language), Item Labels, Quest Dialog Subtitles, Show Clock. **Key Bindings**: a table of
  Command, Key 1 and Key 2 (fixed for now). A change shows at once; **Cancel** (or Esc) puts back
  what the window changed, **Apply** keeps it, **Accept** keeps it and closes, **Defaults** sets
  the shown page's defaults. All are kept for the next start.
- A world opened at the start (`--native-world`) first shows the **start screen**: **Start Game**,
  **Options**, **Developer Tools**, **Exit Game** at the left of the game's main screen art
  (`--no-start-screen` skips it).
- **Developer Tools** (F10, or the **Menu** button at the top left) is a window with tabs:
  **Browser** (export and game folders, list mode, filter, the list), **Info** (what the shown
  thing is and how it was read), **World** (marker groups, mist, baked and game lights, particles,
  game or file names, walkable squares, collision), **Hero** (class, weapon, armour, skill and its
  description, the camera following the hero) and **Model** (outfit, attachments, parts,
  animations). It opens at the start unless a world is shown.

The menus speak the language chosen as Text Language: `viewer/game_text.gd` finds each English
label among the enUS entries of the game's string lists (`ConsolePause`, `GameOptions`, `General`
and others) and shows the same entry of that language's list; a label the game does not have
(Developer Tools) stays English; inside the game's options window our pages are translated too. The game's messages are its own sentences where it
has one (`Errors`: "Not enough gold.", "You cannot equip unidentified items."), and lines with
places are filled in ("Required Level {s1}", "Durability: {s1} / {s2}", their colour marks dropped).

With a game folder the start screen, the menus and the developer tools wear the game's own
interface art, read from it at run time like everything else: the start screen's background and
logo, window frames, framed buttons, fields and tabs, the difficulties' stained glass windows and
emblems (frames of the `2DUI_Bnet_Buttons`, `2DUIConsoleMenu`, `Battlenet_MainScreenBackground`,
`2DUIConsoleLogo_x1_1` and `2DUI_Bnet_GameDifficulty` textures, the frames drawn as nine-patches); without one they keep Godot's plain
look. Below, "left" is the Browser tab and "right" the other tabs.

- Left: open an export folder, choose **Actors** or **Meshes**, filter by name or handle.
- **Game actors (export on demand)**: set the **Game folder** (the `.cpk` files), the **d3sno folder**
  (the folder that holds the `d3sno` package) and the build once, then press **Load actor list**
  (a few minutes, once per game folder; the list is kept). Type in the filter to search, and
  double-click an actor (or press **Export and show**): the viewer runs `d3sno export --select` into
  the open export folder and shows the actor when it is done. A ✓ marks actors already exported.
  This needs Python and d3sno 0.27 or later on the same computer; the viewer itself still reads only
  the export folder. With d3sno 0.31 or later the viewer keeps one `d3sno serve` process open for the
  whole session (with its cache in the viewer's user folder), so after the first pick an actor
  exports in seconds; with an older d3sno it runs d3sno once per pick.
- Right: the actor's links and mesh statistics, its outfit, its parts and its animations.
  Greyed-out animations are in the animation set but not in the export.
- **Outfit** (d3sno 0.29 or later): an appearance holds every variant of a character. Choose a
  look, an armour style for each body slot and a hair style (the hair as cut under a helmet: the
  helmet itself is a separate actor, attached under **Attached** below); the viewer draws the matching parts
  with that look's textures. It starts with nothing equipped, in the actor's own look. With an
  older export every part is drawn, and the **Parts** list switches them by hand.
- **Attached** (d3sno 0.30 or later): a helmet, shoulder pads, weapons, a shield or a quiver are
  separate actors placed at the character's named hardpoints (`hp_helm`, `hp_left_shoulderpad`,
  `hp_rightweapon`, `hp_shield`, ...). Press a slot's button: the list switches to the game actors
  with a hint in the filter (for example `helm_`); pick one and it is exported when needed and
  attached, following its bone in every animation. **x** removes it. A helmet switches the hair to
  the style cut for helmets.
- Mouse: left drag orbits, right or middle drag pans, the wheel zooms, **F** frames the model.
- Options after `--`: `--export=DIR`, `--render-scale=S` (3D view size, default 0.75), `--actor=HANDLE`, `--mesh=HANDLE`, `--anim=N`,
  `--time=SECONDS` (pause there), `--parts=0,3,7`, `--look=N`, `--slots=2:5,9:0,hair:1`,
  `--game=DIR`, `--d3sno=DIR`, `--build=switch`, `--load-list=1`, `--fetch=NAME` (export this game
  actor and show it), `--attach=hp_helm:NAME,hp_shield:NAME` (export when needed and attach),
  `--view=YAW,PITCH,ZOOM,HEIGHT` (camera angles in radians, distance as a fraction of the framed
  one, look-at height as a fraction of the model's), `--screenshot=FILE.png` (save one frame and quit).

The export keeps the stored coordinates (z up, actors facing +x), as its manifest states. The
viewer turns them to Godot's y-up with one rotation at the model's root. Animations are bound
to the mesh skeleton by joint name.

Some animations were made for a skeleton where a bone hangs under a farther ancestor than in the
mesh. In Barbarian_Female's animations the ponytail root is keyed from the spine in 90 of 268,
while the mesh hangs it from the head, so played as stored the hair jumps up by the neck and head
offsets. When binding, a translation track of a skinned bone whose mean key lies far from the
bone's rest offset from its parent and close to its rest offset from a farther ancestor is taken
as keyed from that ancestor: its translation and rotation keys are turned into keys from the
parent, frame by frame, through the animated bones between (`ModelLoader.reparent_tracks`). The
status line names such bones. Among the 14 player characters only that bone qualifies; helper
bones without vertices (weapon mounts) are left as stored. The export and the native module keep
the keys as stored.

## Reading the game files directly (native module)

### MPQ archives (PC copies)

A folder with `.mpq` archives and no `.cpk` is read as a PC copy (`native/src/d3/mpq.cpp`, written from
the format's public descriptions): header versions 1 to 4, encrypted files, sectors packed with zlib,
bzip2, LZMA or as sparse data, update archives (`d3-update-base-<build>.mpq`: new, patched and removed
files, the highest build first) and the archives of a language. Not read: archives with only HET and BET
tables, PKWARE "implode", audio codecs.

This was tested on made-up archives only (`tests/make_mpq_fixture.py`). The records inside are read with
the Switch copy's layouts, and a PC copy may differ from them, the more so the older its version; that is
still to be checked on real files.

### CASC storage (PC copies of patch 2.2.0 and later)

Choose the folder that holds `.build.info` (or its `Data` folder). The reader (`native/src/d3/casc.cpp`,
written from a description of the format) goes offline from the active build's config through the encoding table
and the index files to the data files, checks every file it reads by the checksums stored with it, and names the
files by the storage's own `CoreTOC.dat` and `Packages.dat`. The platform's files go before the common ones; a
language's files are that language's. Files the copy lists but has not (another language, a download under way)
are left out. Nothing is ever written to the folder. Not read: encrypted files and storages of other games.

The container was checked on the index files and encoding table of a real installation of another game, and the
Diablo III part on a made-up storage only (`tests/make_casc_fixture.py`). As with MPQ archives, the records
inside are read with the Switch copy's layouts, still to be checked on a real PC copy.

The engine is moving from exports to reading the game's `.cpk` archives itself, with no Python. The
native module (`native/`, C++, a Godot GDExtension) holds the readers, ported from d3sno:

| Stage | Reads | Checked against d3sno |
|---|---|---|
| N1 | the archives of a game folder: tables, names, compressed and encrypted sectors, the copy each name reads (archive order, then locale) | every file of the ps3, Switch and x360 builds, byte for byte |
| N2 | `.tex` textures: ps3 linear and Morton, Switch block-linear, x360 tiled; DXT1/3/5, ARGB8888, ARGB1555, L8, A8 | level 0 of every texture as RGBA (a sample for the d3sno side) |
| N3 | the CoreTOC index, (group, handle) to name and back: CoreTOC.dat, or the six x360 TOC files, beside or inside the archives | the whole index of the ps3, Switch and x360 builds |
| N4 | `.app` appearances: skeleton, hardpoints, both geo sets; ps3 draws, Switch and x360 packed rigid and skinned vertices, fat (cloth) vertices with their compact influences; the looks and materials (diffuse texture per look), each part's body slot, armour component and hair style; turned into glTF the way d3sno's export lays it out (bones, skin, cloth skinning) | a canonical dump of every parsed appearance of the three builds (a quarter for the d3sno side); after Godot's import, the 42 meshes of a Switch export, vertex for vertex |
| N5 | animations: `.ani` permutations (Switch in the file, ps3 and x360 with their `.can`), curve decoding; `.ans` anim sets with their parents; the appearance and anim set an `.acr` actor links; each animation turned into glTF the way d3sno's export lays out `anims/<handle>.glb` | a canonical dump of the decoded curves of every animation of the three builds (half for the d3sno side); after Godot's import, the 292 animation files of a Switch export, key for key |
| M2 | level layout: `.wrl` worlds (the scene list, generators reported), `.scn` scenes (terrain mesh, bounds, marker sets), `.mrk` marker sets (markers with their tag maps, read as leniently as d3sno reads them), and the layout of a static world (each marker of each scene's sets moved by its scene's place and rotation, in doubles) | canonical dumps of every scene, marker set and laid-out world of the three builds (all files on both sides) |
| M2 lights | `.lit` light definitions as d3sno's layout table gives them (`effects.decode`): type, flags, duration, priority and the 13 paths of both states (header and nodes; colours as stored RGBA bytes) | a canonical dump of every light of the three builds (all files on both sides: 1486 Switch, 1178 x360, 690 ps3) |
| M3 | navigation and collision: each scene's navigation (d3sno `navigation.parse_scene`: the square grid with heights and flags, cells, neighbours, coarse grid, lookups, borders, special flags; on ps3 and x360 from the scene's `.nav`) and `.phm` collision meshes (`collision.parse_collision`: vertices, triangles, the tree's leaves) | canonical dumps of every scene's navigation and every collision file of the three builds (all files on both sides: 3753 / 2651 Switch, 2568 / 2289 x360, 1747 / 1669 ps3) |

In the viewer, **Game textures (read directly)** lists every texture of the game folder and shows
one when you click it; **Game meshes (read directly)** does the same for appearances, textured with
the same outfit choices as an export (look, armour component per body slot, hair style; the look the
actor of the same name weighs highest first), and with that actor's animations (else, on request, those
of the first actor found that uses the mesh). **Game actors (read directly)** lists the game folder's
actors (`Actor\*.acr`) and shows the appearance an actor links, with its animations and default look.
On a mesh read directly the **Attached** slots take actors from that list: the attached appearance is
read and textured the same way (in its actor's default look) and placed at the hardpoint read from the
mesh (`Attachments.native_json` names the slot hardpoints by their name hash). Options:
`--native-actor=NAME`, also with `--attach=hp_helm:NAME,...`. Checked: the 178 hardpoints of the 84
appearances of a Switch export match its `data/app` JSON; a Barbarian with a helmet, shoulder pads, an axe
and a shield looks the same from the export and read directly.

**Game worlds (read directly)** lays out a world (`Worlds\*.wrl`): each scene's terrain mesh at its
place, and at each actor marker the mesh of its actor in the actor's default look (markers of
conditional sets are drawn too, and counted, except the adventure mode's: a labelled set holding an
x1_OpenWorld, AdventureMode or X1_LR_ actor is left out with all it holds, so New Tristram has no
Tyrael of Heaven, Lorath Nahr or rift obelisk in the campaign; the marker's `label` is its set's).
Each actor whose anim set has a Neutral animation (else
Unalert Neutral; the tags as d3sno's `cov_tags.tsv` names them) plays it in a loop, from a random
point; only the actors within the animation range move, the rest hold their pose: as far as the
default camera shows, zoomed in or out, or by the current zoom (Developer Tools, Hero tab, **Animation
range**). What a monster notices does not depend on it: within the hero's active scenes each looks as
far as its own file says. Monsters and
critters (the actor's `eType`) with a Town Walk or Walk animation rest a few seconds, then walk along
an A* path to a random walkable square of their area near home, turned along the way, cross-fading
between standing and walking; characters (and the hero) stop rather than walk through one another.
When the hero comes within 22 units, a wandering monster or critter stops, stands and slowly turns
to face it, and wanders on a little after the hero has gone (the reach and the turn are our own; the
game's monsters notice by their AI). That is how the townsfolk and critters move; foes follow
their own AI (Monsters, above). Critters (actor type 6) stop no one and are stopped by no one. One
whose actor tag 0x14016 Critter Can Be Squished is set (rats, beetles, spiders, snakes; not the
chickens and frogs) is squished when the hero walks over it (within the hero's body radius plus its
cylinder radius): it plays Death 1, then lies as Dead 1, as a slain monster does, and the effect
groups its death animation names play on it, its blood splat and its sound. Such a group chosen by
topology (`nEffectWeightMethod` 12, EFFECT_WEIGHT_BY_TOPOLOGY, as `master_phys_death`) plays the
item at the actor's Topology (actor tag 0x10450): a rat's 6 is the tiny red splat (our reading of
the order). One that cannot be squished (a chicken, a frog) runs from the hero that walks into it:
away from the hero, its Run-Away Distance (actor tags 0x14017..0x14018, else 25 units) to walkable
ground of its area, at its Critter Run Speed (0x14007, per tick) with its Run animation when 0x14019
Use Run Anim When Scared is set, and it keeps away for its Scared Time (0x14014..0x14015 ticks, else
2 seconds) before it wanders again. Meshes with a skeleton blend with a depth pre-pass, so
hair behind a head stays behind the face. Designer symbols (`eType` 9, such as the large clear spheres
that mark path ends) are counted, not drawn. So are these helper gizmos:
- Gizmo Type 28 Spawner and 44 Trigger, whose meshes are pink rings and coloured volumes;
- 7 Checkpoint and 68 Save Point, red crayon rings;
- 20 Portal Destination (start locations), a grey grid figure: the white figures by the ferry.

A scene's or an actor's part drawn only with `pink.tex`, the editor's stand-in colour (a posed
WoodWraith left in the Highlands' river scenes as a solid magenta tree), is not drawn either.

That they are the editor's helpers is our reading of their textures. A click on an actor picks it (a ring at its feet) and
lists its anim set's animations, sorted by tag, under Animations; the one chosen plays on that actor in
place: movement and standing ones loop, the others play once and go back to standing, and a death
holds its pose, as does any animation of an object (an actor that is not a monster, a critter or a
hero: an opened chest stays open, a dropped log stays down); a click on an actor playing or holding a
chosen animation sends it back to standing (the game has no such return; it is a viewer's convenience).
An actor playing a chosen animation keeps playing it wherever the camera is. A click on an object the
hero can use (an actor that is not a monster, a critter or a hero, whose anim set has Opening, Open,
Death 1 or Death, in that order: a chest, a door, a log trap) walks the hero to it, stopping 5 units
short, and then it plays that animation and stays so (a chest open); a second click closes it. That
these tags mean "use" is our own reading of their names. Objects stand in the way: a gizmo (actor type 2) whose Gizmo Type
(actor tag 0x10301, named by the game's `gActorGizmoNames`) is a door, chest, breakable chest (a log
stack), destroyable object (a cart, a fence), breakable door, gate, shared stash, headstone, switch or
lore chest takes the walk squares under its actor's bounding box (stored as a centre and half extents,
grown by half a square) off the walk map, so neither the hero nor the wanderers walk through it;
triggers, spawners, portals and waypoints do not. A door or a gate the hero opens, or a log stack or a
cart it breaks, frees its squares until it is clicked back; a chest stays in the way when open. A lootable body (a chest kind with a corpse's animation set,
Adventurer_A_Corpse_01) never blocks, and a click on one already searched walks there as on the ground. Copies
of one actor at one place (the town gate is placed twice, once in a conditional set) are used
together. A server prop with its own collision mesh (the town's blocking cart, the triage beds, a
boarded cellar door) blocks the same way while it is shown, so the cart the story moves later stops
the hero until then. Which kinds block and which let walkers through once used is our own choice. A standing hero turns toward the ground
under the mouse pointer only while the left or right button is held (our own choice; a pointer only
moved does not turn him). While the camera follows the hero, holding the left button down
walks the hero toward the pointer and keeps after it as it moves (a new path every 0.15 s); letting
go stops it there. A right click makes the hero stop, turn to the ground under the pointer and swing its
weapon: the anim set's Normal Attack 1 (tag 0x11090) of the weapon's map, else of the default map,
once, then it stands again. A swing always plays to its end: a right click during it is ignored and
the hero does not turn after the pointer meanwhile. Where the swing lands (45 % into it) the monsters
and critters within 9 units (times their scale) and 60 degrees either side of the hero's facing
flinch: each stops, turns to the hero and plays its anim set's Get Hit (tag 0x11020) once, then
stands again (in `trOUT_TownAttack` the cultists do; the townsfolk have no Get Hit). The reach, arc
and moment are our own choices; what the blow does to the foe's life is under Combat below.

The creature or usable object under the pointer lights up (red for a creature, gold for an object:
our own colours, an added glow over its parts) and shows its name in the game's words. The names
come from the string lists (`.stl`, read natively as d3sno's `text.parse_string_list`, labels by its
`hash33`): `Monsters.stl` names monsters, critters and people and `Gizmos.stl` objects, each under
the label that is the actor's name (`TownAttack_Cultist` is "Dark Evoker", the town's chest
"Radiant Chest"). Which list names what is not described in d3sno; we found it in the data. The
names' language is chosen in the Names list beside the check boxes (each locale the game folder has
`Monsters.stl` in: Deutsch, English, Polski, Русский and the others; the cultist is "Mroczny
wywoływacz" in plPL) or with `--locale=plPL`, and kept in the settings; English (enUS) at first. The
Game names switch in that row (kept in the settings; `--file-names` starts with it off) shows the
actors' file names (`TownAttack_Cultist`) instead. A creature is looked up under its actor's name,
else under its monster file's (an actor's own name comes first: Lachdanan, not "Tristram Guard" as
his monster file reads): the blacksmith's wife turned (`ZombieFemale_A_BlacksmithA`,
monster `ZombieFemale_A_Blacksmith_A`) is still "Mira Eamon" over her bar, and about 1,100 other
actors (town guards, adventurers, vendors' variants) get their names so. An actor no list names
shows its file name. In the scene tree every placed scene, actor and light carries its file's
name (`TownAttack_Cultist`); the second and later of the same name get a number (`TownAttack_Cultist2`).

Particle markers (type 7, group 27 Particle) show the game's own particle systems. The native reader
(`native/src/d3/particle.cpp`, `D3Game.particle_info`) ports d3sno's particle reader (`particle.py`, its
render view, and the particle rows of `layouts.tsv`) for Switch and x360; PS3 files (another layout) are
refused for now. It gives the file's kind, flags (bit 0: runs for ever), duration, outro and prepump in
seconds, shader map, facing, emitter type, textures (with the 144-byte animation block as d3sno reads it
from the game's code, `70_particles.md` PA7: mode, UV scale, start offsets and their random flags, scroll
speed base and random extra, clamp, UV turn, flipbook start frame and its random extra, rate base and
random extra, loop or once) and its curves by d3sno's names (spawn rate, count, lifetime, colour,
opacity, size, stretch, roll, motion), values in seconds and per second, as nodes of [time, min, max].
`D3Game.texture_info` gives a texture's flipbook frames (d3sno `texture.py`: the count at 0x220, 20-byte
frames). How a system moves follows d3sno's reading of the game's code (`70_particles.md` PA10), run
natively (`D3Particles`) and drawn by `viewer/particle_system.gd` as one MultiMesh of cards
(`viewer/particle.gdshader`):
- each curve draws its own r per particle (system curves once per system), shaped by its distribution
  (uniform, low, mid, high and their smooth kinds); a vector draws one per component; its time is age
  over its axis's duration, wrapping inside its loop;
- the spawn rate adds particles, and the count is kept alive as a minimum (1 when absent); new
  particles are made after the old have moved, so a one-tick particle shows for a frame; a lifetime is
  one tick when the file gives none;
- the emitter's shape by its code: sphere spread evenly over its radius range, its upper half, a level
  ring in the radius range with a height range, the same at even angles, a box between two corners, the
  owner's mesh (at random, or its points in order); a mesh shape with no mesh given (an effect standing
  on its own) uses its radius range as a ring (ours);
- motion: world and relative velocity and acceleration, position curves' change, out from the origin
  (sphere radial speed and distance), out from and about the cylinder axis, towards the origin when the
  attractor's speed is in world units (flag bit 30); roll and its speed, a random start roll with flag
  bit 12;
- the flipbook: each card starts on the start frame plus a random whole number up to the block's extra
  (the "random" sheets: one frame each, kept, as they have no rate), plays at its rate over all the
  texture's frames, looping or stopping on the last; a weather's sheets with no random start in the data
  still get one at random (ours); the UV of mode 2 moves from its start offset at its speed, wrapped or
  clamped, and turns (about the card's middle: ours);
- the blend comes from the shader map's name (additive, alpha, premultiplied, subtractive; heat
  distortions are not drawn);
- the emitter types d3sno finds naming a part of the owner's mesh (6, 7, 11) emit from the owner's
  mesh (which part the hash names is not known);
- a coloured alpha texture (slot 19) colours the card as well as shaping it: the blacksmith's wife's
  puke is `BloodSplatter1`'s grey spray under `PukeSplatter`'s yellow, green and red, and many of these
  textures are named `diffAlpha` (ours: d3sno names the slot alpha only; one whose pixels' mean
  saturation is under 0.2 is grey and only shapes, as before; 1268 of the 1657 such textures, in about
  6,500 files, are coloured).

Every system type but mesh particles (`eType` 1) is drawn as cards (d3sno `70_particles.md` PA10.6): 2, 3
and 9 are physics particles (rain, embers, flies), drawn without their physics body (ours); 6 and 8
(grass and clutter) never roll; 7 and 8 (gravel, clutter) fade from 80 to 85 units from the camera; 4,
5 and 7 are static decoration, not stepped once their first particles are out; 7 and 8 come from
another path in the game and 10 from a fixed world origin, both here spawned as the rest (ours). 6 and 8
(foliage) sway: the card's top moves along the system's x with the file's flFoliageFrequency, by its
MaxOffsetFactor times OscWindFactor, leant by PrevailingWindFactor, and the hero pushes the blades
aside within 4 units (the fields are the game's, d3sno's layout table; the formula is ours, the game's
is not known). A system told to stop (its effect group removed, or one of its own length at its end)
plays its outro: its system curves go from their looping value into the part after the loop's end
over tOutroDuration (d3sno PA10.1), nothing is spawned after it, and it goes with its last particles;
4 to 8 go at once. Not ported: the mesh colour of 4 to 6, the merging of marker systems. A card is its size wide, size x stretch x its frame's height / width tall.

Our own stand-ins (`viewer/stand_ins.gd`: Godot particles on a soft dot drawn in code, nothing from the
game) are kept only where a file cannot be drawn (mesh particles, unreadable files), chosen by the
particle's name: "flame" or "fire" a fire, "ember" sparks, "smoke" smoke, "glow" a warm light,
"splash", "spray", "fog" or "mist" a pale mist. One switch, "Particles", hides them all. The particle
markers are kept in a grid of 40 m cells and their systems made only in the cells within LIVE_REACH
(120 m) and a cell of the point the camera looks at, however far the camera is drawn back, at most 150
a frame; the cells left behind are freed (ours: the Bogs hold 17 000 grass systems, which made at once
took half a minute to load and 300 ms a frame). In
`trOUT_TownAttack` that is 128 game systems (the campfire, the burning houses' flames, embers and
smoke, the waterfall's splashes, the portals' sparks) and 7 stand-ins.

Actors put particles on themselves too. An actor's events (d3sno `actor_event`, 192 bytes: message,
trigger kind, attach kind, target file, hardpoint, scale) that add an object (trigger kind 0) of attach
kind 1 (a particle system) on message 1000 get it at their hardpoint. That message 1000 means "from the
start" is our own reading: it is by far the most common one, and the burning roofs of
`trOUT_TownAttack` (actors `trOut_TownAttack_RoofFire*`) put their flames, embers and smoke on with it.
Those on message 1001 are shown only while the actor is under the pointer, instead of our own glow
(our reading: "highlight", the portals' brighter sparks and rays). Events of attach kind 2 (a light, a
`.lit` file) on message 1000 light the actor like a light marker, at the hardpoint's place: the
lanterns that are on, the ferry, the portals (5 more game lights in `trOUT_TownAttack`). A portal (Gizmo
Type Portal or HearthPortal) whose mesh is only `grey.tex` (`g_Portal_ArchTall`,
`g_Portal_Square`) is not drawn: the game shows its sparks, rays and light (our reading: grey.tex is the
editor's placeholder grey). Cards face as `nFacing` says (d3sno `70_particles.md` PA10.7):
- side of arrow: along the way the particle moves, turned to the camera (a portal's sparks drawn in,
  its rays out);
- poster on arrow: across that way;
- up, ground: flat;
- static: flat in the system's axes (their order is inferred there);
- frisbee: flat along its flight, its side level, tilted as it climbs or falls;
- camera-locked-XY: level, turned about the vertical with the camera's heading (that it lies level is
  inferred there);
- cylinder: its face along the particle's place from the system's origin, flattened to the ground;
  sphere: along that place, not flattened;
- cylinder billboard: upright;
- spiky ball: a spike along its way out, turned to the camera (Tempest Rush's smoke at the feet).

A texture's UV is tiled and turned about its corner, or its middle when the animation block's word 35
has bit 3; word 29 (a mesh's UV scaled to one frame) is read but not needed by cards, whose UV is one
frame's.

A particle moves out from the system's origin at its sphere radial speed (`ext_motion_sphere_radial_vel`;
one at the origin goes the way chosen at its spawn). Before, those cards stayed where they were made and
stood in a pile: a rectangle of smoke.

A card has its texture frame's proportions (a 32x128 ray four times as long as wide) and grows from
its bottom edge when the file has flag bit 7 (bottom-aligned). Soft particles (the map's name says
`soft`) fade within 2 units of what is behind them, so rays along the ground do not cut into it. These
three are our own choices. The town portal's mesh (`townPortal_neverLeaveUs`, shader map
`actor_transparent_townPortal`) has its material in layers (d3sno ShaderTex `DIFFUSE_LAYER_1..4` with
`ALPHA_LAYER_1..4`, each with its own tiling and scroll). Only actors' maps (`actor_...`) are drawn so: the layered grounds
(`scene_...`) have the same slots and keep their own path. Our own layered shader
(`viewer/layered.gdshader`) lays each layer over those below by its alpha, masks the result with
`SHADERTEX_ALPHA` and draws it as added light. A grey layer (the town portal's `frame_alpha3` band
in a colour slot) lays its brightness in the hue of the layers below rather than white, so the rim is
blue and the swirl shows through (our choice). The diffuse slot there holds a distortion map and is
not drawn. Server props (actor type 4, d3sno `ACTORTYPE_SERVER_PROP`) are not drawn either: in the town
they are location markers with an arrow, a no-spawn area drawn as a chicken, a collision cylinder, the
back gate's static copy (the gate itself is a door actor at the same place) and a vendor's cart
(whether the game shows that cart is not known). Portals (Gizmo Type Portal, HearthPortal) do not
play their standing animation: they stand as modelled, facing along their marker. The town portal's
idle and open animations hold its frame turned 44 degrees and tipped 10; leaving that out is our
choice, against that data. Its swirl is in its textures' scroll.

The world runs (particles, standing animations, wanderers, flickering lanterns) only while the camera is
pinned to the hero, and only within 120 units of it. With the camera free, it all waits where it is
until the camera is pinned again; with no hero, it runs around the camera's target.
The native reader also gives each bone's particle system (`snoParticleSystem`), unused so far (no
appearance of that town has one). Of a file's permutations, the one named as the file is played. Ground textures with transparent pixels
(fog, overlays) are blended. Parts whose shader map is named `scene_invisible...` are not drawn (our
reading of the name: the Shrouded Moors' `scene_invisible_floor` fog tops, 200 m sheets 30 m up, stood
as hard-edged white planes over the ground). Parts whose shader map is named `scene_opaque...` stay opaque whatever their
diffuse's alpha holds: on the layered grounds (`scene_opaque_5_layer_floor`,
`scene_opaque_gloss_5_layer_lightmap_floor_sideproj`) that alpha is not an opacity, and reading it as
one dropped the whole ground of `trOUT_TownAttack` (our reading of the names). Each part's material names its shader map (`scene_river`,
`scene_fogPlanes` and the like), and that name picks how a location's see-through surfaces are drawn
(`_water_program` in `viewer/main.gd`), after our clean-room descriptions of the game's programs. Water
(`scene_river*`, `scene_large_water*`, tar, the bogs' and the Heavens' pools; else a water's normal map as diffuse:
`viewer/water.gdshader`) sees the bed shifted by two moving normal maps, under its own colour (slot 19), a river's foam
and a picture of the surroundings that grows as the eye looks flatter; its scum (`scene_river_scum*`,
`viewer/scum.gdshader`), the puddles (`viewer/puddle.gdshader`), the waterfalls (`scene_transparent_5_layer*`, up to
four pictures by the four channels of a mask: `viewer/waterfall.gdshader`) and the sheets of mist (`*fogPlanes*`:
`viewer/fog_planes.gdshader`) have a shader each. Clouds, smoke and the
storms of sand and snow (`viewer/clouds.gdshader`) are as described too: the clouds and the sand are as strong as the
weather is at the moment. What is ours in them stands at the head of
each; one check box hides the mist and the clouds. The cloud banks (`scene_MistClouds`) show only below the ground the
hero stands on, fading out from 4 units above it (ours): in the Highlands they hang 20 to 90 units
over the paths, and drawn there they covered the ground in pale sheets. The stored vertex
colour's fourth byte, 0 at a river's banks and a cloud's edges and 1 elsewhere, fades water, clouds and the maps
named `*vertalpha`. Water, falls, mist and
clouds move as their materials say.
Most looks of a location's part (61 of 100 in a sample) name a scene material (`.mat`): that one's shader
map, colours and textures take the place of the look's own (`apply_master_material` in
`native/src/d3/appearance.cpp`). The look keeps its own light map (slot 2),
alpha (19), river mask (55) and slots 18 and 58, where it has them; all else is the material's. Lit bodies with gloss and glow maps (`actor_*_gloss*`, `*_glow*`, `cloth_*`) are drawn by
`viewer/lit.gdshader`: the environment picture (slot 4) times the gloss (slot 5) times a half is always
there, a light with a specular colour of its own (`light_specular`, from the `.lit`; near half of them have
none) adds a highlight of the material's specular colour and power, and the glow (slot 6) and the
emissive colour shine by themselves. A location's or a prop's opaque gloss shows only where such a light
falls (`viewer/lightmapped_gloss.gdshader`). The game sums stored values per vertex; ours works per pixel
and turns the gain into light (`viewer/lit_materials.gd` lists what is ours). Capes and other cloth are drawn
from both sides. A part casts a shadow and takes one by its flags in the `.app` (bits 5 and 6): characters
and things cast them, scenes hardly ever. A struck body flashes toward its rim by its material's
Hit Flash Power (tag 0x30405; that it is the rim's exponent agrees with the described programs).
A part with a lightmap (texture slot 2) is drawn with it, as d3sno exports it: the second texture
coordinate is `(stored - 0x8000) / 8192`, its V times the lightmap's own V scale
(`flConsoleLightmapVScale` of its `.tex`), and the lightmap's red channel darkens the texture (our
reading of how it is applied; `viewer/lightmapped.gdshaderinc`; a check box turns it off). The
layered grounds (`*5_layer*` shader maps: the base texture and diffuse layers 1-4, slots 11, 13, 15,
17) are laid by the scene's world mask (slot 19, `*_worldMask`, one channel per layer), read at the
first texture coordinate, which on these parts runs 0 to 1 over the scene; the second feeds only the
lightmap (d3sno `shader_uv2.tsv`). The textures repeat 16 times over a scene, a number of our own (the
game's shader constants are not in the data); `viewer/ground_layers.gdshader`. So a road's edge
fades into the ground around it. The `_sideproj` grounds lay their textures on steep faces from the side
(in the world's upright planes, 120 units to a scene), the first two layers there taking their rock
textures from slots 12 and 14, so a cliff shows rock rather than the ground stretched down it (the
steepness where the side takes over is ours). A specular map (`*_spec` by its name) in a layer or
side slot is no colour and is left out, the base showing there (the Highlands' rivers carry RockWall
`_spec` maps in slots 12 to 15). The `scene_vertalpha*_layer*` grounds (a sub-scene's patch of
ground) are laid the same way and blend into the ground around them by their vertex alpha
(`viewer/ground_layers_blend.gdshader`, with or without a lightmap or mask of their own). Leaves
and grass (`scene_foliage*`, alpha-tested shaders in d3sno's shader list) are cut out sharply rather
than blended, so they hide one another in depth order, and light shines through them from behind.
The second stored vertex colour (d3sno's `_D3_COLOR2`) is written as TEXCOORD_2 and TEXCOORD_3 (Godot's
CUSTOM0) where it varies: on the `*_weather_deform` foliage it is 0 on trunks and up to about 100/255
on leaves, so we read it as how far a leaf sways in the wind; the sway itself is our own. Water flows
toward higher V, the way every waterfall of Tristram drops, and the mist at their feet boils (two
samples drifting apart). The other markers (lights, particles, sounds, encounters, locations and the
rest) can be shown as coloured dots, one check box per kind. Each light marker that names a `.lit`
also gets a Godot light (on by default, one check box): state A, its colours, intensities and radii
over its time (`viewer/light_curves.gd`); point, point linear and cylindrical lights as omni lights,
spot lights as spot lights; directional ones at markers left out. A light is full up to its inner
radius and falls in a line to its outer one, drawn as the Godot light that is at half where the game's
is; its ambient part is added to its colour. It falls only on what its "ignore actor type" flags leave:
characters, scenes, and actors lit as scenery (their tag Lighting Type 0) are on layers of their own.
The weather's sun is two, one for the scenes and one for the actors, as is the light on the hero. Two more check boxes show the walkable
squares of the scenes' navigation grids (green) and their collision meshes (red). A hero stands in
the biggest walkable area: one of the hero classes (actors of type player, named ..._Male or
..._Female; Barbarian_Male unless `--player=` names another, and a Hero list beside the check boxes
switches it), in its default look, playing its Neutral standing and its Run on the way, turned along
it (a class whose default map has no Neutral stands with the first weapon map's; a yellow capsule
when nothing can be read). A Weapon list (or `--weapon=<class>`) arms it: the weapon's mesh at the
hand hardpoints (`hp_rightweapon`, `hp_leftweapon` for a bow or a second weapon), following the hand,
and its standing and running animations from the anim set's weapon map of that class. The weapon
map's index is the game's weapon class (`gWeaponClasses` in d3sno's enum table: 1 one-handed swing,
3 two-handed swing, 6 bow, 9 dual wield, 17 hand crossbow, ...), as the animation names in each map
show (`..._1HS_Run`, `..._2HS_Run`, `..._DW_Run`); only classes the hero has animations for are
listed. The weapon's actor comes from the game's items (`GameBalance\Items_Weapons.gam`): the first
item with an actor of the item type that stands for the class (Sword for one-handed swing, Sword2H,
Bow, Crossbow, HandXbow, ...; the item tables have no weapon class, so that pairing is our own pick),
held in the hand of the type's first body slot (3 the right hand, 4 the left, as a bow's is); dual
wield holds the first two swords. An Armour list (or `--armour=<0-6>`) dresses it: every body slot (torso,
arms, legs, feet) in the highest armour component up to the choice that the appearance has (naked,
light, medium, heavy, as in the outfit of the model viewer), and from light B up a helmet and shoulder
pads of the class at `hp_helm` and the shoulder hardpoints (`Helm_barbM_norm_base_03`,
`shoulderPad_barbM_norm_base_03_L` and the like, the number rising with the armour: our own pairing),
with the hair as cut under a helmet. A hero of a game wears instead the helmet and shoulder pads of
the items in its Head and Shoulders slots, each by its item's name (the item's actor
`Helm_norm_base_02` worn as `Helm_monkM_norm_base_02`, `shoulderPads_norm_base_03` as
`shoulderPad_monkM_norm_base_03_L` and `_R`, a unique `Helm_norm_unique_01` as
`Helm_monkM_norm_unique_01`; our reading of the names), and none in a slot left empty. A left click on the ground (without dragging) walks it there
along an A* path over the walkable squares (`viewer/walk_map.gd`: the grids of all scenes merged into
one natively by `D3WalkGrid`, diagonal steps only past open corners), drawn straight where it can be: from each kept point
the farthest of the next 24 that a body 0.9 units either side reaches over open squares only (no
wall, no object on the ground, no step over 2 units) is the next, and the straight lines get a point
per square on its ground, so walkers follow the floor's height. Walls, objects and the other
characters (each a body of 1.1 units, walked round) are what stop it. The merging, the path finding
and the straightening are our own; d3sno describes the grids, not how the game moves on them. Characters move at the speed their walk or run
animation stands for (the permutation's average velocity per tick, 60 ticks a second, as d3sno's
export moves its travel node; scaled with the actor), so the feet keep pace with the ground. A generated world (scenes chosen when it
is made) is laid out by our own generator (`viewer/dungeon.gd`) from what d3sno 0.32 reads of its
generator (`world_info` "drlg": tiles with their exits N 1, S 2, E 4, W 8, tile set, scene and
weight; commands by name, type and tags, with their parents; the tile size). The game's algorithm
is not in the data; ours runs the commands in order on a grid of one-tile cells, each growing from
what its parent made: the entrance tile at the origin, a hub and spokes of plain cells (the spoke by
its direction weights), rooms and the exit as tiles of their sets (the exit as far from the entrance
as it can), a select keeping one child by its select weight, a disabled command skipped. Every exit
of a set tile gets a cell beyond it; every plain cell becomes a tile of its set whose exits are its
links, and the empty cells around get the filler tile. A tile whose floor reaches a side that is not
one of its exits (its navigation's walkable squares 1 to 3 squares in: the cathedral's round rooms,
trDun_Cath_SE_02 and trDun_Cath_E_Exit_CainIntro) is taken only when no other tile will do, as a
filler beside that side cuts the room off into the void (ours; the entrance, trDun_Cath_S_02_Stranger,
has no other: its open west side gets a dead end, a tile whose one exit faces it, in place of the filler; nobody walks into it, so no waypoint, event, chest or monster is put there).
An open world (commands Add Fields, Add Chokepoint, Add Perimeter, Substitute Random Tile, Substitute
Entrance Exit: the Shrouded Moors, the Bogs, Westmarch's graveyard, Pandemonium's exterior, the rifts'
exterior sets) is laid by our own reading of the tiles' tags, the game's algorithm not being in the data.
Each field is a compact patch (Room Count read as its size across in cells, Shape Param as the share of
that square it fills; the shape types are not told apart), its Label kept, at least two cells from the
other fields; a chokepoint is a neck Width wide and Length long that fields grow from. The perimeter is
the ring of cells around the ground: a cell's tile has exits on its sides with ground or border beyond
and the Edge Type tags (N, S, E, W) the sides call for: the perimeter's type (2) between two border
cells, the set's border-to-ground type between border and ground (0 on the moors, 3 on the bogs: read
off the straight border tiles' inner side) and 0 between ground cells. That picks straight borders,
outer corners and the elbows (inner corners) as their tags say; a border cell no tile fits becomes
ground and the ring is drawn again. Substitutes put their set's tile on a cell of their label (a
custom tile by its cells with a scene; its set-600 cells keep theirs), the exit as far from the
entrance as it can; the next world is the exit command's, else the group's (Next Portal World). Nubs
are not grown. A custom tile alone in a generator (the rifts' pieces, with set-600 cells where a rift
level joins them) is not laid: rift levels have no generator of their own. A large open world takes
long to build (the Bogs about two minutes).

In a game, the location's parts between the camera and the hero, or the ground around it, fade to a
quarter (ours): a part fades when its bounds cut a line from the camera to the hero's chest or to one
of sixteen points on two rings around it (12 and 30 units), it does not hold that point itself, and
it stands upright (its height at least half its narrowest side: walls, arches and pillars, not ground
on a slope or bushes, which lie flat). Layered ground (`*_layer*` shader maps) never fades however
steep it is: the Highlands' river banks are tall enough to pass for walls, and faded they showed the
void under them.
The check runs every 0.1 s.

A passage's rays (the portals' g_Portal_*Lightrays particles, lying out of the doorway) are drawn five
times as long, eight times as bright and not softened where they lie over the ground, and spread like a
fan: a ray turns up to about 30 degrees by its place across the doorway and grows twice as wide at its
ends (ours). They lean toward the side of the passage the hero walks on (of its two axes, the one with
open ground on one side and not the other): into the room from a dungeon's way out, out over the open
ground from a house's or a cave's mouth (the user's rule; each ray leans by its own roll, not toward the
camera). A door the camera sees badly, under a roof, still shows by its rays. Within 40 units of the
camera's target they go back to their own length and brightness, and are full only from 140 on: a hero
standing at the passage, as at a level's start, is not washed over by them. Custom tiles (tile field
custom) are grids of size.x by size.y cells, each enabled cell its own scene, cell i at (i % size.x,
i / size.x) (our reading: it joins every cell's exits to its neighbours'). Custom 1 is a whole tile of
the layout, its size tags measuring all of it (the act 3 crater's and the rifts' 2 by 2, Tower of
Power's 6 by 6); custom 2 is a room in the layout's own cells (the sewers' and the oasis' 1 by 1). Each
is laid out cell by cell, fillers and dead ends too. A custom room larger than one cell is not picked,
because the generator keeps no room for it (ours). The generator's commands run as a tree, depth first: a command, then its children
in their order. Run in file order, a room under the group could take the entrance's one exit before
the rooms and the exit under the entrance were placed. The rift fortress, Westmarch's cesspools,
the anniversary cathedral and Pandemonium's mazes were left with 2 to 4 tiles and no exit. A select
keeps one of its children (it used to run them all: Cathedral level 4 had all three crypt exits).
An entrance-and-exit command (kind 11, the rifts' levels) puts its entrance at once and its exit
when the rest is laid. An "Add Custom Tile" command (kind 13) joins a custom tile to the layout:
custom 2 cell by cell (Pandemonium Fortress 2's Soul Grinder room, which the story's way on to
Malthael needs: that level has no exit tile, its way on is the quest's), custom 1 as one cell whose
ways out are its edge cells' (not a filler's). A world that is only a custom tile is left as before. Before this they were placed as empty tiles: 105
generated worlds have them, and Tower of Power, the crater's levels and the rifts had holes or nothing.
**Monsters' powers** look as the hero's do: a monster's blow, shot or summoning plays the
animation its power's Animation Tag names in the monster's set (else its Attack 1 or Summon, as
before), the power's casting effect groups and own buffs on the monster for the act, and its contact
groups and harmful buffs on the hero it lands on (a Moon Clan archer's shot: its tagged throw).

**Sub-scenes** of a fixed world (d3sno 0.47, scene clusters): a scene may hold sub-scene slots
(markers of type 16) that the game fills from the world's scene clusters (the server block's cluster
records: each a name, an id, groups of weighted scenes with a condition and how many slots they fill,
and a default group; a slot belongs to the cluster of its scene's entry). `world_info` fills them as
d3sno's `fill_sub_scenes` does (`native/src/d3/world.cpp`): the groups that hold (no condition, or
story mode's `GameIsStoryMode`) pick their count by weight, the default group the rest, the picks are
shuffled onto the slots and a scene's labelled marker set is picked by weight; the scene's minimum
corner at the slot, with its rotation and its parent's level areas. The random source is d3sno's
(xorshift32 per cluster from the world's own seed, not the game's), so a world is the same each time.
Before this every slot was empty: black holes in the act 1 overworld (Weeping Hollow, the Fields,
the Highlands). `trOUT_Town`: 59 of 62 slots filled (as d3sno); the other 3, in New Tristram, name no
cluster record. `world_info` gives `sub_scene_slots` and `sub_scenes` (how many filled).
`world_info(name, placed)` then lays out those
scenes like a fixed world (markers, lights, navigation), the exit tile's portal leading where the exit
command says (Next Portal World, Next Portal Entrance). A hero keeps one layout per world within a game (its seed
in the hero's side file), so a dungeon is the same on the way back; loading the hero starts a new game:
the seeds and those worlds' explored maps are dropped, so each is laid out (and its encounters rolled)
afresh. Every level of the cathedral is
laid out with all its commands; of the 362 generated worlds of the Switch build 218 are (the others
use commands not made yet: custom multi-cell tiles, fields, perimeters). A layout grown from its exit (a1trDun_Level04)
puts its entrance as far from the exit as it can, like an exit from an entrance. **Encounters** (markers
of type 10, `.enc`: after the 16-byte header a list of 16-byte options, an actor's SNO or -1 for
nothing and its weight; our reading of the data) roll one of their options per marker, the same for a
hero each time: book piles, doors, traps, gargoyles, chests. **Level areas** (`.lvl`,
`viewer/level_areas.gd`, at d3sno stage 42's places; Switch and X360, not the PS3's older layout) are
read whole: their gizmo spawns and their spawn populations, each following another area's when it
names one (an override). **Gizmo locations** (markers of types 50 to 101: locations 0 to 51) become
what their scene's level area spawns there: each entry takes a count of the location's markers
between its fewest and most (none for 0 and 0; the Tristram fields' health wells, 1 to 2 or 0),
each kept by its no-spawn chance (a resplendent chest's 99%), one of its weighted choices on each (an
actor, or an encounter rolled as the world's own); an entry for a quest only once the quest is under
way; an adventure (`.adv`) puts its marker set there (**Adventures**, above). The random shrines of
`shrines.gd` are put only where the level areas place none. **Populations**: once the hero stands in
a world, each of its level areas picks one population by weight (areas sharing one roll it once),
that its spawn groups by type (all of type 0 for -1; of champions, rares and uniques its pick count,
at random), each group by its chance and its condition; a group spawns its exact count of packs, or
packs by its density over the walkable ground. A pack is the group's monsters, each a count between
its fewest and most spread around its spot, of their rarity: champions share their affixes, a rare
leads minions of its kind, a unique once a world. Only the monster teams' groups. **Spawn conditions**
(`.cnd`): the game is in story mode, so a condition's act range must hold the hero's act (0, 100 ...
400; the open world's 3000 is never met) and the game flags it names must be set: the cathedral's
story-mode groups spawn, its open-world groups and the anniversary event's (P43) do not. A condition
with any other test is not met (ours: not evaluated). Ours: a density of 1.0 is a pack in 10000
walkable square units; at most 60 density packs a world, 30 units from the arrival and each other;
2 to 4 minions a rare; the seed; they come back when the world is built again (kills are not kept).
The cathedral's first level: about 110 monsters, three of them champions. The camera is isometric: drag or W/A/S/D (arrows) to move, the wheel to zoom,
Q/E to turn by 90 degrees, F to frame the whole world. It follows the hero (closer in, smoothly);
only C or the "Camera follows the hero" switch unpins and pins it again (keeping the zoom and
the turn): while it is pinned, a drag, W/A/S/D and F leave the view where it is, and clicks walk the
hero without unpinning it. Option: `--native-world=NAME`. The sun's shadow has two cascades in a
2048-pixel map, not four in 4096: on an integrated GPU (Intel UHD 620) the town's GPU time fell from
about 43 ms to 33 ms a frame, with no visible change from the isometric camera. The 3D view is drawn
at three quarters of the window's size and sharpened back up by FSR (the panels and text stay sharp):
the town went from 26 to 36 frames a second there. Option: `--render-scale=1` draws it at full size.
Of what is left, the town's leaves and grass take about 6 ms a frame by the area they cover.

**Skills** (milestone 5, begun). The native module reads powers (`.pow`, d3sno's `parse_power`:
the eleven tag maps, the power bits, the live script formula slots), skill kits (`.skl`, d3sno's
`parse_skill_kit`: a class's traits and active skills with their unlock levels and their runes')
and runs the formulas' bytecode with d3sno's evaluator (its stack machine, functions, identifier
classes, nested reads of another formula slot or another power's tag; a failed run gives 0 and a
warning). `D3Game.power_info`, `power_evaluate`, `power_disassemble` and `skill_kit_info` give them
to GDScript. On 468 formulas of eight Barbarian skills the values match d3sno's (the 6 others read
other powers, which the comparison did not give d3sno). Under Armour, **Skill** lists the chosen
hero's active skills (the skill kit named after the hero's class, by unlock level, with the names
of the game's power texts in the chosen language) and shows the chosen one's description, its
values worked out by the power's formulas (`viewer/skills.gd`): `{Script Formula N}` reads slot N,
`{Cooldown Time}` and the like the tag of that name (d3sno's `cov_tags.tsv`; a few are built in),
`[...]` computes with them, and inside it `PowerTag.<power>."<tag name>"` is that power's value
(tags of the power_general and power_tuning tables). The formulas see skill and item level 1, random values at their
maximum and no attributes (a formula reading one gives 0); the number format is ours.

**The hero's bar** (`viewer/hud.gd`), at the bottom of a location as in the game: the life globe,
five skill slots, the town portal and the class resource's globe. The slots hold the first five
skills by unlock level: the **right mouse button**, then keys **1** to **4**; a click on a slot picks
another of the class's skills for it (one already on the bar swaps places with it: no skill is on the
bar twice, as in the game). The mouse, as in the game: the **left button** on the
ground walks, on an object uses it (a chest, a door), on a foe walks up to it and uses the first skill on the bar
that costs nothing and gains the resource (the Monk's Fists of Thunder), else swings the
weapon (Normal Attack 1); the **right button** on a foe walks up to it and uses the right button's
skill, elsewhere it uses that skill toward the pointer. The hero stops at three quarters of the
swing's reach (our choice) and follows a foe that wanders off. The townsfolk are not foes: a click
on one works as on any actor. The icons are the game's: a power's Icon Normal tag
(0x50700) is the hash of a frame in the skills atlases (`Textures\2DUI_Skills*`, and
`2DUIBottomBar` for the town portal's). Using a skill: when it is ready and its Resource Cost
(0x50790) is paid, the hero turns to the pointer and plays the power's Animation Tag (0x40200; the
anim set's Normal Attack 1 when the power has none or the hero lacks it); its Cooldown Time
(0x50058) darkens the slot with the seconds left. At the contact moment the foes in front are hit
as under a swing, for the skill's share of a weapon's blow as its description gives it (ours: the
first "N% weapon damage" of the English description, its formulas worked out: Bash 320%, Seismic
Slam 620%; damage "over M seconds" one second's share; twice a blow when the number is not worked
out), and a first hit gains Resource Gained On First Hit (0x5079B), else Spirit Gained (0xA7380, the Monk's generators). A skill whose description names
no weapon damage (a shout, an armour, Blinding Flash) hits nothing and gains its resource at once.
A skill with a missile of its own, the actor named after its power (`Wizard_MagicMissile` ->
`Wizard_magicMissile_projectile`, with `_impact` and `_explosion` where it strikes: Magic Missile,
Arcane Orb, Arcane Torrent, Electrocute, Chakram, Justice, Zombie Charger...), sends it the way the
hero faces, 50 units at most at 60 a second, stopped by the first square the navigation grids mark
neither walkable nor ALLOW_PROJECTILE (bit 10, d3sno's name: walls stop it, a pit or a railing does
not), and the first foe within 3 units of its line (plus the foe's size) takes the damage (ours: the pairing by name, a skill whose description says "within"
and sends nothing being an area around the hero, the range and width). With no skill
in the right button's slot it swings the weapon as before. **T** (or the portal button) plays the
recall power's animation (`UseStoneOfRecall`) and opens a town portal (`g_Portal_TownPortal`, with
its particles) a few steps before the hero (where it leads: "The hero's town portal" above). The globes are the game's too:
`2DUI_HealthGlobe_Classic` for life and each class's `2DUI_<Class>ResourceGlobe` (orange Fury,
blue Mana...), 60 frames each played at 20 a second (our rate) and cut from the top to the
amount left. Our own, not the game data's: the classes' resources (Fury, Arcane Power...: names
and maxima as the game shows them; Fury and Wrath start empty and ebb after 4 s without a skill,
the others refill by 6% a second), the contact moment and reach, and what a skill does besides its animation, a hit and a missile (see
"A skill with a missile of its own" under Combat).

**What a skill does, from its power's tags** (d3sno's tag names; `viewer/skills.gd`, `main.gd`
`_cast`, `effect_groups.gd` `hero_cast`):
- *runes*: a rune is chosen in the skills window (K) once the hero's level has unlocked it (the
  kit's rune unlock levels; clicked again, none). The formulas see it as the game's Rune_A .. Rune_E
  attributes (Switch ids 690 .. 694, d3sno's `x360_attributes.tsv`), 1 for the chosen one, and the
  hero's attacks a second as Attacks_Per_Second_Total (201). Before, a formula reading a rune failed
  and gave 0 (Tempest Rush's slot 30 is 1 without a rune, 1.28 with Rune D). Kept in the save
  (`skill_runes`). A rune's name is the game's: AttributeDescriptions.stl at the hash33 of
  `NameRune_<A..E>#<power file name>` (d3sno stage 48; every hero skill has all five), else
  "Skill Rune A" .. "E";
- *kind of damage*: the `<rune> Damage Type` tag of the chosen rune (NoRune 0xB0170, RuneA .. RuneE
  0xB0171 .. 0xB0175), the game's damage types (0 Physical .. 6 Holy): Fists of Thunder lightning,
  Wave of Light holy, Ray of Frost cold (a cold blow chills);
- *effects*: the power's casting effect groups (the female ones for a heroine) and its buffs that are
  not harmful (Buff N, its Is Harmful tag not 1) on the hero, for the cooldown or 2 s at least (ours),
  a channelled skill's while it lasts; its contact and target impact groups and its harmful buffs on
  each foe struck. A group that picks by rune (EFFECT_WEIGHT_BY_RUNE) plays the item for the chosen
  rune (ours: the item not named for a rune when none, the others in their order A .. E);
- *channelled skills* (IsChannelled 0x502D0: Tempest Rush, Whirlwind, Ray of Frost, Disintegrate,
  Strafe, Firebats...): on while the button is held, the animation looping; Resource Cost Min To Cast
  to start, then each tick (one attack: 1 / attacks a second, ours) its Continual Resource Cost
  (0x507C0) and its share of a weapon's blow for that tick (the description's share read as a
  second's) to the foes in reach, or its missile. One that moves the hero (IsTranslate 0x500B0)
  carries it toward the pointer at 1.5 times the faster of its animation's speed and the run's
  (ours), times its Walking Speed Multiplier, through the foes (they do not stop it), sliding along a
  wall, striking those it passes all round;
- *range*: a skill whose Attack Radius (0x50850) is beyond 1.5 times a blow's reach lands where the
  pointer (or the foe clicked) is, within that range, and strikes what stands within 12 units of
  that spot (ours); one that moves the hero (a leap, a charge: Leap, Furious Charge, Vault) carries
  it there first, by the contact moment;
- *damage over time*: "N% weapon damage over M seconds" deals a second's share at the contact
  moment and again each second, M times in all, to the foes still alive;
- *particles made of actors* (a particle system of kind 1, Tempest Rush's rush of air, glowing staff
  and glow): the system's actor is shown where the system is, for its life, as the particles that
  live at once (its spawn rate times a particle's life, 1 to 4: the rush of air's 8 a second for
  0.5 s are 4), each a particle's life apart in age, its opacity the particle alpha curve at that age
  times the system's alpha (its own r drawn at each birth), its size the particle scale curve at that
  age; a burst (a system count at the start and no spawn rate: Fists of Thunder's wave of force, 2 at
  once) is that many copies born together that live one particle life and are gone, standing at
  its own place in the emitter's shape drawn at each birth and moved by its position curves (the rush of
  air's copies at heights 0 to 1.74 apart, so their edges do not fall on one line: d3sno
  `73_fx_shader_alphaMult_charge.md` CH11; ours: not each particle sent out; the system's scale is left
  out, it would draw the glowing staff 1.7 times the staff). An effect actor of type 3 is light added to
  what is behind by its alpha, unlit, both sides, no fog (`viewer/glow.gdshader`); an alpha layer of
  its material with no colour layer is a wipe across it, as d3sno describes `actor_additive_alphaMult_charge`:
  its alpha times the albedo's, its UV the mesh's tiled by the block's scale (0.5 in U on the rush of
  air: the 144-byte block's diagonal, now read) and moved by its scroll over the particle's age, wrapped
  in U and clamped in V, so the rush of air's `barbarian_cleave_alphaWipe_02` front runs once along it
  in a particle's 0.5 s life (2 lengths a second; the + way is d3sno's inferred one).
- *combos* (IsComboPower: Fists of Thunder, Deadly Reach, Crippling Wave): uses go round the stages
  (Combo Animation 1..3), the next while the last use is under 2 seconds old (ours); a stage plays at
  its own attacks a second (Combo Attack Speed N), reaches its Combo Attack Radius N and plays its
  contact group (Combo N Contact Frame Effect Group, male or female) on what it strikes.
- *controls*: the hero's powers carry no Stun, Slow or Knockback numbers (their scripts do it), so
  they come from the filled-in English description (`SkillsLib.controls`): a stun, freeze or
  blinding stands the creatures struck for its seconds, a slow slows them by its share as a chill
  does, an immobilizing keeps them in place, a fear sends them away, a knockback pushes them 8 units
  (ours); "every third hit" ones come with a combo's third stage, "N% chance" ones by that chance.
  24 of the 189 skills of the classes and followers name one. A skill's level changes none of the
  189 descriptions, so the formulas get level 1.

**Combat** (begun). A foe is a monster or critter whose monster file (`.mon`, linked by the
actor's monster_ref) is not of the types Ally, Team or Helper (the townsfolk, vendors and
followers). Its life is the game's: the health minimum of the monster levels table
(`GameBalance\MonsterLevels.gam`, type 5, the f32 at +0x14 of each level's row) times the
monster's GBA_HITPOINTS slot (attribute modifier 4); a hit takes the hero's damage off it, it
flinches (Get Hit), and at 0 it dies: it stops wandering and blocking the way, falls into Death 1
and lies in Dead 1 (when its set has it). The game's deaths are often a single frame, the pose on
the ground, or with no Dead pose the start of a physics fall whose bones stand as high as alive
(the game lets physics drop the body). Ours: 0.7 s from the pose shown at that moment to the
death's pose (the body is not turned to the hero then: a turn would set the tipping body upright
again); a body with no Dead pose, and one still standing after its death and Dead pose (its bones
more than 70 % as high as alive: the Unburied, a Fallen shaman, one with no death animation),
falls as its ragdoll (its Appearance's shapes and joints, as broken things do), pushed away from
the hero as hard as its actor's ragdoll response says (10 units a second sideways and 3 up at 1:
ours), and lies where it fell; a creature with no ragdoll is tipped over backwards instead (away
from the hero, about its feet, speeding up as it falls) and set down so its lowest bone is 0.3
units above the ground. A creature a script kills (Cain's skeletons) falls the same way. A corpse lies 8 s, then sinks into the ground over 2 s and is gone
(our times). The attacked foe's name and life show at the top. Every monster is at the hero's level
(Reaper of Souls' rule as commonly described; the worlds' own levels are not read): its life is the
monster levels table's at that level times its own share, a blow the table's damage plus up to its
spread (`MonsterLevels.gam`, Dmg and DmgDelta), and the elite affixes' damage follows it. Our own:
the hero's damage, 2 to 3 a swing and a skill's share of that as
its description gives it (above).

**Health globes.** A foe killed drops a health globe one time in 8 (an elite always): the game's
`HealthGlobe1` item and its `HealthGlobe` actor, drawn as the game does (its heart part is not drawn;
the `HealthBall` effect group its events play gives the glow, shadow and pop, and the ball, the
`GlyphOfHealing_main` actor that effect's orb system emits, is set on its hardpoint, solid). Walked
over like gold, it heals 20% of the hero's life. The chance, the healing and the solid ball are ours.

Foes fight back. A foe notices the hero within its awareness radius when idle (the .mon's +0x24,
the cultists' 50 units) or when hit, and hunts it: it walks after the hero along the walkable
ground (its path found again every half second) and, in reach, turns to it and plays its Normal
Attack 1; at the contact moment the hero, if still in reach, loses life. It gives up beyond its
awareness radius in combat (+0x28). At 0 life the hero plays its Death 1, nothing it does counts,
and 4 s later it stands again at its start with full life. Our own: the reach (6.5), the chase at
1.5 times the wandering pace, an attack every 1.8 s doing 3 to 6, 30 units for a monster whose
radii are 0, the hero's 100 life regenerating 2% a second after 5 s unhurt, and the respawn.

**Difficulty** (the Difficulty row): the game's 20 levels from `GameBalance\HandicapLevels.gam`
(type 28, 32-byte rows: the monsters' health and damage scalars, magic and gold find, experience
bonus; d3sno's HandicapLevel fields), Normal (x1) to Torment XVI (life x222220, damage x815). The
foes' life and damage are multiplied by the chosen level's scalars; a change gives the living foes
their full life at the new level. The levels' names are ours, as the game shows them (the table
has none); its gold find and experience bonus scale the loot and experience below (magic find is
not used yet).

**Loot, experience and levels** (`native/src/d3/balance.*`, `viewer/loot.gd`): a foe the hero kills
gives the monster levels table's Exp at its level (40 at level 1), times one plus the difficulty's
bonus; a hero level ends after the experience table's DeltaXP (280 to level 2). The hero class's
row of `Characters.gam` (heroes, type 7) gives its strength, dexterity, intelligence and vitality at
level 1, and the experience table's row of each level adds that class's gains (a barbarian: 10, 8,
8, 9 at level 1; strength 37 at level 10). Life is the class's base, plus its life per level above
1, plus vitality times the level's life per vitality; damage is scaled by one plus the primary
attribute / 100 (both our reading of the fields). The kill rolls the monster's normal treasure
class (`.mon` +0x3A0, `TreasureClass\*.trs`, d3sno layouts `treasure_class` and `drop_modifier`):
nothing with its no-drop chance, else one modifier by weight or each by its chance; a modifier is a
nested class, an item or a random item by label. A label is a bit number into the five label words
of the item types (our reading, from the data: label 46 is the bit only the Gold type sets); an item
has the labels of its type and the types above it, and one of the items with the bit, not flagged as
never dropping (legendary, unique, no random drop, test only, deprecated, hardcore, torment, tiered
rift; d3sno's flag order checked on the items' names) and at most two levels above the monster, is
picked. Gold is the amount of the loot distribution row of the level (small or large gold by their
weights), times the modifier's gold scale and the difficulty's gold find. A modifier with a condition
(`.cnd`) takes part when the hero meets it: d3sno's evaluate_condition tests (gender, class, player
level), not adventure mode, the maximum level and monster rank tests; a condition that sets any other
test (lore, quest, item, act, flags...) is not met. Drops fall around the body as their actors with
their names (`Items.stl`) above; gold within reach is taken as the hero passes, an item by clicking
it. The bar shows the level, the experience and the gold (its tooltip the attributes and what the
hero carries); a level gained refills life and plays the class's level-up line
and the game's level-up effect group (`player_levelUp_<n>`: the helix, flash, crystals, spirits,
blast wave, its sound and shake; the one with the highest n at or below the level, ours). Its
explosion (`g_levelUp.xpl`) is a blast: the foes within its radius take three times the hero's
blow (ours) when it goes off, and are pushed.

**Inventory, equipment and skills** (`viewer/inventory.gd`, `viewer/skills_panel.gd`). **I** opens
the inventory: a paper doll of the body slots the item types name (gBodySlots: head, chest, the
two hands, hands, waist, feet, shoulders, legs, bracers, two fingers, neck), a backpack of 10 x 6
cells, the gold and the hero's details (strength, dexterity, intelligence, vitality, damage per
second, armour, life). A taken item goes to the first free place (two cells tall when it is worn,
except rings, amulets and belts: one, as are gems, potions and materials; in the backpack and the
stash alike); a left click equips a carried item (the slot's old item, and for a two-handed weapon the other
hand's, go back), a left click on an equipped item takes it off, a right click drops a carried item
at the hero's feet. Only the hero's class may wear an item: the nearest type in its chain with a class
flag decides (ItemTypeDefinition +0x28, d3sno's Usable<Class> flags; the bit of each class read by us
from the types: barbarian 8, wizard 9, witch doctor 10, demon hunter 11, monk 13, crusader 17,
necromancer 20); a type with none (a ring, a helm's parent) is anyone's. The icons are the item actors' inventory images (d3sno layouts `inv_image`: a
frame hash in the game's `Textures\2DInventory*` atlases, per hero class and gender; the native
module now reads them, `actor_info` "inv_images"). An equipped weapon is held in the hero's hand and
picks the hero's animations for its weapon class (dual wield for two one-handed weapons); its
damage range replaces bare hands (a fist takes a quarter of a monster level's table life, before the
attribute scale, and no weapon blow is weaker; ours), and the armour of what the hero wears lessens a monster's blow
by armour / (armour + 50 x level), the commonly quoted reading of the game's armour (ours). **Affixes**: a wearable item that drops is normal, magic (1 or 2 affixes) or rare (3 or 4), by our odds (loot.gd QUALITY_ODDS); its affixes come from the game's affix table (`1xx_AffixList.gam`, read natively: `balance_info` "affixes" with each attribute's formula code), picked by frequency among those whose level range holds the item's level and whose allowed types hold its type, one per family, and only those whose attributes the hero uses (strength, dexterity, intelligence, vitality, armour). A value is its formula run natively (`formula_run`) with the item level and the item's seed; the save keeps the affix gbids and the seed (base_affixes, seed), so the same values come back. The worn items' attributes are added to the hero's (life follows vitality) and go when the item is taken off; the tooltip lists them. **Legendary and unique items** (item flags Legendary, Unique) do not drop by label; a wearable drop is one of them 2% of the time (ours), picked by its legendary drop weight among those near the monster's level. Its affixes are its own: for each of its six legendary affix families the family's affix (of any affix table) at the family's level, plus its bonus, major and minor affixes rolled as a magic item's, plus its own attributes (ptAttributes). Only the attributes the hero uses count; legendary powers act as **Legendary powers** (above) says. Names and inventory frames take the quality's colour (blue magic, yellow rare, orange legendary, green a quest item) and the tooltip names the quality in the game's words. **Other items**: an item whose type stacks (MaxStackSize, +0x44: gems, reagents, plans) goes onto a stack of its kind, the count on its cell and kept in the save's stack_size; a right click on a health potion drinks it (60% of life back, again after 30 s; ours: the game's potions are not used up), on anything else drops it. **Quest items** (type Quest) never drop; a quest script's ItemGiveQuestItem puts the item in the backpack, and it cannot be dropped. **Gems in sockets**: an item's sockets are its Sockets affix (attribute 386). A right click on a gem picks it up, a left click on a worn or carried item with a free socket sets it there (Esc or a right click puts it back); a gem stays in its socket until the jeweler takes it out (**Artisans**). What it gives comes from the socketed effects table (SocketedEffects.gam, type 21, 1176-byte rows: gem +0x18, item type +0x1C, three attributes from +0x20) for the nearest item type of the item's chain: in a helm life %, in a weapon flat damage or life per hit, in the rest a primary attribute. Life %, flat damage, life per hit, experience and gold find from items and gems now count too. The game has no socketable runes (its runes are skill variants). The gems are kept in the save (used_socket_count; their gbids in our side data). **Attribute points** (P, `viewer/attributes_panel.gd`): each level gained gives 5 points (ours: the game raises the attributes by itself at each level, and that growth stays) to put into strength, dexterity, intelligence or vitality; the panel shows each attribute with the items' share and the unspent points, and the points spent are saved with the hero. Worn
armour sets the hero's look: the chest item's
required level picks one of the class's armour sets (below 10 the lightest, then one set every ten
levels; the helm and shoulders come with the heavier ones; our rule). **K** opens the skills as a tree: the kit's categories
(Primary, Secondary, Defensive and the class's own three, in the game's words), their skills with
icons and unlock levels (locked ones dimmed) and each skill's five runes with their unlock levels
(by the game's rune names); a chosen skill shows its description and the buttons put it on
a slot of the bar. All the words are the game's, in the chosen language.

**Sound** (`native/src/d3/sound.*`, `viewer/audio.gd`): a world's music (`.mus`, the world's music
link) plays its playlist entries in random order, each from a random start position in its range to
its end, faded in and out; its ambience (`.ams`) loops its background sound and plays its random
sounds. A sound (`.snd`) picks a permutation by weight; a permutation names a bank (`.sbk`) row by
its sample hash, and row i's sound is `SoundBank\<bank>\<i:04d>.fsb` or `.ogg` (d3sno sound.py,
presentation.py). Ogg files play as they are. FSB5 mode 16 (the Switch frame codec: nearly all
effects and ambience) is decoded as 4-bit ADPCM with the five filters of the public XA ADPCM table,
matched to the predictor indexes by fitting them to the game's data (each frame decoded from its
stored history ends on the next frame's history; the description leaves the coefficients open): 0
(0, 0), 1 (60, 0), 2 (122, -60), 3 (115, -52), 4 (98, -55), in 64ths; a stereo file interleaves one
frame per channel. FSB5 mode 15 (voices) holds Vorbis packets without their setup header, named by
its CRC-32; the 44,100 Hz mono and stereo ones are libvorbis's at quality 7 (BSD; the headers, from encoding a test
tone, are in `vorbis_headers.h`), and such a sample is rebuilt as an Ogg Vorbis file. The 22,050 Hz
voices' header (908 of the 29,107 English lines) is from the table of python-fsb5 (MIT; `vorbis_headers_22k.h`). M mutes and unmutes.

**Looping sounds** of effects (`viewer/emitters.gd`) are heard on their actor until the effect ends, one of a
sound on each actor, with the sound's own fades; a moving one's pitch shifts (flDopplerFactor, with a unit taken
for a foot: ours), and what stands out of sight behind something is muffled (ours: a low pass, unless the sound's
flag says never). An effect's item ends with its actor's animation, life or death as its trigger flags say.

**Weather** goes over to the next one at its flBlendApproachSpeed (ours: a share a frame of 60 a second).

**Sound effects** (`viewer/sfx.gd`): an animation's keyed attachments (`animation_info` "events":
an actor event's 192 bytes, d3sno layouts `actor_event`, whose first word holds the key frame) play
as the animation passes them: a sound attachment (attach kind 3) plays its `.snd` at the actor (the
hero's swing whooshes and shouts, the monsters' idle, walk, attack, get-hit and death cries, a chest's
or altar's opening). A footstep (trigger kind 8) plays the actor's footstep sound for the surface
it stands on:
- The surface is the `.srf` of the scene part under it: appearance SubObject +0x50 (PS3 +0x3C),
  `surface_info` gives its type and its particles.
- The part is found by its bounds, the smallest holding the feet, so a rug wins over the floor under
  it. The parts are listed as the world loads.
- The sound is the actor tag run 0x10200 + type, or walk 0x11000 + type: stone in the Cathedral,
  grass in the town, carpet on its rugs.
- With no surface known or no sound for it, Run/Walk Dirt, then Grass, then Stone are tried.

An actor with the tag 0x11200 also leaves the surface's footstep and footprint particles, for
4 s: water ripples, mud, snow. `material_info` reads a scene material (`.mat`): its shader map,
colours, textures by slot, the surfaces and clutter of its five ground layers, and whether it is
walkable. It is not used yet: the appearance's own copy of the material is what is drawn. Most events give a
chance of 0, and footsteps a denormal (an integer's bits): a chance below 1% is taken as always (our
reading). When a body reaches the ground its actor's message-25 sound events play (body fall, dropped
weapon). A blow that lands plays the generic `Combat_Impact*` / `Combat_GetHitBy_*` sound of its kind
(blade, or a monk's fists and a demon hunter's bolts; a monster's blow on the hero is blunt): the
actor tags for those kinds (0x16000..) are set by no actor we looked at, so the files are matched by
name. Effects are positional (`AudioStreamPlayer3D`); an actor's same sound waits 1.5 s, and any
actor's 0.12 s, before playing again.

**Talking** (`native/src/d3/conversation.*`, `viewer/talk.gd`): a left click on a friendly actor
(townsfolk, vendors) walks the hero to it. If it has talk-menu conversations (`.cnv` kinds 10 and
11, where it is the primary NPC) a menu opens above it, one entry per conversation (its first line's
text) and Goodbye; otherwise it says one of its other conversations (kinds 2, 9, 12, 13). Lines
follow each other over their speakers' heads (the hero, the actor, or a placed alternate NPC) for
their English display time, with the hero's class and gender variant, the text from
`StringList\Conv_<name>.stl` in the viewer's locale (labels `Line<uid>` with d3sno's suffix order),
and the voice from the conversation's bank `D_<name>`: a sample's hash is
that of its name, the line's number in three digits and who says it (`002monkf`, `004cain`,
`002hireling_templar`). A line whose variants are all for other classes or genders is left out, and a
participant's (a follower's) when it is not there; a script's condition is not evaluated (its true branch). The index of
which actors take part in which conversations is built once per session (about 4 s, while the world
loads).

Building it needs CMake and a C++17 compiler (on Windows, Visual Studio 2022 or later):

```
git submodule update --init
cmake -S native -B native/build
cmake --build native/build --config Release
godot --headless --path . --import
```

The library lands in `bin/` (not committed). `cmake --build native/build --config Release --target d3read`
also builds `d3read`, the readers without Godot, which prints a SHA-256 per file (with `tex:PATTERN`
of the decoded textures, with `app:PATTERN` of a canonical dump of each parsed appearance, with
`ani:PATTERN` of each animation's decoded curves, with `scn:`, `mrk:` and `wrl:PATTERN` of each
scene, marker set and laid-out world, with `lit:PATTERN` of each light, with `nav:PATTERN` of each
scene's navigation, with `phm:PATTERN` of each collision file, with `toc` the index) for comparing with other readers. `tests/native_app_check.gd` compares an appearance read directly with the same appearance from
an export (with its outfit data), `tests/native_anim_check.gd` every animation of an export, after Godot's glTF import.

## Frame time

A town holds ~2000 placed actors and ~600 wanderers. The per-frame work is kept apart from that
count (ours, measured on New Tristram, 1280x720, an AMD BC-250: 106 ms a frame before, the 60 Hz
vsync's 16.7 ms after):
- quest marks: the quest NPCs (actor -> its conversations) are worked out once per check, not per
  actor (`scripting.quest_talkers`);
- wanderers farther than 130 units from the hero (awake again within 110; farther, up to 160 and 150,
  for one that sees farther or is still on the screen) sleep: neither stepped
  nor animated, looked at again every 0.4-0.6 s; those following, walking a script's way, fighting
  or acting never sleep;
- the scripts' watched triggers keep their key, reach, event and actor filter once worked out; a
  trigger whose actor filter names an actor SNO reads that SNO's live actors at most every 250 ms;
  a trigger far from the hero is looked at again only when the hero could have come (80 units a
  second, at least once a second); queued fades are kept in a list of their own.

## Tests

```
godot --headless --path . --import
godot --headless --path . --script res://tests/run_tests.gd
```

`python -I -B tests/make_fixture.py` rewrites the synthetic export in `tests/fixture/export/`.

With the native module built, `tests/native_tests.gd` checks it on a small synthetic archive
(made-up names and contents, written by `python -I -B tests/make_cpk_fixture.py` into
`tests/fixture/cpk/`, and MPQ ones by `tests/make_mpq_fixture.py` into `tests/fixture/mpq/`, and a
CASC storage by `tests/make_casc_fixture.py` into `tests/fixture/casc/`; the archives themselves stay out of
git, like every `*.cpk` and `*.mpq`, so run the three generators first):

```
godot --headless --path . --script res://tests/native_tests.gd
```

CI (`.github/workflows/ci.yml`) builds the native module and `d3read` on Linux and Windows,
checks that the fixtures are what the generators write, and runs both test scripts on Linux.

## Layout

| Path | What it holds |
|---|---|
| `core/` | Export reading, independent of the viewer: `GameCatalog` (the game folder's actor names and the d3sno commands that list and export them), `ExportIndex` (manifest), `AnimCatalog` (animations of an actor), `ModelLoader` (glTF loading, axes, binding animations to a skeleton), `Outfit` (which parts and textures a look and an equipment choice show), `Attachments` (hardpoints and where an attached appearance goes), `D3snoServer` (one long-running `d3sno serve`) |
| `viewer/` | The viewer and the game: `main.gd` (the scene: worlds, actors, the hero, combat, loot on the ground), `menus.gd` (start screen, game menu, options, loading screen), `heroes.gd` (hero saves), `quests.gd` (quest steps and ranges), `scripting.gd` and `lua_vm.gd` (scripts and conductors on our Lua 5.1 interpreter), `quest_tracker.gd` (the quest panel), `journal.gd` (lore and tutorial tips), `game_fonts.gd` (the game's fonts and text styles), `ui_dialog.gd` (the game's dialogs as controls), `shakes.gd` (camera shakes), `trails.gd` (weapon and animation trails), `talk.gd` (conversations), `brains.gd` (monster AI), `loot.gd` (treasure, items, experience), `skills.gd` and `skills_panel.gd`, `inventory.gd`, `shop.gd` (vendors), `attributes_panel.gd`, `hud.gd`, `waypoints.gd`, `audio.gd` and `sfx.gd`, `game_text.gd` (the game's words in the chosen language), `dungeon.gd` (our layout of generated worlds), `particle_system.gd`, `marker_info.gd`, `stand_ins.gd`, `orbit_camera.gd`, `WalkMap` (`walk_map.gd`: the walkable squares merged into one grid, its connected areas, and A* paths over it), and the shaders |
| `native/` | The native module: `src/d3/` the readers (plain C++), `src/d3_game.*` the `D3Game` class for GDScript, `src/d3_particles.*` and `src/d3_walk_grid.*` the particle simulation and the walk map's squares, `tools/d3read.cpp`, `godot-cpp/` (submodule) |
| `tests/` | Headless tests, the synthetic export and the synthetic archive; `native_tests.gd` checks the native module, `native_read.gd` hashes files read by it from a game folder |

## Milestones

1. Model viewer: any actor shows with every animation of its animation set, its outfits, its looks
   and attached actors (helmets, shoulder pads, weapons, shields). (done)
2. A whole location (world, scenes, markers, lights) with an isometric camera. (done for static
   worlds; generated worlds laid out by our generator, most of their commands made)
3. A character on the navigation mesh with collision. (done: navigation and collision read and shown,
   a hero walks straight lines over the walkable squares, never over a wall, an object on the
   ground or another character's body; the collision meshes, from which the game's walkable
   squares are made, serve what falls and the ragdolls)
4. Actors and monsters with animation sets. (done: placed actors play their idle animation, monsters
   and critters walk around their place, a picked actor plays any animation of its set, the hero
   stands and runs with cross-fades, armed with a weapon of a chosen class and dressed in a chosen
   armour, attacks, and opens doors and chests; monsters react to a hit; the game's start screen,
   menus, hero selection and saves)
5. Skills: formulas, Lua, effects and particles. (begun: powers, skill kits and formulas read and
   run, the hero's skills listed with their worked-out descriptions; particle effects play)
6. Combat, AI and loot. (much done: foes from the monster files, their life from the game balance
   tables; hits, deaths, the target's life bar, difficulty levels; monsters run by their own AI
   data and use their skills (melee, ranged, summoning); things that break; the world's music and
   ambience, NPC conversations with voices, sound effects; loot, gold, experience, hero levels and
   attributes; vendors' shops; quests with scripts and scenes, the quest panel and quest rewards; the first two
   quests of Act I play to their end)
7. Own content in place of the game's.

## License

MIT, see [LICENSE](LICENSE). The license covers this code only, not game content you export with
d3sno: keep that on your own computer and do not commit it here.
