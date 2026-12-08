// d3read: the native reader without Godot, for checking it against other readers on a whole game
// folder. Prints only names and SHA-256 hashes, never game content.
//
//   d3read GAME_DIR NAMES_FILE|* OUT_FILE        hash of each file's bytes
//   d3read GAME_DIR tex:PATTERN OUT_FILE          hash of level 0 of each texture, decoded to RGBA
//   d3read GAME_DIR toc OUT_FILE                  the CoreTOC index: "N group handle name" per name,
//                                                 "H group handle lowered-name" per name lookup
#include "d3/game_folder.h"
#include "d3/texture.h"

#include <chrono>
#include <cstdio>
#include <fstream>
#include <iostream>
#include <string>
#include <vector>

namespace {

// SHA-256 (FIPS 180-4).
struct Sha256 {
	uint32_t h[8] = { 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19 };
	static uint32_t rotr(uint32_t x, int n) { return (x >> n) | (x << (32 - n)); }

	void block(const uint8_t *p) {
		static const uint32_t k[64] = {
			0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
			0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
			0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
			0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
			0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
			0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
			0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
			0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
		};
		uint32_t w[64];
		for (int i = 0; i < 16; i++) {
			w[i] = uint32_t(p[4 * i]) << 24 | uint32_t(p[4 * i + 1]) << 16 | uint32_t(p[4 * i + 2]) << 8 | p[4 * i + 3];
		}
		for (int i = 16; i < 64; i++) {
			uint32_t s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3);
			uint32_t s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10);
			w[i] = w[i - 16] + s0 + w[i - 7] + s1;
		}
		uint32_t a = h[0], b = h[1], c = h[2], d = h[3], e = h[4], f = h[5], g = h[6], hh = h[7];
		for (int i = 0; i < 64; i++) {
			uint32_t t1 = hh + (rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)) + ((e & f) ^ (~e & g)) + k[i] + w[i];
			uint32_t t2 = (rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)) + ((a & b) ^ (a & c) ^ (b & c));
			hh = g;
			g = f;
			f = e;
			e = d + t1;
			d = c;
			c = b;
			b = a;
			a = t1 + t2;
		}
		h[0] += a;
		h[1] += b;
		h[2] += c;
		h[3] += d;
		h[4] += e;
		h[5] += f;
		h[6] += g;
		h[7] += hh;
	}

	std::string of(const std::vector<uint8_t> &data) {
		size_t n = data.size(), i = 0;
		for (; i + 64 <= n; i += 64) {
			block(data.data() + i);
		}
		uint8_t tail[128] = {};
		size_t rest = n - i;
		for (size_t j = 0; j < rest; j++) {
			tail[j] = data[i + j];
		}
		tail[rest] = 0x80;
		size_t total = rest + 9 <= 64 ? 64 : 128;
		uint64_t bits = uint64_t(n) * 8;
		for (int j = 0; j < 8; j++) {
			tail[total - 1 - j] = uint8_t(bits >> (8 * j));
		}
		block(tail);
		if (total == 128) {
			block(tail + 64);
		}
		static const char *hex = "0123456789abcdef";
		std::string out;
		for (uint32_t v : h) {
			for (int j = 28; j >= 0; j -= 4) {
				out.push_back(hex[(v >> j) & 15]);
			}
		}
		return out;
	}
};

}  // namespace

int main(int argc, char **argv) {
	if (argc < 4) {
		std::cerr << "usage: d3read GAME_DIR NAMES_FILE|* OUT_FILE\n";
		return 2;
	}
	auto t0 = std::chrono::steady_clock::now();
	d3::GameFolder game;
	if (!game.open(argv[1])) {
		std::cerr << "open: " << game.error() << "\n";
		return 1;
	}
	auto ms = [](auto a) {
		return (long long)std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::steady_clock::now() - a).count();
	};
	std::cerr << "opened " << game.archive_names().size() << " archives, " << game.file_count() << " files, build "
			  << game.build() << " in " << ms(t0) << " ms\n";
	for (const auto &u : game.unread()) {
		std::cerr << "unread archive " << u.archive << ": " << u.message << "\n";
	}
	std::string mode = argv[2];
	if (mode == "toc") {
		auto t = std::chrono::steady_clock::now();
		std::FILE *out = std::fopen(argv[3], "wb");
		if (!out) {
			std::cerr << "cannot write " << argv[3] << "\n";
			return 1;
		}
		for (const auto &n : game.sno_names()) {
			std::fprintf(out, "N %u %u %s\n", n.first.first, n.first.second, n.second.c_str());
		}
		for (const auto &h : game.sno_handles()) {
			std::fprintf(out, "H %u %u %s\n", h.first.first, h.second, h.first.second.c_str());
		}
		for (const auto &u : game.index_unread()) {
			std::fprintf(out, "ERROR %s\t%s\n", u.archive.c_str(), u.message.c_str());
		}
		std::fclose(out);
		std::cerr << "index: " << game.sno_names().size() << " names, " << game.index_unread().size()
				  << " unread, in " << ms(t) << " ms\n";
		return 0;
	}
	std::vector<std::string> names;
	bool textures = mode.rfind("tex:", 0) == 0;
	if (textures) {
		names = game.list(mode.substr(4));
	} else if (mode == "*") {
		names = game.list("*");
	} else {
		std::ifstream in(argv[2], std::ios::binary);
		std::string line;
		while (std::getline(in, line)) {
			while (!line.empty() && (line.back() == '\r' || line.back() == ' ')) {
				line.pop_back();
			}
			if (!line.empty()) {
				names.push_back(line);
			}
		}
	}
	std::FILE *out = std::fopen(argv[3], "wb");
	if (!out) {
		std::cerr << "cannot write " << argv[3] << "\n";
		return 1;
	}
	auto t1 = std::chrono::steady_clock::now();
	size_t failed = 0;
	uint64_t bytes = 0;
	std::vector<uint8_t> data;
	for (const std::string &name : names) {
		std::string error;
		if (!game.read(name, data, &error)) {
			std::fprintf(out, "ERROR %s\t%s\n", name.c_str(), error.c_str());
			failed++;
			continue;
		}
		if (textures) {
			d3::Texture tex;
			std::vector<uint8_t> rgba;
			uint32_t w = 0, h = 0;
			if (!d3::parse_texture(data.data(), data.size(), game.build(), tex, error) ||
					!d3::decode_texture(tex, 0, 0, 0, rgba, w, h, error)) {
				std::fprintf(out, "ERROR %s\t%s\n", name.c_str(), error.c_str());
				failed++;
				continue;
			}
			data.swap(rgba);
			std::fprintf(out, "%ux%u ", w, h);
		}
		bytes += data.size();
		std::fprintf(out, "%s %s\n", Sha256().of(data).c_str(), name.c_str());
	}
	std::fclose(out);
	std::cerr << "read " << names.size() << " files (" << failed << " failed), " << (bytes >> 20) << " MB in "
			  << ms(t1) << " ms\n";
	return 0;
}
