#include "gltf.h"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <map>
#include <string>

namespace d3 {

namespace {

const int FLOAT = 5126, USHORT = 5123, ARRAY = 34962, ELEMENTS = 34963;

std::string num(double v) {
	if (!std::isfinite(v)) {
		v = 0;
	}
	char buf[32];
	std::snprintf(buf, sizeof buf, "%.9g", v);
	return buf;
}

std::string quote(const std::string &s) {
	std::string out = "\"";
	for (unsigned char c : s) {
		if (c == '"' || c == '\\') {
			out += '\\';
			out += char(c);
		} else if (c < 0x20) {
			char buf[8];
			std::snprintf(buf, sizeof buf, "\\u%04x", c);
			out += buf;
		} else if (c < 0x80) {
			out += char(c);
		} else {  // Latin-1 to UTF-8
			out += char(0xC0 | (c >> 6));
			out += char(0x80 | (c & 0x3F));
		}
	}
	return out + "\"";
}

struct Buffer {
	std::vector<uint8_t> blob;
	std::string views, accessors;
	int view_count = 0, accessor_count = 0;

	int add(const void *raw, size_t size, int component, const char *type, size_t count, int target,
			const std::string &bounds = "") {
		while (blob.size() % 4) {
			blob.push_back(0);
		}
		if (view_count) {
			views += ",";
		}
		views += "{\"buffer\":0,\"byteOffset\":" + std::to_string(blob.size()) + ",\"byteLength\":" +
				std::to_string(size) + (target ? ",\"target\":" + std::to_string(target) : "") + "}";
		const uint8_t *p = static_cast<const uint8_t *>(raw);
		blob.insert(blob.end(), p, p + size);
		if (accessor_count) {
			accessors += ",";
		}
		accessors += "{\"bufferView\":" + std::to_string(view_count) + ",\"componentType\":" + std::to_string(component) +
				",\"count\":" + std::to_string(count) + ",\"type\":\"" + type + "\"" + bounds + "}";
		view_count++;
		return accessor_count++;
	}
};

void normalise(const float q[4], double out[4]) {
	double len = std::sqrt(double(q[0]) * q[0] + double(q[1]) * q[1] + double(q[2]) * q[2] + double(q[3]) * q[3]);
	if (!len || !std::isfinite(len)) {
		out[0] = out[1] = out[2] = 0;
		out[3] = 1;
		return;
	}
	for (int k = 0; k < 4; k++) {
		out[k] = q[k] / len;
	}
}

// column order, as glTF wants it (d3sno's Transform.matrix)
void matrix(const Transform &t, float m[16]) {
	double q[4];
	normalise(t.q, q);
	double x = q[0], y = q[1], z = q[2], w = q[3], s = t.s;
	double v[16] = { s * (1 - 2 * (y * y + z * z)), s * 2 * (x * y + z * w), s * 2 * (x * z - y * w), 0,
		s * 2 * (x * y - z * w), s * (1 - 2 * (x * x + z * z)), s * 2 * (y * z + x * w), 0,
		s * 2 * (x * z + y * w), s * 2 * (y * z - x * w), s * (1 - 2 * (x * x + y * y)), 0,
		t.t[0], t.t[1], t.t[2], 1 };
	for (int i = 0; i < 16; i++) {
		m[i] = float(v[i]);
	}
}

std::string object_name(const SubObject &s) {
	std::string name;
	for (char c : s.name) {
		bool ok = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '-' ||
				c == '.';
		name += ok ? c : '_';
	}
	if (name.empty()) {
		name = "subobject_" + std::to_string(s.index);
	}
	return s.geo_set == 1 ? "lowpoly_" + name : name;
}

// d3sno's cloth_skin (AN1): a fat draw of an appearance with bones is skinned from the sub-object's
// compact influence list when it holds one entry per vertex and every weighted bone is a bone:
// three joints and a fourth 0, weights the bytes over their sum; all bytes 0 gives joint 0, weight 1.
bool cloth_skin(const Appearance &app, const SubObject &s, const Draw &d, std::vector<uint16_t> &joints,
		std::vector<float> &weights) {
	size_t n = d.vertex_count();
	size_t bones = app.bones.size();
	if (d.kind != DrawKind::Fat || !d.joints.empty() || bones == 0 || n == 0 || s.influences.size() != n * 6) {
		return false;
	}
	const uint8_t *in = s.influences.data();
	for (size_t i = 0; i < n * 3; i++) {
		if (in[2 * i + 1] && in[2 * i] >= bones) {
			return false;
		}
	}
	joints.assign(4 * n, 0);
	weights.assign(4 * n, 0.0f);
	for (size_t i = 0; i < n; i++) {
		const uint8_t *t = in + 6 * i;
		int total = t[1] + t[3] + t[5];
		if (!total) {
			weights[4 * i] = 1.0f;
			continue;
		}
		for (int k = 0; k < 3; k++) {
			joints[4 * i + k] = t[2 * k] < bones ? t[2 * k] : 0;
			weights[4 * i + k] = float(double(t[2 * k + 1]) / total);
		}
	}
	return true;
}

std::string primitive(Buffer &buf, const Draw &d, const std::vector<uint16_t> *skin_joints = nullptr,
		const std::vector<float> *skin_weights = nullptr) {
	size_t n = d.vertex_count();
	float lo[3], hi[3];
	for (int k = 0; k < 3; k++) {
		lo[k] = hi[k] = d.positions[k];
	}
	for (size_t i = 0; i < n; i++) {
		for (int k = 0; k < 3; k++) {
			lo[k] = std::min(lo[k], d.positions[3 * i + k]);
			hi[k] = std::max(hi[k], d.positions[3 * i + k]);
		}
	}
	std::string bounds = ",\"min\":[" + num(lo[0]) + "," + num(lo[1]) + "," + num(lo[2]) + "],\"max\":[" + num(hi[0]) +
			"," + num(hi[1]) + "," + num(hi[2]) + "]";
	std::vector<float> normals(3 * n);
	for (size_t i = 0; i < n; i++) {
		const float *v = &d.normals[3 * i];
		double len = std::sqrt(double(v[0]) * v[0] + double(v[1]) * v[1] + double(v[2]) * v[2]);
		for (int k = 0; k < 3; k++) {
			normals[3 * i + k] = len ? float(v[k] / len) : (k == 2 ? 1.0f : 0.0f);
		}
	}
	std::string attrs = "\"POSITION\":" +
			std::to_string(buf.add(d.positions.data(), 4 * d.positions.size(), FLOAT, "VEC3", n, ARRAY, bounds));
	attrs += ",\"NORMAL\":" + std::to_string(buf.add(normals.data(), 4 * normals.size(), FLOAT, "VEC3", n, ARRAY));
	attrs += ",\"TEXCOORD_0\":" + std::to_string(buf.add(d.uv1.data(), 4 * d.uv1.size(), FLOAT, "VEC2", n, ARRAY));
	if (!d.joints.empty()) {
		std::vector<float> weights(4 * n);
		for (size_t i = 0; i < n; i++) {
			int total = d.weights[4 * i] + d.weights[4 * i + 1] + d.weights[4 * i + 2] + d.weights[4 * i + 3];
			for (int k = 0; k < 4; k++) {
				weights[4 * i + k] = total ? float(double(d.weights[4 * i + k]) / total) : (k == 0 ? 1.0f : 0.0f);
			}
		}
		attrs += ",\"JOINTS_0\":" + std::to_string(buf.add(d.joints.data(), 2 * d.joints.size(), USHORT, "VEC4", n, ARRAY));
		attrs += ",\"WEIGHTS_0\":" + std::to_string(buf.add(weights.data(), 4 * weights.size(), FLOAT, "VEC4", n, ARRAY));
	}
	if (skin_joints) {
		attrs += ",\"JOINTS_0\":" + std::to_string(buf.add(skin_joints->data(), 2 * skin_joints->size(), USHORT, "VEC4", n, ARRAY));
		attrs += ",\"WEIGHTS_0\":" + std::to_string(buf.add(skin_weights->data(), 4 * skin_weights->size(), FLOAT, "VEC4", n, ARRAY));
	}
	std::string out = "{\"attributes\":{" + attrs + "},\"mode\":4";
	if (!d.indices.empty()) {
		out += ",\"indices\":" +
				std::to_string(buf.add(d.indices.data(), 2 * d.indices.size(), USHORT, "SCALAR", d.indices.size(), ELEMENTS));
	}
	return out + "}";
}

}  // namespace

std::vector<std::string> sub_object_names(const Appearance &app) {
	std::map<std::string, int> uses;
	for (const SubObject &s : app.sub_objects) {
		uses[object_name(s)]++;
	}
	std::vector<std::string> out;
	for (const SubObject &s : app.sub_objects) {
		std::string name = object_name(s);
		out.push_back(uses[name] > 1 ? name + "__sub" + std::to_string(s.index) : name);
	}
	return out;
}

std::vector<uint8_t> appearance_glb(const Appearance &app, bool low_poly) {
	Buffer buf;
	std::vector<const SubObject *> subs;
	for (const SubObject &s : app.sub_objects) {
		if (s.geo_set == 0 || low_poly) {
			subs.push_back(&s);
		}
	}
	bool skinned = false;
	std::vector<uint16_t> cj;
	std::vector<float> cw;
	for (const SubObject *s : subs) {
		for (const Draw &d : s->draws) {
			skinned = skinned || !d.joints.empty() || cloth_skin(app, *s, d, cj, cw);
		}
	}

	// bone nodes; node i is bone i
	std::vector<std::string> nodes;
	std::vector<std::vector<int>> children(app.bones.size());
	std::vector<int> roots;
	for (size_t i = 0; i < app.bones.size(); i++) {
		const Bone &b = app.bones[i];
		if (b.parent >= 0) {
			children[size_t(b.parent)].push_back(int(i));
		} else {
			roots.push_back(int(i));
		}
	}
	for (size_t i = 0; i < app.bones.size(); i++) {
		const Bone &b = app.bones[i];
		double q[4];
		normalise(b.local.q, q);
		char name[48];
		std::snprintf(name, sizeof name, "bone_%zu_%08X", i, b.name_hash);
		std::string node = "{\"name\":\"" + std::string(name) + "\",\"rotation\":[" + num(q[0]) + "," + num(q[1]) + "," +
				num(q[2]) + "," + num(q[3]) + "],\"translation\":[" + num(b.local.t[0]) + "," + num(b.local.t[1]) + "," +
				num(b.local.t[2]) + "],\"scale\":[" + num(b.local.s) + "," + num(b.local.s) + "," + num(b.local.s) + "]";
		if (!children[i].empty()) {
			node += ",\"children\":[";
			for (size_t k = 0; k < children[i].size(); k++) {
				node += (k ? "," : "") + std::to_string(children[i][k]);
			}
			node += "]";
		}
		nodes.push_back(node + "}");
	}
	std::vector<int> scene_roots = roots;
	std::string skins;
	if (skinned) {
		std::vector<float> matrices(16 * app.bones.size());
		for (size_t i = 0; i < app.bones.size(); i++) {
			matrix(app.bones[i].skin_inverse(), &matrices[16 * i]);
		}
		std::string joints;
		for (size_t i = 0; i < app.bones.size(); i++) {
			joints += (i ? "," : "") + std::to_string(i);
		}
		int ibm = buf.add(matrices.data(), 4 * matrices.size(), FLOAT, "MAT4", app.bones.size(), 0);
		skins = "[{\"joints\":[" + joints + "],\"inverseBindMatrices\":" + std::to_string(ibm);
		if (roots.size() >= 2) {  // one node above the root bones, the skin's skeleton
			std::string list;
			for (size_t k = 0; k < roots.size(); k++) {
				list += (k ? "," : "") + std::to_string(roots[k]);
			}
			int added = int(nodes.size());
			nodes.push_back("{\"name\":\"d3sno_skin_root\",\"children\":[" + list + "]}");
			scene_roots = { added };
			skins += ",\"skeleton\":" + std::to_string(added);
		}
		skins += "}]";
	}

	// mesh nodes
	std::vector<std::string> names = sub_object_names(app);
	std::string meshes;
	int mesh_count = 0;
	for (const SubObject *s : subs) {
		std::string prims;
		bool has_joints = false;
		for (const Draw &d : s->draws) {
			if (d.positions.empty()) {
				continue;
			}
			bool cloth = cloth_skin(app, *s, d, cj, cw);
			prims += (prims.empty() ? "" : ",") + (cloth ? primitive(buf, d, &cj, &cw) : primitive(buf, d));
			has_joints = has_joints || !d.joints.empty() || cloth;
		}
		if (prims.empty()) {
			continue;
		}
		const std::string &name = names[size_t(s - app.sub_objects.data())];
		meshes += std::string(mesh_count ? "," : "") + "{\"name\":" + quote(name) + ",\"primitives\":[" + prims + "]}";
		scene_roots.push_back(int(nodes.size()));
		nodes.push_back("{\"name\":" + quote(name) + ",\"mesh\":" + std::to_string(mesh_count) +
				(skinned && has_joints ? ",\"skin\":0" : "") + "}");
		mesh_count++;
	}

	std::string json = "{\"asset\":{\"version\":\"2.0\",\"generator\":\"arpg-engine d3native\"},\"scene\":0,\"scenes\":[{\"nodes\":[";
	for (size_t k = 0; k < scene_roots.size(); k++) {
		json += (k ? "," : "") + std::to_string(scene_roots[k]);
	}
	json += "]}]";
	if (!nodes.empty()) {
		json += ",\"nodes\":[";
		for (size_t k = 0; k < nodes.size(); k++) {
			json += (k ? "," : "") + nodes[k];
		}
		json += "]";
	}
	if (mesh_count) {
		json += ",\"meshes\":[" + meshes + "]";
	}
	if (!skins.empty()) {
		json += ",\"skins\":" + skins;
	}
	if (!buf.blob.empty()) {
		json += ",\"buffers\":[{\"byteLength\":" + std::to_string(buf.blob.size()) + "}],\"bufferViews\":[" + buf.views +
				"],\"accessors\":[" + buf.accessors + "]";
	}
	json += "}";
	while (json.size() % 4) {
		json += ' ';
	}
	while (buf.blob.size() % 4) {
		buf.blob.push_back(0);
	}

	std::vector<uint8_t> out;
	auto u32 = [&out](uint32_t v) {
		for (int k = 0; k < 4; k++) {
			out.push_back(uint8_t(v >> (8 * k)));
		}
	};
	uint32_t total = 12 + 8 + uint32_t(json.size()) + (buf.blob.empty() ? 0 : 8 + uint32_t(buf.blob.size()));
	u32(0x46546C67);  // "glTF"
	u32(2);
	u32(total);
	u32(uint32_t(json.size()));
	u32(0x4E4F534A);  // "JSON"
	out.insert(out.end(), json.begin(), json.end());
	if (!buf.blob.empty()) {
		u32(uint32_t(buf.blob.size()));
		u32(0x004E4942);  // "BIN\0"
		out.insert(out.end(), buf.blob.begin(), buf.blob.end());
	}
	return out;
}

}  // namespace d3
