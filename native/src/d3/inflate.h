// A zlib (RFC 1950) stream inflater over deflate (RFC 1951) data, written for the CPK packets.
//
// It behaves like one call of Python's zlib.decompressobj().decompress(feed): it gives every byte
// the input decodes to, says whether the stream ended (eof, after the Adler-32 trailer) and how
// many input bytes the stream used. Input that stops inside the stream is not an error: the output
// is what the complete symbols before the stop give, and eof is false (a "cut" packet).
#pragma once

#include <cstddef>
#include <cstdint>
#include <string>
#include <vector>

namespace d3 {

struct InflateResult {
	std::vector<uint8_t> out;
	size_t consumed = 0;  // input bytes up to the end of the trailer (only meaningful when eof)
	bool eof = false;     // the stream ended, trailer included
	std::string error;    // not empty: the data is not a valid zlib stream
};

// `most_out`: more output than this is an error (checked by the match, so a little more may be made).
InflateResult zlib_inflate(const uint8_t *data, size_t size, size_t expected_out = 0, size_t most_out = SIZE_MAX);

}  // namespace d3
