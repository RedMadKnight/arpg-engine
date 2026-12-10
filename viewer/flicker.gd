extends OmniLight3D
## A fire's light: its energy wavers around the starting value (our own stand-in).

var base := -1.0
var t := randf() * 10.0


func _process(delta: float) -> void:
	if base < 0.0:
		base = light_energy
	t += delta
	light_energy = base * (0.8 + 0.12 * sin(t * 9.0) + 0.08 * sin(t * 23.0 + 1.3))
