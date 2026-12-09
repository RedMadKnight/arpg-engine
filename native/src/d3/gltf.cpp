#include "gltf.h"

#include <algorithm>
#include <cfloat>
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
	if (d.uv2_raw.size() == 2 * n) {
		// the lightmap coordinates (d3sno Draw.uv2): (stored - 0x8000) / 8192, V before the lightmap's
		// own V scale, which the material applies
		std::vector<float> uv2(2 * n);
		for (size_t i = 0; i < 2 * n; i++) {
			uv2[i] = (float(d.uv2_raw[i]) - 32768.0f) / 8192.0f;
		}
		attrs += ",\"TEXCOORD_1\":" + std::to_string(buf.add(uv2.data(), 4 * uv2.size(), FLOAT, "VEC2", n, ARRAY));
	}
	if (d.colours_1.size() == 4 * n) {
		// the first stored vertex colour, its four bytes as stored (Switch byte order) over 255; what each
		// channel means is not described (d3sno keeps them as _D3_COLOR1)
		std::vector<float> colours(4 * n);
		for (size_t i = 0; i < 4 * n; i++) {
			colours[i] = d.colours_1[i] / 255.0f;
		}
		attrs += ",\"COLOR_0\":" + std::to_string(buf.add(colours.data(), 4 * colours.size(), FLOAT, "VEC4", n, ARRAY));
	}
	if (d.colours_2.size() == 4 * n) {
		// the second stored vertex colour (d3sno _D3_COLOR2), as TEXCOORD_2 (bytes 0, 1) and TEXCOORD_3
		// (bytes 2, 3) over 255, which Godot reads as CUSTOM0; only when its first three bytes vary,
		// as they do on the leaves of the foliage shaders (0 on trunks); what they mean is undescribed
		bool varies = false;
		for (size_t i = 0; i < 4 * n && !varies; i++) {
			varies = i % 4 != 3 && d.colours_2[i] != d.colours_2[i % 4];
		}
		if (varies) {
			std::vector<float> lo(2 * n), hi(2 * n);
			for (size_t i = 0; i < n; i++) {
				lo[2 * i] = d.colours_2[4 * i] / 255.0f;
				lo[2 * i + 1] = d.colours_2[4 * i + 1] / 255.0f;
				hi[2 * i] = d.colours_2[4 * i + 2] / 255.0f;
				hi[2 * i + 1] = d.colours_2[4 * i + 3] / 255.0f;
			}
			attrs += ",\"TEXCOORD_2\":" + std::to_string(buf.add(lo.data(), 4 * lo.size(), FLOAT, "VEC2", n, ARRAY));
			attrs += ",\"TEXCOORD_3\":" + std::to_string(buf.add(hi.data(), 4 * hi.size(), FLOAT, "VEC2", n, ARRAY));
		}
	}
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

namespace {

bool any_skinned(const Appearance &app, bool low_poly) {
	std::vector<uint16_t> cj;
	std::vector<float> cw;
	for (const SubObject &s : app.sub_objects) {
		if (s.geo_set != 0 && !low_poly) {
			continue;
		}
		for (const Draw &d : s.draws) {
			if (!d.joints.empty() || cloth_skin(app, s, d, cj, cw)) {
				return true;
			}
		}
	}
	return false;
}

// The bone nodes (node i is bone i) and, for a skinned file with several root bones, the added
// "d3sno_skin_root" above them (its index in *skin_root, else -1). Returns the scene roots.
std::vector<int> skeleton_nodes(const Appearance &app, bool skinned, std::vector<std::string> &nodes, int *skin_root) {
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
	*skin_root = -1;
	if (skinned && roots.size() >= 2) {  // one node above the root bones, the skin's skeleton
		std::string list;
		for (size_t k = 0; k < roots.size(); k++) {
			list += (k ? "," : "") + std::to_string(roots[k]);
		}
		*skin_root = int(nodes.size());
		nodes.push_back("{\"name\":\"d3sno_skin_root\",\"children\":[" + list + "]}");
		return { *skin_root };
	}
	return roots;
}

std::string join(const std::vector<std::string> &items) {
	std::string out;
	for (size_t k = 0; k < items.size(); k++) {
		out += (k ? "," : "") + items[k];
	}
	return out;
}

// The document (scene, nodes, then `rest`, then the buffer) as a GLB.
std::vector<uint8_t> glb(const std::vector<int> &scene_roots, const std::vector<std::string> &nodes,
		const std::string &rest, Buffer &buf) {
	std::string json = "{\"asset\":{\"version\":\"2.0\",\"generator\":\"arpg-engine d3native\"},\"scene\":0,\"scenes\":[{\"nodes\":[";
	for (size_t k = 0; k < scene_roots.size(); k++) {
		json += (k ? "," : "") + std::to_string(scene_roots[k]);
	}
	json += "]}]";
	if (!nodes.empty()) {
		json += ",\"nodes\":[" + join(nodes) + "]";
	}
	json += rest;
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

// --- animation channels (animation.py _add_channel, _track_channels) ---

struct ChannelError {
	std::string message;
};

const double SCALE_MIN = 0.01, SCALE_MAX = 100.0;

double py_max(double a, double b) { return b > a ? b : a; }  // Python's max/min keep a NaN first argument
double py_min(double a, double b) { return b < a ? b : a; }

void add_channel(Buffer &buf, std::string &samplers, std::string &channels, int &sampler_count, int node,
		const char *path, const std::vector<double> &times, const std::vector<double> &flat, const char *kind) {
	for (double v : flat) {
		if (!(std::fabs(v) <= double(FLT_MAX))) {
			throw ChannelError{ std::string(path) + " key is outside the float32 range" };
		}
	}
	std::vector<float> t, values;
	for (double x : times) {
		t.push_back(float(x));
	}
	for (double x : flat) {
		values.push_back(float(x));
	}
	float lo = t[0], hi = t[0];
	for (float x : t) {
		lo = std::min(lo, x);
		hi = std::max(hi, x);
	}
	int input = buf.add(t.data(), 4 * t.size(), FLOAT, "SCALAR", t.size(), 0,
			",\"min\":[" + num(lo) + "],\"max\":[" + num(hi) + "]");
	int output = buf.add(values.data(), 4 * values.size(), FLOAT, kind, t.size(), 0);
	samplers += std::string(sampler_count ? "," : "") + "{\"input\":" + std::to_string(input) + ",\"output\":" +
			std::to_string(output) + ",\"interpolation\":\"LINEAR\"}";
	channels += std::string(sampler_count ? "," : "") + "{\"sampler\":" + std::to_string(sampler_count) +
			",\"target\":{\"node\":" + std::to_string(node) + ",\"path\":\"" + path + "\"}}";
	sampler_count++;
}

std::vector<double> key_times(const AniCurve &c, double fps) {
	std::vector<double> times;
	for (uint32_t f : c.frames) {
		times.push_back(f / fps);
	}
	if (times.empty()) {
		times.push_back(0.0);
	}
	return times;
}

void quat_normalise(const double *q, double *out) {
	double length = std::sqrt(q[0] * q[0] + q[1] * q[1] + q[2] * q[2] + q[3] * q[3]);
	if (!length || !std::isfinite(length)) {
		out[0] = out[1] = out[2] = 0;
		out[3] = 1;
		return;
	}
	for (int k = 0; k < 4; k++) {
		out[k] = q[k] / length;
	}
}

}  // namespace

std::vector<uint8_t> appearance_glb(const Appearance &app, bool low_poly) {
	Buffer buf;
	std::vector<const SubObject *> subs;
	for (const SubObject &s : app.sub_objects) {
		if (s.geo_set == 0 || low_poly) {
			subs.push_back(&s);
		}
	}
	bool skinned = any_skinned(app, low_poly);
	std::vector<uint16_t> cj;
	std::vector<float> cw;

	std::vector<std::string> nodes;
	int skin_root;
	std::vector<int> scene_roots = skeleton_nodes(app, skinned, nodes, &skin_root);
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
		if (skin_root >= 0) {
			skins += ",\"skeleton\":" + std::to_string(skin_root);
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

	std::string rest;
	if (mesh_count) {
		rest += ",\"meshes\":[" + meshes + "]";
	}
	if (!skins.empty()) {
		rest += ",\"skins\":" + skins;
	}
	return glb(scene_roots, nodes, rest, buf);
}

std::vector<uint8_t> animation_glb(const Appearance &app, const AniFile &ani, std::string *error) {
	Buffer buf;
	std::vector<std::string> nodes;
	int skin_root;
	std::vector<int> scene_roots = skeleton_nodes(app, any_skinned(app, true), nodes, &skin_root);
	std::map<uint32_t, int> by_hash;  // a track binds to the first bone with its hash
	for (size_t i = 0; i < app.bones.size(); i++) {
		by_hash.emplace(app.bones[i].name_hash, int(i));
	}
	std::vector<std::string> animations;
	try {
		for (const AniPermutation &perm : ani.permutations) {
			double fps = perm.fps();
			if (!perm.has_data || !(fps > 0)) {
				continue;
			}
			DecodedPermutation curves;
			std::string message;
			if (!decode_permutation(perm, ani.big, curves, &message)) {
				throw ChannelError{ perm.name + ": " + message };
			}
			std::string samplers, channels;
			int count = 0;
			std::vector<bool> used(app.bones.size(), false);
			for (size_t track = 0; track < perm.track_hashes.size(); track++) {
				auto found = by_hash.find(perm.track_hashes[track]);
				if (found == by_hash.end() || used[size_t(found->second)]) {
					continue;  // no bone, or an earlier track animates it (V26-1)
				}
				int node = found->second;
				used[size_t(node)] = true;
				static const AniCurve none;
				const AniCurve &tc = track < curves.translation.size() ? curves.translation[track] : none;
				const AniCurve &rc = track < curves.rotation.size() ? curves.rotation[track] : none;
				const AniCurve &sc = track < curves.scale.size() ? curves.scale[track] : none;

				std::vector<double> flat = tc.values.empty() ? std::vector<double>{ 0, 0, 0 } : tc.values;
				add_channel(buf, samplers, channels, count, node, "translation", key_times(tc, fps), flat, "VEC3");

				flat.clear();
				for (size_t k = 0; k + 4 <= rc.values.size(); k += 4) {
					double q[4];
					quat_normalise(&rc.values[k], q);
					flat.insert(flat.end(), q, q + 4);
				}
				if (flat.empty()) {
					flat = { 0, 0, 0, 1 };
				}
				add_channel(buf, samplers, channels, count, node, "rotation", key_times(rc, fps), flat, "VEC4");

				flat.clear();
				for (double v : sc.values) {
					if (sc.values.size() > 1) {
						v = py_min(py_max(v, SCALE_MIN), SCALE_MAX);
					}
					flat.insert(flat.end(), { v, v, v });
				}
				if (flat.empty()) {
					flat = { 1, 1, 1 };
				}
				add_channel(buf, samplers, channels, count, node, "scale", key_times(sc, fps), flat, "VEC3");
			}
			if (count) {
				animations.push_back("{\"name\":" + quote(perm.name) + ",\"samplers\":[" + samplers + "],\"channels\":[" +
						channels + "]}");
			}
		}
	} catch (const ChannelError &e) {
		if (error) {
			*error = e.message;
		}
		return {};
	}
	std::string rest;
	if (!animations.empty()) {
		rest = ",\"animations\":[" + join(animations) + "]";
	}
	return glb(scene_roots, nodes, rest, buf);
}

}  // namespace d3
