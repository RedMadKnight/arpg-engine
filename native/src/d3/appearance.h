// .app appearances: skeleton, hardpoints and the geometry of both geo sets (ported from d3sno's
// appearance.py, parse_appearance). Reads what makes the model; the data checks d3sno reports only
// as warnings, the cloth records and the materials are not read here.
//
// A file d3sno refuses (a FormatError) is refused here too: parse_appearance returns false.
#pragma once

#include <cstddef>
#include <cstdint>
#include <string>
#include <vector>

namespace d3 {

struct Transform {
	float q[4] = { 0, 0, 0, 1 };  // x, y, z, w as stored
	float t[3] = { 0, 0, 0 };
	float s = 1;
};

// The ragdoll the game's physics makes of a bone (our clean-room description of BoneStructure's
// serShapes / serConstraint): its collision shapes in the bone's own space, and the joint it owns.
struct CollisionShape {
	uint32_t flags = 0;
	int32_t type = -1;      // 0 sphere, 1 capsule, 2 polytope (convex hull)
	int32_t material = 0;   // -1 invalid, 0 default, 1 metal, 2 wood, 3 bone, 4 flesh, 5 water, 6 stone, 7 glass, ...
	int32_t degrade = 0;    // 0 the main shape, 1 an extra one
	float density = 1, explosion = 1, velocity = 1;  // factors; density 0: a massless anchor
	float p1[3] = { 0, 0, 0 }, p2[3] = { 0, 0, 0 }, radius = 0;  // sphere centre / capsule ends
	float centroid[3] = { 0, 0, 0 }, volume = 0;   // a polytope's
	std::vector<float> vertices;                    // a polytope's, x y z each
};

struct Constraint {
	uint32_t name_hash = 0;
	int32_t type = -1;      // 0 revolute (hinge), 1 ragdoll (cone + twist), 2 spherical, 3 weld, 4 breakable
	int32_t bone1 = -1, bone2 = -1;  // the other bone, the owner
	uint32_t flags = 0;
	float frame_q[4] = { 0, 0, 0, 1 }, frame_t[3] = { 0, 0, 0 };  // the joint in model space
	float frame1_q[4] = { 0, 0, 0, 1 }, frame1_t[3] = { 0, 0, 0 };  // the same in bone1's space
	float frame2_q[4] = { 0, 0, 0, 1 }, frame2_t[3] = { 0, 0, 0 };  // the same in bone2's space
	float twist_axis[3] = { 1, 0, 0 };
	float hinge_low = 0, hinge_high = 0, cone = 0, twist_low = 0, twist_high = 0;  // radians
	float friction = 0, compliance = 0, motor = 0, strength = 0;  // strength: a breakable's threshold
	std::string particle;   // played when it breaks
};

struct Bone {
	uint32_t name_hash = 0;
	std::vector<CollisionShape> shapes;
	std::vector<Constraint> constraints;
	int32_t parent = -1;
	Transform rest, rest_inverse, local;  // local: relative to the parent
	int32_t particle = -1;  // snoParticleSystem (group 27): a particle system on the bone, -1 none
	bool has_bind = false;                // Switch and x360
	Transform bind, bind_inverse;
	// the inverse bind for skinning: the bind inverse, or on ps3 (which has none) the rest inverse
	const Transform &skin_inverse() const { return has_bind ? bind_inverse : rest_inverse; }
};

struct Hardpoint {
	uint32_t hash = 0;
	uint32_t flag = 0;
	int32_t bone = -1;
	float rotation[4] = { 0, 0, 0, 1 };
	float position[3] = { 0, 0, 0 };
};

enum class DrawKind { Packed, Ps3, Fat };

struct Draw {
	DrawKind kind = DrawKind::Packed;
	bool skinned = false;
	std::vector<float> positions;   // 3 per vertex, model space
	std::vector<float> normals;     // 3 per vertex, as stored (not normalised)
	std::vector<float> uv1;         // 2 per vertex
	std::vector<uint16_t> uv2_raw;  // 2 per vertex, as stored
	std::vector<uint8_t> colours_1, colours_2;  // 4 per vertex (Switch byte order)
	std::vector<uint16_t> indices;
	std::vector<uint16_t> joints;   // 4 per vertex, skeleton bone ids (0 where the weight is 0); skinned only
	std::vector<uint8_t> weights;   // 4 per vertex, as stored (sum 255); skinned only
	size_t vertex_count() const { return positions.size() / 3; }
};

// A cloth part's record (d3sno cloth.py): its points in the model's axes, the ones stapled to bones, its faces,
// its distance and bending constraints (rest lengths squared), and the cloth point of each fat vertex.
struct ClothRecord {
	struct Constraint {
		int32_t a = 0, b = 0;
		float rest_squared = 0, horizontal = 0;
	};
	struct Staple {
		int32_t vertex = 0, bones[3] = { 0, 0, 0 };
		float weights[3] = { 0, 0, 0 };
	};
	std::vector<float> points, inv_mass;  // 3 and 1 a point
	std::vector<int32_t> fat_vertex;      // a fat vertex drawn at each point
	std::vector<int32_t> faces;           // 3 a face
	std::vector<Staple> staples;
	std::vector<Constraint> distance, bending;
	std::vector<uint16_t> map;
};

struct SubObject {
	int index = 0;
	int geo_set = 0;  // 0 high-poly, 1 low-poly
	std::string name; // ps3 only
	uint32_t material_hash = 0;
	uint32_t sub_hash = 0;
	int32_t surface = -1;  // what is walked on it (.srf, group 43; -1 none): +0x50, PS3 +0x3C
	// how a scene's part goes when it hides the hero (braki2 412): nFadeGroup (+0x54, PS3 +0x40; -1 never, 0 alone, 1 to
	// 127 with its group, 1000 by its direction) and the least alpha it goes to (+0x58, PS3 +0x44)
	int32_t fade_group = -1;
	float fade_alpha = 0;
	uint32_t flags = 0;
	// Switch and x360 (+0x5C, tNameInfo.dwNameInfo): bit 0 hair, bit 1 slot part, bit 2 component, bits 8-15
	// hair style, 16-23 body slot, 24-31 armour component (d3sno parts_looks.py); ps3 has a name instead
	bool has_name_info = false;
	uint32_t name_info = 0;
	float bias[3] = { 0, 0, 0 }, scale[3] = { 0, 0, 0 };
	bool has_cloth = false;
	bool cloth_only = false;
	ClothRecord cloth;  // Switch only; empty when it cannot be read
	uint32_t cloth_vertex_count = 0;  // fat vertices in the pool
	int32_t index_count = 0;
	std::vector<Draw> draws;
	bool has_fat = false;
	Draw fat;  // the fat vertices (also in draws when the sub-object has no other draw)
	// the compact influence list: (bone, weight byte) x 3 per fat vertex, 6 bytes each; empty when
	// none (or, on ps3, when it cannot be read)
	std::vector<uint8_t> influences;
};

// A texture's animation (d3sno presentation.parse_texture_animation): none, a scale (12 bytes),
// a scroll (20 bytes: scale, then speed per tick) or the full form (144 bytes: U and V translation,
// each initial, speed, delta; and more not used here).
struct TextureAnimation {
	enum Kind { NONE, SCALE, SCROLL, FULL } kind = NONE;
	float scale[2] = { 1, 1 };
	float speed[2] = { 0, 0 };
	float translation[6] = { 0, 0, 0, 0, 0, 0 };
	float turn = 0;  // the full form's turning, radians per tick
};

struct TextureSlot {
	uint32_t type = 0;  // 1 diffuse, 2 lightmap
	int32_t handle = -1;
	TextureAnimation animation;
};

struct MaterialLook {
	uint32_t flags = 0;       // bit 0: the material is drawn in this look
	int32_t material_handle = -1;
	int32_t cloth = -1;       // the settings its cloth moves by (.clt, +0x04)
	int32_t shader_map = -1;  // the block's first field: a shader map (.shm) handle
	float edge_power = 1;     // its tag map's EdgeAlpha Falloff Power (0x30100)
	float fx[4] = { 0, 1, 1, 1 };  // its FX Function, FX Val 0, FX Val 1 and FX Time (0x30300 to 0x30303)
	uint32_t fx_flags = 0;    // 1 No Receive FX (0x30103)
	float flash_power = 0.5f; // its tag map's Hit Flash Power (0x30405)
	float normal_scale = 1;   // its Normal Map Scale (0x30102)
	float ambient[4] = { 1, 1, 1, 1 }, diffuse[4] = { 1, 1, 1, 1 };  // (Switch, x360)
	float specular[4] = { 0, 0, 0, 0 }, emissive[4] = { 0, 0, 0, 0 }, power = 0;  // the block's (Switch, x360)
	std::vector<TextureSlot> textures;
	int32_t texture(uint32_t type) const {  // the first slot of the type; -1 when none
		for (const TextureSlot &t : textures) {
			if (t.type == type) {
				return t.handle;
			}
		}
		return -1;
	}
};

struct Material {
	uint32_t hash = 0;
	std::vector<MaterialLook> per_look;
};

struct Appearance {
	std::string build;
	uint32_t version = 0;
	// Structure dwFlags: bit 1 can ragdoll, bit 2 partial ragdoll, bit 4 breakable ragdoll
	uint32_t structure_flags = 0;
	int32_t ragdoll_degrade = 0;
	std::vector<Constraint> loop_constraints;
	bool ragdoll_read = false;
	std::vector<Bone> bones;
	std::vector<Hardpoint> hardpoints;
	std::vector<SubObject> sub_objects;  // the high-poly set, then the low-poly set
	std::vector<int> skipped;            // high/low-poly indices with indices but no vertices
	// looks and materials (d3sno's read_app_materials); empty when they cannot be read, as d3sno
	// then keeps the mesh without them
	std::vector<uint32_t> looks;
	std::vector<Material> materials;
	bool materials_read = false;
	const Material *material(uint32_t hash) const {
		for (const Material &m : materials) {
			if (m.hash == hash) {
				return &m;
			}
		}
		return nullptr;
	}
};

// Read an .app of the given build ("ps3", "switch", "x360"). False with *error set.
bool parse_appearance(const uint8_t *data, size_t size, const std::string &build, Appearance &app, std::string *error);

// The block of a scene material (.mat), as a look's own; its tags give the edge and flash powers. False: unreadable.
bool parse_master_material(const uint8_t *data, size_t size, const std::string &build, MaterialLook &master);

// A look that names a scene material (material_handle) is drawn by that one: its shader map, its colours and its
// list of textures, each with its scale and scroll. Of the look's own only the light map (slot 2), 18, the alpha (19),
// the river mask (55) and 58 count, in place of the master's (braki2 _opis_water_programs 12).
void apply_master_material(const MaterialLook &master, MaterialLook &look);

}  // namespace d3
