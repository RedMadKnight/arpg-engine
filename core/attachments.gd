class_name Attachments
extends RefCounted
## Hardpoints of an appearance, and where an attached appearance goes.
##
## From d3sno 0.30 an appearance JSON lists its hardpoints: a name (when known), a skeleton bone
## index (or -1 for the actor root) and a model-space bind-pose transform. A helmet, a shoulder
## pad, a weapon or a shield is a separate rigid appearance; its root goes to
##   animated bone x inverse(bone's model-space rest) x hardpoint
## so it follows the bone the way the hardpoint does in the bind pose.

## The hardpoints a viewer offers, with a label, in this order.
const SLOTS := [
	["hp_helm", "Helm"],
	["hp_left_shoulderpad", "Left shoulder"],
	["hp_right_shoulderpad", "Right shoulder"],
	["hp_rightweapon", "Right hand"],
	["hp_leftweapon", "Left hand"],
	["hp_shield", "Shield"],
	["hp_quiver", "Quiver"],
]

var hardpoints: Array = []  # [{index, hash, name, bone, flag, rotation, position}]


func setup(app_json: Variant) -> void:
	hardpoints = []
	if app_json is Dictionary and app_json.get("hardpoints") is Array:
		hardpoints = app_json["hardpoints"]


func find(name: String) -> Dictionary:
	for hp: Dictionary in hardpoints:
		if hp.get("name") == name:
			return hp
	return {}


## The slots of SLOTS this appearance has.
func offered() -> Array:
	var out: Array = []
	for slot: Array in SLOTS:
		if not find(slot[0]).is_empty():
			out.append(slot)
	return out


## The hardpoint's stored transform (model space, stored axes).
static func transform_of(hp: Dictionary) -> Transform3D:
	var r: Array = hp.get("rotation", [0, 0, 0, 1])
	var p: Array = hp.get("position", [0, 0, 0])
	var q := Quaternion(float(r[0]), float(r[1]), float(r[2]), float(r[3])).normalized()
	return Transform3D(Basis(q), Vector3(float(p[0]), float(p[1]), float(p[2])))


## The Skeleton3D bone of a stored bone index: d3sno names joint nodes "bone_<index>_<hash>".
static func bone_of(skeleton: Skeleton3D, stored_index: int) -> int:
	if skeleton == null or stored_index < 0:
		return -1
	var prefix := "bone_%d_" % stored_index
	for b in skeleton.get_bone_count():
		if skeleton.get_bone_name(b).begins_with(prefix):
			return b
	return -1


## The offset from the bone to the attached root: inverse(bone rest) x hardpoint. For a hardpoint
## without a bone (or a bone the skeleton lacks) it is the hardpoint itself, under the model root.
static func offset(skeleton: Skeleton3D, hp: Dictionary) -> Transform3D:
	var t := transform_of(hp)
	var b := bone_of(skeleton, int(hp.get("bone", -1)))
	if b < 0:
		return t
	return skeleton.get_bone_global_rest(b).affine_inverse() * t


## The hardpoints of a mesh read directly (D3Game.appearance_info) in the export's form, for setup:
## rotation and position as arrays, and the name of each SLOTS hardpoint found by its name hash.
static func native_json(info: Dictionary) -> Dictionary:
	var names := {}
	for slot: Array in SLOTS:
		names[Outfit.name_hash(slot[0])] = slot[0]
	var out: Array = []
	for hp: Dictionary in info.get("hardpoints", []):
		var q: Quaternion = hp.get("rotation", Quaternion.IDENTITY)
		var p: Vector3 = hp.get("position", Vector3.ZERO)
		out.append({"index": hp.get("index", out.size()), "hash": int(hp.get("hash", 0)),
				"name": names.get(int(hp.get("hash", 0))), "bone": int(hp.get("bone", -1)),
				"flag": int(hp.get("flag", 0)), "rotation": [q.x, q.y, q.z, q.w], "position": [p.x, p.y, p.z]})
	return {"hardpoints": out}
