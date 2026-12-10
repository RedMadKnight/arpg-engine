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

struct Bone {
	uint32_t name_hash = 0;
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

struct SubObject {
	int index = 0;
	int geo_set = 0;  // 0 high-poly, 1 low-poly
	std::string name; // ps3 only
	uint32_t material_hash = 0;
	uint32_t sub_hash = 0;
	uint32_t flags = 0;
	// Switch and x360 (+0x5C, tNameInfo.dwNameInfo): bit 0 hair, bit 1 slot part, bit 2 component, bits 8-15
	// hair style, 16-23 body slot, 24-31 armour component (d3sno parts_looks.py); ps3 has a name instead
	bool has_name_info = false;
	uint32_t name_info = 0;
	float bias[3] = { 0, 0, 0 }, scale[3] = { 0, 0, 0 };
	bool has_cloth = false;
	bool cloth_only = false;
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
};

struct TextureSlot {
	uint32_t type = 0;  // 1 diffuse, 2 lightmap
	int32_t handle = -1;
	TextureAnimation animation;
};

struct MaterialLook {
	uint32_t flags = 0;       // bit 0: the material is drawn in this look
	int32_t material_handle = -1;
	int32_t shader_map = -1;  // the block's first field: a shader map (.shm) handle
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

}  // namespace d3
