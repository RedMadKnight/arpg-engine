// The decompressors an MPQ sector may need beside zlib (inflate.h): bzip2, LZMA, and the run-length form of
// sparse data. Each gives at most `limit` bytes; false (with *error set) when the data is not valid.
#pragma once

#include <cstddef>
#include <cstdint>
#include <string>
#include <vector>

namespace d3 {

bool bzip2_decompress(const uint8_t *data, size_t size, size_t limit, std::vector<uint8_t> &out, std::string *error);
// A raw LZMA stream: its 5 property bytes, then the packed data; `size_out` bytes are decoded.
bool lzma_decompress(const uint8_t *props, const uint8_t *data, size_t size, size_t size_out,
		std::vector<uint8_t> &out, std::string *error);
bool sparse_decompress(const uint8_t *data, size_t size, size_t limit, std::vector<uint8_t> &out, std::string *error);

}  // namespace d3
