extends RefCounted
## What a timer or a tween does later with a node that may be gone by then: `act` is given the node, and is
## not called at all when it is gone. A lambda that captures the node itself logs an error at every call
## once it is freed.


## For timers and tween callbacks: act(node).
static func then(who: Object, act: Callable) -> Callable:
	var id := who.get_instance_id()
	return func() -> void:
		if is_instance_id_valid(id):
			act.call(instance_from_id(id))


## For tween methods: act(node, value).
static func at(who: Object, act: Callable) -> Callable:
	var id := who.get_instance_id()
	return func(value: Variant) -> void:
		if is_instance_id_valid(id):
			act.call(instance_from_id(id), value)
