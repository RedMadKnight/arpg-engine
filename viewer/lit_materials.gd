## The materials of lit bodies with gloss and glow maps (viewer/lit.gdshader, viewer/lightmapped_gloss.gdshader),
## one shader per variant: see-through or not, receiving shadows or not, with the highlight of the material's
## specular colour or without (most have none, and a light function of its own costs).
## Ours: a material's ambient and diffuse colours are not used (its ambient, 1.6 on most armour, raises the ambient of
## point lights only, which ours add to the light's own colour; its diffuse is white on 98 of 100), the highlight is taken per pixel (the game's per vertex), the light map's green is taken as 1 (it was in
## every map looked at), and see-through and foliage parts of locations keep no gloss.
extends RefCounted

const LIT := preload("res://viewer/lit.gdshader")
const SCENE := preload("res://viewer/lightmapped_gloss.gdshader")
const ENV_SLOT := 4
const GLOSS_SLOT := 5
const GLOW_SLOT := 6
const LIGHT := "void light() {
	DIFFUSE_LIGHT += max(dot(NORMAL, LIGHT), 0.0) * ATTENUATION * LIGHT_COLOR / PI;
	float lobe = pow(max(dot(reflect(-LIGHT, NORMAL), VIEW), 0.0), power);
	float strength = SPECULAR_AMOUNT * (LIGHT_IS_DIRECTIONAL ? 1.0 : 0.5) * ATTENUATION;
	vec3 hue = LIGHT_COLOR / max(max(LIGHT_COLOR.r, max(LIGHT_COLOR.g, LIGHT_COLOR.b)), 0.0001);
	SPECULAR_LIGHT += pow(min(shine * specular * lobe * strength, vec3(1.0)), vec3(2.2)) * hue;
}
"
static var shaders := {}


## Whether a shader map draws a lit actor's or cloth's body with a gloss or a glow map (not an effect's, a dying
## body's or a see-through one's: those have programs of their own).
static func lit_body(shader: String, slots: Dictionary) -> bool:
	var s := shader.to_lower()
	if not (s.begins_with("actor_") or s.begins_with("cloth_")):
		return false
	for other: String in ["additive", "transparent", "unlit", "death", "revive", "ghost", "alphacomp", "wipe", "layer"]:
		if s.contains(other):
			return false
	return s.contains("gloss") and slots.has(GLOSS_SLOT) and slots.has(ENV_SLOT) or s.contains("glow") and slots.has(GLOW_SLOT)


## Whether it draws a location's or a prop's opaque part with a gloss map a light shows (a specular colour), or one
## with light of its own (an emissive colour).
static func lit_scene(shader: String, slots: Dictionary, look: Dictionary) -> bool:
	var s := shader.to_lower()
	if not (s.begins_with("scene_opaque") or s.begins_with("prop_opaque")):
		return false
	return s.contains("_gloss") and slots.has(GLOSS_SLOT) and _seen(look.get("specular", Color.BLACK)) \
			or _seen(look.get("emissive", Color.BLACK))


static func _seen(c: Color) -> bool:
	return maxf(c.r, maxf(c.g, c.b)) > 0.004


## Whether both faces are drawn, each lit as facing the eye (cloth: a second pass of the game's; "..._2sided").
static func two_sided(shader: String) -> bool:
	var s := shader.to_lower()
	return s.begins_with("cloth_") and not s.contains("singlesided") or s.contains("2sided")


## A shader of ours for a part whose flags let no shadow fall on it.
static func unshadowed(body: Shader) -> Shader:
	var key := "unshadowed|" + body.resource_path
	if not shaders.has(key):
		var made := Shader.new()
		made.code = body.code.replace("shader_type spatial;", "shader_type spatial;\nrender_mode shadows_disabled;")
		shaders[key] = made
	return shaders[key]


static func shader_of(body: Shader, see_through: bool, shadowed: bool, highlight: bool, both_faces := false) -> Shader:
	var key := "%s|%s|%s|%s|%s" % [body.resource_path, see_through, shadowed, highlight, both_faces]
	if not shaders.has(key):
		var modes := ("cull_disabled" if both_faces else "cull_back") + (", depth_prepass_alpha" if see_through else "") + ("" if shadowed else ", shadows_disabled")
		var made := Shader.new()
		made.code = body.code.replace("render_mode cull_back;", "render_mode %s;" % modes) \
				.replace("//ALPHA", "ALPHA" if see_through else "//ALPHA").replace("//LIGHT", LIGHT if highlight else "")
		shaders[key] = made
	return shaders[key]


## Every variant (made ready while a world loads: main.gd _warm_flash).
static func all_shaders() -> Array[Shader]:
	var out: Array[Shader] = [shader_of(SCENE, false, true, true), shader_of(SCENE, false, true, false),
			shader_of(SCENE, false, false, true), shader_of(SCENE, false, false, false)]
	for name: String in ["lightmapped", "lightmapped_alpha", "lightmapped_foliage", "ground_layers", "ground_layers_blend"]:
		out.append(unshadowed(load("res://viewer/%s.gdshader" % name)))
	for i in 16:
		out.append(shader_of(LIT, bool(i & 1), bool(i & 2), bool(i & 4), bool(i & 8)))
	return out


## A dye (1 .. DYE_VANISHING - 1, an item's Dye_Type) on a part with a tint map: its material's copy that mixes the
## dye's row of the one ramp picture into the texture (the clean-room description of the "herotint" programs).
const TINT_SLOT := 54
const DYE_RAMP := "Textures\\dye_ramp.tex"
const DYE_ROWS := 21.0
const DYE_VANISHING := 21  # the piece is not shown at all
static func dye(mi: MeshInstance3D, slots: Dictionary, which: int, read: Callable) -> void:
	if which <= 0 or not slots.has(TINT_SLOT) or mi.mesh == null or mi.mesh.get_surface_count() == 0:
		return
	var old := mi.get_surface_override_material(0)
	var m: ShaderMaterial = null
	if old is ShaderMaterial and old.shader != null and old.shader.code.contains("//DYE"):
		m = old.duplicate()
	elif old is StandardMaterial3D:
		var see_through: bool = old.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED
		m = body(old.albedo_texture, "cloth_" if old.cull_mode == BaseMaterial3D.CULL_DISABLED else "", {}, {}, see_through,
				not old.disable_receive_shadows, read)
	var tint: Texture2D = read.call(String(slots[TINT_SLOT]))
	var ramp: Texture2D = read.call(DYE_RAMP)
	if m == null or tint == null or ramp == null:
		return
	var key := "dye|%d" % m.shader.get_instance_id()
	if not shaders.has(key):
		var made := Shader.new()
		made.code = m.shader.code.replace("//DYE ", "")
		shaders[key] = made
	m.shader = shaders[key]
	m.set_shader_parameter("tint_tex", tint)
	m.set_shader_parameter("ramp_tex", ramp)
	m.set_shader_parameter("dye_row", (which - 0.5) / DYE_ROWS)
	for s in mi.mesh.get_surface_count():
		mi.set_surface_override_material(s, m)


## `look`: the material's "specular", "emissive" (Color) and "power"; `read`: a texture by its file name.
static func body(texture: Texture2D, shader: String, slots: Dictionary, look: Dictionary, see_through: bool,
		shadowed: bool, read: Callable) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	var name := shader.to_lower()
	var glossy := name.contains("gloss")
	m.shader = shader_of(LIT, see_through, shadowed, glossy and _seen(look.get("specular", Color.BLACK)),
			two_sided(shader))
	m.set_meta("lit", true)
	m.set_meta("see_through", see_through)
	m.set_shader_parameter("albedo_tex", texture)
	if glossy:
		_slot(m, "env_tex", slots, ENV_SLOT, read)
		_slot(m, "gloss_tex", slots, GLOSS_SLOT, read)
	if name.contains("glow"):
		_slot(m, "glow_tex", slots, GLOW_SLOT, read)
	_colours(m, look)
	return m


## The ghosts' programs (actor_ghost, actor_ghost_skin, actor_No_Zpass_ghost_skin, cloth_ghost): a lit body whose opacity
## is its texture's times slot 19's times the material's FX value.
const MASK_SLOT := 19
static func ghost(shader: String) -> bool:
	var name := shader.to_lower()
	return name.contains("_ghost") and not name.contains("champion")


static func ghost_body(texture: Texture2D, shader: String, slots: Dictionary, look: Dictionary, read: Callable) -> ShaderMaterial:
	var m := body(texture, shader, slots, look, true, false, read)
	_slot(m, "mask_tex", slots, MASK_SLOT, read)
	m.set_shader_parameter("ghost", true)
	return m


## A location's or prop's opaque part with its gloss: `m` as main.gd _lightmapped_material made it, or a new one with
## the colour texture alone (no lightmap: as a white one).
static func scene(m: ShaderMaterial, shader: String, slots: Dictionary, look: Dictionary, shadowed: bool, read: Callable) -> void:
	var glossy := shader.to_lower().contains("_gloss") and slots.has(GLOSS_SLOT) and _seen(look.get("specular", Color.BLACK))
	m.shader = shader_of(SCENE, false, shadowed, glossy)
	if glossy:
		_slot(m, "env_tex", slots, ENV_SLOT, read)
		_slot(m, "gloss_tex", slots, GLOSS_SLOT, read)
	_colours(m, look)


static func _colours(m: ShaderMaterial, look: Dictionary) -> void:
	for key: String in ["specular", "emissive"]:
		var c: Color = look.get(key, Color.BLACK)
		m.set_shader_parameter(key, Vector3(c.r, c.g, c.b))
	var power := float(look.get("power", 0.0))
	m.set_shader_parameter("power", power if power > 0.0 else 1.0)  # none given: 1, a very wide one


static func _slot(m: ShaderMaterial, key: String, slots: Dictionary, slot: int, read: Callable) -> void:
	if slots.has(slot):
		var t: Texture2D = read.call(String(slots[slot]))
		if t != null:
			m.set_shader_parameter(key, t)
