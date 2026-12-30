## The world's irradiance cube (WorldDefinition tEnvironment.snoIrradianceTex) as the ambient light: bodies take it by
## where they face, so their sides differ and a world with a cube of its own has its tint and its dark.
## Ours: how bright it is. The game multiplies the ambient by twice the cube; here the cube that 435 worlds share gives
## in the mean the plain ambient the engine had, and the others are as much darker or brighter than it as in the files.
## Not used: the cube for the dead (snoIrradianceTexDead; it lights one body, and this lights them all); a flat
## picture in place of a cube (the test world "Axe StartWorld").
extends RefCounted

const SHADER := preload("res://viewer/irradiance.gdshader")
const COMMON := "Textures\\irradiance.tex"
static var skies := {}    # texture -> Sky, or null
static var middle := 0.0  # the common cube's mean light
static var of_game := 0


static func put(env: Environment, g: Object, texture: String) -> void:
	if env == null:
		return
	var sky := of(g, texture if not texture.is_empty() else COMMON) if g != null else null  # (none named: the common one, ours)
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY if sky != null else Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_sky_contribution = 1.0
	if sky != null:
		(sky.sky_material as ShaderMaterial).set_shader_parameter("energy", env.ambient_light_energy)  # (a sky's light has none of its own)


static func of(g: Object, texture: String) -> Sky:
	if g.get_instance_id() != of_game:  # another game folder
		of_game = g.get_instance_id()
		skies.clear()
		middle = 0.0
	if not skies.has(texture):
		skies[texture] = _make(g, texture)
	return skies[texture]


static func _faces(g: Object, texture: String) -> Array[Image]:
	var out: Array[Image] = []
	if not g.call("has", texture) or int((g.call("texture_info", texture) as Dictionary).get("faces", 1)) != 6:
		return out
	for i in 6:
		var face: Image = g.call("texture", texture, 0, i)
		if face == null or face.is_empty() or face.is_compressed() and face.decompress() != OK:
			return [] as Array[Image]
		face.clear_mipmaps()
		face.convert(Image.FORMAT_RGBA8)
		out.append(face)
	return out


static func _mean(faces: Array[Image]) -> float:
	var sum := 0.0
	var count := 0
	for face in faces:
		for y in face.get_height():
			for x in face.get_width():
				var c := face.get_pixel(x, y)
				sum += (pow(c.r, 2.2) + pow(c.g, 2.2) + pow(c.b, 2.2)) / 3.0
				count += 1
	return sum / maxi(count, 1)


static func _make(g: Object, texture: String) -> Sky:
	var faces := _faces(g, texture)
	if middle <= 0.0:
		middle = _mean(faces if texture == COMMON else _faces(g, COMMON))
	if faces.is_empty() or middle <= 0.0:
		return null
	var layers := Texture2DArray.new()
	if layers.create_from_images(faces) != OK:
		return null
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter("faces", layers)
	material.set_shader_parameter("middle", middle)
	var sky := Sky.new()
	sky.sky_material = material
	sky.process_mode = Sky.PROCESS_MODE_QUALITY  # made once: it never changes
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	return sky
