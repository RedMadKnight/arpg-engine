class_name StandIns
extends RefCounted
## Our own particle effects standing in for the game's at its particle markers (marker type 7, group
## 27 Particle). d3sno does not describe the particle files (.prt), so nothing of them is read: the
## kind of stand-in is chosen from the particle's name only (a heat distortion, "dist", none;
## "flame" or "fire" a fire, "ember" rising sparks, "smoke" smoke, "glow" a warm light, "splash", "spray", "fog" or "mist" a pale
## mist). Their look, sizes and rates are our own. Everything is in the game's space (z up, units
## as the game's: a man is about 7 tall).

## The stand-in kind for a particle name, or "" when none fits.
static func kind_of(name: String) -> String:
	var n := name.to_lower()
	if n.contains("dist"):
		return ""  # a heat distortion ("fire1_dist"): nothing we draw
	if n.contains("flame") or (n.contains("fire") and not n.contains("ember") and not n.contains("smoke")
			and not n.contains("glow")):
		return "fire"
	if n.contains("ember"):
		return "embers"
	if n.contains("smoke"):
		return "smoke"
	if n.contains("glow"):
		return "glow"
	if n.contains("splash") or n.contains("spray") or n.contains("fog") or n.contains("mist"):
		return "mist"
	return ""


## A stand-in node of `kind` (game space, placed by the caller), or null for an unknown kind.
static func make(kind: String, scale: float) -> Node3D:
	match kind:
		"fire":
			var root := Node3D.new()
			root.add_child(_emitter(48, 0.9, Vector3(0.8, 0.8, 0.2), 1.5, 2.2, 0.6, 2.2, Vector3(0, 0, 2.5),
					_ramp([Color(1, 0.85, 0.4, 1), Color(1, 0.45, 0.08, 0.9), Color(0.6, 0.12, 0.02, 0)]), true))
			root.add_child(_light(Color(1.0, 0.55, 0.2), 4.0, 22.0, true))
			root.scale = Vector3.ONE * scale
			return root
		"embers":
			var e := _emitter(40, 2.5, Vector3(2.0, 2.0, 0.5), 2.0, 4.0, 0.12, 0.2, Vector3(0, 0, 1.5),
					_ramp([Color(1, 0.8, 0.3, 1), Color(1, 0.35, 0.05, 0.8), Color(0.5, 0.1, 0, 0)]), true)
			e.scale = Vector3.ONE * scale
			return e
		"smoke":
			var s := _emitter(24, 5.0, Vector3(1.5, 1.5, 0.5), 1.5, 3.0, 2.5, 7.0, Vector3(0.4, 0.2, 0.6),
					_ramp([Color(0.25, 0.22, 0.2, 0), Color(0.22, 0.2, 0.18, 0.45), Color(0.3, 0.3, 0.3, 0)]), false)
			s.scale = Vector3.ONE * scale
			return s
		"glow":
			var l := _light(Color(1.0, 0.5, 0.18), 2.5, 18.0, true)
			l.scale = Vector3.ONE * scale
			return l
		"mist":
			var m := _emitter(20, 2.5, Vector3(3.0, 3.0, 0.5), 0.5, 1.2, 1.5, 4.0, Vector3(0, 0, 0.4),
					_ramp([Color(0.85, 0.9, 0.95, 0), Color(0.85, 0.9, 0.95, 0.35), Color(0.9, 0.95, 1, 0)]), false)
			m.scale = Vector3.ONE * scale
			return m
	return null


## Particles rising from a box (half size `box`) at speeds lo..hi, growing from size `start` to
## `end`, pushed by `drift` (units/s/s, local space, z up), coloured by `ramp` over their life.
static func _emitter(amount: int, life: float, box: Vector3, lo: float, hi: float, start: float, end: float,
		drift: Vector3, ramp: GradientTexture1D, additive: bool) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.local_coords = true
	p.preprocess = life  # already burning when the location opens
	p.randomness = 0.5
	p.visibility_aabb = AABB(Vector3(-6, -6, -1), Vector3(12, 12, 24))
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	m.emission_box_extents = box
	m.direction = Vector3(0, 0, 1)
	m.spread = 15.0
	m.initial_velocity_min = lo
	m.initial_velocity_max = hi
	m.gravity = drift
	m.damping_min = 0.5
	m.damping_max = 1.0
	m.scale_min = start
	m.scale_max = start * 1.4
	var grow := Curve.new()
	grow.add_point(Vector2(0, 1.0))
	grow.add_point(Vector2(1, end / start))
	grow.max_value = maxf(1.0, end / start)
	var grow_tex := CurveTexture.new()
	grow_tex.curve = grow
	m.scale_curve = grow_tex
	m.color_ramp = ramp
	m.angle_min = -180.0
	m.angle_max = 180.0
	p.process_material = m
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var look := StandardMaterial3D.new()
	look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	look.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	look.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if additive else BaseMaterial3D.BLEND_MODE_MIX
	look.vertex_color_use_as_albedo = true
	look.albedo_texture = _soft_dot()
	look.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	quad.material = look
	p.draw_pass_1 = quad
	return p


static func _ramp(colours: Array) -> GradientTexture1D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
	g.colors = PackedColorArray(colours)
	var t := GradientTexture1D.new()
	t.gradient = g
	return t


static var _dot: GradientTexture2D
## A round, soft-edged white dot (made here, no image from the game).
static func _soft_dot() -> GradientTexture2D:
	if _dot == null:
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 1.0])
		g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
		_dot = GradientTexture2D.new()
		_dot.gradient = g
		_dot.fill = GradientTexture2D.FILL_RADIAL
		_dot.fill_from = Vector2(0.5, 0.5)
		_dot.fill_to = Vector2(0.5, 0.0)
		_dot.width = 64
		_dot.height = 64
	return _dot


## A warm light a little above the ground; flickers when `flicker` (a script of our own).
static func _light(colour: Color, energy: float, reach: float, flicker: bool) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.light_color = colour
	l.light_energy = energy
	l.omni_range = reach
	l.position = Vector3(0, 0, 2.0)
	if flicker:
		l.set_script(preload("res://viewer/flicker.gd"))
	return l
