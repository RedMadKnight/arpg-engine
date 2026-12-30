## One animation laid over what a body is doing (anim_tree.gd): its bones are led toward that animation's pose, by
## the animation file's own weights, while the animation below goes on. Played once (a flinch, the last step of a
## run) or held as long as asked (the steps of a turn on the spot); asleep otherwise.
extends SkeletonModifier3D

var native: Object = null
var anim: Animation = null
var bones := PackedInt32Array()       # per track: its bone, -1 none
var weights := PackedFloat32Array()   # per track
var layer := {}                       # anim_tree.gd: speed, in, out, most
var place := 0.0                      # where in the animation, seconds
var amount := 0.0
var held := false                     # looped until release()


## Whether a layer played once is still on.
func busy() -> bool:
	return active and not held


func play(g: Object, what: Animation, spec: Dictionary, by_bone: Dictionary) -> void:
	_begin(g, what, spec, by_bone)
	held = false
	place = 0.0
	amount = 0.0


func hold(g: Object, what: Animation, spec: Dictionary, by_bone: Dictionary) -> void:
	if not (active and held and anim == what):
		place = 0.0
	_begin(g, what, spec, by_bone)
	held = true


## Lets it go: it fades over its Ramp Out.
func release() -> void:
	if active and (held or place < anim.length):
		held = false
		place = maxf(place, anim.length - _fade("out") * float(layer["speed"]))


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
	if anim == null or anim.length <= 0.0:
		_sleep()
		return
	var speed := float(layer["speed"])
	var most := float(layer["most"])
	place += delta * speed
	if held:
		place = fposmod(place, anim.length)
	elif place >= anim.length:
		_sleep()
		return
	var goal := most
	if not held and _fade("out") > 0.0:
		goal = most * clampf((anim.length - place) / speed / _fade("out"), 0.0, 1.0)
	amount = minf(goal, amount + (delta / _fade("in") * most if _fade("in") > 0.0 else most))


func _sleep() -> void:
	active = false
	held = false
	amount = 0.0
	set_process(false)


func _process_modification_with_delta(_delta: float) -> void:
	if native != null and anim != null and amount > 0.0:
		native.call("overlay_pose", get_skeleton(), anim, bones, weights, place, amount)
