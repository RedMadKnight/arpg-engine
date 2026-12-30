extends RefCounted
## What a particle file sets off as it plays (its message-triggered events; the clean-room description braki2
## _opis_effect_scalars D): on the system as it is made (3000), told to stop (3002) and gone (3001), on each of its
## particles as it is born (3500) and as it dies (3501). Each is a sound, an ambient sound, a system of its own, an
## explosion, a shake, a light or an effect group (effect_groups.gd play_of_particle). One added goes along with the
## system or the particle; one spawned stands where that was. What the files say of collisions (3502, 3504) and the
## events sent through an owner's messages are left out (nothing sends the first; ours for the second).

const MADE := 3000
const GONE := 3001
const STOPPED := 3002
const BORN := 3500
const DIED := 3501
const LEAST_REPEAT := 0.1 # seconds between an event's repeats at least (ours)
const MOST_A_FRAME := 6  # a system's particles' events put out in one frame, at most (ours)
const NESTING := 3       # systems put out by systems, at most that deep (ours)

static var put_out := Callable()  # (system, item, where (global), followed (a Callable or not), speed)

var items := {}   # message -> its events
var made := false # whether MADE was told: nothing else is before it
var deep := 0


## Those of a file (D3Game.particle_info), null when it has none.
static func of(info: Dictionary) -> RefCounted:
	var own := {}
	for e: Dictionary in info.get("event_items", []):
		if int(e["message"]) in [MADE, GONE, STOPPED, BORN, DIED]:
			(own.get_or_add(int(e["message"]), []) as Array).append(e)
	if own.is_empty():
		return null
	var out: RefCounted = (load("res://viewer/particle_events.gd") as GDScript).new()
	out.items = own
	return out


func has(message: int) -> bool:
	return items.has(message)


## The system's own events of `message`: what is added goes along with it.
func tell(system: Node3D, message: int) -> void:
	if message == MADE:
		if made:
			return
		made = true
	elif not made:
		return
	if not items.has(message) or not put_out.is_valid() or deep >= NESTING or not system.is_inside_tree():
		return
	var who := [system]
	var along := func() -> Variant:
		return (who[0] as Node3D).global_transform.orthonormalized() if is_instance_valid(who[0]) \
				and not (who[0] as Node).is_queued_for_deletion() and (who[0] as Node3D).is_inside_tree() else null
	for e: Dictionary in items[message]:
		put_out.call(system, e, system.global_transform.orthonormalized(), along if message != GONE else Callable(), 0.0)


## A particle's: `where` it is, `along`: gives that each frame (null once it is dead), `speed`: units it moves a tick.
func tell_of(system: Node3D, message: int, where: Transform3D, along: Callable, speed: float) -> void:
	if not made or not items.has(message) or not put_out.is_valid() or deep >= NESTING:
		return
	for e: Dictionary in items[message]:
		put_out.call(system, e, where, along if message == BORN else Callable(), speed)
