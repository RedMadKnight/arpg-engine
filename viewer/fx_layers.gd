## The game's effect materials made of texture layers: which layers give the colour and which the opacity,
## and how strongly, per family of shader maps (our clean-room description of what they compute; drawn by
## fx_layers.gdshader). The layers' textures, their wrapping and the blend are the material's and the
## pass's own (D3Game appearance_info "slots", material_pass).
extends RefCounted

const SHADER := preload("res://viewer/fx_layers.gdshader")
const COLOUR_SLOTS := [1, 11, 13, 15, 17]  # diffuse, diffuse layers 1 .. 4
const MASK_SLOTS := [12, 14, 16, 19, 42]   # alpha layers 1 .. 3, alpha, alpha layer 4
const FACTOR_ONE := 2                      # a blend's target factor: kept whole (the layer is added)
# the fall-off's power where a surface turns from the eye: twice the material's falloff power (its tag
# 196864, default 1; ours: not read, the default taken)
const EDGE_POWER := 2.0

const DEPTH_ALWAYS := 8                    # a pass's depth function: drawn whatever is before it
const LIFT := 6.0                          # fx_layers.gdshader, particle.gdshader: lift (world units, ours)

static var shaders := {}  # render blend -> SHADER drawn so
static var passes := {}   # shader map -> material_pass


static func pass_of(g: Object, shader: String) -> Dictionary:
	if shader.is_empty() or g == null or not g.has_method("material_pass"):
		return {}
	if not passes.has(shader):
		passes[shader] = g.call("material_pass", shader)
	return passes[shader]


## A shader map's recipe by its family's name, by the pass's texture stages: "colour", "alpha" (the stages
## that count), "colour_gain", "alpha_gain", "edge", "kind", "second" (the stages on the second UV set),
## "still" (the stages that never move). {} for a shader map of no family known.
static func recipe(shader: String) -> Dictionary:
	var n := shader.to_lower()
	var wave := {"colour": [1, 2], "alpha": [0, 1, 2], "colour_gain": 2.0, "alpha_gain": 4.0, "edge": 1}
	if n.contains("seismicslam_wave"):
		if n.contains("_cm_"):
			wave["colour_gain"] = 1.0
		if n.contains("appfx_skin"):
			wave["alpha"] = [1, 2]
		if n.contains("noedgealpha") or n.begins_with("rope_"):
			wave["edge"] = 3
		elif n.contains("2sided"):
			wave["edge"] = 2
		return wave
	if n.contains("brilliantswipe"):
		wave["edge"] = 2 if n.contains("2sided") else 1
		return wave
	if n.contains("grimscythe_base_swipe"):
		wave["edge"] = 2
		return wave
	if n.contains("portalguardian_portal"):
		wave["second"] = [1, 2]
		return wave
	if n.contains("levelup_wave"):
		return {"colour": [1, 2, 3], "alpha": [0, 1, 2, 3], "colour_gain": 4.0, "alpha_gain": 4.0, "edge": 1}
	if n.contains("sweepingwind_trail"):
		return {"colour": [0, 1], "alpha": [0, 1, 2], "colour_gain": 2.0, "alpha_gain": 4.0, "edge": 3, "still": [2]}
	if n.contains("transparent_alphamult_sweepingwind"):
		return {"colour": [0], "alpha": [0, 1, 2]}
	if n.contains("bloodscratches"):
		if n.contains("cm2x"):
			return {"colour": [0, 2, 3], "alpha": [0, 1, 2, 3] if n.contains("am4x") else [0, 1, 2],
					"colour_gain": 8.0, "alpha_gain": 2.0 if n.contains("am4x") else 1.0}
		if n.contains("am4x"):
			return {"colour": [0, 3], "alpha": [0, 1, 2, 3], "colour_gain": 2.0, "alpha_gain": 2.0}
		if n.contains("additive"):
			return {"colour": [0, 1, 2], "alpha": [0, 1, 2], "colour_gain": 4.0}
		return {"colour": [0], "alpha": [0, 1, 2]}
	if n.contains("trebuchet_wipe"):
		return {"colour": [0, 1, 2], "alpha": [0, 1, 2], "colour_gain": 4.0, "alpha_gain": 4.0, "kind": 1,
				"second": [0]}
	if n.contains("floorportal_additive"):
		return {"colour": [], "alpha": [], "kind": 2}
	if n.contains("floorportal_transparent"):
		return {"colour": [0, 1, 2, 3], "alpha": [1, 2, 3], "colour_gain": 8.0, "kind": 3}
	return {}


## For a blended pass of no family known: the colour layers' colours and every layer's alpha multiplied (ours).
static func plain_recipe(stages: PackedInt32Array) -> Dictionary:
	var colour: Array = []
	var alpha: Array = []
	for i in mini(stages.size() / 3, 4):
		if stages[3 * i] in COLOUR_SLOTS:
			colour.append(i)
			alpha.append(i)
		elif stages[3 * i] in MASK_SLOTS:
			alpha.append(i)
	return {"colour": colour, "alpha": alpha} if not colour.is_empty() else {}


## The material of a part of shader map `shader`: `slots` its textures, `uv_of` (slot) -> its tiling and
## scroll, `texture` (file) -> Texture2D. Null when it is of no family known (and not `any`, or not
## blended), or a layer it needs has no texture.
static func material(g: Object, shader: String, slots: Dictionary, uv_of: Callable, texture: Callable,
		any := false) -> ShaderMaterial:
	var how := recipe(shader)
	if how.is_empty() and not any:
		return null
	var pas := pass_of(g, shader)
	var stages: PackedInt32Array = pas.get("stages", PackedInt32Array())
	if stages.is_empty():
		return null
	if how.is_empty():
		how = plain_recipe(stages) if bool(pas.get("blend_on", false)) else {}
		if how.is_empty():
			return null
	var kind := int(how.get("kind", 0))
	var blend := "blend_mix"
	if kind == 1 or kind == 2 or kind == 0 and int(pas.get("dst", 0)) == FACTOR_ONE:
		blend = "blend_add"
	elif kind == 3:
		blend = "blend_premul_alpha"
	var m := ShaderMaterial.new()
	var held_u := Vector4.ZERO
	var held_v := Vector4.ZERO
	var used: Array = (how["colour"] as Array) + (how["alpha"] as Array) + ([0, 1, 2, 3] if kind == 2 else [])
	for i in mini(stages.size() / 3, 4):
		if not used.has(i):
			continue
		var slot := stages[3 * i]
		var t: Texture2D = texture.call(String(slots[slot])) if slots.has(slot) else null
		if t == null:
			return null
		m.set_shader_parameter("layer_%d" % i, t)
		held_u[i] = 1.0 if stages[3 * i + 1] == 1 else 0.0
		held_v[i] = 1.0 if stages[3 * i + 2] == 1 else 0.0
		m.set_shader_parameter("uv_%d" % i, Vector4(1, 1, 0, 0) if i in how.get("still", []) else uv_of.call(slot))
	if not shaders.has(blend):
		var variant := Shader.new()
		variant.code = SHADER.code.replace("blend_mix;", blend + ";")
		shaders[blend] = variant
	m.shader = SHADER if blend == "blend_mix" else shaders[blend]
	m.set_meta("glow", true)  # faded and aged as the glows are (main.gd _fade_effect, actor_particles.gd)
	m.set_meta("fx_layers", true)
	m.set_shader_parameter("clamp_u", held_u)
	m.set_shader_parameter("clamp_v", held_v)
	m.set_shader_parameter("second_uv", _picked(how.get("second", [])))
	m.set_shader_parameter("colour_of", _picked(how["colour"]))
	m.set_shader_parameter("alpha_of", _picked(how["alpha"]))
	m.set_shader_parameter("colour_gain", float(how.get("colour_gain", 1.0)))
	m.set_shader_parameter("alpha_gain", float(how.get("alpha_gain", 1.0)))
	m.set_shader_parameter("kind", kind)
	m.set_shader_parameter("edge", int(how.get("edge", 0)))
	m.set_shader_parameter("edge_power", EDGE_POWER)
	m.set_shader_parameter("lift", LIFT if int(pas.get("depth_test", 0)) == DEPTH_ALWAYS else 0.0)
	return m


static func _picked(stages: Array) -> Vector4:
	var v := Vector4.ZERO
	for i: int in stages:
		v[i] = 1.0
	return v
