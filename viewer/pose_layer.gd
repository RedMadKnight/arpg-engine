## One animation laid over what a body is doing (anim_tree.gd): its bones are led toward that animation's pose, by
## the animation file's own weights, while the animation below goes on. Played once (a flinch, the last step of a
## run) or held as long as asked (the steps of a turn on the spot). It goes away once it has faded.
extends SkeletonModifier3D

var native: Object = null
var anim: Animation = null
var bones := PackedInt32Array()       # per track: its bone, -1 none
var weights := PackedFloat32Array()   # per track
var layer := {}                       # anim_tree.gd: speed, in, out, most
var place := 0.0                      # where in the animation, seconds
var amount := 0.0
var held := false                     # looped until release()
var leaving := false                  # fading out before its end
var body: AnimationPlayer = null      # what plays below (null: not looked at)
var piece: Node3D = null              # whose it is: gone when it dies
var only_over: Array[StringName] = [] # the animations below it stays on for; [] any


## Whether a layer played once is still on.
func busy() -> bool:
	return active and not held and not leaving


func play(g: Object, what: Animation, spec: Dictionary, by_bone: Dictionary) -> void:
	_begin(g, what, spec, by_bone)
	held = false
	leaving = false
	place = 0.0


func hold(g: Object, what: Animation, spec: Dictionary, by_bone: Dictionary) -> void:
	if not (active and held and anim == what):
		place = 0.0
	_begin(g, what, spec, by_bone)
	held = true
	leaving = false


## Lets it go: it fades over its Ramp Out from where it is.
func release() -> void:
	leaving = true


## Off at once (a body that died).
func stop() -> void:
	active = false
	amount = 0.0
	set_process(false)
	if is_inside_tree() and not is_queued_for_deletion():
		queue_free()


func _begin(g: Object, what: Animation, spec: Dictionary, by_bone: Dictionary) -> void:
	native = g
	layer = spec
	if anim != what:
		anim = what
		_bind(by_bone)
	active = true
	set_process(true)


func _fade(key: String) -> float:
	return maxf(float(layer.get(key, 0.0)), 0.0)


func _bind(by_bone: Dictionary) -> void:
	var skeleton := get_skeleton()
	bones.resize(anim.get_track_count())
	weights.resize(anim.get_track_count())
	for t in anim.get_track_count():
		var bone := String(anim.track_get_path(t).get_concatenated_subnames())
		bones[t] = skeleton.find_bone(bone) if skeleton != null and not bone.is_empty() else -1
		weights[t] = float(by_bone.get(bone, 1.0))


func _ready() -> void:
	set_process(active)


func _process(delta: float) -> void:  # (the skeleton gives its modifiers no time of their own)
	if anim == null or anim.length <= 0.0 or is_instance_valid(piece) and piece.get_meta("dead", false):
		stop()
		return
	if is_instance_valid(body):
		if body.speed_scale == 0.0:
			return  # frozen: it stands still too
		if not only_over.is_empty() and body.current_animation not in only_over:
			leaving = true
	var speed := float(layer["speed"])
	var most := float(layer["most"])
	place += delta * speed
	if held:
		place = fposmod(place, anim.length)
	elif place >= anim.length:
		stop()
		return
	if leaving:
		amount -= delta / _fade("out") * most if _fade("out") > 0.0 else amount
		if amount <= 0.0:
			stop()
		return
	var goal := most
	if not held and _fade("out") > 0.0:
		goal = most * clampf((anim.length - place) / speed / _fade("out"), 0.0, 1.0)
	amount = minf(goal, amount + (delta / _fade("in") * most if _fade("in") > 0.0 else most))


func _process_modification_with_delta(_delta: float) -> void:
	if native != null and anim != null and amount > 0.0:
		native.call("overlay_pose", get_skeleton(), anim, bones, weights, place, amount)
